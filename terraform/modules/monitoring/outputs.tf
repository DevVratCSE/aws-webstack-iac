output "sns_topic_arn" {
  description = "ARN of the alarm SNS topic."
  value       = aws_sns_topic.alarms.arn
}

output "alarm_names" {
  description = "Names of all alarms created."
  value = concat(
    [
      aws_cloudwatch_metric_alarm.asg_cpu_high.alarm_name,
      aws_cloudwatch_metric_alarm.alb_5xx.alarm_name,
      aws_cloudwatch_metric_alarm.target_5xx.alarm_name,
      aws_cloudwatch_metric_alarm.unhealthy_hosts.alarm_name,
    ],
    aws_cloudwatch_metric_alarm.rds_cpu_high[*].alarm_name,
    aws_cloudwatch_metric_alarm.rds_free_storage_low[*].alarm_name,
  )
}
