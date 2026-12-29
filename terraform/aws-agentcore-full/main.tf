resource "temporalns_worker_deployment" "worker" {}

locals {
  name         = temporalns_worker_deployment.worker.name
  package      = "${path.module}/../../dist/agentcore.zip"
  release      = { build_id = var.build_id, package_sha256 = filesha256(local.package) }
  runtime_name = "worker_${substr(sha256("${local.name}:${var.build_id}"), 0, 16)}"
}

resource "aws_s3_bucket" "code" {
  bucket_prefix = "temporal-agentcore-"
}

resource "aws_s3_object" "worker" {
  bucket = aws_s3_bucket.code.id
  key    = "worker-${local.release.package_sha256}.zip"
  source = local.package
}

resource "aws_bedrockagentcore_agent_runtime" "worker" {
  agent_runtime_name = local.runtime_name
  role_arn           = aws_iam_role.execution.arn
  agent_runtime_artifact {
    code_configuration {
      code {
        s3 {
          bucket = aws_s3_object.worker.bucket
          prefix = aws_s3_object.worker.key
        }
      }
      runtime     = "PYTHON_3_12"
      entry_point = ["main.py"]
    }
  }
  network_configuration {
    network_mode = var.self_hosted == null ? "PUBLIC" : "VPC"
    dynamic "network_mode_config" {
      for_each = var.self_hosted[*]
      content {
        subnets         = network_mode_config.value.subnets
        security_groups = network_mode_config.value.security_groups
      }
    }
  }
  lifecycle_configuration = [{
    idle_runtime_session_timeout = 60
    max_lifetime                 = 300
  }]
  environment_variables = merge({
    TEMPORAL_ADDRESS         = var.self_hosted == null ? var.temporal_address : var.self_hosted.worker_address
    TEMPORAL_NAMESPACE       = var.temporal_namespace
    TEMPORAL_TASK_QUEUE      = local.name
    TEMPORAL_DEPLOYMENT_NAME = local.name
    TEMPORAL_BUILD_ID        = var.build_id
    }, var.self_hosted != null ? {} : {
    TEMPORAL_API_KEY_SECRET_ARN = var.temporal_api_key_secret_arn
  })
  lifecycle {
    precondition {
      condition     = (var.self_hosted == null) != (var.temporal_api_key_secret_arn == null)
      error_message = "Set the Worker API key secret ARN for Temporal Cloud or self_hosted for an isolated test server."
    }
  }
  depends_on = [aws_iam_role_policy.execution]
}

resource "aws_bedrockagentcore_agent_runtime_endpoint" "worker" {
  name                  = "worker"
  agent_runtime_id      = aws_bedrockagentcore_agent_runtime.worker.agent_runtime_id
  agent_runtime_version = aws_bedrockagentcore_agent_runtime.worker.agent_runtime_version
}

resource "temporalns_worker_deployment_version" "worker" {
  deployment_name      = local.name
  build_id             = var.build_id
  wait_for_task_queues = true
  agent_core = {
    endpoint_arn        = aws_bedrockagentcore_agent_runtime_endpoint.worker.agent_runtime_endpoint_arn
    invocation_role_arn = aws_iam_role.invocation.arn
    external_id         = random_uuid.external_id.result
  }
  depends_on = [aws_iam_role_policy.invocation]
}

resource "temporalns_worker_deployment_current" "worker" {
  deployment_name  = temporalns_worker_deployment_version.worker.deployment_name
  build_id         = temporalns_worker_deployment_version.worker.build_id
  allow_no_pollers = true
}

output "worker_deployment" {
  value = {
    deployment_name = local.name
    task_queue      = local.name
    build_id        = var.build_id
    endpoint_arn    = aws_bedrockagentcore_agent_runtime_endpoint.worker.agent_runtime_endpoint_arn
  }
}

output "schedule_id" {
  value = temporalns_schedule.timing_demo.schedule_id
}
