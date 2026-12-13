output "state_bucket" {
  description = "S3 bucket for remote state; use as `bucket` in envs/*/backend.hcl."
  value       = aws_s3_bucket.state.id
}

output "lock_table" {
  description = "DynamoDB lock table; use as `dynamodb_table` in envs/*/backend.hcl."
  value       = aws_dynamodb_table.lock.name
}

output "region" {
  description = "Region of the state resources."
  value       = var.aws_region
}

output "backend_hcl" {
  description = "Ready-to-paste contents for terraform/envs/dev/backend.hcl."
  value       = <<-EOT
    bucket         = "${aws_s3_bucket.state.id}"
    key            = "envs/dev/terraform.tfstate"
    region         = "${var.aws_region}"
    encrypt        = true
    dynamodb_table = "${aws_dynamodb_table.lock.name}"
    use_lockfile   = true
  EOT
}

output "budget_created" {
  description = "Whether an AWS Budgets alert was created."
  value       = length(aws_budgets_budget.monthly) > 0
}

output "github_plan_role_arn" {
  description = "Store as the GitHub secret AWS_PLAN_ROLE_ARN."
  value       = try(aws_iam_role.github_plan[0].arn, null)
}

output "github_apply_role_arn" {
  description = "Store as the GitHub environment secret AWS_APPLY_ROLE_ARN (environment \"dev\")."
  value       = try(aws_iam_role.github_apply[0].arn, null)
}
