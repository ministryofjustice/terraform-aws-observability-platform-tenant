mock_provider "aws" {}
mock_provider "kubernetes" {}
mock_provider "time" {}

# The charts are rendered for real, but never installed, and the Pod Identity delay needs an ID to plan with
override_resource {
  target = helm_release.alloy
}

override_resource {
  target          = time_sleep.pod_identity
  override_during = plan
  values          = { id = "2026-01-01T00:00:00Z" }
}

variables {
  cluster_name                      = "container-platform-octo-nonlive"
  observability_platform_account_id = "123456789012"
  workload_environment              = "test"
  access_verification               = "https://github.com/ministryofjustice/observability-platform/issues/367#issuecomment-456"
}

run "all_signals" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  assert {
    condition     = output.collectors == tolist(["alloy-cluster", "alloy-events", "alloy-node", "alloy-receiver"])
    error_message = "All four collectors should run when every signal is on"
  }

  assert {
    condition = (
      length(kubernetes_namespace_v1.alloy) == 1 &&
      kubernetes_namespace_v1.alloy[0].metadata[0].name == "grafana-alloy" &&
      kubernetes_namespace_v1.alloy[0].metadata[0].labels["pod-security.kubernetes.io/enforce"] == "restricted"
    )
    error_message = "Alloy should run in its own namespace, on the restricted pod security standard"
  }

  assert {
    condition     = kubernetes_namespace_v1.alloy[0].metadata[0].annotations["observability-platform.justice.gov.uk/access-verification"] == "https://github.com/ministryofjustice/observability-platform/issues/367#issuecomment-456"
    error_message = "The namespace should record where access to the cluster's data was verified"
  }

  assert {
    condition = (
      toset(keys(helm_release.alloy)) == toset(output.collectors) &&
      toset(keys(aws_eks_pod_identity_association.alloy)) == toset(output.collectors) &&
      alltrue([
        for name, association in aws_eks_pod_identity_association.alloy :
        association.cluster_name == "container-platform-octo-nonlive" && association.namespace == "grafana-alloy" && association.service_account == name
      ]) &&
      length(time_sleep.pod_identity) == 1
    )
    error_message = "Each collector should have its own release, service account and Pod Identity association, which the pods wait for"
  }

  assert {
    condition = alltrue([
      for name, release in helm_release.alloy :
      release.chart == "alloy" && release.version == "1.17.0" && release.repository == "https://grafana.github.io/helm-charts" && release.namespace == "grafana-alloy" && release.atomic
    ])
    error_message = "Every collector should be the pinned Alloy chart, installed atomically in the Alloy namespace"
  }

  # The names Observability Platform trusts
  assert {
    condition     = aws_iam_role.alloy[0].name == "container-platform-octo-nonlive-grafana-alloy" && output.role_name == "container-platform-octo-nonlive-grafana-alloy"
    error_message = "The role should be named <cluster>-grafana-alloy, which Observability Platform's secret policy and KMS key trust through aws:PrincipalArn"
  }

  assert {
    condition = jsonencode(jsondecode(aws_iam_role.alloy[0].assume_role_policy)) == jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Effect    = "Allow"
        Principal = { Service = "pods.eks.amazonaws.com" }
        Action    = ["sts:AssumeRole", "sts:TagSession"]
        Condition = {
          StringEquals = {
            "aws:RequestTag/eks-cluster-name"           = "container-platform-octo-nonlive"
            "aws:RequestTag/kubernetes-namespace"       = "grafana-alloy"
            "aws:RequestTag/kubernetes-service-account" = ["alloy-cluster", "alloy-events", "alloy-node", "alloy-receiver"]
          }
        }
      }]
    })
    error_message = "Only the collectors' service accounts, in this cluster's Alloy namespace, should be able to assume the role through Pod Identity"
  }

  assert {
    condition = jsonencode(jsondecode(aws_iam_role_policy.alloy[0].policy)) == jsonencode({
      Version = "2012-10-17"
      Statement = [
        {
          Effect   = "Allow"
          Action   = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
          Resource = "arn:aws:secretsmanager:eu-west-2:123456789012:secret:grafana-cloud/ingest/container-platform-octo-nonlive-??????"
        },
        {
          Effect   = "Allow"
          Action   = "kms:Decrypt"
          Resource = "arn:aws:kms:eu-west-2:123456789012:key/*"
          Condition = {
            StringEquals = { "kms:ViaService" = "secretsmanager.eu-west-2.amazonaws.com" }
            ArnLike      = { "kms:EncryptionContext:SecretARN" = "arn:aws:secretsmanager:eu-west-2:123456789012:secret:grafana-cloud/ingest/container-platform-octo-nonlive-??????" }
          }
        },
      ]
    })
    error_message = "The role should only read grafana-cloud/ingest/<cluster> in the Observability Platform account, and decrypt it through Secrets Manager"
  }

  assert {
    condition = alltrue([
      for name, release in helm_release.alloy : alltrue([
        for container in concat(yamldecode(release.values[0]).controller.initContainers, yamldecode(release.values[0]).controller.extraContainers) :
        [for env in container.env : env.value if env.name == "SECRET_ID"] == ["arn:aws:secretsmanager:eu-west-2:123456789012:secret:grafana-cloud/ingest/container-platform-octo-nonlive"]
      ])
    ])
    error_message = "Every collector should load, and keep refreshing, the cluster's secret in the Observability Platform account"
  }

  # Observability Platform renews the token in the secret, so a collector reads it again without restarting. See tests/refresh-credential.test.sh for what the script does.
  assert {
    condition = alltrue([
      for name, release in helm_release.alloy : (
        [for container in yamldecode(release.values[0]).controller.extraContainers : container.name] == ["refresh-credential"] &&
        yamldecode(release.values[0]).controller.extraContainers[0].args == [file("./modules/alloy/templates/refresh-credential.sh")] &&
        [for env in yamldecode(release.values[0]).controller.extraContainers[0].env : env.value if env.name == "REFRESH_SECONDS"] == ["300"]
      )
    ])
    error_message = "Every collector should run the refresher script beside Alloy, reading the secret every 300 seconds"
  }

  # Metrics, the release information and the application scrape policy go together
  assert {
    condition     = length(kubernetes_config_map_v1.release_info) == 1 && kubernetes_config_map_v1.release_info[0].metadata[0].name == "k8s-monitoring-release-info" && kubernetes_config_map_v1.release_info[0].metadata[0].namespace == "grafana-alloy" && length(kubernetes_config_map_v1.release_info[0].data) > 0
    error_message = "The chart's release information should be in the Alloy namespace for alloy-cluster's self-reporting"
  }

  assert {
    condition = jsonencode(kubernetes_manifest.app_metrics[0].manifest) == jsonencode({
      apiVersion = "networking.k8s.aws/v1alpha1"
      kind       = "ClusterNetworkPolicy"
      metadata   = { name = "grafana-alloy-app-metrics" }
      spec = {
        tier     = "Admin"
        priority = 100
        subject  = { namespaces = { matchLabels = { "container-platform/managed-by" = "app-baseline" } } }
        ingress = [{
          name   = "grafana-alloy-metrics"
          action = "Accept"
          from = [{
            pods = {
              namespaceSelector = { matchLabels = { "kubernetes.io/metadata.name" = "grafana-alloy" } }
              podSelector       = { matchLabels = { "app.kubernetes.io/name" = "alloy", "app.kubernetes.io/instance" = "alloy-cluster" } }
            }
          }]
          ports = [{ namedPort = "metrics" }]
        }]
      }
    })
    error_message = "Only alloy-cluster should reach a port named metrics, in app-baseline namespaces"
  }

  # Everything that depends on the cluster and the stack comes from the inputs
  assert {
    condition = alltrue([
      for name in ["alloy-node", "alloy-cluster"] :
      strcontains(yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content, "\"https://mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net/api/prom/push\"")
    ]) && strcontains(yamldecode(helm_release.alloy["alloy-events"].values[0]).alloy.configMap.content, "\"https://loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net/loki/api/v1/push\"")
    error_message = "Metrics and logs should be written to the production stack's endpoints"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "\"https://prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net/otlp\"") &&
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "username      = \"1907875\"") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "1907843")
    )
    error_message = "Traces should be written to the OTLP gateway as the production stack"
  }

  assert {
    condition = alltrue([
      for name, release in helm_release.alloy :
      strcontains(yamldecode(release.values[0]).alloy.configMap.content, "replacement  = \"container-platform-octo-nonlive\"") && strcontains(yamldecode(release.values[0]).alloy.configMap.content, "regex         = \"grafana-alloy\"")
    ])
    error_message = "Every collector should label all of its telemetry with its cluster, and mark its own namespace's as Alloy's"
  }

  assert {
    condition     = output.otlp_http_endpoint == "http://alloy-receiver.grafana-alloy.svc.cluster.local:4318" && output.otlp_grpc_endpoint == "alloy-receiver.grafana-alloy.svc.cluster.local:4317"
    error_message = "Applications should be given the OTLP receiver's in-cluster endpoints"
  }

  assert {
    condition     = output.scrape_interval == "60s"
    error_message = "A test cluster should scrape every 60 seconds"
  }
}

