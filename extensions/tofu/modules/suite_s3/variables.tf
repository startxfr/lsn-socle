variable "sets" {
  description = <<-EOT
    Sets of suite buckets: one bucket per app (docs, drive, messages) and one IAM user per set.
    Key: the set name. bucket_prefix makes the names globally unique (<prefix>-<app>).
    cors_origins: browser origins allowed to PUT on the drive and messages buckets.
  EOT
  type = map(object({
    bucket_prefix = string
    cors_origins  = list(string)
    apps          = optional(list(string), ["docs", "drive", "messages"])
  }))
}

variable "name_prefix" {
  description = "Prefix of the IAM user and policy names, usually the cluster name."
  type        = string
}

variable "cors_apps" {
  description = "Apps whose browser uploads go straight to S3 (presigned PUT): they get CORS."
  type        = list(string)
  default     = ["drive", "messages"]
}

variable "force_destroy" {
  description = "Allow the teardown to delete non-empty buckets and an IAM user with access keys. true only for throwaway runs."
  type        = bool
  default     = false
}

variable "noncurrent_version_days" {
  description = "Days a replaced object version is kept."
  type        = number
  default     = 7
}
