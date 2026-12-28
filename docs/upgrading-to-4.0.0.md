# Upgrading from 3.x to 4.0.0

4.0.0 is a breaking release:

- Amazon Managed Grafana (AMG) is removed.
- The `grafana_cloud` input is flattened into `stack`, `data_sources` and `pdc_agent`.
- `modules/grafana-cloud` is renamed `modules/account`.
- `modules/alloy` is new, for Cloud Platform (CP3) clusters.

Upgrading a tenant that has already turned AMG off replaces nothing in Grafana Cloud or the PDC agent: the `grafana-cloud` role, its policy attachments and the PDC agent's resources are moved to their new addresses with `moved` blocks. Tests check this, including against the state of 3.2.1.

## Before you upgrade

1. **Be on 3.2.1.** 4.0.0 removes the `moved` blocks of earlier releases, so upgrade to 3.2.1 and apply before 4.0.0 if you are on an earlier version.
1. **Stop using Amazon Managed Grafana.** 4.0.0 doesn't manage the `observability-platform` role or its policy attachments. Check that nothing uses them, then do one of the following:
   - Set `enable_amazon_managed_grafana = false` on 3.2.1 and apply. The plan destroys the AMG role and its attachments, and nothing else.
   - Or upgrade with AMG still enabled. The 4.0.0 plan destroys the same resources: the role, and an attachment for each of its policies. To keep the role, and have Terraform stop managing it, add a `removed` block to the configuration that calls the module (Terraform 1.7 or later). Use the name of your module call:

     ```hcl
     removed {
       from = module.observability_platform_tenant.module.amazon_managed_grafana

       lifecycle {
         destroy = false
       }
     }
     ```

1. **Back up the state.** Moving state back to 3.x isn't supported.

## Change the module call

| 3.x | 4.0.0 |
| --- | --- |
| `enable_amazon_managed_grafana` | Removed |
| `role_name` | Removed |
| `enable_prometheus`, `enable_xray` | Removed. They only changed the AMG role. The `grafana-cloud` role's policies are set by `data_sources` |
| `observability_platform_account_id` | Optional, and required only when `pdc_agent.enabled` is `true` |
| `additional_policies` | `additional_policies`, which now attaches to the `grafana-cloud` role only |
| `grafana_cloud.enabled` | Removed. The `grafana-cloud` role is always created |
| `grafana_cloud.stack` | `stack` |
| `grafana_cloud.additional_policies` | Merged into `additional_policies` |
| `grafana_cloud.pdc_agent` | `pdc_agent`, with the same attributes |
| `tags` | `tags` |
| Output `amazon_managed_grafana_role_arn` | Removed |
| Outputs `grafana_cloud_role_arn`, `grafana_cloud_pdc_agent_execution_role_arn`, `grafana_cloud_pdc_agent_restarter_role_arn` and `grafana_cloud_pdc_agent_security_group_id` | Unchanged |

For example, this 3.x call:

```hcl
module "observability_platform_tenant" {
  source  = "ministryofjustice/observability-platform-tenant/aws"
  version = "3.2.1"

  enable_amazon_managed_grafana     = false
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]

  additional_policies = {
    additional_athena_policy = aws_iam_policy.grafana_athena_full_access_policy.arn
  }

  grafana_cloud = {
    stack               = "production"
    additional_policies = { devops_guru = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess" }

    pdc_agent = {
      enabled = true
      allowed_targets = [
        { cidr_block = "10.26.0.0/21", port = 443 },
      ]
    }
  }

  tags = local.tags
}
```

becomes:

```hcl
module "observability_platform_tenant" {
  source  = "ministryofjustice/observability-platform-tenant/aws"
  version = "4.0.0"

  stack = "production"

  # The 3.x role always had these three policies, and they are on by default. Turn off the ones you don't use
  data_sources = {
    cloudwatch = true
    xray       = true
    prometheus = true
    athena     = false
  }

  observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]

  additional_policies = {
    additional_athena_policy = aws_iam_policy.grafana_athena_full_access_policy.arn
    devops_guru              = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess"
  }

  pdc_agent = {
    enabled = true
    allowed_targets = [
      { cidr_block = "10.26.0.0/21", port = 443 },
    ]
  }

  tags = local.tags
}
```

Things to check:

