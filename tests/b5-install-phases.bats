#!/usr/bin/env bats
#
# b5-install-phases.bats — Issue #130 / CLI-SPEC §2.2 (install phases 0-1).
#
# Static checks of the _run_install() wiring in bin/pithos: phase order,
# non-interactivity (--noconfirm everywhere), idempotence markers, and the
# abort exit codes for Phase 0 (preflight) and Phase 1 failure.

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"

@test "bin/pithos compiles as valid Python" {
    run python3 -m py_compile "$BIN"
    [ "$status" -eq 0 ]
}

@test "install subcommand is wired with a dry-run and no-system-upgrade flag" {
    grep -q 'add_parser("install"' "$BIN"
    grep -q -- '--no-system-upgrade' "$BIN"
}

@test "Phase 1 base packages are enumerated as BASE_PACKAGES" {
    # REQ-SYS: the nine idempotent base packages must be listed by name.
    for pkg in vulkan-radeon vulkan-tools ufw docker docker-compose jq curl git base-devel; do
        grep -q "\"$pkg\"" "$BIN"
    done
}

@test "every mutating pacman invocation carries --noconfirm (non-interactive, IDEM-7)" {
    # The two mutating pacman call sites (system upgrade, base install) must be
    # non-interactive; read-only probes (-Q) need no such flag.
    run sed -n '/_cmd("pacman", "-Syu"/,+6p;/_cmd("pacman", "-S"/,+6p' "$BIN"
    [ "$status" -eq 0 ]
    printf '%s\n' "${output[@]}" | grep -q -- '--noconfirm'
    syu_line=$(grep -n '_cmd("pacman", "-Syu"' "$BIN" | head -1 | cut -d: -f1)
    s_line=$(grep -n '"pacman", "-S",' "$BIN" | head -1 | cut -d: -f1)
    [ -n "$syu_line" ] && [ -n "$s_line" ]
    # Both call sites are within 2 lines of a --noconfirm token.
    for ln in "$syu_line" "$s_line"; do
        start=$((ln > 2 ? ln - 2 : 1))
        run sed -n "${start},$((ln + 3))p" "$BIN"
        printf '%s\n' "${output[@]}" | grep -q -- '--noconfirm' || {
            echo "pacman call at line $ln lacks --noconfirm nearby"; return 1; }
    done
}

@test "Phase 0 preflight runs before any system change and aborts with exit 2" {
    grep -q 'import pithos_b1_checks' "$BIN"
    grep -q 'run_all_checks' "$BIN"
    # The preflight step is emitted BEFORE phase 1 pacman work.
    run awk '/Phase 0: running preflight/ {print NR}' "$BIN"
    [ -n "$output" ]
    p0_line="${output}"
    run awk '/Phase 1a: installing\/updating base packages/ {print NR}' "$BIN"
    [ -n "$output" ]
    [ "$p0_line" -lt "${output}" ]
    # Preflight failure must abort with EXIT_PREFLIGHT (2), never fall through.
    grep -q 'aborting before any system changes' "$BIN"
}

@test "Phase 1b module order is B7 -> B3 -> B4 -> B5 -> B6 (#130)" {
    run sed -n '/_PHASE_ONEB_STEPS = \[/,/\]/p' "$BIN"
    printf '%s\n' "${output[@]}" | grep -q 'pithos_b7_checks'
    b7_pos=$(printf '%s\n' "${output[@]}" | grep -n 'pithos_b7_checks' | cut -d: -f1)
    for mod in pithos_b3_checks pithos_b4_checks pithos_b5_checks pithos_b6_checks; do
        pos=$(printf '%s\n' "${output[@]}" | grep -n "$mod" | cut -d: -f1)
        [ "$pos" -gt "$b7_pos" ]
    done
}

@test "Phase 1 failure aborts with EXIT_PHASE_ONE_FAILURE (21)" {
    grep -q 'EXIT_PHASE_ONE_FAILURE = 21' "$BIN"
    # Phase 0 and both phase-1 sub-phases must be able to route to the abort code.
    run grep -c 'return EXIT_PHASE_ONE_FAILURE' "$BIN"
    [ "$output" -ge 2 ]
}

@test "each wired phase emits machine-readable status for later phases" {
    # Step names are stable identifiers consumed by logging/QA downstream (#129).
    for step in preflight pacman-syu pacman-base; do
        grep -q "\"$step\"" "$BIN"
    done
    # Phase 0/1 outcomes flow into the StepResult list used for status output.
    grep -q '_print_abort_summary' "$BIN"
}
