# demo.py triggers one run on demand while the daily Schedule stays paused.
# The null argument tells TimingWorkflow to use the scheduled start time.
resource "temporalns_schedule" "timing_demo" {
  schedule_id        = "${temporalns_worker_deployment.worker.name}-timing"
  workflow_id        = "${temporalns_worker_deployment.worker.name}-timing"
  workflow_type      = "TimingWorkflow"
  task_queue         = local.name
  workflow_args_json = jsonencode([null])
  cron               = ["0 9 * * *"]
  time_zone          = "UTC"
  paused             = true

  depends_on = [temporalns_worker_deployment_current.worker]
}
