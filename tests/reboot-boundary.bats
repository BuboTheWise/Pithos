#!/usr/bin/env bats
# Pithos — issue #133 (IDEM-1 + IDEM-5): reboot boundary + idempotent re-entry.
#
# Mocked tests (recorder fakes, no root, no network, no systemd):
#   pass 1 (fresh box):  install → exit 3, standalone REBOOT line on stdout,
#                        REBOOT in the install log
#   pass 2 (post-reboot): install → exit 0, zero CHANGE lines in the log
#   update:              loads saved pithos.conf, delegates to _run_install
#   dry-run:             writes no pithos.conf at all
#
# Static checks against bin/pithos:
#   --reboot flag on install + update parsers; EXIT_REBOOT_REQUIRED = 3;
#   _run_update loads conf and delegates; stub helpers removed.

REPO_ROOT="$(cd "$(dirname "$BATS_TEST_DIRNAME")" && pwd)"
BIN_DIR="$REPO_ROOT/bin"
CLI="$BIN_DIR/pithos"

setup() {
    if [ -n "${BATS_WORKDIR:-}" ]; then
        WORKDIR="$BATS_WORKDIR"
    else
        WORKDIR="$(mktemp -d)"
        RECREATE_WORKDIR=1
    fi
    mkdir -p "$WORKDIR/log" "$WORKDIR/etc/pithos" "$WORKDIR/dropin"
}

teardown() {
    [ -n "${RECREATE_WORKDIR:-}" ] && rm -rf "$WORKDIR"
}

run_driver() {
    # $1 = mode (install|update); $2 = fake cmdline; remaining = extra argv
    local mode="$1" cmdline="$2"
    shift 2
    PITHOS_CONF_FILE="$WORKDIR/etc/pithos/pithos.conf" \
    PITHOS_LOG_DIR="$WORKDIR/log" \
    PITHOS_LOCK_FILE="$WORKDIR/pithos.lock" \
    PITHOS_FAKE_CMDLINE="$cmdline" \
    PITHOS_FAKE_PARAMS="TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290 AMDGPU_GTT_SIZE=1073741824" \
    OLLAMA_DROPIN_DIR="$WORKDIR/dropin" \
    python3 "$REPO_ROOT/tests/reboot_boundary_driver.py" "$BIN_DIR" "$WORKDIR" "$mode" "$@"
}

log_file() {
    ls -t "$WORKDIR"/log/* 2>/dev/null | head -1
}

# --- static: CLI surface ---------------------------------------------------

@test "py_compile passes" {
    python3 -m py_compile "$CLI"
}

@test "EXIT_REBOOT_REQUIRED is 3 (CLI-SPEC)" {
    grep -qE '^EXIT_REBOOT_REQUIRED[[:space:]]*=[[:space:]]*3' "$CLI"
}

@test "install parser exposes --reboot (IDEM-5)" {
    grep -q 'p_install.add_argument("--reboot"' "$CLI"
}

@test "update parser exposes --reboot (IDEM-5)" {
    grep -q 'p_update.add_argument("--reboot"' "$CLI"
}

@test "_run_update loads pithos.conf and delegates to _run_install (IDEM-1)" {
    local section
    section=$(awk '/^def _run_update\(/{f=1; next} f && /^def [a-z_]+\(/{exit} f' "$CLI")
    echo "$section" | grep -q "_load_pithos_conf()"
    echo "$section" | grep -q "return _run_install(args)"
}

@test "pithos.conf is written in the install summary on a real run (IDEM-1)" {
    grep -q "_write_pithos_conf(args)" "$CLI"
    # written after the dry-run early return, before the boundary branch
    local order_write order_dry
    order_write=$(grep -n "_write_pithos_conf(args)" "$CLI" | tail -1 | cut -d: -f1)
    order_dry=$(grep -n 'if _IN_DRY_RUN:' "$CLI" | tail -1 | cut -d: -f1)
    [ -n "$order_write" ]
    [ -n "$order_dry" ]
    [ "$order_write" -gt "$order_dry" ]
}

@test "standalone REBOOT line goes to stdout and the install log (IDEM-5)" {
    grep -qE '^[[:space:]]*print\("REBOOT"\)' "$CLI"
    grep -q 'step_engine.results.append(StepResult("reboot", "REBOOT"' "$CLI"
}

@test "stub helpers _apply_hermes_update / _apply_nup_sequence are removed" {
    ! grep -qE '^def _apply_hermes_update\(' "$CLI"
    ! grep -qE '^def _apply_nup_sequence\(' "$CLI"
}

# --- mocked two-pass: reboot boundary (IDEM-5) ------------------------------

@test "pass 1 (fresh box): exit 3, REBOOT on stdout, REBOOT in install log" {
    rm -f "$WORKDIR"/log/*
    local out
    out=$(run_driver install "loglevel=3 quiet" --no-nomad --no-hermes 2>&1)
    echo "$out" | grep -q "DRIVER_RC=3"
    # standalone REBOOT line on stdout (CLI-SPEC)
    echo "$out" | grep -qx "REBOOT"
    local lg
    lg=$(log_file)
    [ -n "$lg" ]
    grep -q "REBOOT" "$lg"
}

@test "pass 2 (post-reboot): exit 0, zero CHANGE lines in install log" {
    local out
    out=$(run_driver install \
        "loglevel=3 quiet TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290 AMDGPU_GTT_SIZE=1073741824" \
        --no-nomad --no-hermes 2>&1)
    echo "$out" | grep -q "DRIVER_RC=0"
    local lg changes
    lg=$(log_file)
    [ -n "$lg" ]
    changes=$(grep -c "CHANGE" "$lg" || true)
    [ "$changes" -eq 0 ]
}

# --- mocked: update path (IDEM-1) -------------------------------------------

@test "update loads saved config, delegates to install, converges to exit 0" {
    local out
    # seed the saved config like pass 1's install would have written it
    printf 'PITHOS_MODEL=qwen3.5:9b\nPITHOS_PULL_MODELS=pull\nPITHOS_SERVE=local\nPITHOS_NOMAD=install\nPITHOS_HERMES=no\nPITHOS_SYSTEM_UPGRADE=upgrade\nPITHOS_GOVERNOR=install\nPITHOS_ACPI_FIX=install\n' \
        > "$WORKDIR/etc/pithos/pithos.conf"
    out=$(run_driver update \
        "loglevel=3 quiet TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290 AMDGPU_GTT_SIZE=1073741824" \
        --no-nomad --no-hermes 2>&1)
    echo "$out" | grep -q "DRIVER_RC=0"
    echo "$out" | grep -q "loaded saved config"
    # delegation marker: install's dry-run/phase banner, not the old detect flow
    echo "$out" | grep -q "\[INSTALL\]"
    ! echo "$out" | grep -q "Detecting current state"
}

# --- mocked: dry-run writes nothing (IDEM) ----------------------------------

@test "dry-run install does not write pithos.conf" {
    rm -f "$WORKDIR/etc/pithos/pithos.conf"
    local out
    out=$(run_driver install "loglevel=3 quiet" --dry-run --no-nomad --no-hermes 2>&1)
    echo "$out" | grep -q "DRIVER_RC=10"
    [ ! -f "$WORKDIR/etc/pithos/pithos.conf" ]
}