run "all_signals_rendered" {
  command = plan

  module {
    source = "./tests/render"
  }

  variables {
    releases = run.all_signals.helm_releases
  }

  # Least privilege per collector: read-only, no Secrets, ConfigMaps or nodes/proxy
  assert {
    condition = alltrue([
      for name, rbac in output.rbac :
      toset(keys(rbac)) == toset(["ClusterRole", "ClusterRoleBinding"]) &&
      rbac.ClusterRole.metadata.name == name && !can(rbac.ClusterRole.aggregationRule) &&
      jsonencode(rbac.ClusterRoleBinding.roleRef) == jsonencode({ apiGroup = "rbac.authorization.k8s.io", kind = "ClusterRole", name = name }) &&
      jsonencode(rbac.ClusterRoleBinding.subjects) == jsonencode([{ kind = "ServiceAccount", name = name, namespace = "grafana-alloy" }])
    ]) && toset(keys(output.rbac)) == toset(["alloy-cluster", "alloy-events", "alloy-node", "alloy-receiver"])
    error_message = "Each collector should only have its own ClusterRole, bound to its own service account"
  }

  assert {
    condition = jsonencode(output.rbac["alloy-node"].ClusterRole.rules) == jsonencode([
      { apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["pods"], verbs = ["get", "list", "watch"] },
      { apiGroups = [""], resources = ["nodes"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["nodes/metrics"], verbs = ["get"] },
      { apiGroups = [""], resources = ["pods/log"], verbs = ["get"] },
    ])
    error_message = "alloy-node should only read its pods, nodes, kubelet metrics and pod logs"
  }

  assert {
    condition = jsonencode(output.rbac["alloy-cluster"].ClusterRole.rules) == jsonencode([
      { apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["pods"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["services"], verbs = ["list", "watch"] },
      { apiGroups = ["discovery.k8s.io"], resources = ["endpointslices"], verbs = ["list", "watch"] },
      { nonResourceURLs = ["/metrics"], verbs = ["get"] },
    ])
    error_message = "alloy-cluster should only discover pods, Services and their endpoints, and read the API server's metrics"
  }

  assert {
    condition = jsonencode(output.rbac["alloy-events"].ClusterRole.rules) == jsonencode([
      { apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["events"], verbs = ["list", "watch"] },
    ])
    error_message = "alloy-events should only read events"
  }

  assert {
    condition = jsonencode(output.rbac["alloy-receiver"].ClusterRole.rules) == jsonencode([
      { apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["pods"], verbs = ["list", "watch"] },
      { apiGroups = ["apps"], resources = ["replicasets"], verbs = ["list", "watch"] },
    ])
    error_message = "alloy-receiver should only look up the pods and ReplicaSets that send it telemetry"
  }

  assert {
    condition = alltrue([
      for name, values in output.values :
      values.alloy.stabilityLevel == "public-preview" &&
      values.serviceAccount.name == name &&
      values.service.enabled == (name == "alloy-receiver") && values.service.type == "ClusterIP" &&
      values.alloy.clustering.enabled == (name == "alloy-cluster") &&
      values.controller.type == lookup({ "alloy-node" = "daemonset", "alloy-cluster" = "statefulset" }, name, "deployment") &&
      lookup(values.controller, "replicas", 1) == lookup({ "alloy-cluster" = 2, "alloy-receiver" = 2 }, name, 1)
    ])
    error_message = "Only alloy-receiver should have a Service, only alloy-cluster should cluster, and the controllers should be the planned ones"
  }

  # No host access: grafana-alloy stays on the restricted pod security standard
  assert {
    condition     = alltrue([for name, values in output.values : !strcontains(jsonencode(values), "hostPath") && !strcontains(jsonencode(values), "hostNetwork")])
    error_message = "No collector should use the host's filesystem or network"
  }

  assert {
    condition = alltrue([
      for name, values in output.values :
      jsonencode(values.networkPolicy.ingress[0]) == jsonencode({
        from  = [{ podSelector = { matchLabels = { "app.kubernetes.io/name" = "alloy", "app.kubernetes.io/instance" = "alloy-cluster" } } }]
        ports = [{ port = 12345, protocol = "TCP" }]
      }) && length(values.networkPolicy.ingress) == (name == "alloy-receiver" ? 2 : 1)
    ])
    error_message = "Only alloy-cluster should reach Alloy's HTTP port, and only the receiver should accept OTLP from other pods"
  }

  assert {
    condition = (
      output.services["alloy-receiver"]["alloy-receiver"].spec.type == "ClusterIP" &&
      toset([for port in output.services["alloy-receiver"]["alloy-receiver"].spec.ports : port.port]) == toset([12345, 4317, 4318]) &&
      toset(keys(output.services["alloy-receiver"])) == toset(["alloy-receiver"]) &&
      length(output.services["alloy-node"]) == 0 && length(output.services["alloy-events"]) == 0 &&
      # alloy-cluster's replicas find each other through a headless Service, which is not exposed to other pods
      toset(keys(output.services["alloy-cluster"])) == toset(["alloy-cluster-cluster"]) &&
      output.services["alloy-cluster"]["alloy-cluster-cluster"].spec.clusterIP == "None"
    )
    error_message = "The OTLP receiver's Service should be named alloy-receiver, for the in-cluster endpoints in the module's outputs, and no other collector should have one but alloy-cluster's headless clustering Service"
  }

  assert {
    condition     = output.scrape_intervals["alloy-node"] == tolist(["60s"]) && output.scrape_intervals["alloy-cluster"] == tolist(["60s"])
    error_message = "A test cluster's metrics should be scraped every 60 seconds"
  }

  # cAdvisor keeps container writable layers, but still not tmpfs or the host's virtual interfaces
  assert {
    condition = (
      length(output.cadvisor_filesystem_regexes) == 1 &&
      alltrue([
        for device in ["mmcblk0p1", "/dev/nvme0n1", "rbd0", "sda", "vda", "xvda", "dasda", "overlay_123"] :
        can(regex("^(?:${output.cadvisor_filesystem_regexes[0]})$", "container_fs_usage_bytes@${device}"))
      ]) &&
      !can(regex("^(?:${output.cadvisor_filesystem_regexes[0]})$", "container_fs_usage_bytes@tmpfs"))
    )
    error_message = "cAdvisor should keep physical and overlay filesystem devices, and not tmpfs"
  }

  assert {
    condition = (
      length(output.cadvisor_network_regexes) == 1 &&
      can(regex("^(?:${output.cadvisor_network_regexes[0]})$", "container_network_receive_bytes_total@eth0")) &&
      !can(regex("^(?:${output.cadvisor_network_regexes[0]})$", "container_network_receive_bytes_total@eni0123456789"))
    )
    error_message = "cAdvisor should keep pods' network interfaces, and not the host's virtual ones"
  }

  # Every pod loads the credential once in an init container, then runs Alloy beside the container that keeps it current
  assert {
    condition = alltrue([
      for name, pod in output.pods :
      [for container in pod.initContainers : container.name] == ["load-credential"] &&
      [for container in pod.containers : container.name] == ["alloy", "refresh-credential"]
    ]) && toset(keys(output.pods)) == toset(["alloy-cluster", "alloy-events", "alloy-node", "alloy-receiver"])
    error_message = "Every collector's pod should load the credential in an init container, then run Alloy beside the refresher"
  }

  # Alloy can only read the credential. Only the refresher can write it, and it never leaves memory.
  assert {
    condition = alltrue([
      for name, pod in output.pods : alltrue([
        for container in pod.containers :
        jsonencode([for mount in container.volumeMounts : mount if mount.name == "credentials"]) == (
          container.name == "alloy" ? jsonencode([{ name = "credentials", mountPath = "/run/grafana", readOnly = true }]) : jsonencode([{ name = "credentials", mountPath = "/tmp" }])
        )
      ]) &&
      jsonencode([for volume in pod.volumes : volume if volume.name == "credentials"]) == jsonencode([{ name = "credentials", emptyDir = { medium = "Memory", sizeLimit = "1Mi" } }])
    ])
    error_message = "Alloy should mount the credential read-only, and only the refresher should mount it read-write, in a memory-backed volume"
  }

  # The refresher is the init container's AWS CLI image, user, secret and Pod Identity role, so it needs no new access
  assert {
    condition = alltrue([
      for name, pod in output.pods : alltrue([
        for init in pod.initContainers : alltrue([
          for refresher in [for container in pod.containers : container if container.name == "refresh-credential"] : (
            refresher.image == init.image &&
            can(regex("^public\\.ecr\\.aws/aws-cli/aws-cli:[0-9.]+@sha256:[0-9a-f]{64}$", refresher.image)) &&
            jsonencode(refresher.securityContext) == jsonencode(init.securityContext) &&
            jsonencode(refresher.securityContext) == jsonencode({ readOnlyRootFilesystem = true, allowPrivilegeEscalation = false, capabilities = { drop = ["ALL"] } }) &&
            jsonencode(refresher.resources) == jsonencode(init.resources) &&
            jsonencode([for env in refresher.env : env if !contains(["TOKEN_FILE", "REFRESH_SECONDS"], env.name)]) == jsonencode(init.env)
          )
        ])
      ])
    ])
    error_message = "The refresher should run the init container's image, pinned by digest, with its security context, resources, secret and environment"
  }

  # No -e, because a failed read must not stop the loop. The interval is a default, not an input.
  assert {
    condition = alltrue([
      for name, pod in output.pods : alltrue([
        for refresher in [for container in pod.containers : container if container.name == "refresh-credential"] : (
          refresher.command == ["/bin/sh", "-c"] &&
          refresher.args == [file("./modules/alloy/templates/refresh-credential.sh")] &&
          [for env in refresher.env : env.value if env.name == "REFRESH_SECONDS"] == ["300"]
        )
      ])
    ])
    error_message = "The refresher should run its script as a loop that a failed read can't stop, reading the secret every 300 seconds"
  }

  # Alloy's configuration is unchanged: it reads its password from a file, and the refresher swaps that same file
  assert {
    condition = alltrue([
      for name, pod in output.pods : alltrue([
        for alloy in [for container in pod.containers : container if container.name == "alloy"] : alltrue([
          for refresher in [for container in pod.containers : container if container.name == "refresh-credential"] : (
            strcontains(output.values[name].alloy.configMap.content, "password_file = \"${one([for mount in alloy.volumeMounts : mount.mountPath if mount.name == "credentials"])}/token\"") &&
            [for env in refresher.env : env.value if env.name == "TOKEN_FILE"] == ["${one([for mount in refresher.volumeMounts : mount.mountPath if mount.name == "credentials"])}/token"]
          )
        ])
      ])
    ])
    error_message = "The refresher should swap the token file that Alloy reads its password from, at the same place in the credentials volume"
  }
}

run "production_workloads" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    workload_environment = "production"
  }

  assert {
    condition     = output.scrape_interval == "30s"
    error_message = "A production cluster should scrape every 30 seconds"
  }

  assert {
    condition = alltrue([
      for name in ["alloy-node", "alloy-cluster"] :
      length(regexall("scrape_interval = \"([0-9a-z]+)\"", yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content)) > 0 &&
      alltrue([for match in regexall("scrape_interval = \"([0-9a-z]+)\"", yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content) : match[0] == "30s"])
    ])
    error_message = "Every scrape job in a production cluster should use the 30 second interval"
  }

  assert {
    condition = (
      length(regexall("replacement = \"30s\"\n\\s+target_label = \"__scrape_interval__\"", yamldecode(helm_release.alloy["alloy-cluster"].values[0]).alloy.configMap.content)) == 2 &&
      length(regexall("replacement = \"60s\"\n\\s+target_label = \"__scrape_interval__\"", yamldecode(helm_release.alloy["alloy-cluster"].values[0]).alloy.configMap.content)) == 0
    )
    error_message = "Annotated pods and Services in a production cluster should be scraped every 30 seconds too"
  }
}

