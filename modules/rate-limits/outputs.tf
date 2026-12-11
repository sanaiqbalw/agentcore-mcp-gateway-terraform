output "gateway_id" {
  value = var.gateway_id
}

output "rate_limits" {
  description = "BatchPutGatewayRateLimits rateLimits payload (full set)."
  value       = local.rate_limits
}
