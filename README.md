# temporalns examples

These examples use the
[`chanric/temporal-ns`](https://github.com/chanric/terraform-provider-temporal-ns)
provider to register Temporal Worker Deployment Versions and manage Schedules.
The AWS Lambda and Google Cloud Run demos and the standalone Schedule
examples are available in Terraform and Pulumi.

| Directory | Tool | Language |
|---|---|---|
| [`terraform/aws-lambda`](terraform/aws-lambda/README.md) | Terraform | HCL |
| [`pulumi/aws-lambda`](pulumi/aws-lambda/README.md) | Pulumi, through the Terraform provider bridge | TypeScript |
| [`terraform/cloud-run`](terraform/cloud-run/README.md) | Terraform | HCL |
| [`pulumi/cloud-run`](pulumi/cloud-run/README.md) | Pulumi, through the Terraform provider bridge | TypeScript |
| [`terraform/schedules`](terraform/schedules/README.md) | Terraform | HCL |
| [`pulumi/schedules`](pulumi/schedules/README.md) | Pulumi, through the Terraform provider bridge | TypeScript |

The provider is written once, in Go, as a Terraform provider. Pulumi generates
its TypeScript SDK from the provider binary's schema, so the Pulumi examples
need no provider code of their own. Each directory under `pulumi/` is its own
Pulumi project with its own stacks and generated SDK.

- `worker/` holds the shared Go Workflow and the Lambda and Cloud Run Worker entry points.
- `demo.py` runs the AWS Lambda walkthrough against the Terraform or Pulumi stack.
- `rollout.py` in each Cloud Run directory stages builds and follows the rollout.
- `parity/compare.py` checks that both stacks manage the same resources.

## Prerequisites

Each example's README lists what it needs. The Terraform examples install the
`0.2.x` release line from the
[Terraform Registry](https://registry.terraform.io/providers/chanric/temporal-ns/0.2.0).
For Pulumi, `make pulumi-sdk` downloads `0.2.0` from GitHub by default.

To try a local provider checkout:

- **Terraform:** follow the provider's
  [local build steps](https://github.com/chanric/terraform-provider-temporal-ns#run-a-local-build).
- **Pulumi:** run `make pulumi-sdk PROVIDER_DIR=<path>`, relative to the repo root
  or absolute.

## Build

Run `make` from the repo root:

| Target | Builds |
| --- | --- |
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
It doesn't compare attribute values. The Cloud Run example works the same way
with its own directories and plan file.

## License

[MIT](LICENSE)
