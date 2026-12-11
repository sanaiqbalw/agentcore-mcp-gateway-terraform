# All stack inputs and all validations. Values come from terraform.tfvars.
# File paths in tfvars are relative to the repo root (path.root).

locals {
  guardrail_entity_types = [
    "ADDRESS", "AGE", "NAME", "EMAIL", "PHONE", "USERNAME", "PASSWORD", "PIN", "DRIVER_ID",
    "LICENSE_PLATE", "VEHICLE_IDENTIFICATION_NUMBER",
    "CREDIT_DEBIT_CARD_NUMBER", "CREDIT_DEBIT_CARD_CVV", "CREDIT_DEBIT_CARD_EXPIRY",
    "US_BANK_ACCOUNT_NUMBER", "US_BANK_ROUTING_NUMBER", "INTERNATIONAL_BANK_ACCOUNT_NUMBER", "SWIFT_CODE",
    "US_SOCIAL_SECURITY_NUMBER", "US_PASSPORT_NUMBER", "US_INDIVIDUAL_TAX_IDENTIFICATION_NUMBER",
    "CA_SOCIAL_INSURANCE_NUMBER", "CA_HEALTH_NUMBER", "UK_NATIONAL_INSURANCE_NUMBER",
    "UK_NATIONAL_HEALTH_SERVICE_NUMBER", "UK_UNIQUE_TAXPAYER_REFERENCE_NUMBER",
    "AWS_ACCESS_KEY", "AWS_SECRET_KEY", "IP_ADDRESS", "MAC_ADDRESS", "URL",
  ]
  guardrail_thresholds = [0, 0.2, 0.4, 0.6, 0.8, 1]
  # Regions with Bedrock Guardrails checks in Policy (policy-guardrails-in-policies.html).
  guardrail_regions = ["us-east-1", "us-east-2", "us-west-2", "ap-southeast-2", "ap-northeast-1", "eu-west-2", "eu-north-1"]
  repo_root         = abspath(path.root)
  # CloudWatch Logs managed data identifiers for each SensitiveInformation entity type, so
  # the logs mask what the guardrails block or mask. Types that are not keys here have
  # no managed identifier and need a pattern in log_entity_patterns. Source:
  # https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/protect-sensitive-log-data-types.html
  log_identifiers_for_entity = {
    ADDRESS                                 = ["Address"]
    NAME                                    = ["Name"]
    EMAIL                                   = ["EmailAddress"]
    PHONE                                   = ["PhoneNumber-BR", "PhoneNumber-DE", "PhoneNumber-ES", "PhoneNumber-FR", "PhoneNumber-GB", "PhoneNumber-IT", "PhoneNumber-US"]
    DRIVER_ID                               = ["DriversLicense-AT", "DriversLicense-AU", "DriversLicense-BE", "DriversLicense-BG", "DriversLicense-CA", "DriversLicense-CY", "DriversLicense-CZ", "DriversLicense-DE", "DriversLicense-DK", "DriversLicense-EE", "DriversLicense-ES", "DriversLicense-FI", "DriversLicense-FR", "DriversLicense-GB", "DriversLicense-GR", "DriversLicense-HR", "DriversLicense-HU", "DriversLicense-IE", "DriversLicense-IT", "DriversLicense-LT", "DriversLicense-LU", "DriversLicense-LV", "DriversLicense-MT", "DriversLicense-NL", "DriversLicense-PL", "DriversLicense-PT", "DriversLicense-RO", "DriversLicense-SE", "DriversLicense-SI", "DriversLicense-SK", "DriversLicense-US"]
    VEHICLE_IDENTIFICATION_NUMBER           = ["VehicleIdentificationNumber"]
    CREDIT_DEBIT_CARD_NUMBER                = ["CreditCardNumber"]
    CREDIT_DEBIT_CARD_CVV                   = ["CreditCardSecurityCode"]
    CREDIT_DEBIT_CARD_EXPIRY                = ["CreditCardExpiration"]
    US_BANK_ACCOUNT_NUMBER                  = ["BankAccountNumber-US"]
    INTERNATIONAL_BANK_ACCOUNT_NUMBER       = ["BankAccountNumber-DE", "BankAccountNumber-ES", "BankAccountNumber-FR", "BankAccountNumber-GB", "BankAccountNumber-IT"]
    US_SOCIAL_SECURITY_NUMBER               = ["Ssn-US"]
    US_PASSPORT_NUMBER                      = ["PassportNumber-US"]
    US_INDIVIDUAL_TAX_IDENTIFICATION_NUMBER = ["IndividualTaxIdentificationNumber-US"]
    CA_SOCIAL_INSURANCE_NUMBER              = ["SocialInsuranceNumber-CA"]
    UK_UNIQUE_TAXPAYER_REFERENCE_NUMBER     = ["TaxId-GB"]
    AWS_SECRET_KEY                          = ["AwsSecretKey"]
    IP_ADDRESS                              = ["IpAddress"]
  }
  guarded_entity_types = distinct(concat(var.block_entity_types, var.mask_entity_types))
  # CloudWatch custom data identifier regex: at most 200 characters from this set (no parentheses).
  cwl_regex_charset = "^[A-Za-z0-9_#=@/;, '\"^$?\\[\\]{}|\\\\*+.-]{1,200}$"
}

