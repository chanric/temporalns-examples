locals {
  deployment_suffix = substr(sha256(temporalns_worker_deployment.worker.name), 0, 8)
  task_queue        = temporalns_worker_deployment.worker.name
}
