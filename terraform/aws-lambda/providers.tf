terraform {
  required_version = ">= 1.6"

  required_providers {
    temporalns = {
      source  = "chanric/temporal-ns"
      version = "~> 0.2.0"
    }
  }
}

provider "temporalns" {
  endpoint  = var.temporal_address
  namespace = var.temporal_namespace
}
