terraform {
  required_version = ">= 1.6"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 7.0"
    }
    temporalns = {
      source  = "chanric/temporal-ns"
      version = "~> 0.3.0"
    }
  }
}

provider "google" {
  project = var.google_project_id
  region  = var.google_region
}

provider "temporalns" {
  endpoint  = var.temporal_address
  namespace = var.temporal_namespace
}
