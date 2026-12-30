terraform {
  required_version = ">= 1.6"
  required_providers {
    temporalns = { source = "chanric/temporal-ns", version = "~> 0.3.0" }
  }
}

provider "temporalns" {
  endpoint  = var.temporal_address
  namespace = var.temporal_namespace
}

# Register an existing AgentCore endpoint. The Worker running there must use
# this Deployment name and Build ID.
resource "temporalns_worker_deployment" "worker" {
  name = var.deployment_name
}

# Temporal invokes the endpoint during registration. The External ID must match
# the condition in the invocation role's trust policy.
resource "temporalns_worker_deployment_version" "worker" {
  deployment_name = temporalns_worker_deployment.worker.name
  build_id        = var.build_id

  agent_core = {
    endpoint_arn        = var.endpoint_arn
    invocation_role_arn = var.invocation_role_arn
    external_id         = var.external_id
  }
}

# Route new Workflows to this build even if the Worker has already scaled to zero.
resource "temporalns_worker_deployment_current" "worker" {
  deployment_name  = temporalns_worker_deployment_version.worker.deployment_name
  build_id         = temporalns_worker_deployment_version.worker.build_id
  allow_no_pollers = true
}
