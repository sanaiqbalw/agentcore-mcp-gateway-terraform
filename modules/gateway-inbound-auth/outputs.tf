output "gateway_id" {
  value = aws_bedrockagentcore_gateway.this.gateway_id
}

output "gateway_arn" {
  value = aws_bedrockagentcore_gateway.this.gateway_arn
}

output "gateway_url" {
  description = "MCP endpoint for Claude Code."
  value       = aws_bedrockagentcore_gateway.this.gateway_url
}

output "gateway_role_name" {
  description = "Other modules add role policies to this role (target tokens, guardrails)."
  value       = aws_iam_role.gateway.name
}

output "gateway_role_arn" {
  value = aws_iam_role.gateway.arn
}

output "policy_engine_id" {
  value = aws_bedrockagentcore_policy_engine.this.policy_engine_id
}

output "policy_engine_arn" {
  value = aws_bedrockagentcore_policy_engine.this.policy_engine_arn
}

output "workload_identity_arn" {
  description = "Workload identity that the gateway created (its name is the gateway ID)."
  value       = aws_bedrockagentcore_gateway.this.workload_identity_details[0].workload_identity_arn
}

output "policy_mode" {
  value = aws_bedrockagentcore_gateway.this.policy_engine_configuration[0].mode
}
