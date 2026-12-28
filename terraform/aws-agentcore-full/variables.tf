variable "aws_account_id" { type = string }
variable "aws_region" {
  type    = string
  default = "us-west-2"
}
variable "temporal_address" { type = string }
variable "temporal_namespace" { type = string }
variable "temporal_api_key_secret_arn" {
  type    = string
  default = null
}

variable "self_hosted" {
  description = "Connect to an isolated Temporal server in the Runtime VPC."
  type = object({
    worker_address  = string
    server_role_arn = string
    subnets         = list(string)
    security_groups = list(string)
  })
  default = null
}
variable "build_id" { type = string }
