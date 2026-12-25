#!/usr/bin/env bats
# phase4-models.bats — Issue #131-C / CLI-SPEC §2.2 (install Phase 4: models).
# Static wiring checks of _run_phase_four() in bin/pithos plus mocked execution
# against tests/phase4_driver.py (_cmd replaced by an ollama recorder; no real
# `ollama` binary or network is ever touched).

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
BIN="$REPO_ROOT/bin/pithos"
DRIVER="$REPO_ROOT/tests/phase4_driver.py"

setup() { WORKDIR="$(mktemp -d)"; }
teardown() { rm -rf "${WORKDIR:-}"; }

@test "bin/pithos compiles (py_compile exit 0)" {
  run python3 -m py_compile "$BIN"
  [ "$status" -eq 0 ]
}

@test "phase four failure exit code constant is 24" {
  run grep -q 'EXIT_PHASE_FOUR_FAILURE = 24' "$BIN"
  [ "$status" -eq 0 ]
}

@test "install subparser declares --model, --server-model and --no-model" {
  run grep -q '"--no-model"' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q '"--model"' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q '"--server-model"' "$BIN"
  [ "$status" -eq 0 ]
}

@test "empty OllamapullModels stub is gone from the install path" {
  # The old _run_ollama_install/_run_phase entry must not survive anywhere.
  run grep -q '_run_ollama_install' "$BIN"
  [ "$status" -ne 0 ]
  # Phase 4 wired into _run_install, aborting with 24 on FAIL.
  run grep -q '_run_phase_four(step_engine, args)' "$BIN"
  [ "$status" -eq 0 ]
  run grep -q 'return EXIT_PHASE_FOUR_FAILURE' "$BIN"
  [ "$status" -eq 0 ]
}

@test "_run_install wires phase four after phase three, aborting with 24" {
  l_p3=$(awk '/Phase 3: configuring Ollama service/ {print NR}' "$BIN")
  l_p4=$(awk '/Phase 4: checking and pulling Ollama models/ {print NR}' "$BIN")
  [ -n "$l_p3" ] && [ -n "$l_p4" ]
  [ "$l_p3" -lt "$l_p4" ]
}

@test "mocked model present converges to OK with no pull" {
  run env P4_INSTALLED="qwen3.5:9b" python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"OK:"* ]]
  # `ollama list` ran, nothing was pulled.
  [ -e "$WORKDIR/p4_list" ]
  [ ! -e "$WORKDIR/p4_pulls.log" ]
}

@test "mocked model missing is pulled exactly once (CHANGE)" {
  run env P4_INSTALLED="" python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CHANGE:"* ]]
  grep -q '^qwen3\.5:9b$' "$WORKDIR/p4_pulls.log"
  # Default model only — no server model without the flag.
  [ "$(wc -l < "$WORKDIR/p4_pulls.log")" = "1" ]
}

@test "mocked --no-model skips presence check and pulls entirely" {
  run env P4_INSTALLED="" python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" --no-model
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"SKIP:"* ]]
  [ ! -e "$WORKDIR/p4_list" ]
  [ ! -e "$WORKDIR/p4_pulls.log" ]
}

@test "mocked --server-model pulls only the missing extra, chat model stays OK" {
  run env P4_INSTALLED="qwen3.5:9b" python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" \
      --server-model "hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  grep -q '^hf\.co/unsloth/Qwen3\.6-35B-A3B-GGUF:UD-IQ2_M$' "$WORKDIR/p4_pulls.log"
  [ "$(wc -l < "$WORKDIR/p4_pulls.log")" = "1" ]
}

@test "mocked pull failure fails after three retry attempts (REQ §2.2)" {
  run env P4_INSTALLED="" P4_PULL_RC=1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=models|FAIL|"* ]]
  [[ "$output" == *"after 3 attempts"* ]]
  # §2.2: a failed pull is retried three times with backoff.
  [ "$(wc -l < "$WORKDIR/p4_pulls.log")" = "3" ]
}

@test "mocked dry-run reports the missing model without pulling" {
  run env P4_INSTALLED="" python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR" dry
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  [[ "$output" == *"CHANGE: would pull missing model qwen3.5:9b"* ]]
  [ ! -e "$WORKDIR/p4_pulls.log" ]
}

@test "mocked ollama list failure returns FAIL (caller exits 24)" {
  run env P4_LIST_RC=1 python3 "$DRIVER" "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=models|FAIL|"* ]]
  [ ! -e "$WORKDIR/p4_pulls.log" ]
}

@test "mocked PITHOS_MODEL env overrides the default tag when no flag given" {
  run env P4_INSTALLED="" PITHOS_MODEL="llama3.2:3b" python3 "$DRIVER" \
      "$REPO_ROOT/bin" "$WORKDIR"
  [ "$status" -eq 0 ]
  [[ "$output" == *"RESULT=None"* ]]
  grep -q '^llama3\.2:3b$' "$WORKDIR/p4_pulls.log"
}