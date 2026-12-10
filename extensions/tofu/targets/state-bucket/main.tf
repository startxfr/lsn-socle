# Root of the state bucket of one environment (ADR-0003, WP-0001 T3).
# Run by playbooks/state_bucket.yml: bootstrap on a local state, then the state moves into the bucket.

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = var.tags
  }
}

module "state_bucket" {
  source = "../../modules/state_bucket"

  bucket_name = var.bucket_name
  kms_key_arn = var.kms_key_arn
}

output "bucket" {
  description = "Name of the state bucket."
  value       = module.state_bucket.bucket
}

output "region" {
  description = "Region of the state bucket."
  value       = module.state_bucket.region
}
