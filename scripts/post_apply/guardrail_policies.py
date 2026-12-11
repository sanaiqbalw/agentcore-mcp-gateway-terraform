# Copyright (c) 2026 Amazon.com and Affiliates.
# SPDX-License-Identifier: Apache-2.0
"""Create, update and delete the guardrail policies, and register the third-party provider.

aws 6.75.0 cannot write definition.policy or the policy engine provider configuration,
so this script does it after `terraform apply` in the repo root. It reads only
the root outputs. It touches only policies whose name starts with
policy_name_prefix, so the Terraform permits of modules/policy never change.

usage: guardrail_policies.py apply|destroy
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common  # noqa: E402

FAILED = ("CREATE_FAILED", "UPDATE_FAILED", "DELETE_FAILED")
# The default FAIL_ON_ANY_FINDINGS reads a guardrail-only forbid as unconditional and refuses it.
VALIDATION_MODE = "IGNORE_ALL_FINDINGS"


def list_ours(client, engine_id: str, prefix: str) -> dict:
    """{name: {"policyId": ..., "statement": ...}} for the policies with our prefix."""
    found, token = {}, None
    while True:
        page = client.list_policies(policyEngineId=engine_id, maxResults=100, **({"nextToken": token} if token else {}))
        for p in page.get("policies", []):
            if p["name"].startswith(prefix):
                found[p["name"]] = {"policyId": p["policyId"], "statement": p.get("definition", {}).get("policy", {}).get("statement")}
        token = page.get("nextToken")
        if not token:
            return found


def plan(desired: dict, existing: dict) -> tuple:
    """(names to create, [(name, policyId)] to update, [policyId] to delete)."""
    creates = sorted(n for n in desired if n not in existing)
    updates = sorted((n, existing[n]["policyId"]) for n in desired if n in existing and existing[n]["statement"] != desired[n]["statement"])
    deletes = sorted(p["policyId"] for n, p in existing.items() if n not in desired)
    return creates, updates, deletes


def wait_policy(client, engine_id: str, policy_id: str) -> None:
    policy = common.poll(
        lambda: client.get_policy(policyEngineId=engine_id, policyId=policy_id),
        lambda p: p["status"] == "ACTIVE" or p["status"] in FAILED,
    )
    if policy["status"] in FAILED:
        sys.exit(f"Policy {policy['name']} is {policy['status']}: {policy.get('statusReasons')}")


def wait_deleted(client, engine_id: str, policy_id: str) -> None:
    def read():
        try:
            return client.get_policy(policyEngineId=engine_id, policyId=policy_id)
        except client.exceptions.ResourceNotFoundException:
            return None

    policy = common.poll(read, lambda p: p is None or p["status"] == "DELETE_FAILED")
    if policy is not None:
        sys.exit(f"Policy {policy['name']} is DELETE_FAILED: {policy.get('statusReasons')}")


def wait_engine(client, engine_id: str) -> dict:
    engine = common.poll(
        lambda: client.get_policy_engine(policyEngineId=engine_id),
        lambda e: e["status"] == "ACTIVE" or e["status"] in FAILED,
    )
    if engine["status"] in FAILED:
        # The service tests the API key when it registers the provider.
        sys.exit(f"Policy engine {engine_id} is {engine['status']}: {engine.get('statusReasons')}")
    return engine


def provider_config(third: dict) -> dict:
    config = {"credentialProvider": {"apiKey": {"arn": third["api_key_provider_arn"]}}}
    if third.get("url"):
        config["url"] = {"optionalValue": third["url"]}
    return {"providerConfiguration": config}


def register_provider(client, engine_id: str, third: dict) -> None:
    current = wait_engine(client, engine_id).get("policyInformationProviderConfiguration", {}).get(third["provider_id"])
    if current and current.get("credentialProvider", {}).get("apiKey", {}).get("arn") == third["api_key_provider_arn"] and (
        not third.get("url") or current.get("url") == third["url"]
    ):
        return
    # Only the providers named in the map change, so other providers stay registered.
    client.update_policy_engine(policyEngineId=engine_id, policyInformationProviderConfiguration={third["provider_id"]: provider_config(third)})
    wait_engine(client, engine_id)
    print(f"registered third-party provider {third['provider_id']}")


def deregister_provider(client, engine_id: str, provider_id: str) -> None:
    if provider_id not in wait_engine(client, engine_id).get("policyInformationProviderConfiguration", {}):
        return
    client.update_policy_engine(policyEngineId=engine_id, policyInformationProviderConfiguration={provider_id: {}})
    wait_engine(client, engine_id)
    print(f"deregistered third-party provider {provider_id}")


def delete_all(client, engine_id: str, policy_ids) -> None:
    for policy_id in policy_ids:
        client.delete_policy(policyEngineId=engine_id, policyId=policy_id)
    for policy_id in policy_ids:
        wait_deleted(client, engine_id, policy_id)


def client_for(out: dict):
    return common.session(out).client("bedrock-agentcore-control")


def apply() -> None:
    out = common.outputs()
    client, engine_id, desired = client_for(out), out["policy_engine_id"], out["guardrail_policies"]
    third = out["third_party"]
    # The provider must be registered before a policy that calls it, or validation fails.
    if third["enabled"]:
        register_provider(client, engine_id, third)

    creates, updates, deletes = plan(desired, list_ours(client, engine_id, out["policy_name_prefix"]))
    for name in creates:
        policy = client.create_policy(
            policyEngineId=engine_id,
            name=name,
            description=desired[name]["description"],
            definition={"policy": {"statement": desired[name]["statement"]}},
            validationMode=VALIDATION_MODE,
        )
        wait_policy(client, engine_id, policy["policyId"])
    for name, policy_id in updates:
        client.update_policy(
            policyEngineId=engine_id,
            policyId=policy_id,
            definition={"policy": {"statement": desired[name]["statement"]}},
            validationMode=VALIDATION_MODE,
        )
        wait_policy(client, engine_id, policy_id)
    delete_all(client, engine_id, deletes)
    print(f"guardrail policies: {len(creates)} created, {len(updates)} updated, {len(deletes)} deleted, {len(desired)} desired")


def destroy() -> None:
    out = common.outputs()
    client, engine_id = client_for(out), out["policy_engine_id"]
    ours = list_ours(client, engine_id, out["policy_name_prefix"])
    # A provider that a policy still calls cannot be removed (ConflictException).
    delete_all(client, engine_id, sorted(p["policyId"] for p in ours.values()))
    print(f"guardrail policies: {len(ours)} deleted")
    if out["third_party"]["enabled"]:
        deregister_provider(client, engine_id, out["third_party"]["provider_id"])


if __name__ == "__main__":
    common.run(apply, destroy)
