# What 3.x's modules/grafana-cloud had in Terraform state when Amazon Managed Grafana was disabled and the PDC agent was
# enabled: the same resource addresses, with only the arguments they need. tests/upgrade.tftest.hcl creates these with a
# mock provider, then upgrades to 4.0.0 to check that its moved blocks keep every resource instead of replacing it.

terraform {
  required_version = ">= 1.3"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "grafana-cloud"
  path               = "/"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [] })
}

resource "aws_iam_role_policy_attachment" "cloudwatch_readonly_access" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchReadOnlyAccess"
}

resource "aws_iam_role_policy_attachment" "amazon_prometheus_query_access" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonPrometheusQueryAccess"
}

resource "aws_iam_role_policy_attachment" "xray_readonly_access" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AWSXrayReadOnlyAccess"
}

resource "aws_iam_role_policy_attachment" "additional_policies" {
  for_each = { AmazonDevOpsGuruReadOnlyAccess = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess" }

  role       = aws_iam_role.this.name
  policy_arn = each.value
}

resource "aws_iam_role" "pdc_agent_execution" {
  count = 1

  name               = "grafana-pdc-agent-execution"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [] })
}

resource "aws_iam_role_policy_attachment" "pdc_agent_execution" {
  count = 1

  role       = aws_iam_role.pdc_agent_execution[0].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "pdc_agent_token" {
  count = 1

  name   = "read-pdc-token"
  role   = aws_iam_role.pdc_agent_execution[0].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [] })
}

resource "aws_iam_role" "pdc_agent_restarter" {
  count = 1

  name               = "grafana-pdc-agent-restarter"
  path               = "/"
  assume_role_policy = jsonencode({ Version = "2012-10-17", Statement = [] })
}

resource "aws_iam_role_policy" "pdc_agent_restart" {
  count = 1

  name   = "restart-pdc-agent"
  role   = aws_iam_role.pdc_agent_restarter[0].name
  policy = jsonencode({ Version = "2012-10-17", Statement = [] })
}

resource "aws_cloudwatch_log_group" "pdc_agent" {
  count = 1

  name = "/ecs/grafana-pdc-agent"
}

resource "aws_security_group" "pdc_agent" {
  count = 1

  name   = "grafana-pdc-agent"
  vpc_id = "vpc-0123456789abcdef0"
}

resource "aws_vpc_security_group_egress_rule" "pdc_agent" {
  for_each = { "0.0.0.0/0-22" = 22, "0.0.0.0/0-443" = 443 }

  security_group_id = aws_security_group.pdc_agent[0].id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = each.value
  to_port           = each.value
  ip_protocol       = "tcp"
}

resource "aws_ecs_cluster" "pdc_agent" {
  count = 1

  name = "grafana-pdc-agent"
}

resource "aws_ecs_task_definition" "pdc_agent" {
  count = 1

  family                = "grafana-pdc-agent"
  container_definitions = jsonencode([{ name = "grafana-pdc-agent", image = "grafana/pdc-agent" }])
}

resource "aws_ecs_service" "pdc_agent" {
  count = 1

  name            = "grafana-pdc-agent"
  cluster         = aws_ecs_cluster.pdc_agent[0].id
  task_definition = aws_ecs_task_definition.pdc_agent[0].arn
}

resource "aws_cloudwatch_metric_alarm" "pdc_agent_running_tasks" {
  count = 1

  alarm_name          = "grafana-pdc-agent-running-tasks"
  namespace           = "ECS/ContainerInsights"
  metric_name         = "RunningTaskCount"
  statistic           = "Minimum"
  period              = 60
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 5
  threshold           = 3
}

output "role_arn" {
  value = aws_iam_role.this.arn
}

output "pdc_agent_execution_role_arn" {
  value = one(aws_iam_role.pdc_agent_execution[*].arn)
}

output "pdc_agent_restarter_role_arn" {
  value = one(aws_iam_role.pdc_agent_restarter[*].arn)
}

output "pdc_agent_security_group_id" {
  value = one(aws_security_group.pdc_agent[*].id)
}
