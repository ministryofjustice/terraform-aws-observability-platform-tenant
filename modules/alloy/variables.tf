variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster. It labels all of the cluster's telemetry, and names the IAM role '<cluster_name>-grafana-alloy' and the Observability Platform secret 'grafana-cloud/ingest/<cluster_name>' that Observability Platform's policies trust"
  validation {
    # The name ends up inside quoted strings in Alloy's configuration. The role name is limited to 64 characters
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9_-]*$", var.cluster_name)) && length(var.cluster_name) <= 50
    error_message = "cluster_name must be up to 50 letters, numbers, hyphens and underscores, starting with a letter or number"
  }
}

variable "stack" {
  type        = string
  description = "Observability Platform Grafana Cloud stack to send telemetry to: 'development' or 'production'. It sets the stack ID that the OTLP gateway authenticates with. Both stacks use the same Mimir, Loki and OTLP gateway PrivateLink endpoints. observability_platform_account_id must be the account of the Observability Platform environment that manages the stack"
  default     = "production"
  validation {
    condition     = contains(["development", "production"], var.stack)
    error_message = "stack must be 'development' or 'production'"
  }
}

variable "observability_platform_account_id" {
  type        = string
  description = "Account ID of the Observability Platform environment that manages the stack, which holds the secret with the write token: the development environment for the 'development' stack and the production environment for 'production'. If you are running on Modernisation Platform you can use 'local.environment_management.account_ids[\"observability-platform-development\"]' or 'local.environment_management.account_ids[\"observability-platform-production\"]'"
  validation {
    condition     = can(regex("^[0-9]{12}$", var.observability_platform_account_id))
    error_message = "Account ID must be a 12-digit number (https://docs.aws.amazon.com/accounts/latest/reference/manage-acct-identifiers.html)"
  }
}

variable "workload_environment" {
  type        = string
  description = "Whether the cluster runs 'production' or 'test' workloads. Production clusters scrape metrics every 30 seconds and test clusters every 60 seconds. This is not the Grafana Cloud stack: most non-live clusters still send to the production stack"
  validation {
    condition     = contains(["production", "test"], var.workload_environment)
    error_message = "workload_environment must be 'production' or 'test'"
  }
}

variable "access_verification" {
  type        = string
  description = "URL of the Observability Platform or Modernisation Platform environments issue or pull request (or a comment on one) recording that access to this cluster's data in Grafana was verified. Alloy sends data only once the people who should see it, and nobody else, can. The module checks the URL's form, not its content"
  validation {
    condition = can(regex(
      "^https://github[.]com/ministryofjustice/(observability-platform|modernisation-platform-environments)/(issues|pull)/[1-9][0-9]*(#issuecomment-[0-9]+)?$",
      trimspace(var.access_verification)
    ))
    error_message = "access_verification must be the URL of an issue or pull request in ministryofjustice/observability-platform or ministryofjustice/modernisation-platform-environments, optionally ending in a #issuecomment-<ID> anchor"
  }
}

variable "signals" {
  type = object({
    metrics = optional(bool, true)
    logs    = optional(bool, true)
    events  = optional(bool, true)
    traces  = optional(bool, true)
  })
  description = <<-EOT
    The signals to collect. Each one runs its own collectors, with only the access it needs, so turn on only what you use.

    - metrics: kubelet, cAdvisor, kube-state-metrics, node-exporter, API server, Alloy's own and annotated application pods' metrics. Allows Alloy to scrape application pods in app-baseline namespaces. Also lets the OTLP receiver forward applications' OTLP metrics.
    - logs: every pod's logs, read through the Kubernetes API. Also lets the OTLP receiver forward applications' OTLP logs.
    - events: Kubernetes events, as logs.
    - traces: the in-cluster OTLP receiver, which applications push traces, and metrics and logs if those signals are on, to. It always accepts traces.
  EOT
  default     = {}
  nullable    = false
}

variable "service_namespaces" {
  type        = list(string)
  description = "Namespaces whose Services Alloy may scrape when they have the prometheus.io/scrape annotation. Service discovery cannot verify who owns the backends, so only list namespaces that are managed by the platform. Pods are scraped in every namespace: tenants always opt in on the pod itself"
  default = [
    "cert-manager", "envoy-gateway-system", "external-dns", "gatekeeper-system",
    "kube-system", "logging", "monitoring", "opentelemetry-operator-system",
  ]
  validation {
    # The names are used in a regular expression
    condition     = alltrue([for namespace in var.service_namespaces : can(regex("^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", namespace))])
    error_message = "service_namespaces must be Kubernetes namespace names: lower case letters, numbers and hyphens"
  }
}

variable "collector_resources" {
  type = map(object({
    requests = optional(map(string), {})
    limits   = optional(map(string), {})
  }))
  description = "CPU and memory for a collector, by name: alloy-node, alloy-cluster, alloy-events or alloy-receiver. Each request or limit you set replaces the default for it. The defaults are sized for a small cluster, so check your own"
  default     = {}
  nullable    = false
  validation {
    condition     = alltrue([for name in keys(var.collector_resources) : contains(["alloy-node", "alloy-cluster", "alloy-events", "alloy-receiver"], name)])
    error_message = "collector_resources can only set alloy-node, alloy-cluster, alloy-events and alloy-receiver"
  }
}

variable "wait_for" {
  type        = any
  description = "Something to install Alloy after, for example the kube-state-metrics Helm release's ID, so that the exporters it scrapes exist first. It is only used to order resources: Terraform plans the collectors' configuration without waiting, unlike with a module-level depends_on"
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to resources"
  default     = {}
}