# ---------- AWS ----------

variable "account_id" {
  description = "AWS account ID to deploy into. The provider refuses any other account."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be 12 digits."
  }
}

variable "region" {
  description = "AWS Region to deploy into."
  type        = string
  validation {
    condition     = can(regex("^[a-z]{2}(-gov)?-[a-z]+-[0-9]$", var.region))
    error_message = "region must be an AWS Region code, for example us-west-2."
  }
}

variable "aws_profile" {
  description = "AWS CLI profile for the deploy. null uses the default credential chain."
  type        = string
  default     = null
}

variable "aws_role_arn" {
  description = "Optional role to assume for the deploy."
  type        = string
  default     = null
  validation {
    condition     = var.aws_role_arn == null ? true : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:role/.+$", var.aws_role_arn))
    error_message = "aws_role_arn must be an IAM role ARN."
  }
}

variable "name_prefix" {
  description = "Prefix for every resource name."
  type        = string
  validation {
    condition     = can(regex("^[a-z](-?[a-z0-9])*$", var.name_prefix)) && length(var.name_prefix) <= 24
    error_message = "name_prefix must match ^[a-z](-?[a-z0-9])*$ and have at most 24 characters."
  }
}

variable "tags" {
  description = "Tags on every resource (provider default_tags)."
  type        = map(string)
  default     = {}
}

