output "role_arn" {
  description = "IAM role that the configured Temporal Service uses to invoke the Worker Lambda."
  value       = local.invocation_role_arn

  depends_on = [module.temporal_invocation]
}

output "worker_deployment" {
  description = "Inputs for registering the published version in Temporal."
  value = {
    namespace           = var.temporal_namespace
    address             = var.temporal_address
    task_queue          = var.task_queue
    deployment_name     = var.deployment_name
    build_id            = var.build_id
    lambda_function_arn = aws_lambda_function.worker.qualified_arn
    invocation_role_arn = local.invocation_role_arn
    external_id         = local.invocation_external_id
  }

  # Temporal validates invoke access during version creation.
  depends_on = [module.temporal_invocation]
}
