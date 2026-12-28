# Grafana Alloy for Cloud Platform clusters

Runs [Grafana Alloy](https://grafana.com/docs/alloy/latest/) in a Cloud Platform (CP3) EKS cluster, and sends the cluster's metrics, logs, Kubernetes events and traces to [Observability Platform](https://github.com/ministryofjustice/observability-platform)'s Grafana Cloud stack over PrivateLink.
Create it once per cluster. The `grafana-cloud` role and the PDC agent belong to the [root module](../../README.md), which you create once per AWS account.

It is the OCTO non-live pilot in [modernisation-platform-environments](https://github.com/ministryofjustice/modernisation-platform-environments/tree/main/terraform/environments/cloud-platform), made reusable: the cluster name, the Grafana Cloud stack and the scrape interval are inputs, and each signal can be switched on its own.

```hcl
module "alloy" {
  source  = "ministryofjustice/observability-platform-tenant/aws//modules/alloy"
  version = "4.0.0"

  cluster_name                      = "container-platform-octo-nonlive"
  stack                             = "production"
  workload_environment              = "test"
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]

  # Where Observability Platform recorded that access to this cluster's data in Grafana was verified
  access_verification = "https://github.com/ministryofjustice/observability-platform/issues/367#issuecomment-1234567890"

  signals = {
    metrics = true
    logs    = true
    events  = true
    traces  = true
  }

  # Install Alloy after the exporters it scrapes
  wait_for = helm_release.kube_state_metrics.id

  tags = local.tags
}
```

## Choosing the stack

Each call chooses the Observability Platform Grafana Cloud stack it sends to with `stack`, which is `production` by default. The example above sends to the production stack.

**`stack` and `observability_platform_account_id` go together.** Alloy reads its write token from the secret `grafana-cloud/ingest/<cluster_name>`, which Observability Platform creates in the account of the environment that manages the stack. So a call for the development stack must use Observability Platform's **development** account, not its production one, and the other way round:

| `stack` | `observability_platform_account_id` | Stack ID |
| --- | --- | --- |
| `"production"` | The account of Observability Platform's production environment | `1907875` |
| `"development"` | The account of Observability Platform's development environment | `1907843` |

On Modernisation Platform, these are `local.environment_management.account_ids["observability-platform-production"]` and `local.environment_management.account_ids["observability-platform-development"]`. To keep a call's stack and account in step, derive both from one value, for example `account_ids["observability-platform-${local.stack}"]`, as the Cloud Platform network workspaces do for the PDC agent.

To send to the development stack, with Observability Platform's development account:

```hcl
module "alloy" {
  source  = "ministryofjustice/observability-platform-tenant/aws//modules/alloy"
  version = "4.0.0"

  cluster_name                      = "my-development-cluster"
  stack                             = "development"
  workload_environment              = "test" # set by what the cluster runs, not by the stack
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-development"]
  access_verification               = "https://github.com/ministryofjustice/observability-platform/issues/1234#issuecomment-1234567890"

  wait_for = helm_release.kube_state_metrics.id

  tags = local.tags
}
```

Both stacks use the same PrivateLink endpoints, and the role and secret names don't depend on the stack, so the only differences are the stack ID that the OTLP gateway authenticates with and which account holds the secret.

## Requirements

| Name | Version |
| --- | --- |
| Terraform | `~> 1.5` |
| `hashicorp/aws` | `~> 6.0` |
| `hashicorp/helm` | `>= 3.0` |
| `hashicorp/kubernetes` | `>= 2.0` |
| `hashicorp/time` | `~> 0.10` |

The module doesn't configure providers. Configure `aws` for the cluster's account and region, and `helm` and `kubernetes` for the cluster. Planning renders the Grafana Kubernetes Monitoring chart with the `helm` provider, which downloads it, and reads the `ClusterNetworkPolicy` CRD through the `kubernetes` provider, so both need to reach their repository and the cluster when you plan.

## Before you use it

- **The cluster**: an EKS cluster with Pod Identity and the `ClusterNetworkPolicy` API (`networking.k8s.aws/v1alpha1`), such as one running EKS Auto Mode.
- **Exporters**: kube-state-metrics and node-exporter in the `monitoring` namespace, which Alloy scrapes. Pass the kube-state-metrics release's ID as `wait_for` so Alloy is installed after it.
- **Namespace labels**: tenants' namespaces carry `container-platform/{bu,product,environment,is-production,owner}`, which become the `business_unit`, `product`, `environment`, `is_production` and `owner` labels on their telemetry.
- **Network path**: pods on the nodes can reach Grafana Cloud's PrivateLink endpoints for Mimir, Loki and the OTLP gateway. The development and production stacks are in the same Grafana Cloud cell, so they use the same endpoints. Check this from a pod before you apply, because the Route 53 Profile association and node route tables don't prove pod connectivity.
- **Observability Platform**: the per-cluster ingest credentials and access rules, below.
- **Data protection**: this sends the cluster's logs. Get approval, such as a DPIA, before the cluster holds live data, whichever Grafana Cloud stack it sends to.

### What Observability Platform provides for each cluster

Alloy needs a secret named `grafana-cloud/ingest/<cluster_name>` in the account (`eu-west-2`) of the Observability Platform environment that manages the stack: the development environment for `stack = "development"`, and the production environment for `"production"`. Observability Platform creates it, and issues the write token it holds, so this module only reads it:

- The secret's value is the write token, with the scopes `metrics:write`, `logs:write` and `traces:write` as required by the signals you enable.
- Its `prometheus_user_id` and `logs_user_id` tags are the stack's Grafana Cloud Mimir and Loki user IDs. Traces use the stack's ID, which comes from `stack`: `1907843` for development and `1907875` for production.
- The secret's policy and its KMS key's policy trust one role, `<cluster_name>-grafana-alloy`, by name through `aws:PrincipalArn`, so the role this module creates must keep that name. The name is the same for both stacks.

An init container reads the token and the two user IDs into a memory-backed volume when a pod starts, and Alloy reads them from there. A refresher container beside Alloy then reads the token again every five minutes, so Observability Platform can [renew it without restarting Alloy](#renewing-the-write-token). Neither container prints them.

Before any data flows, Observability Platform must also confirm that only the people who should see the cluster's data can, in Loki, Mimir and Tempo. Record that, and pass the link to it as `access_verification`.
The module only checks that it is a link to an issue or pull request in `ministryofjustice/observability-platform` or `ministryofjustice/modernisation-platform-environments` (optionally a comment on one). Reviewers must check that the evidence covers every signal you enable, and still applies.

### Renewing the write token

Observability Platform renews the token by putting a new value in the secret, as its current version (`AWSCURRENT`). The collectors use it without restarting:

- Every collector pod runs a `refresh-credential` container beside Alloy. Every five minutes it reads the secret's current value and, if that changed, swaps it into the file that Alloy reads its password from. Alloy reads that file on every request for metrics and logs, and watches it for traces, so it sends with the new token within seconds, without a reload.
- It makes the same two Secrets Manager calls as the init container, with the same role. The role's policy, the secret's policy and the KMS key's policy don't change, and neither does Alloy's configuration.
- Only the refresher can write the file: Alloy mounts the memory-backed `credentials` volume read-only. The refresher swaps the file with a rename, and never truncates or deletes it, because Alloy would then send an empty password, or the traces exporter would stop following the file until Alloy restarts.
- A read that fails, or doesn't return a single printable token, keeps the current token and is tried again five minutes later. The refresher logs when it swaps in a new token and when a read fails, with the AWS CLI's error. It never logs the token: `kubectl -n grafana-alloy logs <pod> -c refresh-credential`.
- It requests 10m CPU and 64Mi memory, with a 256Mi limit, like the init container. `collector_resources` doesn't change them, and the five minutes isn't an input.

**Keep the token that a renewal replaces valid for at least 15 minutes, and preferably for days.** A collector can be up to five minutes behind a renewal, and longer when a read fails. Grafana Cloud rejects a token that has expired or been revoked with HTTP 401, and Alloy drops that data without retrying it. Observability Platform issues 60-day tokens, renews them in their last 30 days and leaves the replaced token valid until it expires, which leaves days, unless a renewal is left until the last minutes.

Only the token is refreshed. The user IDs, which come from the secret's tags, are read when a pod starts, so restart the collectors' pods after they change, for example with `kubectl rollout restart` on each collector.

To see a token that is no longer accepted, watch these Alloy counters on each collector. Alloy also logs `401 Unauthorized`, or `Unauthenticated` for traces:

| Signal | Counter |
| --- | --- |
| Metrics | `prometheus_remote_storage_samples_failed_total` |
| Logs | `loki_write_dropped_entries_total{reason="ingester_error"}` |
| Traces | `otelcol_exporter_send_failed_spans_total{error_type="Unauthenticated"}` |

They count other failures too, and one token authenticates every signal, so when every collector's token is rejected they can't reach Grafana Cloud either. Also alert when the cluster's data stops, for example `absent_over_time(up{cluster="<cluster>"}[10m])`.

## What it creates

| Resource | Notes |
| --- | --- |
| Namespace `grafana-alloy` | Enforces the `restricted` pod security standard, and is annotated with the `access_verification` link. Only Alloy runs here: telemetry from this namespace is marked as Alloy's own |
| Helm releases `alloy-node`, `alloy-cluster`, `alloy-events` and `alloy-receiver` | The collectors that the enabled signals need, below |
| IAM role `<cluster_name>-grafana-alloy`, with the policy `read-grafana-ingest` | Reads only the cluster's ingest secret and the key that encrypts it |
| EKS Pod Identity associations | One per collector's service account, for the role |
| `ConfigMap` `k8s-monitoring-release-info` | The chart's self-reporting metrics read it. With `metrics` |
| `ClusterNetworkPolicy` `grafana-alloy-app-metrics` | Lets `alloy-cluster` scrape annotated application pods. With `metrics` |

| Collector | Kind | Collects |
| --- | --- | --- |
| `alloy-node` | DaemonSet, every node | That node's kubelet (`/metrics`, `/metrics/resource`, `/metrics/probes`), cAdvisor and node-exporter, and the logs of that node's pods |
| `alloy-cluster` | StatefulSet, 2 replicas, clustered | kube-state-metrics, the API server, annotated pods and platform Services (including Envoy Gateway) and every collector's own metrics |
| `alloy-events` | Deployment, 1 replica | Kubernetes events, once |
| `alloy-receiver` | Deployment, 2 replicas, ClusterIP Service only | OTLP metrics, logs and traces pushed by in-cluster pods |

Every collector pod has `app.kubernetes.io/name: alloy` and `app.kubernetes.io/instance: <collector>`, and runs two containers: `alloy`, and the `refresh-credential` container that [keeps the write token current](#renewing-the-write-token). Only `alloy-cluster` scrapes application pods.

### Signals

Each signal runs its own collectors, with only the access it needs, so turn on only what you use. If every signal is off, the module creates nothing.

| Signal | Runs | Notes |
| --- | --- | --- |
| `metrics` | `alloy-node` (metrics), `alloy-cluster`, the `ClusterNetworkPolicy` | `alloy-receiver` also forwards applications' OTLP metrics |
| `logs` | `alloy-node` (logs) | Every pod's logs. `alloy-receiver` also forwards applications' OTLP logs |
| `events` | `alloy-events` | Kubernetes events, as logs |
| `traces` | `alloy-receiver` | The in-cluster OTLP receiver. It always accepts traces |

`alloy-receiver` runs only when `traces` is on, so applications can't push OTLP metrics or logs on their own. The OTLP endpoints are the `otlp_http_endpoint` and `otlp_grpc_endpoint` outputs: `alloy-receiver.grafana-alloy.svc.cluster.local`, on port 4318 for OTLP/HTTP and 4317 for OTLP/gRPC.

### Scrape interval

Metrics are scraped every 30 seconds when `workload_environment` is `production` and every 60 seconds when it is `test`. It is set by what the cluster runs, not by its Grafana Cloud stack, so the same interval applies to either `stack`: most non-live clusters still send to the production stack.

## Inputs

| Name | Description | Default |
| --- | --- | --- |
| `cluster_name` | Name of the EKS cluster, up to 50 letters, numbers, hyphens and underscores. Labels the cluster's telemetry, and names the role `<cluster_name>-grafana-alloy` and the secret `grafana-cloud/ingest/<cluster_name>` | Required |
| `stack` | Observability Platform's Grafana Cloud stack to send telemetry to: `development` or `production`. Both use the same PrivateLink endpoints, and it sets the stack ID that the OTLP gateway authenticates with | `"production"` |
| `observability_platform_account_id` | Account ID of the Observability Platform environment that manages the stack, which holds the ingest secret: its development environment for `development`, and its production environment for `production` | Required |
| `workload_environment` | `production` or `test`, which sets the scrape interval | Required |
| `access_verification` | URL of the issue or pull request recording that access to the cluster's data was verified | Required |
| `signals` | The signals to collect: `metrics`, `logs`, `events` and `traces` | All `true` |
| `service_namespaces` | Platform-managed namespaces whose Services Alloy may scrape when they have the `prometheus.io/scrape` annotation | `cert-manager`, `envoy-gateway-system`, `external-dns`, `gatekeeper-system`, `kube-system`, `logging`, `monitoring`, `opentelemetry-operator-system` |
| `collector_resources` | CPU and memory for each collector, by name, which replace its defaults | `{}` |
| `wait_for` | Something to install Alloy after, such as the kube-state-metrics release's ID. Only used for ordering | `null` |
| `tags` | Tags to apply to resources | `{}` |

By default the collectors request 910m CPU and 2.25Gi memory in total on one node, plus 110m and 320Mi for each additional node. That includes the `refresh-credential` containers, which request 10m and 64Mi in each pod and aren't affected by `collector_resources`. The defaults are sized for a small cluster, so check your own and set `collector_resources` if needed:

```hcl
collector_resources = {
  alloy-cluster = {
    requests = { memory = "1Gi" }
    limits   = { memory = "4Gi" }
  }
}
```

## Outputs

| Name | Description |
| --- | --- |
| `role_arn` | ARN of the collectors' IAM role, or `null` if no signal is enabled |
| `role_name` | Name of the collectors' IAM role, `<cluster_name>-grafana-alloy` |
| `namespace` | Namespace that Alloy runs in |
| `collectors` | Names of the collectors, which are also their Helm releases, service accounts and Pod Identity associations |
| `scrape_interval` | How often metrics are scraped |
| `otlp_http_endpoint` | In-cluster OTLP/HTTP endpoint for applications, or `null` without `traces` |
| `otlp_grpc_endpoint` | In-cluster OTLP/gRPC endpoint for applications, or `null` without `traces` |
| `helm_releases` | The Helm releases, with their chart and the values they were installed with |

## How it is built

The collection logic comes from Grafana's [Kubernetes Monitoring Helm chart](https://github.com/grafana/k8s-monitoring-helm) (`k8s-monitoring` 4.6.4), so the data carries the chart's standard job labels and works with Grafana Cloud's Kubernetes Monitoring app. The module renders the chart with `data "helm_template"` and keeps only the Alloy configuration it generates:

- **alloy-operator is not deployed.** Its default ClusterRole can create, change and delete Secrets, ConfigMaps and workloads cluster-wide, and holds RBAC `bind` and `escalate`, which is effectively cluster-admin. Each collector runs from the plain `grafana/alloy` chart (1.17.0, Alloy v1.23.0, pinned by digest) with its own least-privilege ClusterRole.
- **The chart's destinations are discarded.** Every feature forwards instead to [`templates/trusted.alloy.tftpl`](templates/trusted.alloy.tftpl), which applies the trusted labels and writes to Grafana Cloud over PrivateLink, with credentials from Pod Identity. The chart's own destinations would read Kubernetes Secrets.
- **Reviewed edits.** The module changes the rendered text in exactly these places, and the plan fails if any expected text isn't found the expected number of times, so a chart upgrade can't silently change them:
  - kubelet, cAdvisor, resource and probe scrapes verify the kubelet's serving certificate against the cluster CA, where the chart skips verification;
  - every other `insecure_skip_verify = true` becomes `false`;
  - annotated HTTP and HTTPS scrapes use `honor_labels = false` and `follow_redirects = false`, so applications can't replace the discovered namespace or redirect a scrape to a different workload;
  - each node's collector watches only its own node's pods;
  - Alloy's own metrics and the chart's self-reporting go to the Alloy-only stage.
- **Chart values.** cAdvisor keeps pod-level series and drops virtual network devices, and keeps `overlay` filesystem devices as well as physical ones, so containers' root filesystem usage is collected.
- **A second check.** `helm_release` has a precondition that fails the plan if a collector's configuration still skips TLS verification, honours target labels, reads Secrets or bypasses the trusted stages.

Alloy runs with `--stability.level=public-preview`, because `prometheus.enrich` and `loki.enrich` are public preview. Experimental components are rejected.

Upgrading either chart, or Alloy, must pass this repository's tests, which render the charts and check the edits and the generated configuration.

### Pod logs

Pod logs come from the Kubernetes pod log API, not node files. Reading `/var/log/pods` needs `hostPath` mounts, which the `restricted` pod security standard forbids. Each node's collector streams only its own node's pods, so the API connections are spread across nodes.
Journald, managed control plane and Auto Mode component logs aren't collected: the API server audit log is in CloudWatch, and Auto Mode component logs are vended to CloudWatch and S3.

### Application metrics

App teams put `prometheus.io/scrape: "true"` on the pod template and name the container port `metrics`. Alloy ignores tenant Service annotations, because a Service can point outside its namespace.
An explicit `prometheus.io/port` selects one port per pod, even with several containers. The job comes from `k8s.grafana.com/job`, then `app.kubernetes.io/name`, then `app`. Otherwise Alloy uses the pod name for an explicit port or the container name for the named port.
Both pod and Service scrapes honour `prometheus.io/path` (default `/metrics`) and `prometheus.io/scheme`. Alloy doesn't follow redirects, or send its token to applications. HTTPS targets must present a certificate trusted by the system roots.

Only the platform-managed namespaces in `service_namespaces` can opt in through a Service. Alloy scrapes `prometheus.io/port` or, if it is omitted, every Service port, and ignores `ExternalName` Services everywhere.

CP3 application namespaces deny ingress by default (`app-baseline`). The `ClusterNetworkPolicy` `grafana-alloy-app-metrics` (Admin tier, priority 100) admits only `alloy-cluster` pods, only to container ports named `metrics`, in namespaces labelled `container-platform/managed-by: app-baseline`.
The `prometheus.io/port` annotation alone is not enough there. OTLP push needs no change in the application namespace, because it is egress from the application.

Prometheus Operator `ServiceMonitor` and `PodMonitor` resources aren't discovered.

### OTLP

Pods can push OTLP metrics, logs and traces to `alloy-receiver`. The chart's `applicationObservability` feature isn't used: its Kubernetes attributes processor keeps attributes a client supplies, and identifies pods from them. Instead Alloy:

1. deletes every client-supplied `k8s.*`, `loki.*` hint and access attribute, from resources, data points, log records, trace instrumentation scopes, spans and span events;
2. identifies the sending pod only from the connection's source IP;
3. drops anything that doesn't match a pod;
4. sets `namespace` from the matched pod, and `pod` on metrics and traces.

Traces go to Grafana Cloud Traces through the PrivateLink OTLP gateway, as OTLP/HTTP on port 443, authenticated as the stack with the same write token. The gateway uses the stack's ID, so neither the secret's tags nor the credential init container change for it. Observability Platform stops trace ingestion by removing `traces:write` from the cluster's token policy.

### Permissions

One ClusterRole per collector, read-only, with no Secret or ConfigMap access, no wildcards and no `nodes/proxy`: `get` on `nodes/proxy` can be abused to run commands in pods through the kubelet. The kubelet authorises direct `/metrics/*` requests as `nodes/metrics`.

| Collector | Grants |
| --- | --- |
| `alloy-node` | `namespaces` and `pods` list and watch. With `metrics`: `nodes` list and watch, and `nodes/metrics` get. With `logs`: `pods` and `pods/log` get |
| `alloy-cluster` | `namespaces`, `pods`, `services` and `discovery.k8s.io/endpointslices` list and watch, and the non-resource URL `/metrics` get |
| `alloy-events` | `namespaces` and `events` list and watch |
| `alloy-receiver` | `namespaces`, `pods` and `apps/replicasets` list and watch |

Each collector's NetworkPolicy admits Alloy's HTTP port only from `alloy-cluster`, and OTLP only on `alloy-receiver`.

### Trusted labels

Alloy applies the labels that Grafana access depends on, in a final stage, to every log line and metric:

- `cluster` and `k8s_cluster_name`, from `cluster_name`.
- `is_alloy`: `"true"` for Alloy's own telemetry and anything in the `grafana-alloy` namespace, including the init and `refresh-credential` containers, otherwise `"false"`. Don't move a collector to a workload namespace.

Before that, it removes any `cluster`, `k8s_cluster_name`, `is_alloy`, `business_unit`, `product`, `environment`, `is_production` and `owner` an application supplied, including `exported_*` copies, and `service_name` from metrics:

- `namespace` comes from discovery for pod logs and annotation jobs, which set it as a target label, so `honor_labels = false` renames application copies. It comes from trusted platform output for kube-state-metrics, the kubelet and cAdvisor, and from the matched pod for OTLP. `exported_namespace` is always dropped. Pod annotations can't add log labels or replace the namespace.
- Kubernetes only requires an Event's involved object to be in the Event's own namespace when the Event has no `action`, so anyone who can create `events.k8s.io` Events could otherwise name another namespace. Events with an `action`, such as scheduler events, are therefore namespace-less, and keep the claimed namespace as the untrusted `object_namespace` structured metadata.
- The namespace labels `container-platform/{bu,product,environment,is-production,owner}` provide `business_unit`, `product`, `environment`, `is_production` and `owner`. Data is matched to the immutable `kubernetes.io/metadata.name` label of the namespaces listed from the API once a minute, so scaled-to-zero namespaces still match.
  Unmatched or namespace-less data is kept without tenant labels, and never dropped.
- Pod logs keep `pod`, `node`, `controller_kind`, `controller` and `service_instance_id` as Loki structured metadata, not index labels.

Traces carry the same values as resource attributes: `cluster`, `k8s.cluster.name`, `namespace`, `pod` and `is_alloy`. They have no tenant attributes.

Neither log contents, pod labels, annotations, OTLP attributes nor application labels confer access. Applications can choose their job labels, so don't use `job` for access.

## Rolling it out

1. Ask Observability Platform to create the cluster's ingest secret and access rules, and to complete its access checks with controlled, non-sensitive canaries for Loki, Mimir and Tempo, before any of the cluster's data flows. Stop if the evidence is missing or access is unexpected.
2. Check the Kubernetes context, and that the tenants' namespaces carry the `container-platform/*` labels: `kubectl get ns --show-labels`. Check that Observability Platform's access rules require `is_alloy`, because until Alloy sets it, nobody outside Observability Platform sees the cluster's data.
3. From a pod on Alloy's network path, check that Mimir, Loki and the OTLP gateway resolve to private addresses and present valid TLS. Expect HTTP 200 from Mimir and Loki. Stop on public resolution or a TLS failure.

   ```sh
   for host in mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net \
     prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net; do
     getent ahostsv4 "$host"
     curl -sS -o /dev/null -w '%{http_code}\n' "https://$host/"
   done
   ```

4. In a separate reviewed change, call the module with the `access_verification` link. Changes are expected only in the cluster's account and namespaces.
5. Check each collector's rollout: `kubectl -n grafana-alloy get daemonset,statefulset,deployment`. Every pod runs two containers, `alloy` and `refresh-credential`, and should be `2/2` ready. `kubectl -n grafana-alloy logs <pod> -c refresh-credential` shows nothing until the token is renewed, unless a read fails. Monitor API load, collector memory, dropped entries, write errors and ingestion volume, which grows with nodes, containers and API resources. Grafana Cloud bills by active series, log volume and ingested trace volume. cAdvisor and the API server's histograms dominate the series.
6. As an Observability Platform user in Explore, check the signals you enabled, replacing `<cluster>`:

   ```logql
   {cluster="<cluster>",namespace=~".+"}
   {cluster="<cluster>",job="integrations/kubernetes/eventhandler"}
   ```

   ```promql
   up{cluster="<cluster>"} == 0
   count by (is_alloy) ({cluster="<cluster>"})
   count by (cluster, namespace, business_unit, product, environment, is_production, owner) (kube_pod_status_phase{cluster="<cluster>"} == 1)
   ```

   Expect `up` to be 1 for every job and node. Pods and nodes in EKS Auto Mode share the cluster security group, whose self-referencing rule should admit Alloy to the kubelets on port 10250. If a kubelet certificate doesn't verify, scrapes fail closed (`up` is 0, with x509 errors).
   Don't fall back to `nodes/proxy` or `insecure_skip_verify`: the token would go to an unverified endpoint. Check that cluster-scoped kube-state-metrics series have no namespace or tenant labels, and that everything from `grafana-alloy` is `is_alloy="true"`.

If access is ever unexpected, stop ingestion and restrict the affected source straight away: stopping collection doesn't remove historical logs or traces. To stop traces alone, Observability Platform removes `traces:write`. To stop everything, destroy the module, or set `signals` to all `false`.

## Replacing the modernisation-platform-environments pilot

The pilot creates the same names as this module: the `grafana-alloy` namespace, the role `<cluster_name>-grafana-alloy`, the Helm releases and the `grafana-alloy-app-metrics` `ClusterNetworkPolicy`. Both can't exist at once, and there are no `moved` blocks, so turn the pilot off first, and let it destroy its resources. Then call this module.
With the same inputs it renders the same Alloy configuration as the pilot did after [modernisation-platform-environments#21290](https://github.com/ministryofjustice/modernisation-platform-environments/pull/21290), which keeps cAdvisor's `overlay` filesystem metrics, and the same Helm values apart from the `refresh-credential` container beside each collector. The pilot only reads its token when a pod starts.
`signals.events` and `signals.traces` are new switches: the pilot's `pod_logs` is `signals.logs` and `signals.events`, and its `pod_metrics` is `signals.metrics`.

## Limitations

- Both of Observability Platform's stacks are in the Grafana Cloud cell `prod-gb-south-1`, and share the Mimir, Loki and OTLP gateway PrivateLink endpoints that this module records. They are the services that Modernisation Platform's centralised endpoints hub serves for both stacks (`grafana_ingest_cells` in `core-network-services/vpc-endpoints-grafana-ingest.tf`).
  A stack in another cell would need its own, so keep the two in step.
- The role trusts only the named cluster's collectors, so call the module once per cluster.
- The refresher needs Secrets Manager every five minutes. While it can't reach it, the collectors keep sending with the token they have, until it expires.
- The `monitoring`, `grafana-alloy` and `app-baseline` names, and the `container-platform/*` namespace labels, are Cloud Platform's, and aren't inputs.
