# Optional: GitHub Actions OIDC provider and two roles, so CI never holds
# long-lived AWS keys. Created only when var.github_repository is set.
# See docs/oidc-setup.md for the console/CLI equivalent and the reasoning.
#
#   plan role  - trusted only for pull_request events; read-only + state lock access.
#   apply role - trusted only for jobs running in the GitHub environment "dev"
#                (which has required reviewers), with permissions to manage the stack.

locals {
  oidc_enabled = var.github_repository != ""
  oidc_host    = "token.actions.githubusercontent.com"
}

resource "aws_iam_openid_connect_provider" "github" {
  count = local.oidc_enabled && var.create_oidc_provider ? 1 : 0

  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = local.oidc_enabled && !var.create_oidc_provider ? 1 : 0

  url = "https://${local.oidc_host}"
}

locals {
  oidc_provider_arn = local.oidc_enabled ? (
    var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  ) : ""
}

data "aws_iam_policy_document" "trust_plan" {
  count = local.oidc_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["repo:${var.github_repository}:pull_request"]
    }
  }
}

data "aws_iam_policy_document" "trust_apply" {
  count = local.oidc_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["repo:${var.github_repository}:environment:${var.github_apply_environment}"]
    }
  }
}

# State access shared by both roles: read/write state objects and take the lock.
data "aws_iam_policy_document" "state_access" {
  count = local.oidc_enabled ? 1 : 0

  statement {
    sid       = "StateBucketList"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.state.arn]
  }

  statement {
    sid = "StateObjects"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = ["${aws_s3_bucket.state.arn}/envs/*"]
  }

  statement {
    sid = "LockTable"
    actions = [
      "dynamodb:DescribeTable",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:DeleteItem",
    ]
    resources = [aws_dynamodb_table.lock.arn]
  }
}

resource "aws_iam_role" "github_plan" {
  count = local.oidc_enabled ? 1 : 0

  name                 = "${var.project}-github-plan"
  description          = "Assumed by GitHub Actions on pull requests to run terraform plan"
  assume_role_policy   = data.aws_iam_policy_document.trust_plan[0].json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "github_plan_readonly" {
  count = local.oidc_enabled ? 1 : 0

  role       = aws_iam_role.github_plan[0].name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "github_plan_state" {
  count = local.oidc_enabled ? 1 : 0

  name   = "terraform-state"
  role   = aws_iam_role.github_plan[0].id
  policy = data.aws_iam_policy_document.state_access[0].json
}

resource "aws_iam_role" "github_apply" {
  count = local.oidc_enabled ? 1 : 0

  name                 = "${var.project}-github-apply"
  description          = "Assumed by GitHub Actions in the protected environment to apply/destroy"
  assume_role_policy   = data.aws_iam_policy_document.trust_apply[0].json
  max_session_duration = 3600
}

# PowerUserAccess covers everything except IAM; IAM is granted separately and only
# for roles/profiles whose names start with the project prefix. Tightening this to a
# service-by-service policy is on the roadmap.
resource "aws_iam_role_policy_attachment" "github_apply_poweruser" {
  count = local.oidc_enabled ? 1 : 0

  role       = aws_iam_role.github_apply[0].name
  policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}

data "aws_iam_policy_document" "apply_iam" {
  count = local.oidc_enabled ? 1 : 0

  statement {
    sid = "ManageProjectRoles"
    actions = [
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:GetRole",
      "iam:TagRole",
      "iam:UntagRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfilesForRole",
      "iam:GetRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PassRole",
    ]
    resources = ["arn:aws:iam::${local.account_id}:role/${var.project}-*"]
  }

  statement {
    sid = "ManageProjectInstanceProfiles"
    actions = [
      "iam:CreateInstanceProfile",
      "iam:DeleteInstanceProfile",
      "iam:GetInstanceProfile",
      "iam:TagInstanceProfile",
      "iam:UntagInstanceProfile",
      "iam:AddRoleToInstanceProfile",
      "iam:RemoveRoleFromInstanceProfile",
    ]
    resources = ["arn:aws:iam::${local.account_id}:instance-profile/${var.project}-*"]
  }

  statement {
    sid       = "ServiceLinkedRoles"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values = [
        "autoscaling.amazonaws.com",
        "elasticloadbalancing.amazonaws.com",
        "rds.amazonaws.com",
      ]
    }
  }
}

resource "aws_iam_role_policy" "github_apply_iam" {
  count = local.oidc_enabled ? 1 : 0

  name   = "project-iam"
  role   = aws_iam_role.github_apply[0].id
  policy = data.aws_iam_policy_document.apply_iam[0].json
}

resource "aws_iam_role_policy" "github_apply_state" {
  count = local.oidc_enabled ? 1 : 0

  name   = "terraform-state"
  role   = aws_iam_role.github_apply[0].id
  policy = data.aws_iam_policy_document.state_access[0].json
}
