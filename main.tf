module "interceptors" {
  source = "./modules/interceptors"

  name_prefix        = var.name_prefix
  account_id         = var.account_id
  dlp_rule_file      = "${local.repo_root}/${var.dlp_rule_file}"
  timeout_seconds    = var.interceptor_timeout_seconds
  log_retention_days = var.log_retention_days
}

module "gateway" {
  source = "./modules/gateway-inbound-auth"

  name_prefix               = var.name_prefix
  account_id                = var.account_id
  region                    = var.region
  mcp_supported_versions    = var.mcp_supported_versions
  okta_discovery_url        = var.okta_discovery_url
  okta_allowed_audience     = var.okta_allowed_audience
  okta_allowed_client_ids   = var.okta_allowed_client_ids
  okta_allowed_scopes       = var.okta_allowed_scopes
  policy_mode               = var.policy_mode
  interceptor_function_arn  = module.interceptors.function_arn
  interceptor_function_name = module.interceptors.function_name
}

# The module creates nothing unless enable_private_access or enable_waf is set.
module "network" {
  source = "./modules/network"

  name_prefix           = var.name_prefix
  region                = var.region
  gateway_arn           = module.gateway.gateway_arn
  enable_private_access = var.enable_private_access
  enforce_private_only  = var.enforce_private_only
  vpc_cidr              = var.vpc_cidr
  waf_web_acl_arn       = var.enable_waf ? var.waf_web_acl_arn : null
}

module "logging" {
  source = "./modules/logging"

  name_prefix        = var.name_prefix
  account_id         = var.account_id
  region             = var.region
  gateway_arn        = module.gateway.gateway_arn
  log_retention_days = var.log_retention_days
  # The guardrail entity types add their managed identifiers, so the logs mask what Policy masks.
  log_data_identifiers = distinct(concat(var.log_data_identifiers, flatten([for e in local.guarded_entity_types : lookup(local.log_identifiers_for_entity, e, [])])))
  # Same rule file as the interceptor, so the logs mask what the interceptor masks. Entity types
  # with no managed identifier use their log_entity_patterns regex.
  dlp_rules = concat(
    [for r in jsondecode(file("${local.repo_root}/${var.dlp_rule_file}")).rules : { name = r.name, pattern = r.pattern }],
    [for e, p in var.log_entity_patterns : { name = "GUARDRAIL_${e}", pattern = p }],
  )
  audit_export_s3             = var.audit_export_s3
  splunk_hec_endpoint         = var.splunk_hec_endpoint
  splunk_hec_token_secret_arn = var.splunk_hec_token_secret_arn
  manage_transaction_search   = var.manage_transaction_search
}

module "consent_portal" {
  source = "./modules/consent-portal"

  name_prefix                        = var.name_prefix
  account_id                         = var.account_id
  region                             = var.region
  gateway_id                         = module.gateway.gateway_id
  gateway_arn                        = module.gateway.gateway_arn
  okta_discovery_url                 = var.okta_discovery_url
  okta_portal_client_id              = var.okta_portal_client_id
  okta_portal_client_secret_arn      = var.okta_portal_client_secret_arn
  okta_portal_client_secret_json_key = var.okta_portal_client_secret_json_key
  scopes                             = distinct(concat(["openid"], var.okta_allowed_scopes))
  # CreateConsentPortal checks the audience against the gateway allowed audiences.
  audience = var.okta_allowed_audience[0]
  external_secret_arns = compact([
    var.okta_portal_client_secret_arn,
    var.atlassian_client_secret_arn,
    var.atlassian_credential_provider_secret_arn,
  ])
  tags = var.tags
}

module "targets" {
  source = "./modules/jira-target-outbound-auth"

  name_prefix           = var.name_prefix
  account_id            = var.account_id
  region                = var.region
  gateway_id            = module.gateway.gateway_id
  gateway_role_name     = module.gateway.gateway_role_name
  workload_identity_arn = module.gateway.workload_identity_arn
  connect_return_url    = module.consent_portal.connect_return_url
  # tfvars paths are relative to the repo root; the module reads absolute paths.
  targets = {
    for k, t in var.targets : k => {
      type                    = t.type
      server_url              = t.server_url
      openapi_schema_file     = t.openapi_schema_file == null ? null : "${local.repo_root}/${t.openapi_schema_file}"
      endpoint                = t.endpoint
      mcp_tool_schema_file    = t.mcp_tool_schema_file == null ? null : "${local.repo_root}/${t.mcp_tool_schema_file}"
      oauth_scopes            = t.oauth_scopes
      oauth_custom_parameters = t.oauth_custom_parameters
      tools                   = t.tools
    }
  }
  atlassian_credential_provider_arn        = var.atlassian_credential_provider_arn
  atlassian_credential_provider_secret_arn = var.atlassian_credential_provider_secret_arn
  atlassian_client_id                      = var.atlassian_client_id
  atlassian_client_secret_arn              = var.atlassian_client_secret_arn
  atlassian_client_secret_json_key         = var.atlassian_client_secret_json_key
}

module "policy" {
  source = "./modules/policy"

  name_prefix      = var.name_prefix
  gateway_arn      = module.gateway.gateway_arn
  policy_engine_id = module.gateway.policy_engine_id
  groups_claim     = var.okta_groups_claim
  targets          = { for k, t in var.targets : k => { tools = t.tools } }
  group_access     = var.group_access

  # Cedar rejects actions of a target that does not exist yet ("unrecognized action"), so wait for the targets.
  depends_on = [module.targets]
}

module "guardrails" {
  source = "./modules/guardrails"

  name_prefix           = var.name_prefix
  account_id            = var.account_id
  region                = var.region
  gateway_arn           = module.gateway.gateway_arn
  gateway_role_name     = module.gateway.gateway_role_name
  workload_identity_arn = module.gateway.workload_identity_arn
  groups_claim          = var.okta_groups_claim
  targets = { for k, t in var.targets : k => {
    tools                = t.tools
    guarded_input_paths  = t.guarded_input_paths
    unmasked_input_paths = t.unmasked_input_paths
    output_paths         = t.output_paths
  } }
  group_access       = var.group_access
  block_entity_types = var.block_entity_types
  mask_entity_types  = var.mask_entity_types
  prompt_attack      = var.prompt_attack
  content_filter     = var.content_filter
  third_party        = var.third_party

  # Cedar rejects actions of a target that does not exist yet ("unrecognized action"), so wait for the targets.
  depends_on = [module.targets]
}

module "rate_limits" {
  source = "./modules/rate-limits"

  name_prefix         = var.name_prefix
  gateway_id          = module.gateway.gateway_id
  rate_limit_per_user = var.rate_limit_per_user
  rate_limit_per_tool = var.rate_limit_per_tool
}
