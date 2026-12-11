variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}
variable "region" {
  description = "AWS Region (endpoint service name)."
  type        = string
}
variable "gateway_arn" {
  description = "Gateway ARN (endpoint policy, resource policy, WAF association)."
  type        = string
}
variable "enable_private_access" {
  description = "Create the VPC, private subnets, security group and gateway interface endpoint."
  type        = bool
}
variable "enforce_private_only" {
  description = "Attach a gateway resource policy that denies calls not from our endpoint."
  type        = bool
  validation {
    condition     = !var.enforce_private_only || var.enable_private_access
    error_message = "enforce_private_only needs enable_private_access."
  }
}
variable "vpc_cidr" {
  description = "IPv4 CIDR of the VPC, /16 to /24. Each subnet is a /4 split of it."
  type        = string
  validation {
    condition     = can(regex("^[0-9.]+/(1[6-9]|2[0-4])$", var.vpc_cidr)) && can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be an IPv4 CIDR from /16 to /24."
  }
}
variable "waf_web_acl_arn" {
  description = "Regional WAF web ACL to associate with the gateway. null: no association."
  type        = string
  default     = null
  validation {
    condition     = var.waf_web_acl_arn == null || can(regex("^arn:aws[a-z-]*:wafv2:[a-z0-9-]+:[0-9]{12}:regional/webacl/[^/]+/[^/]+$", var.waf_web_acl_arn))
    error_message = "waf_web_acl_arn must be a REGIONAL wafv2 web ACL ARN (arn:<partition>:wafv2:<region>:<account>:regional/webacl/<name>/<id>)."
  }
}
