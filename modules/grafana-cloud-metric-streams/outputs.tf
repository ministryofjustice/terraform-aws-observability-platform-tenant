output "metric_stream_arn" {
  description = "ARN of the CloudWatch metric stream"
  value       = aws_cloudwatch_metric_stream.this.arn
}

output "firehose_delivery_stream_arn" {
  description = "ARN of the Firehose delivery stream"
  value       = aws_kinesis_firehose_delivery_stream.this.arn
}

output "backup_bucket_name" {
  description = "Name of the S3 bucket holding batches that failed to deliver"
  value       = aws_s3_bucket.backup.id
}

output "log_group_name" {
  description = "Name of the CloudWatch log group holding Firehose delivery errors"
  value       = aws_cloudwatch_log_group.firehose.name
}
