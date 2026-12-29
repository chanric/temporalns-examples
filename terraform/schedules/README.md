# Temporal Schedule examples with Terraform

These standalone examples manage five Schedules in an existing Temporal
Namespace. The [Pulumi project](../../pulumi/schedules/README.md) defines the
same Schedules. Use one tool per Namespace so each Schedule ID has a single
owner.

| Schedule ID | What it demonstrates |
| --- | --- |
| `example-business-calendar` | Runs at 08:30 and 16:30 on weekdays in `America/New_York`. Calendar exclusions skip January 1 and December 25. `BufferOne` queues one run if the previous run is still active. |
| `example-hourly-pilot` | Matches five minutes past each hour within a configurable date window, with up to 90 seconds of jitter. `Skip` prevents overlapping runs, the 15-minute catch-up window bounds recovery after a Temporal outage, and the action limit caps automatic runs at 12. |
| `example-weekend-reconciliation` | Uses the weekly fields to run at 02:15 UTC on Saturdays and Sundays. `BufferAll` queues each due run while another run is active. |
| `example-periodic-snapshot` | Combines a six-hour interval with an extra run at 12:30 UTC on the first of each month. `AllowAll` lets independent runs overlap. |
| `example-dashboard-refresh` | Two cron rules run from 09:00 until 17:00 London time, every ten minutes on weekdays and hourly on weekends. `CancelOther` requests cancellation of an active refresh and waits for it to finish before starting the next one. |

All five Schedules start paused. Change `paused` to `false` and apply to resume
weekend reconciliation. The other examples use `start_paused`, so you can
resume them in Temporal and later applies preserve that choice. All target
`TimingWorkflow` on the `temporalns-example` Task Queue by default.
You can inspect the Schedules before starting a Worker. To run the Workflow,
point `task_queue` at a Worker that registers `TimingWorkflow`.

See the [Schedule resource schema](https://registry.terraform.io/providers/chanric/temporal-ns/0.1.0/docs/resources/schedule)
for all supported fields.

## Try it locally

With Terraform 1.6 or later and the Temporal CLI installed, [clone the examples](../../README.md#run-an-example).
Start a local Temporal server in one terminal.

```bash
temporal server start-dev
```

From `terraform/schedules` in another terminal, copy the sample values and set
`pilot_start_at` and `pilot_end_at` to the window you want to test. The
timestamps use RFC 3339.

```bash
unset TEMPORAL_API_KEY
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
```

If you want to create the Schedules, apply and describe them.

```bash
terraform apply
temporal schedule describe --schedule-id example-business-calendar
temporal schedule describe --schedule-id example-hourly-pilot
temporal schedule describe --schedule-id example-weekend-reconciliation
temporal schedule describe --schedule-id example-periodic-snapshot
temporal schedule describe --schedule-id example-dashboard-refresh
```

To check the New Year's Day exclusion, list matches from January 1 to
January 5, 2027. The only matches are Monday at 13:30 and 21:30 UTC.

```bash
temporal schedule list-matching-times --schedule-id example-business-calendar \
  --start-time 2027-01-01T00:00:00Z --end-time 2027-01-05T00:00:00Z
```

When finished, run `terraform destroy` to remove the Schedules.

For Temporal Cloud, set `temporal_address` to the Namespace gRPC endpoint
including port, set `temporal_namespace` to the full Namespace ID, and export
`TEMPORAL_API_KEY`. Use the same connection settings when inspecting the
Schedules with the Temporal CLI.
