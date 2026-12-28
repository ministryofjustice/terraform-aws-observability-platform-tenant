# The grafana-cloud role is the one Observability Platform's Grafana Cloud stacks assume, so its name and trust are part of the
# module's contract, as are the policies each data source attaches.

mock_provider "aws" {
  # The AWS provider validates these values, so they must look real
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mock"
    }
  }
}

variables {
  stack = "development"
  data_sources = {
    cloudwatch = true
    xray       = true
    prometheus = true
    athena     = false
  }
  pdc_agent = {
    enabled            = false
    token_secret_arn   = null
    subnet_ids         = null
    allowed_targets    = []
    desired_count      = 3
    cpu                = 256
    memory             = 512
    image              = "docker.io/grafana/pdc-agent:latest"
    extra_args         = []
    log_retention_days = 365
    alarm_actions      = []
    egress_cidr_blocks = ["0.0.0.0/0"]
    privatelink        = true
  }
}

run "role_trusts_only_the_development_stack" {
  command = plan

  module {
    source = "./modules/account"
  }

  assert {
    condition     = aws_iam_role.this.name == "grafana-cloud" && aws_iam_role.this.path == "/"
    error_message = "Grafana Cloud assumes a role named grafana-cloud, so it must keep its name and path"
  }

  assert {
    condition = (
      toset(data.aws_iam_policy_document.assume.statement[0].actions) == toset(["sts:AssumeRole"]) &&
      one(data.aws_iam_policy_document.assume.statement[0].principals).type == "AWS" &&
      toset(one(data.aws_iam_policy_document.assume.statement[0].principals).identifiers) == toset(["arn:aws:iam::008923505280:root"]) &&
      one(data.aws_iam_policy_document.assume.statement[0].condition).test == "StringEquals" &&
      one(data.aws_iam_policy_document.assume.statement[0].condition).variable == "sts:ExternalId" &&
      toset(one(data.aws_iam_policy_document.assume.statement[0].condition).values) == toset(["1907843"])
    )
    error_message = "Only Grafana's AWS account should be able to assume the role, with the development stack's ID as the external ID"
  }
}

run "role_trusts_only_the_production_stack" {
  command = plan

  module {
    source = "./modules/account"
  }

  variables {
    stack = "production"
  }

  assert {
    condition = (
      toset(one(data.aws_iam_policy_document.assume.statement[0].principals).identifiers) == toset(["arn:aws:iam::008923505280:root"]) &&
      one(data.aws_iam_policy_document.assume.statement[0].condition).variable == "sts:ExternalId" &&
      toset(one(data.aws_iam_policy_document.assume.statement[0].condition).values) == toset(["1907875"])
    )
    error_message = "Only Grafana's AWS account should be able to assume the role, with the production stack's ID as the external ID"
  }
}

run "default_data_sources_keep_the_3x_access" {
  command = plan

  module {
    source = "./modules/account"
  }

  assert {
    condition = (
      aws_iam_role_policy_attachment.cloudwatch_readonly_access[0].role == "grafana-cloud" &&
      aws_iam_role_policy_attachment.cloudwatch_readonly_access[0].policy_arn == "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess" &&
      aws_iam_role_policy_attachment.amazon_prometheus_query_access[0].role == "grafana-cloud" &&
      aws_iam_role_policy_attachment.amazon_prometheus_query_access[0].policy_arn == "arn:aws:iam::aws:policy/AmazonPrometheusQueryAccess" &&
      aws_iam_role_policy_attachment.xray_readonly_access[0].role == "grafana-cloud" &&
      aws_iam_role_policy_attachment.xray_readonly_access[0].policy_arn == "arn:aws:iam::aws:policy/AWSXrayReadOnlyAccess"
    )
    error_message = "CloudWatch, Prometheus and X-Ray should attach the policies the role has always had"
  }

  assert {
    condition     = length(aws_iam_role_policy.athena) == 0 && length(data.aws_iam_policy_document.athena) == 0
    error_message = "Athena is new in 4.0.0 and should not add anything unless it is enabled"
  }
}

run "only_cloudwatch" {
  command = plan

  module {
    source = "./modules/account"
  }

  variables {
    data_sources = {
      cloudwatch = true
      xray       = false
      prometheus = false
      athena     = false
    }
  }

  assert {
    condition = (
      length(aws_iam_role_policy_attachment.cloudwatch_readonly_access) == 1 &&
      length(aws_iam_role_policy_attachment.amazon_prometheus_query_access) == 0 &&
      length(aws_iam_role_policy_attachment.xray_readonly_access) == 0 &&
      length(aws_iam_role_policy.athena) == 0
    )
    error_message = "Each data source should only attach its own policy"
  }
}

run "no_data_sources" {
  command = plan

  module {
    source = "./modules/account"
  }

  variables {
    data_sources = {
      cloudwatch = false
      xray       = false
      prometheus = false
      athena     = false
    }
  }

  assert {
    condition = (
      aws_iam_role.this.name == "grafana-cloud" &&
      length(aws_iam_role_policy_attachment.cloudwatch_readonly_access) == 0 &&
      length(aws_iam_role_policy_attachment.amazon_prometheus_query_access) == 0 &&
      length(aws_iam_role_policy_attachment.xray_readonly_access) == 0 &&
      length(aws_iam_role_policy.athena) == 0
    )
    error_message = "With every data source disabled the role should have no permissions of its own, only the additional policies"
  }
}

