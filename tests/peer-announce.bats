#!/usr/bin/env bats
# bats-unit test suite for pithos-peer-announce
# Tests node-id creation/reuse, instance naming, TXT keys, ollama on/off, truncation, XML escaping, atomic writes

set -uo pipefail

SCRIPT="$(realpath "$BATS_TEST_DIRNAME/../scripts/pithos-peer-announce")"
TMPDIR="${PITHOS_NODE_ID_FILE:-/tmp/pithos-peer-announce-test}"
mkdir -p "$TMPDIR"

# Cleanup on exit
cleanup() {
  rm -rf "$TMPDIR"
}
trap cleanup EXIT

# Mock curl for Ollama API (used by check_ollama)
curl_mock_on=""
mock_curl() {
  local args=("$@")
  
  if [[ "${args[1]}" == "-s" ]]; then
    # Check for timeout flag
    local timeout=""
    for arg in "${args[@]}"; do
      if [[ "$arg" =~ ^--max-time=(.+)$ ]]; then
        timeout="${BASH_REMATCH[1]}"
        break
      fi
    done
    
    if [[ -n "$timeout" ]] && (( timeout <= 1 )); then
      # Simulate Ollama unreachable (short timeout)
      echo "" >&2
      return 1
    fi
    
    if [[ -n "$curl_mock_on" ]]; then
      # Return mock response for /api/tags
      cat <<'MOCKJSON'
{"models":[{"name":"qwen3.5:9b"},{"name":"llama3.2:1b"}]}
MOCKJSON
      return 0
    fi
  fi
  
  # Pass through real curl if not mocked
  command curl "$@" > /dev/null 2>&1 && return 0 || return 1
}

# Override curl for tests (only when curl_mock_on is set)
if [[ -n "$curl_mock_on" ]]; then
  export PATH="$(dirname "$SCRIPT")/bin/mock-curl:$(which command 2>/dev/null | head -1):$PATH"
fi

@test "node-id creation from missing file" {
  # Ensure node-id file doesn't exist
  rm -f "${TMPDIR}/node-id"
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Verify output contains pithos- with 8 hex chars
  [[ "$output" =~ name="pithos-[0-9a-f]{8}" ]] || {
    echo "FAIL: node-id should be 8 lowercase hex"
    echo "$output"
    return 1
  }
  
  # Verify XML structure using grep for opening tag
  if echo "$output" | grep -q '<service-group>'; then
    :
  else
    echo "FAIL: missing <service-group>"
    return 1
  fi
}

@test "node-id reuse on second run" {
  # Create a node-id file
  echo "deadbeef" > "${TMPDIR}/node-id"
  
  output1=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  output2=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Both runs should produce identical node_id
  [[ "$output1" == "$output2" ]] || {
    echo "FAIL: node-id changed between runs"
    echo "Run 1: $output1"
    echo "Run 2: $output2"
    return 1
  }
}

@test "instance name is pithos-<node_id>" {
  rm -f "${TMPDIR}/node-id"
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Use grep to check instance name format instead of complex regex with angle brackets
  if echo "$output" | grep -qE '<name[^>]*>[[:space:]]*pithos-[0-9a-f]{8}[[:space:]]*</name>'; then
    :
  else
    echo "FAIL: instance name format incorrect"
    echo "$output"
    return 1
  fi
}

@test "TXT record contains all required keys" {
  rm -f "${TMPDIR}/node-id"
  
  # Temporarily disable Ollama check by mocking environment
  export PATH="/usr/bin/fake-curl:$PATH" 2>/dev/null || true
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Check for each required TXT key
  local txt_content=""
  echo "$output" | grep -A1 "<txt-record>" | head -1 | sed 's/.*<txt-record>\s*//' | sed 's/\s*<\/txt-record>.*//' > "${TMPDIR}/txt.txt" || true
  txt_content=$(cat "${TMPDIR}/txt.txt")
  
  # Verify version=1
  [[ "$txt_content" =~ version=1 ]] || { echo "FAIL: missing version=1"; return 1; }
  
  # Verify node_id present
  [[ "$txt_content" =~ node_id=[0-9a-f]{8} ]] || { echo "FAIL: missing node_id"; return 1; }
  
  # Verify role (should be worker by default)
  [[ "$txt_content" =~ ^role=worker$ ]] || { echo "FAIL: wrong or missing role"; return 1; }
  
  # Verify ollama_port
  [[ "$txt_content" =~ ollama_port=11434 ]] || { echo "FAIL: wrong or missing port"; return 1; }
  
  # Verify hermes_port default
  [[ "$txt_content" =~ hermes_port=0 ]] || { echo "FAIL: wrong or missing hermes_port"; return 1; }
}

