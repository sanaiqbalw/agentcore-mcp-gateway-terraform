output "policy_ids" {
  description = "Policy name to policy ID."
  value       = { for k, p in aws_bedrockagentcore_policy.permit : k => p.policy_id }
}

output "permits" {
  description = "Policy name to the generated Cedar statement."
  value       = { for k, p in local.permits : k => p.statement }
}
