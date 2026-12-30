# Each Schedule passes one null argument. TimingWorkflow uses the scheduled
# start time when the caller supplies no timestamp.
resource "temporalns_schedule" "business_calendar" {
  schedule_id        = "example-business-calendar"
  workflow_id        = "example-business-calendar"
  workflow_type      = "TimingWorkflow"
  workflow_args_json = jsonencode([null])
  task_queue         = var.task_queue

  # Run at 08:30 and 16:30 on New York weekdays. Exclude both times on each holiday.
  time_zone = "America/New_York"
  calendars_json = jsonencode([
    { day_of_week = [1, 2, 3, 4, 5], hour = [8, 16], minute = [30] },
  ])
  exclusions_json = jsonencode([
    { month = [1], day_of_month = [1], hour = [8, 16], minute = [30] },
    { month = [12], day_of_month = [25], hour = [8, 16], minute = [30] },
  ])

  # If a run is still open, queue at most one follow-up run.
  overlap_policy = "BufferOne"
  start_paused   = true
}

resource "temporalns_schedule" "hourly_pilot" {
  schedule_id        = "example-hourly-pilot"
  workflow_id        = "example-hourly-pilot"
  workflow_type      = "TimingWorkflow"
  workflow_args_json = jsonencode([null])
  task_queue         = var.task_queue

  # Start five minutes past the hour, plus up to 90 seconds of jitter.
  intervals = ["1h/5m"]
  start_at  = var.pilot_start_at
  end_at    = var.pilot_end_at
  jitter    = "90s"

  # Catch up on the last 15 minutes after an outage. Stop after 12 automatic starts.
  overlap_policy = "Skip"
  catchup_window = "15m"
  action_limit   = 12
  start_paused   = true
}

resource "temporalns_schedule" "weekend_reconciliation" {
  schedule_id        = "example-weekend-reconciliation"
  workflow_id        = "example-weekend-reconciliation"
  workflow_type      = "TimingWorkflow"
  workflow_args_json = jsonencode([null])
  task_queue         = var.task_queue

  # Sunday is 0 and Saturday is 6. BufferAll queues every run that overlaps.
  days_of_week = [0, 6]
  hour         = 2
  minute       = 15
  time_zone    = "UTC"

  # Set paused to false here to resume. The other Schedules can be resumed directly in Temporal.
  overlap_policy = "BufferAll"
  paused         = true
}

resource "temporalns_schedule" "periodic_snapshot" {
  schedule_id        = "example-periodic-snapshot"
  workflow_id        = "example-periodic-snapshot"
  workflow_type      = "TimingWorkflow"
  workflow_args_json = jsonencode([null])
  task_queue         = var.task_queue

  # Run every six hours and add a snapshot at 12:30 UTC on the first of each month.
  intervals = ["6h"]
  cron      = ["30 12 1 * *"]
  time_zone = "UTC"

  overlap_policy = "AllowAll"
  start_paused   = true
}

resource "temporalns_schedule" "dashboard_refresh" {
  schedule_id        = "example-dashboard-refresh"
  workflow_id        = "example-dashboard-refresh"
  workflow_type      = "TimingWorkflow"
  workflow_args_json = jsonencode([null])
  task_queue         = var.task_queue

  # Refresh every ten minutes on weekdays and hourly on weekends, in London time.
  time_zone = "Europe/London"
  cron = [
    "*/10 9-16 * * MON-FRI",
    "0 9-16 * * SAT,SUN",
  ]

  # Ask the previous refresh to cancel and wait for it to close before starting the next.
  overlap_policy = "CancelOther"
  start_paused   = true
}
