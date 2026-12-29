# Temporal Worker on AWS Lambda

This example runs the shared Go `TimingWorkflow` on AWS Lambda.
[`../aws-worker`](../aws-worker) publishes a Lambda version of the Worker and
creates the IAM role Temporal Cloud assumes to invoke it. `chanric/temporal-ns`
creates a Worker Deployment with a generated name, registers each Lambda
version as a Worker Deployment Version, sets the Current Build ID, and creates
a paused 09:00 UTC Schedule.

The Lambda reserves one concurrency slot, so one Worker invocation runs at a
time across all of its published versions. The same stack in Pulumi is in
[`pulumi/aws-lambda`](../../pulumi/aws-lambda/README.md).

Start with the [examples checkout](../../README.md#run-an-example). The provider downloads automatically during `terraform init`.

## Prerequisites

- Go, Python 3, Terraform 1.6 or later, the Temporal CLI, and the AWS CLI.
- An AWS profile for the target account, exported as `AWS_PROFILE`.
- A Temporal Cloud Namespace. Export a Namespace API key as `TEMPORAL_API_KEY`
  for the provider. `demo.py` loads it from the Worker secret when it isn't set.
- A Secrets Manager secret in the Lambda's Region with the Worker API key in
  its `apiKey` JSON field.

[Temporal Lambda deployment guide](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/aws-lambda)

## Configure

Run the commands in this README from this directory. Build the Worker ZIP,
install the providers from the Terraform Registry, then copy the example tfvars
file and fill it in.

```bash
make -C ../.. lambda
terraform init
cp terraform.tfvars.json.example terraform.tfvars.json
```

| Variable | Meaning |
| --- | --- |
| `aws_account_id` | Account the AWS provider may deploy to. |
| `aws_region` | Lambda Region. Defaults to `us-west-2`. |
| `temporal_address` | Namespace gRPC endpoint, such as `my-namespace.a1b2c.tmprl.cloud:7233`. |
| `temporal_namespace` | Namespace name, such as `my-namespace.a1b2c`. |
| `temporal_api_key_secret_arn` | Secrets Manager secret the Worker reads its API key from. |
| `worker_scaling` | Optional `scale_up_backlog_threshold` and `scale_up_cooloff_ms` for every registered version. |

`demo.py release` sets `build_id` and `retained_lambda_versions` in
`release.auto.tfvars.json`, so leave them out of `terraform.tfvars.json`.

## Deploy and run build-1

`demo.py` is at the repo root and runs `terraform` from `PATH`; set
`TERRAFORM` to use another command, such as
`TERRAFORM="mise exec terraform@1.17.3 -- terraform"`.

```bash
python3 ../../demo.py release --build-id build-1
python3 ../../demo.py plan
python3 ../../demo.py apply
python3 ../../demo.py route
python3 ../../demo.py trigger
python3 ../../demo.py verify
```

| Stage | What it does |
| --- | --- |
| `release` | Selects the Build ID for `dist/worker.zip` and keeps every earlier Build ID registered to its Lambda version. |
| `plan` | Saves a plan, from the published Lambda version through Temporal registration, routing, and the Schedule. |
| `apply` | Refuses a plan that deletes or replaces resources, or that moves an existing Build ID to another Lambda version, then applies it. |
| `route` | Checks that the new Build ID is Current in Temporal. |
| `trigger` | Triggers the paused Schedule once. |
| `verify` | Waits for the Workflow, prints its message and Build ID, and finds the Lambda version's log event for the run. |
| `drain` | Prints an earlier Build ID's drainage status and running pinned Workflows until Temporal reports it drained. |

The first plan creates the Lambda and its log group, the execution and
invocation roles with their policies, the Worker Deployment, the version for
`build-1`, the Current route, and the Schedule. `verify` should print
`Hello from the first release (Build ID build-1)`.
`python3 ../../demo.py all` runs plan through verify, then checks that the next plan
is clean.

## Ship build-2

The Build ID is chosen per release, not derived from the code. `release`
writes it to `release.auto.tfvars.json`. Terraform sets it as
`TEMPORAL_BUILD_ID` on the new Lambda version and uses the same ID to
register the Temporal version, so the Worker and its registration always
agree. In CI, use an immutable release ID such as the commit SHA that built
the ZIP.

Change `releaseMessage` in
[`worker/internal/demo/workflow.go`](../../worker/internal/demo/workflow.go)
to `Hello from the second release`, then:

```bash
make -C ../.. lambda
python3 ../../demo.py release --build-id build-2
python3 ../../demo.py plan
python3 ../../demo.py apply
python3 ../../demo.py route
python3 ../../demo.py trigger
python3 ../../demo.py verify
```

The plan updates the Lambda, which publishes version 2, adds the Temporal
version for `build-2`, and moves the Current route. `verify` should print
`Hello from the second release (Build ID build-2)` from Lambda version 2.
`build-1` stays registered to Lambda version 1, so Workflows pinned to it can
finish there. `terraform output worker_versions`
lists both.

## Watch build-1 drain

```bash
python3 ../../demo.py drain --build-id build-1
```

Temporal marks `build-1` draining when the Current route moves away and
drained once no open Workflows are pinned to it. It checks drainage every few
minutes, so drained can take several minutes even with nothing running.
`TimingWorkflow` finishes in about five seconds, so a run started on
`build-1` is usually done before the cutover.

## Tear down

Save and review the destroy plan before applying it. Removing a version waits
up to five minutes for it to drain and its pollers to stop. Rerun both
commands if the wait expires.

```bash
python3 ../../demo.py destroy-plan
python3 ../../demo.py destroy
```

The Worker API key secret is an input to this example and keeps its own
lifecycle.