run "only_athena" {
  command = plan

  module {
    source = "./modules/account"
  }

  variables {
    data_sources = {
      cloudwatch = false
      xray       = false
      prometheus = false
      athena     = true
    }
  }

  assert {
    condition = (
      length(aws_iam_role_policy_attachment.cloudwatch_readonly_access) == 0 &&
      length(aws_iam_role_policy_attachment.amazon_prometheus_query_access) == 0 &&
      length(aws_iam_role_policy_attachment.xray_readonly_access) == 0 &&
      aws_iam_role_policy.athena[0].name == "athena"
    )
    error_message = "Athena should add its own inline policy, and none of the other data sources' policies"
  }

  assert {
    condition     = [for statement in data.aws_iam_policy_document.athena[0].statement : statement.sid] == ["ListCatalogsAndWorkGroups", "ReadCatalogs", "QueryTaggedWorkGroups", "ReadGlueCatalog"]
    error_message = "The Athena policy should list catalogs and workgroups, read the catalogs, query workgroups and read the Glue catalog"
  }

  assert {
    condition = alltrue([
      for statement in data.aws_iam_policy_document.athena[0].statement :
      alltrue([for action in statement.actions : startswith(action, "athena:") || startswith(action, "glue:")])
    ])
    error_message = "The Athena policy should have no S3 or KMS access, because teams grant the role the buckets and keys they use with additional_policies"
  }

  assert {
    condition = alltrue([
      for statement in data.aws_iam_policy_document.athena[0].statement :
      alltrue([
        for action in statement.actions :
        startswith(action, "athena:Get") || startswith(action, "athena:List") || startswith(action, "glue:Get") || startswith(action, "glue:BatchGet") ||
        contains(["athena:StartQueryExecution", "athena:StopQueryExecution"], action)
      ])
    ])
    error_message = "The Athena policy should only read the catalogs, and start and stop queries"
  }

  assert {
    condition = alltrue([
      for statement in data.aws_iam_policy_document.athena[0].statement :
      contains(statement.actions, "athena:StartQueryExecution") == (statement.sid == "QueryTaggedWorkGroups")
    ])
    error_message = "Only the statement limited to tagged workgroups should be able to start queries"
  }

  assert {
    condition = (
      toset(data.aws_iam_policy_document.athena[0].statement[2].resources) == toset(["arn:aws:athena:*:*:workgroup/*"]) &&
      one(data.aws_iam_policy_document.athena[0].statement[2].condition).test == "Null" &&
      one(data.aws_iam_policy_document.athena[0].statement[2].condition).variable == "aws:ResourceTag/GrafanaDataSource" &&
      toset(one(data.aws_iam_policy_document.athena[0].statement[2].condition).values) == toset(["false"])
    )
    error_message = "Queries should only run in workgroups tagged GrafanaDataSource"
  }

  assert {
    condition = alltrue([
      for statement in data.aws_iam_policy_document.athena[0].statement :
      contains(statement.resources, "*") == (statement.sid == "ListCatalogsAndWorkGroups")
    ])
    error_message = "Only the two list actions that can't be limited to a resource should be allowed on every resource"
  }

  assert {
    condition = (
      toset(data.aws_iam_policy_document.athena[0].statement[0].actions) == toset(["athena:ListDataCatalogs", "athena:ListWorkGroups"]) &&
      toset(data.aws_iam_policy_document.athena[0].statement[1].resources) == toset(["arn:aws:athena:*:111111111111:datacatalog/*"])
    )
    error_message = "Reading the data catalogs should be limited to this account's"
  }

  assert {
    condition = alltrue([
      for arn in data.aws_iam_policy_document.athena[0].statement[3].resources : startswith(arn, "arn:aws:glue:*:111111111111:")
    ])
    error_message = "The Glue catalog should be limited to this account's"
  }
}

run "additional_policies" {
  command = plan

  module {
    source = "./modules/account"
  }

  variables {
    additional_policies = {
      AmazonDevOpsGuruReadOnlyAccess = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess"
      AthenaResultsBucket            = "arn:aws:iam::111111111111:policy/athena-results-bucket"
    }
  }

  assert {
    condition = (
      toset(keys(aws_iam_role_policy_attachment.additional_policies)) == toset(["AmazonDevOpsGuruReadOnlyAccess", "AthenaResultsBucket"]) &&
      aws_iam_role_policy_attachment.additional_policies["AthenaResultsBucket"].role == "grafana-cloud" &&
      aws_iam_role_policy_attachment.additional_policies["AthenaResultsBucket"].policy_arn == "arn:aws:iam::111111111111:policy/athena-results-bucket"
    )
    error_message = "Each additional policy should be attached to the Grafana Cloud role, under its key"
  }
}
