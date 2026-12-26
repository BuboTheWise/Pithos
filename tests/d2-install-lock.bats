#!/usr/bin/env bats
# Static + mocked checks for the IDEM-10 installer lock (issue #128, D2).
#
# The lock is a non-blocking exclusive fcntl.flock on /run/pithos.lock
# (PITHOS_LOCK_FILE override for tests); a second concurrent installer exits
# EXIT_LOCKED (4) without touching the system.
#
# Static greps + mocked driver (d2_lock_driver.py) — no root, no network, no
# system changes. The two CLI runs below exit in the _run_install preamble
# (before phase 0), so they also need no root and no network.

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

@test "fcntl is imported and _LOCK_FD is a module-level retained fd" {
  grep -q '^import fcntl' "$BIN"
  grep -q '_LOCK_FD = None' "$BIN"
}

@test "_acquire_lock: O_CREAT|O_RDWR open, non-blocking exclusive flock, reuses EXIT_LOCKED" {
  grep -q 'def _acquire_lock' "$BIN"
  grep -q 'os.O_CREAT | os.O_RDWR' "$BIN"
  grep -q 'fcntl.LOCK_EX | fcntl.LOCK_NB' "$BIN"
  grep -q 'sys.exit(EXIT_LOCKED)' "$BIN"
  # the exit-code 4 constant is defined exactly once (reused, not redefined)
  [ "$(grep -c 'EXIT_LOCKED = 4' "$BIN")" -eq 1 ]
}

@test "_run_install preamble calls _acquire_lock()" {
  # Window widened from -A20 for #128 part 2: the read-only --print-config
  # early-return block now sits between the def and the lock acquisition.
  grep -A30 'def _run_install(' "$BIN" | grep -q '_acquire_lock()'
}

@test "mocked driver: uncontended acquire retains fd; second acquire exits 4" {
  python3 "$REPO_ROOT/tests/d2_lock_driver.py" "$REPO_ROOT/bin" "$WORK" \
    | grep -q '^RESULT=PASS$'
}

@test "two concurrent installs: second exits EXIT_LOCKED (4), fast" {
  LOCK="$WORK/pithos.lock"
  # First installer: holds the exclusive flock in the background.
  python3 -c 'import fcntl,os,sys,time; fd=os.open(sys.argv[1],os.O_CREAT|os.O_RDWR); fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB); time.sleep(30)' "$LOCK" &
  HOLDER=$!
  sleep 1
  # Second installer: refused in the preamble with exit 4 (no blocking wait).
  run env PITHOS_LOCK_FILE="$LOCK" timeout 5 python3 "$BIN" install </dev/null
  [ "$status" -eq 4 ]
  kill "$HOLDER" 2>/dev/null || true
}

@test "uncontended install proceeds past the lock (not a lock refusal)" {
  LOCK="$WORK/pithos.lock"
  run env PITHOS_LOCK_FILE="$LOCK" timeout 90 python3 "$BIN" install </dev/null
  # 4 means the lock refused us — the failure this test guards against.
  [ "$status" -ne 4 ]
  # The lock file was created: the lock was acquired before the run continued.
  [ -e "$LOCK" ]
}
