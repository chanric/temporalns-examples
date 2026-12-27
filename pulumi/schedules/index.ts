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

new temporalns.Schedule("business-calendar", {
    scheduleId: "example-business-calendar",
    workflowId: "example-business-calendar",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    timeZone: "America/New_York",
    calendarsJson: JSON.stringify([
        { day_of_week: [1, 2, 3, 4, 5], hour: [8, 16], minute: [30] },
    ]),
    exclusionsJson: JSON.stringify([
        { month: [1], day_of_month: [1], hour: [8, 16], minute: [30] },
        { month: [12], day_of_month: [25], hour: [8, 16], minute: [30] },
    ]),

    overlapPolicy: "BufferOne",
    startPaused: true,
}, { provider: temporal });

new temporalns.Schedule("hourly-pilot", {
    scheduleId: "example-hourly-pilot",
    workflowId: "example-hourly-pilot",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

    intervals: ["1h/5m"],
    startAt: pilotStartAt,
    endAt: pilotEndAt,
    jitter: "90s",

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

    daysOfWeeks: [0, 6],
    hour: 2,
    minute: 15,
    timeZone: "UTC",

    overlapPolicy: "BufferAll",
    paused: true,
}, { provider: temporal });

new temporalns.Schedule("periodic-snapshot", {
    scheduleId: "example-periodic-snapshot",
    workflowId: "example-periodic-snapshot",
    workflowType: "TimingWorkflow",
    workflowArgsJson: JSON.stringify([null]),
    taskQueue,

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

    timeZone: "Europe/London",
    crons: [
        "*/10 9-16 * * MON-FRI",
        "0 9-16 * * SAT,SUN",
    ],

    overlapPolicy: "CancelOther",
    startPaused: true,
}, { provider: temporal });
