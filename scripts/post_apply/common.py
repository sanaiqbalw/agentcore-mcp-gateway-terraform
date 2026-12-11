# Copyright (c) 2026 Amazon.com and Affiliates.
# SPDX-License-Identifier: Apache-2.0
"""Shared helpers for the post-apply scripts.

Scripts read only `terraform output -json` of the repo-root Terraform module. Terraform computes
those outputs from the same terraform.tfvars, so there is no second tfvars parser.
"""

import json
import subprocess
import sys
import time
from pathlib import Path

import boto3

REPO_ROOT = Path(__file__).resolve().parents[2]


def outputs() -> dict:
    result = subprocess.run(
        ["terraform", f"-chdir={REPO_ROOT}", "output", "-json"],
        check=True,
        capture_output=True,
        text=True,
    )
    values = {name: item["value"] for name, item in json.loads(result.stdout).items()}
    if not values:
        sys.exit("The Terraform root has no outputs. Run terraform apply in the repo root first.")
    return values


def session(out: dict) -> boto3.Session:
    base = boto3.Session(profile_name=out.get("aws_profile"), region_name=out["aws_region"])
    role_arn = out.get("aws_role_arn")
    if not role_arn:
        return base
    creds = base.client("sts").assume_role(RoleArn=role_arn, RoleSessionName="mcpgw-post-apply")["Credentials"]
    return boto3.Session(
        aws_access_key_id=creds["AccessKeyId"],
        aws_secret_access_key=creds["SecretAccessKey"],
        aws_session_token=creds["SessionToken"],
        region_name=out["aws_region"],
    )


def poll(read, done, timeout: float = 300, interval: float = 5):
    """Call read() until done(value) is true. Returns the last value. Exits on timeout."""
    deadline = time.monotonic() + timeout
    while True:
        value = read()
        if done(value):
            return value
        if time.monotonic() > deadline:
            sys.exit(f"Timed out after {timeout} s. Last value: {value}")
        time.sleep(interval)


def run(apply, destroy):
    """Dispatch the apply|destroy subcommand."""
    commands = {"apply": apply, "destroy": destroy}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        sys.exit(f"usage: {Path(sys.argv[0]).name} apply|destroy")
    commands[sys.argv[1]]()
