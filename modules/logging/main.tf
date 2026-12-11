terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_partition" "current" {}

locals {
  partition      = data.aws_partition.current.partition
  log_group_name = "/aws/vendedlogs/bedrock-agentcore/gateway/${var.name_prefix}"
  # Built from the name because the KMS key policy needs it before the log group exists.
  log_group_arn = "arn:${local.partition}:logs:${var.region}:${var.account_id}:log-group:${local.log_group_name}"
  bucket_name   = "${var.name_prefix}-audit-${var.account_id}-${var.region}"
  data_identifiers = concat(
    [for id in var.log_data_identifiers : "arn:${local.partition}:dataprotection::aws:data-identifier/${id}"],
    [for r in var.dlp_rules : r.name],
  )
}

# ---------- Gateway APPLICATION_LOGS ----------

resource "aws_cloudwatch_log_group" "gateway" {
  name              = local.log_group_name
  kms_key_id        = aws_kms_key.logs.arn
  retention_in_days = var.log_retention_days
}

# Masks managed and rule-file identifiers in the log group and in what the
# subscription filter sends on.
resource "aws_cloudwatch_log_data_protection_policy" "gateway" {
  log_group_name = aws_cloudwatch_log_group.gateway.name
  policy_document = jsonencode({
    Name    = "${var.name_prefix}-gateway-logs"
    Version = "2021-06-01"
    Configuration = {
      CustomDataIdentifier = [for r in var.dlp_rules : { Name = r.name, Regex = r.pattern }]
    }
    Statement = [
      {
        Sid            = "Audit"
        DataIdentifier = local.data_identifiers
        Operation      = { Audit = { FindingsDestination = {} } }
      },
      {
        Sid            = "Deidentify"
        DataIdentifier = local.data_identifiers
        Operation      = { Deidentify = { MaskConfig = {} } }
      },
    ]
  })
}

resource "aws_cloudwatch_log_delivery_source" "app_logs" {
  name         = "${var.name_prefix}-gw-app-logs"
  log_type     = "APPLICATION_LOGS"
  resource_arn = var.gateway_arn
}

resource "aws_cloudwatch_log_delivery_destination" "cwl" {
  name = "${var.name_prefix}-gw-cwl"
  delivery_destination_configuration {
    destination_resource_arn = aws_cloudwatch_log_group.gateway.arn
  }
}

resource "aws_cloudwatch_log_delivery" "app_logs" {
  delivery_source_name     = aws_cloudwatch_log_delivery_source.app_logs.name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.cwl.arn
  # Start delivery only after masking is in place.
  depends_on = [aws_cloudwatch_log_data_protection_policy.gateway]
}

# ---------- Gateway TRACES ----------

resource "aws_cloudwatch_log_resource_policy" "xray" {
  count       = var.manage_transaction_search ? 1 : 0
  policy_name = "${var.name_prefix}-xray-spans"
  policy_document = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "TransactionSearchXRayAccess"
      Effect    = "Allow"
      Principal = { Service = "xray.amazonaws.com" }
      Action    = "logs:PutLogEvents"
      Resource = [
        "arn:${local.partition}:logs:${var.region}:${var.account_id}:log-group:aws/spans:*",
        "arn:${local.partition}:logs:${var.region}:${var.account_id}:log-group:/aws/application-signals/data:*",
      ]
      Condition = {
        ArnLike      = { "aws:SourceArn" = "arn:${local.partition}:xray:${var.region}:${var.account_id}:*" }
        StringEquals = { "aws:SourceAccount" = var.account_id }
      }
    }]
  })
}

# Account-wide setting (Transaction Search). Leave false when it is already ACTIVE.
resource "aws_xray_trace_segment_destination" "this" {
  count       = var.manage_transaction_search ? 1 : 0
  destination = "CloudWatchLogs"
  depends_on  = [aws_cloudwatch_log_resource_policy.xray]
}

resource "aws_cloudwatch_log_delivery_source" "traces" {
  name         = "${var.name_prefix}-gw-traces"
  log_type     = "TRACES"
  resource_arn = var.gateway_arn
}

resource "aws_cloudwatch_log_delivery_destination" "xray" {
  name                      = "${var.name_prefix}-gw-xray"
  delivery_destination_type = "XRAY"
}

resource "aws_cloudwatch_log_delivery" "traces" {
  delivery_source_name     = aws_cloudwatch_log_delivery_source.traces.name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.xray.arn
  depends_on               = [aws_xray_trace_segment_destination.this]
}

# ---------- Audit bucket (stand-in for Splunk; only with local.audit_export) ----------

resource "aws_s3_bucket" "audit" {
  count  = local.audit_export ? 1 : 0
  bucket = local.bucket_name
}

resource "aws_s3_bucket_public_access_block" "audit" {
  count                   = local.audit_export ? 1 : 0
  bucket                  = aws_s3_bucket.audit[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "audit" {
  count  = local.audit_export ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  count  = local.audit_export ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  rule {
    bucket_key_enabled = true
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.logs.arn
    }
  }
}

data "aws_iam_policy_document" "bucket" {
  count = local.audit_export ? 1 : 0
  statement {
    sid       = "TlsOnly"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.audit[0].arn, "${aws_s3_bucket.audit[0].arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "audit" {
  count      = local.audit_export ? 1 : 0
  bucket     = aws_s3_bucket.audit[0].id
  policy     = data.aws_iam_policy_document.bucket[0].json
  depends_on = [aws_s3_bucket_public_access_block.audit]
}

resource "aws_s3_bucket_lifecycle_configuration" "audit" {
  count  = local.audit_export && var.log_retention_days > 0 ? 1 : 0
  bucket = aws_s3_bucket.audit[0].id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    expiration {
      days = var.log_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = var.log_retention_days
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
