# Given by the role tofu to every root.
variable "cluster_name" {
  description = "Set by the role; for this root, the name of the environment."
  type        = string
}

variable "environment" {
  description = "Name of the environment (an account or a customer)."
  type        = string
}

variable "tags" {
  description = "Default tags: lsn-socle-environment=<environment> for this root."
  type        = map(string)
}

# From the environment file.
variable "region" {
  description = "Region of the provider (Route 53 is global)."
  type        = string
}

variable "aws_account_id" {
  description = "The AWS account of the environment. The provider refuses any other."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "zone_name" {
  description = "Base domain of the clusters of the environment (socle_dns.base_domain), for example socle.example.org."
  type        = string
}

variable "parent_zone_name" {
  description = "Name of the parent zone in the same account (socle_dns.parent_zone): the NS delegation is created there."
  type        = string
  default     = ""
}

variable "parent_zone_id" {
  description = "Route 53 ID of the parent zone instead of its name (socle_dns.parent_zone_id; never in the repository)."
  type        = string
  default     = ""
}
