terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    time = {
      source = "hashicorp/time"
    }
  }
}

data "aws_partition" "current" {}

locals {
  name       = "${var.name_prefix}-consent-portal"
  arn_prefix = "arn:${data.aws_partition.current.partition}:bedrock-agentcore:${var.region}:${var.account_id}"
  # GetConsentPortal returns portalUrl with or without "https://" (agentcore-samples
  # 02_create_portal.py), so normalize to a bare host before building URLs.
  portal_host = trimsuffix(trimprefix(jsondecode(aws_cloudcontrolapi_resource.portal.properties).PortalUrl, "https://"), "/")
  portal_url  = "https://${local.portal_host}"
}

# Primary IdP for the portal sign-in: an Okta OIDC web app (authorization code, client secret).
resource "aws_bedrockagentcore_oauth2_credential_provider" "okta" {
  name                       = "${var.name_prefix}-okta-portal"
  credential_provider_vendor = "CustomOauth2"

  oauth2_provider_config {
    custom_oauth2_provider_config {
      client_id            = var.okta_portal_client_id
      client_secret_source = "EXTERNAL"
      client_secret_config {
        secret_id = var.okta_portal_client_secret_arn
        json_key  = var.okta_portal_client_secret_json_key
      }
      oauth_discovery {
        discovery_url = var.okta_discovery_url
      }
    }
  }
}

# aws 6.75.0 has no aws_bedrockagentcore_consent_portal (open PRs #49882, #49947).
# The CloudFormation type AWS::BedrockAgentCore::ConsentPortal is FULLY_MUTABLE, so Cloud Control manages it.
resource "aws_cloudcontrolapi_resource" "portal" {
  type_name = "AWS::BedrockAgentCore::ConsentPortal"

  # Optional keys are left out when empty: an empty Tags list or a null Audience
  # reads back as absent and would show as drift.
  desired_state = jsonencode(merge(
    {
      Name             = local.name
      Description      = "Consent portal for MCP gateway ${var.gateway_id}"
      ExecutionRoleArn = aws_iam_role.portal.arn
      IdpConfig = merge(
        {
          CredentialProviderArn = aws_bedrockagentcore_oauth2_credential_provider.okta.credential_provider_arn
          Scopes                = var.scopes
        },
        var.audience == null ? {} : { Audience = var.audience },
      )
      Sources = [{ Identifier = var.gateway_id, Type = "agentcore-gateway" }]
    },
    length(var.tags) == 0 ? {} : { Tags = [for k, v in var.tags : { Key = k, Value = v }] },
  ))

  depends_on = [time_sleep.portal_iam]
}
