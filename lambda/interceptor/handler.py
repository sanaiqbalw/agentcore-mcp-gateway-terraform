# Copyright (c) 2026 Amazon.com and Affiliates.
# SPDX-License-Identifier: Apache-2.0
"""DLP interceptor for the MCP gateway (REQUEST and RESPONSE on one Lambda).

Scans tools/call arguments (REQUEST) and tool results (RESPONSE) with the
customer rule file. Restricted matches block the call, Confidential matches are
masked as {RULE_NAME}. Every error blocks the call (fail closed).
Contract: https://docs.aws.amazon.com/bedrock-agentcore/latest/devguide/gateway-interceptors-types.html
"""

import base64
import json
import os
import re

OUTPUT_VERSION = "1.0"
BLOCK_CODE = -32001
MIN_REMAINING_MS = 1000

_rules = None


def load_rules(path=None):
    """Read and compile the rule file once per container. Raises on any defect."""
    global _rules
    if _rules is None:
        with open(path or os.environ.get("RULES_FILE", "rules.json"), encoding="utf-8") as f:
            raw = json.load(f)["rules"]
        if not raw:
            raise ValueError("rule file has no rules")
        compiled = []
        for r in raw:
            if r["tier"] not in ("Restricted", "Confidential"):
                raise ValueError("unknown tier")
            compiled.append((r["name"], r["tier"], re.compile(r["pattern"])))
        _rules = compiled
    return _rules


def jwt_sub(headers):
    """sub of the bearer token, for the log line only. The gateway already verified the token."""
    try:
        auth = next((v for k, v in (headers or {}).items() if k.lower() == "authorization"), "")
        payload = auth.split(" ", 1)[-1].split(".")[1]
        return json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4))).get("sub")
    except (IndexError, ValueError, AttributeError):
        return None


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for v in value.values():
            yield from strings(v)
    elif isinstance(value, list):
        for v in value:
            yield from strings(v)


def mask(value, rules):
    if isinstance(value, str):
        for name, tier, pattern in rules:
            if tier == "Confidential":
                value = pattern.sub("{" + name + "}", value)
        return value
    if isinstance(value, dict):
        return {k: mask(v, rules) for k, v in value.items()}
    if isinstance(value, list):
        return [mask(v, rules) for v in value]
    return value


def scan(value, rules):
    """Return (decision, rule names). Rule names only, never the matched text."""
    hits = {(name, tier) for s in strings(value) for name, tier, pattern in rules if pattern.search(s)}
    restricted = sorted(n for n, t in hits if t == "Restricted")
    if restricted:
        return "block", restricted
    confidential = sorted(n for n, t in hits if t == "Confidential")
    return ("mask", confidential) if confidential else ("pass", [])


def block(request_id, message):
    return {
        "interceptorOutputVersion": OUTPUT_VERSION,
        "mcp": {
            "transformedGatewayResponse": {
                "statusCode": 200,
                "body": {"jsonrpc": "2.0", "id": request_id, "error": {"code": BLOCK_CODE, "message": message}},
            }
        },
    }


def log(**fields):
    print(json.dumps(fields, separators=(",", ":")))


def handler(event, context):
    entry = {"sub": None, "method": None, "tool": None, "phase": None}
    request_id = None
    try:
        mcp = event["mcp"]
        request = mcp["gatewayRequest"]
        body = request["body"]
        response = mcp.get("gatewayResponse")
        phase = "RESPONSE" if response is not None else "REQUEST"
        request_id = body.get("id")
        method = body.get("method")
        params = body.get("params") or {}
        entry.update(
            sub=jwt_sub(request.get("headers")),
            method=method,
            tool=params.get("name") if method == "tools/call" else None,
            phase=phase,
        )
        if event.get("interceptorInputVersion") != "1.0":
            raise ValueError("unsupported interceptorInputVersion")
        # Less than a second left means the scan may not finish and the gateway
        # would see a timeout. Block now instead.
        if context is None or context.get_remaining_time_in_millis() < MIN_REMAINING_MS:
            raise TimeoutError("deadline too close")
        if phase == "RESPONSE" and response.get("isStreamingResponse"):
            raise ValueError("streaming responses are not supported")

        if method != "tools/call":
            decision, names, masked = "pass", [], None
        elif phase == "REQUEST":
            rules = load_rules()
            decision, names = scan(params.get("arguments"), rules)
            masked = {**body, "params": {**params, "arguments": mask(params.get("arguments"), rules)}}
        else:
            rules = load_rules()
            rbody = response.get("body") or {}
            decision, names = scan(rbody.get("result"), rules)
            masked = {**rbody, "result": mask(rbody.get("result"), rules)}

        log(**entry, decision=decision, rules=names)
        if decision == "block":
            return block(request_id, "Blocked by DLP rule " + ", ".join(names))
        if phase == "REQUEST":
            return {
                "interceptorOutputVersion": OUTPUT_VERSION,
                "mcp": {"transformedGatewayRequest": {"body": masked if decision == "mask" else body}},
            }
        return {
            "interceptorOutputVersion": OUTPUT_VERSION,
            "mcp": {
                "transformedGatewayResponse": {
                    "statusCode": response.get("statusCode", 200),
                    "body": masked if decision == "mask" else response.get("body", {}),
                }
            },
        }
    except Exception as exc:  # noqa: BLE001 - any failure must block the call
        # Log the type only: an exception message can quote the scanned value.
        log(**entry, decision="error", rules=[], error=type(exc).__name__)
        return block(request_id if isinstance(request_id, (str, int)) else None, "Blocked: DLP check failed")