run "production_workloads_rendered" {
  command = plan

  module {
    source = "./tests/render"
  }

  variables {
    releases = run.production_workloads.helm_releases
  }

  assert {
    condition     = output.scrape_intervals["alloy-node"] == tolist(["30s"]) && output.scrape_intervals["alloy-cluster"] == tolist(["30s"])
    error_message = "The collectors should scrape every 30 seconds in a production cluster"
  }
}

# Both stacks share the same PrivateLink endpoints, so only the OTLP gateway's user, the stack's ID, differs. The
# development stack's Observability Platform environment holds the cluster's secret, so it is another account.
run "development_stack" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    stack                             = "development"
    observability_platform_account_id = "345678901234"
  }

  assert {
    condition = alltrue([
      for name in ["alloy-node", "alloy-cluster"] :
      strcontains(yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content, "\"https://mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net/api/prom/push\"")
    ]) && strcontains(yamldecode(helm_release.alloy["alloy-events"].values[0]).alloy.configMap.content, "\"https://loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net/loki/api/v1/push\"")
    error_message = "Metrics and logs should be written to the same endpoints as the production stack's"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "\"https://prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net/otlp\"") &&
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "username      = \"1907843\"") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "1907875")
    )
    error_message = "Traces should be written to the OTLP gateway as the development stack"
  }

  # Which stack a cluster sends to never changes what its collectors do
  assert {
    condition = alltrue([
      for name, release in helm_release.alloy :
      replace(yamldecode(release.values[0]).alloy.configMap.content, "1907843", "1907875") == yamldecode(run.all_signals.helm_releases[name].values[0]).alloy.configMap.content
    ])
    error_message = "The collectors' configuration should only differ between the stacks in the OTLP gateway's user"
  }

  # The names Observability Platform trusts, and the secret it creates, are the same for either stack
  assert {
    condition     = aws_iam_role.alloy[0].name == "container-platform-octo-nonlive-grafana-alloy" && output.role_name == "container-platform-octo-nonlive-grafana-alloy"
    error_message = "The role should be named <cluster>-grafana-alloy for either stack"
  }

  assert {
    condition = jsonencode(jsondecode(aws_iam_role.alloy[0].assume_role_policy)) == jsonencode({
      Version = "2012-10-17"
      Statement = [{
        Effect    = "Allow"
        Principal = { Service = "pods.eks.amazonaws.com" }
        Action    = ["sts:AssumeRole", "sts:TagSession"]
        Condition = {
          StringEquals = {
            "aws:RequestTag/eks-cluster-name"           = "container-platform-octo-nonlive"
            "aws:RequestTag/kubernetes-namespace"       = "grafana-alloy"
            "aws:RequestTag/kubernetes-service-account" = ["alloy-cluster", "alloy-events", "alloy-node", "alloy-receiver"]
          }
        }
      }]
    })
    error_message = "Only the collectors' service accounts, in this cluster's Alloy namespace, should be able to assume the role through Pod Identity, for either stack"
  }

  assert {
    condition = (
      strcontains(aws_iam_role_policy.alloy[0].policy, "arn:aws:secretsmanager:eu-west-2:345678901234:secret:grafana-cloud/ingest/container-platform-octo-nonlive-??????") &&
      strcontains(aws_iam_role_policy.alloy[0].policy, "arn:aws:kms:eu-west-2:345678901234:key/*") &&
      !strcontains(aws_iam_role_policy.alloy[0].policy, "123456789012")
    )
    error_message = "The role should read grafana-cloud/ingest/<cluster> in the given Observability Platform account, for either stack"
  }

  assert {
    condition = alltrue([
      for name, release in helm_release.alloy : alltrue([
        for container in concat(yamldecode(release.values[0]).controller.initContainers, yamldecode(release.values[0]).controller.extraContainers) :
        [for env in container.env : env.value if env.name == "SECRET_ID"] == ["arn:aws:secretsmanager:eu-west-2:345678901234:secret:grafana-cloud/ingest/container-platform-octo-nonlive"]
      ])
    ])
    error_message = "Every collector should load, and keep refreshing, the cluster's secret in the given Observability Platform account"
  }

  # Test workloads, because the scrape interval follows the workloads and not the stack
  assert {
    condition = output.scrape_interval == "60s" && alltrue([
      for name in ["alloy-node", "alloy-cluster"] :
      length(regexall("scrape_interval = \"([0-9a-z]+)\"", yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content)) > 0 &&
      alltrue([for match in regexall("scrape_interval = \"([0-9a-z]+)\"", yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content) : match[0] == "60s"])
    ])
    error_message = "A test cluster should scrape every 60 seconds, whichever stack it sends to"
  }
}

