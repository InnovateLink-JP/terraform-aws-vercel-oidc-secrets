output "role_arns" {
  description = "Set each as AWS_ROLE_ARN in the matching Vercel environment."
  value       = module.app_secrets.role_arns
}

output "parameter_path_prefixes" {
  description = "Set each as RUNTIME_ENV_PARAMETER_PATH in the matching Vercel environment."
  value       = module.app_secrets.parameter_path_prefixes
}
