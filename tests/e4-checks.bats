#!/usr/bin/env bats
# E4 (NOM-5) -- scripted remote Ollama for N.O.M.A.D. (CLI-SPEC.md NOM-5, SYS-7).
# Subcommand-level checks (no bats-assert dependency: plain run + $status / [[ ]]).
# The exit-code functional proof lives in tests/e4-qa-battery.sh (stand-in admin),
# and the "exactly one POST / idempotent re-run" transcript in tests/e4-verify-transcript.sh.
#
#   NOM-5: a fresh install ends with remote-status = {configured:true,
#   connected:true}, nomad_qdrant exists, and docker ps -a has no nomad_ollama.
#   A re-run makes no POST (both admin calls are idempotent).

setup() {
  cd "${BATS_TEST_DIRNAME}/.."
}

BIN="bin/pithos"
E4="bin/pithos_e4_checks.py"

# --- subcommand + flags ------------------------------------------------------

@test "E4.a: e4 subcommand exists and is executable" {
  [[ -x "$BIN" ]]
  run python3 "$BIN" e4 --help
  [[ $status -eq 0 ]]
  [[ "$output" == *"configure-remote"* ]]
}

@test "E4.b: e4 --dry-run flag is present" {
  run python3 "$BIN" e4 --help
  [[ $status -eq 0 && "$output" == *"--dry-run"* ]]
}

@test "E4.c: e4 --apply flag is present" {
  run python3 "$BIN" e4 --help
  [[ $status -eq 0 && "$output" == *"--apply"* ]]
}

@test "E4.d: e4 --check flag is present" {
  run python3 "$BIN" e4 --help
  [[ $status -eq 0 && "$output" == *"--check"* ]]
}

@test "E4.e: dry-run does not crash without an admin (SKIP, exit 0)" {
  run env PITHOS_NOMAD_ADMIN_URL=http://127.0.0.1:1 python3 "$BIN" e4 --dry-run </dev/null
  [[ $status -eq 0 && "$output" == *SKIP* ]]
}

# --- module ---------------------------------------------------------------

@test "E4.f: module imports successfully" {
  run python3 -c "import sys; sys.path.insert(0, 'bin'); import pithos_e4_checks"
  [[ $status -eq 0 ]]
}

@test "E4.g: module exposes all required entrypoints" {
  run python3 -c "import sys; sys.path.insert(0,'bin'); import pithos_e4_checks as m; assert all(hasattr(m,f) for f in ('run_e4_check','run_e4_apply','connect_to_ollama_endpoints','run_all_checks','run_e4_dry_run'))"
  [[ $status -eq 0 ]]
}

@test "E4.h: module compiles cleanly" {
  run python3 -m py_compile "$E4"
  [[ $status -eq 0 ]]
}

@test "E4.i: bin/pithos is valid Python" {
  run python3 -m py_compile "$BIN"
  [[ $status -eq 0 ]]
}

# --- dispatch wiring --------------------------------------------------------

@test "E4.j: dispatch routes e4 to the e4 module" {
  # Main's dispatcher routes subcommands via a table ("e4": _run_e4), not
  # `args.command == "e4"` comparisons — assert the table entry instead.
  grep -qE '"e4"[[:space:]]*:[[:space:]]*_run_e4' "$BIN"
  grep -q 'run_e4_dry_run' "$BIN"
  grep -q 'connect_to_ollama_endpoints' "$BIN"
  grep -q 'run_all_checks' "$BIN"
}

@test "E4.k: e4 subparser registered in bin/pithos" {
  grep -q 'e4_parser = subparsers.add_parser' "$BIN"
  grep -q '"e4"' "$BIN"
}

# --- named endpoints (NFR-8) ----------------------------------------------

@test "E4.l: named endpoints present (remote-status, configure-remote)" {
  grep -q "remote-status" "$E4"
  grep -q "configure-remote" "$E4"
}

@test "E4.m: remoteUrl defaults to host.docker.internal (no LAN IP)" {
  grep -q "host.docker.internal" "$E4"
}

# --- OPSEC -----------------------------------------------------------------

@test "E4.o: OPSEC clean (no real names, home paths, stray emails)" {
  ! grep -qE "stefa[n]@|PithosTheWis[e]|/hom[e]/[a-z]+" "$E4"
}

@test "E4.p: pithos check includes an E4/NOM-5 slice" {
  # The E4 slice is wired into run_check (bin/pithos). On a non-Arch CI box
  # `pithos check` exits at the B1 platform gate (sys.exit 2) before reaching
  # the E4 slice, so we assert the slice is PRESENT in the source. The runtime
  # proof (pithos check printing the E4 slice) is on the reference box (Arch +
  # N.O.M.A.D.), where run_check reaches the E4 slice (verified locally).
  grep -q "NOM-5 scripted remote Ollama" "$BIN"
  grep -q "from pithos_e4_checks import run_e4_check" "$BIN"
}
