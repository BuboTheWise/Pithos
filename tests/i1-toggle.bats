#!/usr/bin/env bats
# I1 — `pithos toggle` (CLI-SPEC §4): invocation matrix, exit codes,
# --dry-run non-mutation, spec step order, and the exclusive lock
# (exit 4 when held).
#
# Conventions (spec §17): no root, no GPU — external commands are PATH fakes
# that log every call to $S/calls; env hooks (PITHOS_STATE_DIR, PITHOS_LOCK_FILE,
# PITHOS_HERMES_CONFIG, PITHOS_ALLOW_UNPRIVILEGED) redirect state and skip the
# root check. OPSEC: <user>-style placeholders only.

setup() {
  REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  T="$BATS_FILE_TMPDIR/i1"
  F="$T/fakes"
  S="$T/state"
  L="$T/lock"
  rm -rf "$T"
  mkdir -p "$F/bin" "$S"

  # PATH fakes: log every call to $TOGGLE_CALL_LOG
  cat > "$F/bin/ollama" <<'EOF'
#!/usr/bin/env bash
echo "ollama $*" >> "${TOGGLE_CALL_LOG:-/dev/null}"
if [ "$1" = "ps" ] && [ -n "${FAKE_LOADED_LINES:-}" ]; then
  echo "NAME       SIZE"
  while IFS= read -r m; do
    printf "%s       5.7 GB\n" "$m"
  done < "$FAKE_LOADED_LINES"
fi
exit 0
EOF
  cat > "$F/bin/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "${TOGGLE_CALL_LOG:-/dev/null}"
case "$1" in
  get-default) echo "graphical.target" ;;
  is-active) exit 0 ;;
esac
exit 0
EOF
  cat > "$F/bin/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "${TOGGLE_CALL_LOG:-/dev/null}"
exit 0
EOF
  cat > "$F/bin/getent" <<'EOF'
#!/usr/bin/env bash
echo "getent $*" >> "${TOGGLE_CALL_LOG:-/dev/null}"
if [ "$1" = "passwd" ]; then
  echo "pithos:x:1000:1000:Pithos User:/home/<user>:/bin/bash"
fi
exit 0
EOF
  chmod +x "$F/bin/"*

  export PITHOS_STATE_DIR="$S"
  export PITHOS_LOCK_FILE="$L"
  export PITHOS_USER="<user>"
  export TOGGLE_CALL_LOG="$S/calls"
  export PATH="$F/bin:$PATH"
}

pithos_toggle() {
  run bash -c 'cd "$1" && python3 bin/pithos_i1_toggle.py "${@:2}" </dev/null' _ "$REPO" "$@"
}

# ---- the subcommand surface (acceptance 1) ----

@test "toggle --help shows the headless|gui|status surface (no --mode flags)" {
  pithos_toggle --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"headless"* ]]
  [[ "$output" == *"gui"* ]]
  [[ "$output" == *"status"* ]]
  [[ "$output" != *"--mode"* ]]
}

@test "toggle headless --help lists --persist --keep-nomad --server-model --no-hermes --user --dry-run" {
  pithos_toggle headless --help
  [ "$status" -eq 0 ]
  for flag in --persist --keep-nomad --server-model --no-hermes --user --dry-run; do
    [[ "$output" == *"$flag"* ]]
  done
}

@test "toggle gui --help lists --persist --no-hermes --dry-run --user" {
  pithos_toggle gui --help
  [ "$status" -eq 0 ]
  for flag in --persist --no-hermes --dry-run --user; do
    [[ "$output" == *"$flag"* ]]
  done
}

@test "toggle status --help exits 0" {
  pithos_toggle status --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--json"* ]]
}

# ---- the invocation matrix (acceptance 2) ----

@test "no-arg flip without a target user exits 1 cleanly (no traceback)" {
  PITHOS_USER="" SUDO_USER="" pithos_toggle
  [ "$status" -eq 1 ]
  [[ "$output" == *user* ]]
  [[ "$output" != *"Traceback"* ]]
}

@test "toggle headless (non-dry, non-root) exits 1 at the root check (no traceback)" {
  pithos_toggle headless
  [ "$status" -eq 1 ]
  [[ "$output" == *root* ]]
  [[ "$output" != *"Traceback"* ]]
}

@test "toggle gui (non-dry, non-root) exits 1 at the root check (no traceback)" {
  pithos_toggle gui
  [ "$status" -eq 1 ]
  [[ "$output" == *root* ]]
  [[ "$output" != *"Traceback"* ]]
}

