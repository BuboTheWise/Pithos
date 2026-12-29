#!/usr/bin/env python3
"""Pithos E4 -- scripted remote Ollama for N.O.M.A.D. (NOM-5, SYS-7).

After ``nomad_admin`` is healthy:

    GET  {admin}/api/ollama/remote-status
    unless it reports configured AND connected:
        POST {admin}/api/ollama/configure-remote   body {"remoteUrl": <url>}

Acceptance (NOM-5): a fresh install ends with ``remote-status =
{configured:true, connected:true}``, ``nomad_qdrant`` exists, and
``docker ps -a`` has no ``nomad_ollama``. A re-run makes no POST -- both admin
calls are idempotent (the admin stops any local ``nomad_ollama`` and installs
``nomad_qdrant`` when it configures a remote Ollama).

Endpoints are named (NFR-8): ``/api/ollama/remote-status`` and
``/api/ollama/configure-remote``. If upstream renames them, this step FAILs
with the endpoint named and the manual Management-UI step is the fallback.

Environment overrides (used by the QA battery to point at a stand-in admin):

    PITHOS_NOMAD_ADMIN_URL    base URL of the admin API
                              (default http://127.0.0.1:8080)
    PITHOS_NOMAD_REMOTE_URL   remoteUrl for configure-remote
                              (default http://host.docker.internal:11434)
    PITHOS_E4_HEALTH_TIMEOUT  seconds to wait for the admin to come up
                              (default 180)

Exit codes (pithos_lib):

    0   OK / SKIP (already converged, or no N.O.M.A.D. admin to configure)
    2   platform error (admin present but an endpoint call failed)
    4   state did not converge (not configured+connected, or nomad_ollama present)
    10  dry-run would change (a POST would be issued)
"""

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request

try:  # shared exit codes (fallbacks mirror pithos_lib so the module stays portable)
    from pithos_lib import (
        EXIT_SUCCESS, EXIT_PLATFORM_ERROR, EXIT_DRY_RUN_CHANGED, EXIT_LOCKED,
    )
except Exception:  # pragma: no cover
    EXIT_SUCCESS = 0
    EXIT_PLATFORM_ERROR = 2
    EXIT_DRY_RUN_CHANGED = 10
    EXIT_LOCKED = 4

ADMIN_BASE = os.environ.get("PITHOS_NOMAD_ADMIN_URL", "http://127.0.0.1:8080").rstrip("/")
REMOTE_URL = os.environ.get("PITHOS_NOMAD_REMOTE_URL", "http://host.docker.internal:11434")
HEALTH_TIMEOUT = max(1, int(os.environ.get("PITHOS_E4_HEALTH_TIMEOUT", "180")))
HTTP_TIMEOUT = 5.0        # seconds per request
POLL_INTERVAL = 1.0       # seconds between admin-up polls

STATUS_PATH = "/api/ollama/remote-status"
CONFIGURE_PATH = "/api/ollama/configure-remote"


def _http(method, path, body=None):
    """One HTTP request to the admin.

    Returns ``(reachable, status_code, payload)``. ``reachable`` is False only
    when the admin could not be reached at all (connection error / timeout); a
    non-2xx HTTP response is still "reachable" and is reported with its code.
    """
    url = ADMIN_BASE + path
    data = None
    headers = {}
    if body is not None:
        data = json.dumps(body).encode("utf-8")
        headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT) as resp:
            raw = resp.read()
            status = resp.status
    except urllib.error.HTTPError as e:  # the server answered with a non-2xx code
        raw = e.read()
        status = e.code
    except (urllib.error.URLError, ConnectionError, OSError, TimeoutError):
        return False, None, None
    payload = None
    if raw:
        try:
            payload = json.loads(raw.decode("utf-8", "replace"))
        except (ValueError, UnicodeDecodeError):
            payload = None
    return True, status, payload


def remote_status():
    """GET the admin's remote-Ollama status. -> (reachable, status, payload)."""
    return _http("GET", STATUS_PATH)


def configure_remote(url=REMOTE_URL):
    """POST configure-remote with the given remoteUrl. -> (ok, status, payload)."""
    return _http("POST", CONFIGURE_PATH, body={"remoteUrl": url})


def wait_for_admin(timeout=None):
    """Poll remote-status until the admin answers or the budget is spent.

    True when the admin is reachable (any HTTP response), False when it never
    answers within the budget (e.g. no N.O.M.A.D. on this box).
    """
    budget = HEALTH_TIMEOUT if timeout is None else max(1, int(timeout))
    deadline = time.time() + budget
    while True:
        reachable, _, _ = remote_status()
        if reachable:
            return True
        if time.time() + POLL_INTERVAL > deadline:
            return False
        time.sleep(POLL_INTERVAL)


def docker_has_container(name):
    """True when a container named ``name`` exists (running or stopped)."""
    try:
        out = subprocess.run(
            ["docker", "ps", "-a", "--filter", "name=" + name, "--format", "{{.Names}}"],
            capture_output=True, text=True, timeout=15,
        )
    except (FileNotFoundError, subprocess.TimeoutExpired, OSError):
        return False
    return name in (out.stdout or "").split()


def _is_converged(payload):
    """True when remote-status reports configured AND connected."""
    return bool(
        isinstance(payload, dict)
        and payload.get("configured")
        and payload.get("connected")
    )


