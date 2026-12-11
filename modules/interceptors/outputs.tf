output "function_arn" {
  description = "Interceptor Lambda ARN (gateway interceptor_configuration)."
  value       = aws_lambda_function.interceptor.arn
}

output "function_name" {
  description = "Interceptor Lambda name (gateway aws_lambda_permission)."
  value       = aws_lambda_function.interceptor.function_name
}

output "log_group_name" {
  description = "Log group with one JSON line per call (sub, method, tool, phase, decision, rule names)."
  value       = aws_cloudwatch_log_group.interceptor.name
}

output "role_arn" {
  value = aws_iam_role.interceptor.arn
}
