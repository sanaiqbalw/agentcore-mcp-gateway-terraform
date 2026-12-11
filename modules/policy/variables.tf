variable "name_prefix" {
  description = "Prefix for policy names (- becomes _, cut to 20 characters)."
  type        = string
}

variable "gateway_arn" {
  description = "Gateway ARN. Every permit names it in resource ==."
  type        = string
}

variable "policy_engine_id" {
  description = "Policy engine attached to the gateway."
  type        = string
}

variable "groups_claim" {
  description = "Name of the groups claim on the Okta access token."
  type        = string
}

variable "targets" {
  description = "Target name to its tools. A whole-target grant expands to these tools."
  type = map(object({
    tools = list(string)
  }))
}

variable "group_access" {
  description = "Okta group to whole targets and/or per-target tool lists."
  type = map(object({
    targets = optional(list(string), [])
    tools   = optional(map(list(string)), {})
  }))
}
