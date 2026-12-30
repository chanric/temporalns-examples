import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import * as path from "node:path";
import * as aws from "@pulumi/aws";
import * as pulumi from "@pulumi/pulumi";
import * as random from "@pulumi/random";
import * as temporalns from "@pulumi/temporalns";

// Deploy one Worker build on AgentCore and give Temporal a named endpoint to invoke.
const config = new pulumi.Config();
const account = config.require("awsAccountId");
const region = config.get("awsRegion") ?? "us-west-2";
const address = config.require("temporalAddress");
const namespace = config.require("temporalNamespace");
const selfHosted = config.getObject<{
    workerAddress: string;
    serverRoleArn: string;
    subnets: string[];
    securityGroups: string[];
}>("selfHosted");
const secretArn = config.get("temporalApiKeySecretArn");
if (!!secretArn === !!selfHosted) {
    throw new Error("Set the Worker API key secret ARN for Temporal Cloud or selfHosted for an isolated test server.");
}
const buildId = config.require("buildId");
const provider = new aws.Provider("aws", { region, allowedAccountIds: [account] });

// For Cloud, the provider reads TEMPORAL_API_KEY. The Worker reads its own key
// from Secrets Manager and needs access to the same Namespace.
const temporal = new temporalns.Provider("temporalns", { endpoint: address, namespace });
const deployment = new temporalns.WorkerDeployment("worker", {}, { provider: temporal });

const zip = path.join(__dirname, "../../dist/agentcore.zip");
const digest = createHash("sha256").update(readFileSync(zip)).digest("hex");
const bucket = new aws.s3.Bucket("temporal-agentcore", {}, { provider });
const code = new aws.s3.BucketObjectv2("worker", {
    bucket: bucket.id,
    key: `worker-${digest}.zip`,
    source: new pulumi.asset.FileAsset(zip),
}, { provider });

const runtimeName = deployment.name.apply(name =>
    "worker_" + createHash("sha256").update(`${name}:${buildId}`).digest("hex").slice(0, 16));

// AgentCore assumes this role to fetch the Worker ZIP and read the Cloud secret.
const execution = new aws.iam.Role("agentcore-worker", {
    assumeRolePolicy: pulumi.jsonStringify({
        Version: "2012-10-17",
        Statement: [{
            Effect: "Allow",
            Action: "sts:AssumeRole",
            Principal: { Service: "bedrock-agentcore.amazonaws.com" },
            Condition: {
                StringEquals: { "aws:SourceAccount": account },
                ArnLike: { "aws:SourceArn": pulumi.interpolate`arn:aws:bedrock-agentcore:${region}:${account}:runtime/${runtimeName}-*` },
            },
        }],
    }),
}, { provider });
const readCodeAndSecret = new aws.iam.RolePolicy("execution", {
    role: execution.name,
    policy: pulumi.jsonStringify({
        Version: "2012-10-17",
        Statement: [
            { Effect: "Allow", Action: "s3:GetObject", Resource: code.arn },
            ...(secretArn ? [{ Effect: "Allow", Action: "secretsmanager:GetSecretValue", Resource: secretArn }] : []),
        ],
    }),
}, { provider });

const runtime = new aws.bedrock.AgentcoreAgentRuntime("worker", {
    agentRuntimeName: runtimeName,
    roleArn: execution.arn,
    agentRuntimeArtifact: {
        codeConfiguration: {
            code: { s3: { bucket: code.bucket, prefix: code.key } },
            // main.py launches the Linux ARM64 Go binary bundled in the ZIP.
            runtime: "PYTHON_3_12",
            entryPoints: ["main.py"],
        },
    },
    networkConfiguration: selfHosted ? {
        networkMode: "VPC",
        networkModeConfig: { subnets: selfHosted.subnets, securityGroups: selfHosted.securityGroups },
    } : { networkMode: "PUBLIC" },
    // These limits govern the AgentCore session. Inside it, each invocation
    // gives the Go Worker another 30 seconds to poll for tasks.
    lifecycleConfigurations: [{ idleRuntimeSessionTimeout: 60, maxLifetime: 300 }],
    // The Worker checks the Deployment name and Build ID on each invocation.
    // The Schedule and Worker share a Task Queue named after the Deployment.
    environmentVariables: {
        TEMPORAL_ADDRESS: selfHosted?.workerAddress ?? address,
        TEMPORAL_NAMESPACE: namespace,
        TEMPORAL_TASK_QUEUE: deployment.name,
        TEMPORAL_DEPLOYMENT_NAME: deployment.name,
        TEMPORAL_BUILD_ID: buildId,
        ...(secretArn ? { TEMPORAL_API_KEY_SECRET_ARN: secretArn } : {}),
    },
}, { provider, dependsOn: [readCodeAndSecret] });

