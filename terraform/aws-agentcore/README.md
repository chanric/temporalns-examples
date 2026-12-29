# Register an Amazon Bedrock AgentCore Worker with Terraform

**Preview.** [Set up the local provider mirror](../../README.md#agentcore-preview) before running `terraform init`.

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
- Use Terraform 1.6 or later.

## Register the Worker

Run from `terraform/aws-agentcore`.

```bash
terraform init
cp terraform.tfvars.example terraform.tfvars
```

Set the Temporal address, Namespace, endpoint ARN and invocation role ARN in
`terraform.tfvars`. Use a new Deployment name and match the Deployment name
and Build ID configured in the Worker. Export `TF_VAR_external_id` with the
role's External ID. For Temporal Cloud, also export `TEMPORAL_API_KEY`.

Configure the Temporal CLI for the same Namespace. Before promotion the
provider waits up to five minutes for the Worker to register a Task Queue.

```bash
terraform validate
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
