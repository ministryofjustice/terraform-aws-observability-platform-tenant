# Observability Platform Tenant Terraform Module

[![repo standards badge](https://img.shields.io/endpoint?labelColor=231f20&color=005ea5&style=for-the-badge&label=MoJ%20Compliant&url=https%3A%2F%2Foperations-engineering-reports.cloud-platform.service.justice.gov.uk%2Fapi%2Fv1%2Fcompliant_public_repositories%2Fendpoint%2Ftemplate-repository&logo=data:image/png;base64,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)](https://operations-engineering-reports.cloud-platform.service.justice.gov.uk/public-report/terraform-aws-observability-platform-tenant)

This Terraform module provisions what [Observability Platform](https://github.com/ministryofjustice/observability-platform) needs to read from a tenant's AWS account with [Grafana Cloud](https://grafana.com/products/cloud/), and the [Grafana Alloy](https://grafana.com/docs/alloy/latest/) collectors that send a Cloud Platform (CP3) cluster's telemetry to it.

| Module | Creates | Create it |
| --- | --- | --- |
| Root module, `ministryofjustice/observability-platform-tenant/aws` | The [`account`](modules/account) module: the `grafana-cloud` role that Grafana Cloud assumes to read the data sources you enable, and an optional [Private Data Source Connect (PDC)](https://grafana.com/docs/grafana-cloud/observe-and-act/connect-externally-hosted/private-data-source-connect/) agent on ECS Fargate | Once per AWS account |
| [`modules/alloy`](modules/alloy/README.md) | Grafana Alloy collectors for a Cloud Platform EKS cluster, with the IAM role they send telemetry with | Once per cluster |

Grafana Cloud data sources assume the `grafana-cloud` role with [Grafana Assume Role](https://grafana.com/docs/grafana/latest/datasources/aws-cloudwatch/aws-authentication/#use-grafana-assume-role), using the stack's shared external ID. Data sources with a unique per-data-source external ID can't assume it.

Amazon Managed Grafana (AMG) is no longer supported. 4.0.0 removed its role and inputs: see [Upgrading](#upgrading).

## Requirements

| Name | Version |
| --- | --- |
| Terraform | `~> 1.3`, or `~> 1.5` for `modules/alloy` |
| `hashicorp/aws` | `~> 6.0` |

`modules/alloy` also needs the `hashicorp/helm` (`>= 3.0`), `hashicorp/kubernetes` (`>= 2.0`) and `hashicorp/time` (`~> 0.10`) providers: see [its documentation](modules/alloy/README.md).

## Usage

### From Modernisation Platform Environments

```hcl
module "observability_platform_tenant" {
  source  = "ministryofjustice/observability-platform-tenant/aws"
  version = "4.0.0"

  stack = "production"

  data_sources = {
    cloudwatch = true
    xray       = false
    prometheus = false
    athena     = false
  }

  pdc_agent = {
    enabled = false
  }

  tags = local.tags
}
```

Set the data sources the account has. `cloudwatch`, `xray` and `prometheus` are on by default, which is the access the `grafana-cloud` role had before 4.0.0, so turn off the ones you don't use. See [Data sources](#data-sources).

Then add the account to your tenant in Observability Platform's [Grafana Cloud tenant configuration](https://github.com/ministryofjustice/modernisation-platform-environments/blob/main/terraform/environments/observability-platform/grafana-cloud-tenant-environment-configurations.tf), which sets up its data sources in Grafana Cloud.

The role trusts Observability Platform's production stack. To try the development stack instead, set `stack = "development"`.

### All inputs

Every input, set to its default unless marked otherwise. See [Inputs](#inputs) for descriptions.

```hcl
module "observability_platform_tenant" {
  source  = "ministryofjustice/observability-platform-tenant/aws"
  version = "4.0.0"

  stack = "production" # or "development"

  data_sources = {
    cloudwatch = true  # CloudWatchReadOnlyAccess
    xray       = true  # AWSXrayReadOnlyAccess
    prometheus = true  # AmazonPrometheusQueryAccess
    athena     = false # a least-privilege policy to query Athena: see below
  }

  # Not a default: only needed with the PDC agent
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]

  additional_policies = {} # attached to the grafana-cloud role, e.g. { athena_s3 = aws_iam_policy.athena_s3.arn }

  pdc_agent = {
    enabled          = false # opt in, with pdc_enabled = true in Observability Platform
    token_secret_arn = null  # defaults to grafana-cloud/pdc/<account ID> in Observability Platform
    subnet_ids       = null  # defaults to the Modernisation Platform general-private subnets
    allowed_targets = [      # not a default: data sources the agent may connect to
      { cidr_block = "10.26.0.0/21", port = 443 },
    ]
    desired_count      = 3 # at least 2
    cpu                = 256
    memory             = 512
    image              = "docker.io/grafana/pdc-agent@sha256:32332a5d4605598d091ecaec7f977c2aecf3bdb89fb424328b3062f6c5d40561" # 0.0.69
    extra_args         = []
    log_retention_days = 365
    alarm_actions      = [] # e.g. SNS topic ARNs
    egress_cidr_blocks = ["0.0.0.0/0"]
    privatelink        = true
  }

  tags = local.tags
}
```

### Data sources

`data_sources` controls the permissions of the `grafana-cloud` role. Each data source you enable attaches the policy it needs, and one you disable detaches it, so **disabling a data source removes Grafana Cloud's access to it**.

| Data source | Default | Permissions |
| --- | --- | --- |
| `cloudwatch` | `true` | The `CloudWatchReadOnlyAccess` managed policy |
| `xray` | `true` | The `AWSXrayReadOnlyAccess` managed policy |
| `prometheus` | `true` | The `AmazonPrometheusQueryAccess` managed policy |
| `athena` | `false` | The inline `athena` policy, below |

The defaults keep the access that the role had in 3.x, so upgrading doesn't remove any. The role itself is always created.

#### Athena

The `athena` policy is based on AWS's [`AmazonGrafanaAthenaAccess`](https://docs.aws.amazon.com/aws-managed-policy/latest/reference/AmazonGrafanaAthenaAccess.html) managed policy, without its S3 access. It lets the role:

- list Athena data catalogs and workgroups, and read databases and table metadata in the account's data catalogs;
- start, stop and read queries in workgroups that have a `GrafanaDataSource` tag, with any value;
- read databases, tables and partitions in the account's Glue Data Catalog.

It grants no access to S3 or KMS, so Athena can only query the data the role is given elsewhere. To use it:

1. Set `data_sources = { athena = true }`.
1. Tag each Athena workgroup that Grafana should query with `GrafanaDataSource`, for example `GrafanaDataSource = "true"`.
1. Give the role the S3 access Athena needs, with `additional_policies`: read access to the buckets that hold the data, and read and write access to the workgroup's query result bucket. Add `kms:Decrypt` too, and `kms:GenerateDataKey` for the query results, for the KMS keys that encrypt them. If a bucket or key is in another account, its resource policy must also allow the `grafana-cloud` role.

```hcl
data "aws_iam_policy_document" "grafana_athena_s3" {
  statement {
    sid       = "ReadData"
    actions   = ["s3:GetBucketLocation", "s3:GetObject", "s3:ListBucket"]
    resources = ["arn:aws:s3:::my-data-bucket", "arn:aws:s3:::my-data-bucket/*"]
  }

  statement {
    sid = "ReadAndWriteQueryResults"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:GetBucketLocation",
      "s3:GetObject",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]
    resources = ["arn:aws:s3:::my-athena-results-bucket", "arn:aws:s3:::my-athena-results-bucket/*"]
  }
}

resource "aws_iam_policy" "grafana_athena_s3" {
  name   = "grafana-athena-s3"
  policy = data.aws_iam_policy_document.grafana_athena_s3.json
}

module "observability_platform_tenant" {
  source  = "ministryofjustice/observability-platform-tenant/aws"
  version = "4.0.0"

  data_sources = {
    athena = true
  }

  additional_policies = {
    athena_s3 = aws_iam_policy.grafana_athena_s3.arn
  }

  tags = local.tags
}
```

The keys of `additional_policies` must be known at plan time.

### Querying data sources inside a VPC

The module can run a PDC agent, so Grafana Cloud can query data sources that are only reachable inside your VPC, such as OpenSearch or a database. The agent is opt-in: only enable it if the account has private data sources to query.
Set `pdc_enabled = true` for the account in the Grafana Cloud tenant configuration, and Observability Platform creates a PDC token for it, in a secret named `grafana-cloud/pdc/<account ID>` that only the agent can read.

To let the agent reach your data sources:

1. Enable the agent and set the data sources it may connect to. `observability_platform_account_id` is required when the agent is enabled: the agent's token is in that account, and the role that restarts the agent trusts that account's token rotator.

   ```hcl
   module "observability_platform_tenant" {
     source  = "ministryofjustice/observability-platform-tenant/aws"
     version = "4.0.0"

     observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]

     pdc_agent = {
       enabled = true
       allowed_targets = [
         { cidr_block = "10.26.0.0/21", port = 443 },
       ]
     }

     tags = local.tags
   }
   ```

1. Allow the agent's security group, output as `grafana_cloud_pdc_agent_security_group_id`, into each data source's security group.

The agent reads its token from the secret in the `observability_platform_account_id` account when it starts. If the agent is deployed before the secret exists, ECS keeps retrying its tasks, at most 27 minutes apart, so the agent starts by itself once the secret exists. The agent doesn't notice when the token changes, so after Observability Platform replaces the token, restart the agent:

```bash
aws ecs update-service --cluster grafana-pdc-agent --service grafana-pdc-agent --force-new-deployment
```

By default the agent runs three tasks in the Modernisation Platform `general-private` subnets. Outside Modernisation Platform member accounts, or in accounts with more than one VPC's `general-private` subnets such as core-vpc, set `subnet_ids`, or opt out:

```hcl
pdc_agent = {
  enabled     = true
  subnet_ids  = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"] # replace with private subnet IDs
  privatelink = false # use the internet if Grafana Cloud PDC PrivateLink endpoints are not available
  allowed_targets = [
    { cidr_block = "10.26.0.0/21", port = 443 }, # replace with the data sources' CIDRs and ports
  ]
}
```

The agent connects to Grafana Cloud's PDC API on port 443 and PDC gateway on port 22 through Grafana Cloud's [PDC PrivateLink endpoints](https://grafana.com/docs/grafana-cloud/observe-and-act/connect-externally-hosted/private-data-source-connect/pdc-agent-aws-privatelink/) in its VPC, which Modernisation Platform manages in core-vpc.
Until the endpoints exist, the agent keeps retrying, and connects once they do.
Outside Modernisation Platform, create the endpoints in the agent's VPC, or set `privatelink = false` to connect over the internet, which needs outbound port 22.

The agent also connects to Docker Hub, Secrets Manager and CloudWatch Logs on port 443, so its subnets need a NAT gateway, or VPC endpoints for those services. To limit where it can connect, set `egress_cidr_blocks`.
Docker Hub may rate limit anonymous image pulls. To avoid this, set `image` to a copy in ECR, for example through a pull through cache.

The agent runs as a non-root user with all Linux capabilities dropped. Its root filesystem is writable, because it writes SSH keys to its home directory when it starts, and Fargate volumes are not writable by non-root users.

Its execution role is named `grafana-pdc-agent-execution`, which the token secret and key policies in Observability Platform trust, so each account can run one agent.

### Cloud Platform clusters

A Cloud Platform (CP3) EKS cluster also sends its metrics, logs, Kubernetes events and traces to one of Observability Platform's Grafana Cloud stacks with Grafana Alloy. Call the account module above once per AWS account, and the Alloy module once per cluster. Each call chooses its stack with `stack`, which is `production` by default.

**`stack` and `observability_platform_account_id` go together.** Alloy reads its write token from the secret `grafana-cloud/ingest/<cluster_name>`, which Observability Platform creates in the account of the environment that manages the stack. So a call for the development stack must use Observability Platform's **development** account, not its production one, and the other way round:

| `stack` | `observability_platform_account_id` | Stack ID |
| --- | --- | --- |
| `"production"` | The account of Observability Platform's production environment | `1907875` |
| `"development"` | The account of Observability Platform's development environment | `1907843` |

On Modernisation Platform, these are `local.environment_management.account_ids["observability-platform-production"]` and `local.environment_management.account_ids["observability-platform-development"]`. To keep a call's stack and account in step, derive both from one value, for example `account_ids["observability-platform-${local.stack}"]`, as the Cloud Platform network workspaces do for the PDC agent.

For the production stack:

```hcl
module "alloy" {
  source  = "ministryofjustice/observability-platform-tenant/aws//modules/alloy"
  version = "4.0.0"

  cluster_name                      = "container-platform-octo-nonlive"
  stack                             = "production"
  workload_environment              = "test" # scrapes metrics every 60 seconds, or every 30 seconds for "production"
  observability_platform_account_id = local.environment_management.account_ids["observability-platform-production"]
  access_verification               = "https://github.com/ministryofjustice/observability-platform/issues/367#issuecomment-1234567890"

  wait_for = helm_release.kube_state_metrics.id

  tags = local.tags
}
```

For the development stack, with the development account:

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

Each signal (`metrics`, `logs`, `events` and `traces`) can be turned off with `signals`. Alloy also keeps its write token current: when Observability Platform renews the token in the secret, the collectors use it within minutes, without restarting, as long as the token it replaces stays valid for at least 15 minutes. Read the [Alloy module's documentation](modules/alloy/README.md) for what it needs from the cluster and from Observability Platform, how it is secured and how to roll it out.

### Names that Observability Platform depends on

Observability Platform's policies and automation refer to these by name, so they must not change:

| Name | Used by Observability Platform for |
| --- | --- |
| IAM role `grafana-cloud` | Grafana's AWS account, `008923505280`, assumes it with the stack's ID as the external ID: `1907843` for the development stack and `1907875` for the production stack |
| IAM roles `grafana-pdc-agent-execution` and `grafana-pdc-agent-restarter` | The PDC token secret and key policies trust the execution role. The token rotator assumes the restarter role |
| ECS cluster and service `grafana-pdc-agent` | The token rotator restarts the agent by these names |
| Secret `grafana-cloud/pdc/<account ID>` in Observability Platform's account | The PDC agent's token, which Observability Platform creates |
| IAM role `<cluster_name>-grafana-alloy`, from `modules/alloy` | The ingest secret's policy and its KMS key trust it by name |
| Secret `grafana-cloud/ingest/<cluster_name>` in Observability Platform's account | Alloy's write token, which Observability Platform creates and can renew, and this module only reads |

## Inputs

| Name | Description | Default |
| --- | --- | --- |
| `stack` | Observability Platform stack trusted to assume the role, and that the PDC agent connects to: `development` or `production` | `"production"` |
| `data_sources` | The data sources Grafana Cloud reads in this account, below | `cloudwatch`, `xray` and `prometheus` on, `athena` off |
| `observability_platform_account_id` | Account ID of the Observability Platform environment, which holds the PDC agent's token and runs the rotator that restarts it. Required when `pdc_agent.enabled` is `true` | `null` |
| `additional_policies` | ARNs of policies to attach to the `grafana-cloud` role | `{}` |
| `pdc_agent` | A Private Data Source Connect agent, below | Not enabled |
| `tags` | Tags to apply to resources | `{}` |

| `data_sources` attribute | Description | Default |
| --- | --- | --- |
| `cloudwatch` | CloudWatch metrics and logs, with the `CloudWatchReadOnlyAccess` managed policy | `true` |
| `xray` | X-Ray traces, with the `AWSXrayReadOnlyAccess` managed policy | `true` |
| `prometheus` | Amazon Managed Service for Prometheus, with the `AmazonPrometheusQueryAccess` managed policy | `true` |
| `athena` | Amazon Athena, with a least-privilege inline policy that has no S3 access | `false` |

| `pdc_agent` attribute | Description | Default |
| --- | --- | --- |
| `enabled` | Run the PDC agent. Must match the account's `pdc_enabled` in Observability Platform | `false` |
| `token_secret_arn` | Full ARN of the agent's token secret, to use a different secret | `grafana-cloud/pdc/<account ID>` in Observability Platform |
| `subnet_ids` | Private subnets to run the agent in | Modernisation Platform `general-private` subnets |
| `allowed_targets` | CIDR blocks and TCP ports of data sources the agent may connect to | `[]` |
| `desired_count` | Number of agent tasks, at least 2 | `3` |
| `cpu`, `memory` | Task CPU units and memory in MiB | `256`, `512` |
| `image` | Agent image | `grafana/pdc-agent` 0.0.69, pinned by digest |
| `extra_args` | Extra arguments for the agent | `[]` |
| `log_retention_days` | Days to keep the agent's logs | `365` |
| `alarm_actions` | ARNs to notify when fewer agent tasks are running than desired | `[]` |
| `egress_cidr_blocks` | CIDR blocks the agent may reach on ports 22 and 443, for Grafana Cloud and AWS APIs | `["0.0.0.0/0"]` |
| `privatelink` | Connect to Grafana Cloud through the PDC PrivateLink endpoints in the agent's VPC, or over the internet if `false` | `true` |

The inputs of `modules/alloy` are in [its documentation](modules/alloy/README.md#inputs).

## Outputs

| Name | Description |
| --- | --- |
| `grafana_cloud_role_arn` | ARN of the Grafana Cloud role |
| `grafana_cloud_pdc_agent_execution_role_arn` | ARN of the PDC agent execution role, or null if the agent is not enabled |
| `grafana_cloud_pdc_agent_restarter_role_arn` | ARN of the PDC agent restarter role, or null if the agent is not enabled |
| `grafana_cloud_pdc_agent_security_group_id` | ID of the PDC agent security group, or null if the agent is not enabled |

## Upgrading

4.0.0 is a breaking release. It removes Amazon Managed Grafana, flattens the `grafana_cloud` input into `stack`, `data_sources` and `pdc_agent`, renames `modules/grafana-cloud` to `modules/account`, and adds `modules/alloy`.
Upgrading a tenant that has already turned Amazon Managed Grafana off replaces nothing in Grafana Cloud or the PDC agent. Read [Upgrading from 3.x to 4.0.0](docs/upgrading-to-4.0.0.md) first, and the [changelog](CHANGELOG.md).

## Testing

```bash
make test
```

This needs Docker for LocalStack, and `tflocal` from `requirements-dev.txt`. Most tests use mocked providers, so they also run without Docker or AWS credentials. They need Terraform 1.11 or later:

```bash
terraform init
terraform test -filter=tests/root.tftest.hcl -filter=tests/account.tftest.hcl -filter=tests/account_pdc_agent.tftest.hcl -filter=tests/upgrade.tftest.hcl
```

`tests/upgrade.tftest.hcl` checks that upgrading from 3.x moves resources instead of replacing them. It applies 3.x's resource addresses, from `tests/fixtures/v3`, to a mocked provider, then the current code to the same state with another one that gives the resources it creates different IDs, and checks that the resources still have 3.x's.

`tests/alloy.tftest.hcl` renders Grafana's Kubernetes Monitoring and Alloy Helm charts, so it needs network access to Grafana's chart repository and takes a couple of minutes:

```bash
terraform test -filter=tests/alloy.tftest.hcl
```

`tests/refresh-credential.test.sh` runs the script that keeps Alloy's write token current against a stand-in for the AWS CLI, so it needs nothing but `sh`. `make test` runs it first:

```bash
sh tests/refresh-credential.test.sh
```

### Contributing

The base branch requires _all_ commits to be signed. Learn more about [signing commits](https://docs.github.com/en/authentication/managing-commit-signature-verification/about-commit-signature-verification).
