output "role_arn" {
  description = "ARN of the Alloy collectors' IAM role, or null if no signal is enabled. Observability Platform's secret and KMS key policies trust the role by its name, '<cluster_name>-grafana-alloy'"
  value       = one(aws_iam_role.alloy[*].arn)
}

output "role_name" {
  description = "Name of the Alloy collectors' IAM role, '<cluster_name>-grafana-alloy'"
  value       = local.role_name
}

output "namespace" {
  description = "Namespace that Alloy runs in"
  value       = local.namespace
}

output "collectors" {
  description = "Names of the collectors, which are also their Helm releases, service accounts and Pod Identity associations"
  value       = sort(keys(local.collectors))
}

output "scrape_interval" {
  description = "How often metrics are scraped, set by workload_environment"
  value       = local.scrape_interval
}

output "otlp_http_endpoint" {
  description = "In-cluster OTLP/HTTP endpoint for applications to push telemetry to, or null if the traces receiver is not enabled"
  value       = local.traces ? "http://alloy-receiver.${local.namespace}.svc.cluster.local:4318" : null
}

output "otlp_grpc_endpoint" {
  description = "In-cluster OTLP/gRPC endpoint for applications to push telemetry to, or null if the traces receiver is not enabled"
  value       = local.traces ? "alloy-receiver.${local.namespace}.svc.cluster.local:4317" : null
}

output "helm_releases" {
  description = "The Helm releases that install the collectors, by name, with their chart and values as installed"
  value = { for name, release in helm_release.alloy : name => {
    repository = release.repository
    chart      = release.chart
    version    = release.version
    namespace  = release.namespace
    values     = release.values
  } }
}
