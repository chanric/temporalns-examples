import { readFileSync } from "node:fs";

const schema = readFileSync(0, "utf8");
if (!schema.trim()) {
    console.error("Could not read the Temporal provider schema. Check the Pulumi error above.");
    process.exit(1);
}

const version = JSON.parse(schema).resources?.["temporalns:index/workerDeploymentVersion:WorkerDeploymentVersion"];
if (!version?.inputProperties?.agentCore || !version.inputProperties.waitForTaskQueues) {
    console.error("These examples need agentCore and waitForTaskQueues. Use chanric/temporal-ns 0.3.0 or later.");
    process.exit(1);
}
