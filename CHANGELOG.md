# Changelog

<!-- markdownlint-disable MD024 -->

## 4.0.0

Supports Modernisation Platform and Cloud Platform (CP3) clusters, and removes Amazon Managed Grafana. See [Upgrading from 3.x to 4.0.0](docs/upgrading-to-4.0.0.md).

### Breaking changes

- Removed Amazon Managed Grafana (AMG), which is being replaced by Grafana Cloud:
  - the `modules/amazon-managed-grafana` submodule and its `observability-platform` role;
  - the `enable_amazon_managed_grafana`, `role_name`, `enable_prometheus` and `enable_xray` inputs;
  - the `amazon_managed_grafana_role_arn` output;
  - the `moved` blocks for AMG, so upgrade to 3.2.1 before 4.0.0 if you are on an earlier version.

  **Upgrading a tenant that still has AMG enabled plans destroying its AMG role and policy attachments.** Turn AMG off on 3.2.x first, or stop Terraform managing the role with a `removed` block.
- Flattened the `grafana_cloud` input into `stack`, `data_sources`, `additional_policies` and `pdc_agent`. `grafana_cloud.enabled` is removed, because the `grafana-cloud` role is always created.
- `additional_policies` attaches only to the `grafana-cloud` role, because there is no AMG role to share them with. Merge 3.x's `additional_policies` and `grafana_cloud.additional_policies`, keeping their keys.
- `observability_platform_account_id` is optional, and required only when `pdc_agent.enabled` is `true`, whether or not `pdc_agent.token_secret_arn` is set. It must be 12 digits.
- Renamed `modules/grafana-cloud` to `modules/account`. It has a new required `data_sources` input, and `observability_platform_account_id` is optional.

### Added

- `data_sources`, which sets the permissions of the `grafana-cloud` role: `cloudwatch`, `xray`, `prometheus` and `athena`. Each one attaches its own policy, and one set to `false` has its policy detached. `cloudwatch`, `xray` and `prometheus` default to `true`, which is the access the role had in 3.x, and `athena` defaults to `false`.
- Athena support. `data_sources.athena` adds a least-privilege inline policy, based on AWS's `AmazonGrafanaAthenaAccess` without its S3 access. It lists the Athena catalogs and the Glue catalog, and runs queries in workgroups tagged `GrafanaDataSource`. Grant S3 access, and any KMS keys, with `additional_policies`.
- `modules/alloy`: Grafana Alloy for Cloud Platform (CP3) EKS clusters, generalised from the OCTO non-live pilot in modernisation-platform-environments. It runs one set of collectors per cluster, with least-privilege RBAC for each, a `ClusterNetworkPolicy` for application metrics, trusted cluster and namespace labels, and credentials from Pod Identity that it reads from Observability Platform's account.
  - The cluster name is an input, the Grafana Cloud endpoints come from `stack`, and the scrape interval comes from `workload_environment`: 30 seconds for `production` workloads and 60 seconds for `test` ones, whichever stack the cluster sends to.
  - Each call chooses Observability Platform's `production` or `development` stack with `stack`. They share the same PrivateLink endpoints, so only the stack ID that the OTLP gateway authenticates with differs.
  - `observability_platform_account_id` must be the account of the Observability Platform environment that manages the stack, because the write secret lives there: its development account for `stack = "development"`, and its production account for `"production"`.
  - `signals` switches `metrics`, `logs`, `events` and `traces` on and off separately.
  - `access_verification` is required: a link to the record that access to the cluster's data in Grafana was verified.
  - cAdvisor keeps `overlay` filesystem metrics, from modernisation-platform-environments#21290.
  - A `refresh-credential` container beside Alloy in every collector pod reads the ingest secret every five minutes and swaps a renewed write token into the file that Alloy reads, so Observability Platform can renew the token without restarting the collectors. It runs the init container's image, security context and role, so no permissions change, and it adds no input. The token that a renewal replaces must stay valid for at least 15 minutes. The user IDs are still only read when a pod starts.
- `moved` blocks, so upgrading from 3.x with AMG already turned off replaces none of the `grafana-cloud` role, its policy attachments and the PDC agent. They move `module.grafana_cloud[0]` to `module.account`, and each data source's policy attachment to its counted address.
- Tests for the `moved` blocks (`tests/upgrade.tftest.hcl`), for the names that Observability Platform depends on (the `grafana-cloud`, `grafana-pdc-agent-execution`, `grafana-pdc-agent-restarter` and `<cluster>-grafana-alloy` roles, the `grafana-pdc-agent` ECS cluster and service, and the secrets' names), and for the Alloy module, including the script that refreshes its write token (`tests/refresh-credential.test.sh`, which `make test` runs).

### Changed

- `observability_platform_account_id` must match `^[0-9]{12}$`, rather than only having 12 characters.
- The Terraform tests need Terraform 1.11 or later. The module itself still needs `~> 1.3`, and `modules/alloy` needs `~> 1.5`.

## 3.2.1

### Fixed

- The PDC agent task definition no longer shows a perpetual diff and replacement, by setting the empty `linuxParameters.capabilities.add` list that ECS returns.

## 3.2.0

### Added

- `enable_amazon_managed_grafana`, defaulting to `true`, to let Grafana Cloud / PDC-only tenants skip the AMG role and its policy attachments.
- A module `moved` block preserving existing AMG resources when upgrading to the counted module. Earlier root-resource moves remain supported.

### Changed

- `amazon_managed_grafana_role_arn` returns `null` when AMG is disabled. Disabling AMG on an existing tenant plans removal of its AMG resources; Grafana Cloud and PDC remain unchanged.
