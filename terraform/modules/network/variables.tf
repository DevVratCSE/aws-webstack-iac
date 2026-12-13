variable "name_prefix" {
  description = "Prefix for resource names, e.g. \"webstack-dev\"."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC. Must be large enough for /24 subnets (a /16 is assumed)."
  type        = string
  default     = "10.20.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "az_count" {
  description = "Number of availability zones to spread subnets across."
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3 (an ALB and an RDS subnet group need at least 2 AZs)."
  }
}

variable "enable_nat_gateway" {
  description = "Create a single NAT gateway so private subnets get outbound internet. Off by default to save cost."
  type        = bool
  default     = false
}

variable "enable_flow_logs" {
  description = "Send REJECTed VPC traffic to CloudWatch Logs."
  type        = bool
  default     = false
}

variable "flow_logs_retention_days" {
  description = "Retention for the flow-log log group."
  type        = number
  default     = 14
}

variable "tags" {
  description = "Tags applied to every resource in this module (in addition to provider default_tags)."
  type        = map(string)
  default     = {}
}
