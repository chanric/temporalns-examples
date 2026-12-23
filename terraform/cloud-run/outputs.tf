output "deployment_name" {
  value = temporalns_worker_deployment.worker.name
}

output "current_worker_pool" {
  value = google_cloud_run_v2_worker_pool.worker[var.current_build_id].name
}

output "schedule_id" {
  value = temporalns_schedule.timing_demo.schedule_id
}
