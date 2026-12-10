# Given by the role tofu to every root.
variable "cluster_name" {
  description = "Name of the cluster (socle_cluster_name)."
  type        = string
}

variable "environment" {
  description = "Name of the environment."
  type        = string
}

variable "tags" {
  description = "Default tags: the run tag lsn-socle=<cluster>."
  type        = map(string)
}

# From the environment file.
variable "region" {
  description = "Region of the cluster (socle_aws.region)."
  type        = string
}

variable "aws_account_id" {
  description = "The AWS account of the environment (socle_aws.account_id). The provider refuses any other."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "aws_account_id must be a 12-digit AWS account ID."
  }
}

variable "base_domain" {
  description = "Public Route 53 zone of the environment (socle_dns.base_domain); the cluster is <cluster>.<base_domain>."
  type        = string
}

variable "suite_s3_sets" {
  description = "Sets of suite buckets (socle_suite_s3.sets). Empty: no bucket. cors_origins empty: https://*.apps.<cluster>.<base_domain>."
  type = map(object({
    bucket_prefix = string
    cors_origins  = optional(list(string), [])
    apps          = optional(list(string), ["docs", "drive", "messages"])
  }))
  default = {}
}

variable "suite_s3_force_destroy" {
  description = "Let the teardown delete non-empty buckets and IAM users with keys (socle_suite_s3.force_destroy). Throwaway runs only."
  type        = bool
  default     = false
}
