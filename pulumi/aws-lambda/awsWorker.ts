import * as crypto from "crypto";
import * as fs from "fs";
import * as pulumi from "@pulumi/pulumi";
import * as aws from "@pulumi/aws";
import * as random from "@pulumi/random";

// Published by Temporal for its Cloud Worker Controllers.
const temporalCloudInvocationRoles = [
    "arn:aws:iam::902542641901:role/wci-lambda-invoke",
    "arn:aws:iam::160190466495:role/wci-lambda-invoke",
    "arn:aws:iam::819232936619:role/wci-lambda-invoke",
    "arn:aws:iam::829909441867:role/wci-lambda-invoke",
    "arn:aws:iam::354116250941:role/wci-lambda-invoke",
];

export interface ExistingInvocationRole {
    arn: string;
    externalId: string;
}

export interface AwsLambdaWorkerArgs {
    deploymentName: pulumi.Input<string>;
    taskQueue: pulumi.Input<string>;
    buildId: string;
    temporalAddress: string;
    temporalNamespace: string;
    packagePath: string;
    temporalMode?: "cloud" | "self_hosted";
    temporalServerRoleArn?: string;
    existingInvocationRole?: ExistingInvocationRole;
    temporalApiKeySecretArn?: string;
    /** Maximum simultaneous invocations across Lambda versions. -1, the default, leaves concurrency unreserved. */
    reservedConcurrentExecutions?: number;
}

/**
 * AwsLambdaWorker publishes a Lambda version of the Worker and the IAM role Temporal assumes to invoke it.
 *
 * Resources that depend on this component wait for the invoke policy, because Temporal checks invoke
 * access when it creates the Worker Deployment Version.
 */
export class AwsLambdaWorker extends pulumi.ComponentResource {
    public readonly lambdaFunctionArn: pulumi.Output<string>;
    public readonly invocationRoleArn: pulumi.Output<string>;
    public readonly externalId: pulumi.Output<string>;
    public readonly taskQueue: pulumi.Output<string>;

