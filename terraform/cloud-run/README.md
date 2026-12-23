# Temporal Worker on Google Cloud Run

This demo deploys a Temporal Worker to Cloud Run, runs it from a Schedule,
then replaces it with a second build while the Schedule keeps running.

Google's Terraform provider creates a Cloud Run Worker Pool for each Build ID
and the IAM identities it needs. `chanric/temporal-ns` registers each pool with
Temporal, chooses the Current Build ID, and creates a 15-second Schedule that
starts paused. Pools start at zero, and Temporal starts a Worker when there is
work.

## Open a terminal

Run this first in **every** new terminal. It moves to this directory, puts the
pinned tools on `PATH`, and loads the connection settings. Stay in this directory
for the rest of the commands.

```bash
source ~/workspace/temporalns-examples/terraform/cloud-run/env.sh
```

Every line should say `ok`. A `TODO` line names the fix. On a new machine, do
[one-time setup](#one-time-setup) first.

`env.sh` uses `TEMPORAL_API_KEY` if the Namespace accepts it. Otherwise it reads
the key from the Secret Manager secret named in `terraform.tfvars.json`.

Then see where the demo stands:

```bash
python3 rollout.py status
```

| Status | Continue at |
| --- | --- |
| `Terraform state has no demo stack` | [Step 1](#1-stage-build-1) |
| Current is `build-1`, no completed Workflow | [Step 3](#3-run-build-1-from-the-schedule) |
| Current is `build-1`, with a completed Workflow | [Step 4](#4-publish-and-stage-build-2) |
| Current is `build-2`, `build-1` is draining | [Step 7](#7-watch-build-1-drain) |
| Current is `build-2`, `build-1` is drained | The demo is complete. [Tear it down](#tear-down) to run it again. |

## Deploy build-1

### 1. Stage build-1

Publish the image. If the `build-1` tag already exists, this prints its digest
and leaves it alone.

```bash
python3 rollout.py publish build-1 --message "Hello from the first release"
```

Record its digest in `terraform.tfvars.json` as the only build and select it:

```bash
python3 rollout.py stage build-1 --only
```

A digest already recorded for `build-1` stays in place, even if the tag has
moved.

### 2. Plan and apply

```bash
terraform plan -input=false -out=build-1.tfplan &&
python3 rollout.py check-plan build-1.tfplan
```

Expect only creates, `Current: none -> build-1`, and `Ready to apply`.

```bash
terraform apply build-1.tfplan
```

Google can take a few minutes to apply new IAM grants. While that happens,
Terraform keeps printing this line, and the provider retries for up to three
minutes:

```text
temporalns_worker_deployment_version.worker["build-1"]: Still creating... [1m20s elapsed]
```

If the apply stops, see [An apply stopped partway](#an-apply-stopped-partway).

### 3. Run build-1 from the Schedule

The Schedule is paused, so trigger it once and follow the run:

```bash
temporal schedule trigger --schedule-id "$(terraform output -raw schedule_id)" &&
python3 rollout.py wait-run build-1
```

A Worker takes up to a minute and a half to start from zero, or a few seconds if
it's still up from registration. Until then you see `started, waiting for a Worker`
with the time so far. It ends with the Workflow's result:

```text
  BuildID          build-1
  Message          Hello from the first release
  SubmittedAt      2026-12-22T06:52:36Z
```

`SubmittedAt` is the time the Schedule recorded for the run. `WorkerStartedAt`
is when the Worker picked it up, so the gap between them is the cold start.

## Upgrade to build-2

### 4. Publish and stage build-2

```bash
python3 rollout.py publish build-2 --message "Hello from the second release"
```

Publishing only updates Artifact Registry. Staging tells Terraform about the
image. It adds the `build-2` digest, keeps `build-1`, and sets
`current_build_id` to `build-2`:

```bash
python3 rollout.py stage build-2
```

### 5. Plan the upgrade

```bash
terraform plan -input=false -out=upgrade-build-2.tfplan &&
python3 rollout.py check-plan upgrade-build-2.tfplan
```

Expect exactly this. `check-plan` fails if the plan is empty, deletes anything,
or changes the image of a deployed build.

```text
  create  google_cloud_run_v2_worker_pool.worker["build-2"]
  route   Current: build-1 -> build-2
  keep    temporalns_worker_deployment_version.worker["build-1"]
  create  temporalns_worker_deployment_version.worker["build-2"]
  2 to create, 1 to update, 0 to delete
Ready to apply upgrade-build-2.tfplan.
```

### 6. Upgrade while the Schedule runs

Unpause the Schedule and see a run finish on `build-1`. If its Worker has scaled
to zero, this includes another cold start.

```bash
temporal schedule toggle --schedule-id "$(terraform output -raw schedule_id)" --unpause &&
python3 rollout.py wait-run build-1
```

Register and promote `build-2`:

```bash
terraform apply upgrade-build-2.tfplan
```

Registering `build-2` makes Temporal start its Worker. Because `build-1` is busy,
Temporal refuses to move the route until that Worker is polling. The provider
waits for it, for up to five minutes, while `build-1` keeps serving the Schedule.
It usually takes 30 to 90 seconds, and Terraform keeps printing:

```text
temporalns_worker_deployment_current.worker: Still modifying... [00m20s elapsed]
```

Wait for `build-2` to do real work:

```bash
python3 rollout.py wait-run build-2
```

Its first line shows Current is already `build-2`. That label only says where
new Workflows go. The upgrade is working once a Workflow has completed on
`build-2`:

```text
  BuildID          build-2
  Message          Hello from the second release
```

### 7. Watch build-1 drain

```bash
python3 rollout.py wait-drained build-1
```

`build-1` is `draining` until Temporal confirms that no open Workflows are pinned
to it. This takes about three minutes, even when the open count is 0. The command
ends at `drained`.

Pause the Schedule so the Worker can scale back to zero, then check the result:

```bash
temporal schedule toggle --schedule-id "$(terraform output -raw schedule_id)" --pause &&
python3 rollout.py status
```

Later Terraform applies leave the Schedule paused or running as you set it.
`build-1` stays registered, so you can roll back with
`python3 rollout.py stage build-1` and a new plan.

## If something goes wrong

### An apply stopped partway

Terraform keeps what it already created, and the saved plan can't be used again.
Run the plan block from the same step again, then apply the new plan. It should
list only the remaining resources. This is also the fix for `Saved plan is stale`.

If the error mentions `iam.serviceAccounts.getAccessToken` or `PermissionDenied`,
wait a few minutes before you plan again. If it keeps failing, compare
`temporal_impersonator_service_account_emails` with the list in Temporal Cloud.

If the error says `build-2` is `missing active task queues`, its Worker didn't
start polling in time. Read its logs as shown below, then plan and apply again.

### A run keeps waiting for a Worker

After about three minutes, read that build's Worker logs. This example reads
`build-2`. No output means its Worker hasn't started.

```bash
gcloud logging read \
  "resource.type=\"cloud_run_worker_pool\" AND textPayload:\"$(terraform output -raw deployment_name)\" AND textPayload:\"BuildID build-2\"" \
  --project="$GOOGLE_PROJECT" --freshness=30m --limit=20 --format='value(timestamp,textPayload)'
```

### Temporal says the request is unauthorized

The terminal has a key for another Namespace. Source `env.sh` again.

## Tear down

```bash
terraform plan -destroy -input=false -out=destroy.tfplan
```

```bash
terraform apply destroy.tfplan
```

Temporal won't delete a version until it has drained and its Workers have
stopped. The provider waits up to five minutes. If that runs out, run both
commands again. The images and the Secret Manager secret stay.

## One-time setup

You need [mise](https://mise.jdx.dev), Docker, and a Google Cloud project with
billing. Enable the Cloud Run, Artifact Registry, Secret Manager, IAM, and IAM
Service Account Credentials APIs, and create a Docker repository in Artifact
Registry.

1. Install the versions pinned in [`mise.toml`](mise.toml), then load them:

   ```bash
   cd ~/workspace/temporalns-examples/terraform/cloud-run && mise trust && mise install
   ```

   ```bash
   source ~/workspace/temporalns-examples/terraform/cloud-run/env.sh
   ```

2. Install the providers from the Terraform Registry.

   ```bash
   terraform init -input=false
   ```

3. Sign in to Google twice. The first sign-in is for `gcloud` and Docker, the
   second is for Terraform.

   ```bash
   gcloud auth login && gcloud auth configure-docker us-central1-docker.pkg.dev
   ```

   ```bash
   gcloud auth application-default login
   ```

4. Create the inputs file, fill it in, and source `env.sh` again.

   ```bash
   cp -n terraform.tfvars.json.example terraform.tfvars.json
   ```

| Input | Value |
| --- | --- |
| `google_project_id`, `google_region` | Where the Worker Pools run. For example, `my-project` in `us-central1`. |
| `temporal_namespace`, `temporal_address` | A GCP-hosted Temporal Cloud Namespace and its gRPC endpoint, including the port. |
| `google_secret_manager_secret_name` | The name of the secret that holds a Namespace API key with write access. Keep the key itself out of this file. |
| `temporal_impersonator_service_account_emails` | Temporal Cloud's service accounts. See below. |
| `worker_images` | Replace `my-project/workers/temporal` with your repository and image name. Staging fills in the digest. |

To find the service accounts, open the Namespace in Temporal Cloud and go to
**Workers → Create Worker Deployment → Google Cloud Run**. Under **Access**, expand
**Don't have a service account yet? Create one** and copy
`impersonator_service_account_emails` from the template. Leave the form without
submitting it, since Terraform creates the Deployment.

[Temporal's Cloud Run IAM setup](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/cloud-run#3-grant-temporal-permission-to-manage-the-worker-pool-cloud-only) ·
[Worker Versioning on Cloud Run](https://docs.temporal.io/serverless-workers/cloud-run#worker-versioning) ·
[Google's walkthrough and troubleshooting](https://codelabs.developers.google.com/codelabs/cloud-run/deploy-temporal-serverless-worker-cloud-run?hl=en#6)
