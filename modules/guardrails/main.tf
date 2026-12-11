terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    external = {
      source = "hashicorp/external"
    }
  }
}

data "aws_partition" "current" {}

locals {
  arn_prefix = "arn:${data.aws_partition.current.partition}:bedrock-agentcore:${var.region}:${var.account_id}"
}

# Same generator as modules/policy. aws 6.75.0 has only definition.cedar, and guardrail
# statements must go in definition.policy, so the statements leave Terraform as an
# output and scripts/post_apply/guardrail_policies.py creates them.
data "external" "cedar" {
  program = ["python3", "${path.module}/../../tools/cedar_gen.py"]
  query = {
    config = jsonencode({
      name_prefix        = var.name_prefix
      gateway_arn        = var.gateway_arn
      groups_claim       = var.groups_claim
      targets            = var.targets
      group_access       = var.group_access
      block_entity_types = var.block_entity_types
      mask_entity_types  = var.mask_entity_types
      prompt_attack      = var.prompt_attack
      content_filter     = var.content_filter
      third_party        = var.third_party
    })
  }
}

# Policy in AgentCore calls the checks with forward access session credentials of the
# gateway role (policy-guardrails-in-policies.html, policy-third-party-guardrails-setup.html).
data "aws_iam_policy_document" "gateway_guardrails" {
  statement {
    sid       = "InvokeGuardrailChecks"
    effect    = "Allow"
    actions   = ["bedrock:InvokeGuardrailChecks"]
    resources = ["*"]
  }
  dynamic "statement" {
    for_each = var.third_party.enabled ? [1] : []
    content {
      sid       = "ThirdPartyWorkloadToken"
      effect    = "Allow"
      actions   = ["bedrock-agentcore:GetWorkloadAccessToken"]
      resources = ["${local.arn_prefix}:workload-identity-directory/default", var.workload_identity_arn]
    }
  }
  dynamic "statement" {
    for_each = var.third_party.enabled ? [1] : []
    content {
      sid     = "ThirdPartyApiKey"
      effect  = "Allow"
      actions = ["bedrock-agentcore:GetResourceApiKey"]
      resources = [
        "${local.arn_prefix}:token-vault/default",
        var.third_party.api_key_provider_arn,
        "${local.arn_prefix}:workload-identity-directory/default",
        var.workload_identity_arn,
      ]
    }
  }
  dynamic "statement" {
    for_each = var.third_party.enabled ? [1] : []
    content {
      sid       = "ThirdPartyApiKeySecret"
      effect    = "Allow"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = [var.third_party.api_key_secret_arn]
    }
  }
}

resource "aws_iam_role_policy" "gateway_guardrails" {
  name   = "gateway-guardrails"
  role   = var.gateway_role_name
  policy = data.aws_iam_policy_document.gateway_guardrails.json
}
