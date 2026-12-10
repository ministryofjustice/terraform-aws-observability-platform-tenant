output "amazon_managed_grafana_role_arn" {
  description = "ARN of the Amazon Managed Grafana role, or null if Amazon Managed Grafana is not enabled"
  value       = one(module.amazon_managed_grafana[*].role_arn)
}

output "grafana_cloud_role_arn" {
  description = "ARN of the Grafana Cloud role, or null if Grafana Cloud is not enabled"
  value       = one(module.grafana_cloud[*].role_arn)
}

output "grafana_cloud_pdc_agent_execution_role_arn" {
  description = "ARN of the PDC agent execution role, or null if the PDC agent is not enabled"
  value       = one(module.grafana_cloud[*].pdc_agent_execution_role_arn)
}

output "grafana_cloud_pdc_agent_restarter_role_arn" {
  description = "ARN of the PDC agent restarter role, or null if the PDC agent is not enabled"
  value       = one(module.grafana_cloud[*].pdc_agent_restarter_role_arn)
}

output "grafana_cloud_pdc_agent_security_group_id" {
  description = "ID of the PDC agent security group, to allow it into data sources' security groups, or null if the PDC agent is not enabled"
  value       = one(module.grafana_cloud[*].pdc_agent_security_group_id)
}

output "grafana_cloud_metric_stream_arn" {
  description = "ARN of the CloudWatch metric stream to Grafana Cloud, or null if metric streams are not enabled"
  value       = one(module.grafana_cloud_metric_streams[*].metric_stream_arn)
}

output "grafana_cloud_metric_stream_firehose_arn" {
  description = "ARN of the Firehose delivery stream for the metric stream, or null if metric streams are not enabled"
  value       = one(module.grafana_cloud_metric_streams[*].firehose_delivery_stream_arn)
}

output "grafana_cloud_metric_stream_backup_bucket_name" {
  description = "Name of the S3 bucket holding metric batches that failed to deliver, or null if metric streams are not enabled"
  value       = one(module.grafana_cloud_metric_streams[*].backup_bucket_name)
}
