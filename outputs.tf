# scripts/post_apply/*.py and client/gw_auth.py configure read these outputs
# (terraform output -json in the repo root).

# ---------- Values for the manual steps ----------
output "gateway_url" {
  description = "Put this URL in the Claude Code MCP config."
  value       = module.gateway.gateway_url
}

output "portal_url" {
  description = "Consent portal URL. Send it to the users."
  value       = module.consent_portal.portal_url
}

output "portal_callback_url" {
  description = "Add to the Okta portal web app as a sign-in redirect URI."
  value       = module.consent_portal.portal_callback_url
}

output "callback_url" {
  description = "Created provider only (null when reused): paste into the Atlassian app (Authorization, OAuth 2.0 (3LO), Callback URL)."
  value       = module.targets.callback_url
}

# ---------- AWS (post-apply scripts) ----------
output "aws_region" {
  value = var.region
}

output "aws_profile" {
  value = var.aws_profile
}

output "aws_role_arn" {
  value = var.aws_role_arn
}

# ---------- Interceptors ----------
output "interceptor_function_arn" {
  value = module.interceptors.function_arn
}

output "interceptor_function_name" {
  value = module.interceptors.function_name
}

output "interceptor_log_group_name" {
  value = module.interceptors.log_group_name
}

output "interceptor_role_arn" {
  value = module.interceptors.role_arn
}

# ---------- Gateway ----------
output "gateway_id" {
  value = module.gateway.gateway_id
}

output "gateway_arn" {
  value = module.gateway.gateway_arn
}

output "gateway_role_name" {
  value = module.gateway.gateway_role_name
}

output "gateway_role_arn" {
  value = module.gateway.gateway_role_arn
}

output "policy_engine_id" {
  value = module.gateway.policy_engine_id
}

output "policy_engine_arn" {
  value = module.gateway.policy_engine_arn
}

output "workload_identity_arn" {
  value = module.gateway.workload_identity_arn
}

output "policy_mode" {
  value = module.gateway.policy_mode
}

output "okta_client" {
  description = "Non-secret sign-in settings of the Claude Code helper (client/gw_auth.py configure)."
  value = {
    discovery_url = var.okta_discovery_url
    client_id     = var.okta_spa_client_id
    scopes        = distinct(concat(["openid"], var.okta_allowed_scopes))
    callback_port = var.client_callback_port
  }
}

# ---------- Network ----------
output "vpc_id" {
  value = module.network.vpc_id
}

output "subnet_ids" {
  value = module.network.subnet_ids
}

output "security_group_id" {
  value = module.network.security_group_id
}

output "vpc_endpoint_id" {
  value = module.network.vpc_endpoint_id
}

output "vpc_endpoint_dns_names" {
  value = module.network.vpc_endpoint_dns_names
}

output "private_only" {
  value = module.network.private_only
}

output "waf_web_acl_arn" {
  value = module.network.waf_web_acl_arn
}

# ---------- Logging ----------
output "log_group_name" {
  value = module.logging.log_group_name
}

output "log_group_arn" {
  value = module.logging.log_group_arn
}

output "kms_key_arn" {
  value = module.logging.kms_key_arn
}

output "audit_bucket" {
  value = module.logging.audit_bucket
}

output "firehose_name" {
  value = module.logging.firehose_name
}

output "firehose_destination" {
  value = module.logging.firehose_destination
}

# ---------- Consent portal ----------
output "connect_return_url" {
  description = "default_return_url of every target."
  value       = module.consent_portal.connect_return_url
}

output "consent_portal_id" {
  value = module.consent_portal.consent_portal_id
}

output "consent_portal_arn" {
  value = module.consent_portal.consent_portal_arn
}

output "idp_credential_provider_arn" {
  value = module.consent_portal.idp_credential_provider_arn
}

output "execution_role_arn" {
  value = module.consent_portal.execution_role_arn
}

# ---------- Targets ----------
output "target_ids" {
  value = module.targets.target_ids
}

output "credential_provider_arn" {
  value = module.targets.credential_provider_arn
}

# ---------- Policy ----------
output "policy_ids" {
  value = module.policy.policy_ids
}

output "permits" {
  description = "Generated Cedar permits. Review them before ENFORCE."
  value       = module.policy.permits
}

# ---------- Guardrails (scripts/post_apply/guardrail_policies.py) ----------
output "guardrail_policies" {
  value = module.guardrails.guardrail_policies
}

output "policy_name_prefix" {
  value = module.guardrails.policy_name_prefix
}

output "third_party" {
  value = module.guardrails.third_party
}

# ---------- Rate limits (scripts/post_apply/rate_limits.py) ----------
output "rate_limits" {
  value = module.rate_limits.rate_limits
}
