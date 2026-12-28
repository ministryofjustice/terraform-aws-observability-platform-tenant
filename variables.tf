variable "stack" {
  type        = string
  description = "Observability Platform Grafana Cloud stack to trust, and that the PDC agent connects to: 'development' or 'production'"
  default     = "production"

  validation {
    condition     = contains(["development", "production"], var.stack)
    error_message = "stack must be 'development' or 'production'"
  }
}

variable "data_sources" {
  type = object({
    cloudwatch = optional(bool, true)
    xray       = optional(bool, true)
    prometheus = optional(bool, true)
    athena     = optional(bool, false)
  })
  description = <<-EOT
    The data sources Grafana Cloud reads in this account, through the 'grafana-cloud' role. Each one you enable attaches the policy it needs; any you disable are detached.

    - cloudwatch: CloudWatch metrics and logs, with the CloudWatchReadOnlyAccess managed policy.
    - xray: AWS X-Ray traces, with the AWSXrayReadOnlyAccess managed policy.
    - prometheus: Amazon Managed Service for Prometheus, with the AmazonPrometheusQueryAccess managed policy.
    - athena: Amazon Athena. Adds a least-privilege policy to list and read the Glue catalog and to run queries in workgroups tagged 'GrafanaDataSource'. It has no S3 access: grant the role your data and query result buckets with additional_policies.
  EOT
  default     = {}
  nullable    = false
}

variable "observability_platform_account_id" {
  type        = string
  description = "Account ID of the Observability Platform environment. Only needed when the PDC agent is enabled: it holds the agent's token and runs the rotator that restarts the agent. If you are running on Modernisation Platform you can use 'local.environment_management.account_ids[\"observability-platform-production\"]'"
  default     = null
  validation {
    condition     = var.observability_platform_account_id == null || can(regex("^[0-9]{12}$", var.observability_platform_account_id))
    error_message = "Account ID must be a 12-digit number (https://docs.aws.amazon.com/accounts/latest/reference/manage-acct-identifiers.html)"
  }
}

variable "additional_policies" {
  type        = map(string)
  description = "ARNs of policies to attach to the 'grafana-cloud' role, for example to give a data source access to S3 buckets or KMS keys. The keys must be known at plan time"
  default     = {}
}

variable "pdc_agent" {
  type = object({
    enabled          = optional(bool, false)
    token_secret_arn = optional(string)
    subnet_ids       = optional(list(string))
    allowed_targets = optional(list(object({
      cidr_block = string
      port       = number
    })), [])
    desired_count = optional(number, 3)
    cpu           = optional(number, 256)
    memory        = optional(number, 512)
    # grafana/pdc-agent 0.0.69
    image              = optional(string, "docker.io/grafana/pdc-agent@sha256:32332a5d4605598d091ecaec7f977c2aecf3bdb89fb424328b3062f6c5d40561")
    extra_args         = optional(list(string), [])
    log_retention_days = optional(number, 365)
    alarm_actions      = optional(list(string), [])
    egress_cidr_blocks = optional(list(string), ["0.0.0.0/0"])
    privatelink        = optional(bool, true)
  })
  description = <<-EOT
    A Private Data Source Connect agent, so Grafana Cloud can query data sources inside the VPC. It is opt-in.

    - enabled: run the agent on ECS Fargate. Needs observability_platform_account_id, and must match the account's pdc_enabled setting in Observability Platform's Grafana Cloud tenant configuration.
    - token_secret_arn: full ARN of the agent's token secret. Defaults to the secret Observability Platform creates for this account, grafana-cloud/pdc/<account ID>.
    - subnet_ids: subnets to run the agent in. Defaults to the Modernisation Platform general private subnets.
    - allowed_targets: CIDR blocks and TCP ports of the data sources the agent may connect to.
    - desired_count: number of agent tasks, at least 2.
    - egress_cidr_blocks: CIDR blocks the agent may reach on ports 22 and 443, for Grafana Cloud and AWS APIs.
    - privatelink: connect to Grafana Cloud through its PDC PrivateLink endpoints in the agent's VPC. Set to false to connect over the internet, which needs outbound port 22.
  EOT
  default     = {}
  nullable    = false

  validation {
    condition     = var.pdc_agent.token_secret_arn == null || can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:.+$", var.pdc_agent.token_secret_arn))
    error_message = "pdc_agent.token_secret_arn must be the ARN of a Secrets Manager secret"
  }
  validation {
    condition     = var.pdc_agent.desired_count >= 2
    error_message = "pdc_agent.desired_count must be at least 2 so the agent stays connected while a task is replaced"
  }
  validation {
    condition     = var.pdc_agent.subnet_ids == null ? true : length(var.pdc_agent.subnet_ids) > 0
    error_message = "pdc_agent.subnet_ids must not be empty. Leave it unset to use the Modernisation Platform general private subnets"
  }
  validation {
    condition = alltrue([
      for target in var.pdc_agent.allowed_targets :
      can(cidrnetmask(target.cidr_block)) && target.port >= 1 && target.port <= 65535 && floor(target.port) == target.port
    ])
    error_message = "Each pdc_agent.allowed_targets entry needs an IPv4 CIDR block and a TCP port from 1 to 65535"
  }
  validation {
    condition     = alltrue([for cidr_block in var.pdc_agent.egress_cidr_blocks : can(cidrnetmask(cidr_block))])
    error_message = "pdc_agent.egress_cidr_blocks must be IPv4 CIDR blocks"
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to resources"
  default     = {}
}
