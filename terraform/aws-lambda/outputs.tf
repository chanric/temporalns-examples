output "worker_deployment" {
  description = "The generated deployment name and the deployed Worker build."
  value = {
    deployment_name     = temporalns_worker_deployment.worker.name
    task_queue          = module.aws_worker.worker_deployment.task_queue
    build_id            = var.build_id
    lambda_function_arn = module.aws_worker.worker_deployment.lambda_function_arn
  }
}

output "schedule_id" {
  description = "Schedule to trigger for a TimingWorkflow demo run."
  value       = temporalns_schedule.timing_demo.schedule_id
}

output "worker_versions" {
  description = "Published Lambda ARN for each registered Temporal Build ID."
  value = {
    for build_id, version in temporalns_worker_deployment_version.worker :
    build_id => version.scaling_group.lambda_function_arn
  }
}