variable "mcp_supported_versions" {
  description = "MCP protocol versions the gateway accepts."
  type        = list(string)
  default     = ["2025-06-18", "2025-11-25"]
  validation {
    condition     = alltrue([for v in var.mcp_supported_versions : can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", v))])
    error_message = "Each MCP version must be a date such as 2025-11-25."
  }
  validation {
    # Only 2025-11-25 sends URL elicitation error -32042, which tells a client without a token to connect at the portal.
    condition     = contains(var.mcp_supported_versions, "2025-11-25")
    error_message = "mcp_supported_versions must include 2025-11-25 (URL elicitation error -32042)."
  }
}

# ---------- Okta (inbound) ----------

variable "okta_discovery_url" {
  description = "Okta custom authorization server discovery URL."
  type        = string
  validation {
    condition     = can(regex("^https://[^/]+/.+/\\.well-known/openid-configuration$", var.okta_discovery_url))
    error_message = "okta_discovery_url must be an https URL that ends in /.well-known/openid-configuration."
  }
}

variable "okta_allowed_audience" {
  description = "Allowed aud values of the Okta access token."
  type        = list(string)
  validation {
    condition     = length(var.okta_allowed_audience) > 0
    error_message = "okta_allowed_audience must have at least one value."
  }
}

variable "okta_allowed_client_ids" {
  description = "Allowed client_id claim values."
  type        = list(string)
  validation {
    condition     = length(var.okta_allowed_client_ids) > 0
    error_message = "okta_allowed_client_ids must have at least one value."
  }
}

variable "okta_spa_client_id" {
  description = "Okta public SPA client (PKCE, no secret) used by the Claude Code helper."
  type        = string
  validation {
    # Claude Code calls the gateway with this client's token, so the gateway must accept it.
    condition     = contains(var.okta_allowed_client_ids, var.okta_spa_client_id)
    error_message = "okta_spa_client_id must be in okta_allowed_client_ids."
  }
}
variable "okta_portal_client_id" {
  description = "Okta OIDC web app (authorization code, client secret) for the managed consent portal sign-in."
  type        = string
  validation {
    # The portal exchanges the user's portal token for a gateway workload token
    # (GetWorkloadAccessTokenForJWT). Keep the app in the gateway allowed clients so the
    # gateway authorizer accepts that token. Not confirmed by the docs.
    condition     = contains(var.okta_allowed_client_ids, var.okta_portal_client_id)
    error_message = "okta_portal_client_id must be in okta_allowed_client_ids."
  }
}
variable "okta_portal_client_secret_arn" {
  description = "Secrets Manager ARN of the Okta portal app client secret (create it first, README)."
  type        = string
  validation {
    condition     = can(regex("^arn:aws[a-z-]*:secretsmanager:", var.okta_portal_client_secret_arn))
    error_message = "okta_portal_client_secret_arn must be a Secrets Manager ARN."
  }
}
variable "okta_portal_client_secret_json_key" {
  description = "JSON key of the client secret in okta_portal_client_secret_arn."
  type        = string
  default     = "clientSecret"
}

variable "okta_allowed_scopes" {
  description = "Allowed scopes. Empty list means the gateway does not check scopes."
  type        = list(string)
  default     = []
}

variable "okta_groups_claim" {
  description = "Name of the groups claim on the Okta access token."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+$", var.okta_groups_claim))
    error_message = "okta_groups_claim must match ^[A-Za-z0-9_.-]+$."
  }
}

variable "policy_mode" {
  description = "Policy engine mode on the gateway: LOG_ONLY or ENFORCE."
  type        = string
  default     = "LOG_ONLY"
  validation {
    condition     = contains(["LOG_ONLY", "ENFORCE"], var.policy_mode)
    error_message = "policy_mode must be LOG_ONLY or ENFORCE."
  }
}

# ---------- Atlassian (outbound) ----------

variable "atlassian_site_url" {
  description = "Atlassian site URL. Reference only. Not sent to AWS."
  type        = string
  validation {
    condition     = can(regex("^https://[^/]+/?$", var.atlassian_site_url))
    error_message = "atlassian_site_url must be an https URL with no path."
  }
}

variable "atlassian_credential_provider_arn" {
  description = "Existing AtlassianOauth2 credential provider to reuse. null makes the stack create one."
  type        = string
  default     = null
  validation {
    condition     = var.atlassian_credential_provider_arn == null ? true : can(regex("^arn:aws[a-z-]*:bedrock-agentcore:[a-z0-9-]+:[0-9]{12}:token-vault/[^/]+/oauth2credentialprovider/.+$", var.atlassian_credential_provider_arn))
    error_message = "atlassian_credential_provider_arn must be an AgentCore OAuth2 credential provider ARN."
  }
  validation {
    condition = (
      var.atlassian_credential_provider_arn != null ? var.atlassian_credential_provider_secret_arn != null :
      var.atlassian_client_id != null && var.atlassian_client_secret_arn != null
    )
    error_message = "Set atlassian_credential_provider_arn and atlassian_credential_provider_secret_arn (reuse), or atlassian_client_id and atlassian_client_secret_arn (create)."
  }
}

variable "atlassian_credential_provider_secret_arn" {
  description = "Secrets Manager ARN that holds the client secret of the reused provider."
  type        = string
  default     = null
  validation {
    condition     = var.atlassian_credential_provider_secret_arn == null ? true : can(regex("^arn:aws[a-z-]*:secretsmanager:", var.atlassian_credential_provider_secret_arn))
    error_message = "atlassian_credential_provider_secret_arn must be a Secrets Manager ARN."
  }
}

variable "atlassian_client_id" {
  description = "Atlassian OAuth 2.0 (3LO) app client ID. Used only when the stack creates the provider."
  type        = string
  default     = null
}

variable "atlassian_client_secret_arn" {
  description = "Secrets Manager ARN of the Atlassian client secret (JSON). Used only when the stack creates the provider."
  type        = string
  default     = null
  validation {
    condition     = var.atlassian_client_secret_arn == null ? true : can(regex("^arn:aws[a-z-]*:secretsmanager:", var.atlassian_client_secret_arn))
    error_message = "atlassian_client_secret_arn must be a Secrets Manager ARN."
  }
}

variable "atlassian_client_secret_json_key" {
  description = "JSON key of the client secret inside the secret."
  type        = string
  default     = "clientSecret"
}

# ---------- Targets and access ----------

variable "targets" {
  description = "MCP targets. Key = target name. All targets use the Atlassian 3LO provider."
  type = map(object({
    type                    = string
    server_url              = optional(string)
    openapi_schema_file     = optional(string)
    endpoint                = optional(string)
    mcp_tool_schema_file    = optional(string)
    oauth_scopes            = list(string)
    oauth_custom_parameters = optional(map(string), {})
    tools                   = list(string)
    guarded_input_paths     = optional(map(list(string)), {})
    unmasked_input_paths    = optional(map(list(string)), {})
    output_paths            = optional(list(string), ["$.content[*].text"])
  }))
  validation {
    condition     = length(var.targets) > 0
    error_message = "targets must have at least one entry."
  }
  validation {
    condition     = alltrue([for k in keys(var.targets) : can(regex("^[0-9A-Za-z](-?[0-9A-Za-z])*$", k)) && length(k) <= 100])
    error_message = "Target names must match ^[0-9A-Za-z](-?[0-9A-Za-z])*$ (API TargetName)."
  }
  validation {
    condition     = alltrue([for t in values(var.targets) : contains(["mcp_server", "open_api"], t.type)])
    error_message = "targets[*].type must be mcp_server or open_api."
  }
  validation {
    condition = alltrue([for t in values(var.targets) : t.type != "open_api" ? true : (
      t.server_url != null && t.openapi_schema_file != null ? (
        can(regex("^https://", t.server_url)) && fileexists("${local.repo_root}/${t.openapi_schema_file}")
      ) : false
    )])
    error_message = "An open_api target needs an https server_url and an openapi_schema_file that exists (path relative to the repo root)."
  }
  validation {
    condition = alltrue([for t in values(var.targets) : t.type != "mcp_server" ? true : (
      t.endpoint != null && t.mcp_tool_schema_file != null ? (
        can(regex("^https://", t.endpoint)) && fileexists("${local.repo_root}/${t.mcp_tool_schema_file}")
      ) : false
    )])
    error_message = "An mcp_server target needs an https endpoint and an mcp_tool_schema_file that exists (a 3LO target without it waits in CREATE_PENDING_AUTH)."
  }
  validation {
    condition = alltrue(flatten([for t in values(var.targets) : [
      for tool in t.tools : can(regex("^[A-Za-z0-9_-]+$", tool)) && !strcontains(tool, "___")
    ]]))
    error_message = "Tool names must match ^[A-Za-z0-9_-]+$ and must not contain ___."
  }
  validation {
    condition     = alltrue([for t in values(var.targets) : length(t.tools) > 0 && length(t.oauth_scopes) > 0])
    error_message = "Each target needs tools and oauth_scopes."
  }
  validation {
    condition = alltrue(flatten([for t in values(var.targets) : [
      for tool, paths in t.guarded_input_paths : contains(t.tools, tool) && alltrue([for p in paths : startswith(p, "$.")])
    ]]))
    error_message = "guarded_input_paths keys must be tools of the target, and each path must start with $."
  }
  validation {
    condition = alltrue(flatten([for t in values(var.targets) : [
      for tool, paths in t.unmasked_input_paths : contains(t.tools, tool) && alltrue([for p in paths : contains(lookup(t.guarded_input_paths, tool, []), p)])
    ]]))
    error_message = "unmasked_input_paths keys must be tools of the target, and each path must also be in guarded_input_paths of that tool."
  }
  validation {
    condition     = alltrue(flatten([for t in values(var.targets) : [for p in t.output_paths : startswith(p, "$.")]]))
    error_message = "output_paths must start with $."
  }
}

variable "group_access" {
  description = "Okta group name to whole targets and/or per-target tool lists."
  type = map(object({
    targets = optional(list(string), [])
    tools   = optional(map(list(string)), {})
  }))
  validation {
    # The group name enters a Cedar like pattern, so * " and \ are not allowed.
    condition     = alltrue([for g in keys(var.group_access) : can(regex("^[A-Za-z0-9 ._-]+$", g))])
    error_message = "Group names must match ^[A-Za-z0-9 ._-]+$."
  }
  validation {
    condition     = alltrue([for g in values(var.group_access) : length(g.targets) + length(g.tools) > 0])
    error_message = "Each group needs at least one target or tool grant."
  }
  validation {
    condition = alltrue(flatten([for g in values(var.group_access) : concat(
      [for t in g.targets : contains(keys(var.targets), t)],
      [for t, tools in g.tools : contains(keys(var.targets), t) ? alltrue([for tool in tools : contains(var.targets[t].tools, tool)]) : false],
    )]))
    error_message = "Every target and tool in group_access must exist in targets."
  }
}

# ---------- Guardrails ----------

variable "block_entity_types" {
  description = "Restricted tier: SensitiveInformation entity types to block on input and suppress on output."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for e in var.block_entity_types : contains(local.guardrail_entity_types, e)])
    error_message = "block_entity_types must be supported SensitiveInformation categories."
  }
  validation {
    condition     = length(setintersection(var.block_entity_types, var.mask_entity_types)) == 0
    error_message = "An entity type cannot be in both block_entity_types and mask_entity_types."
  }
  validation {
    # Every deployment has a guardrail policy.
    condition     = length(var.block_entity_types) + length(var.mask_entity_types) + length(var.prompt_attack) + length(var.content_filter) > 0 || var.third_party.enabled
    error_message = "Set at least one of block_entity_types, mask_entity_types, prompt_attack, content_filter, or enable third_party."
  }
  validation {
    condition = (
      length(var.block_entity_types) + length(var.mask_entity_types) + length(var.prompt_attack) + length(var.content_filter) == 0
      ? true : contains(local.guardrail_regions, var.region)
    )
    error_message = "Bedrock Guardrails checks in Policy are available only in us-east-1, us-east-2, us-west-2, ap-southeast-2, ap-northeast-1, eu-west-2, eu-north-1."
  }
}

