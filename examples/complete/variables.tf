variable "aws_region" {
  description = "AWS region of the Parameter Store parameters."
  type        = string
  default     = "ap-northeast-1"
}

variable "name_prefix" {
  description = "Prefix of the IAM policy and role names."
  type        = string
}

variable "app_name" {
  description = "First path segment of the parameters."
  type        = string
}

variable "vercel_team_slug" {
  description = "Slug of the Vercel team."
  type        = string
}

variable "vercel_project_name" {
  description = "Name of the Vercel project."
  type        = string
}
