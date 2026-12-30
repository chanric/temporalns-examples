# Lambda assumes this role to write Worker logs and read the Cloud API key.
resource "aws_iam_role" "execution" {
  name = "${var.deployment_name}-execution"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "execution" {
  name = "worker-logs-and-credentials"
  role = aws_iam_role.execution.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.worker.arn}:*"
      }
      ], var.temporal_api_key_secret_arn == null ? [] : [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = var.temporal_api_key_secret_arn
      }
    ])
  })
}

resource "random_uuid" "invocation_external_id" {
  count = var.existing_invocation_role == null ? 1 : 0
}

# Temporal assumes this role with the External ID registered for the Worker version.
module "temporal_invocation" {
  source = "git::https://github.com/temporalio/terraform-modules.git//modules/serverless-workers/aws/lambda?ref=4d827eb0edec2bbfdc9420412897f3d234876326"
  count  = var.existing_invocation_role == null ? 1 : 0

  role_name                 = "${var.deployment_name}-invocation"
  external_id               = local.invocation_external_id
  temporal_cloud_principals = local.invocation_principals
  # Keep earlier versions invokable for Workflows pinned to them.
  lambda_function_arns = ["${aws_lambda_function.worker.arn}:*"]
}