run "development_stack_production_workloads" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    stack                = "development"
    workload_environment = "production"
  }

  assert {
    condition     = output.scrape_interval == "30s"
    error_message = "A production cluster should scrape every 30 seconds, whichever stack it sends to"
  }

  assert {
    condition = alltrue([
      for name in ["alloy-node", "alloy-cluster"] :
      length(regexall("scrape_interval = \"([0-9a-z]+)\"", yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content)) > 0 &&
      alltrue([for match in regexall("scrape_interval = \"([0-9a-z]+)\"", yamldecode(helm_release.alloy[name].values[0]).alloy.configMap.content) : match[0] == "30s"])
    ])
    error_message = "Every scrape job in a production cluster should use the 30 second interval, on the development stack too"
  }
}

run "metrics_only" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    signals = { metrics = true, logs = false, events = false, traces = false }
  }

  assert {
    condition     = output.collectors == tolist(["alloy-cluster", "alloy-node"]) && output.otlp_http_endpoint == null && output.otlp_grpc_endpoint == null
    error_message = "Only the collectors that scrape metrics should run, without an OTLP receiver"
  }

  assert {
    condition     = length(kubernetes_config_map_v1.release_info) == 1 && length(kubernetes_manifest.app_metrics) == 1
    error_message = "Metrics should come with the release information and the application scrape policy"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.configMap.content, "prometheus.remote_write \"grafana_cloud\"") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.configMap.content, "loki.write") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.configMap.content, "loki.source.kubernetes")
    )
    error_message = "alloy-node should only send metrics, and not read pod logs"
  }
}

