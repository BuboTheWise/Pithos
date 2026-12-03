#!/usr/bin/env bash
# Clean NOM-5 verification transcript (card requirement: "paste real output").
# Uses the same stand-in admin as tests/e4-qa-battery.sh.
set -uo pipefail
cd "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" || exit 1
F="$(mktemp -d)"
trap 'kill "$ADMIN_PID" 2>/dev/null; rm -rf "$F"' EXIT
export PATH="$F:$PATH"
export FAKE_ADMIN_CONFIGURED=0 FAKE_ADMIN_POST_LOG="$F/post.log" FAKE_ADMIN_CONTAINERS_FILE="$F/containers"
: > "$FAKE_ADMIN_POST_LOG"

cat > "$F/docker" <<'EOF'
#!/usr/bin/env bash
filter=""; for a in "$@"; do case "$a" in name=*) filter="${a#name=}";; esac; done
if [ -n "$filter" ] && [ -f "${FAKE_ADMIN_CONTAINERS_FILE:-/nonexistent}" ]; then
  grep -x "$filter" "$FAKE_ADMIN_CONTAINERS_FILE" 2>/dev/null || true
fi
EOF
chmod +x "$F/docker"

cat > "$F/fake_admin.py" <<'EOF'
import sys, os, json
from http.server import BaseHTTPRequestHandler, HTTPServer
CONFIGURED = os.environ.get("FAKE_ADMIN_CONFIGURED", "0") == "1"
POST_LOG = os.environ.get("FAKE_ADMIN_POST_LOG")
CONTAINERS_FILE = os.environ.get("FAKE_ADMIN_CONTAINERS_FILE")
class H(BaseHTTPRequestHandler):
    def _send(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code); self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
    def do_GET(self):
        if self.path.endswith("remote-status"):
            self._send(200, {"configured": CONFIGURED, "connected": CONFIGURED})
        else: self._send(404, {"error": "nf"})
    def do_POST(self):
        if self.path.endswith("configure-remote"):
            global CONFIGURED
            CONFIGURED = True
            body = self.rfile.read(int(self.headers.get("Content-Length", 0) or 0)).decode()
            if POST_LOG: open(POST_LOG, "a").write(body + "\n")
            if CONTAINERS_FILE:
                open(CONTAINERS_FILE, "w").write("nomad_qdrant\n")
            self._send(200, {"ok": True, "configured": True, "connected": True})
        else: self._send(404, {"error": "nf"})
    def log_message(self, *a): pass
HTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
EOF
python3 "$F/fake_admin.py" 43210 & ADMIN_PID=$!
for _ in $(seq 1 30); do curl -sf http://127.0.0.1:43210/api/ollama/remote-status >/dev/null 2>&1 && break; sleep 0.2; done

export PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:43210 PITHOS_E4_HEALTH_TIMEOUT=3
B="python3 bin/pithos"

echo "======================================================================"
echo " STAGE 1: pithos e4 --dry-run  (fresh install, admin NOT configured)"
echo "======================================================================"
$B e4 --dry-run </dev/null; echo ">>> exit=$?"
echo
echo "======================================================================"
echo " STAGE 2: pithos e4 --apply   (POST configure-remote, then verify)"
echo "======================================================================"
$B e4 --apply </dev/null; echo ">>> exit=$?"
echo
echo "======================================================================"
echo " STAGE 3: pithos e4 --check   (assert NOM-5 state)"
echo "======================================================================"
$B e4 --check </dev/null; echo ">>> exit=$?"
echo
echo "======================================================================"
echo " STAGE 4: pithos e4 --apply   (re-run -- must make NO second POST)"
echo "======================================================================"
$B e4 --apply </dev/null; echo ">>> exit=$?"
echo
echo "======================================================================"
echo " POST LOG (must contain exactly ONE configure-remote POST):"
echo "======================================================================"
echo "  remoteUrl POSTs recorded: $(wc -l < "$FAKE_ADMIN_POST_LOG" | tr -d ' ')"
cat "$FAKE_ADMIN_POST_LOG"