@test "toggle headless --dry-run exits 0, prints would-apply steps, mutates nothing" {
  pithos_toggle headless --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"isolate multi-user.target"* ]]
  [[ "$output" == *"[dry-run]"* ]]
  [ ! -f "$S/state.json" ]
  if [ -f "$S/calls" ]; then
    ! grep -qE "^systemctl |^docker |^ollama (stop|run) " "$S/calls"
  fi
}

@test "toggle gui --dry-run exits 0 with the graphical target" {
  pithos_toggle gui --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"isolate graphical.target"* ]]
}

@test "toggle status prints mode, loaded models, free memory — exit 0" {
  printf '{"mode": "gui", "nomad_stopped": false}\n' > "$S/state.json"
  pithos_toggle status
  [ "$status" -eq 0 ]
  [[ "$output" == *"mode: gui"* ]]
  [[ "$output" == *"loaded models"* ]]
  [[ "$output" == *"free memory"* ]]
}

@test "toggle status with no state reports unknown — still exit 0" {
  rm -f "$S/state.json"
  pithos_toggle status
  [ "$status" -eq 0 ]
  [[ "$output" == *"mode: unknown"* ]]
}

@test "toggle status --json is machine readable" {
  printf '{"mode": "headless"}\n' > "$S/state.json"
  pithos_toggle status --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"mode": "headless"'* ]]
  [[ "$output" == *'"loaded_models"'* ]]
  [[ "$output" == *'"free_memory"'* ]]
}

@test "unknown subcommand exits 1 (argparse RC=2 not on the surface, no traceback)" {
  pithos_toggle frobnicate
  [ "$status" -eq 1 ]
  [[ "$output" != *"Traceback"* ]]
}

@test "no 'Using fallback' state-dir banner on any invocation" {
  pithos_toggle headless --dry-run
  [[ "$output" != *"Using fallback"* ]]
  pithos_toggle status
  [[ "$output" != *"Using fallback"* ]]
}

# ---- the flags (acceptance 3) ----

@test "--persist adds a set-default step (headless)" {
  pithos_toggle headless --dry-run --persist
  [ "$status" -eq 0 ]
  [[ "$output" == *"set-default multi-user.target"* ]]
}

@test "--persist adds a set-default step (gui)" {
  pithos_toggle gui --dry-run --persist
  [ "$status" -eq 0 ]
  [[ "$output" == *"set-default graphical.target"* ]]
}

@test "--keep-nomad warns and drops the N.O.M.A.D. stop (with a server model)" {
  pithos_toggle headless --dry-run --server-model gpt-oss-35b --keep-nomad
  [ "$status" -eq 0 ]
  [[ "$output" == *"keep N.O.M.A.D. running"* ]]
  [[ "$output" == *"WARN"* ]]
  [[ "$output" != *"stop N.O.M.A.D. stack"* ]]
}

@test "headless with a server model plans the N.O.M.A.D. stop" {
  pithos_toggle headless --dry-run --server-model gpt-oss-35b
  [ "$status" -eq 0 ]
  [[ "$output" == *"stop N.O.M.A.D. stack"* ]]
  [[ "$output" == *"warm server model gpt-oss-35b"* ]]
}

@test "headless unloads nomic-embed-text first when a server model is set" {
  printf "qwen3.5:9b\nnomic-embed-text\n" > "$S/loaded"
  FAKE_LOADED_LINES="$S/loaded" pithos_toggle headless --dry-run --server-model gpt-oss-35b
  [ "$status" -eq 0 ]
  [[ "$output" == *"unload loaded models: nomic-embed-text, qwen3.5:9b"* ]]
}

@test "--no-hermes skips the Hermes switch (with a server model)" {
  pithos_toggle headless --dry-run --server-model gpt-oss-35b --no-hermes
  [ "$status" -eq 0 ]
  [[ "$output" == *"skipped (--no-hermes)"* ]]
}

@test "--user sets the target user line" {
  pithos_toggle headless --dry-run --user "<user>"
  [ "$status" -eq 0 ]
  [[ "$output" == *"target user: <user>"* ]]
}

@test "PITHOS_USER is honored as the target user" {
  PITHOS_USER="<user>" pithos_toggle headless --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"target user: <user>"* ]]
}

# ---- the exclusive lock (acceptance 4) ----

