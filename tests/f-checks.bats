#!/usr/bin/env bats
# Pithos F1 — UFW firewall rules (FW-1/2/4)
# CLI-SPEC §2.6 phase 10: f subcommand (active, deny-in, ssh, tagged)
#
# Convention: F1 test battery — the module is exercised via python3 on the
# Pithos binary (bin/pithos f), using fixture dirs under $BATS_TEST_TMPDIR.
# No real ufw commands run; PITHOS_TEST_MODE prevents side-effects.

# BATS_TEST_DIRNAME is provided by bats: directory containing this test file
# REPO_DIR is parent of that (tests/.. = repo root)
REPO_DIR="${BATS_TEST_DIRNAME}/.."

setup() {
  PY="$(command -v python3)"
  FIXTURE="$BATS_TEST_TMPDIR/f1"
  mkdir -p "$FIXTURE"
  export PITHOS_F1_TEST_DIR="$FIXTURE"
  export REPO_DIR
}

@test "f: --help lists modes" {
  run "$PY" "$REPO_DIR/bin/pithos_f_checks.py" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"--dry-run"* ]]
  [[ "$output" == *"--apply"* ]]
  [[ "$output" == *"--check"* ]]
  [[ "$output" == *"--serve-lan"* ]]
}

@test "f --check (default): prints verification summary" {
  run "$PY" "$REPO_DIR/bin/pithos_f_checks.py" --check
  [ "$status" -eq 0 ]
  [[ "$output" == *"[F1] Verifying"* ]]
}

@test "f --dry-run: prints what would be applied" {
  run "$PY" "$REPO_DIR/bin/pithos_f_checks.py" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[F1] === UFW FIREWALL DRY-RUN MODE"* ]]
}

@test "f --apply --dry-run: same as --dry-run" {
  run "$PY" "$REPO_DIR/bin/pithos_f_checks.py" --apply --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"[F1] === UFW FIREWALL DRY-RUN MODE"* ]]
}

@test "module: pithos_f_checks exposes all entrypoints" {
  run "$PY" -c "
import sys, os
sys.path.insert(0, os.path.join(os.environ['REPO_DIR'], 'bin'))
import pithos_f_checks as m
missing = [f for f in ('run_verify', 'run_f_dry_run', 'run_f_apply', 'detect_ufw_state', 'get_docker_networks', 'get_admin_lan_subnets', 'build_desired_rules') if not hasattr(m, f)]
assert not missing, missing
"
  [ "$status" -eq 0 ]
}

@test "opsec: F1 files carry no real names or hardcoded paths" {
  run grep -RniE '/home/[a-z][^/]*' "$REPO_DIR/bin/pithos_f_checks.py" "$REPO_DIR/tests/f-checks.bats" 2>/dev/null
  [ "$status" -eq 1 ]
}

@test "ufw table parser: detects pithos rules from canned REAL table format" {
  # Canned output matching the real 'ufw status' table format that the
  # F1 convergence fix (a053b22) was added to parse.  The 22/tcp rule
  # carries a "# pithos" comment and MUST be detected as a pithos rule.
  export PITHOS_TEST_UFW_OUTPUT="Status: active
To                       Action      From
--                       ------      ----
22/tcp                   ALLOW       10.10.100.0/24         # pithos
11434/tcp                DENY        anywhere
123/tcp                  ALLOW       anywhere
10.10.100.0/24           ALLOW       10.10.100.0/24         # pithos
+  10.10.100.0/24         ALLOW       10.10.100.0/24         # non-pithos comment
Default: allow (incoming)
Default: deny  (outgoing)
"

  run "$PY" -c "
import sys, os, json
sys.path.insert(0, os.path.join(os.environ['REPO_DIR'], 'bin'))
import pithos_f_checks as m
state = m.detect_ufw_state()
assert state['ufw_command_failed'] == False, 'success path must not set command failed'
assert len(state['pithos_rules']) > 0, 'must detect at least one pithos rule'
found_22 = any('22/tcp' in r['raw'] for r in state['pithos_rules'])
assert found_22, '22/tcp pithos rule must be detected'
print(json.dumps(state, indent=2))
"

  [ "$status" -eq 0 ]
  [[ "$output" == *'"ufw_command_failed": false'* ]]
  [[ "$output" == *'"pithos_rules"'* ]]
}
