output "guardrail_policies" {
  description = "Policy name to {description, statement}. guardrail_policies.py creates these with definition.policy."
  value       = jsondecode(data.external.cedar.result.guardrails)
}

output "policy_name_prefix" {
  description = "Every guardrail policy name starts with this. The script deletes only policies with this prefix."
  value       = "${substr(replace(var.name_prefix, "-", "_"), 0, 20)}_g"
}

output "third_party" {
  description = "Provider registration that the script sends with UpdatePolicyEngine."
  value = {
    enabled              = var.third_party.enabled
    provider_id          = var.third_party.provider_id
    api_key_provider_arn = var.third_party.api_key_provider_arn
    url                  = var.third_party.url
  }
}
