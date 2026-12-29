terraform {
  required_version = ">= 1.6"
  required_providers {
    aws        = { source = "hashicorp/aws", version = "~> 6.60" }
    random     = { source = "hashicorp/random", version = "~> 3.7" }
    temporalns = { source = "chanric/temporal-ns", version = "~> 0.3.0" }
  }
}

provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]
}

provider "temporalns" {
  endpoint  = var.temporal_address
  namespace = var.temporal_namespace
}