variable "mask_entity_types" {
  description = "Confidential tier: SensitiveInformation entity types to mask with redactInput and redactOutput."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for e in var.mask_entity_types : contains(local.guardrail_entity_types, e)])
    error_message = "mask_entity_types must be supported SensitiveInformation categories."
  }
}

variable "prompt_attack" {
  description = "PromptAttack category to threshold, checked on tool output."
  type        = map(number)
  default     = {}
  validation {
    condition     = alltrue([for k, v in var.prompt_attack : contains(["JAILBREAK", "PROMPT_INJECTION", "PROMPT_LEAKAGE"], k) && contains(local.guardrail_thresholds, v)])
    error_message = "prompt_attack keys must be JAILBREAK, PROMPT_INJECTION or PROMPT_LEAKAGE; thresholds 0, 0.2, 0.4, 0.6, 0.8 or 1."
  }
}

variable "content_filter" {
  description = "ContentFilter category to threshold, checked on tool output."
  type        = map(number)
  default     = {}
  validation {
    condition     = alltrue([for k, v in var.content_filter : contains(["VIOLENCE", "HATE", "SEXUAL", "MISCONDUCT", "INSULTS"], k) && contains(local.guardrail_thresholds, v)])
    error_message = "content_filter keys must be VIOLENCE, HATE, SEXUAL, MISCONDUCT or INSULTS; thresholds 0, 0.2, 0.4, 0.6, 0.8 or 1."
  }
}

