# ---------------------------------------------------------------------------
# General
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Short project name (lowercase letters, digits, hyphens). Used in resource names."
  type        = string
  default     = "webstack"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,14}$", var.project))
    error_message = "project must be 2-15 chars of lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "environment" {
  description = "Environment name."
  type        = string
  default     = "dev"
}

variable "owner" {
  description = "Value of the Owner tag (a team or handle, not an email address)."
  type        = string
  default     = "platform"
}

variable "extra_tags" {
  description = "Additional tags merged into the default tags."
  type        = map(string)
  default     = {}
}

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------

variable "vpc_cidr" {
  description = "VPC CIDR block."
  type        = string
  default     = "10.20.0.0/16"
}

variable "enable_nat_gateway" {
  description = "Create a NAT gateway and move app instances into private subnets. Off by default (billed hourly)."
  type        = bool
  default     = false
}

variable "enable_flow_logs" {
  description = "Send rejected VPC traffic to CloudWatch Logs."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Load balancer
# ---------------------------------------------------------------------------

variable "alb_ingress_cidr_blocks" {
  description = "Who may reach the ALB. Narrow this to your own IP while testing."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "certificate_arn" {
  description = "ACM certificate ARN for HTTPS. Empty = HTTP only."
  type        = string
  default     = ""
}

# ---------------------------------------------------------------------------
# Compute
# ---------------------------------------------------------------------------

variable "instance_type" {
  description = "EC2 instance type (t3.micro or t4g.micro are free-tier-eligible in many accounts; check yours)."
  type        = string
  default     = "t3.micro"
}

variable "ubuntu_release" {
  description = "Ubuntu LTS release for the AMI lookup."
  type        = string
  default     = "24.04"
}

variable "key_name" {
  description = "Optional EC2 key pair for SSH. Null = SSM Session Manager only."
  type        = string
  default     = null
}

variable "ssh_port" {
  description = "Custom SSH port (keep in sync with server_hardening_ssh_port in Ansible)."
  type        = number
  default     = 2222
}

variable "admin_cidr_blocks" {
  description = "CIDRs allowed to SSH. Empty = no SSH ingress (recommended; use SSM)."
  type        = list(string)
  default     = []
}

variable "asg_min_size" {
  description = "ASG minimum size."
  type        = number
  default     = 1
}

variable "asg_max_size" {
  description = "ASG maximum size."
  type        = number
  default     = 2
}

variable "asg_desired_capacity" {
  description = "ASG desired capacity."
  type        = number
  default     = 1
}

# ---------------------------------------------------------------------------
# Database
# ---------------------------------------------------------------------------

variable "db_enabled" {
  description = "Create the RDS instance."
  type        = bool
  default     = true
}

variable "db_engine" {
  description = "\"postgres\" or \"mysql\"."
  type        = string
  default     = "postgres"
}

variable "db_engine_version" {
  description = "Engine version; null = RDS default for the engine."
  type        = string
  default     = null
}

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t3.micro"
}

variable "db_allocated_storage_gb" {
  description = "RDS storage in GiB."
  type        = number
  default     = 20
}

variable "db_backup_retention_days" {
  description = "Automated backup retention in days."
  type        = number
  default     = 7
}

variable "db_deletion_protection" {
  description = "Deletion protection for RDS. False in dev so `make destroy` works."
  type        = bool
  default     = false
}

variable "db_skip_final_snapshot" {
  description = "Skip the final snapshot on destroy. True in dev so nothing billable is left behind."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------
# Backups bucket
# ---------------------------------------------------------------------------

variable "backups_force_destroy" {
  description = "Let destroy empty and delete the backups bucket. True in dev only."
  type        = bool
  default     = true
}

variable "backups_glacier_transition_days" {
  description = "Days before backups move to Glacier."
  type        = number
  default     = 30
}

variable "backups_expiration_days" {
  description = "Days before backups expire."
  type        = number
  default     = 180
}

# ---------------------------------------------------------------------------
# Monitoring
# ---------------------------------------------------------------------------

variable "alarm_email" {
  description = "Email for alarm notifications (confirm the subscription mail). Empty = none."
  type        = string
  default     = ""
}
