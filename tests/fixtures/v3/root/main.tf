# 3.x's root module called modules/grafana-cloud once, as module.grafana_cloud[0]
terraform {
  required_version = ">= 1.3"
}

module "grafana_cloud" {
  count  = 1
  source = "../grafana-cloud"
}

output "grafana_cloud_role_arn" {
  value = one(module.grafana_cloud[*].role_arn)
}
