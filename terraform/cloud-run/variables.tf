variable "google_project_id" {
  type = string
}

variable "google_region" {
  type    = string
  default = "us-central1"
}

variable "temporal_address" {
  type        = string
  description = "Temporal Cloud Namespace gRPC endpoint, including its port."
}

variable "temporal_namespace" {
  type        = string
  description = "An existing GCP-hosted Temporal Cloud Namespace."
}

variable "google_secret_manager_secret_name" {
  type        = string
  description = "Short name of the Google Secret Manager secret that stores the Temporal Worker API key."
}

variable "temporal_impersonator_service_account_emails" {
  type        = set(string)
  description = "Temporal Cloud impersonator service accounts from Workers > Create Worker Deployment > Access."
}

variable "worker_images" {
  type        = map(string)
  description = "Artifact Registry image digests keyed by Temporal Build ID. Keep entries for builds that still serve pinned Workflows."
}

variable "current_build_id" {
  type        = string
  description = "Build ID from worker_images that receives new Workflows."
}