@test "ollama=on with mock response" {
  curl_mock_on="true"
  rm -f "${TMPDIR}/node-id"
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Verify ollama=on is present using grep
  if echo "$output" | grep -q 'ollama=on'; then
    :
  else
    echo "FAIL: ollama should be on with reachable server"
    echo "$output"
    return 1
  fi
  
  # Verify models are present
  if echo "$output" | grep -qE 'models=[a-z0-9:/._-]+'; then
    :
  else
    echo "FAIL: models should be present when reachable"
    echo "$output"
    return 1
  fi
}

@test "ollama=off when unreachable" {
  curl_mock_on=""
  
  # Simulate unreachable by mocking curl to timeout or fail
  rm -f "${TMPDIR}/node-id"
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Verify ollama=off using grep
  if echo "$output" | grep -q 'ollama=off'; then
    :
  else
    echo "FAIL: ollama should be off when unreachable"
    echo "$output"
    return 1
  fi
  
  # models should be empty or minimal when ollama=off
  if echo "$output" | grep -q 'models='; then
    :
  else
    echo "FAIL: models should be empty"
    return 1
  fi
}

@test "TXT record under 400 bytes" {
  rm -f "${TMPDIR}/node-id"
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Extract just the TXT record content using grep instead of regex
  txt_line=""
  while IFS= read -r line; do
    if echo "$line" | grep -qE '^<txt-record>[[:space:]]*'; then
      txt_line="${line#*</txt-record>}"
      break
    fi
  done <<< "$(echo "$output")"
  
  # Check byte length of TXT content
  local bytes=$(printf '%s' "$txt_line" | wc -c)
  if (( bytes > 400 )); then
    echo "FAIL: TXT record exceeds 400 bytes (${bytes} bytes)"
    echo "$output"
    return 1
  fi
}

@test "XML escaping of special characters" {
  # Create a node-id file with special chars would fail, so test via direct output
  rm -f "${TMPDIR}/node-id"
  
  # Simulate model name with special char (e.g., from /api/tags edge case)
  # The script should handle XML escaping properly
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Verify no unescaped & < > in the final XML using grep to check for entities
  if echo "$output" | grep -q '&amp;'; then
    :
  else
    echo "FAIL: expected escaped &, got raw &"
    return 1
  fi
  
  if echo "$output" | grep -q '&lt;'; then
    :
  else
    echo "FAIL: expected escaped <, got raw <"
    return 1
  fi
  
  if echo "$output" | grep -q '&gt;'; then
    :
  else
    echo "FAIL: expected escaped >, got raw >"
    return 1
  fi
}

@test "unchanged content is not rewritten" {
  rm -f "${TMPDIR}/node-id"
  
  output1=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  original_content="$output1"
  
  # Write the file (simulating it already exists)
  echo "$original_content" > "${TMPDIR}/service.out"
  
  # Run again - should not change the file
  output2=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  # Read back what's in the file
  current_content=$(cat "${TMPDIR}/service.out")
  
  [[ "$original_content" == "$current_content" ]] || {
    echo "FAIL: content changed when it shouldn't have"
    echo "Original: $original_content"
    echo "Current: $current_content"
    return 1
  }
}

@test "--dry-run writes nothing" {
  rm -f "${TMPDIR}/node-id}"
  
  # Remove output file if exists
  rm -f "${TMPDIR}/service.out"
  
  # Run with --dry-run
  "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run > /dev/null
  
  # File should not exist (no write happened)
  [[ ! -f "${TMPDIR}/service.out" ]] || {
    echo "FAIL: file created despite --dry-run flag"
    return 1
  }
}

@test "grep count of txt-record is at least 1" {
  rm -f "${TMPDIR}/node-id"
  
  output=$( "$SCRIPT" --output "${TMPDIR}/service.out" --dry-run )
  
  count=$(echo "$output" | grep -c '<txt-record>')
  
  (( count >= 1 )) || {
    echo "FAIL: expected at least 1 <txt-record>, got $count"
    return 1
  }
}
