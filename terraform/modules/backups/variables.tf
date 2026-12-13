variable "name_prefix" {
  description = "Prefix for resource names, e.g. \"webstack-dev\". Keep it short: bucket_prefix allows at most 37 characters."
  type        = string

  validation {
    condition     = length("${var.name_prefix}-backups-") <= 37
    error_message = "name_prefix is too long for an S3 bucket_prefix (max 37 characters including \"-backups-\")."
  }
}

variable "force_destroy" {
  description = "Allow terraform destroy to delete a non-empty bucket (all object versions). Convenient for dev, dangerous for real backups."
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = "Customer-managed KMS key ARN. Null = SSE-S3 (AES256)."
  type        = string
  default     = null
}

variable "glacier_transition_days" {
  description = "Days after which objects under backups/ move to the archive storage class."
  type        = number
  default     = 30
}

variable "archive_storage_class" {
  description = "Archive storage class for older backups."
  type        = string
  default     = "GLACIER"

  validation {
    condition     = contains(["GLACIER", "GLACIER_IR", "DEEP_ARCHIVE"], var.archive_storage_class)
    error_message = "archive_storage_class must be GLACIER, GLACIER_IR or DEEP_ARCHIVE."
  }
}

variable "expiration_days" {
  description = "Days after which objects under backups/ expire. Keep it beyond the archive class's minimum storage duration."
  type        = number
  default     = 180
}

variable "noncurrent_version_expiration_days" {
  description = "Days after which noncurrent object versions are deleted."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags applied to every resource in this module."
  type        = map(string)
  default     = {}
}
