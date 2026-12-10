variable "zone_name" {
  description = "The public zone to create, a sub-zone delegated from its parent, for example socle.example.org."
  type        = string
}

variable "parent_zone_name" {
  description = "Name of the parent zone, when it is in the same account: looked up at plan time, and the NS delegation is created there. Empty: no delegation by OpenTofu."
  type        = string
  default     = ""
}

variable "parent_zone_id" {
  description = "Route 53 ID of the parent zone, instead of its name (never written in the repository)."
  type        = string
  default     = ""
}
