# Changelog

## Unreleased

### Added

- Opt-in `grafana_cloud.metric_streams` (default disabled), a `grafana-cloud-metric-streams` submodule that streams selected CloudWatch namespaces (default `AWS/Lambda`, `AWS/ECS`) to Grafana Cloud with a CloudWatch metric stream and Firehose, with an encrypted S3 backup bucket, IAM roles and an error log group. The access key is read from Secrets Manager but is stored in the Terraform state. Outputs `grafana_cloud_metric_stream_arn`, `grafana_cloud_metric_stream_firehose_arn` and `grafana_cloud_metric_stream_backup_bucket_name`.
- `enable_amazon_managed_grafana`, defaulting to `true`, to let Grafana Cloud / PDC-only tenants skip the AMG role and its policy attachments.
- A module `moved` block preserving existing AMG resources when upgrading to the counted module. Earlier root-resource moves remain supported.

### Changed

- `amazon_managed_grafana_role_arn` returns `null` when AMG is disabled. Disabling AMG on an existing tenant plans removal of its AMG resources; Grafana Cloud and PDC remain unchanged.

### Fixed

- The PDC agent task definition no longer shows a perpetual diff and replacement, by setting the empty `linuxParameters.capabilities.add` list that ECS returns.
