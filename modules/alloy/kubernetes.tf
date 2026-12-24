resource "kubernetes_namespace_v1" "alloy" {
  count = local.enabled ? 1 : 0

  metadata {
    name   = local.namespace
    labels = { "pod-security.kubernetes.io/enforce" = "restricted" }
    # Where Observability Platform recorded that access to this cluster's data in Grafana was verified
    annotations = { "observability-platform.justice.gov.uk/access-verification" = trimspace(var.access_verification) }
  }
}

# The chart's self-reporting metrics read this file.
resource "kubernetes_config_map_v1" "release_info" {
  count = local.metrics ? 1 : 0

  metadata {
    name      = "k8s-monitoring-release-info"
    namespace = kubernetes_namespace_v1.alloy[0].metadata[0].name
  }
  data = local.rendered["release-info"]
}

# CP3 app namespaces deny ingress by default (app-baseline). Admit only the
# collector that scrapes annotated pods, and only to a container port named
# metrics. OTLP push needs no change: it is egress from the application.
# Fields: aws/amazon-network-policy-controller-k8s api/v1alpha1/clusternetworkpolicy_types.go.
resource "kubernetes_manifest" "app_metrics" {
  count = local.metrics ? 1 : 0

  manifest = {
    apiVersion = "networking.k8s.aws/v1alpha1"
    kind       = "ClusterNetworkPolicy"
    metadata   = { name = "grafana-alloy-app-metrics" }
    spec = {
      # Admin tier is evaluated before namespace NetworkPolicies, so the
      # app-baseline default deny does not block these scrapes.
      tier     = "Admin"
      priority = 100
      subject = {
        namespaces = { matchLabels = { "container-platform/managed-by" = "app-baseline" } }
      }
      ingress = [{
        name   = "grafana-alloy-metrics"
        action = "Accept"
        from = [{
          pods = {
            namespaceSelector = { matchLabels = { "kubernetes.io/metadata.name" = local.namespace } }
            podSelector       = { matchLabels = local.cluster_labels }
          }
        }]
        ports = [{ namedPort = "metrics" }]
      }]
    }
  }

  depends_on = [helm_release.alloy]
}