    constructor(name: string, args: AwsLambdaWorkerArgs, opts?: pulumi.ComponentResourceOptions) {
        super("temporalns-examples:aws:LambdaWorker", name, {}, opts);
        const mode = args.temporalMode ?? "cloud";
        validate(args, mode);
        const parent = { parent: this };

        const logGroup = new aws.cloudwatch.LogGroup(`${name}-logs`, {
            name: pulumi.interpolate`/aws/lambda/${args.deploymentName}`,
            retentionInDays: 7,
        }, parent);

        // Lambda assumes this role to write Worker logs and read the Cloud API key.
        const executionRole = new aws.iam.Role(`${name}-execution`, {
            name: pulumi.interpolate`${args.deploymentName}-execution`,
            assumeRolePolicy: JSON.stringify({
                Version: "2012-10-17",
                Statement: [{ Effect: "Allow", Action: "sts:AssumeRole", Principal: { Service: "lambda.amazonaws.com" } }],
            }),
        }, parent);

        const executionPolicy = new aws.iam.RolePolicy(`${name}-execution`, {
            name: "worker-logs-and-credentials",
            role: executionRole.name,
            policy: logGroup.arn.apply(logGroupArn => JSON.stringify({
                Version: "2012-10-17",
                Statement: [
                    { Effect: "Allow", Action: ["logs:CreateLogStream", "logs:PutLogEvents"], Resource: `${logGroupArn}:*` },
                    ...(args.temporalApiKeySecretArn
                        ? [{ Effect: "Allow", Action: "secretsmanager:GetSecretValue", Resource: args.temporalApiKeySecretArn }]
                        : []),
                ],
            })),
        }, parent);

        const fn = new aws.lambda.Function(`${name}-function`, {
            name: args.deploymentName,
            code: new pulumi.asset.FileArchive(args.packagePath),
            sourceCodeHash: crypto.createHash("sha256").update(fs.readFileSync(args.packagePath)).digest("base64"),
            role: executionRole.arn,
            runtime: "provided.al2023",
            handler: "bootstrap",
            architectures: ["x86_64"],
            memorySize: 256,
            timeout: 60,
            reservedConcurrentExecutions: args.reservedConcurrentExecutions ?? -1,
            // Publish an immutable version so the Build ID can refer to a qualified ARN.
            publish: true,
            environment: {
                variables: {
                    TEMPORAL_ADDRESS: args.temporalAddress,
                    TEMPORAL_NAMESPACE: args.temporalNamespace,
                    TEMPORAL_TASK_QUEUE: args.taskQueue,
                    TEMPORAL_DEPLOYMENT_NAME: args.deploymentName,
                    TEMPORAL_BUILD_ID: args.buildId,
                    ...(args.temporalApiKeySecretArn ? { TEMPORAL_API_KEY_SECRET_ARN: args.temporalApiKeySecretArn } : {}),
                },
            },
        }, { ...parent, dependsOn: [executionPolicy] });

        if (args.existingInvocationRole) {
            this.invocationRoleArn = pulumi.output(args.existingInvocationRole.arn);
            this.externalId = pulumi.secret(args.existingInvocationRole.externalId);
        } else {
            // Generated once and kept in state across Worker releases.
            const externalId = new random.RandomUuid(`${name}-external-id`, {}, parent);
            const principals = mode === "cloud" ? temporalCloudInvocationRoles : [args.temporalServerRoleArn!];

            // Temporal assumes this role with the External ID registered for the Worker version.
            const invocationRole = new aws.iam.Role(`${name}-invocation`, {
                name: pulumi.interpolate`${args.deploymentName}-invocation`,
                description: "The role Temporal Cloud uses to invoke Lambda functions for Serverless Workers",
                maxSessionDuration: 3600,
                assumeRolePolicy: externalId.result.apply(id => JSON.stringify({
                    Version: "2012-10-17",
                    Statement: [{
                        Effect: "Allow",
                        Principal: { AWS: principals },
                        Action: "sts:AssumeRole",
                        Condition: { StringEquals: { "sts:ExternalId": id } },
                    }],
                })),
            }, parent);

            const invokePolicy = new aws.iam.RolePolicy(`${name}-invoke`, {
                name: "Temporal-Cloud-Lambda-Invoke-Permissions",
                role: invocationRole.id,
                policy: fn.arn.apply(arn => JSON.stringify({
                    Version: "2012-10-17",
                    // Keep earlier versions invokable for Workflows pinned to them.
                    Statement: [{ Effect: "Allow", Action: ["lambda:InvokeFunction", "lambda:GetFunction"], Resource: [`${arn}:*`] }],
                })),
            }, parent);

            // Release the role ARN only after the invoke policy is attached.
            this.invocationRoleArn = pulumi.all([invocationRole.arn, invokePolicy.id]).apply(([arn]) => arn);
            this.externalId = pulumi.secret(externalId.result);
        }

        this.lambdaFunctionArn = fn.qualifiedArn;
        this.taskQueue = pulumi.output(args.taskQueue);
        this.registerOutputs({
            lambdaFunctionArn: this.lambdaFunctionArn,
            invocationRoleArn: this.invocationRoleArn,
            externalId: this.externalId,
            taskQueue: this.taskQueue,
        });
    }
}

function validate(args: AwsLambdaWorkerArgs, mode: string): void {
    if (!fs.existsSync(args.packagePath)) {
        throw new Error(`Build ${args.packagePath} with make lambda from the repository root before deploying.`);
    }
    if (mode === "cloud" && !args.temporalApiKeySecretArn) {
        throw new Error("Temporal Cloud requires temporalApiKeySecretArn for the Lambda Worker's API key.");
    }
    const createsSelfHostedRole = mode === "self_hosted" && !args.existingInvocationRole;
    if (createsSelfHostedRole !== Boolean(args.temporalServerRoleArn)) {
        throw new Error("Set temporalServerRoleArn when the stack creates the invocation role in self_hosted mode. Omit it otherwise.");
    }
}
