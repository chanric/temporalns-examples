import * as crypto from "crypto";
import * as gcp from "@pulumi/gcp";
import * as pulumi from "@pulumi/pulumi";
import * as temporalns from "@pulumi/temporalns";

const config = new pulumi.Config();
const googleProjectId = config.require("googleProjectId");
const googleRegion = config.get("googleRegion") ?? "us-central1";
const googleSecretManagerSecretName = config.require("googleSecretManagerSecretName");
const temporalAddress = config.require("temporalAddress");
const temporalNamespace = config.require("temporalNamespace");
const temporalImpersonatorServiceAccountEmails = config.requireObject<string[]>("temporalImpersonatorServiceAccountEmails");
// Image digests by Build ID. Each one gets its own Worker Pool and Temporal version.
const workerImages = config.requireObject<Record<string, string>>("workerImages");
const currentBuildId = config.require("currentBuildId");
validateImages();

// Omits the region, which the provider would look up in the Compute Engine API. Each Worker Pool sets its own location.
const google = { provider: new gcp.Provider("google", { project: googleProjectId }) };
// Reads its API key from TEMPORAL_API_KEY.
const temporal = { provider: new temporalns.Provider("temporalns", { endpoint: temporalAddress, namespace: temporalNamespace }) };

const deployment = new temporalns.WorkerDeployment("worker", {}, temporal);
const taskQueue = deployment.name;
const deploymentSuffix = deployment.name.apply(name => sha256Prefix(name, 8));

// The identity the Worker containers run as.
const runner = new gcp.serviceaccount.Account("runner", {
    accountId: pulumi.interpolate`temporal-runner-${deploymentSuffix}`,
}, google);
const runnerReadsApiKey = new gcp.secretmanager.SecretIamMember("runner-reads-api-key", {
    secretId: googleSecretManagerSecretName,
    role: "roles/secretmanager.secretAccessor",
    member: runner.member,
}, google);

// The identity Temporal Cloud impersonates to resize the Worker Pools.
const invoker = new gcp.serviceaccount.Account("invoker", {
    accountId: pulumi.interpolate`temporal-invoker-${deploymentSuffix}`,
}, google);
const invokerGrants = [
    ...temporalImpersonatorServiceAccountEmails.map(email => new gcp.serviceaccount.IAMMember(`impersonator-${email}`, {
        serviceAccountId: invoker.name,
        role: "roles/iam.serviceAccountTokenCreator",
        member: `serviceAccount:${email}`,
    }, google)),
    new gcp.serviceaccount.IAMMember("invoker-uses-runner", {
        serviceAccountId: runner.name,
        role: "roles/iam.serviceAccountUser",
        member: invoker.member,
    }, google),
    new gcp.projects.IAMMember("invoker-manages-cloud-run", {
        project: googleProjectId,
        role: "roles/run.developer",
        member: invoker.member,
    }, google),
];

// Each pool runs one build. Keep the old pool until its pinned Workflows finish.
const releases = Object.fromEntries(Object.entries(workerImages).map(([buildId, image]) => {
    const pool = new gcp.cloudrunv2.WorkerPool(`worker-${buildId}`, {
        name: pulumi.interpolate`temporal-${deploymentSuffix}-${sha256Prefix(buildId, 10)}`,
        location: googleRegion,
        deletionProtection: false,
        scaling: { manualInstanceCount: 0 },
        template: {
            serviceAccount: runner.email,
            containers: [{
                image,
                envs: [
                    { name: "TEMPORAL_ADDRESS", value: temporalAddress },
                    { name: "TEMPORAL_NAMESPACE", value: temporalNamespace },
                    { name: "TEMPORAL_DEPLOYMENT_NAME", value: deployment.name },
                    { name: "TEMPORAL_BUILD_ID", value: buildId },
                    { name: "TEMPORAL_TASK_QUEUE", value: taskQueue },
                    { name: "TEMPORAL_TLS", value: "true" },
                    {
                        name: "TEMPORAL_API_KEY",
                        valueSource: { secretKeyRef: { secret: googleSecretManagerSecretName, version: "latest" } },
                    },
                ],
            }],
        },
    }, {
        ...google,
        dependsOn: [runnerReadsApiKey],
        // Temporal sets the instance count after deployment.
        ignoreChanges: ["scaling.manualInstanceCount"],
    });

    // Temporal checks its access to the Worker Pool when the version is created.
    const version = new temporalns.WorkerDeploymentVersion(`worker-${buildId}`, {
        deploymentName: deployment.name,
        buildId,
        cloudRun: {
            projectId: googleProjectId,
            region: pool.location,
            workerPool: pool.name,
            invokerServiceAccount: invoker.email,
            minInstances: 0,
            maxInstances: 1,
            initialInstances: 0,
        },
    }, { ...temporal, dependsOn: invokerGrants });

    return [buildId, { pool, version }];
}));

// Switch new Workflows to the selected pool. A pool at zero instances has no pollers.
const current = new temporalns.WorkerDeploymentCurrent("worker", {
    deploymentName: releases[currentBuildId].version.deploymentName,
    buildId: releases[currentBuildId].version.buildId,
    allowNoPollers: true,
}, temporal);

// Pause only on creation so the Schedule can keep running across a rollout.
// The null argument tells TimingWorkflow to use the scheduled start time.
const schedule = new temporalns.Schedule("timing-demo", {
    scheduleId: pulumi.interpolate`${taskQueue}-timing`,
    workflowId: pulumi.interpolate`${taskQueue}-timing`,
    workflowType: "TimingWorkflow",
    taskQueue,
    workflowArgsJson: JSON.stringify([null]),
    intervals: ["15s"],
    startPaused: true,
}, { ...temporal, dependsOn: [current] });

// Output names match terraform/cloud-run.
export const deployment_name = deployment.name;
export const current_worker_pool = releases[currentBuildId].pool.name;
export const schedule_id = schedule.scheduleId;

function sha256Prefix(value: string, length: number): string {
    return crypto.createHash("sha256").update(value).digest("hex").slice(0, length);
}

function validateImages(): void {
    for (const [buildId, image] of Object.entries(workerImages)) {
        if (!/@sha256:[0-9a-f]{64}$/.test(image)) {
            throw new pulumi.RunError(`workerImages["${buildId}"] must be an image digest ending in @sha256:<64 hex characters>.`);
        }
    }
    if (!(currentBuildId in workerImages)) {
        throw new pulumi.RunError(`currentBuildId is ${currentBuildId}, which isn't in workerImages.`);
    }
}