run "metrics_only_rendered" {
  command = plan

  module {
    source = "./tests/render"
  }

  variables {
    releases = run.metrics_only.helm_releases
  }

  assert {
    condition = jsonencode(output.rbac["alloy-node"].ClusterRole.rules) == jsonencode([
      { apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["pods"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["nodes"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["nodes/metrics"], verbs = ["get"] },
    ]) && toset(keys(output.rbac)) == toset(["alloy-cluster", "alloy-node"])
    error_message = "Without logs, alloy-node should not read pod logs, or get pods"
  }
}

run "logs_only" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    signals = { metrics = false, logs = true, events = false, traces = false }
  }

  assert {
    condition     = output.collectors == tolist(["alloy-node"])
    error_message = "Only alloy-node should run to read pod logs"
  }

  assert {
    condition     = length(kubernetes_config_map_v1.release_info) == 0 && length(kubernetes_manifest.app_metrics) == 0
    error_message = "Logs alone should not create the release information or the application scrape policy"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.configMap.content, "loki.write \"grafana_cloud\"") &&
      strcontains(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.configMap.content, "loki.source.kubernetes") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.configMap.content, "prometheus.remote_write")
    )
    error_message = "alloy-node should only read and send pod logs"
  }
}

run "logs_only_rendered" {
  command = plan

  module {
    source = "./tests/render"
  }

  variables {
    releases = run.logs_only.helm_releases
  }

  assert {
    condition = jsonencode(output.rbac["alloy-node"].ClusterRole.rules) == jsonencode([
      { apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] },
      { apiGroups = [""], resources = ["pods"], verbs = ["get", "list", "watch"] },
      { apiGroups = [""], resources = ["pods/log"], verbs = ["get"] },
    ]) && toset(keys(output.rbac)) == toset(["alloy-node"])
    error_message = "Without metrics, alloy-node should not read nodes or kubelet metrics"
  }
}

