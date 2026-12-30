import * as pulumi from "@pulumi/pulumi";
import * as temporalns from "@pulumi/temporalns";

const config = new pulumi.Config();
const provider = new temporalns.Provider("temporalns", {
    endpoint: config.require("temporalAddress"),
    namespace: config.require("temporalNamespace"),
});

// Register an existing AgentCore endpoint. The Worker running there must use
// this Deployment name and Build ID.
const deployment = new temporalns.WorkerDeployment("worker", {
    name: config.require("deploymentName"),
}, { provider });

// Temporal invokes the endpoint during registration. The External ID must match
// the condition in the invocation role's trust policy.
const version = new temporalns.WorkerDeploymentVersion("worker", {
    deploymentName: deployment.name,
    buildId: config.require("buildId"),
    agentCore: {
        endpointArn: config.require("endpointArn"),
        invocationRoleArn: config.require("invocationRoleArn"),
        externalId: config.requireSecret("externalId"),
    },
}, { provider });

// Route new Workflows to this build even if the Worker has already scaled to zero.
new temporalns.WorkerDeploymentCurrent("worker", {
    deploymentName: version.deploymentName,
    buildId: version.buildId,
    allowNoPollers: true,
}, { provider });
