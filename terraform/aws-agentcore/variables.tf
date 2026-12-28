variable "temporal_address" {
  type = string
}

variable "temporal_namespace" {
  type = string
}

variable "deployment_name" {
  type = string
}

variable "build_id" {
  type = string
}

variable "endpoint_arn" {
  type = string
}

variable "invocation_role_arn" {
  type = string
}

variable "external_id" {
  type      = string
  sensitive = true
}
