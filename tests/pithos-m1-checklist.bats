#!/usr/bin/env bats
# pithos-m1-checklist tests - M1 exit-criteria checklist automation harness
# Tests the script structure, output format, and individual check functions
load bats-support
load bats-assert

PITHOS_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

SCRIPT_NAME="pithos-m1-checklist.sh"
SCRIPT_PATH="${PITHOS_ROOT}/scripts/${SCRIPT_NAME}"

@test "M1 checklist script exists and is executable" {
  assert_true test -x "${SCRIPT_PATH}", "Script should be executable"
}

@test "M1 checklist outputs valid JSON header with timestamp" {
  output=$(RUN_ID=test-$(date +%s) bash "${SCRIPT_PATH}" 2>&1 | head -1)
  assert_match '^\{', "$output", "Expected JSON object start in first line"
}

@test "M1 checklist outputs valid JSON footer" {
  output=$(RUN_ID=test-$(date +%s) bash "${SCRIPT_PATH}" 2>&1 | tail -1)
  assert_match '\}$', "$output", "Expected JSON object end in last line"
}

@test "M1 checklist contains vulkan_driver check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_vulkan_driver()", "Script should have check_vulkan_driver()"
}

@test "M1 checklist contains gtt_memory check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_gtt_memory()", "Script should have check_gtt_memory()"
}

@test "M1 checklist contains performance_governor check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_performance_governor()", "Script should have check_performance_governor()"
}

@test "M1 checklist contains ollama_gpu check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_ollama_gpu_utilization()", "Script should have check_ollama_gpu_utilization()"
}

@test "M1 checklist contains nomad_up check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_nomad_up()", "Script should have check_nomad_up()"
}

@test "M1 checklist contains nomad_ollama_down check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_nomad_ollama_down()", "Script should have check_nomad_ollama_down()"
}

@test "M1 checklist contains idempotency check function" {
  assert_file_contains "${SCRIPT_PATH}", "check_idempotency()", "Script should have check_idempotency()"
}

@test "M1 checklist contains benchmark record function" {
  assert_file_contains "${SCRIPT_PATH}", "record_benchmark()", "Script should have record_benchmark()"
}

@test "M1 checklist script is shellcheck-clean" {
  output=$(shellcheck "${SCRIPT_PATH}" >/dev/null 2>&1)
  if [[ $? -eq 0 ]]; then
    assert_true true, "Script passed shellcheck validation"
  else
    assert_false true, "Script failed shellcheck: $output"
  fi
}
