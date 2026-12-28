data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.grafana_cloud_aws_account_id}:root"]
    }
    # Grafana Assume Role's shared external ID is the stack ID, so only our stack can assume the role.
    # Data sources with a unique per-data-source external ID can't assume it.
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [local.stack.id]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "grafana-cloud"
  path               = "/"
  assume_role_policy = data.aws_iam_policy_document.assume.json

  tags = var.tags
}

# Each data source adds the access Grafana Cloud needs to read it. See var.data_sources.
resource "aws_iam_role_policy_attachment" "cloudwatch_readonly_access" {
  count = var.data_sources.cloudwatch ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess"
}

resource "aws_iam_role_policy_attachment" "amazon_prometheus_query_access" {
  count = var.data_sources.prometheus ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonPrometheusQueryAccess"
}

resource "aws_iam_role_policy_attachment" "xray_readonly_access" {
  count = var.data_sources.xray ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AWSXrayReadOnlyAccess"
}

# Based on AWS's AmazonGrafanaAthenaAccess managed policy, which also lets the role create and write buckets named
# grafana-athena-query-results-*. This policy has no S3 access at all: teams grant the role their data and query result
# buckets, and any KMS keys, through additional_policies. Queries only run in workgroups tagged GrafanaDataSource, and
# the data catalogs and Glue are limited to this account's.
data "aws_iam_policy_document" "athena" {
  count = var.data_sources.athena ? 1 : 0

  # Neither action supports resource-level permissions, so "*" is the only resource they can be allowed on
  statement {
    sid       = "ListCatalogsAndWorkGroups"
    actions   = ["athena:ListDataCatalogs", "athena:ListWorkGroups"]
    resources = ["*"]
  }

  statement {
    sid = "ReadCatalogs"
    actions = [
      "athena:GetDatabase",
      "athena:GetDataCatalog",
      "athena:GetTableMetadata",
      "athena:ListDatabases",
      "athena:ListTableMetadata",
    ]
    resources = ["arn:aws:athena:*:${data.aws_caller_identity.current[0].account_id}:datacatalog/*"]
  }

  statement {
    sid = "QueryTaggedWorkGroups"
    actions = [
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetWorkGroup",
      "athena:StartQueryExecution",
      "athena:StopQueryExecution",
    ]
    resources = ["arn:aws:athena:*:*:workgroup/*"]
    condition {
      test     = "Null"
      variable = "aws:ResourceTag/GrafanaDataSource"
      values   = ["false"]
    }
  }

  statement {
    sid = "ReadGlueCatalog"
    actions = [
      "glue:BatchGetPartition",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetTable",
      "glue:GetTables",
    ]
    resources = [
      "arn:aws:glue:*:${data.aws_caller_identity.current[0].account_id}:catalog",
      "arn:aws:glue:*:${data.aws_caller_identity.current[0].account_id}:database/*",
      "arn:aws:glue:*:${data.aws_caller_identity.current[0].account_id}:table/*/*",
    ]
  }
}

resource "aws_iam_role_policy" "athena" {
  count = var.data_sources.athena ? 1 : 0

  name   = "athena"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.athena[0].json
}

resource "aws_iam_role_policy_attachment" "additional_policies" {
  for_each = var.additional_policies

  role       = aws_iam_role.this.name
  policy_arn = each.value
}
