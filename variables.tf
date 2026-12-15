variable "name_prefix" {
  description = "Prefix of the IAM policy and role names. Make it unique per app within the AWS account: the role names do not contain app_name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,39}$", var.name_prefix))
    error_message = "name_prefix must be 2-40 lowercase letters, digits, or hyphens and start with a letter or digit."
  }
}

variable "app_name" {
  description = "First path segment of the parameters: /<app_name>/<environment>/<KEY>."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{0,39}$", var.app_name))
    error_message = "app_name must be 1-40 lowercase letters, digits, or hyphens and start with a letter or digit."
  }
}

variable "environments" {
  description = "Vercel environments that each get a read-only policy for /<app_name>/<environment>/* and a role: production, preview, or the slug of a Custom Environment."
  type        = set(string)
  default     = ["production", "preview"]
  nullable    = false

  validation {
    condition     = length(var.environments) > 0 && alltrue([for environment in var.environments : can(regex("^[a-z0-9][a-z0-9-]{0,15}$", environment))])
    error_message = "environments must be non-empty, and each must be 1-16 lowercase letters, digits, or hyphens and start with a letter or digit."
  }

  validation {
    condition     = !contains(var.environments, "development")
    error_message = "development is not supported: its OIDC tokens are issued to developers' machines by vercel env pull."
  }
}

variable "vercel_team_slug" {
  description = "Slug of the Vercel team. It must match the OIDC provider."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9](?:[a-z0-9-]{0,46}[a-z0-9])?$", var.vercel_team_slug))
    error_message = "vercel_team_slug must be a Vercel team slug: lowercase letters, digits, and hyphens, up to 48 characters."
  }
}

variable "vercel_project_name" {
  description = "Name of the Vercel project whose deployments assume the roles."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9._-]{0,99}$", var.vercel_project_name))
    error_message = "vercel_project_name must be a Vercel project name: lowercase letters, digits, dots, underscores, or hyphens, up to 100 characters."
  }
}

variable "oidc_provider_arn" {
  description = "ARN of the IAM OIDC provider for oidc.vercel.com/<vercel_team_slug>, for example the arn output of modules/oidc-provider."
  type        = string

  validation {
    condition     = can(regex("^arn:[^:]+:iam::[0-9]{12}:oidc-provider/oidc\\.vercel\\.com/${var.vercel_team_slug}$", var.oidc_provider_arn))
    error_message = "oidc_provider_arn must be the oidc.vercel.com/<vercel_team_slug> OIDC provider ARN."
  }
}

variable "additional_policy_arns" {
  description = "Additional IAM policy ARNs attached to the role of each environment, keyed by environment and then by a name of your choice."
  type        = map(map(string))
  default     = {}
  nullable    = false

  validation {
    condition     = alltrue([for environment in keys(var.additional_policy_arns) : contains(var.environments, environment)])
    error_message = "additional_policy_arns keys must be environments present in environments."
  }

  validation {
    condition     = alltrue([for arn in flatten([for policies in values(var.additional_policy_arns) : values(policies)]) : can(regex("^arn:[^:]+:iam::(?:[0-9]{12}|aws):policy/.+$", arn))])
    error_message = "additional_policy_arns values must be IAM policy ARNs."
  }
}

variable "tags" {
  description = "Tags applied to the IAM policies and roles."
  type        = map(string)
  default     = {}
  nullable    = false
}
