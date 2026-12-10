# Root of the DNS zone of one environment (WP-0001 T4). Run by playbooks/dns_zone.yml.

provider "aws" {
  region              = var.region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = var.tags
  }
}

module "dns_zone" {
  source = "../../modules/dns_zone"

  zone_name        = var.zone_name
  parent_zone_name = var.parent_zone_name
  parent_zone_id   = var.parent_zone_id
}

output "zone_name" {
  description = "Base domain of the clusters."
  value       = var.zone_name
}

output "zone_id" {
  description = "Route 53 ID of the zone."
  value       = module.dns_zone.zone_id
}

output "name_servers" {
  description = "NS records to add in the parent zone, when the delegation is not created here."
  value       = module.dns_zone.name_servers
}
