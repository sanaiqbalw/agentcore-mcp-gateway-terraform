output "target_ids" {
  description = "Target name to target ID."
  value       = { for k, t in aws_bedrockagentcore_gateway_target.this : k => t.target_id }
}

output "credential_provider_arn" {
  description = "Atlassian OAuth2 credential provider that the targets use."
  value       = local.provider_arn
}

output "callback_url" {
  description = "Paste into the Atlassian app (Authorization, OAuth 2.0 (3LO), Callback URL). null when the provider is reused."
  value       = local.create_vendor ? aws_bedrockagentcore_oauth2_credential_provider.atlassian[0].callback_url : null
}
