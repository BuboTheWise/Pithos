#!/usr/bin/env bats
# pithos-m1-checklist tests - M1 exit-criteria checklist automation harness
# Tests the script structure, output format, and individual check functions

PITHOS_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

SCRIPT_NAME="pithos-m1-checklist.sh"
SCRIPT_PATH="${PITHOS_ROOT}/scripts/${SCRIPT_NAME}"

@test "M1 checklist script exists and is executable" {
  run test -x "${SCRIPT_PATH}"
  [[ $status -eq 0 ]] || fail "M1 checklist script should be executable"
}

@test "M1 checklist outputs valid JSON header with timestamp" {
  output=$(RUN_ID=test-$(date +%s) bash "${SCRIPT_PATH}" 2>&1 | head -1)
  [[ "$output" == "{"* ]] || fail "Expected JSON object start in first line"
}

@test "M1 checklist outputs valid JSON footer" {
  output=$(RUN_ID=test-$(date +%s) bash "${SCRIPT_PATH}" 2>&1 | tail -1)
  [[ "$output" == *"}"* ]] || fail "Expected JSON object end in last line"
}

@test "M1 checklist contains vulkan_driver check function" {
  grep -q 'check_vulkan_driver()' "${SCRIPT_PATH}" || fail "Script should have check_vulkan_driver()"
}

@test "M1 checklist contains gtt_memory check function" {
  grep -q 'check_gtt_memory()' "${SCRIPT_PATH}" || fail "Script should have check_gtt_memory()"
}

@test "M1 checklist contains performance_governor check function" {
  grep -q 'check_performance_governor()' "${SCRIPT_PATH}" || fail "Script should have check_performance_governor()"
}

@test "M1 checklist contains ollama_gpu check function" {
  grep -q 'check_ollama_gpu_utilization()' "${SCRIPT_PATH}" || fail "Script should have check_ollama_gpu_utilization()"
}

@test "M1 checklist contains nomad_up check function" {
  grep -q 'check_nomad_up()' "${SCRIPT_PATH}" || fail "Script should have check_nomad_up()"
}

@test "M1 checklist contains nomad_ollama_down check function" {
  grep -q 'check_nomad_ollama_down()' "${SCRIPT_PATH}" || fail "Script should have check_nomad_ollama_down()"
}

@test "M1 checklist contains idempotency check function" {
  grep -q 'check_idempotency()' "${SCRIPT_PATH}" || fail "Script should have check_idempotency()"
}

@test "M1 checklist contains benchmark record function" {
  grep -q 'record_benchmark()' "${SCRIPT_PATH}" || fail "Script should have record_benchmark()"
}

@test "M1 checklist script is shellcheck-clean" {
  run shellcheck "${SCRIPT_PATH}" >/dev/null 2>&1
  [[ $status -eq 0 ]] || fail "Script failed shellcheck validation"
}
