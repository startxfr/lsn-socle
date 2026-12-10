# Root of an OpenShift IPI cluster on AWS (WP-0001 T4): what the installer does not create.
# The installer itself creates the network, instances, load balancers and records
# (role openshift_install). Run by playbooks/aws_ipi.yml.

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = var.tags
  }
}

locals {
  cluster_domain = "${var.cluster_name}.${var.base_domain}"
  apps_domain    = "apps.${local.cluster_domain}"
}

# The installer needs a public zone for the base domain (root dns-zone): fail at plan time if missing.
data "aws_route53_zone" "base" {
  name         = var.base_domain
  private_zone = false
}

module "suite_s3" {
  source = "../../modules/suite_s3"

  name_prefix   = var.cluster_name
  force_destroy = var.suite_s3_force_destroy
  sets = {
    for name, set in var.suite_s3_sets : name => {
      bucket_prefix = set.bucket_prefix
      cors_origins  = length(set.cors_origins) > 0 ? set.cors_origins : ["https://*.${local.apps_domain}"]
      apps          = set.apps
    }
  }
}

output "base_domain" {
  description = "Base domain of the cluster."
  value       = var.base_domain
}

output "base_zone_id" {
  description = "Route 53 ID of the base domain zone."
  value       = data.aws_route53_zone.base.zone_id
}

output "apps_domain" {
  description = "Wildcard domain of the router."
  value       = local.apps_domain
}

output "suite_buckets" {
  description = "Suite bucket per set and app."
  value       = module.suite_s3.buckets
}

output "suite_iam_users" {
  description = "IAM user per set; create its access key by hand (aws iam create-access-key) into ~/.config/lsn/secrets/."
  value       = module.suite_s3.iam_users
}
