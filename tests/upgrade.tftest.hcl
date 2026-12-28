# Upgrading from 3.x with Amazon Managed Grafana already disabled must not replace anything in Grafana Cloud's or the PDC
# agent's resources. The two runs of each pair share a state file (state_key). The first creates what 3.x had, with one mock
# AWS provider ("v3"), and the second upgrades it with another ("v4") that gives every resource it creates different IDs. A
# resource that still has 3.x's IDs afterwards was moved to its new address, and not destroyed and created again.

mock_provider "aws" {
  alias = "v3"

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/created-by-3x"
    }
  }

  mock_resource "aws_iam_role_policy_attachment" {
    defaults = {
      id = "created-by-3x"
    }
  }

  mock_resource "aws_iam_role_policy" {
    defaults = {
      id = "created-by-3x"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:111111111111:log-group:/ecs/created-by-3x"
    }
  }

  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0aaaaaaaaaaaaaaaa"
    }
  }

  mock_resource "aws_vpc_security_group_egress_rule" {
    defaults = {
      id = "sgr-0aaaaaaaaaaaaaaaa"
    }
  }

  mock_resource "aws_ecs_cluster" {
    defaults = {
      id  = "arn:aws:ecs:eu-west-2:111111111111:cluster/created-by-3x"
      arn = "arn:aws:ecs:eu-west-2:111111111111:cluster/created-by-3x"
    }
  }

  mock_resource "aws_ecs_task_definition" {
    defaults = {
      arn = "arn:aws:ecs:eu-west-2:111111111111:task-definition/created-by-3x:1"
    }
  }

  mock_resource "aws_ecs_service" {
    defaults = {
      id  = "arn:aws:ecs:eu-west-2:111111111111:service/created-by-3x/created-by-3x"
      arn = "arn:aws:ecs:eu-west-2:111111111111:service/created-by-3x/created-by-3x"
    }
  }

  mock_resource "aws_cloudwatch_metric_alarm" {
    defaults = {
      id  = "created-by-3x"
      arn = "arn:aws:cloudwatch:eu-west-2:111111111111:alarm:created-by-3x"
    }
  }
}

mock_provider "aws" {
  alias = "v4"

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_subnets" {
    defaults = {
      ids = ["subnet-0aaaaaaaaaaaaaaaa", "subnet-0bbbbbbbbbbbbbbbb", "subnet-0cccccccccccccccc"]
    }
  }

  mock_data "aws_subnet" {
    defaults = {
      vpc_id = "vpc-0123456789abcdef0"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "111111111111"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "eu-west-2"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/recreated-by-4x"
    }
  }

  mock_resource "aws_iam_role_policy_attachment" {
    defaults = {
      id = "recreated-by-4x"
    }
  }

  mock_resource "aws_iam_role_policy" {
    defaults = {
      id = "recreated-by-4x"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:eu-west-2:111111111111:log-group:/ecs/recreated-by-4x"
    }
  }

  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0bbbbbbbbbbbbbbbb"
    }
  }

  mock_resource "aws_vpc_security_group_egress_rule" {
    defaults = {
      id = "sgr-0bbbbbbbbbbbbbbbb"
    }
  }

  mock_resource "aws_ecs_cluster" {
    defaults = {
      id  = "arn:aws:ecs:eu-west-2:111111111111:cluster/recreated-by-4x"
      arn = "arn:aws:ecs:eu-west-2:111111111111:cluster/recreated-by-4x"
    }
  }

  mock_resource "aws_ecs_task_definition" {
    defaults = {
      arn = "arn:aws:ecs:eu-west-2:111111111111:task-definition/recreated-by-4x:1"
    }
  }

  mock_resource "aws_ecs_service" {
    defaults = {
      id  = "arn:aws:ecs:eu-west-2:111111111111:service/recreated-by-4x/recreated-by-4x"
      arn = "arn:aws:ecs:eu-west-2:111111111111:service/recreated-by-4x/recreated-by-4x"
    }
  }

  mock_resource "aws_cloudwatch_metric_alarm" {
    defaults = {
      id  = "recreated-by-4x"
      arn = "arn:aws:cloudwatch:eu-west-2:111111111111:alarm:recreated-by-4x"
    }
  }
}

# 3.x's root module, which called modules/grafana-cloud as module.grafana_cloud[0], upgraded to the 4.0.0 root module
run "root_3x" {
  command   = apply
  state_key = "root"
  providers = {
    aws = aws.v3
  }

  module {
    source = "./tests/fixtures/v3/root"
  }

  assert {
    condition     = output.grafana_cloud_role_arn == "arn:aws:iam::111111111111:role/created-by-3x"
    error_message = "The 3.x fixture should create the Grafana Cloud role"
  }
}

