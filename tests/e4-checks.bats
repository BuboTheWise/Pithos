#!/usr/bin/env bats
# E4 (NOM-5) -- scripted remote Ollama for N.O.M.A.D. (CLI-SPEC.md NOM-5, SYS-7).
# Subcommand-level checks; the exit-code functional proof lives in
# tests/e4-qa-battery.sh (stand-in admin). Mirrors tests/e3-checks.bats.
#
#   NOM-5: a fresh install ends with remote-status = {configured:true,
#   connected:true}, nomad_qdrant exists, and docker ps -a has no nomad_ollama.
#   A re-run makes no POST (both admin calls are idempotent).

BIN="bin/pithos"
E4="bin/pithos_e4_checks.py"

setup() {
  cd "${BATS_TEST_DIRNAME}/.."
}

# --- subcommand + flags ------------------------------------------------------

@test "E4.a: e4 subcommand exists and is executable" {
  [[ -x "$BIN" ]]
  run python3 "$BIN" e4 --help
  assert_status 0
  assert [[ "$output" == *"configure-remote"* ]]
}

@test "E4.b: e4 --dry-run flag is present" {
  run python3 "$BIN" e4 --help
  assert_status 0
  assert [[ "$output" == *"--dry-run"* ]]
}

@test "E4.c: e4 --apply flag is present" {
  run python3 "$BIN" e4 --help
  assert_status 0
  assert [[ "$output" == *"--apply"* ]]
}

@test "E4.d: e4 --check flag is present" {
  run python3 "$BIN" e4 --help
  assert_status 0
  assert [[ "$output" == *"--check"* ]]
}

@test "E4.e: dry-run does not crash without an admin (SKIP, exit 0)" {
  run env PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:1 python3 "$BIN" e4 --dry-run
  assert_status 0
  assert [[ "$output" == *SKIP* ]]
}

# --- module ---------------------------------------------------------------

@test "E4.f: module imports successfully" {
  run python3 -c "import sys; sys.path.insert(0, 'bin'); import pithos_e4_checks"
  assert_status 0
}

@test "E4.g: module exposes all required entrypoints" {
  run python3 -c "import sys; sys.path.insert(0,'bin'); import pithos_e4_checks as m; \
assert all(hasattr(m,f) for f in ('run_e4_check','run_e4_apply','connect_to_ollama_endpoints','run_all_checks','run_e4_dry_run'))"
  assert_status 0
}

@test "E4.h: module compiles cleanly" {
  run python3 -m py_compile "$E4"
  assert_status 0
}

@test "E4.i: bin/pithos is valid Python" {
  run python3 -m py_compile "$BIN"
  assert_status 0
}

# --- dispatch wiring --------------------------------------------------------

@test "E4.j: dispatch routes e4 to the e4 module" {
  grep -q 'args.command == "e4"' "$BIN"
  grep -q 'run_e4_dry_run' "$BIN"
  grep -q 'connect_to_ollama_endpoints' "$BIN"
  grep -q 'run_all_checks' "$BIN"
}

@test "E4.k: e4 subparser registered in bin/pithos" {
  grep -q 'add_parser("e4"\|add_parser(.e4.)' "$BIN"
}

# --- named endpoints (NFR-8) ----------------------------------------------

@test "E4.l: named endpoints present (remote-status, configure-remote)" {
  grep -q "remote-status" "$E4"
  grep -q "configure-remote" "$E4"
}

@test "E4.m: remoteUrl defaults to host.docker.internal (no LAN IP)" {
  grep -q "host.docker.internal" "$E4"
}

# --- acceptance semantics ---------------------------------------------------

@test "E4.n: check FAILs (exit 4) when admin present but not converged" {
  # start a minimal admin that always reports configured:false
  run bash -c '
    (python3 - <<"PY" &)
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        b=b"{\"configured\":false,\"connected\":false}"
        self.send_response(200); self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(b))); self.end_headers(); self.wfile.write(b)
    def log_message(self,*a): pass
HTTPServer(("127.0.0.1",42999),H).serve_forever()
PY
    for i in $(seq 1 20); do curl -sf http://127.0.0.1:42999/api/ollama/remote-status >/dev/null 2>&1 && break; sleep 0.2; done
    PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:42999 PITHOS_E4_HEALTH_TIMEOUT=1 \
      python3 '"$BIN"' e4 --check </dev/null
  '
  local rc=$status
  pkill -f "HTTPServer..127.0.0.1,42999" 2>/dev/null || true
  assert_status 4
}

# --- OPSEC -----------------------------------------------------------------

@test "E4.o: OPSEC clean (no real names, home paths, stray emails)" {
  ! grep -qE "stefa[n]@|PithosTheWis[e]|/hom[e]/[a-z]+" "$E4"
}

@test "E4.p: pithos check includes an E4/NOM-5 slice" {
  run python3 "$BIN" check
  [[ "$output" == *"NOM-5"* || "$output" == *"E4"* || "$output" == *"remote Ollama"* ]]
}
