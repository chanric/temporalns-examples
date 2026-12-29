# Temporal Schedule examples with Pulumi

This TypeScript project mirrors the
[Terraform Schedule examples](../../terraform/schedules/README.md).
It creates five Schedules covering holiday exclusions, a bounded pilot,
weekly time fields, a combined interval and cron rule, and a dashboard
refresh with separate weekday and weekend cron rules.

All five start paused. Set `paused` to `false` and run `pulumi up` to resume
weekend reconciliation. The other four use `startPaused`, so you can resume
them in Temporal. Use one tool per Namespace because both projects use the
same Schedule IDs.

## Try it locally

To use the provider in your own project, [add it directly from the Registry](../README.md#add-temporal-to-your-project).
To run these five Schedules, [clone the examples](../README.md#run-an-example).
The Makefile downloads the published provider. It uses Go to identify your
platform.

Install Node.js 22 or later, Go, Make, `curl`, `unzip`, `shasum`, the Temporal CLI
and the Pulumi CLI. Start a local Temporal server in one terminal with
`temporal server start-dev`. From
`pulumi/schedules` in another terminal, generate the SDK and create a local
stack. Pulumi prompts for a passphrase for the local stack.

```bash
unset TEMPORAL_API_KEY
make -C ../.. pulumi-sdk PULUMI_EXAMPLES=pulumi/schedules
npm ci
pulumi login --local
cp Pulumi.example.yaml Pulumi.schedules.yaml
pulumi stack init schedules
```

Set `pilotStartAt` and `pilotEndAt` in `Pulumi.schedules.yaml` to the RFC 3339
window you want to test. Preview the five Schedules.

```bash
pulumi preview
```

If you want to create the Schedules, apply and describe them.

```bash
pulumi up
temporal schedule describe --schedule-id example-business-calendar
temporal schedule describe --schedule-id example-hourly-pilot
temporal schedule describe --schedule-id example-weekend-reconciliation
temporal schedule describe --schedule-id example-periodic-snapshot
temporal schedule describe --schedule-id example-dashboard-refresh
```

When finished, run `pulumi destroy` to remove the Schedules.

For Temporal Cloud, set `temporalAddress` and `temporalNamespace` with
`pulumi config set`, and export `TEMPORAL_API_KEY`. Set `taskQueue` if your
Worker polls a different queue from the default `temporalns-example`.
