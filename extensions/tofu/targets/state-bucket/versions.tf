# No backend block: the role tofu writes it (local for the bootstrap, then s3; ADR-0003).
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.75, < 7.0"
    }
  }
}