run "events_only" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    signals = { metrics = false, logs = false, events = true, traces = false }
  }

  assert {
    condition     = output.collectors == tolist(["alloy-events"]) && length(kubernetes_config_map_v1.release_info) == 0 && length(kubernetes_manifest.app_metrics) == 0
    error_message = "Only alloy-events should run to read Kubernetes events"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-events"].values[0]).alloy.configMap.content, "loki.write \"grafana_cloud\"") &&
      strcontains(yamldecode(helm_release.alloy["alloy-events"].values[0]).alloy.configMap.content, "loki.source.kubernetes_events") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-events"].values[0]).alloy.configMap.content, "prometheus.remote_write")
    )
    error_message = "alloy-events should only read and send events"
  }
}

run "traces_only" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    signals = { metrics = false, logs = false, events = false, traces = true }
  }

  assert {
    condition     = output.collectors == tolist(["alloy-receiver"]) && output.otlp_http_endpoint != null && output.otlp_grpc_endpoint != null
    error_message = "Only the OTLP receiver should run, for applications to push to"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "otelcol.receiver.otlp \"apps\"") &&
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "otelcol.exporter.otlphttp \"grafana_cloud\"") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "otelcol.exporter.prometheus") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "otelcol.exporter.loki") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "prometheus.remote_write") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "loki.write")
    )
    error_message = "The OTLP receiver should only forward traces unless metrics or logs are also enabled"
  }
}

