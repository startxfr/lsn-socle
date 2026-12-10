# The public DNS zone of an environment, under which the installer creates the clusters'
# records (<cluster>.<zone>). It outlives the clusters, like the state bucket.
#
# When the parent zone is in the same account, the only thing this module ever writes in it is ONE NS
# record, the delegation: the parent zone may be a production zone (tests/delegation.tftest.hcl).

locals {
  delegate = var.parent_zone_id != "" || var.parent_zone_name != ""
}

data "aws_route53_zone" "parent" {
  count = var.parent_zone_id == "" && var.parent_zone_name != "" ? 1 : 0

  name         = var.parent_zone_name
  private_zone = false
}

resource "aws_route53_zone" "this" {
  name          = var.zone_name
  comment       = "lsn-socle: base domain of the clusters of this environment"
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "delegation" {
  count = local.delegate ? 1 : 0

  zone_id = var.parent_zone_id != "" ? var.parent_zone_id : data.aws_route53_zone.parent[0].zone_id
  name    = var.zone_name
  type    = "NS"
  ttl     = 300
  records = aws_route53_zone.this.name_servers
  # Never take over a record that already exists in the parent zone.
  allow_overwrite = false

  lifecycle {
    precondition {
      condition     = var.parent_zone_name == "" || endswith(trimsuffix(var.zone_name, "."), ".${trimsuffix(var.parent_zone_name, ".")}")
      error_message = "The zone must be a sub-zone of its parent: zone_name must end with .<parent_zone_name>."
    }
  }
}
