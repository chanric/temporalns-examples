# Temporal examples for Terraform and Pulumi

Manage Schedules and Worker Deployments in an existing Temporal Namespace
with [`chanric/temporal-ns`](https://registry.terraform.io/providers/chanric/temporal-ns/0.2.0).
Both tools download the compiled provider. You can use it without cloning
the provider repository or building it yourself.

**AgentCore preview.** The two AgentCore examples require a [local build](#agentcore-preview) until 0.3.0 is published.

## Use your own project

### Pulumi with TypeScript

Run this command in the directory containing `Pulumi.yaml`.

```bash
pulumi package add terraform-provider registry.terraform.io/chanric/temporal-ns 0.2.0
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
| Deploy an AgentCore Worker and Schedule | [AgentCore](terraform/aws-agentcore-full/README.md) | [AgentCore](pulumi/aws-agentcore-full/README.md) |
| Register an existing AgentCore endpoint | [Register](terraform/aws-agentcore/README.md) | [Register](pulumi/aws-agentcore/README.md) |
| A Worker rollout on Google Cloud Run | [Cloud Run](terraform/cloud-run/README.md) | [Cloud Run](pulumi/cloud-run/README.md) |

Each walkthrough lists its prerequisites. The Pulumi examples use
`make pulumi-sdk` to generate
[the examples' `@pulumi/temporalns` package](pulumi/README.md#package-names).

## Repository layout

- `worker/` holds the shared Go Workflow and the Lambda, AgentCore, and Cloud Run Worker entry points.
- `demo.py` runs the Lambda walkthrough and verifies the full AgentCore deployments.
- `rollout.py` in each Cloud Run directory stages builds and follows the rollout.
- `parity/compare.py` checks that both stacks manage the same resources.

## Build example artifacts

Run these commands from the repository root.

| Target | Builds |
| --- | --- |
| `make agentcore` | The ARM64 Worker and Python launcher in `dist/agentcore.zip`. |
| `make lambda` | The Lambda Worker ZIP, `dist/worker.zip`. |
| `make pulumi-sdk` | The Schedules, Lambda and Cloud Run SDKs from the released provider. Add `PULUMI_EXAMPLES=pulumi/cloud-run` to build one example, or `PROVIDER_VERSION` to use another release. |

## AgentCore preview

From the examples repository root, clone the provider into the ignored
`dist/` directory. Use the same shell for the walkthrough.

```bash
mkdir -p dist
git clone https://github.com/chanric/terraform-provider-temporal-ns.git dist/provider-src
export PROVIDER_DIR="$PWD/dist/provider-src"
```

If you already have a checkout of the provider's main branch, set
`PROVIDER_DIR` to its absolute path instead.

### Terraform preview

Build a local mirror for the two AgentCore examples. Other providers still
come from the Registry.

```bash
mirror="$PWD/dist/mirror"
platform="$(go env GOOS)_$(go env GOARCH)"
target="$mirror/registry.terraform.io/chanric/temporal-ns/0.3.0/$platform"
mkdir -p "$target"
(cd "$PROVIDER_DIR" && go build -o "$target/terraform-provider-temporal-ns_v0.3.0" .)
export TF_CLI_CONFIG_FILE="$PWD/dist/agentcore.tfrc"
cat > "$TF_CLI_CONFIG_FILE" <<EOF
provider_installation {
  filesystem_mirror {
    path = "$mirror"
    include = ["chanric/temporal-ns"]
  }
  direct {
    exclude = ["chanric/temporal-ns"]
  }
}
EOF
```

Continue with [registration](terraform/aws-agentcore/README.md) or the
[full deployment](terraform/aws-agentcore-full/README.md). Use a separate
shell for the stable examples. Keep the local mirror's lockfile changes
out of commits.

### Pulumi preview

Continue with [registration](pulumi/aws-agentcore/README.md) or the
[full deployment](pulumi/aws-agentcore-full/README.md). The local SDK command
in each walkthrough updates `Pulumi.yaml` to use the local binary.
Keep that change local.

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
It doesn't compare attribute values. The full AgentCore and Cloud Run examples
work the same way with their own directories and plan files.

## License

[MIT](LICENSE)
