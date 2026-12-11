output "log_group_name" {
  description = "Gateway APPLICATION_LOGS log group (masked by the data protection policy)."
  value       = aws_cloudwatch_log_group.gateway.name
}

output "log_group_arn" {
  value = aws_cloudwatch_log_group.gateway.arn
}

output "kms_key_arn" {
  value = aws_kms_key.logs.arn
}

output "audit_bucket" {
  description = "S3 bucket with the audit copy (stand-in for Splunk). null when the S3 export is off."
  value       = one(aws_s3_bucket.audit[*].bucket)
}

output "firehose_name" {
  description = "Audit Firehose stream. null when the S3 export is off."
  value       = one(aws_kinesis_firehose_delivery_stream.audit[*].name)
}

output "firehose_destination" {
  description = "extended_s3 or splunk. null when the S3 export is off."
  value       = one(aws_kinesis_firehose_delivery_stream.audit[*].destination)
}
