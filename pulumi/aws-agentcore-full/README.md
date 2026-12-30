# Deploy a Temporal Worker on Amazon Bedrock AgentCore with Pulumi

[index.ts](index.ts) deploys the Worker ZIP, S3 bucket, IAM roles, Runtime,
named endpoint, Temporal Worker Deployment, Current version, and paused
Schedule. To connect an existing endpoint, use the
[registration example](../aws-agentcore/README.md).

To use AgentCore in your own project, [add the provider from the Registry](../README.md#add-temporal-to-your-project).
For this walkthrough, [clone the examples](../README.md#run-an-example).
You can skip the Terraform CLI.

Install Node.js 22 or later, npm, the Pulumi CLI, Go 1.26 or later, Make,
`zip` and Python 3. Go builds the Worker ZIP. Pulumi downloads the provider
pinned in [Pulumi.yaml](Pulumi.yaml).

Follow the [AWS and Temporal prerequisites](../../terraform/aws-agentcore-full/README.md#prerequisites).
Export `AWS_PROFILE`. For Cloud, also export `TEMPORAL_API_KEY`.

Use an AWS-hosted Namespace with AgentCore enabled. [Temporal's Cloud guide](https://docs.temporal.io/production-deployment/worker-deployments/serverless-workers/agentcore#prerequisites)
lists Temporal CLI 1.10.2 or later. The Worker connects directly
to Cloud over TLS. Leave `selfHosted` unset. No EC2 host or Session Manager
port forward is needed. Use the same Namespace for both credentials. Pulumi
reads the operator key from the environment and the Worker reads its key
from the Secrets Manager ARN in the stack config.

From `pulumi/aws-agentcore-full`, build the Worker and generate the SDK.

```bash
make -C ../.. agentcore
pulumi install
npm run typecheck
```

After the checks pass, create a local stack.

```bash
pulumi login --local
cp Pulumi.example.yaml Pulumi.dev.yaml
pulumi stack init dev
```

Fill in `Pulumi.dev.yaml` with your account ID, region, Namespace address
and ID, Build ID, and the Cloud secret ARN. Keep the ZIP in place until cleanup.

## Deploy and verify

```bash
pulumi preview
pulumi up
python3 ../../demo.py agentcore --tool pulumi
```

The [check](../../terraform/aws-agentcore-full/README.md#what-the-check-does)
triggers the paused Schedule once. It checks the returned Build ID and
the Deployment name and Build ID recorded for every completed Workflow Task.
It then runs `pulumi preview --refresh --expect-no-changes`.

### Verify startup from zero

Registration can leave a Worker polling for the first run. Keep the Schedule
paused and the Runtime idle for six minutes, longer than its five-minute
session limit. Then trigger a second run.

```bash
sleep 360
python3 ../../demo.py agentcore --tool pulumi
```

Compare the two run IDs. In CloudWatch, check the `Invocations` metric in
`AWS/Bedrock-AgentCore` for this Runtime and its `worker` endpoint. Look for
a new invocation at the second trigger after the idle interval. Calling the
Runtime manually during the test would make the result ambiguous.

## Clean up

Run `pulumi destroy` even if registration failed. Allow several minutes for
the Worker to stop polling and the version to drain. Destroy this single-build example
before deploying another build. The preview fails if the ZIP or Build ID
changes. The Namespace and existing secret remain. If a check timed out or
you want to remove the logs, see
[Clean up](../../terraform/aws-agentcore-full/README.md#clean-up).

## Optional private server configuration

For a [private test server](../../terraform/aws-agentcore-full/README.md#private-test-server),
follow the same networking and IAM steps. Replace `temporalApiKeySecretArn`
under `config` with the following setting. Use the private address as seen
by the Worker and the same server's client address for `temporalAddress`.

```yaml
  temporalns-aws-agentcore-full:selfHosted:
    workerAddress: "10.0.0.10:7233"
    serverRoleArn: "arn:aws:iam::123456789012:role/temporal-server"
    subnets: [subnet-a, subnet-b]
    securityGroups: [sg-worker]
```
