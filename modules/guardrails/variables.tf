variable "name_prefix" {
  description = "Prefix for policy names (- becomes _, cut to 20 characters)."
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

variable "gateway_arn" {
  description = "Gateway ARN. Every guardrail statement names it in resource ==."
  type        = string
}

variable "gateway_role_name" {
  description = "Gateway execution role. This module adds the inline policy gateway-guardrails."
  type        = string
}

variable "workload_identity_arn" {
  description = "Workload identity that the gateway created (third-party API key access)."
  type        = string
}

variable "groups_claim" {
  description = "Name of the groups claim (the generator also builds the permits)."
  type        = string
}

variable "targets" {
  description = "Target name to tools, guarded input paths per tool, unmasked input paths per tool (block check only, no redactInput), and output paths."
  type = map(object({
    tools                = list(string)
    guarded_input_paths  = map(list(string))
    unmasked_input_paths = optional(map(list(string)), {})
    output_paths         = list(string)
  }))
  validation {
    condition = alltrue(flatten([for t in values(var.targets) : [
      for tool, paths in t.unmasked_input_paths : contains(t.tools, tool) && alltrue([for p in paths : contains(lookup(t.guarded_input_paths, tool, []), p)])
    ]]))
    error_message = "unmasked_input_paths keys must be tools of the target, and each path must also be in guarded_input_paths of that tool."
  }
}

variable "group_access" {
  description = "Okta group grants. Guardrails cover only the actions that some group may call."
  type = map(object({
    targets = optional(list(string), [])
    tools   = optional(map(list(string)), {})
  }))
}

variable "block_entity_types" {
  description = "Restricted tier: forbid on input, suppressOutput on output."
  type        = list(string)
}

variable "mask_entity_types" {
  description = "Confidential tier: redactInput and redactOutput."
  type        = list(string)
}

variable "prompt_attack" {
  description = "PromptAttack category to threshold (suppressOutput)."
  type        = map(number)
}

variable "content_filter" {
  description = "ContentFilter category to threshold (suppressOutput)."
  type        = map(number)
}

variable "third_party" {
  description = "Optional third-party guardrail. condition_template holds %CHECK%."
  type = object({
    enabled              = bool
    provider_id          = optional(string)
    api_key_provider_arn = optional(string)
    api_key_secret_arn   = optional(string)
    url                  = optional(string)
    guardrail_type       = optional(string)
    categories           = optional(list(string), [])
    condition_template   = optional(string)
  })
}