variable "third_party" {
  description = "Optional third-party guardrail on the policy engine. condition_template is a Cedar guardrail condition; the generator replaces %CHECK% with <provider_id>::<guardrail_type>([<categories>], [<paths>])."
  type = object({
    enabled              = optional(bool, false)
    provider_id          = optional(string)
    api_key_provider_arn = optional(string)
    api_key_secret_arn   = optional(string)
    url                  = optional(string)
    guardrail_type       = optional(string)
    categories           = optional(list(string), [])
    condition_template   = optional(string)
  })
  default = {}
  validation {
    condition = !var.third_party.enabled ? true : (
      var.third_party.provider_id != null && var.third_party.api_key_provider_arn != null && var.third_party.api_key_secret_arn != null &&
      var.third_party.guardrail_type != null && var.third_party.condition_template != null ? (
        contains(["CheckPoint", "Netskope", "PromptSecurity", "Rubrik", "Zscaler"], var.third_party.provider_id) &&
        startswith(var.third_party.api_key_provider_arn, "arn:aws") &&
        startswith(var.third_party.api_key_secret_arn, "arn:aws") &&
        length(var.third_party.categories) > 0 &&
        strcontains(var.third_party.condition_template, "%CHECK%")
      ) : false
    )
    error_message = "With third_party.enabled: provider_id in CheckPoint, Netskope, PromptSecurity, Rubrik, Zscaler; arn:aws ARNs; guardrail_type; categories; condition_template with %CHECK%."
  }
  validation {
    # UpdatePolicyEngine: https, no port. Only CheckPoint, PromptSecurity and Zscaler have a default URL.
    condition     = var.third_party.url == null ? true : can(regex("^https://[^/:]+(/.*)?$", var.third_party.url))
    error_message = "third_party.url must be an https URL without a port."
  }
}

