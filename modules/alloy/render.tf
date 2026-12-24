data "helm_template" "k8s_monitoring" {
  for_each = toset(distinct(compact([for collector in local.collectors : collector.render])))

  name       = "k8s-monitoring"
  namespace  = local.namespace
  repository = "https://grafana.github.io/helm-charts"
  chart      = "k8s-monitoring"
  version    = local.monitoring_chart

  values = [yamlencode(merge(local.renders[each.key], {
    cluster          = { name = var.cluster_name }
    global           = { scrapeInterval = local.scrape_interval }
    "alloy-operator" = { deploy = false }
    # Required for the features to render. Discarded: see local.features.
    destinations = {
      mimir = { type = "prometheus", url = "https://discarded.invalid/api/prom/push", secret = { embed = true } }
      loki  = { type = "loki", url = "https://discarded.invalid/loki/api/v1/push", secret = { embed = true } }
    }
  }))]
}

locals {
  # Rendered ConfigMaps by name, without the release prefix.
  rendered = merge([for render in data.helm_template.k8s_monitoring : {
    # Restore the newline that the separator consumes, which ends block scalars.
    for document in [for part in split("\n---\n", render.manifest) : try(yamldecode("${part}\n"), null)] :
    trimprefix(document.metadata.name, "k8s-monitoring-") => document.data
    if try(document.kind, "") == "ConfigMap"
  }]...)

  # Everything before the chart's destinations, which are replaced by trusted.alloy.tftpl.
  features = {
    for name, collector in local.collectors :
    name => collector.render == null ? "" : split("\n// Destination: ", local.rendered[name]["config.alloy"])[0]
  }

  found = {
    for name, features in local.features : name => {
      for patch, edit in local.patches : patch => length(split(edit[0], features)) - 1
    }
  }

  # Ordered: kubelet TLS before the general skip-verify edit, and the Alloy routes before the general metrics route.
  configs = {
    for name, features in local.features : name => join("\n", [
      replace(replace(replace(replace(replace(replace(replace(replace(features,
        local.patches.kubelet_tls[0], local.patches.kubelet_tls[1]),
        local.patches.skip_verify[0], local.patches.skip_verify[1]),
        local.patches.node_pods[0], local.patches.node_pods[1]),
        local.patches.honor_labels[0], local.patches.honor_labels[1]),
        local.patches.alloy_metrics[0], local.patches.alloy_metrics[1]),
        local.patches.self_reporting[0], local.patches.self_reporting[1]),
        local.patches.metrics[0], local.patches.metrics[1]),
      local.patches.logs[0], local.patches.logs[1]),
      templatefile("${path.module}/templates/trusted.alloy.tftpl", {
        cluster         = var.cluster_name
        alloy_namespace = local.namespace
        metrics         = local.collectors[name].metrics
        logs            = local.collectors[name].logs
        otlp            = local.collectors[name].otlp
        metrics_url     = local.stack.metrics_url
        logs_url        = local.stack.logs_url
        otlp_url        = local.stack.otlp_url
        otlp_user       = local.stack.id
        otlp_strip      = "^(k8s[.].*|loki[.].*|cluster|k8s_cluster_name|namespace|pod|is_alloy|business_unit|product|environment|is_production|owner)$"
      })
    ])
  }
}
