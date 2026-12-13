output "asg_name" {
  description = "Name of the Auto Scaling group."
  value       = aws_autoscaling_group.app.name
}

output "launch_template_id" {
  description = "ID of the launch template."
  value       = aws_launch_template.app.id
}

output "ami_id" {
  description = "AMI the launch template uses."
  value       = local.ami_id
}

output "architecture" {
  description = "CPU architecture derived from the instance type."
  value       = local.architecture
}

output "security_group_id" {
  description = "Security group attached to the app instances."
  value       = aws_security_group.app.id
}

output "instance_role_name" {
  description = "Name of the IAM role assumed by the instances."
  value       = aws_iam_role.instance.name
}

output "instance_role_arn" {
  description = "ARN of the IAM role assumed by the instances."
  value       = aws_iam_role.instance.arn
}

output "ssh_ingress_enabled" {
  description = "Whether any SSH ingress rule was created."
  value       = local.ssh_ingress_enabled
}
