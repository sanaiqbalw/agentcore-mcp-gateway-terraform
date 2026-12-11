variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}

variable "account_id" {
  description = "AWS account ID (for ARNs)."
  type        = string
}

variable "region" {
  description = "AWS Region (for ARNs)."
  type        = string
}

variable "gateway_id" {
  description = "Gateway that the portal serves. One portal per gateway; it cannot change after create."
  type        = string
}

variable "gateway_arn" {
  description = "ARN of the same gateway (execution role scope)."
  type        = string
}

variable "okta_discovery_url" {
  description = "Okta custom authorization server discovery URL. Must be the issuer of the gateway JWT authorizer."
  type        = string
}

variable "okta_portal_client_id" {
  description = "Client ID of the Okta OIDC web app for the portal sign-in."
  type        = string
}

variable "okta_portal_client_secret_arn" {
  description = "Secrets Manager ARN of the Okta portal app client secret."
  type        = string
}

variable "okta_portal_client_secret_json_key" {
  description = "JSON key of the client secret in that secret."
  type        = string
}

variable "scopes" {
  description = "Scopes the portal requests at sign-in. Must include openid."
  type        = list(string)
  validation {
    condition     = contains(var.scopes, "openid")
    error_message = "scopes must include openid."
  }
}

variable "audience" {
  description = "Audience of the portal sign-in token. Must be one of the gateway allowed audiences. null sends none."
  type        = string
  default     = null
}

variable "external_secret_arns" {
  description = "EXTERNAL client secrets that the portal must read (Okta portal app, stack-created Atlassian provider)."
  type        = list(string)
}

variable "tags" {
  description = "Tags on the portal. Cloud Control resources do not get the provider default_tags."
  type        = map(string)
  default     = {}
}
