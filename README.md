<!-- Copyright (c) 2026 Amazon.com and Affiliates. -->
<!-- SPDX-License-Identifier: CC-BY-4.0 -->
# MCP gateway for Jira on Amazon Bedrock AgentCore

## 1. What it builds

| Part | What it does | Change it in |
|---|---|---|
| Okta inbound auth | The gateway accepts only access tokens from your Okta authorization server (issuer, audience, client IDs). | `okta_*` inputs in [terraform.tfvars.example](terraform.tfvars.example), [modules/gateway-inbound-auth](modules/gateway-inbound-auth/) |
| Jira target, outbound 3LO | The gateway calls Jira as the signed-in user. Each user gives consent once in the AgentCore consent portal. | `targets` and `atlassian_*` inputs in [terraform.tfvars.example](terraform.tfvars.example), tool schema [targets/](targets/), [modules/jira-target-outbound-auth](modules/jira-target-outbound-auth/), [modules/consent-portal](modules/consent-portal/) |
| Cedar group policies | Each Okta group gets a set of tools. No permit means deny. | `group_access` in [terraform.tfvars.example](terraform.tfvars.example), generator [tools/cedar_gen.py](tools/cedar_gen.py), [modules/policy](modules/policy/) |
| Guardrails | Bedrock Guardrails checks in AgentCore Policy block or mask sensitive data and block prompt attacks. | `block_entity_types`, `mask_entity_types`, `prompt_attack`, `content_filter` in [terraform.tfvars.example](terraform.tfvars.example), [modules/guardrails](modules/guardrails/), [scripts/post_apply/](scripts/post_apply/) |
| DLP interceptor | A Lambda function checks tool requests and results against your own patterns. Restricted blocks, Confidential masks. | Patterns [rules/](rules/), code [lambda/interceptor/](lambda/interceptor/) |
| Rate limits | Requests per user and per tool. | `rate_limit_per_user`, `rate_limit_per_tool` in [terraform.tfvars.example](terraform.tfvars.example), [scripts/post_apply/](scripts/post_apply/) |
| Logs | CloudWatch Logs with a KMS key and masking of sensitive data. | `log_*` inputs in [terraform.tfvars.example](terraform.tfvars.example), [modules/logging](modules/logging/) |
| Private access (optional, off) | VPC endpoint for the gateway, a resource policy that allows only that endpoint, optional WAF. | `enable_private_access`, `enforce_private_only`, `waf_web_acl_arn` in [terraform.tfvars.example](terraform.tfvars.example), [modules/network](modules/network/) |

All modules are wired in [main.tf](main.tf).

![Architecture](docs/architecture.png)

## 2. Before you start

Tools: Terraform 1.11 or later, Python 3.13 or later, AWS CLI v2, Claude Code.

Built and tested with free plans: an Okta Integrator Free Plan tenant and an Atlassian Cloud Free plan site with Jira. Paid plans work the same way.

- [ ] [AgentCore Gateway inbound auth with Okta](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/identity-idp-okta.html)
  - App 1 (Claude Code): native or SPA app, Authorization Code and Refresh Token, PKCE, no client secret. Sign-in redirect URI: `http://localhost:<client_callback_port>/callback`.
  - App 2 (consent portal): web app with a client secret. You set its sign-in redirect URI after the deploy.
  - Put the client IDs of both apps in `okta_allowed_client_ids`. Assign the test users to both apps.
