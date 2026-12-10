variable "bucket_name" {
  description = "Name of the state bucket of the environment (ADR-0003). Globally unique."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name must be a valid S3 bucket name."
  }
}

variable "kms_key_arn" {
  description = "KMS key for the encryption at rest. Empty: SSE-S3 (AES256)."
  type        = string
  default     = ""
}

variable "noncurrent_version_days" {
  description = "Days a replaced version of a state file is kept. 0 keeps them forever."
  type        = number
  default     = 365
}
