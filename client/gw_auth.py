# Copyright (c) 2026 Amazon.com and Affiliates.
# SPDX-License-Identifier: Apache-2.0
"""Okta sign-in helper for Claude Code. Stdlib only.

Subcommands:
  configure  write client/gw-client.json (non-secret) from the terraform outputs
  login      browser sign-in (Authorization Code with PKCE S256), print the access token
  agent      sign in, keep the token in memory, serve it on a Unix socket, sign in again near expiry
  headers    print {"Authorization": "Bearer ..."} from the agent (Claude Code headersHelper)

No client secret, no refresh token and no access token is written to disk. The helper does no
consent: each user connects Jira once at the managed consent portal URL that the agent prints.
"""
import argparse
import base64
import hashlib
import http.server
import json
import os
import secrets
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse
import urllib.request
import webbrowser
from pathlib import Path

CLIENT_DIR = Path(__file__).resolve().parent
REPO_ROOT = CLIENT_DIR.parent
CONFIG_FILE = CLIENT_DIR / "gw-client.json"
LOGIN_TIMEOUT_SECONDS = 300
# Sign in again this long before the token expires, so headers never hands out a dying token.
REFRESH_MARGIN_SECONDS = 120
RETRY_SECONDS = 30
# Each failed sign-in doubles the wait, so a closed tab does not reopen every 30 s.
MAX_RETRY_SECONDS = 600
# Claude Code gives up on a headersHelper after 10 seconds.
HEADERS_TIMEOUT_SECONDS = 5
CALLBACK_PATH = "/callback"
PAGE = b"<!doctype html><title>Signed in</title><p>Sign-in finished. You can close this window.</p>"


def log(message: str) -> None:
    print(message, file=sys.stderr, flush=True)


def terraform_outputs() -> dict:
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


def client_config(gateway: dict, portal: dict) -> dict:
    okta = gateway["okta_client"]
    return {
        "gateway_url": gateway["gateway_url"],
        "portal_url": portal["portal_url"],
        "okta_discovery_url": okta["discovery_url"],
        "okta_client_id": okta["client_id"],
        "scopes": okta["scopes"],
        "callback_port": okta["callback_port"],
    }


def load_config() -> dict:
    if not CONFIG_FILE.exists():
        sys.exit(f"{CONFIG_FILE} not found. Run: python3 {Path(__file__).name} configure")
    return json.loads(CONFIG_FILE.read_text())


def redirect_uri(port: int) -> str:
    return f"http://localhost:{port}{CALLBACK_PATH}"


def pkce_pair() -> tuple:
    """RFC 7636: 43 to 128 unreserved characters, challenge = BASE64URL(SHA256(verifier)) without padding."""
    verifier = secrets.token_urlsafe(64)
    digest = hashlib.sha256(verifier.encode("ascii")).digest()
    return verifier, base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")


def discover(discovery_url: str) -> dict:
    with urllib.request.urlopen(discovery_url, timeout=15) as response:
        doc = json.load(response)
    endpoints = {key: doc[key] for key in ("authorization_endpoint", "token_endpoint")}
    for url in endpoints.values():
        if not url.startswith("https://"):
            sys.exit(f"Okta endpoint is not https: {url}")
    return endpoints


def authorize_url(endpoint: str, cfg: dict, challenge: str, state: str, prompt: str = None) -> str:
    query = {
        "response_type": "code",
        "client_id": cfg["okta_client_id"],
        "redirect_uri": redirect_uri(cfg["callback_port"]),
        "scope": " ".join(cfg["scopes"]),
        "state": state,
        "code_challenge": challenge,
        "code_challenge_method": "S256",
    }
    if prompt:
        query["prompt"] = prompt
    return f"{endpoint}?{urllib.parse.urlencode(query)}"


def parse_callback(path: str, expected_state: str) -> str:
    """Return the authorization code. Raise ValueError on a wrong path, an Okta error or a state mismatch."""
    url = urllib.parse.urlsplit(path)
    if url.path != CALLBACK_PATH:
        raise ValueError(f"unexpected path {url.path}")
    query = urllib.parse.parse_qs(url.query)
    if "error" in query:
        raise ValueError(f"Okta returned {query['error'][0]}")
    state = query.get("state", [""])[0]
    if not secrets.compare_digest(state, expected_state):
        raise ValueError("state does not match")
    code = query.get("code", [""])[0]
    if not code:
        raise ValueError("no code in the callback")
    return code


