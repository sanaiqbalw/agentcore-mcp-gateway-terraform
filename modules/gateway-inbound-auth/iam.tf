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
    # The gateway ID is <name>-<10 characters>; it exists only after the role.
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [local.gateway_arn_pattern]
    }
  }
}

resource "aws_iam_role" "gateway" {
  name               = local.name
  description        = "MCP gateway execution role: policy engine, interceptor, target tokens"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

# Without the three policy actions, all tool calls are denied (policy-permissions.html).
data "aws_iam_policy_document" "gateway" {
  statement {
    sid       = "ReadPolicyEngine"
    effect    = "Allow"
    actions   = ["bedrock-agentcore:GetPolicyEngine"]
    resources = [aws_bedrockagentcore_policy_engine.this.policy_engine_arn]
  }
  statement {
    sid       = "AuthorizeWithPolicyEngine"
    effect    = "Allow"
    actions   = ["bedrock-agentcore:AuthorizeAction", "bedrock-agentcore:PartiallyAuthorizeActions"]
    resources = [aws_bedrockagentcore_policy_engine.this.policy_engine_arn, local.gateway_arn_pattern]
  }
  statement {
    sid       = "InvokeInterceptor"
    effect    = "Allow"
    actions   = ["lambda:InvokeFunction"]
    resources = [var.interceptor_function_arn]
  }
}

resource "aws_iam_role_policy" "gateway" {
  name   = "gateway"
  role   = aws_iam_role.gateway.id
  policy = data.aws_iam_policy_document.gateway.json
}
