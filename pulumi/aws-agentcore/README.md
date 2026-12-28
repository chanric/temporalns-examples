# Register an Amazon Bedrock AgentCore Worker with Pulumi

Use a local build from the [provider preview branch](https://github.com/chanric/terraform-provider-temporal-ns/tree/preview/agentcore).

To deploy the Worker, Runtime, IAM roles, and Schedule together, use the
[full AgentCore example](../aws-agentcore-full/README.md).

[index.ts](index.ts) creates a Temporal Worker Deployment, registers an
existing AgentCore Runtime endpoint for one Build ID, and makes it Current.
Use the [same Temporal Namespace and AWS prerequisites](../../terraform/aws-agentcore/README.md#prerequisites)
as the Terraform example. Wait for the endpoint to reach `READY` before
running `pulumi up`. Choose one tool to manage a given Deployment.

Install Go, Node.js 22 or later, and the Pulumi CLI. From
`pulumi/aws-agentcore`, set `PROVIDER_DIR` to the absolute path of a local
provider checkout with `agent_core` support. Build its TypeScript SDK and
create a local stack.

```bash
make -C ../.. pulumi-sdk PROVIDER_DIR="$PROVIDER_DIR" PULUMI_EXAMPLES=pulumi/aws-agentcore
npm ci
npm run typecheck
pulumi login --local
cp Pulumi.example.yaml Pulumi.dev.yaml
pulumi stack init dev
pulumi config set --secret externalId
```

Enter the invocation role's External ID at the prompt. Edit `Pulumi.dev.yaml`
with your Temporal connection settings and the endpoint and invocation role
ARNs. Use a new Deployment name. Match `deploymentName` and `buildId` to
your Worker. For Temporal Cloud, export `TEMPORAL_API_KEY`.

```bash
pulumi preview
pulumi up
temporal worker deployment describe --name assistant
temporal worker deployment describe-version --deployment-name assistant --build-id build-1
```

Use the same Namespace, Deployment name and Build ID in the Temporal CLI.
Check for `aws-agentcore` and the `no-sync` scaler. Run `pulumi destroy` to
remove the Temporal resources after the Workflows drain. Manage the Runtime
and IAM roles separately.