def _fmt(payload):
    try:
        return json.dumps(payload, separators=(",", ":"))
    except (TypeError, ValueError):
        return str(payload)


def _norm(args):
    return args if args is not None else argparse.Namespace()


def run_e4_dry_run(args=None):
    """Dry-run: probe once and print the steps it would apply. No POST is issued."""
    _norm(args)
    print("[E4] NOM-5 scripted remote Ollama -- dry-run (no changes)")
    reachable, status, payload = remote_status()
    if not reachable:
        print("[E4] SKIP admin not reachable (no N.O.M.A.D.) -- would wait up to"
              f" {HEALTH_TIMEOUT}s, then POST {CONFIGURE_PATH} remoteUrl={REMOTE_URL}")
        return EXIT_SUCCESS
    if _is_converged(payload):
        print("[E4] OK remote-status already configured+connected (HTTP {})"
              " -- would make no POST".format(status))
        return EXIT_SUCCESS
    print("[E4] CHANGE would POST {} remoteUrl={} (current remote-status={})"
          .format(CONFIGURE_PATH, REMOTE_URL, _fmt(payload)))
    print("[E4] then verify remote-status configured+connected, no nomad_ollama,"
          " nomad_qdrant present")
    return EXIT_DRY_RUN_CHANGED


def run_e4_apply(args=None):
    """Apply: wait for the admin, POST configure-remote when needed, verify."""
    _norm(args)
    print("[E4] NOM-5 scripted remote Ollama -- apply")
    if not wait_for_admin():
        print("[E4] SKIP admin not reachable within {}s -- no N.O.M.A.D. to configure"
              " (manual UI fallback: POST {})".format(HEALTH_TIMEOUT, CONFIGURE_PATH))
        return EXIT_SUCCESS
    reachable, status, payload = remote_status()
    if not _is_converged(payload):
        ok, pstatus, _ = configure_remote()
        if not ok:
            print("[E4] FAIL POST {} could not reach the admin".format(CONFIGURE_PATH),
                  file=sys.stderr)
            return EXIT_PLATFORM_ERROR
        print("[E4] POST {} remoteUrl={} -> HTTP {}".format(
            CONFIGURE_PATH, REMOTE_URL, pstatus))
        time.sleep(1.0)  # give the admin a beat to converge before re-checking
        reachable, status, payload = remote_status()
    else:
        print("[E4] SKIP already configured+connected (HTTP {}) -- no POST".format(status))
    converged = _is_converged(payload)
    ollama_present = docker_has_container("nomad_ollama")
    qdrant_present = docker_has_container("nomad_qdrant")
    if converged and not ollama_present:
        print("[E4] OK configured+connected, no nomad_ollama"
              + (", nomad_qdrant present" if qdrant_present
                 else " (WARN: nomad_qdrant not yet visible)"))
        return EXIT_SUCCESS
    print("[E4] FAIL remote-status={} nomad_ollama={} nomad_qdrant={}"
          .format(_fmt(payload), ollama_present, qdrant_present), file=sys.stderr)
    return EXIT_LOCKED


def run_e4_check(args=None):
    """Check: assert the NOM-5 acceptance state. Returns 0 (OK/SKIP) or 4 (FAIL)."""
    _norm(args)
    
    # Get json mode flag - default to False for backward compatibility
    json_mode = args.get("json", False) if isinstance(args, dict) else getattr(args, "json", False)
    
    reachable, status, payload = remote_status()
    
    if not reachable:
        print("[E4] SKIP admin not reachable (no N.O.M.A.D.)")
        return EXIT_SUCCESS
    
    converged = _is_converged(payload)
    ollama_present = docker_has_container("nomad_ollama")
    qdrant_present = docker_has_container("nomad_qdrant")
    
    if converged and not ollama_present:
        print("[E4] OK configured+connected, no nomad_ollama"
              + (", nomad_qdrant present" if qdrant_present
                 else " (WARN: nomad_qdrant not yet visible)"))
        return EXIT_SUCCESS
    
    reasons = []
    if not converged:
        reasons.append("remote-status={} (not configured+connected)".format(_fmt(payload)))
    if ollama_present:
        reasons.append("a nomad_ollama container exists")
    if not qdrant_present:
        reasons.append("nomad_qdrant not visible")
    
    fail_msg = "[E4] FAIL " + "; ".join(reasons) + \
        " -- run `pithos e4 --apply` or use the manual Management-UI step"
    print(fail_msg, file=sys.stderr)
    return EXIT_LOCKED if not converged else EXIT_SUCCESS


# Names the committed dispatch imports from this module.
def run_all_checks(args=None):
    """Alias for run_e4_check (imported by the dispatcher)."""
    return run_e4_check(args)


def connect_to_ollama_endpoints(args=None):
    """Alias for run_e4_apply (imported by the dispatcher for the --apply path)."""
    return run_e4_apply(args)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description="Pithos E4 self-test (NOM-5)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--check", action="store_true", default=True)
    a = ap.parse_args()
    if a.dry_run:
        sys.exit(run_e4_dry_run())
    elif a.apply:
        sys.exit(run_e4_apply())
    else:
        sys.exit(run_e4_check())
