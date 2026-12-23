mock_provider "aws" {}

variables {
  aws_account_id     = "111122223333"
  build_id           = "mock-build"
  temporal_namespace = "demo.example"
  temporal_address   = "demo.example:7233"
}

run "cloud_invocation_role" {
  command = plan

  variables {
    temporal_api_key_secret_arn    = "arn:aws:secretsmanager:us-west-2:111122223333:secret:worker-api-key-abc123"
    reserved_concurrent_executions = 1
  }

  assert {
    condition     = length(local.invocation_principals) == 5 && contains(local.invocation_principals, "arn:aws:iam::902542641901:role/wci-lambda-invoke")
    error_message = "Cloud mode must select the published Temporal Cloud invocation roles."
  }

  assert {
    condition     = aws_lambda_function.worker.publish && aws_lambda_function.worker.environment[0].variables["TEMPORAL_BUILD_ID"] == var.build_id
    error_message = "Terraform must publish a Lambda version with the configured Temporal Build ID."
  }

  assert {
    condition     = length(random_uuid.invocation_external_id) == 1
    error_message = "A new invocation role needs a generated External ID."
  }

  assert {
    condition     = aws_lambda_function.worker.reserved_concurrent_executions == 1
    error_message = "The Lambda must enforce the configured maximum number of concurrent invocations."
  }
}

run "self_hosted_invocation_role" {
  command = plan

  variables {
    temporal_mode               = "self_hosted"
    temporal_server_role_arn    = "arn:aws:iam::444455556666:role/temporal-server"
    temporal_api_key_secret_arn = null
  }

  assert {
    condition     = toset(local.invocation_principals) == toset([var.temporal_server_role_arn])
    error_message = "Self-hosted mode must trust only the supplied Temporal Server role."
  }

  assert {
    condition     = !contains(keys(aws_lambda_function.worker.environment[0].variables), "TEMPORAL_API_KEY_SECRET_ARN")
    error_message = "A self-hosted Worker without a configured secret must not receive a secret ARN."
  }
}

run "existing_invocation_role" {
  command = plan

  variables {
    temporal_mode = "self_hosted"
    existing_invocation_role = {
      arn         = "arn:aws:iam::111122223333:role/existing-invocation"
      external_id = "existing-external-id"
    }
  }

  assert {
    condition     = length(module.temporal_invocation) == 0 && length(random_uuid.invocation_external_id) == 0
    error_message = "Reusing an invocation role must skip new role and External ID creation."
  }

  assert {
    condition = (
      output.worker_deployment.invocation_role_arn == var.existing_invocation_role.arn &&
      output.worker_deployment.external_id == var.existing_invocation_role.external_id
    )
    error_message = "Temporal registration must use the existing invocation role ARN and its External ID."
  }
}
