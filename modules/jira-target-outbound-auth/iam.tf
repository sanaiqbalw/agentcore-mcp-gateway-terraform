# Gateway role permissions for per-user 3LO tokens (gateway-outbound-auth.html).
# GetResourceOauth2Token is authorized against the workload identity, the token vault
# and the credential provider, so all four resources stay in the list.
data "aws_iam_policy_document" "gateway_tokens" {
  statement {
    sid    = "GetWorkloadAccessToken"
    effect = "Allow"
    # A CUSTOM_JWT gateway mints the user's workload token from the inbound JWT
    # (GetWorkloadAccessTokenForJWT); without it every 3LO call fails with 403 in the gateway log.
    actions   = ["bedrock-agentcore:GetWorkloadAccessToken", "bedrock-agentcore:GetWorkloadAccessTokenForJWT"]
    resources = ["${local.arn_prefix}:workload-identity-directory/default", var.workload_identity_arn]
  }
  statement {
    sid     = "GetResourceOauth2Token"
    effect  = "Allow"
    actions = ["bedrock-agentcore:GetResourceOauth2Token"]
    resources = [
      "${local.arn_prefix}:workload-identity-directory/default",
      var.workload_identity_arn,
      "${local.arn_prefix}:token-vault/default",
      local.provider_arn,
    ]
  }
  statement {
    sid       = "GetProviderSecret"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [local.secret_arn]
  }
}

resource "aws_iam_role_policy" "gateway_tokens" {
  name   = "gateway-tokens"
  role   = var.gateway_role_name
  policy = data.aws_iam_policy_document.gateway_tokens.json
}
