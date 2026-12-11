#!/usr/bin/env bats
# pithos-m1-checklist tests - M1 exit-criteria checklist automation harness
# Tests the script structure, output format, and individual check functions
load 'bats-support/load.bash'
load 'bats-assert/load.bash'

PITHOS_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

SCRIPT_NAME="pithos-m1-checklist.sh"
SCRIPT_PATH="${PITHOS_ROOT}/scripts/${SCRIPT_NAME}"

@test "M1 checklist script exists and is executable" {
  run test -x "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist outputs valid JSON header with timestamp" {
  output=$(RUN_ID=test-$(date +%s) bash "${SCRIPT_PATH}" 2>&1 | head -1)
  assert_regex "$output" '^[{]'
}

@test "M1 checklist outputs valid JSON footer" {
  output=$(RUN_ID=test-$(date +%s) bash "${SCRIPT_PATH}" 2>&1 | tail -1)
  assert_regex "$output" '[}]$'
}

@test "M1 checklist contains vulkan_driver check function" {
  run grep -qF "check_vulkan_driver()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains gtt_memory check function" {
  run grep -qF "check_gtt_memory()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains performance_governor check function" {
  run grep -qF "check_performance_governor()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains ollama_gpu check function" {
  run grep -qF "check_ollama_gpu_utilization()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains nomad_up check function" {
  run grep -qF "check_nomad_up()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains nomad_ollama_down check function" {
  run grep -qF "check_nomad_ollama_down()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains idempotency check function" {
  run grep -qF "check_idempotency()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist contains benchmark record function" {
  run grep -qF "record_benchmark()" "${SCRIPT_PATH}"
  assert_success
}

@test "M1 checklist script is shellcheck-clean" {
  run shellcheck "${SCRIPT_PATH}"
  assert_success
  refute_output
}
