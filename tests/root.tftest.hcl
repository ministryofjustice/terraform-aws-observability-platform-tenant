# The root module's interface. The account module's resources are tested in account*.tftest.hcl, which can see inside it.

mock_provider "aws" {
  # The AWS provider validates these values, so they must look real
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111111111111:role/mock"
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
}

run "defaults" {
  command = apply

  assert {
    condition     = output.grafana_cloud_role_arn == "arn:aws:iam::111111111111:role/mock"
    error_message = "The Grafana Cloud role should be created without any variables set"
  }

  assert {
    condition = (
      output.grafana_cloud_pdc_agent_execution_role_arn == null &&
      output.grafana_cloud_pdc_agent_restarter_role_arn == null &&
      output.grafana_cloud_pdc_agent_security_group_id == null
    )
    error_message = "The PDC agent should not be created by default, and does not need observability_platform_account_id then"
  }

  assert {
    condition     = var.stack == "production"
    error_message = "The production stack should be the default"
  }

  assert {
    condition     = var.data_sources == { cloudwatch = true, xray = true, prometheus = true, athena = false }
    error_message = "CloudWatch, X-Ray and Prometheus should stay on by default so upgrading from 3.x keeps the role's access, and Athena should be off"
  }
}

run "data_sources_default_individually" {
  command = plan

  variables {
    data_sources = {
      xray = false
    }
  }

  assert {
    condition     = var.data_sources == { cloudwatch = true, xray = false, prometheus = true, athena = false }
    error_message = "A data source that isn't set should keep its default"
  }
}

run "pdc_agent_enabled" {
  command = apply

  variables {
    observability_platform_account_id = "222222222222"
    pdc_agent = {
      enabled = true
    }
  }

  assert {
    condition = (
      output.grafana_cloud_pdc_agent_execution_role_arn == "arn:aws:iam::111111111111:role/mock" &&
      output.grafana_cloud_pdc_agent_restarter_role_arn == "arn:aws:iam::111111111111:role/mock" &&
      output.grafana_cloud_pdc_agent_security_group_id != null
    )
    error_message = "The PDC agent should be created when pdc_agent.enabled is true"
  }
}

run "invalid_stack" {
  command = plan

  variables {
    stack = "staging"
  }

  expect_failures = [var.stack]
}

run "invalid_observability_platform_account_id" {
  command = plan

  variables {
    observability_platform_account_id = "1234567890"
  }

  expect_failures = [var.observability_platform_account_id]
}

run "pdc_agent_invalid_token_secret_arn" {
  command = plan

  variables {
    pdc_agent = {
      token_secret_arn = "grafana-cloud/pdc/111111111111"
    }
  }

  expect_failures = [var.pdc_agent]
}

run "pdc_agent_needs_two_tasks" {
  command = plan

  variables {
    pdc_agent = {
      desired_count = 1
    }
  }

  expect_failures = [var.pdc_agent]
}

run "pdc_agent_invalid_allowed_target" {
  command = plan

  variables {
    pdc_agent = {
      allowed_targets = [{ cidr_block = "10.0.0.0/16", port = 0 }]
    }
  }

  expect_failures = [var.pdc_agent]
}
