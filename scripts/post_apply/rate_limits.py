# Copyright (c) 2026 Amazon.com and Affiliates.
# SPDX-License-Identifier: Apache-2.0
"""Put the gateway rate limits (per user, per tool) after `terraform apply` in the repo root.

aws 6.75.0 has no gateway rate-limit resource. The script reads only the root outputs
and never calls UpdateGateway. Rate limits fail open, so they are not a security control.

usage: rate_limits.py apply|destroy
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import common  # noqa: E402


def list_limits(client, gateway_id: str) -> list:
    limits, token = [], None
    while True:
        page = client.list_gateway_rate_limits(gatewayIdentifier=gateway_id, maxResults=100, **({"nextToken": token} if token else {}))
        limits += page.get("rateLimits", [])
        token = page.get("nextToken")
        if not token:
            return limits


def client_for(out: dict):
    return common.session(out).client("bedrock-agentcore-control")


def apply() -> None:
    out = common.outputs()
    client, gateway_id = client_for(out), out["gateway_id"]
    client.batch_put_gateway_rate_limits(gatewayIdentifier=gateway_id, rateLimits=out["rate_limits"])
    wanted = {limit["rateLimitId"] for limit in out["rate_limits"]}
    common.poll(
        lambda: list_limits(client, gateway_id),
        lambda found: wanted <= {l["rateLimitId"] for l in found if l["status"] == "ACTIVE"},
    )
    # botocore 1.44.22 documents the rateLimits member as "replaces all existing rate limits"
    # and the operation as an upsert by rateLimitId. Deleting what is not in the set is
    # correct under both readings, so a limit removed from tfvars leaves the gateway.
    stale = sorted({l["rateLimitId"] for l in list_limits(client, gateway_id)} - wanted)
    for rate_limit_id in stale:
        client.delete_gateway_rate_limit(gatewayIdentifier=gateway_id, rateLimitId=rate_limit_id)
    limits = common.poll(
        lambda: list_limits(client, gateway_id),
        lambda found: {l["rateLimitId"] for l in found} == wanted,
    )
    if stale:
        print(f"rate limits not in tfvars, deleted: {', '.join(stale)}")
    for limit in sorted(limits, key=lambda l: l["rateLimitId"]):
        print(f"{limit['rateLimitId']}: {limit['status']}, keys {limit['dimensionKeys']}, {len(limit['entries'])} entries")


def destroy() -> None:
    out = common.outputs()
    client, gateway_id = client_for(out), out["gateway_id"]
    # BatchPutGatewayRateLimits needs at least one limit, so it cannot clear the set.
    ids = [limit["rateLimitId"] for limit in list_limits(client, gateway_id)]
    for rate_limit_id in ids:
        client.delete_gateway_rate_limit(gatewayIdentifier=gateway_id, rateLimitId=rate_limit_id)
    common.poll(lambda: list_limits(client, gateway_id), lambda found: not found)
    print(f"rate limits: {len(ids)} deleted")


if __name__ == "__main__":
    common.run(apply, destroy)
