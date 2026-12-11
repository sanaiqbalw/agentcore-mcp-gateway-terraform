variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}

variable "account_id" {
  description = "AWS account ID (trust policy condition)."
  type        = string
}

variable "dlp_rule_file" {
  description = "Absolute path of the DLP rule file. It is packaged as rules.json."
  type        = string
}

variable "timeout_seconds" {
  description = "Lambda timeout. The handler blocks the call when less than 1 second remains."
  type        = number
}

variable "log_retention_days" {
  description = "Retention of the Lambda log group."
  type        = number
}
