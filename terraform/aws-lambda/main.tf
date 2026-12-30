# Publish a Lambda version for each Worker build. All builds poll the same Task Queue.
resource "temporalns_worker_deployment" "worker" {}

module "aws_worker" {
  source = "../aws-worker"

  aws_account_id              = var.aws_account_id
  aws_region                  = var.aws_region
  temporal_address            = var.temporal_address
  temporal_namespace          = var.temporal_namespace
  temporal_api_key_secret_arn = var.temporal_api_key_secret_arn
  build_id                    = var.build_id

  reserved_concurrent_executions = 1

  deployment_name = temporalns_worker_deployment.worker.name
  task_queue      = temporalns_worker_deployment.worker.name
}

# Keep each Build ID mapped to its published Lambda version so pinned Workflows
# can finish on the same code after a rollout.
resource "temporalns_worker_deployment_version" "worker" {
  for_each = toset(concat(keys(var.retained_lambda_versions), [var.build_id]))

  deployment_name = temporalns_worker_deployment.worker.name
  build_id        = each.key

  # Temporal uses the Task Queue backlog to decide when to invoke this version.
  scaling_group = {
    lambda_function_arn        = each.key == var.build_id ? module.aws_worker.worker_deployment.lambda_function_arn : var.retained_lambda_versions[each.key]
    invocation_role_arn        = module.aws_worker.worker_deployment.invocation_role_arn
    external_id                = module.aws_worker.worker_deployment.external_id
    scale_up_backlog_threshold = var.worker_scaling.scale_up_backlog_threshold
    scale_up_cooloff_ms        = var.worker_scaling.scale_up_cooloff_ms
  }
}

# Route new Workflows to the selected build. Lambda may have no active pollers
# until Temporal invokes the function.
resource "temporalns_worker_deployment_current" "worker" {
  deployment_name  = temporalns_worker_deployment_version.worker[var.build_id].deployment_name
  build_id         = temporalns_worker_deployment_version.worker[var.build_id].build_id
  allow_no_pollers = true
}
