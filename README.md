# temporalns examples

These examples use the
[`chanric/temporal-ns`](https://github.com/chanric/terraform-provider-temporal-ns)
provider to register Temporal Worker Deployment Versions and manage Schedules.
Terraform and Pulumi examples cover AWS Lambda, Amazon Bedrock AgentCore
Runtime, Google Cloud Run, and standalone Schedules.

| Directory | Tool | Language |
|---|---|---|
| [`terraform/aws-lambda`](terraform/aws-lambda/README.md) | Terraform | HCL |
| [`pulumi/aws-lambda`](pulumi/aws-lambda/README.md) | Pulumi, through the Terraform provider bridge | TypeScript |
| [`terraform/aws-agentcore-full`](terraform/aws-agentcore-full/README.md) (deploy and run) | Terraform | HCL |
| [`pulumi/aws-agentcore-full`](pulumi/aws-agentcore-full/README.md) (deploy and run) | Pulumi, through the Terraform provider bridge | TypeScript |
| [`terraform/aws-agentcore`](terraform/aws-agentcore/README.md) (existing endpoint) | Terraform | HCL |
| [`pulumi/aws-agentcore`](pulumi/aws-agentcore/README.md) (existing endpoint) | Pulumi, through the Terraform provider bridge | TypeScript |
| [`terraform/cloud-run`](terraform/cloud-run/README.md) | Terraform | HCL |
| [`pulumi/cloud-run`](pulumi/cloud-run/README.md) | Pulumi, through the Terraform provider bridge | TypeScript |
| [`terraform/schedules`](terraform/schedules/README.md) | Terraform | HCL |
| [`pulumi/schedules`](pulumi/schedules/README.md) | Pulumi, through the Terraform provider bridge | TypeScript |

The provider is written once, in Go, as a Terraform provider. Pulumi generates
its TypeScript SDK from the provider binary's schema, so the Pulumi examples
need no provider code of their own. Each directory under `pulumi/` is its own
Pulumi project with its own stacks and generated SDK.

- `worker/` holds the shared Go Workflow and the Lambda, AgentCore, and Cloud Run Worker entry points.
- `demo.py` runs the Lambda walkthrough and verifies the full AgentCore deployments.
- `rollout.py` in each Cloud Run directory stages builds and follows the rollout.
- `parity/compare.py` checks that both stacks manage the same resources.

## Prerequisites

AgentCore is a preview. Clone the [provider preview branch](https://github.com/chanric/terraform-provider-temporal-ns/tree/preview/agentcore)
and build it locally. The AgentCore READMEs show how to use that build. For the other examples, `terraform init`
installs the provider from the
[Terraform Registry](https://registry.terraform.io/providers/chanric/temporal-ns/latest).
For Pulumi, `make pulumi-sdk` downloads the same release from GitHub.

To try a local provider checkout:

- **Terraform:** follow the provider's
  [local build steps](https://github.com/chanric/terraform-provider-temporal-ns#run-a-local-build).
- **Pulumi:** run `make pulumi-sdk PROVIDER_DIR=<path>`, relative to the repo root
  or absolute.

## Build

Run `make` from the repo root:

| Target | Builds |
| --- | --- |
| `make agentcore` | The ARM64 Worker and Python launcher in `dist/agentcore.zip`. |
| `make lambda` | The Lambda Worker ZIP, `dist/worker.zip`. |
| `make pulumi-sdk` | Each Pulumi example's SDK, from the released provider. Add `PULUMI_EXAMPLES=pulumi/cloud-run` to build one example, or `PROVIDER_VERSION` to use another release. |

## Check parity

Compare the AWS Lambda example's Terraform plan with its Pulumi stack:

```bash
mkdir -p parity/out
terraform -chdir=terraform/aws-lambda show -json demo.tfplan > parity/out/terraform.json
(cd pulumi/aws-lambda && pulumi stack export > ../../parity/out/pulumi.json)
python3 parity/compare.py parity/out/terraform.json parity/out/pulumi.json
```

For a Pulumi stack that isn't deployed yet, use `pulumi preview --json` in
place of `pulumi stack export`. The check compares resource types and counts.
It doesn't compare attribute values. The full AgentCore and Cloud Run examples
work the same way with their own directories and plan files.

## License

[MIT](LICENSE)
