resource "aws_iam_policy" "extra" {
  name   = "extra"
  policy = jsonencode({ Version = "2012-10-17", Statement = [] })
}

module "app_secrets" {
  source = "../../.."

  name_prefix         = "example"
  app_name            = "example-app"
  vercel_team_slug    = "example-team"
  vercel_project_name = "example-project"
  oidc_provider_arn   = "arn:aws:iam::123456789012:oidc-provider/oidc.vercel.com/example-team"

  additional_policy_arns = {
    production = { extra = aws_iam_policy.extra.arn }
  }
}
