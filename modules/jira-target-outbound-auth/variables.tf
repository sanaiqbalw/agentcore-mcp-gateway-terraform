variable "name_prefix" {
  description = "Prefix for resource names. A created provider is <name_prefix>-atlassian."
  type        = string
}

variable "account_id" {
  description = "AWS account ID (ARNs)."
  type        = string
}

variable "region" {
  description = "AWS Region (ARNs)."
  type        = string
}

variable "gateway_id" {
  description = "Gateway that gets the targets."
  type        = string
}

variable "gateway_role_name" {
  description = "Gateway execution role. This module adds the inline policy gateway-tokens."
  type        = string
}

variable "workload_identity_arn" {
  description = "Workload identity that the gateway created."
  type        = string
}

variable "connect_return_url" {
  description = "Consent portal return URL (<portal_url>/connect/callback). Every target sets it as default_return_url."
  type        = string
}

variable "targets" {
  description = "Targets. File paths must be absolute or relative to the working directory (the example root passes absolute paths)."
  type = map(object({
    type                    = string
    server_url              = optional(string)
    openapi_schema_file     = optional(string)
    endpoint                = optional(string)
    mcp_tool_schema_file    = optional(string)
    oauth_scopes            = list(string)
    oauth_custom_parameters = optional(map(string), {})
    tools                   = list(string)
  }))
}

variable "atlassian_credential_provider_arn" {
  description = "Existing AtlassianOauth2 provider to reuse. null creates <name_prefix>-atlassian."
  type        = string
  default     = null
}

variable "atlassian_credential_provider_secret_arn" {
  description = "Client secret ARN of the reused provider."
  type        = string
  default     = null
}

variable "atlassian_client_id" {
  description = "Atlassian OAuth 2.0 (3LO) app client ID (created provider only)."
  type        = string
  default     = null
}

variable "atlassian_client_secret_arn" {
  description = "Secrets Manager ARN of the Atlassian client secret (created provider only)."
  type        = string
  default     = null
}

variable "atlassian_client_secret_json_key" {
  description = "JSON key of the client secret in that secret."
  type        = string
  default     = "clientSecret"
}
