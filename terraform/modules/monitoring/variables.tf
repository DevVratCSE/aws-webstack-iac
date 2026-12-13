variable "name_prefix" {
  description = "Prefix for resource names, e.g. \"webstack-dev\"."
  type        = string
}

variable "alarm_email" {
  description = "Email address subscribed to the alarm topic. AWS sends a confirmation mail that must be accepted. Empty = no subscription."
  type        = string
  default     = ""
}

variable "kms_key_arn" {
  description = "Customer-managed KMS key for the SNS topic (its key policy must allow cloudwatch.amazonaws.com). Null = unencrypted topic."
  type        = string
  default     = null
}

variable "asg_name" {
  description = "Auto Scaling group to watch."
  type        = string
}

variable "alb_arn_suffix" {
  description = "ALB ARN suffix (CloudWatch LoadBalancer dimension)."
  type        = string
}

variable "target_group_arn_suffix" {
  description = "Target group ARN suffix (CloudWatch TargetGroup dimension)."
  type        = string
}

variable "enable_rds_alarms" {
  description = "Create the RDS alarms (set false when the database module is disabled)."
  type        = bool
  default     = true
}

variable "db_instance_identifier" {
  description = "RDS instance identifier. Ignored when enable_rds_alarms is false."
  type        = string
  default     = ""
}

variable "evaluation_periods" {
  description = "Number of 5-minute periods a CPU threshold must be breached before alarming."
  type        = number
  default     = 2
}

variable "asg_cpu_threshold" {
  description = "ASG average CPU percent that triggers an alarm."
  type        = number
  default     = 80
}

variable "alb_5xx_threshold" {
  description = "Number of 5xx responses per 5 minutes that triggers an alarm."
  type        = number
  default     = 10
}

variable "rds_cpu_threshold" {
  description = "RDS CPU percent that triggers an alarm."
  type        = number
  default     = 80
}

variable "rds_free_storage_threshold_gb" {
  description = "Free storage (GiB) below which an alarm fires."
  type        = number
  default     = 2
}

variable "tags" {
  description = "Tags applied to every resource in this module."
  type        = map(string)
  default     = {}
}
