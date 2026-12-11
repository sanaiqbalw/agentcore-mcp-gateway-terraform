data "aws_iam_policy_document" "assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
    # The portal ARN exists only after the portal, and the portal needs the role first.
    # consent-portal/* keeps the confused-deputy guard to portals in this account and Region.
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["${local.arn_prefix}:consent-portal/*"]
    }
  }
}

resource "aws_iam_role" "portal" {
  name               = local.name
  description        = "Managed consent portal: reads the gateway and credential providers, binds user consent"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

# Permissions from the consent portal execution role page (identity-consent-portal-execution-role.html).
data "aws_iam_policy_document" "portal" {
  statement {
    sid       = "ReadGateway"
    effect    = "Allow"
    actions   = ["bedrock-agentcore:GetGateway", "bedrock-agentcore:GetGatewayTarget", "bedrock-agentcore:ListGatewayTargets"]
    resources = [var.gateway_arn]
  }
  statement {
    sid     = "ReadCredentialProviders"
    effect  = "Allow"
    actions = ["bedrock-agentcore:GetOauth2CredentialProvider", "bedrock-agentcore:ListOauth2CredentialProviders"]
    resources = [
      "${local.arn_prefix}:token-vault/default/oauth2credentialprovider/*",
      "${local.arn_prefix}:token-vault/default",
    ]
  }
  # The doc grants these on "*". They accept resource-level permissions, so they are
  # scoped to this account's token vault and workload identity directory
  # (agentcore-samples 02_create_portal.py). The IAM wildcard also spans the child resources.
  statement {
    sid     = "BindConsent"
    effect  = "Allow"
    actions = ["bedrock-agentcore:CompleteResourceTokenAuth", "bedrock-agentcore:GetResourceOauth2Token", "bedrock-agentcore:GetWorkloadAccessTokenForJWT"]
    resources = [
      "${local.arn_prefix}:token-vault/*",
      "${local.arn_prefix}:workload-identity-directory/*",
    ]
  }
  statement {
    sid       = "ManagedProviderSecrets"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:${data.aws_partition.current.partition}:secretsmanager:${var.region}:${var.account_id}:secret:bedrock-agentcore-identity!default/oauth2/*"]
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceTag/aws:secretsmanager:owningService"
      values   = ["bedrock-agentcore-identity"]
    }
  }
  # EXTERNAL client secrets (the Okta portal app, a stack-created Atlassian provider)
  # are customer secrets outside the managed path above.
  statement {
    sid       = "ExternalProviderSecrets"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = var.external_secret_arns
  }
}

resource "aws_iam_role_policy" "portal" {
  name   = "consent-portal"
  role   = aws_iam_role.portal.id
  policy = data.aws_iam_policy_document.portal.json
}

# IAM is eventually consistent. A portal created 1 s after its role failed with
# "Execution role is not assumable", so the portal waits for the role and policy.
resource "time_sleep" "portal_iam" {
  create_duration = "20s"
  depends_on      = [aws_iam_role.portal, aws_iam_role_policy.portal]
}
