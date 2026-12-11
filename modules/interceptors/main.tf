terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    archive = {
      source = "hashicorp/archive"
    }
  }
}

locals {
  name      = "${var.name_prefix}-dlp-interceptor"
  repo_root = abspath("${path.module}/../..")
}

# The rule file goes into the zip, so a rule change redeploys the function.
data "archive_file" "interceptor" {
  type = "zip"
  # Relative path, so the state does not hold one machine's home directory.
  output_path = "${path.module}/../../build/dlp-interceptor.zip"
  source {
    content  = file("${local.repo_root}/lambda/interceptor/handler.py")
    filename = "handler.py"
  }
  source {
    content  = file(var.dlp_rule_file)
    filename = "rules.json"
  }
}

resource "aws_cloudwatch_log_group" "interceptor" {
  name              = "/aws/lambda/${local.name}"
  retention_in_days = var.log_retention_days
}

data "aws_iam_policy_document" "assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }
  }
}

resource "aws_iam_role" "interceptor" {
  name               = local.name
  description        = "DLP interceptor Lambda: writes its own log group only"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "interceptor" {
  statement {
    sid       = "WriteLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.interceptor.arn}:*"]
  }
}

resource "aws_iam_role_policy" "interceptor" {
  name   = "interceptor"
  role   = aws_iam_role.interceptor.id
  policy = data.aws_iam_policy_document.interceptor.json
}

resource "aws_lambda_function" "interceptor" {
  function_name    = local.name
  description      = "MCP gateway DLP interceptor (REQUEST and RESPONSE)"
  role             = aws_iam_role.interceptor.arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "handler.handler"
  filename         = data.archive_file.interceptor.output_path
  source_code_hash = data.archive_file.interceptor.output_base64sha256
  memory_size      = 256
  timeout          = var.timeout_seconds

  environment {
    variables = {
      RULES_FILE = "rules.json"
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.interceptor.name
  }

  depends_on = [aws_iam_role_policy.interceptor]
}
