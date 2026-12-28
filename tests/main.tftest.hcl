/* Based on https://docs.localstack.cloud/user-guide/integrations/terraform/#final-configuration */
provider "aws" {
  region     = "us-east-1"
  access_key = "mock_access_key"
  secret_key = "mock_secret_key"

  s3_use_path_style           = true
  skip_credentials_validation = true
  skip_metadata_api_check     = true
  skip_requesting_account_id  = true

  endpoints {
    iam = "http://127.0.0.1:4566"
    sts = "http://127.0.0.1:4566"
  }
}

variables {
  observability_platform_account_id = "111111111111"
}

run "main" {
  command = apply
}

# LocalStack's IAM checks the policy documents it is given, which the mock providers in the other tests can't
run "all_data_sources" {
  command = apply

  variables {
    data_sources = {
      athena = true
    }
  }
}

run "invalid_account_id" {
  command = plan

  variables {
    observability_platform_account_id = "1234567890"
  }

  expect_failures = [var.observability_platform_account_id]
}

run "additional_policies" {
  command = plan

  variables {
    additional_policies = {
      AmazonDevOpsGuruReadOnlyAccess = "arn:aws:iam::aws:policy/AmazonDevOpsGuruReadOnlyAccess"
    }
  }
}