# ---------- DLP and interceptor ----------

variable "dlp_rule_file" {
  description = "JSON rule file for customer patterns the managed checks do not cover (path relative to the repo root)."
  type        = string
  validation {
    condition = can(jsondecode(file("${local.repo_root}/${var.dlp_rule_file}")).rules) ? (
      length(jsondecode(file("${local.repo_root}/${var.dlp_rule_file}")).rules) > 0 &&
      length(jsondecode(file("${local.repo_root}/${var.dlp_rule_file}")).rules) <= 10 &&
      # can(regexall()) also rejects patterns that RE2 cannot compile.
      alltrue([for r in jsondecode(file("${local.repo_root}/${var.dlp_rule_file}")).rules :
        can(regex("^[A-Za-z0-9_-]{1,128}$", r.name)) && can(regexall(r.pattern, "")) && contains(["Restricted", "Confidential"], try(r.tier, "")) &&
        # The logging module turns each pattern into a CloudWatch custom data identifier.
        can(regex(local.cwl_regex_charset, r.pattern))
      ])
    ) : false
    error_message = "dlp_rule_file must exist and hold {\"rules\": [...]} with 1 to 10 rules, each with name (^[A-Za-z0-9_-]{1,128}$), tier Restricted or Confidential, and a pattern of at most 200 characters that uses only letters, digits, space, _ # = @ / ; , - ' \" ^ $ ? [ ] { } | \\ * + . (CloudWatch custom data identifier rule: no parentheses)."
  }
}

variable "interceptor_timeout_seconds" {
  description = "Interceptor Lambda timeout."
  type        = number
  default     = 10
  validation {
    condition     = var.interceptor_timeout_seconds >= 2 && var.interceptor_timeout_seconds <= 60
    error_message = "interceptor_timeout_seconds must be 2 to 60."
  }
}

# ---------- Logging ----------

variable "log_retention_days" {
  description = "Retention of every log group and of the S3 audit objects."
  type        = number
  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a value that aws_cloudwatch_log_group.retention_in_days accepts (not 0, because S3 expiry uses it)."
  }
}

variable "log_data_identifiers" {
  description = "Extra CloudWatch Logs managed data identifier names to mask in the gateway log group, for example Name. The identifiers of block_entity_types and mask_entity_types are added without this list."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for d in var.log_data_identifiers : can(regex("^[A-Za-z0-9-]+$", d))])
    error_message = "log_data_identifiers must be managed data identifier names, for example EmailAddress."
  }
}

variable "log_entity_patterns" {
  description = "CloudWatch custom data identifier regex for each guarded entity type that has no managed identifier (for example AWS_ACCESS_KEY, PASSWORD). Masked in the gateway log group as GUARDRAIL_<type>."
  type        = map(string)
  default     = {}
  validation {
    condition     = alltrue([for e in local.guarded_entity_types : contains(keys(local.log_identifiers_for_entity), e) || contains(keys(var.log_entity_patterns), e)])
    error_message = "Every entity type in block_entity_types and mask_entity_types needs a CloudWatch identifier. These have no managed identifier, so add a pattern for each to log_entity_patterns: ${join(", ", [for e in local.guarded_entity_types : e if !contains(keys(local.log_identifiers_for_entity), e) && !contains(keys(var.log_entity_patterns), e)])}."
  }
  validation {
    condition     = alltrue([for e, p in var.log_entity_patterns : contains(local.guarded_entity_types, e) && can(regex(local.cwl_regex_charset, p)) && can(regexall(p, ""))])
    error_message = "log_entity_patterns keys must be in block_entity_types or mask_entity_types, and each pattern must be at most 200 characters from the CloudWatch custom identifier set (letters, digits, space, _ # = @ / ; , - ' \" ^ $ ? [ ] { } | \\ * + .; no parentheses)."
  }
  validation {
    condition     = length(var.log_entity_patterns) + length(try(jsondecode(file("${local.repo_root}/${var.dlp_rule_file}")).rules, [])) <= 10
    error_message = "CloudWatch Logs allows 10 custom data identifiers: the rules of dlp_rule_file plus log_entity_patterns must be 10 or fewer."
  }
}

