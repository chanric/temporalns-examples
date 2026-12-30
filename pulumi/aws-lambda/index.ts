import * as path from "path";
import * as pulumi from "@pulumi/pulumi";
import * as aws from "@pulumi/aws";
import * as temporalns from "@pulumi/temporalns";
import { AwsLambdaWorker } from "./awsWorker";

interface WorkerScaling {
    scaleUpBacklogThreshold?: number;
    scaleUpCooloffMs?: number;
}

const config = new pulumi.Config();
const awsAccountId = config.require("awsAccountId");
const awsRegion = config.get("awsRegion") ?? "us-west-2";
const temporalAddress = config.require("temporalAddress");
const temporalNamespace = config.require("temporalNamespace");
const temporalApiKeySecretArn = config.require("temporalApiKeySecretArn");
const buildId = config.require("buildId");
// Qualified Lambda ARNs, by Build ID, for earlier releases that stay registered.
const retainedLambdaVersions = config.getObject<Record<string, string>>("retainedLambdaVersions") ?? {};
const workerScaling = config.getObject<WorkerScaling>("workerScaling") ?? {};

const awsProvider = new aws.Provider("aws", { region: awsRegion, allowedAccountIds: [awsAccountId] });
// Reads its API key from TEMPORAL_API_KEY.
const temporal = new temporalns.Provider("temporalns", { endpoint: temporalAddress, namespace: temporalNamespace });

// Publish a Lambda version for each Worker build. All builds poll the same Task Queue.
const deployment = new temporalns.WorkerDeployment("worker", {}, { provider: temporal });

const worker = new AwsLambdaWorker("aws-worker", {
    deploymentName: deployment.name,
    taskQueue: deployment.name,
    buildId,
    temporalAddress,
    temporalNamespace,
    temporalApiKeySecretArn,
    reservedConcurrentExecutions: 1,
    packagePath: path.join(__dirname, "..", "..", "dist", "worker.zip"),
}, { providers: [awsProvider] });

// Keep each Build ID mapped to its published Lambda version so pinned Workflows
// can finish on the same code after a rollout.
const lambdaArnByBuildId: Record<string, pulumi.Input<string>> = {
    ...retainedLambdaVersions,
    [buildId]: worker.lambdaFunctionArn,
};
const versions = Object.fromEntries(Object.entries(lambdaArnByBuildId).map(([versionBuildId, lambdaFunctionArn]) => [
    versionBuildId,
    new temporalns.WorkerDeploymentVersion(`worker-${versionBuildId}`, {
        deploymentName: deployment.name,
        buildId: versionBuildId,
        // Temporal uses the Task Queue backlog to decide when to invoke this version.
        scalingGroup: {
            lambdaFunctionArn,
            invocationRoleArn: worker.invocationRoleArn,
            externalId: worker.externalId,
            scaleUpBacklogThreshold: workerScaling.scaleUpBacklogThreshold,
            scaleUpCooloffMs: workerScaling.scaleUpCooloffMs,
        },
    }, { provider: temporal }),
]));

// Route new Workflows to the selected build. Lambda may have no active pollers
// until Temporal invokes the function.
const current = new temporalns.WorkerDeploymentCurrent("worker", {
    deploymentName: versions[buildId].deploymentName,
    buildId: versions[buildId].buildId,
    allowNoPollers: true,
}, { provider: temporal });

// demo.py triggers one run on demand while the daily Schedule stays paused.
// The null argument tells TimingWorkflow to use the scheduled start time.
const schedule = new temporalns.Schedule("timing-demo", {
    scheduleId: pulumi.interpolate`${deployment.name}-timing`,
    workflowId: pulumi.interpolate`${deployment.name}-timing`,
    workflowType: "TimingWorkflow",
    taskQueue: worker.taskQueue,
    workflowArgsJson: JSON.stringify([null]),
    crons: ["0 9 * * *"],
    timeZone: "UTC",
    paused: true,
}, { provider: temporal, dependsOn: [current] });

// Output names match terraform/aws-lambda so demo.py reads either stack.
export const worker_deployment = {
    deployment_name: deployment.name,
    task_queue: worker.taskQueue,
    build_id: buildId,
    lambda_function_arn: worker.lambdaFunctionArn,
};
export const worker_versions = Object.fromEntries(
    Object.entries(versions).map(([versionBuildId, version]) => [versionBuildId, pulumi.unsecret(version.scalingGroup.apply((group) => group?.lambdaFunctionArn))]),
);
export const schedule_id = schedule.scheduleId;
