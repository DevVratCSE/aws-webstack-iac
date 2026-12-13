variable "name_prefix" {
  description = "Prefix for resource names, e.g. \"webstack-dev\"."
  type        = string
}

variable "vpc_id" {
  description = "VPC for the database security group."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets (at least two AZs) for the DB subnet group."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_ids) >= 2
    error_message = "A DB subnet group needs subnets in at least two availability zones."
  }
}

variable "allowed_security_groups" {
  description = "Map of static label => security group ID allowed to connect on the database port, e.g. { app = sg-... }."
  type        = map(string)
}

variable "engine" {
  description = "Database engine: \"postgres\" or \"mysql\"."
  type        = string
  default     = "postgres"

  validation {
    condition     = contains(["postgres", "mysql"], var.engine)
    error_message = "engine must be \"postgres\" or \"mysql\"."
  }
}

variable "engine_version" {
  description = "Engine version. Null lets RDS choose its current default for the engine."
  type        = string
  default     = null
}

variable "instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t3.micro"
}

variable "db_name" {
  description = "Name of the initial database."
  type        = string
  default     = "app"
}

variable "master_username" {
  description = "Master username. The password is generated and kept in Secrets Manager by RDS."
  type        = string
  default     = "appadmin"
}

variable "allocated_storage_gb" {
  description = "Initial storage in GiB."
  type        = number
  default     = 20
}

variable "max_allocated_storage_gb" {
  description = "Upper limit for storage autoscaling in GiB. 0 disables autoscaling."
  type        = number
  default     = 0
}

variable "kms_key_arn" {
  description = "Customer-managed KMS key for storage encryption. Null = the AWS-managed RDS key."
  type        = string
  default     = null
}

variable "multi_az" {
  description = "Run a standby in a second AZ (roughly doubles instance cost)."
  type        = bool
  default     = false
}

variable "backup_retention_days" {
  description = "Days of automated backups (0 disables them). Some free-tier accounts cap this; lower it if apply is rejected."
  type        = number
  default     = 7

  validation {
    condition     = var.backup_retention_days >= 0 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 0 and 35."
  }
}

variable "backup_window" {
  description = "Daily UTC backup window (must not overlap the maintenance window)."
  type        = string
  default     = "03:00-04:00"
}

variable "maintenance_window" {
  description = "Weekly UTC maintenance window."
  type        = string
  default     = "sun:04:30-sun:05:30"
}

variable "delete_automated_backups" {
  description = "Delete automated backups when the instance is deleted."
  type        = bool
  default     = false
}

variable "apply_immediately" {
  description = "Apply modifications immediately instead of in the next maintenance window."
  type        = bool
  default     = false
}

variable "enable_log_exports" {
  description = "Export engine logs to CloudWatch Logs (ingestion is billed)."
  type        = bool
  default     = false
}

variable "deletion_protection" {
  description = "Block deletion of the instance. Safe default for anything that is not a throwaway environment."
  type        = bool
  default     = true
}

variable "skip_final_snapshot" {
  description = "Skip the final snapshot on destroy. A final snapshot is kept (and billed) until you delete it."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to every resource in this module."
  type        = map(string)
  default     = {}
}
