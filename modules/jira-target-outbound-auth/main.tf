terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_partition" "current" {}

locals {
  arn_prefix    = "arn:${data.aws_partition.current.partition}:bedrock-agentcore:${var.region}:${var.account_id}"
  create_vendor = var.atlassian_credential_provider_arn == null
  provider_arn  = local.create_vendor ? aws_bedrockagentcore_oauth2_credential_provider.atlassian[0].credential_provider_arn : var.atlassian_credential_provider_arn
  secret_arn    = local.create_vendor ? var.atlassian_client_secret_arn : var.atlassian_credential_provider_secret_arn

  # Tools the target exposes: OpenAPI operationIds, or the names in the MCP tool schema.
  # The Cedar actions are <target>___<tool>, so a tool name that the target does not
  # expose would give a permit that never matches.
  exposed_tools = {
    for k, t in var.targets : k => (
      t.type == "open_api"
      ? compact(flatten([for p in values(jsondecode(file(t.openapi_schema_file)).paths) : [for op in values(p) : try(op.operationId, null)]]))
      : try(jsondecode(file(t.mcp_tool_schema_file)).tools[*].name, jsondecode(file(t.mcp_tool_schema_file))[*].name)
    )
  }
}

# Created only when no provider is reused. The client secret stays in the customer's
# Secrets Manager secret (EXTERNAL), so no secret value passes through Terraform.
resource "aws_bedrockagentcore_oauth2_credential_provider" "atlassian" {
  count                      = local.create_vendor ? 1 : 0
  name                       = "${var.name_prefix}-atlassian"
  credential_provider_vendor = "AtlassianOauth2"
  oauth2_provider_config {
    atlassian_oauth2_provider_config {
      client_id            = var.atlassian_client_id
      client_secret_source = "EXTERNAL"
      client_secret_config {
        secret_id = var.atlassian_client_secret_arn
        json_key  = var.atlassian_client_secret_json_key
      }
    }
  }
}

resource "aws_bedrockagentcore_gateway_target" "this" {
  for_each           = var.targets
  name               = each.key
  gateway_identifier = var.gateway_id

  credential_provider_configuration {
    oauth {
      provider_arn       = local.provider_arn
      grant_type         = "AUTHORIZATION_CODE"
      scopes             = each.value.oauth_scopes
      custom_parameters  = length(each.value.oauth_custom_parameters) > 0 ? each.value.oauth_custom_parameters : null
      default_return_url = var.connect_return_url
    }
  }

  target_configuration {
    mcp {
      dynamic "open_api_schema" {
        for_each = each.value.type == "open_api" ? [each.value] : []
        content {
          inline_payload {
            payload = jsonencode(merge(
              jsondecode(file(open_api_schema.value.openapi_schema_file)),
              { servers = [{ url = open_api_schema.value.server_url }] },
            ))
          }
        }
      }
      dynamic "mcp_server" {
        for_each = each.value.type == "mcp_server" ? [each.value] : []
        content {
          endpoint = mcp_server.value.endpoint
          mcp_tool_schema {
            inline_payload {
              payload = file(mcp_server.value.mcp_tool_schema_file)
            }
          }
        }
      }
    }
  }

  lifecycle {
    precondition {
      condition     = length(setsubtract(each.value.tools, local.exposed_tools[each.key])) == 0
      error_message = "targets.${each.key}.tools has names that the schema file does not define: ${join(", ", setsubtract(each.value.tools, local.exposed_tools[each.key]))}."
    }
  }

  # The gateway needs the token permissions before the first tools/call.
  depends_on = [aws_iam_role_policy.gateway_tokens]
}
