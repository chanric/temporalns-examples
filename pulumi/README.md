# Use Temporal with Pulumi and TypeScript

To add Temporal to your own project, you need the [Pulumi CLI](https://www.pulumi.com/docs/iac/download-install/),
Node.js and npm. Pulumi downloads the compiled [Temporal Namespace provider](https://registry.terraform.io/providers/chanric/temporal-ns/0.3.0).
You only need the provider address. No source checkout, Terraform CLI or Go build is required.

Already cloned this repository? [Run one of the examples](#run-an-example).

## Add Temporal to your project

Starting from an empty directory? Run `pulumi new typescript` and follow the
prompts to create a project and stack. If you already have a TypeScript project,
open the directory containing `Pulumi.yaml`.

Run this once per project.

```bash
pulumi package add terraform-provider registry.terraform.io/chanric/temporal-ns 0.3.0
```

The explicit hostname selects the Terraform Registry. Pulumi reads the
provider's schema, generates a TypeScript SDK in `sdks/temporal-ns` and adds
`"@pulumi/temporal-ns": "file:sdks/temporal-ns"` to `package.json`.
The import below resolves to that directory. No separate npm download is needed.

### Create a paused Schedule

Start a [local Temporal server](https://docs.temporal.io/cli/server#start-dev)
with `temporal server start-dev`. In a new project, replace the contents of
`index.ts` with this example.

```typescript
import * as temporalNs from "@pulumi/temporal-ns";

const provider = new temporalNs.Provider("local", {
    endpoint: "localhost:7233",
    namespace: "default",
    apiKey: "",
});

new temporalNs.Schedule("hourly", {
    scheduleId: "hourly",
    workflowId: "hourly-greeting",
    workflowType: "Greeting",
    taskQueue: "greetings",
    intervals: ["1h"],
    startPaused: true,
}, { provider });
```

With a stack selected, run `pulumi preview` to inspect the plan. Run `pulumi up`
to create the Schedule. You can inspect it with `temporal schedule describe --schedule-id hourly`
before starting a Worker. To run the Workflow, register `Greeting` on a Worker
polling `greetings` and unpause the Schedule. If you created a stack just for
this example, run `pulumi destroy` when you finish.

For Temporal Cloud, use your Namespace's gRPC endpoint and full Namespace ID.
Remove `apiKey: ""` so the provider reads `TEMPORAL_API_KEY` from the environment.

### Share the project

Commit `Pulumi.yaml`, `package.json` and your npm lockfile along with your code.
Ignore `sdks/` and `node_modules/`. After cloning, teammates can run
`pulumi install` to regenerate the SDK and install dependencies.
See [Pulumi's Terraform provider guide](https://www.pulumi.com/docs/iac/concepts/providers/any-terraform-provider/).

## Run an example

Clone the examples only if you want the complete walkthroughs.

```bash
git clone https://github.com/chanric/temporalns-examples.git
cd temporalns-examples
```

| Example | What it does |
| --- | --- |
| [Schedules](schedules/README.md) | Create five paused Schedules on a local Temporal server. |
| [AWS Lambda](aws-lambda/README.md) | Publish a Go Worker and trigger it from a Schedule. |
| [Amazon Bedrock AgentCore](aws-agentcore-full/README.md) | Deploy a Runtime and Worker or [register an existing endpoint](aws-agentcore/README.md). |
| [Google Cloud Run](cloud-run/README.md) | Roll out a new Worker Build ID while a Schedule runs. |

### Package names

The examples import `@pulumi/temporalns` without a hyphen. Both AgentCore
examples pin the Registry provider in `Pulumi.yaml` and use `pulumi install`.
The other examples use `make pulumi-sdk` to download the released binary
from GitHub, check its SHA-256 checksum and generate `sdks/temporalns`.

If you copy example code into a project that used the Registry command above,
keep the local variable name and change just the import path.

```typescript
import * as temporalns from "@pulumi/temporal-ns";
```

To use the examples' exact import in a new project instead, choose this
command in place of the first one.

```bash
pulumi package add terraform-provider -- registry.terraform.io/chanric/temporal-ns 0.3.0 --provider-name temporalns
```
