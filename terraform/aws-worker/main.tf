resource "aws_cloudwatch_log_group" "worker" {
  name              = "/aws/lambda/${var.deployment_name}"
  retention_in_days = 7
}

# Publish an immutable version so the Build ID can refer to a qualified ARN.
resource "aws_lambda_function" "worker" {
  function_name    = var.deployment_name
  filename         = local.package_path
  source_code_hash = local.package_exists ? filebase64sha256(local.package_path) : null
  role             = aws_iam_role.execution.arn
  runtime          = "provided.al2023"
  handler          = "bootstrap"
  architectures    = ["x86_64"]
  memory_size      = 256
  timeout          = 60
  publish          = true

  reserved_concurrent_executions = var.reserved_concurrent_executions

  environment {
    variables = merge({
      TEMPORAL_ADDRESS         = var.temporal_address
      TEMPORAL_NAMESPACE       = var.temporal_namespace
      TEMPORAL_TASK_QUEUE      = var.task_queue
      TEMPORAL_DEPLOYMENT_NAME = var.deployment_name
      TEMPORAL_BUILD_ID        = var.build_id
      }, var.temporal_api_key_secret_arn == null ? {} : {
      TEMPORAL_API_KEY_SECRET_ARN = var.temporal_api_key_secret_arn
    })
  }

  depends_on = [aws_iam_role_policy.execution]

  lifecycle {
    precondition {
      condition     = local.package_exists
      error_message = "Build dist/worker.zip with make lambda from the repository root before planning a Lambda deployment."
    }

    precondition {
      condition     = var.temporal_mode != "cloud" || var.temporal_api_key_secret_arn != null
      error_message = "Temporal Cloud requires temporal_api_key_secret_arn for the Lambda Worker's API key."
    }

    precondition {
      condition     = (var.temporal_mode == "self_hosted" && var.existing_invocation_role == null) == (var.temporal_server_role_arn != null)
      error_message = "Set temporal_server_role_arn when Terraform creates the invocation role in self_hosted mode. Omit it otherwise."
    }
  }
}
