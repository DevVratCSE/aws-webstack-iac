variable "name_prefix" {
  description = "Prefix for resource names, e.g. \"webstack-dev\"."
  type        = string
}

variable "vpc_id" {
  description = "VPC the instances run in."
  type        = string
}

variable "subnet_ids" {
  description = "Subnets for the Auto Scaling group (private when a NAT gateway exists, otherwise public)."
  type        = list(string)
}

variable "associate_public_ip_address" {
  description = "Give instances a public IPv4 address. Needed for outbound internet when there is no NAT gateway."
  type        = bool
  default     = false
}

variable "alb_security_group_id" {
  description = "Security group of the ALB; only it may reach the app port."
  type        = string
}

variable "target_group_arn" {
  description = "Target group the ASG registers instances with."
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type. Graviton types (e.g. t4g.micro) automatically select the arm64 AMI."
  type        = string
  default     = "t3.micro"
}

variable "ubuntu_release" {
  description = "Ubuntu LTS release used for the AMI lookup, e.g. \"24.04\". The latest published build of that release is used."
  type        = string
  default     = "24.04"

  validation {
    condition     = can(regex("^[0-9]{2}\\.04$", var.ubuntu_release))
    error_message = "ubuntu_release must be an LTS version string such as \"24.04\"."
  }
}

variable "ami_id" {
  description = "Override the AMI lookup with a fixed AMI ID (leave empty to use the latest Ubuntu LTS)."
  type        = string
  default     = ""
}

variable "key_name" {
  description = "Optional EC2 key pair name. Null = no key pair; use SSM Session Manager instead."
  type        = string
  default     = null
}

variable "root_volume_size_gb" {
  description = "Root EBS volume size in GiB."
  type        = number
  default     = 10
}

variable "detailed_monitoring" {
  description = "Enable 1-minute EC2 detailed monitoring (billed)."
  type        = bool
  default     = false
}

variable "app_port" {
  description = "Port Nginx listens on for ALB traffic."
  type        = number
  default     = 80
}

variable "health_check_path" {
  description = "Path served by the bootstrap page so ALB health checks pass before Ansible runs."
  type        = string
  default     = "/healthz"
}

variable "ssh_port" {
  description = "Custom SSH port configured at boot (and enforced again by the Ansible hardening role)."
  type        = number
  default     = 2222

  validation {
    condition     = var.ssh_port > 0 && var.ssh_port < 65536
    error_message = "ssh_port must be a valid TCP port."
  }
}

variable "admin_cidr_blocks" {
  description = "CIDR blocks allowed to SSH on ssh_port. Empty list = no SSH ingress at all (SSM only)."
  type        = list(string)
  default     = []
}

variable "asg_min_size" {
  description = "Minimum number of instances."
  type        = number
  default     = 1
}

variable "asg_max_size" {
  description = "Maximum number of instances."
  type        = number
  default     = 2
}

variable "asg_desired_capacity" {
  description = "Desired number of instances."
  type        = number
  default     = 1
}

variable "cpu_target_percent" {
  description = "Average CPU the target-tracking policy aims for."
  type        = number
  default     = 60
}

variable "enable_backup_bucket_access" {
  description = "Grant the instance role write access to backup_bucket_arn (must be a known boolean at plan time)."
  type        = bool
  default     = false
}

variable "backup_bucket_arn" {
  description = "ARN of the backups bucket. Used only when enable_backup_bucket_access is true."
  type        = string
  default     = ""
}

variable "tags" {
  description = "Tags applied to every resource in this module and propagated to instances."
  type        = map(string)
  default     = {}
}
