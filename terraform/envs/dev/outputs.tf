output "app_url" {
  description = "URL of the web stack."
  value       = "${module.alb.https_enabled ? "https" : "http"}://${module.alb.alb_dns_name}"
}

output "alb_dns_name" {
  description = "DNS name of the ALB (point a CNAME/alias here)."
  value       = module.alb.alb_dns_name
}

output "vpc_id" {
  description = "VPC ID."
  value       = module.network.vpc_id
}

output "public_subnet_ids" {
  description = "Public subnet IDs."
  value       = module.network.public_subnet_ids
}

output "private_subnet_ids" {
  description = "Private subnet IDs."
  value       = module.network.private_subnet_ids
}

output "asg_name" {
  description = "Auto Scaling group name (used by the Ansible aws_ec2 inventory filters too)."
  value       = module.compute.asg_name
}

output "ami_id" {
  description = "Ubuntu AMI selected for the launch template."
  value       = module.compute.ami_id
}

output "app_security_group_id" {
  description = "Security group of the app instances."
  value       = module.compute.security_group_id
}

output "db_endpoint" {
  description = "RDS endpoint (host:port), or null when the database is disabled."
  value       = var.db_enabled ? module.database[0].db_endpoint : null
}

output "db_master_user_secret_arn" {
  description = "Secrets Manager ARN holding the DB master credentials."
  value       = var.db_enabled ? module.database[0].master_user_secret_arn : null
}

output "backups_bucket_name" {
  description = "S3 bucket for backups."
  value       = module.backups.bucket_name
}

output "alarm_topic_arn" {
  description = "SNS topic that receives CloudWatch alarms."
  value       = module.monitoring.sns_topic_arn
}

output "ansible_inventory_hint" {
  description = "Tag filters the Ansible aws_ec2 inventory should use."
  value = {
    "tag:Project"     = var.project
    "tag:Environment" = var.environment
    "tag:Role"        = "web"
    ssh_port          = var.ssh_port
  }
}
