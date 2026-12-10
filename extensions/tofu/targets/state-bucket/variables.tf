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
  description = "Default tags of every resource: lsn-socle-environment=<environment> for this root."
  type        = map(string)
}

# From the environment file.
variable "region" {
  description = "Region of the state bucket (socle_state.region)."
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

variable "bucket_name" {
  description = "Name of the state bucket (socle_state.bucket)."
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key for the encryption at rest. Empty: SSE-S3."
  type        = string
  default     = ""
}
