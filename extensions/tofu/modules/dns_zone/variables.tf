variable "zone_name" {
  description = "The public zone to create, a sub-zone delegated from its parent, for example socle.startx.fr."
  type        = string
}

variable "parent_zone_id" {
  description = "Route 53 ID of the parent zone, when it is in the same account: the NS delegation is then created. Empty: the person adds the NS records in the parent."
  type        = string
  default     = ""
}
