variable "name_prefix" {
  description = "Prefix for resource names. The gateway is <name_prefix>-gateway."
  type        = string
}

variable "account_id" {
  description = "AWS account ID (ARNs and trust conditions)."
  type        = string
}

variable "region" {
  description = "AWS Region (ARNs)."
  type        = string
}

variable "mcp_supported_versions" {
  description = "MCP protocol versions the gateway accepts."
  type        = list(string)
}

variable "okta_discovery_url" {
  description = "Okta custom authorization server discovery URL."
  type        = string
}

variable "okta_allowed_audience" {
  description = "Allowed aud values."
  type        = list(string)
}

variable "okta_allowed_client_ids" {
  description = "Allowed client_id values."
  type        = list(string)
}

variable "okta_allowed_scopes" {
  description = "Allowed scopes. Empty list: the gateway does not check scopes."
  type        = list(string)
}

variable "policy_mode" {
  description = "Policy engine mode: LOG_ONLY or ENFORCE."
  type        = string
}

variable "interceptor_function_arn" {
  description = "DLP interceptor Lambda ARN."
  type        = string
}

variable "interceptor_function_name" {
  description = "DLP interceptor Lambda name."
  type        = string
}
