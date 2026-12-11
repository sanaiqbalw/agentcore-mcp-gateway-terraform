locals {
  splunk = var.splunk_hec_endpoint != null
  # Firehose Splunk needs the bucket for its S3 backup, so Splunk turns the export on too.
  audit_export = var.audit_export_s3 || local.splunk
  # CloudWatch Logs sends gzip batches; extract the log messages from them.
  cwl_processors = [
    { type = "Decompression", parameters = { CompressionFormat = "GZIP" } },
    { type = "CloudWatchLogProcessing", parameters = { DataMessageExtraction = "true" } },
  ]
}

# Everything in this file exists only with local.audit_export.

# ---------- Firehose role ----------

data "aws_iam_policy_document" "firehose_assume" {
  count = local.audit_export ? 1 : 0
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_iam_role" "firehose" {
  count              = local.audit_export ? 1 : 0
  name               = "${var.name_prefix}-audit-firehose"
  description        = "Audit Firehose: writes the audit bucket with the logging key"
  assume_role_policy = data.aws_iam_policy_document.firehose_assume[0].json
}

data "aws_iam_policy_document" "firehose" {
  count = local.audit_export ? 1 : 0
  statement {
    sid    = "WriteAuditBucket"
    effect = "Allow"
    actions = [
      "s3:PutObject", "s3:GetBucketLocation", "s3:ListBucket",
      "s3:AbortMultipartUpload", "s3:ListBucketMultipartUploads", "s3:GetObject",
    ]
    resources = [aws_s3_bucket.audit[0].arn, "${aws_s3_bucket.audit[0].arn}/*"]
  }
  statement {
    sid       = "UseLoggingKey"
    effect    = "Allow"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = [aws_kms_key.logs.arn]
  }
  dynamic "statement" {
    for_each = local.splunk ? [var.splunk_hec_token_secret_arn] : []
    content {
      sid       = "ReadSplunkHecToken"
      effect    = "Allow"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = [statement.value]
    }
  }
}

resource "aws_iam_role_policy" "firehose" {
  count  = local.audit_export ? 1 : 0
  name   = "firehose"
  role   = aws_iam_role.firehose[0].id
  policy = data.aws_iam_policy_document.firehose[0].json
}

# ---------- Stream ----------

resource "aws_kinesis_firehose_delivery_stream" "audit" {
  count       = local.audit_export ? 1 : 0
  name        = "${var.name_prefix}-audit"
  destination = local.splunk ? "splunk" : "extended_s3"

  server_side_encryption {
    enabled  = true
    key_type = "CUSTOMER_MANAGED_CMK"
    key_arn  = aws_kms_key.logs.arn
  }

  dynamic "extended_s3_configuration" {
    for_each = local.splunk ? [] : [1]
    content {
      role_arn            = aws_iam_role.firehose[0].arn
      bucket_arn          = aws_s3_bucket.audit[0].arn
      kms_key_arn         = aws_kms_key.logs.arn
      prefix              = "gateway/"
      error_output_prefix = "errors/!{firehose:error-output-type}/"
      processing_configuration {
        enabled = true
        dynamic "processors" {
          # One JSON line per log event in each S3 object.
          for_each = concat(local.cwl_processors, [{ type = "AppendDelimiterToRecord", parameters = {} }])
          content {
            type = processors.value.type
            dynamic "parameters" {
              for_each = processors.value.parameters
              content {
                parameter_name  = parameters.key
                parameter_value = parameters.value
              }
            }
          }
        }
      }
    }
  }

  dynamic "splunk_configuration" {
    for_each = local.splunk ? [1] : []
    content {
      hec_endpoint      = var.splunk_hec_endpoint
      hec_endpoint_type = "Event"
      secrets_manager_configuration {
        enabled    = true
        role_arn   = aws_iam_role.firehose[0].arn
        secret_arn = var.splunk_hec_token_secret_arn
      }
      processing_configuration {
        enabled = true
        dynamic "processors" {
          for_each = local.cwl_processors
          content {
            type = processors.value.type
            dynamic "parameters" {
              for_each = processors.value.parameters
              content {
                parameter_name  = parameters.key
                parameter_value = parameters.value
              }
            }
          }
        }
      }
      # Events that Splunk does not accept go to the audit bucket.
      s3_configuration {
        role_arn    = aws_iam_role.firehose[0].arn
        bucket_arn  = aws_s3_bucket.audit[0].arn
        kms_key_arn = aws_kms_key.logs.arn
        prefix      = "splunk-failed/"
      }
    }
  }

  depends_on = [aws_iam_role_policy.firehose]
}

# ---------- Subscription filter: log group to Firehose ----------

data "aws_iam_policy_document" "logs_assume" {
  count = local.audit_export ? 1 : 0
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["logs.${var.region}.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [local.log_group_arn, "${local.log_group_arn}:*"]
    }
  }
}

resource "aws_iam_role" "logs_to_firehose" {
  count              = local.audit_export ? 1 : 0
  name               = "${var.name_prefix}-logs-to-firehose"
  description        = "CloudWatch Logs subscription filter: puts gateway log events on the audit Firehose"
  assume_role_policy = data.aws_iam_policy_document.logs_assume[0].json
}

data "aws_iam_policy_document" "logs_to_firehose" {
  count = local.audit_export ? 1 : 0
  statement {
    sid       = "PutAuditRecords"
    effect    = "Allow"
    actions   = ["firehose:PutRecord", "firehose:PutRecordBatch"]
    resources = [aws_kinesis_firehose_delivery_stream.audit[0].arn]
  }
  # Firehose with CUSTOMER_MANAGED_CMK checks that the PutRecord caller can use the key,
  # otherwise PutSubscriptionFilter fails its test message.
  # https://docs.aws.amazon.com/firehose/latest/dev/encryption.html
  statement {
    sid       = "UseStreamKey"
    effect    = "Allow"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
    resources = [aws_kms_key.logs.arn]
  }
}

resource "aws_iam_role_policy" "logs_to_firehose" {
  count  = local.audit_export ? 1 : 0
  name   = "logs-to-firehose"
  role   = aws_iam_role.logs_to_firehose[0].id
  policy = data.aws_iam_policy_document.logs_to_firehose[0].json
}

resource "aws_cloudwatch_log_subscription_filter" "to_firehose" {
  count           = local.audit_export ? 1 : 0
  name            = "${var.name_prefix}-to-firehose"
  log_group_name  = aws_cloudwatch_log_group.gateway.name
  filter_pattern  = ""
  destination_arn = aws_kinesis_firehose_delivery_stream.audit[0].arn
  role_arn        = aws_iam_role.logs_to_firehose[0].arn
  depends_on      = [aws_iam_role_policy.logs_to_firehose]
}
