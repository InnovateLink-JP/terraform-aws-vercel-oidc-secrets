data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}
data "aws_region" "current" {}

locals {
  issuer_host_path     = "oidc.vercel.com/${var.vercel_team_slug}"
  parameter_arn_prefix = "arn:${data.aws_partition.current.partition}:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter"
  parameter_paths      = { for environment in var.environments : environment => "/${var.app_name}/${environment}" }

  additional_attachments = merge([
    for environment, policies in var.additional_policy_arns : {
      for name, arn in policies : "${environment}/${name}" => { environment = environment, arn = arn }
    }
  ]...)
}

data "aws_iam_policy_document" "read" {
  for_each = local.parameter_paths

  statement {
    sid = "ReadEnvironmentParameters"
    actions = [
      "ssm:GetParametersByPath",
      "ssm:GetParameters",
      "ssm:GetParameter",
    ]
    resources = [
      "${local.parameter_arn_prefix}${each.value}",
      "${local.parameter_arn_prefix}${each.value}/*",
    ]
  }

  statement {
    sid       = "DecryptViaSsmOnly"
    actions   = ["kms:Decrypt"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["ssm.${data.aws_region.current.region}.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:PARAMETER_ARN"
      values   = ["${local.parameter_arn_prefix}${each.value}/*"]
    }
  }
}

resource "aws_iam_policy" "read" {
  for_each = local.parameter_paths

  name        = "${var.name_prefix}-${var.app_name}-${each.key}-parameters-read"
  description = "Read-only access to SSM parameters under ${each.value}."
  policy      = data.aws_iam_policy_document.read[each.key].json
  tags        = var.tags
}

data "aws_iam_policy_document" "trust" {
  for_each = local.parameter_paths

  statement {
    sid     = "AssumeFromVercelEnvironment"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.issuer_host_path}:aud"
      values   = ["https://vercel.com/${var.vercel_team_slug}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.issuer_host_path}:sub"
      values   = ["owner:${var.vercel_team_slug}:project:${var.vercel_project_name}:environment:${each.key}"]
    }
  }
}

resource "aws_iam_role" "runtime" {
  for_each = local.parameter_paths

  name               = "${var.name_prefix}-vercel-${each.key}"
  description        = "Assumed by Vercel ${each.key} deployments of ${var.vercel_project_name} through OIDC."
  assume_role_policy = data.aws_iam_policy_document.trust[each.key].json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "read" {
  for_each = local.parameter_paths

  role       = aws_iam_role.runtime[each.key].name
  policy_arn = aws_iam_policy.read[each.key].arn
}

resource "aws_iam_role_policy_attachment" "additional" {
  for_each = local.additional_attachments

  role       = aws_iam_role.runtime[each.value.environment].name
  policy_arn = each.value.arn
}