def wait_for_code(port: int, expected_state: str, timeout: float = LOGIN_TIMEOUT_SECONDS) -> str:
    outcome = {}

    class Callback(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            try:
                outcome["code"] = parse_callback(self.path, expected_state)
            except ValueError as error:
                outcome.setdefault("error", str(error))
            # Static page only: nothing from the query is echoed back.
            self.send_response(200 if "code" in outcome else 400)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(PAGE if "code" in outcome else b"<!doctype html><p>Sign-in failed. See the terminal.</p>")

        def log_message(self, *args):
            pass

    # Loopback only: the callback carries the authorization code.
    server = http.server.HTTPServer(("127.0.0.1", port), Callback)
    server.timeout = 1
    deadline = time.monotonic() + timeout
    try:
        while not outcome and time.monotonic() < deadline:
            server.handle_request()
    finally:
        server.server_close()
    if "code" in outcome:
        return outcome["code"]
    raise RuntimeError(outcome.get("error", f"no sign-in within {int(timeout)} s"))


def exchange_code(token_endpoint: str, cfg: dict, code: str, verifier: str) -> dict:
    form = urllib.parse.urlencode({
        "grant_type": "authorization_code",
        "client_id": cfg["okta_client_id"],
        "code": code,
        "redirect_uri": redirect_uri(cfg["callback_port"]),
        "code_verifier": verifier,
    }).encode("ascii")
    request = urllib.request.Request(
        token_endpoint, data=form, headers={"Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"}
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        body = json.load(response)
    return {"access_token": body["access_token"], "expires_at": time.time() + int(body.get("expires_in", 0))}


def login(cfg: dict, prompt: str = None) -> dict:
    endpoints = discover(cfg["okta_discovery_url"])
    verifier, challenge = pkce_pair()
    state = secrets.token_urlsafe(32)
    url = authorize_url(endpoints["authorization_endpoint"], cfg, challenge, state, prompt)
    log(f"Sign in with Okta in the browser. If no browser opens, open this URL:\n{url}")
    webbrowser.open(url)
    code = wait_for_code(cfg["callback_port"], state)
    return exchange_code(endpoints["token_endpoint"], cfg, code, verifier)


def socket_path() -> Path:
    return Path(tempfile.gettempdir()) / f"mcpgw-gw-auth-{os.getuid()}" / "agent.sock"


def private_dir(path: Path) -> None:
    """Create the socket directory 0700 and refuse one that another user owns or that others can open."""
    path.mkdir(mode=0o700, exist_ok=True)
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        sys.exit(f"{path} must be a directory owned by you with mode 0700.")


def header_json(token: str) -> str:
    return json.dumps({"Authorization": f"Bearer {token}"})


def token_reply(current: dict, now: float) -> dict:
    if not current or current["expires_at"] <= now:
        return {"error": "no valid token; the agent is signing in again"}
    return {"access_token": current["access_token"], "expires_at": current["expires_at"]}


def retry_delay(failures: int) -> int:
    return min(RETRY_SECONDS * 2 ** failures, MAX_RETRY_SECONDS)


def agent(cfg: dict) -> None:
    path = socket_path()
    private_dir(path.parent)
    if path.exists():
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as probe:
                probe.connect(str(path))
            sys.exit("An agent is already running.")
        except ConnectionRefusedError:
            path.unlink()
    lock = threading.Lock()
    current = login(cfg)
    log(f"Signed in. Connect Jira once at {cfg['portal_url']} before the first Jira call.")

    def refresh():
        nonlocal current
        failures = 0
        while True:
            with lock:
                wait = current["expires_at"] - REFRESH_MARGIN_SECONDS - time.time()
            time.sleep(max(wait, retry_delay(failures)))
            try:
                token = login(cfg)
            except Exception as error:  # keep serving the old token until it expires, then retry
                failures += 1
                log(f"Sign-in again failed ({type(error).__name__}). Retry in {retry_delay(failures)} s.")
                continue
            failures = 0
            with lock:
                current = token
            log("Signed in again.")

    threading.Thread(target=refresh, daemon=True).start()
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        server.bind(str(path))
        os.chmod(path, 0o600)
        server.listen(8)
        log(f"Agent ready on {path}. Stop with Ctrl-C.")
        try:
            while True:
                conn, _ = server.accept()
                with conn, lock:
                    conn.sendall(json.dumps(token_reply(current, time.time())).encode())
        except KeyboardInterrupt:
            pass
        finally:
            path.unlink(missing_ok=True)


def read_agent(path: Path, timeout: float = HEADERS_TIMEOUT_SECONDS) -> dict:
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
        conn.settimeout(timeout)
        conn.connect(str(path))
        data = b""
        while chunk := conn.recv(65536):
            data += chunk
    return json.loads(data)


def headers() -> None:
    try:
        reply = read_agent(socket_path())
    except (OSError, ValueError):
        sys.exit(f"No agent. Start it in a terminal: python3 {Path(__file__).resolve()} agent")
    if "access_token" not in reply:
        sys.exit(reply.get("error", "agent returned no token"))
    print(header_json(reply["access_token"]))


def configure() -> None:
    out = terraform_outputs()
    cfg = client_config(out, out)
    CONFIG_FILE.write_text(json.dumps(cfg, indent=2) + "\n")
    log(f"Wrote {CONFIG_FILE}. In Okta, the SPA app needs the sign-in redirect URI {redirect_uri(cfg['callback_port'])}.")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("configure")
    login_parser = sub.add_parser("login")
    # To sign in as another user, prompt=login stops Okta from reusing the browser session.
    login_parser.add_argument("--prompt", choices=["login"])
    sub.add_parser("agent")
    sub.add_parser("headers")
    args = parser.parse_args()
    if args.command == "configure":
        configure()
    elif args.command == "login":
        print(login(load_config(), args.prompt)["access_token"])
    elif args.command == "agent":
        agent(load_config())
    else:
        headers()


if __name__ == "__main__":
    main()
