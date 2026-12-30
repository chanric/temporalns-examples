# Temporal Worker on AWS Lambda, in Pulumi

This is the [`terraform/aws-lambda`](../../terraform/aws-lambda/README.md)
stack written in TypeScript. It creates the same resources and runs the same
walkthrough with `demo.py --tool pulumi`.

For your own project, [add the provider from the Registry](../README.md#add-temporal-to-your-project).
To run this demo, [clone the examples](../README.md#run-an-example).

| File | Contents |
| --- | --- |
| [`index.ts`](index.ts) | Worker Deployment, a version for each registered Build ID, the Current route, and the Schedule. |
| [`awsWorker.ts`](awsWorker.ts) | `AwsLambdaWorker`, which publishes the Lambda version and creates the IAM roles. |
| [`Pulumi.example.yaml`](Pulumi.example.yaml) | Every stack setting, with placeholders. |

## Prerequisites

- Node.js 22 or later, npm, the Pulumi CLI, Go 1.26 or later, Make, Python 3,
  `zip` and `jq`. Go builds the Lambda Worker.
- The AWS CLI and an AWS profile selected with `AWS_PROFILE`.
- A Temporal Cloud Namespace, the Temporal CLI and a Namespace API key.
  Store the key in the `apiKey` field of a Secrets Manager secret in the Lambda
  Region. Export `TEMPORAL_API_KEY` or let `demo.py` read the secret.

The commands below keep state on your machine. A Pulumi Cloud account is optional.

## Create a stack

From `pulumi/aws-lambda`, build the Worker ZIP. Pulumi downloads the provider
pinned in [Pulumi.yaml](Pulumi.yaml) and generates the TypeScript SDK.

```bash
make -C ../.. lambda
pulumi install
npm run typecheck
```

After the checks pass, choose a passphrase for your local stack. The demo
script reads Pulumi output as JSON, so set the passphrase in the shell
before running it. Type your passphrase at the prompt.

```bash
pulumi login --local
printf 'Stack passphrase: '
IFS= read -rs PULUMI_CONFIG_PASSPHRASE
printf '\n'
export PULUMI_CONFIG_PASSPHRASE
```

Create the stack. Replace the placeholders with your account and Namespace
details before running the configuration commands.

```bash
pulumi stack init dev
pulumi config set awsAccountId <12-digit-account-id>
pulumi config set temporalAddress <namespace-endpoint>:7233
pulumi config set temporalNamespace <namespace.account>
pulumi config set --plaintext temporalApiKeySecretArn <existing-secret-arn>
```

The passphrase encrypts secrets in the stack's state, such as the invocation
role's External ID. Save the passphrase for later commands on this stack.
Pulumi flags the secret ARN as a likely secret, so set it with `--plaintext`.

| Setting | Meaning |
| --- | --- |
| `awsAccountId` | Account the AWS provider may deploy to. |
| `awsRegion` | Lambda Region. Defaults to `us-west-2`. |
| `temporalAddress` | Namespace gRPC endpoint. |
| `temporalNamespace` | Namespace name. |
| `temporalApiKeySecretArn` | Secrets Manager secret the Worker reads its API key from. |
| `workerScaling` | Optional JSON with `scaleUpBacklogThreshold` and `scaleUpCooloffMs` for every registered version. |
| `buildId`, `retainedLambdaVersions` | Set by `demo.py release`. |

## Deploy and run build-1

In the same shell, export `AWS_PROFILE` and either `TEMPORAL_API_KEY` or
credentials that can read the Worker secret. Then select the Build ID and
deploy:

```bash
python3 ../../demo.py release --tool pulumi --build-id build-1
python3 ../../demo.py plan --tool pulumi
python3 ../../demo.py apply --tool pulumi
python3 ../../demo.py route --tool pulumi
python3 ../../demo.py trigger --tool pulumi
python3 ../../demo.py verify --tool pulumi
```

`release` sets `buildId` and `retainedLambdaVersions` in the stack config.
`plan` runs `pulumi preview --diff`, and `apply` runs `pulumi up` after
refusing a preview that deletes or replaces resources. The
[stage table](../../terraform/aws-lambda/README.md#deploy-and-run-build-1)
describes every stage. `verify` should print
`Hello from the first release (Build ID build-1)`.

To deploy without `demo.py`, set the Build ID and run Pulumi directly:

```bash
pulumi config set buildId build-1
pulumi up
```

## Ship build-2

Change `releaseMessage` in
[`worker/internal/demo/workflow.go`](../../worker/internal/demo/workflow.go)
to `Hello from the second release`, then:

```bash
make -C ../.. lambda
python3 ../../demo.py release --tool pulumi --build-id build-2
python3 ../../demo.py plan --tool pulumi
python3 ../../demo.py apply --tool pulumi
python3 ../../demo.py route --tool pulumi
python3 ../../demo.py trigger --tool pulumi
python3 ../../demo.py verify --tool pulumi
pulumi stack output worker_versions
```

The preview updates the Lambda, adds a version for `build-2`, and moves the
Current route. `verify` should print the second release's message from Lambda
version 2, and `worker_versions` lists both Build IDs. Without `demo.py`, also
set `retainedLambdaVersions` to keep `build-1` registered, or `pulumi up`
deletes its version:

```bash
pulumi config set --plaintext retainedLambdaVersions \
  "{\"build-1\": \"$(pulumi stack output worker_deployment --json | jq -r .lambda_function_arn)\"}"
pulumi config set buildId build-2
pulumi up
```

## Watch build-1 drain

```bash
python3 ../../demo.py drain --tool pulumi --build-id build-1
```

Temporal reports `build-1` draining once `build-2` is Current, then drained
after several minutes with no open Workflows pinned to it.

## Differences from Terraform

- The bridge renames attributes to Pulumi conventions: `snake_case` becomes
  `camelCase`, and list attributes become plural, so the Schedule's `cron` is
  `crons`.
- Pulumi names the Worker Deployment from its resource name plus random
  characters, such as `worker-f797303`. Terraform gets a
  `worker_deployment_<6 characters>` name from the provider.
- The stack outputs keep Terraform's `snake_case` names, `worker_deployment`,
  `worker_versions`, and `schedule_id`, so `demo.py` reads either stack.
- Each version resource is named `worker-<build ID>`, like Terraform's
  `for_each` key.

## Tear down

```bash
python3 ../../demo.py destroy-plan --tool pulumi
python3 ../../demo.py destroy --tool pulumi
pulumi stack rm dev
```

`destroy-plan` runs `pulumi destroy --preview-only`. `stack rm` deletes the
stack's config and history once its resources are gone.
