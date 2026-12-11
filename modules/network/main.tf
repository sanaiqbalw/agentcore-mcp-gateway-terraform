terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}
locals {
  private      = var.enable_private_access ? 1 : 0
  service_name = "com.amazonaws.${var.region}.bedrock-agentcore.gateway"
  # AZ names where this account and the endpoint service both have capacity.
  # Three subnets give zonal redundancy; more add cost and no availability.
  supported_azs = var.enable_private_access ? sort(tolist(setintersection(
    toset(data.aws_availability_zones.available[0].names),
    data.aws_vpc_endpoint_service.gateway[0].availability_zones,
  ))) : []
  azs = slice(local.supported_azs, 0, min(3, length(local.supported_azs)))
}
data "aws_availability_zones" "available" {
  count = local.private
  state = "available"
}
data "aws_vpc_endpoint_service" "gateway" {
  count        = local.private
  service_name = local.service_name
  service_type = "Interface"
}
resource "aws_vpc" "this" {
  count = local.private
  # Private DNS on the interface endpoint needs both DNS settings.
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${var.name_prefix}-gateway" }
}
# No internet gateway, NAT or route: the subnets reach only the VPC and the endpoint.
resource "aws_subnet" "private" {
  count             = length(local.azs)
  vpc_id            = aws_vpc.this[0].id
  cidr_block        = cidrsubnet(var.vpc_cidr, 4, count.index)
  availability_zone = local.azs[count.index]
  tags              = { Name = "${var.name_prefix}-gateway-${local.azs[count.index]}" }
}
# Terraform removes the default allow-all egress rule on create. The endpoint
# network interfaces only answer requests, so they need no egress rule.
resource "aws_security_group" "endpoint" {
  count       = local.private
  name        = "${var.name_prefix}-gateway-endpoint"
  description = "HTTPS from the VPC to the AgentCore gateway endpoint"
  vpc_id      = aws_vpc.this[0].id
  tags        = { Name = "${var.name_prefix}-gateway-endpoint" }
}
resource "aws_vpc_security_group_ingress_rule" "https" {
  count             = local.private
  security_group_id = aws_security_group.endpoint[0].id
  description       = "HTTPS from the VPC CIDR only"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = var.vpc_cidr
}
resource "aws_vpc_endpoint" "gateway" {
  count               = local.private
  vpc_id              = aws_vpc.this[0].id
  service_name        = local.service_name
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.endpoint[0].id]
  # OAuth callers have no IAM identity, so the endpoint policy must name
  # Principal "*" (vpc-interface-endpoints.html). The JWT authorizer still checks
  # every call; this policy only limits the endpoint to our gateway.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "InvokeOurGatewayOnly"
      Effect    = "Allow"
      Principal = "*"
      Action    = "bedrock-agentcore:InvokeGateway"
      Resource  = var.gateway_arn
    }]
  })
  tags = { Name = "${var.name_prefix}-gateway" }
}
# The docs do not say whether a gateway with a resource policy still admits
# OAuth callers that no statement allows. The Allow keeps endpoint calls working
# in that case; the Deny blocks every other path in all cases.
# aws:SourceIp is absent on endpoint traffic, so the condition is aws:SourceVpce.
resource "aws_bedrockagentcore_resource_policy" "gateway" {
  count        = var.enforce_private_only ? 1 : 0
  resource_arn = var.gateway_arn
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowFromOurEndpoint"
        Effect    = "Allow"
        Principal = "*"
        Action    = "bedrock-agentcore:InvokeGateway"
        Resource  = var.gateway_arn
        Condition = { StringEquals = { "aws:SourceVpce" = aws_vpc_endpoint.gateway[0].id } }
      },
      {
        Sid       = "DenyOutsideOurEndpoint"
        Effect    = "Deny"
        Principal = "*"
        Action    = "bedrock-agentcore:InvokeGateway"
        Resource  = var.gateway_arn
        Condition = { StringNotEquals = { "aws:SourceVpce" = aws_vpc_endpoint.gateway[0].id } }
      },
    ]
  })
}
resource "aws_wafv2_web_acl_association" "gateway" {
  count        = var.waf_web_acl_arn == null ? 0 : 1
  resource_arn = var.gateway_arn
  web_acl_arn  = var.waf_web_acl_arn
}
