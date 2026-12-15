module "oidc_provider" {
  source = "../../modules/oidc-provider"

  vercel_team_slug = var.vercel_team_slug
}

module "app_secrets" {
  source = "../.."

  name_prefix         = var.name_prefix
  app_name            = var.app_name
  vercel_team_slug    = var.vercel_team_slug
  vercel_project_name = var.vercel_project_name
  oidc_provider_arn   = module.oidc_provider.arn
}
