terraform {
  required_version = ">= 1.6"

  required_providers {
    temporalns = {
      source  = "chanric/temporal-ns"
      version = "~> 0.3.0"
    }
  }
}

# For Cloud, the provider reads TEMPORAL_API_KEY. The Worker reads its own key
# from Secrets Manager and needs access to the same Namespace.
provider "temporalns" {
  endpoint  = var.temporal_address
  namespace = var.temporal_namespace
}