// The endpoint ARN stays stable as configuration changes create new Runtime versions.
const endpoint = new aws.bedrock.AgentcoreAgentRuntimeEndpoint("worker", {
    name: "worker",
    agentRuntimeId: runtime.agentRuntimeId,
    agentRuntimeVersion: runtime.agentRuntimeVersion,
}, { provider });

// Keep the original Build ID and ZIP hash in state. Repointing this endpoint at
// different code could strand Workflows pinned to the original build.
const release = { buildId, packageSha256: digest };
const externalIdResource = new random.RandomUuid("external-id", { keepers: release }, { ignoreChanges: ["keepers"] });
const externalId = pulumi.all([externalIdResource.result, externalIdResource.keepers]).apply(([result, deployed]) => {
    if (deployed?.buildId !== release.buildId || deployed?.packageSha256 !== release.packageSha256) {
        throw new Error("The Build ID or Worker ZIP changed. Run pulumi destroy before deploying another build.");
    }
    return result;
});

// Temporal assumes this role with the same External ID supplied at registration.
const invocation = new aws.iam.Role("agentcore-invoke", {
    assumeRolePolicy: pulumi.jsonStringify({
        Version: "2012-10-17",
        Statement: [{
            Effect: "Allow",
            Action: "sts:AssumeRole",
            // Temporal Cloud's AgentCore invocation template uses these Worker Controller roles.
            Principal: { AWS: selfHosted ? [selfHosted.serverRoleArn] : [
                "arn:aws:iam::902542641901:role/wci-lambda-invoke",
                "arn:aws:iam::160190466495:role/wci-lambda-invoke",
                "arn:aws:iam::819232936619:role/wci-lambda-invoke",
                "arn:aws:iam::829909441867:role/wci-lambda-invoke",
                "arn:aws:iam::354116250941:role/wci-lambda-invoke",
            ] },
            Condition: { StringEquals: { "sts:ExternalId": externalId } },
        }],
    }),
}, { provider });
const invoke = new aws.iam.RolePolicy("invocation", {
    role: invocation.name,
    policy: pulumi.jsonStringify({
        Version: "2012-10-17",
        Statement: [{
            Effect: "Allow",
            Action: ["bedrock-agentcore:GetAgentRuntimeEndpoint", "bedrock-agentcore:InvokeAgentRuntime"],
            Resource: [runtime.agentRuntimeArn, endpoint.agentRuntimeEndpointArn],
        }],
    }),
}, { provider });

// Registration invokes the endpoint, so the invoke policy must already be attached.
const version = new temporalns.WorkerDeploymentVersion("worker", {
    deploymentName: deployment.name,
    buildId,
    agentCore: {
        endpointArn: endpoint.agentRuntimeEndpointArn,
        invocationRoleArn: invocation.arn,
        externalId,
    },
}, { provider: temporal, dependsOn: [invoke] });

// Route new Workflows to this build even when no Worker is polling between sessions.
const current = new temporalns.WorkerDeploymentCurrent("worker", {
    deploymentName: version.deploymentName,
    buildId: version.buildId,
    allowNoPollers: true,
}, { provider: temporal });

// demo.py triggers one run on demand while the daily Schedule stays paused.
// The null argument tells TimingWorkflow to use the scheduled start time.
const schedule = new temporalns.Schedule("timing-demo", {
    scheduleId: pulumi.interpolate`${deployment.name}-timing`,
    workflowId: pulumi.interpolate`${deployment.name}-timing`,
    workflowType: "TimingWorkflow",
    taskQueue: deployment.name,
    workflowArgsJson: JSON.stringify([null]),
    crons: ["0 9 * * *"],
    timeZone: "UTC",
    paused: true,
}, { provider: temporal, dependsOn: [current] });

export const worker_deployment = {
    deployment_name: deployment.name,
    task_queue: deployment.name,
    build_id: buildId,
    endpoint_arn: endpoint.agentRuntimeEndpointArn,
};
export const schedule_id = schedule.scheduleId;
