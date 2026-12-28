# Register an Amazon Bedrock AgentCore Worker with Terraform

To deploy the Worker, Runtime, IAM roles, and Schedule together, use the
[full AgentCore example](../aws-agentcore-full/README.md).

[main.tf](main.tf) creates a Temporal Worker Deployment, registers an existing
AgentCore Runtime endpoint for one Build ID, and makes the version Current.
The [Pulumi example](../../pulumi/aws-agentcore/README.md) manages the same
resources. Choose one tool per Deployment.

## Prerequisites

- Use an AWS-hosted Temporal Cloud Namespace with AgentCore pre-release access
  or a [self-hosted Temporal server](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/agentcore/self-hosted-setup)
  with the Worker Controller and `aws-agentcore` enabled.
- Follow the [AgentCore deployment guide](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/agentcore)
  to deploy a Worker, publish an endpoint, and set up the invocation role.
  The role must trust Temporal with the configured External ID. Use the
  endpoint ARN ending in `/runtime-endpoint/<name>`. Wait for the endpoint to
  reach `READY` before applying. Temporal invokes it during registration.
- Use Terraform 1.6 or later and a local checkout of
  [the provider preview branch](https://github.com/chanric/terraform-provider-temporal-ns/tree/preview/agentcore)
  with `agent_core` support. The 0.1.0 release predates this feature.

## Register the Worker

Run these commands from `terraform/aws-agentcore`. Set `PROVIDER_DIR` to the
absolute path of your provider checkout.

```bash
mkdir -p "$PROVIDER_DIR/bin"
go -C "$PROVIDER_DIR" build -o bin/terraform-provider-temporal-ns .
export TF_CLI_CONFIG_FILE="$PROVIDER_DIR/bin/agentcore.tfrc"
cat > "$TF_CLI_CONFIG_FILE" <<CONFIG
provider_installation {
  dev_overrides {
    "chanric/temporal-ns" = "$PROVIDER_DIR/bin"
  }
  direct {}
}
CONFIG
cp terraform.tfvars.example terraform.tfvars
```

Set the Temporal address, Namespace, endpoint ARN and invocation role ARN in
`terraform.tfvars`. Use a new Deployment name and match the Deployment name
and Build ID configured in the Worker. Export `TF_VAR_external_id` with the
role's External ID. For Temporal Cloud, also export `TEMPORAL_API_KEY`.

The development override loads the local binary directly. Run these commands
with the Temporal CLI configured for the same Namespace.

```bash
terraform plan
terraform apply
temporal worker deployment describe --name assistant
temporal worker deployment describe-version --deployment-name assistant --build-id build-1
```

Substitute your Deployment name and Build ID if you changed the defaults.
Check that the Current version uses `aws-agentcore` and the `no-sync` scaler.
Start a Workflow registered by your Worker on its Task Queue to check polling.

Run `terraform destroy` to clear the route and remove the Temporal resources.
Deletion waits for pinned Workflows to drain. Manage the Runtime and IAM
roles separately.
