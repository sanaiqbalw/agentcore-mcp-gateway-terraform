#!/usr/bin/env python3
# Copyright (c) 2026 Amazon.com and Affiliates.
# SPDX-License-Identifier: Apache-2.0
"""Generate the Cedar statements of the stack from the tfvars values.

group_permits(cfg) gives the group permits (modules/policy, definition.cedar).
guardrail_policies(cfg) gives the guardrail statements (modules/guardrails, sent by
scripts/post_apply/guardrail_policies.py in definition.policy).
Both return {name: {"description": ..., "statement": ...}}.

CLI for the Terraform external data source: reads {"config": "<json>"} on stdin and
prints {"permits": "<json>", "guardrails": "<json>"}. Standard library only.
"""
import hashlib
import json
import sys

# API PolicyName is [A-Za-z][A-Za-z0-9_]* with at most 48 characters:
# 20 (prefix) + 1 + 3 (kind) + 1 + 10 (hash) = 35.
PREFIX_MAX = 20
STATEMENT_MAX = 10000


def policy_prefix(name_prefix: str) -> str:
    return name_prefix.replace("-", "_")[:PREFIX_MAX]


def policy_name(name_prefix: str, kind: str, key: str) -> str:
    digest = hashlib.sha1(key.encode()).hexdigest()[:10]
    return f"{policy_prefix(name_prefix)}_{kind}_{digest}"


def granted_tools(cfg: dict) -> dict:
    """{group: {target: sorted tools}}. A whole-target grant expands to every tool of the target."""
    result = {}
    for group, grant in cfg["group_access"].items():
        per_target = {}
        for target in grant.get("targets") or []:
            per_target.setdefault(target, set()).update(cfg["targets"][target]["tools"])
        for target, tools in (grant.get("tools") or {}).items():
            per_target.setdefault(target, set()).update(tools)
        result[group] = {t: sorted(tools) for t, tools in per_target.items()}
    return result


def action_list(pairs) -> str:
    return ", ".join(f'AgentCore::Action::"{t}___{tool}"' for t, tool in sorted(pairs))


def cedar_list(values) -> str:
    return json.dumps(list(values))


def decimal_text(value) -> str:
    text = f"{float(value):.4f}".rstrip("0")
    return text + "0" if text.endswith(".") else text


def checked(statement: str) -> str:
    if len(statement) > STATEMENT_MAX:
        raise ValueError(f"Generated statement has {len(statement)} characters; the API allows {STATEMENT_MAX}. Split the grant.")
    return statement


def group_permits(cfg: dict) -> dict:
    claim = cfg["groups_claim"]
    arn = cfg["gateway_arn"]
    permits = {}
    for group, per_target in granted_tools(cfg).items():
        for target, tools in per_target.items():
            # The quotes around the group stop "jira-read" from matching "jira-read-admin":
            # the array claim arrives as JSON text such as ["jira-read-admin","other"].
            statement = (
                f"permit (principal is AgentCore::OAuthUser, action in [{action_list((target, t) for t in tools)}], "
                f'resource == AgentCore::Gateway::"{arn}") when {{ '
                f'principal.hasTag("sub") && principal.hasTag("email") && principal.hasTag("{claim}") && '
                f'principal.getTag("{claim}") like "*\\"{group}\\"*" }};'
            )
            name = policy_name(cfg["name_prefix"], "p", f"{group}|{target}")
            permits[name] = {"description": f"Permit {group} on {target} (generated)", "statement": checked(statement)}
    return permits


def _guardrail(effect: str, pairs, arn: str, condition: str) -> str:
    return checked(
        f"{effect} (principal, action in [{action_list(pairs)}], "
        f'resource == AgentCore::Gateway::"{arn}") when guardrails {{ {condition} }};'
    )


def _by_paths(items) -> dict:
    """Group (target, tool, paths) by paths, so one policy covers every action with the same paths."""
    groups = {}
    for target, tool, paths in items:
        groups.setdefault(tuple(paths), set()).add((target, tool))
    return groups


def guardrail_policies(cfg: dict) -> dict:
    arn = cfg["gateway_arn"]
    targets = cfg["targets"]
    granted = sorted({(t, tool) for per_target in granted_tools(cfg).values() for t, tools in per_target.items() for tool in tools})
    guarded = [(t, tool, (targets[t].get("guarded_input_paths") or {}).get(tool) or []) for t, tool in granted]
    inputs = _by_paths((t, tool, paths) for t, tool, paths in guarded if paths)
    # unmasked_input_paths stay in the block checks (gbi, gti) but leave redactInput (gmi).
    masked = [
        (t, tool, [p for p in paths if p not in ((targets[t].get("unmasked_input_paths") or {}).get(tool) or [])])
        for t, tool, paths in guarded
    ]
    masked_inputs = _by_paths((t, tool, paths) for t, tool, paths in masked if paths)
    outputs = _by_paths((t, tool, targets[t]["output_paths"]) for t, tool in granted if targets[t].get("output_paths"))

    policies = {}

    def add(kind: str, effect: str, groups: dict, condition_for, threshold=None):
        for paths, pairs in sorted(groups.items()):
            key = json.dumps([kind, list(paths), threshold])
            policies[policy_name(cfg["name_prefix"], kind, key)] = {
                "description": f"Guardrail {kind} (generated)",
                "statement": _guardrail(effect, pairs, arn, condition_for(cedar_list(paths))),
            }

    def sensitive(types):
        # SensitiveInformation has no per-category score; it needs an aggregation.
        return lambda paths: f"BedrockGuardrails::SensitiveInformation({cedar_list(types)}, {paths}).count() > 0"

    block = sorted(cfg.get("block_entity_types") or [])
    mask = sorted(cfg.get("mask_entity_types") or [])
    if block:
        add("gbi", "forbid", inputs, sensitive(block))
        add("gbo", "suppressOutput", outputs, sensitive(block))
    if mask:
        add("gmi", "redactInput", masked_inputs, sensitive(mask))
        add("gmo", "redactOutput", outputs, sensitive(mask))

    for kind, check, thresholds in (
        ("gpa", "PromptAttack", cfg.get("prompt_attack") or {}),
        ("gcf", "ContentFilter", cfg.get("content_filter") or {}),
    ):
        for threshold in sorted(set(thresholds.values())):
            categories = sorted(c for c, t in thresholds.items() if t == threshold)
            add(
                kind,
                "suppressOutput",
                outputs,
                lambda paths, k=check, c=categories, t=threshold: (
                    f"BedrockGuardrails::{k}({cedar_list(c)}, {paths}).maxConfidenceScore().greaterThan(decimal(\"{decimal_text(t)}\"))"
                ),
                threshold=decimal_text(threshold),
            )

    third = cfg.get("third_party") or {}
    if third.get("enabled"):
        def third_party(paths):
            categories = third.get("categories") or []
            args = f"{cedar_list(categories)}, {paths}" if categories else paths
            return third["condition_template"].replace("%CHECK%", f"{third['provider_id']}::{third['guardrail_type']}({args})")
        add("gti", "forbid", inputs, third_party)
        add("gto", "suppressOutput", outputs, third_party)

    return policies


def main() -> None:
    try:
        cfg = json.loads(json.load(sys.stdin)["config"])
        print(json.dumps({
            "permits": json.dumps(group_permits(cfg), sort_keys=True),
            "guardrails": json.dumps(guardrail_policies(cfg), sort_keys=True),
        }))
    except Exception as exc:  # the external data source shows stderr and stops the plan
        print(f"cedar_gen: {type(exc).__name__}: {exc}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
