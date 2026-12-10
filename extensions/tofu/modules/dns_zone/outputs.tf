output "zone_id" {
  description = "Route 53 ID of the zone."
  value       = aws_route53_zone.this.zone_id
}

output "name_servers" {
  description = "Name servers of the zone: the NS records to add in the parent zone when it is not in this account."
  value       = aws_route53_zone.this.name_servers
}
