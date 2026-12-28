# Deploy a Temporal Worker on Amazon Bedrock AgentCore with Terraform

Use this example for a single Worker build. If you already have a Runtime
endpoint and invocation role, use the [registration example](../aws-agentcore/README.md).
The [Pulumi project](../../pulumi/aws-agentcore-full/README.md) deploys the same resources.

[main.tf](main.tf) uploads a ZIP to a private S3 bucket, deploys a Runtime
and named endpoint, and registers that endpoint with a new Temporal Worker
Deployment. [iam.tf](iam.tf) gives the Runtime access to the ZIP and, for
Cloud, one secret. A separate role lets Temporal invoke the endpoint using a
generated External ID. The trust policy uses the Worker Controller roles
in [Temporal's AgentCore guide](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/agentcore).

## Prerequisites

Choose Temporal Cloud or the [private test server](#private-test-server)
below. Both paths deploy the Worker on AWS. The example assumes an existing
Temporal service.

- For Cloud, an AWS-hosted Temporal Cloud Namespace with AgentCore pre-release access.
  Export `TEMPORAL_API_KEY` for the provider and Temporal CLI.
- An AWS profile with access to create S3, IAM, and AgentCore resources
  and pass the execution role. Export `AWS_PROFILE` for your sandbox.
- For Cloud, an existing Secrets Manager secret in the Runtime's region with JSON
  `{"apiKey":"<worker-api-key>"}`. Give the Worker access to the same
  Namespace. Only the ARN goes in the stack configuration. Encrypt the secret
  with the default `aws/secretsmanager` key. The Worker role can't decrypt a
  secret that uses a customer managed key.
- Go 1.26+, Make, zip, Python 3, Terraform 1.6+, and the Temporal CLI.
  Set `PROVIDER_DIR` to an absolute path to a checkout of
  [the provider preview branch](https://github.com/chanric/terraform-provider-temporal-ns/tree/preview/agentcore)
  with AgentCore support. Release 0.1.0 predates this feature.

## Private test server

Use this path if the Cloud Namespace rejects `aws-agentcore` during version
registration. Follow [Temporal's self-hosted setup](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/agentcore/self-hosted-setup)
to enable the Worker Controller and `aws-agentcore`. Allow the server IAM
role to assume the generated invocation role (name prefix `agentcore-invoke-`).
The server needs outbound access to AWS STS and AgentCore.

This path uses plaintext gRPC without authentication. Use an isolated VPC
with access to the server port restricted to the Worker security group and
your test client. Follow the [AgentCore VPC instructions](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/agentcore-vpc.html)
for supported subnets, security groups, and access to the code package via S3.

For an ephemeral test, run this command on an isolated host with that role
and `AWS_REGION` set. The test used Temporal CLI 1.10.0 (Server 1.32.2).
Stop the server only after destroying the stack. The dev server stores its
state in memory.

```bash
temporal server start-dev --headless --ip 0.0.0.0 --port 7233 \
  --dynamic-config-value workercontroller.enabled=true \
  --dynamic-config-value 'workercontroller.compute_providers.enabled=["aws-agentcore"]'
```

Unset `TEMPORAL_API_KEY` and `TEMPORAL_TLS`. Replace the
`temporal_api_key_secret_arn` entry in `terraform.tfvars.json` with this
configuration, substituting your own values. Set `temporal_address` to the
same server as seen by Terraform and the CLI, for example
`127.0.0.1:27485` through an SSM port forward. Set `temporal_namespace`
to the test Namespace.

```json
{
  "self_hosted": {
    "worker_address": "10.0.0.10:7233",
    "server_role_arn": "arn:aws:iam::123456789012:role/temporal-server",
    "subnets": ["subnet-a", "subnet-b"],
    "security_groups": ["sg-worker"]
  }
}
```

## Deploy

Run from `terraform/aws-agentcore-full`. Initialize the AWS and Random
providers before enabling the local Temporal provider override.

```bash
make -C ../.. agentcore
cp terraform.tfvars.json.example terraform.tfvars.json
terraform init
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
```

Fill in `terraform.tfvars.json` with the account ID, region, Namespace
address and ID, Build ID, and either the secret ARN or the private server
settings. Keep the ZIP in place until cleanup.

```bash
terraform validate
terraform plan
terraform apply
python3 ../../demo.py agentcore --tool terraform
```

AWS prepares the Runtime and endpoint separately. In the VPC test, the
Runtime took about ten minutes and the endpoint took four more. If only the Temporal registration fails, the AWS resources still
exist. Run `terraform destroy` before switching to another Namespace.

## What the check does

The check confirms the Current build and triggers the paused
[Schedule](schedule.tf) once. It waits for that run of
[TimingWorkflow](../../worker/internal/demo/workflow.go) to complete, checks
the returned Build ID, and runs a second plan to detect drift. The Schedule
stays paused. Each check starts a new Workflow.

Temporal invokes the Worker during registration, so the first check can use a
Worker that is already polling. **Wait six minutes and run the check again** to
confirm that Temporal starts a Worker from zero.

AgentCore starts [main.py](../../worker/cmd/agentcore/main.py), which launches
the ARM64 [Go Worker](../../worker/cmd/agentcore/main.go). On invocation it
polls the Deployment's Task Queue for 30 seconds, long enough for the demo's
five-second timer. Further invocations extend the polling window. The Runtime
can release the session after polling stops. The Worker rejects an invocation
for a different Deployment name or Build ID.

## Clean up

```bash
terraform destroy
unset TF_CLI_CONFIG_FILE
```

Allow several minutes for pollers to stop, the version to drain, and AWS to
delete the Runtime. The existing secret and Namespace stay in place.
Destroy this single-build demo before trying a new build. The plan fails if
the ZIP or Build ID changes, because moving the endpoint to new code can
strand Workflows pinned to the previous version.

If a check timed out, its Workflow can still be running and block the version
from draining. The check prints the Workflow ID and run ID. Terminate that
run, then destroy again. Keep a private test server running until then.

```bash
temporal workflow terminate --workflow-id <workflow-id> --run-id <run-id>
```

AgentCore creates log groups outside this stack. Delete the ones for this
Runtime under `/aws/bedrock-agentcore/runtimes/`.
