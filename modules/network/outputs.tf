output "vpc_id" {
  value = one(aws_vpc.this[*].id)
}
output "subnet_ids" {
  value = aws_subnet.private[*].id
}
output "security_group_id" {
  value = one(aws_security_group.endpoint[*].id)
}
output "vpc_endpoint_id" {
  description = "aws:SourceVpce value of calls through the endpoint."
  value       = one(aws_vpc_endpoint.gateway[*].id)
}
output "vpc_endpoint_dns_names" {
  description = "Endpoint DNS names. With private DNS, the gateway URL resolves to the endpoint inside the VPC."
  value       = flatten([for e in aws_vpc_endpoint.gateway : e.dns_entry[*].dns_name])
}
output "private_only" {
  description = "true: the gateway resource policy denies calls not from the endpoint."
  value       = length(aws_bedrockagentcore_resource_policy.gateway) > 0
}
output "waf_web_acl_arn" {
  value = one(aws_wafv2_web_acl_association.gateway[*].web_acl_arn)
}
