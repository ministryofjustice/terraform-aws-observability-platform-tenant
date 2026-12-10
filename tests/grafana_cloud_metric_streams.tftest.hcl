mock_provider "aws" {
  override_during = plan

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "eu-west-2"
    }
  }

  mock_data "aws_secretsmanager_secret_version" {
    defaults = {
      secret_string = "1234567:glc_example"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mock"
      id  = "mock"
    }
  }
}

variables {
  observability_platform_account_id = "222222222222"
}

run "metric_streams_disabled_by_default" {
  command = plan

  assert {
    condition     = length(module.grafana_cloud_metric_streams) == 0
    error_message = "Metric streams should be opt-in"
  }

  assert {
    condition     = output.grafana_cloud_metric_stream_arn == null
    error_message = "The metric stream ARN should be null when metric streams are not enabled"
  }
}

run "metric_streams_enabled" {
  command = plan

  variables {
    grafana_cloud = {
      stack = "development"
      metric_streams = {
        enabled               = true
        ingest_url            = "https://aws-metric-streams-prod-70.grafana.net/aws-metrics/api/v1/push"
        access_key_secret_arn = "arn:aws:secretsmanager:eu-west-2:111111111111:secret:grafana-cloud/metric-streams-AbCdEf"
      }
    }
  }

  assert {
    condition     = length(module.grafana_cloud_metric_streams) == 1
    error_message = "Metric streams should be created when enabled"
  }
}

run "metric_streams_resources" {
  command = plan

  module {
    source = "./modules/grafana-cloud-metric-streams"
  }

  variables {
    ingest_url            = "https://aws-metric-streams-prod-70.grafana.net/aws-metrics/api/v1/push"
    access_key_secret_arn = "arn:aws:secretsmanager:eu-west-2:111111111111:secret:grafana-cloud/metric-streams-AbCdEf"
    include_namespaces    = ["AWS/Lambda", "AWS/ECS"]
  }

  assert {
    condition     = aws_cloudwatch_metric_stream.this.output_format == "opentelemetry1.0"
    error_message = "The metric stream should use OpenTelemetry 1.0"
  }

  assert {
    condition     = toset([for filter in aws_cloudwatch_metric_stream.this.include_filter : filter.namespace]) == toset(["AWS/Lambda", "AWS/ECS"])
    error_message = "Only the configured namespaces should be streamed"
  }

  assert {
    condition     = aws_kinesis_firehose_delivery_stream.this.http_endpoint_configuration[0].url == "https://aws-metric-streams-prod-70.grafana.net/aws-metrics/api/v1/push"
    error_message = "Firehose should deliver to the ingest URL"
  }

  assert {
    condition     = aws_kinesis_firehose_delivery_stream.this.http_endpoint_configuration[0].s3_backup_mode == "FailedDataOnly"
    error_message = "Only failed batches should be backed up"
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.backup.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "The backup bucket should be encrypted"
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.backup.rule).expiration).days == 14
    error_message = "Failed batches should expire after 14 days by default"
  }
}

run "metric_streams_custom_namespaces" {
  command = plan

  variables {
    grafana_cloud = {
      metric_streams = {
        enabled               = true
        ingest_url            = "https://aws-metric-streams-prod-70.grafana.net/aws-metrics/api/v1/push"
        access_key_secret_arn = "arn:aws:secretsmanager:eu-west-2:111111111111:secret:grafana-cloud/metric-streams-AbCdEf"
        include_namespaces    = ["AWS/RDS"]
      }
    }
  }

  assert {
    condition     = length(module.grafana_cloud_metric_streams) == 1
    error_message = "Metric streams should be created with custom namespaces"
  }
}

run "metric_streams_not_created_when_grafana_cloud_disabled" {
  command = plan

  variables {
    grafana_cloud = {
      enabled = false
      metric_streams = {
        enabled               = true
        ingest_url            = "https://aws-metric-streams-prod-70.grafana.net/aws-metrics/api/v1/push"
        access_key_secret_arn = "arn:aws:secretsmanager:eu-west-2:111111111111:secret:grafana-cloud/metric-streams-AbCdEf"
      }
    }
  }

  assert {
    condition     = length(module.grafana_cloud_metric_streams) == 0
    error_message = "Metric streams need Grafana Cloud to be enabled"
  }
}

run "metric_streams_require_ingest_url_and_secret" {
  command = plan

  variables {
    grafana_cloud = {
      metric_streams = {
        enabled = true
      }
    }
  }

  expect_failures = [var.grafana_cloud]
}

run "metric_streams_reject_empty_namespaces" {
  command = plan

  variables {
    grafana_cloud = {
      metric_streams = {
        enabled               = true
        ingest_url            = "https://aws-metric-streams-prod-70.grafana.net/aws-metrics/api/v1/push"
        access_key_secret_arn = "arn:aws:secretsmanager:eu-west-2:111111111111:secret:grafana-cloud/metric-streams-AbCdEf"
        include_namespaces    = []
      }
    }
  }

  expect_failures = [var.grafana_cloud]
}
