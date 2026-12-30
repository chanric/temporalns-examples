import * as pulumi from "@pulumi/pulumi";
import * as temporalns from "@pulumi/temporalns";

const config = new pulumi.Config();
const taskQueue = config.get("taskQueue") ?? "temporalns-example";
const pilotStartAt = config.require("pilotStartAt");
const pilotEndAt = config.require("pilotEndAt");

const temporal = new temporalns.Provider("temporalns", {
    endpoint: config.get("temporalAddress") ?? "localhost:7233",
    namespace: config.get("temporalNamespace") ?? "default",
});

// Each Schedule passes one null argument. TimingWorkflow uses the scheduled
// start time when the caller supplies no timestamp.
new temporalns.Schedule("business-calendar", {
    scheduleId: "example-business-calendar",
    workflowId: "example-business-calendar",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    // Run at 08:30 and 16:30 on New York weekdays. Exclude both times on each holiday.
    timeZone: "America/New_York",
    calendarsJson: JSON.stringify([
        { day_of_week: [1, 2, 3, 4, 5], hour: [8, 16], minute: [30] },
    ]),
    exclusionsJson: JSON.stringify([
        { month: [1], day_of_month: [1], hour: [8, 16], minute: [30] },
        { month: [12], day_of_month: [25], hour: [8, 16], minute: [30] },
    ]),

    // If a run is still open, queue at most one follow-up run.
    overlapPolicy: "BufferOne",
    startPaused: true,
}, { provider: temporal });

new temporalns.Schedule("hourly-pilot", {
    scheduleId: "example-hourly-pilot",
    workflowId: "example-hourly-pilot",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    // Start five minutes past the hour, plus up to 90 seconds of jitter.
    intervals: ["1h/5m"],
    startAt: pilotStartAt,
    endAt: pilotEndAt,
    jitter: "90s",

    // Catch up on the last 15 minutes after an outage. Stop after 12 automatic starts.
    overlapPolicy: "Skip",
    catchupWindow: "15m",
    actionLimit: 12,
    startPaused: true,
}, { provider: temporal });

new temporalns.Schedule("weekend-reconciliation", {
    scheduleId: "example-weekend-reconciliation",
    workflowId: "example-weekend-reconciliation",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    // Sunday is 0 and Saturday is 6. BufferAll queues every run that overlaps.
    daysOfWeeks: [0, 6],
    hour: 2,
    minute: 15,
    timeZone: "UTC",

    // Set paused to false here to resume. The other Schedules can be resumed directly in Temporal.
    overlapPolicy: "BufferAll",
    paused: true,
}, { provider: temporal });

new temporalns.Schedule("periodic-snapshot", {
    scheduleId: "example-periodic-snapshot",
    workflowId: "example-periodic-snapshot",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    // Run every six hours and add a snapshot at 12:30 UTC on the first of each month.
    intervals: ["6h"],
    crons: ["30 12 1 * *"],
    timeZone: "UTC",

    overlapPolicy: "AllowAll",
    startPaused: true,
}, { provider: temporal });

new temporalns.Schedule("dashboard-refresh", {
    scheduleId: "example-dashboard-refresh",
    workflowId: "example-dashboard-refresh",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    // Refresh every ten minutes on weekdays and hourly on weekends, in London time.
    timeZone: "Europe/London",
    crons: [
        "*/10 9-16 * * MON-FRI",
        "0 9-16 * * SAT,SUN",
    ],

    // Ask the previous refresh to cancel and wait for it to close before starting the next.
    overlapPolicy: "CancelOther",
    startPaused: true,
}, { provider: temporal });
