# The public DNS zone of an environment, under which the installer creates the clusters'
# records (<cluster>.<zone>). It outlives the clusters, like the state bucket.

resource "aws_route53_zone" "this" {
  name          = var.zone_name
  comment       = "lsn-socle: base domain of the clusters of this environment"
  force_destroy = false

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_route53_record" "delegation" {
  count = var.parent_zone_id == "" ? 0 : 1

  zone_id = var.parent_zone_id
  name    = var.zone_name
  type    = "NS"
  ttl     = 300
  records = aws_route53_zone.this.name_servers
}
