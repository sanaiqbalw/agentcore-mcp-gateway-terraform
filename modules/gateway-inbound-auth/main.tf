terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_partition" "current" {}

locals {
  name                = "${var.name_prefix}-gateway"
  gateway_arn_pattern = "arn:${data.aws_partition.current.partition}:bedrock-agentcore:${var.region}:${var.account_id}:gateway/${local.name}-*"
}

resource "aws_bedrockagentcore_policy_engine" "this" {
  name        = "${replace(var.name_prefix, "-", "_")}_engine"
  description = "Cedar group permits and guardrails for ${local.name}"
}

resource "aws_bedrockagentcore_gateway" "this" {
  name            = local.name
  description     = "MCP gateway with Okta inbound auth"
  protocol_type   = "MCP"
  role_arn        = aws_iam_role.gateway.arn
  authorizer_type = "CUSTOM_JWT"

  authorizer_configuration {
    custom_jwt_authorizer {
      discovery_url    = var.okta_discovery_url
      allowed_audience = var.okta_allowed_audience
      allowed_clients  = var.okta_allowed_client_ids
      # The API rejects an empty list; null means scopes are not checked.
      allowed_scopes = length(var.okta_allowed_scopes) > 0 ? var.okta_allowed_scopes : null
    }
  }

  interceptor_configuration {
    interception_points = ["REQUEST", "RESPONSE"]
    # Without the headers the Lambda never gets the Authorization header (JWT).
    input_configuration {
      pass_request_headers = true
    }
    interceptor {
      lambda {
        arn = var.interceptor_function_arn
      }
    }
  }

  policy_engine_configuration {
    arn  = aws_bedrockagentcore_policy_engine.this.policy_engine_arn
    mode = var.policy_mode
  }

  protocol_configuration {
    mcp {
      supported_versions = var.mcp_supported_versions
    }
  }

  # Attaching a policy engine fails with InternalServerException when the role
  # cannot read the engine yet (policy-permissions.html).
  depends_on = [aws_iam_role_policy.gateway]
}

resource "aws_lambda_permission" "gateway" {
  statement_id   = "AllowGatewayInvoke"
  action         = "lambda:InvokeFunction"
  function_name  = var.interceptor_function_name
  principal      = "bedrock-agentcore.amazonaws.com"
  source_account = var.account_id
  source_arn     = aws_bedrockagentcore_gateway.this.gateway_arn
}
