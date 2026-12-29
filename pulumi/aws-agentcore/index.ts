import * as pulumi from "@pulumi/pulumi";
import * as temporalns from "@pulumi/temporalns";

const config = new pulumi.Config();
const provider = new temporalns.Provider("temporalns", {
    endpoint: config.require("temporalAddress"),
    namespace: config.require("temporalNamespace"),
});

const deployment = new temporalns.WorkerDeployment("worker", {
    name: config.require("deploymentName"),
}, { provider });

const version = new temporalns.WorkerDeploymentVersion("worker", {
    deploymentName: deployment.name,
    buildId: config.require("buildId"),
    waitForTaskQueues: true,
    agentCore: {
        endpointArn: config.require("endpointArn"),
        invocationRoleArn: config.require("invocationRoleArn"),
        externalId: config.requireSecret("externalId"),
    },
}, { provider });

new temporalns.WorkerDeploymentCurrent("worker", {
    deploymentName: version.deploymentName,
    buildId: version.buildId,
    allowNoPollers: true,
}, { provider });