- [ ] [Okta custom authorization server](https://developer.okta.com/docs/concepts/auth-servers/)
  - Its metadata URI goes in `okta_discovery_url`. Its audience goes in `okta_allowed_audience`.
- [ ] [Okta custom claims, including groups](https://developer.okta.com/docs/guides/customize-tokens-groups-claim/main/)
  - Access token claim `client_id` = `app.clientId`. Okta puts the client in `cid`, and the gateway reads `client_id`.
  - Access token claim `email` = `user.email`.
  - Access token groups claim with a group filter. Its name goes in `okta_groups_claim`.
- [ ] [Okta access policies](https://developer.okta.com/docs/guides/configure-access-policy/main/)
  - Access token lifetime: 15 minutes or less. A user removed from a group then loses access at the next token.
  - The rule must allow App 1 and App 2 with Authorization Code and Refresh Token.
- [ ] [Atlassian OAuth 2.0 (3LO) apps](https://developer.atlassian.com/cloud/jira/platform/oauth-2-3lo-apps/)
  - Scopes: `read:jira-work`, `write:jira-work`, `read:jira-user`.
  - Distribution: set Sharing on, so that other users can give consent.
  - Each user needs their own Atlassian account with Jira access.
- [ ] [AgentCore Atlassian credential provider](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/identity-idp-atlassian.html)
  - The stack creates the provider. You paste its `callback_url` into the Atlassian app after the deploy.
- [ ] [AgentCore consent portal](https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/identity-consent-portal.html)
  - The stack creates the portal and its execution role. App 2 is its Okta sign-in.
- [ ] [Claude Code MCP OAuth](https://code.claude.com/docs/en/mcp) and [Claude Code managed MCP](https://code.claude.com/docs/en/managed-mcp)
  - See section 6 for the exact configuration.

Store the App 2 secret and the Atlassian app secret in Secrets Manager as `{"clientSecret":"..."}`. The command reads the secret from the prompt, so it is not in the shell history:

```bash
aws secretsmanager create-secret --name <name_prefix>/okta-portal \
  --secret-string "$(read -rs s && printf '{"clientSecret":"%s"}' "$s")" \
  --profile <profile> --region <region>
aws secretsmanager create-secret --name <name_prefix>/atlassian-oauth \
  --secret-string "$(read -rs s && printf '{"clientSecret":"%s"}' "$s")" \
  --profile <profile> --region <region>
```

## 3. Configure

```bash
cp terraform.tfvars.example terraform.tfvars
```

Set these inputs in `terraform.tfvars`:

| Input | Where the value comes from |
|---|---|
| `account_id`, `region` | Your AWS account and Region. |
| `aws_profile` or `aws_role_arn` | Your AWS CLI profile, or a role to assume. |
| `name_prefix` | A short name for all resources. Use the same name in the secret names. |
| `okta_discovery_url`, `okta_allowed_audience` | Okta custom authorization server. |
| `okta_spa_client_id`, `okta_portal_client_id`, `okta_allowed_client_ids` | App 1 and App 2 client IDs. |
| `okta_portal_client_secret_arn` | ARN from the `okta-portal` secret command. |
| `okta_groups_claim` | Name of the groups claim. |
| `atlassian_site_url` | `https://<site>.atlassian.net`. |
| `atlassian_client_id`, `atlassian_client_secret_arn` | Atlassian app settings, and the ARN from the `atlassian-oauth` secret command. |
| `targets.jira.server_url` | Replace the zeros with your Atlassian cloud ID (`https://<site>.atlassian.net/_edge/tenant_info`). |
| `group_access` | Use your Okta group names as the keys. |

All other inputs have a working default in the example. Keep `policy_mode = "LOG_ONLY"` for the first deploy.

## 4. Deploy

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
aws sso login --profile <profile>   # or any other way to get AWS credentials
terraform init
terraform apply
.venv/bin/python scripts/post_apply/guardrail_policies.py apply
.venv/bin/python scripts/post_apply/rate_limits.py apply
```

The repo root is one Terraform root module. It calls the 9 modules in `modules/`. The 2 post-apply scripts read `terraform output -json` of the repo root. `terraform output` shows `gateway_url`, `portal_url`, `portal_callback_url` and `callback_url` (null when you reuse an Atlassian provider).

If the consent portal create still fails with "Execution role is not assumable", run `terraform apply` again.

Then do 2 manual steps:

1. In Okta App 2, set the sign-in redirect URI to `portal_callback_url` (`terraform output -raw portal_callback_url`).
2. If `callback_url` is not null, paste it into the Atlassian app (Authorization, OAuth 2.0 (3LO), Callback URL). Get it with `terraform output -raw callback_url`. Each new credential provider has its own callback URL, so do this again after every new deploy. If you skip it, Atlassian shows "redirect_uri is not registered for client" after Accept.

Make sure that there are no changes: `terraform plan` must show "No changes".

## 5. Connect Jira, once per user

1. Open `portal_url` in a private browser window.
2. Sign in with Okta.
3. Select Connect.
4. Sign in to Atlassian as the same person. Type the email address. Do not use a saved account.
5. Select Accept.

Warning: the portal has no Disconnect. You cannot undo a consent made with the wrong Atlassian account for that user.

## 6. Add the gateway to Claude Code

**Option A: built-in OAuth.** Put this in `.mcp.json` in the project. For a fleet (for example with Jamf), put it in `/Library/Application Support/ClaudeCode/managed-mcp.json`.

```json
{
  "mcpServers": {
    "mcpgw": {
      "type": "http",
      "url": "<gateway_url>",
      "oauth": {
        "clientId": "<app1-client-id>",
        "callbackPort": 8765,
        "authServerMetadataUrl": "<okta_discovery_url>",
        "scopes": "openid"
      }
    }
  }
}
```

`callbackPort` is `client_callback_port`. Keep `scopes`: the gateway advertises no scopes, so Claude Code would ask Okta for every scope, and Okta rejects the request.

Run `claude`, then `/mcp`, select `mcpgw`, and select Authenticate.

**Option B: sign-in helper (verified).** Run each command in the repo:

```bash
python3 client/gw_auth.py configure   # writes client/gw-client.json from the Terraform outputs
python3 client/gw_auth.py agent       # keep it running; it signs in and refreshes the token
```

Then use the `headersHelper` entry from `client/claude-mcp.example.json` in `.mcp.json`. Set `url` to `gateway_url` and use the absolute path of `client/gw_auth.py`.

## 7. Try it with different users

Use one Okta user per row. Each user connects Jira first (section 5). To change user, sign out of Okta in the browser, then authenticate again in Claude Code.

| Okta user | Ask Claude | LOG_ONLY | ENFORCE |
|---|---|---|---|
| In `mcp-jira-write` | "Who am I in Jira?", "List issues in project `<KEY>`", "Create an issue in `<KEY>` titled test" | All work. | All work. |
| In `mcp-jira-read` | The same 3 questions | All work. The log shows a deny decision for the create. | Who am I and List work. Create is blocked. |
| In no group of `group_access` | The same 3 questions | All work. The log shows deny decisions. | Claude sees no tools. |

To switch to ENFORCE, set `policy_mode = "ENFORCE"` in `terraform.tfvars` and run `terraform apply`. Only the policy mode of the gateway changes.

## 8. Remove

```bash
.venv/bin/python scripts/post_apply/rate_limits.py destroy
.venv/bin/python scripts/post_apply/guardrail_policies.py destroy
terraform destroy
```

With `audit_export_s3 = true`, empty the audit bucket first, or the destroy fails.
