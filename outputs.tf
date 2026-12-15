output "role_arns" {
  description = "IAM role ARN per environment. Set each as AWS_ROLE_ARN in the matching Vercel environment."
  value       = { for environment, role in aws_iam_role.runtime : environment => role.arn }
}

output "policy_arns" {
  description = "Read-only parameter policy ARN per environment."
  value       = { for environment, policy in aws_iam_policy.read : environment => policy.arn }
}

output "parameter_path_prefixes" {
  description = "SSM parameter path prefix per environment. Put parameters as <prefix>/<KEY> and set the prefix as RUNTIME_ENV_PARAMETER_PATH."
  value       = local.parameter_paths
}
