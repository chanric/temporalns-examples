# Deploy a Temporal Worker on Amazon Bedrock AgentCore with Pulumi

Use a local build from the [provider preview branch](https://github.com/chanric/terraform-provider-temporal-ns/tree/preview/agentcore).

[index.ts](index.ts) deploys the Worker ZIP, S3 bucket, IAM roles, Runtime,
named endpoint, Temporal Worker Deployment, Current version, and paused
Schedule. To connect an existing endpoint, use the
[registration example](../aws-agentcore/README.md).

Use the [same AWS and Temporal Cloud prerequisites](../../terraform/aws-agentcore-full/README.md#prerequisites)
as the Terraform example. Install Node.js 22+ and the Pulumi CLI in place of
the Terraform CLI. Export `AWS_PROFILE` and `PROVIDER_DIR`. For Cloud, also export `TEMPORAL_API_KEY`.
Use an absolute path for the local provider checkout.

From `pulumi/aws-agentcore-full`, build the Worker and generate the SDK.

```bash
make -C ../.. agentcore
make -C ../.. pulumi-sdk PROVIDER_DIR="$PROVIDER_DIR" PULUMI_EXAMPLES=pulumi/aws-agentcore-full
npm ci
npm run typecheck
pulumi login --local
cp Pulumi.example.yaml Pulumi.dev.yaml
pulumi stack init dev
```

Fill in `Pulumi.dev.yaml` with your account ID, region, Namespace address
and ID, Build ID, and the Cloud secret ARN. Keep the ZIP in place until cleanup.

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

```bash
pulumi preview
pulumi up
python3 ../../demo.py agentcore --tool pulumi
```

The [check](../../terraform/aws-agentcore-full/README.md#what-the-check-does)
triggers one Workflow on the paused Schedule, verifies the returned Build ID,
and runs `pulumi preview --refresh --expect-no-changes`.

The first check can use the Worker that Temporal started during registration.
**Wait six minutes and run the check again** to confirm that Temporal starts a
Worker from zero.

Run `pulumi destroy` to clean up, including after a failed Temporal registration. Allow several minutes for the Worker to
stop polling and the version to drain. Destroy this single-build example
before deploying another build. The preview fails if the ZIP or Build ID
changes. The Namespace and existing secret remain. If a check timed out or
you want to remove the logs, see
[Clean up](../../terraform/aws-agentcore-full/README.md#clean-up).
