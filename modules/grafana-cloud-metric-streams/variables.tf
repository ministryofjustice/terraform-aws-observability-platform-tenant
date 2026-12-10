variable "ingest_url" {
  type        = string
  description = "Grafana Cloud AWS Metric Streams ingest URL of the stack, https://aws-metric-streams-<Mimir cell ID>.<domain>/aws-metrics/api/v1/push"
  validation {
    condition     = can(regex("^https://aws-metric-streams-[a-z0-9-]+\\.[a-z0-9.-]+/aws-metrics/api/v1/push$", var.ingest_url))
    error_message = "ingest_url must look like https://aws-metric-streams-<Mimir cell ID>.<domain>/aws-metrics/api/v1/push"
  }
}

variable "access_key_secret_arn" {
  type        = string
  description = "ARN of the Secrets Manager secret holding the Firehose access key, '<Prometheus instance ID>:<metrics:write access policy token>'"
  validation {
    condition     = can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:.+$", var.access_key_secret_arn))
    error_message = "access_key_secret_arn must be the ARN of a Secrets Manager secret"
  }
}

variable "include_namespaces" {
  type        = list(string)
  description = "CloudWatch namespaces to stream, for example AWS/Lambda. At least one is required, so not all metrics are streamed by accident"
  validation {
    condition     = length(var.include_namespaces) > 0 && alltrue([for namespace in var.include_namespaces : length(trimspace(namespace)) > 0])
    error_message = "include_namespaces must contain at least one non-empty CloudWatch namespace"
  }
}

variable "name" {
  type        = string
  description = "Name of the metric stream, which prefixes the Firehose delivery stream, IAM roles and log group"
  default     = "grafana-cloud-metric-stream"
}

variable "buffering_interval" {
  type        = number
  description = "Seconds Firehose buffers metrics before delivering them to Grafana Cloud, from 60 to 900"
  default     = 60
  validation {
    condition     = var.buffering_interval >= 60 && var.buffering_interval <= 900
    error_message = "buffering_interval must be between 60 and 900 seconds"
  }
}

variable "log_retention_days" {
  type        = number
  description = "Days to keep Firehose's delivery error logs"
  default     = 365
}

variable "backup_retention_days" {
  type        = number
  description = "Days to keep batches that failed to deliver in the S3 backup bucket"
  default     = 14
  validation {
    condition     = var.backup_retention_days >= 1
    error_message = "backup_retention_days must be at least 1"
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to resources"
  default     = {}
}
