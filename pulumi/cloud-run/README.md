# Temporal Worker on Google Cloud Run, in Pulumi

This is the [`terraform/cloud-run`](../../terraform/cloud-run/README.md) demo
written in TypeScript. It deploys a Temporal Worker to Cloud Run, runs it from a
Schedule, then replaces it with a second build while the Schedule keeps running.

It has its own Worker Deployment, Worker Pools, service accounts, and Schedule, so
it can run next to the Terraform demo. Both use the same Worker images.

| File | Contents |
| --- | --- |
| [`index.ts`](index.ts) | Every resource: IAM, a Worker Pool and Temporal version for each Build ID, the Current route, and the Schedule. |
| [`rollout.py`](rollout.py) | Publishes and stages images, checks a preview, and follows the rollout. |
| [`Pulumi.example.yaml`](Pulumi.example.yaml) | Every stack setting, with placeholders. |

For your own project, [install the provider from the Terraform Registry](../README.md#add-temporal-to-your-project).
The walkthrough below uses the [examples checkout](../README.md#run-an-example).

## Open a terminal

On a new machine, complete [one-time setup](#one-time-setup) first.
In each new terminal, start at the root of your examples checkout and run
the following command. It moves to `pulumi/cloud-run`, loads the pinned tools
and configures the connection for this terminal.

```bash
source ./pulumi/cloud-run/env.sh
```

Every line should say `ok`. A `TODO` line names the fix.

Then see where the demo stands:

```bash
python3 rollout.py status
```

| Status | Continue at |
| --- | --- |
| `The Pulumi stack has no deployed demo` | [Step 1](#1-stage-build-1) |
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

Record its digest in `Pulumi.dev.yaml` as the only build and select it:

```bash
python3 rollout.py stage build-1 --only
```

A digest already recorded for `build-1` stays in place, even if the tag has
moved.

### 2. Check and deploy

```bash
python3 rollout.py check-preview
```

This runs `pulumi preview` and summarizes it. Expect only creates,
`Current: none -> build-1`, `15 to create`, and `Ready to deploy with pulumi up`.

```bash
pulumi up
```

Pulumi shows its own preview. Choose `yes` to deploy. It counts 18 resources
because it includes the stack and its two providers.

Google can take a few minutes to apply new IAM grants. While that happens,
`WorkerDeploymentVersion worker-build-1` stays at `creating`, and the provider
retries for up to three minutes. If the update stops, see
[An update stopped partway](#an-update-stopped-partway).

### 3. Run build-1 from the Schedule

The Schedule is paused, so trigger it once and follow the run:

```bash
temporal schedule trigger --schedule-id "$(pulumi stack output schedule_id)" &&
python3 rollout.py wait-run build-1
```

A Worker takes up to a minute and a half to start from zero, or a few seconds if
it's still up from registration. Until then you see `started, waiting for a Worker`
with the time so far. It ends with the Workflow's result:

```text
  BuildID          build-1
  Message          Hello from the first release
```

## Upgrade to build-2

### 4. Publish and stage build-2

```bash
python3 rollout.py publish build-2 --message "Hello from the second release"
```

Staging adds the `build-2` digest to `Pulumi.dev.yaml`, keeps `build-1`, and sets
`currentBuildId` to `build-2`:

```bash
python3 rollout.py stage build-2
```

### 5. Check the upgrade

```bash
python3 rollout.py check-preview
```

Expect exactly this. `check-preview` fails if the preview is empty, deletes or
replaces anything, or changes the image of a deployed build.

```text
  create  WorkerPool worker-build-2
  create  WorkerDeploymentVersion worker-build-2
  route   Current: build-1 -> build-2
  keep    WorkerDeploymentVersion worker-build-1
  2 to create, 1 to update, 0 to delete
Ready to deploy with pulumi up.
```

### 6. Upgrade while the Schedule runs

Unpause the Schedule and see a run finish on `build-1`. If its Worker has scaled
to zero, this includes another cold start.

```bash
temporal schedule toggle --schedule-id "$(pulumi stack output schedule_id)" --unpause &&
python3 rollout.py wait-run build-1
```

Register and promote `build-2`. Choose `yes` when Pulumi asks:

```bash
pulumi up
```

Registering `build-2` makes Temporal start its Worker. Because `build-1` is busy,
Temporal refuses to move the route until that Worker is polling. The provider
waits for it, for up to five minutes, while `build-1` keeps serving the Schedule.
Until then, `WorkerDeploymentCurrent worker` stays at `updating`.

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
temporal schedule toggle --schedule-id "$(pulumi stack output schedule_id)" --pause &&
python3 rollout.py status
```

Later `pulumi up` runs leave the Schedule paused or running as you set it.
`build-1` stays registered, so you can roll back with
`python3 rollout.py stage build-1`, `check-preview`, and `pulumi up`.

## If something goes wrong

### An update stopped partway

Pulumi keeps what it already created. Run `check-preview` and `pulumi up` again,
which should list only the remaining resources.

If the error mentions `iam.serviceAccounts.getAccessToken` or `PermissionDenied`,
wait a few minutes first. If it keeps failing, compare
`temporalImpersonatorServiceAccountEmails` with the list in Temporal Cloud.

If the error says `build-2` is `missing active task queues`, its Worker didn't
start polling in time. Read its logs as shown below, then deploy again.

### A run keeps waiting for a Worker

After about three minutes, read that build's Worker logs. This example reads
`build-2`. No output means its Worker hasn't started.

```bash
gcloud logging read \
  "resource.type=\"cloud_run_worker_pool\" AND textPayload:\"$(pulumi stack output deployment_name)\" AND textPayload:\"BuildID build-2\"" \
  --project="$GOOGLE_PROJECT" --freshness=30m --limit=20 --format='value(timestamp,textPayload)'
```

### Temporal says the request is unauthorized

The terminal has a key for another Namespace. Source `env.sh` again.

## Tear down

```bash
pulumi destroy
```

Temporal won't delete a version until it has drained and its Workers have
stopped. The provider waits up to five minutes. If that runs out, run the command
again. The images, the Secret Manager secret, and the empty stack with its settings
stay, so you can start over at step 1.

## One-time setup

You need [mise](https://mise.jdx.dev), [Node.js](https://nodejs.org),
[Pulumi](https://www.pulumi.com/docs/iac/download-install/), Docker, Make,
Python 3, `curl`, `unzip`, `shasum` and the Google Cloud project described in the
[Terraform demo's setup](../../terraform/cloud-run/README.md#one-time-setup). You don't
need a Pulumi Cloud account.

1. From the root of your examples checkout, install the versions pinned in
   [`mise.toml`](mise.toml), then load them. `env.sh`
   says `TODO` for the parts below that aren't done yet.

   ```bash
   cd pulumi/cloud-run && mise trust && mise install
   ```

   ```bash
   source ./env.sh
   ```

2. Download the released provider, generate its TypeScript SDK, and install the npm
   packages.

   ```bash
   make -C ../.. pulumi-sdk PULUMI_EXAMPLES=pulumi/cloud-run
   ```

3. Sign in to Google twice. The first sign-in is for `gcloud` and Docker, the
   second is for Pulumi.

   ```bash
   gcloud auth login && gcloud auth configure-docker us-central1-docker.pkg.dev
   ```

   ```bash
   gcloud auth application-default login
   ```

4. Create the settings file and fill it in. Each setting matches the
   [Terraform input](../../terraform/cloud-run/README.md#one-time-setup) of the same
   name.

   ```bash
   cp -n Pulumi.example.yaml Pulumi.dev.yaml
   ```

5. Create the stack, then source `env.sh` again.

   ```bash
   pulumi stack init dev
   ```

`env.sh` keeps the stack's state in `~/.pulumi`, or in `PULUMI_BACKEND_URL` if you set
it. It uses an empty passphrase because the state and settings hold no secrets. The
API key stays in Secret Manager and in the terminal's `TEMPORAL_API_KEY`.

## Differences from Terraform

- `pulumi up` makes its own preview instead of applying a saved plan, so
  `check-preview` runs just before it.
- Pulumi compares your code with its saved state. To pick up changes made outside
  Pulumi, run `pulumi refresh`.
- Pulumi names the Worker Deployment `worker-` plus seven random characters. In
  Terraform the provider generates a `worker_deployment_<6 characters>` name.
- The generated SDK uses `camelCase`, so `cloud_run` becomes `cloudRun`.
