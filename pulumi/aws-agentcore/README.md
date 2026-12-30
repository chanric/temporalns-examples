# Register an Amazon Bedrock AgentCore Worker with Pulumi

To deploy the Worker, Runtime, IAM roles, and Schedule together, use the
[full AgentCore example](../aws-agentcore-full/README.md).

[index.ts](index.ts) creates a Temporal Worker Deployment, registers an
existing AgentCore Runtime endpoint for one Build ID, and makes it Current.
Use the [same Temporal Namespace and AWS prerequisites](../../terraform/aws-agentcore/README.md#prerequisites)
as the Terraform example. Wait for the endpoint to reach `READY` before
running `pulumi up`. Choose one tool to manage a given Deployment.

To use AgentCore in your own project, [add the provider from the Registry](../README.md#add-temporal-to-your-project).
For this walkthrough, [clone the examples](../README.md#run-an-example).
You can skip the Terraform CLI.

Install Node.js 22 or later, npm and the Pulumi CLI. From `pulumi/aws-agentcore`,
install the provider pinned in [Pulumi.yaml](Pulumi.yaml) and check the program.

```bash
pulumi install
npm run typecheck
```

After the checks pass, create a local stack.

```bash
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
