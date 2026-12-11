variable "vercel_team_slug" {
  description = "Slug of the Vercel team whose OIDC tokens this AWS account trusts (issuer https://oidc.vercel.com/<slug>)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9](?:[a-z0-9-]{0,46}[a-z0-9])?$", var.vercel_team_slug))
    error_message = "vercel_team_slug must be a Vercel team slug: lowercase letters, digits, and hyphens, up to 48 characters."
  }
}

variable "tags" {
  description = "Tags applied to the OIDC provider."
  type        = map(string)
  default     = {}
  nullable    = false
}
