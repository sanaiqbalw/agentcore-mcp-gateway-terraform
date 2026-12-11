terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
    external = {
      source = "hashicorp/external"
    }
  }
}

# tools/cedar_gen.py is the one generator for permits and guardrails (stdlib only).
data "external" "cedar" {
  program = ["python3", "${path.module}/../../tools/cedar_gen.py"]
  query = {
    config = jsonencode({
      name_prefix  = var.name_prefix
      gateway_arn  = var.gateway_arn
      groups_claim = var.groups_claim
      targets      = { for k, t in var.targets : k => { tools = t.tools } }
      group_access = var.group_access
    })
  }
  lifecycle {
    postcondition {
      condition = (
        length(setsubtract(keys(jsondecode(self.result.permits)), local.permit_names)) == 0 &&
        length(setsubtract(local.permit_names, keys(jsondecode(self.result.permits)))) == 0
      )
      error_message = "tools/cedar_gen.py permit names differ from local.permit_names in modules/policy. Keep the two name formulas the same."
    }
  }
}

locals {
  # gateway_arn is unknown until the gateway exists, so the data source result is
  # unknown at plan time and cannot give the for_each keys. These names use the
  # cedar_gen.py formula, one permit per (group, target):
  # <name_prefix with - as _, cut to 20>_p_<first 10 hex of sha1("group|target")>.
  permit_names = toset(flatten([
    for group, grant in var.group_access : [
      for target in distinct(concat(grant.targets, keys(grant.tools))) :
      "${substr(replace(var.name_prefix, "-", "_"), 0, 20)}_p_${substr(sha1("${group}|${target}"), 0, 10)}"
    ]
  ]))
  permits = jsondecode(data.external.cedar.result.permits)
}

resource "aws_bedrockagentcore_policy" "permit" {
  for_each         = local.permit_names
  name             = each.key
  description      = local.permits[each.key].description
  policy_engine_id = var.policy_engine_id
  # The default FAIL_ON_ANY_FINDINGS reports a one-group permit as overly permissive
  # and refuses it (example-policies-guardrails.html).
  validation_mode = "IGNORE_ALL_FINDINGS"
  definition {
    cedar {
      statement = local.permits[each.key].statement
    }
  }
}