run "receiver_with_metrics_and_logs" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    signals = { metrics = true, logs = true, events = false, traces = true }
  }

  assert {
    condition     = output.collectors == tolist(["alloy-cluster", "alloy-node", "alloy-receiver"])
    error_message = "Without events, alloy-events should not run"
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "otelcol.exporter.prometheus \"apps\"") &&
      strcontains(yamldecode(helm_release.alloy["alloy-receiver"].values[0]).alloy.configMap.content, "otelcol.exporter.loki \"apps\"")
    )
    error_message = "The OTLP receiver should also forward applications' metrics and logs when those signals are on"
  }
}

run "no_signals" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    signals = { metrics = false, logs = false, events = false, traces = false }
  }

  assert {
    condition = (
      length(aws_iam_role.alloy) == 0 && length(aws_iam_role_policy.alloy) == 0 && length(aws_eks_pod_identity_association.alloy) == 0 &&
      length(time_sleep.pod_identity) == 0 && length(kubernetes_namespace_v1.alloy) == 0 && length(kubernetes_config_map_v1.release_info) == 0 &&
      length(kubernetes_manifest.app_metrics) == 0 && length(helm_release.alloy) == 0
    )
    error_message = "Nothing should be created when every signal is off"
  }

  assert {
    condition     = length(output.collectors) == 0 && output.role_arn == null && output.otlp_http_endpoint == null && output.otlp_grpc_endpoint == null
    error_message = "There should be no collectors, role or OTLP endpoints when every signal is off"
  }
}

