variable "aws_account_id" {
  type = string
}

variable "aws_region" {
  type    = string
  default = "us-west-2"
}

variable "temporal_address" {
  type = string
}

variable "temporal_namespace" {
  type = string
}

variable "temporal_api_key_secret_arn" {
  type = string
}

variable "build_id" {
  type = string
}

variable "retained_lambda_versions" {
  description = "Qualified Lambda ARNs for the earlier Temporal Build IDs that should stay registered."
  type        = map(string)
  default     = {}
}

variable "worker_scaling" {
  description = "Optional Temporal scale-up settings for the demo Worker Deployment Versions."
  type = object({
    scale_up_backlog_threshold = optional(number)
    scale_up_cooloff_ms        = optional(number)
  })
  default = {}
}
