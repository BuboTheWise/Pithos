#!/usr/bin/env bash
# E4 QA battery — NOM-5 scripted remote Ollama (configure-remote). Runs from the
# repo root with no N.O.M.A.D. admin required (a stand-in admin is used where a
# server response is needed). Mirrors tests/g1-qa-battery.sh.
set -u
cd "$(dirname "$0")/.." || exit 1
PY=/usr/bin/python3
F=/tmp/e4-qa-fixture
rm -rf "$F"; mkdir -p "$F"

# --- stand-in N.O.M.A.D. admin ---------------------------------------------
# GET  /api/ollama/remote-status   -> {"configured":..., "connected":...}
# POST /api/ollama/configure-remote -> flips to configured+connected, logs the
#                                        remoteUrl to $POST_LOG (one per line).
# Initial state is driven by FAKE_ADMIN_CONFIGURED (0/1).
cat > "$F/fake_admin.py" <<'PYEOF'
import json, os, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

CONFIGURED = os.environ.get("FAKE_ADMIN_CONFIGURED", "0") == "1"
POST_LOG = os.environ.get("FAKE_ADMIN_POST_LOG", "/tmp/e4-qa-fixture/post.log")

class H(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        body = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.rstrip("/") == "/api/ollama/remote-status":
            self._send(200, {"configured": CONFIGURED, "connected": CONFIGURED})
        else:
            self._send(404, {"error": "not found"})

    def do_POST(self):
        global CONFIGURED
        if self.path.rstrip("/") == "/api/ollama/configure-remote":
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length else b"{}"
            try:
                url = json.loads(raw.decode("utf-8", "replace")).get("remoteUrl", "")
            except (ValueError, UnicodeDecodeError):
                url = ""
            with open(POST_LOG, "a", encoding="utf-8") as fh:
                fh.write(url + "\n")
            CONFIGURED = True  # the admin converges once it configures the remote
            self._send(200, {"ok": True, "configured": True, "connected": True})
        else:
            self._send(404, {"error": "not found"})

    def log_message(self, *a):
        pass  # quiet

port = int(sys.argv[1])
HTTPServer(("127.0.0.1", port), H).serve_forever()
PYEOF

pass=0; fail=0
t() { local name="$1" want_rc="$2" got_rc="$3" extra="${4:-}"
  if [ "$want_rc" = "$got_rc" ]; then
    echo "PASS  $name (rc=$got_rc)"; pass=$((pass+1))
  else
    echo "FAIL  $name (want rc=$want_rc got rc=$got_rc) $extra"; fail=$((fail+1))
  fi; }

start_admin() {  # $1=CONFIGURED(0/1)
  rm -f "$F/post.log"
  FAKE_ADMIN_CONFIGURED="$1" FAKE_ADMIN_POST_LOG="$F/post.log" \
    $PY "$F/fake_admin.py" 42871 &
  ADMIN_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if $PY -c "import urllib.request as u; u.urlopen('http://127.0.0.1:42871/api/ollama/remote-status', timeout=1).read()" 2>/dev/null; then
      break
    fi
    sleep 0.3
  done
}
stop_admin() { [ -n "${ADMIN_PID:-}" ] && kill "$ADMIN_PID" 2>/dev/null; ADMIN_PID=; }
posts() { [ -f "$F/post.log" ] && wc -l < "$F/post.log" | tr -d ' ' || echo 0; }

echo "=== 1) syntax ==="
if $PY -m py_compile bin/pithos bin/pithos_e4_checks.py; then t "py_compile bin/pithos + e4 module" 0 0; else t "py_compile" 0 1; fi
if bash -n tests/acceptance-check.sh; then t "bash -n acceptance-check.sh" 0 0; else t "bash -n" 0 1; fi

echo "=== 2) e4 --help shows the three modes ==="
out=$($PY bin/pithos e4 --help </dev/null 2>&1); rc=$?
if echo "$out" | grep -q -- "--dry-run" && echo "$out" | grep -q -- "--apply" && echo "$out" | grep -q -- "--check"; then
  t "e4 --help shows modes" 0 $rc
else t "e4 --help shows modes" 0 1 "$out"; fi

echo "=== 3) no admin: dry-run SKIP, no POST (rc=0) ==="
out=$(env -u PITHOS_NOMAD_ADMIN_URL PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:1 $PY bin/pithos e4 --dry-run </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 0 ] && echo "$out" | grep -q "SKIP"; then t "no-admin dry-run SKIP" 0 $rc; else t "no-admin dry-run SKIP" 0 $rc "$out"; fi

echo "=== 4) no admin: check SKIP, no POST (rc=0) ==="
out=$(env PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:1 $PY bin/pithos e4 --check </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 0 ] && echo "$out" | grep -q "SKIP"; then t "no-admin check SKIP" 0 $rc; else t "no-admin check SKIP" 0 $rc "$out"; fi

echo "=== 5) fresh admin (unconfigured): dry-run -> CHANGE, would POST, no POST yet (rc=10) ==="
start_admin 0
export PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:42871
out=$($PY bin/pithos e4 --dry-run </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 10 ] && echo "$out" | grep -q "would POST /api/ollama/configure-remote" && [ "$(posts)" = 0 ]; then
  t "fresh dry-run CHANGE no-POST" 10 $rc
else t "fresh dry-run CHANGE no-POST" 10 $rc "posts=$(posts) $out"; fi
stop_admin

echo "=== 6) fresh admin (unconfigured): apply -> POST once, converges, OK (rc=0) ==="
start_admin 0
export PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:42871
out=$($PY bin/pithos e4 --apply </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 0 ] && [ "$(posts)" = 1 ] && echo "$out" | grep -q "POST /api/ollama/configure-remote"; then
  t "fresh apply POST+OK" 0 $rc
else t "fresh apply POST+OK" 0 $rc "posts=$(posts) $out"; fi
stop_admin

echo "=== 7) already-configured admin: check -> OK, NO POST on re-run (NOM-5, rc=0) ==="
start_admin 1
export PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:42871
out=$($PY bin/pithos e4 --check </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 0 ] && [ "$(posts)" = 0 ] && echo "$out" | grep -q "OK"; then
  t "configured check OK no-POST" 0 $rc
else t "configured check OK no-POST" 0 $rc "posts=$(posts) $out"; fi

echo "=== 8) already-configured admin: apply -> SKIP, no second POST (NOM-5 re-run) ==="
out=$($PY bin/pithos e4 --apply </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
if [ "$rc" = 0 ] && [ "$(posts)" = 0 ] && echo "$out" | grep -q "no POST"; then
  t "configured apply SKIP no-POST" 0 $rc
else t "configured apply SKIP no-POST" 0 $rc "posts=$(posts) $out"; fi
stop_admin

echo "=== 9) FAIL path: admin present but not converging -> check rc=4 ==="
# point at a fake admin that stays unconfigured (configured:0) -- docker has no
# nomad_ollama here so the FAIL reason is the remote-status, not a container.
cat > "$F/stuck_admin.py" <<'PYEOF'
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        b = json.dumps({"configured": False, "connected": False}).encode()
        self.send_response(200); self.send_header("Content-Type","application/json")
        self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass
HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
PYEOF
$PY "$F/stuck_admin.py" 42872 &
STUCK_PID=$!
for _ in $(seq 1 10); do $PY -c "import urllib.request as u; u.urlopen('http://127.0.0.1:42872/api/ollama/remote-status', timeout=1).read()" 2>/dev/null && break; sleep 0.3; done
export PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:42872 PITHOS_E4_HEALTH_TIMEOUT=1
out=$($PY bin/pithos e4 --check </dev/null 2>&1); rc=$?
printf '%s\n' "    ${out//$'\n'/$'\n    '}"
kill $STUCK_PID 2>/dev/null
if [ "$rc" = 4 ] && echo "$out" | grep -q "FAIL"; then t "stuck check FAIL" 4 $rc; else t "stuck check FAIL" 4 $rc "$out"; fi

echo "=== 10) named endpoints + host.docker.internal remoteUrl in source ==="
if grep -q "remote-status" bin/pithos_e4_checks.py && grep -q "configure-remote" bin/pithos_e4_checks.py \
   && grep -q "host.docker.internal" bin/pithos_e4_checks.py; then
  t "named endpoints + host.docker.internal" 0 0
else t "named endpoints + host.docker.internal" 0 1; fi

echo "=== 11) no hardcoded LAN IP (only host.docker.internal) in e4 source ==="
m=$(grep -nE '192\.168\.[0-9]+\.[0-9]+|172\.(1[6-9]|2[0-9]|3[01])\.[0-9]+\.[0-9]+|10\.[0-9]+\.[0-9]+\.[0-9]+' bin/pithos_e4_checks.py 2>/dev/null | head -5)
if [ -z "$m" ]; then t "no LAN IP in e4 source" 0 0; else t "no LAN IP in e4 source" 0 1 "$m"; fi

echo "=== 12) OPSEC clean on new E4 files (NFR-6) ==="
m=$(grep -niE 'stefa[n]@|PithosTheWis[e]|/hom[e]/[a-z]+' bin/pithos_e4_checks.py tests/e4-qa-battery.sh 2>/dev/null \
     | grep -vE 'host\.docker\.internal|stefa[n]|PithosTheWis[e]' | head -5)
if [ -z "$m" ]; then t "OPSEC clean" 0 0; else t "OPSEC clean" 0 1 "$m"; fi

echo "=== 13) dispatch wired: bin/pithos routes e4 -> run_e4_dry_run/apply/check ==="
if grep -qE '"e4"[[:space:]]*:[[:space:]]*_run_e4' bin/pithos && grep -q 'run_e4_dry_run' bin/pithos \
   && grep -q 'connect_to_ollama_endpoints' bin/pithos && grep -q 'run_all_checks' bin/pithos; then
  t "bin/pithos dispatch wired" 0 0
else t "bin/pithos dispatch wired" 0 1; fi

echo "=== 14) e4 subparser registered (argparse does not reject 'e4') ==="
if $PY bin/pithos e4 --check </dev/null 2>&1 | grep -q "invalid choice"; then t "e4 not rejected by argparse" 0 1 "argparse rejected e4"; else t "e4 not rejected by argparse" 0 0; fi

echo "=== 15) pithos check includes an E4 slice (NOM-5) ==="
out=$($PY bin/pithos check </dev/null 2>&1); rc=$?
e4slice=$(echo "$out" | sed -n '/E4\|NOM-5\|remote Ollama\|remote-status\|nomad_ollama/,+0p' | head -3)
if echo "$out" | grep -qiE "nomad_ollama|remote Ollama|remote-status|NOM-5"; then
  t "pithos check has E4 slice" 0 0
else t "pithos check has E4 slice" 0 1 "rc=$rc slice=[$e4slice]"; fi

echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" = 0 ]
