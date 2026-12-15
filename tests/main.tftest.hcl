mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "ap-northeast-1"
    }
  }
}

variables {
  name_prefix         = "example"
  app_name            = "example-app"
  vercel_team_slug    = "example-team"
  vercel_project_name = "example-project"
  oidc_provider_arn   = "arn:aws:iam::123456789012:oidc-provider/oidc.vercel.com/example-team"
}

run "creates_a_policy_and_a_role_per_environment" {
  command = plan

  assert {
    condition     = toset(keys(aws_iam_role.runtime)) == toset(["production", "preview"])
    error_message = "One role per environment is expected."
  }

  assert {
    condition     = aws_iam_role.runtime["preview"].name == "example-vercel-preview"
    error_message = "Role name must be <name_prefix>-vercel-<environment>."
  }

  assert {
    condition     = aws_iam_policy.read["preview"].name == "example-example-app-preview-parameters-read"
    error_message = "Policy name must be <name_prefix>-<app_name>-<environment>-parameters-read."
  }

  assert {
    condition     = output.parameter_path_prefixes == { production = "/example-app/production", preview = "/example-app/preview" }
    error_message = "Parameter paths must be /<app_name>/<environment>."
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.additional) == 0
    error_message = "No additional policy is attached by default."
  }
}

run "trust_policy_matches_exactly_one_project_environment" {
  command = plan

  assert {
    condition     = data.aws_iam_policy_document.trust["preview"].statement[0].actions == toset(["sts:AssumeRoleWithWebIdentity"])
    error_message = "Only sts:AssumeRoleWithWebIdentity may be allowed."
  }

  assert {
    condition     = one(data.aws_iam_policy_document.trust["preview"].statement[0].principals).identifiers == toset([var.oidc_provider_arn])
    error_message = "Only the Vercel OIDC provider may be trusted."
  }

  assert {
    condition = toset([for condition in data.aws_iam_policy_document.trust["preview"].statement[0].condition : "${condition.test} ${condition.variable} ${join(",", condition.values)}"]) == toset([
      "StringEquals oidc.vercel.com/example-team:aud https://vercel.com/example-team",
      "StringEquals oidc.vercel.com/example-team:sub owner:example-team:project:example-project:environment:preview",
    ])
    error_message = "aud and sub must match one project environment with StringEquals."
  }
}

run "read_policy_is_limited_to_its_environment" {
  command = plan

  assert {
    condition     = data.aws_iam_policy_document.read["preview"].statement[0].actions == toset(["ssm:GetParametersByPath", "ssm:GetParameters", "ssm:GetParameter"])
    error_message = "Only read actions of SSM may be allowed."
  }

  assert {
    condition = data.aws_iam_policy_document.read["preview"].statement[0].resources == toset([
      "arn:aws:ssm:ap-northeast-1:123456789012:parameter/example-app/preview",
      "arn:aws:ssm:ap-northeast-1:123456789012:parameter/example-app/preview/*",
    ])
    error_message = "Read access must be limited to the path of the environment."
  }

  assert {
    condition     = data.aws_iam_policy_document.read["preview"].statement[1].actions == toset(["kms:Decrypt"])
    error_message = "Only kms:Decrypt may be allowed for KMS."
  }

  assert {
    condition = toset([for condition in data.aws_iam_policy_document.read["preview"].statement[1].condition : "${condition.test} ${condition.variable} ${join(",", condition.values)}"]) == toset([
      "StringEquals kms:ViaService ssm.ap-northeast-1.amazonaws.com",
      "StringLike kms:EncryptionContext:PARAMETER_ARN arn:aws:ssm:ap-northeast-1:123456789012:parameter/example-app/preview/*",
    ])
    error_message = "kms:Decrypt must be limited to SSM and the parameters of the environment."
  }
}

run "creates_only_the_listed_environments" {
  command = plan

  variables {
    environments = ["production"]
  }

  assert {
    condition     = keys(aws_iam_role.runtime) == ["production"] && keys(aws_iam_policy.read) == ["production"]
    error_message = "Only the production role and policy are expected."
  }
}

run "attaches_additional_policies_to_their_environment" {
  command = plan

  variables {
    additional_policy_arns = {
      production = {
        read_only = "arn:aws:iam::aws:policy/ReadOnlyAccess"
        extra     = "arn:aws:iam::123456789012:policy/extra"
      }
    }
  }

  assert {
    condition     = toset(keys(aws_iam_role_policy_attachment.additional)) == toset(["production/read_only", "production/extra"])
    error_message = "Each additional policy must be attached once."
  }

  assert {
    condition     = alltrue([for attachment in aws_iam_role_policy_attachment.additional : attachment.role == "example-vercel-production"])
    error_message = "Additional policies must be attached to the production role only."
  }
}

run "accepts_policy_arns_known_only_after_apply" {
  command = plan

  module {
    source = "./tests/fixtures/unknown-policy-arn"
  }
}

run "rejects_additional_policies_for_an_unlisted_environment" {
  command = plan

  variables {
    environments           = ["production"]
    additional_policy_arns = { preview = { extra = "arn:aws:iam::123456789012:policy/extra" } }
  }

  expect_failures = [var.additional_policy_arns]
}

run "rejects_an_oidc_provider_of_another_team" {
  command = plan

  variables {
    oidc_provider_arn = "arn:aws:iam::123456789012:oidc-provider/oidc.vercel.com/other-team"
  }

  expect_failures = [var.oidc_provider_arn]
}

run "accepts_a_custom_environment_slug" {
  command = plan

  variables {
    environments = ["production", "staging-eu"]
  }

  assert {
    condition     = aws_iam_role.runtime["staging-eu"].name == "example-vercel-staging-eu" && output.parameter_path_prefixes["staging-eu"] == "/example-app/staging-eu"
    error_message = "A custom environment slug must be usable as an environment."
  }

  assert {
    condition     = contains([for condition in data.aws_iam_policy_document.trust["staging-eu"].statement[0].condition : "${condition.variable} ${join(",", condition.values)}"], "oidc.vercel.com/example-team:sub owner:example-team:project:example-project:environment:staging-eu")
    error_message = "sub must contain the custom environment slug."
  }
}

run "rejects_development" {
  command = plan

  variables {
    environments = ["development"]
  }

  expect_failures = [var.environments]
}

run "rejects_an_environment_that_is_not_a_slug" {
  command = plan

  variables {
    environments = ["Staging"]
  }

  expect_failures = [var.environments]
}

run "rejects_an_environment_longer_than_16_characters" {
  command = plan

  variables {
    environments = ["staging-123456789"]
  }

  expect_failures = [var.environments]
}

run "oidc_provider_uses_the_team_issuer_and_its_default_audience" {
  command = plan

  module {
    source = "./modules/oidc-provider"
  }

  variables {
    vercel_team_slug = "example-team"
  }

  assert {
    condition     = aws_iam_openid_connect_provider.vercel.url == "https://oidc.vercel.com/example-team"
    error_message = "The issuer must be the Vercel team issuer."
  }

  assert {
    condition     = aws_iam_openid_connect_provider.vercel.client_id_list == toset(["https://vercel.com/example-team"])
    error_message = "The audience must be the Vercel default audience."
  }
}
