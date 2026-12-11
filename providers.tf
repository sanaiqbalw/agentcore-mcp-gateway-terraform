provider "aws" {
  region              = var.region
  profile             = var.aws_profile
  allowed_account_ids = [var.account_id]

  dynamic "assume_role" {
    for_each = var.aws_role_arn == null ? [] : [var.aws_role_arn]
    content {
      role_arn = assume_role.value
    }
  }

  default_tags {
    tags = var.tags
  }
}
