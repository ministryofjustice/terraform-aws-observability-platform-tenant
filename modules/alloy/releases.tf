# Orders the collectors after whatever the caller passes in wait_for, without making Terraform wait to plan them
resource "terraform_data" "wait_for" {
  input = var.wait_for
}

resource "helm_release" "alloy" {
  for_each = local.collectors

  name            = each.key
  namespace       = kubernetes_namespace_v1.alloy[0].metadata[0].name
  repository      = "https://grafana.github.io/helm-charts"
  chart           = "alloy"
  version         = local.alloy_chart
  atomic          = true
  cleanup_on_fail = true
  timeout         = 300

  values = [yamlencode({
    image          = { digest = local.image_digest }
    crds           = { create = false }
    configReloader = { enabled = false }
    # Only the OTLP receiver has a Service, and only a ClusterIP one.
    service        = { enabled = each.value.otlp, type = "ClusterIP" }
    serviceAccount = { name = each.key }
    # Alloy's HTTP port serves only alloy-cluster, which scrapes Alloy's metrics
    # and gossips between its own replicas. OTLP is open to in-cluster pods.
    networkPolicy = {
      enabled     = true
      policyTypes = ["Ingress"]
      egress      = []
      ingress = concat(
        [{
          from  = [{ podSelector = { matchLabels = local.cluster_labels } }]
          ports = [{ port = 12345, protocol = "TCP" }]
        }],
        each.value.otlp ? [{
          from  = [{ namespaceSelector = {} }]
          ports = [{ port = 4317, protocol = "TCP" }, { port = 4318, protocol = "TCP" }]
        }] : []
      )
    }
    # Least privilege, overriding the chart default. No Secret or ConfigMap
    # access, and no nodes/proxy, which can be abused to run commands in pods
    # through the kubelet. The kubelet authorises direct /metrics/* requests as
    # the nodes/metrics subresource.
    # Alloy 1.17.0 serialises both lists under one ClusterRole rules key.
    # An empty list followed by rule items is invalid YAML. Keep both overrides
    # non-empty: namespace discovery is common to every collector.
    rbac = {
      rules        = [{ apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] }]
      clusterRules = local.rbac[each.key]
    }
    global = {
      podSecurityContext = {
        runAsNonRoot   = true
        runAsUser      = 65534
        runAsGroup     = 65534
        fsGroup        = 65534
        seccompProfile = { type = "RuntimeDefault" }
      }
    }
    controller = merge(each.value.controller, {
      podAnnotations = {
        "k8s.grafana.com/logs.job" = "integrations/alloy"
        # Restart pods when the role's associations change.
        "platform.justice.gov.uk/pod-identity-association" = time_sleep.pod_identity[0].id
      }
      volumes = {
        extra = concat(
          [
            { name = "credentials", emptyDir = { medium = "Memory", sizeLimit = "1Mi" } },
            { name = "storage", emptyDir = { sizeLimit = "1Gi" } }
          ],
          each.key == "alloy-cluster" ? [{ name = "release-info", configMap = { name = kubernetes_config_map_v1.release_info[0].metadata[0].name } }] : []
        )
      }
      # Resolve the partial ARN once. Only non-secret stack user IDs are read from tags.
      initContainers = [merge(local.credential_container, {
        name    = "load-credential"
        command = ["/bin/sh", "-ec"]
        args = [<<-SH
          umask 077
          aws secretsmanager describe-secret --secret-id "$SECRET_ID" --output text \
            --query "[ARN, Tags[?Key=='prometheus_user_id'].Value | [0], Tags[?Key=='logs_user_id'].Value | [0]]" > /tmp/metadata
          read -r arn metrics logs < /tmp/metadata
          case "$metrics:$logs" in
            *[!0-9:]*|:*|*:) echo 'Missing or invalid Grafana Cloud user IDs' >&2; exit 1 ;;
          esac
          printf '%s' "$metrics" > /tmp/metrics
          printf '%s' "$logs" > /tmp/logs
          aws secretsmanager get-secret-value --secret-id "$arn" --query SecretString --output text > /tmp/token
        SH
        ]
      })]
      # Then read the token again every credential_refresh_seconds, so that Observability Platform can renew it
      # without restarting the collectors. Alloy picks up a new /run/grafana/token by itself, and only this container
      # can write it. The user IDs are not refreshed. Without -e, because a failed read must not stop the loop.
      extraContainers = [merge(local.credential_container, {
        name    = "refresh-credential"
        command = ["/bin/sh", "-c"]
        args    = [file("${path.module}/templates/refresh-credential.sh")]
        env = concat(local.credential_container.env, [
          { name = "TOKEN_FILE", value = "/tmp/token" },
          { name = "REFRESH_SECONDS", value = tostring(local.credential_refresh_seconds) }
        ])
      })]
    })
    alloy = {
      enableReporting = false
      securityContext = local.security_context
      # prometheus.enrich and loki.enrich join data to trusted namespace metadata.
      stabilityLevel = "public-preview"
      clustering     = { enabled = each.key == "alloy-cluster" }
      resources      = each.value.resources
      extraPorts = each.value.otlp ? [
        { name = "otlp-grpc", port = 4317, targetPort = 4317, protocol = "TCP" },
        { name = "otlp-http", port = 4318, targetPort = 4318, protocol = "TCP" }
      ] : []
      mounts = {
        extra = concat(
          [
            { name = "credentials", mountPath = "/run/grafana", readOnly = true },
            { name = "storage", mountPath = "/tmp" }
          ],
          each.key == "alloy-cluster" ? [{ name = "release-info", mountPath = "/etc/release-info", readOnly = true }] : []
        )
      }
      configMap = { content = local.configs[each.key] }
    }
  })]

  lifecycle {
    precondition {
      condition     = local.found[each.key] == local.patch_counts[each.key]
      error_message = "The k8s-monitoring chart's rendered configuration for ${each.key} has changed: ${jsonencode(local.found[each.key])}. Review the chart upgrade and update the patches in locals.tf."
    }
    precondition {
      condition = alltrue([for unsafe in [
        "insecure_skip_verify = true", "honor_labels = true", "remote.kubernetes.secret",
        "prometheus.remote_write.mimir", "loki.write.loki", "otelcol.exporter.prometheus.mimir", "otelcol.exporter.loki.loki",
      ] : !strcontains(local.configs[each.key], unsafe)])
      error_message = "The ${each.key} configuration skips TLS verification, honours target labels, reads Secrets or bypasses the trusted stages."
    }
  }

  depends_on = [
    aws_iam_role_policy.alloy,
    time_sleep.pod_identity,
    terraform_data.wait_for,
  ]
}
