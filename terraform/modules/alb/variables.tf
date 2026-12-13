variable "name_prefix" {
  description = "Prefix for resource names, e.g. \"webstack-dev\"."
  type        = string
}

variable "short_name" {
  description = "Short name used for ALB/target-group name_prefix (AWS limits these to 6 characters)."
  type        = string
}

variable "vpc_id" {
  description = "VPC to place the ALB in."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR; ALB egress is limited to this range."
  type        = string
}

variable "public_subnet_ids" {
  description = "At least two public subnets in different AZs."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_ids) >= 2
    error_message = "An ALB needs at least two subnets in different availability zones."
  }
}

variable "ingress_cidr_blocks" {
  description = "CIDR blocks allowed to reach the ALB on 80/443."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "target_port" {
  description = "Port the instances serve HTTP on."
  type        = number
  default     = 80
}

variable "health_check_path" {
  description = "Path the target group health check requests."
  type        = string
  default     = "/healthz"
}

variable "certificate_arn" {
  description = "ACM certificate ARN. Empty string = HTTP only; set it to add an HTTPS listener and redirect HTTP to HTTPS."
  type        = string
  default     = ""
}

variable "ssl_policy" {
  description = "TLS policy for the HTTPS listener."
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "enable_deletion_protection" {
  description = "Protect the ALB from deletion. Leave false in throwaway dev environments."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags applied to every resource in this module."
  type        = map(string)
  default     = {}
}