- **`additional_policies`**: 3.x attached the root `additional_policies` to both roles and `grafana_cloud.additional_policies` to the `grafana-cloud` role only, as the sum of the two. 4.0.0 has one map for the `grafana-cloud` role. Merge your two maps, keeping their keys: the attachments are tracked by key, so a changed key detaches and attaches that policy.
- **`data_sources`**: `cloudwatch`, `xray` and `prometheus` default to `true`, so the role keeps the access it had in 3.x. Setting one to `false` detaches its policy, which removes Grafana Cloud's access to that data source. The 4.0.0 plan shows each one. To query Athena, see [Athena](../README.md#athena).
- **`observability_platform_account_id`**: it is only needed with the PDC agent, but it is required then, even if you set `pdc_agent.token_secret_arn`: the role that restarts the agent trusts that account's token rotator. It must be 12 digits.
- **`grafana_cloud = { enabled = false }`**: the `grafana-cloud` role is always created. If you used that setting to only run AMG, which is removed, move to Grafana Cloud first.
- **`modules/grafana-cloud`**: if you call the submodule directly, its source is now `//modules/account`, it needs a `data_sources` input, and its `pdc_agent` input has no defaults, because the root module sets them.

## Check the plan

Run `terraform plan`. If AMG is off, expect:

- every resource of the `grafana-cloud` role and the PDC agent to be reported as `has moved to`, from `module.<name>.module.grafana_cloud[0]` to `module.<name>.module.account`, and the three policy attachments from `cloudwatch_readonly_access` to `cloudwatch_readonly_access[0]`, and likewise for `amazon_prometheus_query_access` and `xray_readonly_access`;
- nothing to add, change or destroy, apart from anything you have changed on purpose, such as a `data_sources` setting.

If the plan replaces, or destroys, Grafana Cloud or PDC agent resources, such as the `grafana-cloud` role, don't apply it: the role's name and trust are what Observability Platform relies on. Check that you changed the module call as above, and that you didn't change the module's name or `count`.

## Cloud Platform clusters

Cloud Platform (CP3) clusters can now run Grafana Alloy with [`modules/alloy`](../modules/alloy/README.md), once per cluster, alongside the root module in the cluster's account. Each call chooses the Observability Platform stack it sends to with `stack`, which is `production` by default.
If the OCTO non-live pilot in modernisation-platform-environments is running, turn it off, so that it destroys its namespace, role and Helm releases, before you call the module: both create the same names, and there are no `moved` blocks.
Observability Platform must also create the cluster's ingest secret and access rules, in the environment that manages the stack. See [Rolling it out](../modules/alloy/README.md#rolling-it-out).

**`stack` and `observability_platform_account_id` go together.** Alloy reads its write token from the secret `grafana-cloud/ingest/<cluster_name>` in the account of the Observability Platform environment that manages the stack. A call for the development stack must use Observability Platform's **development** account, not its production one, and a call for the production stack its production account:

```hcl
# Production stack
module "alloy" {
  source  = "ministryofjustice/observability-platform-tenant/aws//modules/alloy"
  version = "4.0.0"

  cluster_name                      = "container-platform-octo-nonlive"
  stack                             = "production"
  workload_environment              = "test"
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]
  access_verification               = "https://github.com/ministryofjustice/observability-platform/issues/367#issuecomment-1234567890"

  wait_for = helm_release.kube_state_metrics.id

  tags = local.tags
}
```

```hcl
# Development stack, with Observability Platform's development account
module "alloy" {
  source  = "ministryofjustice/observability-platform-tenant/aws//modules/alloy"
  version = "4.0.0"

  cluster_name                      = "my-development-cluster"
  stack                             = "development"
  workload_environment              = "test"
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-development"]
  access_verification               = "https://github.com/ministryofjustice/observability-platform/issues/1234#issuecomment-1234567890"

  wait_for = helm_release.kube_state_metrics.id

  tags = local.tags
}
```

The stack doesn't set how often metrics are scraped: `workload_environment` does, every 30 seconds for `production` and every 60 seconds for `test`.

**Renewing the write token.** Alloy picks up a renewed write token without restarting. Every collector pod runs a `refresh-credential` container beside Alloy, which reads the ingest secret every five minutes and swaps a new value into the file that Alloy reads its password from. It uses the same role and Secrets Manager calls as the init container, so Observability Platform's secret and KMS key policies don't change, and it has no input. The pilot only reads its token when a pod starts, so for a cluster that replaces it:

- Observability Platform must keep the token that a renewal replaces valid for at least 15 minutes, and preferably for days. Its 60-day tokens, renewed in their last 30 days and valid until they expire, do, unless a renewal is left until the last minutes. Grafana Cloud rejects an expired or revoked token, and Alloy drops that data without retrying it.
- The Mimir and Loki user IDs are still only read when a pod starts, so restart the collectors after they change.
- Each pod now runs two containers, and requests another 10m CPU and 64Mi memory.
- Watch the counters that show a rejected token, and alert when a cluster's data stops. See [Renewing the write token](../modules/alloy/README.md#renewing-the-write-token).
