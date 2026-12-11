variable "name_prefix" {
  description = "Prefix for the rate-limit IDs (<name_prefix>-per-user, <name_prefix>-per-tool)."
  type        = string
}

variable "gateway_id" {
  description = "Gateway that gets the limits."
  type        = string
}

variable "rate_limit_per_user" {
  description = "Limit A: per user (key $.context.jwt.sub, entry *)."
  type = object({
    rate   = number
    period = string
  })
}

variable "rate_limit_per_tool" {
  description = "Limit B: per tool for all users. One entry per (target, tool)."
  type = map(object({
    target = string
    tool   = string
    rate   = number
    period = string
  }))
  default = {}
}
