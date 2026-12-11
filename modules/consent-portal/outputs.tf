output "portal_url" {
  description = "Consent portal URL (https, no trailing slash). Users open it to connect each 3LO target."
  value       = local.portal_url
}

output "portal_callback_url" {
  description = "Okta sign-in redirect URI for the portal web app."
  value       = "${local.portal_url}/callback"
}

output "connect_return_url" {
  description = "default_return_url of every AUTHORIZATION_CODE target."
  value       = "${local.portal_url}/connect/callback"
}

output "consent_portal_id" {
  description = "Consent portal ID."
  value       = jsondecode(aws_cloudcontrolapi_resource.portal.properties).ConsentPortalId
}

output "consent_portal_arn" {
  description = "Consent portal ARN."
  value       = aws_cloudcontrolapi_resource.portal.id
}

output "idp_credential_provider_arn" {
  description = "OAuth2 credential provider of the portal sign-in (Okta web app)."
  value       = aws_bedrockagentcore_oauth2_credential_provider.okta.credential_provider_arn
}

output "execution_role_arn" {
  description = "Role that the portal assumes."
  value       = aws_iam_role.portal.arn
}
