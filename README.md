# Temporal examples for Terraform and Pulumi

Manage Schedules and Worker Deployments in an existing Temporal Namespace
with [`chanric/temporal-ns`](https://registry.terraform.io/providers/chanric/temporal-ns/0.1.0).
Both tools download the compiled provider. You can use it without cloning
the provider repository or building it yourself.

## Use your own project

### Pulumi with TypeScript

Run this command in the directory containing `Pulumi.yaml`.

```bash
pulumi package add terraform-provider registry.terraform.io/chanric/temporal-ns 0.1.0
```

Pulumi generates `@pulumi/temporal-ns` locally. [Create a paused Schedule in TypeScript](pulumi/README.md#add-temporal-to-your-project).

### Terraform

Add [the provider configuration](https://github.com/chanric/terraform-provider-temporal-ns#use-the-provider)
to your project and run `terraform init`.

## Run an example

```bash
git clone https://github.com/chanric/temporalns-examples.git
cd temporalns-examples
```

Start with Schedules to try Temporal locally. The Worker examples create
cloud resources that can incur charges.

| Example | Terraform | Pulumi with TypeScript |
| --- | --- | --- |
| Five paused Schedules | [Schedules](terraform/schedules/README.md) | [Schedules](pulumi/schedules/README.md) |
| A versioned Worker on AWS Lambda | [Lambda](terraform/aws-lambda/README.md) | [Lambda](pulumi/aws-lambda/README.md) |
| A Worker rollout on Google Cloud Run | [Cloud Run](terraform/cloud-run/README.md) | [Cloud Run](pulumi/cloud-run/README.md) |

Each walkthrough lists its prerequisites. The Pulumi examples use
`make pulumi-sdk` to download the published provider and generate
[the examples' `@pulumi/temporalns` package](pulumi/README.md#package-names).

## Repository layout

- `worker/` holds the shared Go Workflow and the Lambda and Cloud Run Worker entry points.
- `demo.py` runs the AWS Lambda walkthrough against the Terraform or Pulumi stack.
- `rollout.py` in each Cloud Run directory stages builds and follows the rollout.
- `parity/compare.py` checks that both stacks manage the same resources.

## Build example artifacts

Run these commands from the repository root.

| Target | Builds |
| --- | --- |
| `make lambda` | The Lambda Worker ZIP, `dist/worker.zip`. |
| `make pulumi-sdk` | Each Pulumi example's SDK, from the released provider. Add `PULUMI_EXAMPLES=pulumi/cloud-run` to build one example, or `PROVIDER_VERSION` to use another release. |

## Test a local provider build

For contributors working on the provider itself, follow the
[Terraform local build steps](https://github.com/chanric/terraform-provider-temporal-ns#run-a-local-build)
or run `make pulumi-sdk PROVIDER_DIR=/path/to/terraform-provider-temporal-ns`
from this repository's root to test a local checkout with Pulumi.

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
