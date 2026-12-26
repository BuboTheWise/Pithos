#!/usr/bin/env bats
# Static + mocked checks for config-file handling and install-flag wiring
# (issue #128 part 2/2, CLI-SPEC section 2).
#
# Coverage: KEY=value parsing of the conf file with PITHOS_CONF override
# (never sourced), precedence flags > conf > defaults, --print-config exits 0
# without root or lock, non-root install refuses with exit 2 after acquiring
# the installer lock, and _write_conf round-trips via _load_conf.
#
# Static greps + CLI runs that exit in the _run_install preamble + mocked
# driver (c2_conf_flags_driver.py) — no root, no network, no system changes.

REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"

setup() {
  WORK="$(mktemp -d)"
}

teardown() {
  rm -rf "$WORK"
}

@test "bin/pithos compiles (py_compile exit 0)" {
  python3 -m py_compile "$BIN"
}

@test "conf path is PITHOS_CONF-overridable, default /etc/pithos/pithos.conf" {
  grep -q 'CONF_FILE = os.environ.get("PITHOS_CONF"' "$BIN"
  grep -q '/etc/pithos/pithos.conf' "$BIN"
}

@test "conf helpers exist and parsing is hand-rolled (never sourced)" {
  grep -q 'def _load_conf' "$BIN"
  grep -q 'def _write_conf' "$BIN"
  grep -q 'def _effective_config' "$BIN"
  # KEY=value via partition, not shell: no sourcing of the conf anywhere.
  grep -q 'line.partition("=")' "$BIN"
}

@test "install parser accepts --yes --plan --reboot --force --print-config" {
  run python3 "$BIN" install --help
  [ "$status" -eq 0 ]
  for flag in --yes --plan --reboot --force --print-config; do
    echo "$output" | grep -q -- "$flag"
  done
}

@test "defaults with no conf file present (missing file is silent, exit 0)" {
  run env PITHOS_CONF="$WORK/does-not-exist.conf" python3 "$BIN" install --print-config
  [ "$status" -eq 0 ]
  echo "$output" | grep -q '^PITHOS_MODEL=qwen3\.5:9b$'
  echo "$output" | grep -q '^PITHOS_HERMES=yes$'
}

@test "precedence: conf file overrides defaults, flags override the conf" {
  printf 'PITHOS_MODEL=conf-model:7b\nPITHOS_PULL_MODELS=no\n' > "$WORK/conf1"
  run env PITHOS_CONF="$WORK/conf1" python3 "$BIN" install --print-config
  [ "$status" -eq 0 ]
  echo "$output" | grep -q '^PITHOS_MODEL=conf-model:7b$'
  echo "$output" | grep -q '^PITHOS_PULL_MODELS=no$'

  # Acceptance step 1 of issue #128, verbatim.
  run env PITHOS_CONF="$WORK/conf1" python3 "$BIN" install --print-config \
    --no-hermes --model qwen3.5:9b
  [ "$status" -eq 0 ]
  echo "$output" | grep -q '^PITHOS_MODEL=qwen3\.5:9b$'
  echo "$output" | grep -q '^PITHOS_HERMES=no$'
}

@test "malformed conf line is skipped with a warning, run continues" {
  printf 'GOOD_KEY=good_value\nthis line has no equals sign\n' > "$WORK/conf-bad"
  run env PITHOS_CONF="$WORK/conf-bad" python3 "$BIN" install --print-config
  [ "$status" -eq 0 ]
  echo "$output" | grep -q 'skipping malformed line'
  echo "$output" | grep -q '^GOOD_KEY=good_value$'
}

@test "--print-config exits 0 even when the installer lock is held" {
  LOCK="$WORK/pithos.lock"
  python3 -c 'import fcntl,os,sys,time; fd=os.open(sys.argv[1],os.O_CREAT|os.O_RDWR); fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB); time.sleep(10)' "$LOCK" &
  HOLDER=$!
  sleep 1
  run env PITHOS_LOCK_FILE="$LOCK" timeout 15 python3 "$BIN" install --print-config </dev/null
  [ "$status" -eq 0 ]
  kill "$HOLDER" 2>/dev/null || true
}

@test "mocked driver: non-root install exits 2 after lock; conf round-trips" {
  python3 "$REPO_ROOT/tests/c2_conf_flags_driver.py" "$REPO_ROOT/bin" "$WORK" > "$WORK/driver.out"
  grep -q '^RESULT=exit:2$' "$WORK/driver.out"
  # The lock was acquired BEFORE the root refusal (preamble order).
  grep -q '^LOCKCREATED=yes$' "$WORK/driver.out"
  grep -q '^ROUNDTRIP=PASS$' "$WORK/driver.out"
}

@test "non-root CLI install without dry-run refuses with exit 2" {
  if [ "$(id -u)" -eq 0 ]; then
    skip "runner is root; determinism handled by the mocked driver test"
  fi
  LOCK="$WORK/pithos.lock"
  run env PITHOS_LOCK_FILE="$LOCK" timeout 15 python3 "$BIN" install </dev/null
  [ "$status" -eq 2 ]
  echo "$output" | grep -qi 'requires root'
  [ -e "$LOCK" ]
}