variable "audit_export_s3" {
  description = "true streams a masked copy of the gateway log group through Firehose to an S3 bucket. false (default) keeps the audit log in CloudWatch Logs only. splunk_hec_endpoint also creates Firehose and the bucket (S3 backup)."
  type        = bool
  default     = false
}

variable "splunk_hec_endpoint" {
  description = "Optional Splunk HEC endpoint. Set it to send the audit log through Firehose to Splunk, with the S3 bucket as backup. null: no Splunk."
  type        = string
  default     = null
  validation {
    condition     = var.splunk_hec_endpoint == null ? true : can(regex("^https://", var.splunk_hec_endpoint))
    error_message = "splunk_hec_endpoint must be an https URL."
  }
  validation {
    condition     = var.splunk_hec_endpoint == null ? true : var.splunk_hec_token_secret_arn != null
    error_message = "splunk_hec_token_secret_arn is required when splunk_hec_endpoint is set."
  }
}

variable "splunk_hec_token_secret_arn" {
  description = "Secrets Manager ARN of the Splunk HEC token."
  type        = string
  default     = null
  validation {
    condition     = var.splunk_hec_token_secret_arn == null ? true : can(regex("^arn:aws[a-z-]*:secretsmanager:", var.splunk_hec_token_secret_arn))
    error_message = "splunk_hec_token_secret_arn must be a Secrets Manager ARN."
  }
}

variable "manage_transaction_search" {
  description = "Create the account-level X-Ray trace segment destination. false when Transaction Search is already on."
  type        = bool
  default     = false
}

# ---------- Rate limits ----------

variable "rate_limit_per_user" {
  description = "Limit A: per user (key $.context.jwt.sub, entry *)."
  type = object({
    rate   = number
    period = string
  })
  validation {
    condition     = contains(["second", "minute"], var.rate_limit_per_user.period) && var.rate_limit_per_user.rate >= 0 && var.rate_limit_per_user.rate <= 10000000 && floor(var.rate_limit_per_user.rate) == var.rate_limit_per_user.rate
    error_message = "rate_limit_per_user: period second or minute; rate an integer 0 to 10000000 (0 blocks all traffic)."
  }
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
  validation {
    condition     = alltrue([for v in values(var.rate_limit_per_tool) : contains(["second", "minute"], v.period) && v.rate >= 0 && v.rate <= 10000000 && floor(v.rate) == v.rate])
    error_message = "rate_limit_per_tool: period second or minute; rate an integer 0 to 10000000."
  }
  validation {
    condition     = alltrue([for v in values(var.rate_limit_per_tool) : contains(keys(var.targets), v.target) ? contains(var.targets[v.target].tools, v.tool) : false])
    error_message = "Each rate_limit_per_tool target and tool must exist in targets."
  }
}

# ---------- Network (optional) ----------

variable "enable_private_access" {
  description = "Create the VPC, private subnets and the gateway interface endpoint."
  type        = bool
  default     = false
}

variable "enforce_private_only" {
  description = "Attach a gateway resource policy that denies calls not from our VPC endpoint. Clients must then run in the VPC or a connected network."
  type        = bool
  default     = false
  validation {
    condition     = !var.enforce_private_only || var.enable_private_access
    error_message = "enforce_private_only needs enable_private_access."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR of the network module VPC, /16 to /24. Pick a range that does not overlap a network you connect to the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "enable_waf" {
  description = "Associate the AWS WAF web ACL waf_web_acl_arn with the gateway."
  type        = bool
  default     = false
}

variable "waf_web_acl_arn" {
  description = "REGIONAL AWS WAF web ACL in var.region, used when enable_waf is true. The stack does not create the web ACL."
  type        = string
  default     = null
  validation {
    condition     = !var.enable_waf || var.waf_web_acl_arn != null
    error_message = "enable_waf needs waf_web_acl_arn."
  }
}

# ---------- Client ----------

variable "client_callback_port" {
  description = "Loopback port of the Claude Code helper login callback (Okta redirect URI http://localhost:<port>/callback)."
  type        = number
  validation {
    condition     = var.client_callback_port >= 1024 && var.client_callback_port <= 65535 && floor(var.client_callback_port) == var.client_callback_port
    error_message = "client_callback_port must be an integer 1024 to 65535."
  }
}