run "another_cluster" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    cluster_name                      = "cloud-platform-live"
    observability_platform_account_id = "210987654321"
    workload_environment              = "production"
  }

  assert {
    condition     = aws_iam_role.alloy[0].name == "cloud-platform-live-grafana-alloy" && jsondecode(aws_iam_role.alloy[0].assume_role_policy).Statement[0].Condition.StringEquals["aws:RequestTag/eks-cluster-name"] == "cloud-platform-live"
    error_message = "The role and its trust should follow the cluster's name"
  }

  assert {
    condition     = strcontains(aws_iam_role_policy.alloy[0].policy, "arn:aws:secretsmanager:eu-west-2:210987654321:secret:grafana-cloud/ingest/cloud-platform-live-??????") && strcontains(aws_iam_role_policy.alloy[0].policy, "arn:aws:kms:eu-west-2:210987654321:key/*")
    error_message = "The role should read the cluster's secret in the given Observability Platform account"
  }

  assert {
    condition = alltrue([
      for name, release in helm_release.alloy :
      strcontains(yamldecode(release.values[0]).alloy.configMap.content, "replacement  = \"cloud-platform-live\"") &&
      !strcontains(jsonencode(yamldecode(release.values[0])), "octo") &&
      !strcontains(jsonencode(yamldecode(release.values[0])), "123456789012")
    ])
    error_message = "Nothing about the OCTO pilot cluster should be left in the collectors"
  }
}

run "collector_resources" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    collector_resources = {
      "alloy-cluster" = { requests = { cpu = "1" }, limits = { memory = "4Gi" } }
    }
  }

  assert {
    condition = (
      jsonencode(yamldecode(helm_release.alloy["alloy-cluster"].values[0]).alloy.resources) == jsonencode({ requests = { cpu = "1", memory = "512Mi" }, limits = { memory = "4Gi" } }) &&
      jsonencode(yamldecode(helm_release.alloy["alloy-node"].values[0]).alloy.resources) == jsonencode({ requests = { cpu = "100m", memory = "256Mi" }, limits = { memory = "1Gi" } })
    )
    error_message = "Only the requests and limits you set should replace a collector's defaults"
  }
}

run "service_namespaces" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    service_namespaces = ["monitoring", "amazon-cloudwatch"]
  }

  assert {
    condition = (
      strcontains(yamldecode(helm_release.alloy["alloy-cluster"].values[0]).alloy.configMap.content, "(ClusterIP|LoadBalancer|NodePort);(monitoring|amazon-cloudwatch)\"") &&
      !strcontains(yamldecode(helm_release.alloy["alloy-cluster"].values[0]).alloy.configMap.content, "kube-system")
    )
    error_message = "Only the given namespaces' Services should be scraped"
  }
}

run "invalid_cluster_name" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    cluster_name = "cluster\"; evil = \"1"
  }

  expect_failures = [var.cluster_name]
}

run "longest_cluster_name_for_the_role" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    # 50 characters: the role's name, with -grafana-alloy, is IAM's longest at 64
    cluster_name = join("", [for i in range(50) : "a"])
  }

  assert {
    condition     = length(aws_iam_role.alloy[0].name) == 64
    error_message = "A 50 character cluster name should fit in the role's name"
  }
}

run "cluster_name_too_long_for_the_role" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    cluster_name = join("", [for i in range(51) : "a"])
  }

  expect_failures = [var.cluster_name]
}

run "invalid_workload_environment" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    workload_environment = "development"
  }

  expect_failures = [var.workload_environment]
}

run "invalid_stack" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    stack = "staging"
  }

  expect_failures = [var.stack]
}

run "invalid_account_id" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    observability_platform_account_id = "1234567890"
  }

  expect_failures = [var.observability_platform_account_id]
}

# Fail closed: nothing is planned without a link to the verification that only the right people can see the data
run "access_verification_empty" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    access_verification = ""
  }

  expect_failures = [var.access_verification]
}

run "access_verification_whitespace" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    access_verification = "   "
  }

  expect_failures = [var.access_verification]
}

run "access_verification_not_a_link" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    access_verification = "not-evidence"
  }

  expect_failures = [var.access_verification]
}

run "access_verification_other_repository" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    access_verification = "https://github.com/ministryofjustice/somewhere-else/issues/367"
  }

  expect_failures = [var.access_verification]
}

run "access_verification_pull_request" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    access_verification = "https://github.com/ministryofjustice/modernisation-platform-environments/pull/21290"
  }

  assert {
    condition     = output.collectors == tolist(["alloy-cluster", "alloy-events", "alloy-node", "alloy-receiver"])
    error_message = "A pull request in modernisation-platform-environments should be accepted as the verification"
  }
}

run "invalid_service_namespace" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    service_namespaces = ["monitoring", "kube-system)|(.*"]
  }

  expect_failures = [var.service_namespaces]
}

run "unknown_collector_resources" {
  command = plan

  module {
    source = "./modules/alloy"
  }

  variables {
    collector_resources = { "alloy-unknown" = {} }
  }

  expect_failures = [var.collector_resources]
}
