variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}

variable "account_id" {
  description = "AWS account ID (ARNs, bucket name)."
  type        = string
}

variable "region" {
  description = "AWS Region (ARNs, bucket name, logs service principal)."
  type        = string
}

variable "gateway_arn" {
  description = "Gateway that sends APPLICATION_LOGS and TRACES."
  type        = string
}

variable "log_retention_days" {
  description = "Retention of the log group and of the S3 objects."
  type        = number
}

variable "log_data_identifiers" {
  description = "CloudWatch Logs managed data identifier names to mask, for example EmailAddress."
  type        = list(string)
}

variable "dlp_rules" {
  description = "Rules of the DLP rule file. Each becomes a custom data identifier (name and pattern)."
  type = list(object({
    name    = string
    pattern = string
  }))
}

variable "audit_export_s3" {
  description = "true streams a masked copy of the gateway log group through Firehose to an S3 bucket. false keeps the audit log in CloudWatch Logs only. A Splunk HEC endpoint also creates Firehose and the bucket (S3 backup)."
  type        = bool
  default     = false
}

variable "splunk_hec_endpoint" {
  description = "Optional Splunk HEC endpoint. null keeps S3 as the Firehose destination (when audit_export_s3 is true)."
  type        = string
}

variable "splunk_hec_token_secret_arn" {
  description = "Secrets Manager ARN of the Splunk HEC token (with splunk_hec_endpoint)."
  type        = string
}

variable "manage_transaction_search" {
  description = "Create the account-level X-Ray trace segment destination and its log resource policy."
  type        = bool
}
