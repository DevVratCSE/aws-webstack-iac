variable "aws_region" {
  description = "Region for the state bucket and lock table."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name used in the bucket/table names."
  type        = string
  default     = "webstack"
}

variable "state_noncurrent_version_days" {
  description = "Days to keep old state file versions."
  type        = number
  default     = 90
}

variable "budget_email" {
  description = "Email for AWS Budgets alerts. Empty = no budget is created (create one by hand, see docs/cost.md)."
  type        = string
  default     = ""
}

variable "monthly_budget_usd" {
  description = "Monthly cost threshold you choose for the alert, as a string (e.g. \"5\"). This is a limit you set, not an estimate of what the stack costs."
  type        = string
  default     = "5"
}

variable "github_repository" {
  description = "\"owner/repo\" allowed to assume the CI roles via OIDC, e.g. \"your-user/aws-webstack-iac\". Empty = no OIDC resources."
  type        = string
  default     = ""

  validation {
    condition     = var.github_repository == "" || can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must look like \"owner/repo\"."
  }
}

variable "create_oidc_provider" {
  description = "Create the GitHub OIDC identity provider. Set false if the account already has one (only one per URL is allowed)."
  type        = bool
  default     = true
}

variable "github_apply_environment" {
  description = "GitHub environment whose jobs may assume the apply role (protect it with required reviewers)."
  type        = string
  default     = "dev"
}
