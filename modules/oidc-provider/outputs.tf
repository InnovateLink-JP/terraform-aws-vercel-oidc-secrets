output "arn" {
  description = "ARN of the Vercel OIDC provider. Pass it to the root module as oidc_provider_arn."
  value       = aws_iam_openid_connect_provider.vercel.arn
}
