# AgentCore assumes this role to fetch the Worker ZIP and read the Cloud secret.
resource "aws_iam_role" "execution" {
  name_prefix = "agentcore-worker-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "bedrock-agentcore.amazonaws.com" }
      Condition = {
        StringEquals = { "aws:SourceAccount" = var.aws_account_id }
        ArnLike      = { "aws:SourceArn" = "arn:aws:bedrock-agentcore:${var.aws_region}:${var.aws_account_id}:runtime/${local.runtime_name}-*" }
      }
    }]
  })
}

resource "aws_iam_role_policy" "execution" {
  role = aws_iam_role.execution.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      { Effect = "Allow", Action = "s3:GetObject", Resource = aws_s3_object.worker.arn },
      ], var.self_hosted != null ? [] : [
      { Effect = "Allow", Action = "secretsmanager:GetSecretValue", Resource = var.temporal_api_key_secret_arn }
    ])
  })
}

resource "random_uuid" "external_id" {
  # Keep the original Build ID and ZIP hash in state. Repointing this endpoint at
  # different code could strand Workflows pinned to the original build.
  keepers = local.release
  lifecycle {
    ignore_changes = [keepers]
    postcondition {
      condition     = self.keepers == tomap(local.release)
      error_message = "The Build ID or Worker ZIP changed. Run terraform destroy before deploying another build."
    }
  }
}

# Temporal assumes this role with the same External ID supplied at registration.
resource "aws_iam_role" "invocation" {
  name_prefix = "agentcore-invoke-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "sts:AssumeRole"
      # Temporal Cloud's AgentCore invocation template uses these Worker Controller roles.
      Principal = { AWS = var.self_hosted != null ? [var.self_hosted.server_role_arn] : [
        "arn:aws:iam::902542641901:role/wci-lambda-invoke",
        "arn:aws:iam::160190466495:role/wci-lambda-invoke",
        "arn:aws:iam::819232936619:role/wci-lambda-invoke",
        "arn:aws:iam::829909441867:role/wci-lambda-invoke",
        "arn:aws:iam::354116250941:role/wci-lambda-invoke",
      ] }
      Condition = { StringEquals = { "sts:ExternalId" = random_uuid.external_id.result } }
    }]
  })
}

resource "aws_iam_role_policy" "invocation" {
  role = aws_iam_role.invocation.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = ["bedrock-agentcore:GetAgentRuntimeEndpoint", "bedrock-agentcore:InvokeAgentRuntime"]
      Resource = [
        aws_bedrockagentcore_agent_runtime.worker.agent_runtime_arn,
        aws_bedrockagentcore_agent_runtime_endpoint.worker.agent_runtime_endpoint_arn
      ]
    }]
  })
}
