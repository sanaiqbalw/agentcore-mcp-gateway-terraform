# No AWS resource: aws 6.75.0 has no gateway rate-limit resource. The module builds the
# BatchPutGatewayRateLimits payload, and scripts/post_apply/rate_limits.py sends it.
# BatchPutGatewayRateLimits replaces every limit of the gateway, so the payload is always the full set.

locals {
  per_user = {
    rateLimitId   = "${var.name_prefix}-per-user"
    description   = "Per user (sub)"
    dimensionKeys = ["$.context.jwt.sub"]
    entries = [{
      dimensions = { "$.context.jwt.sub" = "*" }
      requests   = [{ rate = var.rate_limit_per_user.rate, period = var.rate_limit_per_user.period }]
    }]
  }

  # toolName is the bare tool name, not <target>___<tool> (gateway-rate-limits-examples.html).
  per_tool = length(var.rate_limit_per_tool) == 0 ? [] : [{
    rateLimitId   = "${var.name_prefix}-per-tool"
    description   = "Per tool for all users"
    dimensionKeys = ["targetName", "toolName"]
    entries = [for k in sort(keys(var.rate_limit_per_tool)) : {
      dimensions = { targetName = var.rate_limit_per_tool[k].target, toolName = var.rate_limit_per_tool[k].tool }
      requests   = [{ rate = var.rate_limit_per_tool[k].rate, period = var.rate_limit_per_tool[k].period }]
    }]
  }]

  rate_limits = concat([local.per_user], local.per_tool)
}