run "root_upgraded" {
  command   = apply
  state_key = "root"
  providers = {
    aws = aws.v4
  }

  variables {
    stack                             = "production"
    observability_platform_account_id = "111111111111"
    additional_policies = {
      AmazonDevOpsGuruReadOnlyAccess = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess"
    }
    pdc_agent = {
      enabled = true
    }
  }

  assert {
    condition     = output.grafana_cloud_role_arn == "arn:aws:iam::111111111111:role/created-by-3x"
    error_message = "Upgrading should keep the Grafana Cloud role, not replace it"
  }

  assert {
    condition = (
      output.grafana_cloud_pdc_agent_execution_role_arn == "arn:aws:iam::111111111111:role/created-by-3x" &&
      output.grafana_cloud_pdc_agent_restarter_role_arn == "arn:aws:iam::111111111111:role/created-by-3x" &&
      output.grafana_cloud_pdc_agent_security_group_id == "sg-0aaaaaaaaaaaaaaaa"
    )
    error_message = "Upgrading should keep the PDC agent's roles and security group, not replace them"
  }
}

# modules/grafana-cloud became modules/account, and its policy attachments gained a count
run "account_3x" {
  command   = apply
  state_key = "account"
  providers = {
    aws = aws.v3
  }

  module {
    source = "./tests/fixtures/v3/grafana-cloud"
  }

  assert {
    condition     = output.role_arn == "arn:aws:iam::111111111111:role/created-by-3x" && output.pdc_agent_security_group_id == "sg-0aaaaaaaaaaaaaaaa"
    error_message = "The 3.x fixture should create the Grafana Cloud role and the PDC agent"
  }
}

run "account_upgraded" {
  command   = apply
  state_key = "account"
  providers = {
    aws = aws.v4
  }

  module {
    source = "./modules/account"
  }

  variables {
    stack = "production"
    data_sources = {
      cloudwatch = true
      xray       = true
      prometheus = true
      athena     = false
    }
    observability_platform_account_id = "111111111111"
    additional_policies = {
      AmazonDevOpsGuruReadOnlyAccess = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess"
    }
    pdc_agent = {
      enabled            = true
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
    tags = {}
  }

  assert {
    condition = (
      aws_iam_role.this.arn == "arn:aws:iam::111111111111:role/created-by-3x" &&
      aws_iam_role_policy_attachment.cloudwatch_readonly_access[0].id == "created-by-3x" &&
      aws_iam_role_policy_attachment.amazon_prometheus_query_access[0].id == "created-by-3x" &&
      aws_iam_role_policy_attachment.xray_readonly_access[0].id == "created-by-3x" &&
      aws_iam_role_policy_attachment.additional_policies["AmazonDevOpsGuruReadOnlyAccess"].id == "created-by-3x"
    )
    error_message = "Upgrading should keep the Grafana Cloud role and each of its policy attachments, not replace them"
  }

  assert {
    condition     = length(aws_iam_role_policy.athena) == 0
    error_message = "Athena is new, so upgrading should not add its policy unless it is enabled"
  }

  assert {
    condition = (
      aws_iam_role.pdc_agent_execution[0].arn == "arn:aws:iam::111111111111:role/created-by-3x" &&
      aws_iam_role.pdc_agent_restarter[0].arn == "arn:aws:iam::111111111111:role/created-by-3x" &&
      aws_iam_role_policy_attachment.pdc_agent_execution[0].id == "created-by-3x" &&
      aws_iam_role_policy.pdc_agent_token[0].id == "created-by-3x" &&
      aws_iam_role_policy.pdc_agent_restart[0].id == "created-by-3x"
    )
    error_message = "Upgrading should keep the PDC agent's roles and their policies, not replace them"
  }

  assert {
    condition = (
      aws_cloudwatch_log_group.pdc_agent[0].arn == "arn:aws:logs:eu-west-2:111111111111:log-group:/ecs/created-by-3x" &&
      aws_security_group.pdc_agent[0].id == "sg-0aaaaaaaaaaaaaaaa" &&
      alltrue([for key in ["0.0.0.0/0-22", "0.0.0.0/0-443"] : aws_vpc_security_group_egress_rule.pdc_agent[key].id == "sgr-0aaaaaaaaaaaaaaaa"]) &&
      toset(keys(aws_vpc_security_group_egress_rule.pdc_agent)) == toset(["0.0.0.0/0-22", "0.0.0.0/0-443"])
    )
    error_message = "Upgrading should keep the PDC agent's log group, security group and its rules, not replace them"
  }

  assert {
    condition = (
      aws_ecs_cluster.pdc_agent[0].arn == "arn:aws:ecs:eu-west-2:111111111111:cluster/created-by-3x" &&
      aws_ecs_task_definition.pdc_agent[0].arn == "arn:aws:ecs:eu-west-2:111111111111:task-definition/created-by-3x:1" &&
      aws_ecs_service.pdc_agent[0].arn == "arn:aws:ecs:eu-west-2:111111111111:service/created-by-3x/created-by-3x" &&
      aws_cloudwatch_metric_alarm.pdc_agent_running_tasks[0].id == "created-by-3x"
    )
    error_message = "Upgrading should keep the PDC agent's ECS cluster, task definition and service, and its alarm, not replace them"
  }
}
