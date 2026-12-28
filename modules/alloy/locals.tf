locals {
  # Observability Platform's KMS key and secret policies trust the role "<cluster>-grafana-alloy" by name, and
  # the Alloy namespace is the one that its telemetry labels as Alloy's own.
  namespace = "grafana-alloy"
  role_name = "${var.cluster_name}-${local.namespace}"

  metrics = var.signals.metrics
  logs    = var.signals.logs
  events  = var.signals.events
  traces  = var.signals.traces
  enabled = local.metrics || local.logs || local.events || local.traces

  # Observability Platform's Grafana Cloud stacks, managed in modernisation-platform-environments
  # (observability-platform/grafana-cloud-stack.tf). Both are in the Grafana Cloud cell prod-gb-south-1 and use the same
  # metrics, logs and OTLP gateway services, so they share the PrivateLink endpoints that collectors push to. Modernisation
  # Platform reviewed those from the Grafana portal for both stacks and shares them through its centralised endpoints hub
  # (modernisation-platform: core-network-services/vpc-endpoints-grafana-ingest.tf, grafana_ingest_cells), where its tests
  # assert it. A stack in another cell would need its own. Only the stack's ID differs: the OTLP gateway authenticates with
  # it. The Mimir and Loki user IDs come from the ingest secret's tags, which Observability Platform sets from each stack.
  ingest_endpoints = {
    metrics_url = "https://mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net/api/prom/push"
    logs_url    = "https://loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net/loki/api/v1/push"
    # OTLP/HTTP only
    otlp_url = "https://prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net/otlp"
  }
  stacks = {
    development = merge(local.ingest_endpoints, { id = "1907843" })
    production  = merge(local.ingest_endpoints, { id = "1907875" })
  }
  stack = local.stacks[var.stack]

  # Scrape metrics twice as often in production, by the cluster's workloads rather than by its Grafana Cloud stack
  scrape_intervals = { production = "30s", test = "60s" }
  scrape_interval  = local.scrape_intervals[var.workload_environment]

  # Observability Platform creates the secret and its KMS key in its own account. Secrets Manager adds a random
  # suffix to the secret's ARN, so this is a partial ARN without it, which Secrets Manager resolves.
  observability_platform_region = "eu-west-2"
  secret                        = "arn:aws:secretsmanager:${local.observability_platform_region}:${var.observability_platform_account_id}:secret:grafana-cloud/ingest/${var.cluster_name}"

  security_context = {
    readOnlyRootFilesystem   = true
    allowPrivilegeEscalation = false
    capabilities             = { drop = ["ALL"] }
  }

  # The init container that loads the ingest credential and the container that keeps it current run the same AWS CLI
  # image, as the same user, with the same Pod Identity role, secret and credentials volume.
  credential_container = {
    image           = "public.ecr.aws/aws-cli/aws-cli:2.44.1@sha256:376715c9991e3370ee6580edaf4eaf488a4d9a04274b35bd9db76771f9e0d959"
    securityContext = local.security_context
    resources       = { requests = { cpu = "10m", memory = "64Mi" }, limits = { memory = "256Mi" } }
    volumeMounts    = [{ name = "credentials", mountPath = "/tmp" }]
    env = [
      { name = "SECRET_ID", value = local.secret },
      { name = "AWS_EC2_METADATA_DISABLED", value = "true" },
      { name = "HOME", value = "/tmp" }
    ]
  }

  # How often the credential is read again. Observability Platform has to keep the token that it replaces valid for
  # longer than this, and than a missed read: see the README.
  credential_refresh_seconds = 300

  # Grafana's Kubernetes Monitoring chart is rendered only for its generated
  # Alloy configuration: alloy-operator, its CRDs and Alloy resources are never
  # deployed. Each collector runs from the plain Alloy chart with its own
  # least-privilege RBAC. Upgrading either chart must pass the tests in this module.
  monitoring_chart = "4.6.4"
  alloy_chart      = "1.17.0"
  image_digest     = "sha256:b209f37fad4426ba7ce4bc9911a5b4db3d369502543558845c7d3699fd48fb74" # v1.23.0

  default_resources = {
    "alloy-node"     = { requests = { cpu = "100m", memory = "256Mi" }, limits = { memory = "1Gi" } }
    "alloy-cluster"  = { requests = { cpu = "250m", memory = "512Mi" }, limits = { memory = "2Gi" } }
    "alloy-events"   = { requests = { cpu = "50m", memory = "128Mi" }, limits = { memory = "512Mi" } }
    "alloy-receiver" = { requests = { cpu = "100m", memory = "256Mi" }, limits = { memory = "1Gi" } }
  }
  resources = { for name, defaults in local.default_resources : name => {
    requests = merge(defaults.requests, try(var.collector_resources[name].requests, {}))
    limits   = merge(defaults.limits, try(var.collector_resources[name].limits, {}))
  } }

  # Collectors, which each run from their own release. alloy-cluster is the only collector that scrapes annotated
  # application pods. The metrics and logs flags say which of the trusted stages below the collector gets.
  collectors = { for name, collector in {
    # One per node: that node's kubelet, cAdvisor, probes, node-exporter and pod logs.
    "alloy-node" = {
      enabled = local.metrics || local.logs, render = "node", metrics = local.metrics, logs = local.logs, otlp = false
      # Tolerate every taint so that every node's kubelet is scraped.
      controller = { type = "daemonset", tolerations = [{ operator = "Exists" }] }
    }
    # Clustered: KSM, the API server, annotated pods and platform Services, and Alloy's own metrics.
    "alloy-cluster" = {
      enabled    = local.metrics, render = "cluster", metrics = true, logs = false, otlp = false
      controller = { type = "statefulset", replicas = 2 }
    }
    # A single instance, so that Kubernetes events are not duplicated.
    "alloy-events" = {
      enabled    = local.events, render = "cluster", metrics = false, logs = true, otlp = false
      controller = { type = "deployment", replicas = 1, updateStrategy = { type = "Recreate" } }
    }
    # In-cluster OTLP receiver behind a ClusterIP Service.
    "alloy-receiver" = {
      enabled    = local.traces, render = null, metrics = local.metrics, logs = local.logs, otlp = true
      controller = { type = "deployment", replicas = 2 }
    }
  } : name => merge(collector, { resources = local.resources[name] }) if collector.enabled }

  # The pods that Alloy's own metrics, and the application metrics it scrapes, are served from
  cluster_labels = { "app.kubernetes.io/name" = "alloy", "app.kubernetes.io/instance" = "alloy-cluster" }

  # Only these discovery rules and settings change the chart's feature defaults.
  # The chart's default job labels are kept for Grafana Cloud Kubernetes Monitoring.
  # Service discovery cannot verify the namespace of the backends. Only trust
  # platform-managed namespaces; tenants always opt in on the pod itself.
  node_local = <<-EOT
    rule {
      source_labels = ["__meta_kubernetes_node_name"]
      regex         = sys.env("K8S_NODE_NAME")
      action        = "keep"
    }
  EOT
  kubelet    = { enabled = true, metricsTuning = { useDefaultAllowList = false }, extraDiscoveryRules = local.node_local }
  renders = {
    node = {
      clusterMetrics = {
        enabled         = local.metrics
        collector       = "alloy-node"
        kubelet         = local.kubelet
        kubeletResource = local.kubelet
        kubeletProbes   = local.kubelet
        cadvisor = merge(local.kubelet, {
          metricsTuning = {
            useDefaultAllowList      = false
            dropEmptyContainerLabels = false
            dropEmptyImageLabels     = false
            # Helm replaces lists, so retain the chart defaults alongside container writable layers.
            keepPhysicalFilesystemDevices = ["mmcblk.p.+", "nvme.+", "rbd.+", "sd.+", "vd.+", "xvd.+", "dasd.+", "overlay.+"]
          }
        })
        apiServer          = { enabled = false }
        kube-state-metrics = { enabled = false }
      }
      hostMetrics = {
        enabled = local.metrics
        linuxHosts = {
          enabled             = true
          collector           = "alloy-node"
          namespace           = "monitoring"
          labelMatchers       = { "app.kubernetes.io/name" = "prometheus-node-exporter" }
          metricsTuning       = { useDefaultAllowList = false }
          extraDiscoveryRules = replace(local.node_local, "__meta_kubernetes_node_name", "__meta_kubernetes_pod_node_name")
        }
      }
      # Gatekeeper requires the restricted pod security standard on grafana-alloy,
      # which forbids the hostPath mounts needed to read node log files. Each
      # node's collector streams its own pods' logs through the API server.
      podLogsViaKubernetesApi = {
        enabled   = local.logs
        collector = "alloy-node"
        # Index labels are a fixed set from pod metadata. Pod annotations
        # cannot add labels or replace the discovered namespace.
        extraDiscoveryRules = <<-EOT
          rule {
            source_labels = ["__meta_kubernetes_namespace"]
            target_label  = "namespace"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_node_name"]
            target_label  = "node"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_controller_kind"]
            target_label  = "controller_kind"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_controller_name"]
            target_label  = "controller"
          }
          rule {
            action = "labelkeep"
            regex  = "__.+|namespace|pod|container|job|service_name|service_namespace|service_instance_id|app_kubernetes_io_name|tmp_container_runtime|node|controller_kind|controller"
          }
        EOT
        structuredMetadata = {
          "k8s.pod.name" = "k8s.pod.name", pod = "pod", "service.instance.id" = "service.instance.id"
          node           = "node", controller_kind = "controller_kind", controller = "controller"
        }
      }
      selfReporting = { enabled = false }
      collectors = {
        # Clustering satisfies the chart's validation only. The DaemonSet runs
        # without clustering, so each pod keeps every target on its own node.
        "alloy-node" = { presets = ["daemonset"], alloy = { clustering = { enabled = true } } }
      }
    }
    cluster = {
      clusterMetrics = {
        enabled         = local.metrics
        collector       = "alloy-cluster"
        kubelet         = { enabled = false }
        kubeletResource = { enabled = false }
        kubeletProbes   = { enabled = false }
        cadvisor        = { enabled = false }
        apiServer       = { enabled = true, metricsTuning = { useDefaultAllowList = false } }
        kube-state-metrics = {
          discoveryType = "pod"
          namespace     = "monitoring"
          labelMatchers = { "app.kubernetes.io/name" = "kube-state-metrics" }
          metricsTuning = { useDefaultAllowList = false }
          # Object labels and annotations are workload-controlled.
          extraMetricProcessingRules = <<-EOT
            rule {
              action = "labeldrop"
              regex  = "label_.+|annotation_.+"
            }
          EOT
        }
      }
      annotationAutodiscovery = {
        enabled   = local.metrics
        collector = "alloy-cluster"
        # The annotations ADOT and off-the-shelf charts already use.
        annotations = {
          scrape            = "prometheus.io/scrape"
          metricsPath       = "prometheus.io/path"
          metricsPortNumber = "prometheus.io/port"
          metricsScheme     = "prometheus.io/scheme"
        }
        # Never send Alloy's service account token to application pods.
        bearerToken = { enabled = false }
        # Dedicated jobs cover Alloy, KSM and node-exporter.
        excludeNamespaces = [local.namespace]
        # The chart appends these rules to both pod and Service discovery.
        extraDiscoveryRules = <<-EOT
          // Keep pods in any namespace, but never tenant Services or ExternalName aliases.
          rule {
            source_labels = ["__meta_kubernetes_pod_name", "__meta_kubernetes_service_type", "__meta_kubernetes_namespace"]
            regex         = ".+;;.+|;(ClusterIP|LoadBalancer|NodePort);(${join("|", var.service_namespaces)})"
            action        = "keep"
          }
          %{for role in ["pod", "service"]~}
          rule {
            source_labels = ["__meta_kubernetes_namespace", "__meta_kubernetes_${role}_label_app_kubernetes_io_name"]
            regex         = "monitoring;(kube-state-metrics|prometheus-node-exporter)"
            action        = "drop"
          }
          %{endfor~}
          // Pods without an explicit port must expose a port named metrics.
          rule {
            source_labels = ["__meta_kubernetes_service_name", "__meta_kubernetes_pod_annotation_prometheus_io_port", "__meta_kubernetes_pod_container_port_name"]
            regex         = ".+;.*;.*|;;metrics|;[0-9]+;.*"
            action        = "keep"
          }
          // An explicit port points every container at one address. Replace only
          // the chart's container-based job fallback, then remove the container.
          rule {
            source_labels = [
              "__meta_kubernetes_pod_annotation_prometheus_io_port",
              "__meta_kubernetes_pod_annotation_k8s_grafana_com_job",
              "__meta_kubernetes_pod_label_app_kubernetes_io_name",
              "__meta_kubernetes_pod_label_app",
              "__meta_kubernetes_pod_name",
            ]
            regex         = "[0-9]+;;;;([^;]+)"
            target_label  = "job"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_annotation_prometheus_io_port"]
            regex         = "[0-9]+"
            target_label  = "container"
            replacement   = ""
          }
        EOT
      }
      integrations = {
        collector = "alloy-cluster"
        alloy = {
          instances = local.metrics ? [{
            name           = "alloy"
            namespaces     = [local.namespace]
            labelSelectors = { "app.kubernetes.io/name" = "alloy" }
            metrics        = { tuning = { useDefaultAllowList = false } }
          }] : []
        }
      }
      clusterEvents = {
        enabled   = local.events
        collector = "alloy-events"
        # Kubernetes requires an event's involved object namespace to match its
        # own only for legacy events without an action. Anyone who can create
        # events.k8s.io Events could name another namespace, so those are
        # namespace-less and keep the claim as untrusted structured metadata.
        extraLogProcessingStages = <<-EOT
          stage.logfmt {
            mapping = { "event_action" = "action" }
          }
          stage.labels {
            values = { event_action = "" }
          }
          stage.match {
            selector = "{event_action=~\".+\", namespace=~\".+\"}"

            stage.structured_metadata {
              values = { object_namespace = "namespace" }
            }
            stage.label_drop {
              values = ["namespace"]
            }
          }
          stage.label_drop {
            values = ["event_action"]
          }
        EOT
      }
      selfReporting = { enabled = local.metrics, collector = "alloy-cluster" }
      collectors = { for name, presets in {
        "alloy-cluster" = ["clustered", "statefulset"]
        "alloy-events"  = ["singleton"]
      } : name => { presets = presets, controller = { replicas = local.collectors[name].controller.replicas } } if contains(keys(local.collectors), name) }
    }
  }

  # Exact edits to the rendered features. Each is counted below, so a chart
  # upgrade that changes the rendered text fails the plan.
  patches = {
    # Verify kubelet serving certificates against the cluster CA by node IP.
    kubelet_tls = ["insecure_skip_verify = true\n      server_name = \"kubernetes\"", "insecure_skip_verify = false"]
    # Each node's collector watches only its own pods.
    node_pods = [
      "  discovery.kubernetes \"pods\" {\n    role = \"pod\"\n  } // discovery.kubernetes \"pods\"\n\n  discovery.relabel \"filtered_pods\" {",
      "  discovery.kubernetes \"pods\" {\n    role = \"pod\"\n    selectors {\n      role  = \"pod\"\n      field = \"spec.nodeName=\" + sys.env(\"K8S_NODE_NAME\")\n    }\n  } // discovery.kubernetes \"pods\"\n\n  discovery.relabel \"filtered_pods\" {",
    ]
    # Both annotation jobs must keep the discovered namespace and never follow
    # redirects to a different workload under the original target's labels.
    honor_labels = ["honor_labels = true", "honor_labels = false\n    follow_redirects = false"]
    skip_verify  = ["insecure_skip_verify = true", "insecure_skip_verify = false"]
    alloy_metrics = [
      "alloy_integration \"integration\" {\n  metrics_destinations = [\n    prometheus.remote_write.mimir.receiver,",
      "alloy_integration \"integration\" {\n  metrics_destinations = [\n    prometheus.relabel.alloy.receiver,",
    ]
    self_reporting = [
      "  forward_to = [\n    prometheus.remote_write.mimir.receiver,\n  ]\n} // prometheus.relabel \"kubernetes_monitoring_telemetry\"",
      "  forward_to = [\n    prometheus.relabel.alloy.receiver,\n  ]\n} // prometheus.relabel \"kubernetes_monitoring_telemetry\"",
    ]
    metrics = ["prometheus.remote_write.mimir.receiver", "prometheus.relabel.sanitise.receiver"]
    logs    = ["loki.write.loki.receiver", "loki.process.sanitise.receiver"]
  }
  patch_counts = {
    "alloy-node" = {
      kubelet_tls = local.metrics ? 4 : 0, node_pods = local.logs ? 1 : 0, honor_labels = 0
      skip_verify = local.metrics ? 5 : 0, alloy_metrics = 0, self_reporting = 0
      metrics     = local.metrics ? 2 : 0, logs = local.logs ? 1 : 0
    }
    "alloy-cluster" = {
      kubelet_tls = 0, node_pods = 0, honor_labels = 2, skip_verify = 2, alloy_metrics = 1, self_reporting = 1, metrics = 4, logs = 0
    }
    "alloy-events" = {
      kubelet_tls = 0, node_pods = 0, honor_labels = 0, skip_verify = 0, alloy_metrics = 0, self_reporting = 0, metrics = 0, logs = 1
    }
    "alloy-receiver" = {
      kubelet_tls = 0, node_pods = 0, honor_labels = 0, skip_verify = 0, alloy_metrics = 0, self_reporting = 0, metrics = 0, logs = 0
    }
  }

  # Least privilege per collector: read-only, and no Secret or ConfigMap access, as in the Helm release below
  rbac = {
    for name, collector in local.collectors : name => concat(
      name == "alloy-events" ? [] : [{ apiGroups = [""], resources = ["pods"], verbs = collector.logs && name == "alloy-node" ? ["get", "list", "watch"] : ["list", "watch"] }],
      name == "alloy-node" && collector.metrics ? [
        { apiGroups = [""], resources = ["nodes"], verbs = ["list", "watch"] },
        { apiGroups = [""], resources = ["nodes/metrics"], verbs = ["get"] },
      ] : [],
      name == "alloy-node" && collector.logs ? [{ apiGroups = [""], resources = ["pods/log"], verbs = ["get"] }] : [],
      name == "alloy-cluster" ? [
        { apiGroups = [""], resources = ["services"], verbs = ["list", "watch"] },
        { apiGroups = ["discovery.k8s.io"], resources = ["endpointslices"], verbs = ["list", "watch"] },
        { nonResourceURLs = ["/metrics"], verbs = ["get"] },
      ] : [],
      name == "alloy-events" ? [{ apiGroups = [""], resources = ["events"], verbs = ["list", "watch"] }] : [],
      # k8sattributes resolves Deployment names through ReplicaSets.
      name == "alloy-receiver" ? [{ apiGroups = ["apps"], resources = ["replicasets"], verbs = ["list", "watch"] }] : [],
    )
  }
}
