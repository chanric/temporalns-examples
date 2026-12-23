resource "temporalns_schedule" "timing_demo" {
  schedule_id        = "${local.task_queue}-timing"
  workflow_id        = "${local.task_queue}-timing"
  workflow_type      = "TimingWorkflow"
  task_queue         = local.task_queue
  workflow_args_json = jsonencode([null])
  intervals          = ["15s"]
  start_paused       = true

  depends_on = [temporalns_worker_deployment_current.worker]
}
