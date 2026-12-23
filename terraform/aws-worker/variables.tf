variable "aws_account_id" {
  description = "Expected AWS account ID for the Lambda resources."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "aws_region" {
  description = "AWS Region for the Lambda and its Secrets Manager secret, if used."
  type        = string
  default     = "us-west-2"
}

variable "reserved_concurrent_executions" {
  description = "Maximum simultaneous invocations across Lambda versions. Use -1 for unreserved concurrency."
  type        = number
  default     = -1
}

variable "deployment_name" {
  description = "Temporal Worker Deployment name and AWS resource name prefix."
  type        = string
  default     = "temporalns-example"
}

variable "task_queue" {
  description = "Temporal Task Queue name polled by this Worker."
  type        = string
  default     = "temporalns-example"
}

variable "build_id" {
  description = "Temporal Worker Build ID for this release, such as the CI commit SHA."
  type        = string
}

variable "temporal_namespace" {
  description = "Existing Temporal Namespace."
  type        = string
}

variable "temporal_address" {
  description = "Temporal gRPC endpoint, including port."
  type        = string
}

variable "temporal_mode" {
  description = "Select cloud for Temporal Cloud or self_hosted for an existing Temporal Server."
  type        = string
  default     = "cloud"

  validation {
    condition     = contains(["cloud", "self_hosted"], var.temporal_mode)
    error_message = "temporal_mode must be cloud or self_hosted."
  }
}

variable "temporal_server_role_arn" {
  description = "IAM role the self-hosted Temporal Server runs as."
  type        = string
  default     = null

  validation {
    condition     = var.temporal_server_role_arn == null || can(regex("^arn:aws(-[a-z0-9-]+)?:iam::[0-9]{12}:role/[A-Za-z0-9_+=,.@/-]+$", var.temporal_server_role_arn))
    error_message = "temporal_server_role_arn must be an IAM role ARN."
  }
}

variable "existing_invocation_role" {
  description = "An invocation role managed outside this stack and the External ID from its trust policy."
  type = object({
    arn         = string
    external_id = string
  })
  default = null

  validation {
    condition = var.existing_invocation_role == null ? true : (
      can(regex("^arn:aws(-[a-z0-9-]+)?:iam::[0-9]{12}:role/[A-Za-z0-9_+=,.@/-]+$", var.existing_invocation_role.arn)) &&
      try(trimspace(var.existing_invocation_role.external_id) != "", false)
    )
    error_message = "existing_invocation_role must include an IAM role ARN and a nonempty External ID."
  }
}

variable "temporal_api_key_secret_arn" {
  description = "Existing Secrets Manager ARN with a Worker API key in the apiKey JSON field. Required for cloud mode."
  type        = string
  default     = null
}

