# Renders the Alloy releases that modules/alloy plans, so tests can check what the charts produce. A module's own plan
# cannot, because the releases' values include IDs that Terraform only knows after it creates the Pod Identity
# associations. Only used by tests/alloy.tftest.hcl.

terraform {
  required_version = ">= 1.5"

  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = ">= 3.0"
    }
  }
}

variable "releases" {
  type = map(object({
    repository = string
    chart      = string
    version    = string
    namespace  = string
    values     = list(string)
  }))
  description = "The helm_releases output of modules/alloy"
}

data "helm_template" "alloy" {
  for_each = var.releases

  name       = each.key
  namespace  = each.value.namespace
  repository = each.value.repository
  chart      = each.value.chart
  version    = each.value.version
  values     = each.value.values
}

locals {
  values = { for name, release in var.releases : name => yamldecode(release.values[0]) }

  # Documents by kind, for each release
  documents = { for name, render in data.helm_template.alloy : name => {
    for document in [for part in split("\n---\n", render.manifest) : try(yamldecode("${part}\n"), null)] :
    document.kind => document... if document != null
  } }

  configs = { for name, values in local.values : name => values.alloy.configMap.content }

  # The DaemonSet, StatefulSet or Deployment that each release installs
  workloads = { for name, by_kind in local.documents : name => flatten([for kind in ["DaemonSet", "StatefulSet", "Deployment"] : lookup(by_kind, kind, [])])[0] }

  # The metric and device pairs the cAdvisor relabelling keeps, as regular expressions
  cadvisor = try(split("} // prometheus.relabel \"cadvisor\"", split("prometheus.relabel \"cadvisor\" {", local.configs["alloy-node"])[1])[0], "")
}

output "values" {
  description = "The values of each release"
  value       = local.values
}

output "rbac" {
  description = "The Roles, RoleBindings, ClusterRoles and ClusterRoleBindings of each release, by kind"
  value = { for name, by_kind in local.documents : name => {
    for kind, documents in by_kind : kind => documents[0] if contains(["Role", "RoleBinding", "ClusterRole", "ClusterRoleBinding"], kind)
  } }
}

output "services" {
  description = "The Services of each release, by name"
  value = { for name, by_kind in local.documents : name => {
    for service in lookup(by_kind, "Service", []) : service.metadata.name => service
  } }
}

output "pods" {
  description = "The pod spec of each release's workload: its containers, init containers and volumes"
  value       = { for name, workload in local.workloads : name => workload.spec.template.spec }
}

output "scrape_intervals" {
  description = "Every interval that each release's configuration scrapes at, without duplicates"
  value = { for name, config in local.configs : name => distinct(concat(
    [for match in regexall("scrape_interval = \"([0-9a-z]+)\"", config) : match[0]],
    [for match in regexall("replacement = \"([0-9a-z]+)\"\\s+target_label = \"__scrape_interval__\"", config) : match[0]],
  )) }
}

output "cadvisor_filesystem_regexes" {
  description = "The cAdvisor metric@device regular expressions that keep filesystem devices"
  value       = [for match in regexall("regex = \"(container_fs_[^\"]+@[^\"]+)\"", local.cadvisor) : match[0]]
}

output "cadvisor_network_regexes" {
  description = "The cAdvisor metric@interface regular expressions that keep network interfaces"
  value       = [for match in regexall("regex = \"(container_network_[^\"]+@[^\"]+)\"", local.cadvisor) : match[0]]
}