@test "lock held by another pithos → exit 4 (clean message, no traceback)" {
  python3 - "$L" <<'PY' &
import fcntl, os, sys, time
fd = os.open(sys.argv[1], os.O_RDWR | os.O_CREAT, 0o644)
fcntl.flock(fd, fcntl.LOCK_EX)
time.sleep(20)
PY
  local holder=$!
  local i
  for i in $(seq 1 25); do
    if ! python3 -c "import fcntl, os; fd = os.open('$L', os.O_RDWR); fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)" 2>/dev/null; then
      break
    fi
    sleep 0.2
  done
  pithos_toggle headless --dry-run
  local rc=$status
  kill "$holder" 2>/dev/null
  wait "$holder" 2>/dev/null || true
  [ "$rc" -eq 4 ]
  [[ "$output" == *lock* ]]
  [[ "$output" != *"Traceback"* ]]
}

# ---- real (non-dry) runs against PATH fakes (spec step order) ----

@test "non-dry headless runs the spec order: embed first, unloads, isolate, warm, N.O.M.A.D., hermes, set-default, state" {
  printf "nomic-embed-text\nqwen3.5:9b\n" > "$S/loaded"
  printf "model:\n  default: qwen3.5:9b\n" > "$S/hermes.yaml"
  FAKE_LOADED_LINES="$S/loaded" PITHOS_HERMES_CONFIG="$S/hermes.yaml" \
    PITHOS_ALLOW_UNPRIVILEGED=1 \
    pithos_toggle headless --server-model gpt-oss-35b --persist
  [ "$status" -eq 0 ]
  [ -f "$S/state.json" ]
  grep -q '"mode": "headless"' "$S/state.json"
  grep -q '"nomad_stopped": true' "$S/state.json"
  # every planned step actually ran, in spec order
  local nomic_pos chat_pos isolate_pos warm_pos nomad_pos setdef_pos
  nomic_pos=$(grep -n 'ollama stop nomic-embed-text' "$S/calls" | cut -d: -f1)
  chat_pos=$(grep -n 'ollama stop qwen3.5:9b' "$S/calls" | cut -d: -f1)
  isolate_pos=$(grep -n 'systemctl isolate multi-user.target' "$S/calls" | cut -d: -f1)
  warm_pos=$(grep -n 'ollama run -c 4096 gpt-oss-35b' "$S/calls" | cut -d: -f1)
  nomad_pos=$(grep -n 'docker compose -p project-nomad -f /opt/project-nomad/compose.yml stop' "$S/calls" | cut -d: -f1)
  setdef_pos=$(grep -n 'systemctl set-default multi-user.target' "$S/calls" | cut -d: -f1)
  [ -n "$nomic_pos" ] && [ -n "$chat_pos" ] && [ -n "$isolate_pos" ]
  [ -n "$warm_pos" ] && [ -n "$nomad_pos" ] && [ -n "$setdef_pos" ]
  [ "$nomic_pos" -lt "$chat_pos" ]
  [ "$isolate_pos" -gt "$chat_pos" ]
  [ "$nomad_pos" -gt "$warm_pos" ]
  grep -q 'docker stop nomad_admin' "$S/calls"
  grep -q 'default: gpt-oss-35b' "$S/hermes.yaml"
  grep -q '"hermes_default_backup": "qwen3.5:9b"' "$S/state.json"
}

@test "non-dry gui restores the Hermes default, restarts N.O.M.A.D., saves gui state" {
  printf "model:\n  default: gpt-oss-35b\n" > "$S/hermes.yaml"
  printf '{"mode": "headless", "nomad_stopped": true, "hermes_default_backup": "qwen3.5:9b", "server_model": "gpt-oss-35b"}\n' > "$S/state.json"
  PITHOS_HERMES_CONFIG="$S/hermes.yaml" PITHOS_ALLOW_UNPRIVILEGED=1 \
    pithos_toggle gui --persist
  [ "$status" -eq 0 ]
  grep -q '"mode": "gui"' "$S/state.json"
  grep -q '"nomad_stopped": false' "$S/state.json"
  grep -q 'default: qwen3.5:9b' "$S/hermes.yaml"
  grep -q 'docker compose -p project-nomad -f /opt/project-nomad/compose.yml start' "$S/calls"
  grep -q 'systemctl isolate graphical.target' "$S/calls"
  grep -q 'systemctl set-default graphical.target' "$S/calls"
}
