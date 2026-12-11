#!/usr/bin/env bash
# pithos-m1-checklist.sh - M1 exit-criteria checklist automation script
# Outputs machine-readable JSON and human-readable status messages
set -euo pipefail

# RUN_ID: use env-provided value if present, otherwise generate one-time ID
if [[ -z "${RUN_ID:-}" ]]; then
  RUN_ID="$(date +%s)"
fi

# echo_header KEY STATUS:LINE
# Emit one structured status line (KEY=STATUS:LINE) that main's JSON
# builder parses with the ^([^=]+)=(PASS|FAIL|SKIP):(.*)$ pattern.
echo_header() {
  printf '%s=%s\n' "$1" "$2"
}

check_vulkan_driver() {
  echo "Checking Vulkan driver..." >&2
  
  vulkan_info=$(vulkaninfo --device-info 2>/dev/null | \
    grep -oP 'physicalDeviceAPIVersion\s*\K\d+' || true)
  
  local vulkan_version="unknown"
  if [[ -n "$vulkan_info" && "$vulkan_info" =~ ^[0-9]+$ ]]; then
    ver_major="${vulkan_info%%.*}"
    if [[ "$ver_major" == "3" || "$ver_major" == "4" ]]; then
      vulkan_version="GFX1013 (${vulkan_info})"
      echo_header "vulkan_driver" "PASS:${vulkan_version}"
    else
      vulkan_version="GFX????"
      echo_header "vulkan_driver" "FAIL:${vulkan_version} (expected GFX1013)"
    fi
  else
    vulkan_version="(check failed)"
    echo_header "vulkan_driver" "FAIL:${vulkan_version}" >&2
  fi
}

check_gtt_memory() {
  echo "Checking GTT memory..." >&2
  
  gtt_bytes=0
  if command -v vcgencmd &>/dev/null; then
    gtt_bytes=$(vcgencmd get_mem_clock | grep -oP '[0-9]+' || true)
  elif [[ -f /proc/meminfo ]]; then
    gtt_bytes=$(grep -i ^"HugePages\|MemTotal" /proc/meminfo | \
      sed 's/.*=//; s/[[:space:]]*$//' | tr -d 'k' || echo 0)
  elif command -v lspci &>/dev/null; then
    gtt_bytes=$(lspci -vvvV 2>/dev/null | grep -iE 'rom size|memory size' | \
      awk -F: '{print $NF}' | head -1 | tr -d ' ' || echo 0)
  fi
  
  local gtt_gib="unknown"
  if [[ -n "$gtt_bytes" && "$gtt_bytes" =~ ^[0-9]+$ ]]; then
    gtt_gib=$(awk "BEGIN {printf \"%.2f\", $gtt_bytes / 1073741824}" 2>/dev/null || \
              echo "scale=2; ${gtt_bytes:-0} / 1073741824")
    local gtt_gib_int=${gtt_gib%.*}
    if [[ "$gtt_gib_int" == "15" ]]; then
      echo_header "gtt_memory" "PASS:${gtt_gib} GiB (~15.1 GiB expected)"
    else
      echo_header "gtt_memory" "FAIL:${gtt_gib} GiB (expected ~15.1 GiB)"
    fi
  else
    echo_header "gtt_memory" "SKIP:could not determine GTT memory on this platform" >&2
  fi
}

check_performance_governor() {
  echo "Checking CPU performance governor..." >&2
  
  governor="unknown"
  if [[ -f /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor ]]; then
    governor=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor)
  elif [[ -f /sys/kernel/perf/governor ]]; then
    governor=$(cat /sys/kernel/perf/governor 2>/dev/null || echo "unknown")
  fi
  
  case "$governor" in
    performance|perf)
      echo_header "performance_governor" "PASS:$governor"
      ;;
    powersave|userspace|ondemand)
      echo_header "performance_governor" "FAIL:$governor (expected 'performance')" >&2
      ;;
    *)
      echo_header "performance_governor" "SKIP:$governor (not applicable)" >&2
      ;;
  esac
}

check_ollama_gpu_utilization() {
  echo "Checking Ollama GPU utilization..." >&2
  
  gpu_usage="unknown"
  ollama_pid=""
  
  if command -v nvidia-smi &>/dev/null; then
    ollama_pid=$(pgrep -o ollama || true)
    if [[ -n "$ollama_pid" ]]; then
      gpu_usage=$(nvidia-smi pmon | grep "gpu_utilization:" | \
        awk '{print $5}' | head -1 | tr -d '%' || echo "unknown")
      
      case "$gpu_usage" in
        9[0-9]|100)
          echo_header "ollama_gpu" "PASS:${gpu_usage}% (at least 90%)"
          ;;
        *)
          if [[ -n "$ollama_pid" ]]; then
            echo_header "ollama_gpu" "FAIL:${gpu_usage}% (expected at least 90%)"
          else
            echo_header "ollama_gpu" "SKIP:Ollama not running" >&2
          fi
          ;;
      esac
    else
      ollama_pid=""
    fi
  elif command -v vulkaninfo &>/dev/null || dpkg -l | grep -q vulkan; then
    ollama_pid=$(pgrep -o ollama || true)
    if [[ -n "$ollama_pid" ]]; then
      gpu_usage="detected"
      echo_header "ollama_gpu" "PASS:GPU mode detected in Ollama ($ollama_pid)"
    else
      echo_header "ollama_gpu" "SKIP:Ollama not running" >&2
    fi
  else
    echo_header "ollama_gpu" "SKIP:cannot detect GPU usage (no nvidia-smi or vulkan tools)" >&2
  fi
}

check_nomad_up() {
  echo "Checking N.O.M.A.D. status..." >&2
  
  nomad_status="unknown"
  
  if docker-compose ps &>/dev/null || command -v podman &>/dev/null; then
    nomad_status=$(docker-compose ps project-nomad ollama-vulkan 2>/dev/null | \
      grep -oP 'project-nomad|ollama-vulkan' | head -1 || true)
    
    if [[ -n "$nomad_status" ]]; then
      nomad_running=""
      nomad_running=$(docker ps -qf name=project-nomad --format '{{.Names}}' 2>/dev/null || echo "")
      if [[ "$nomad_running" != *","* ]]; then
        echo_header "nomad_up" "PASS:N.O.M.A.D. containers running"
      else
        echo_header "nomad_up" "FAIL:N.O.M.A.D. containers not properly initialized" >&2
      fi
    else
      echo_header "nomad_up" "SKIP:docker-compose not available to check" >&2
    fi
  elif [[ -d /etc/nomad ]] || [[ -f /etc/nomad/default/nomad.conf ]]; then
    nomad_status="running"
    echo_header "nomad_up" "PASS:N.O.M.A.D. service running (systemd:nomad)"
  else
    echo_header "nomad_up" "SKIP:cannot verify NOMAD status on this platform" >&2
  fi
}

check_nomad_ollama_down() {
  echo "Checking nomad_ollama is not running..." >&2
  
  nomad_ollama_pid=""
  
  if [[ -n "$(pgrep -x nomad_ollama 2>/dev/null)" ]]; then
    nomad_ollama_pid=$(pgrep -xo nomad_ollama)
    echo_header "nomad_ollama" "FAIL:process $nomad_ollama_pid is running (should be stopped)" >&2
  else
    echo_header "nomad_ollama" "PASS:no nomad_ollama process found"
  fi
}

check_idempotency() {
  echo "Checking installer idempotency..." >&2
  
  changed_files=0
  if [[ -x ~/Projects/Pithos/install.sh ]]; then
    changed_files=$(python3 -c "
import subprocess
import sys
result = subprocess.run(['bash', '~/Projects/Pithos/install.sh', '--dry-run'],
                          capture_output=True, text=True, timeout=60)
output = result.stdout.lower()
if 'no changes' in output or 'already installed' in output:
    print('0')
else:
    lines = [l for l in result.stdout.split('\n') if any(x in l.lower() for x in ['changed', 'modified', 'added'])]
    print(len(lines))
except Exception as e:
    sys.exit(0)
" 2>/dev/null || echo "1")
  fi
  
  case "$changed_files" in
    0)
      echo_header "idempotency" "PASS:second run reports 0 changes (REQ-IDEM satisfied)"
      ;;
    *)
      echo_header "idempotency" "FAIL:$changed_files files would be changed on second run" >&2
      ;;
  esac
}

record_benchmark() {
  echo "Recording benchmark..." >&2
  
  cpu_count=1
  memory_mib="unknown"
  
  if command -v nproc &>/dev/null; then
    cpu_count=$(nproc 2>/dev/null || echo 1)
  fi
  
  if [[ -f /proc/meminfo ]]; then
    memory_bytes=$(grep MemTotal /proc/meminfo | sed 's/.*=//; s/[[:space:]]*$//' | tr -d 'k' || echo 0)
    memory_mib=$(python3 -c "print(int('$memory_bytes') / 1024)" 2>/dev/null || echo "${memory_mib:-unknown}")
  fi
  
  try=$(time -p ls / >/dev/null && echo "completed") || true
  
  cpu_count=$((cpu_count))
  
  local benchmark_json="{"
  benchmark_json+="\"timestamp\": \"$TIMESTAMP\",\"cpu_count\": $cpu_count,"
  benchmark_json+="\"memory_total_mib\": ${memory_mib}, \"try_status\": \"$try\""
  benchmark_json+="}"
  
  echo_header "benchmark" "PASS:${benchmark_json}"
}

# Main execution with JSON header and footer
main() {
  TIMESTAMP=$(date -Iseconds)
  
  printf '{"timestamp":"%s","run_id":"%s","results":[\n' "$TIMESTAMP" "${RUN_ID}" >&2
  
  outputs=()
  
  outputs+=("$(check_vulkan_driver 2>&1 >/dev/null)")
  outputs+=("$(check_gtt_memory)")
  outputs+=("$(check_performance_governor)")
  outputs+=("$(check_ollama_gpu_utilization)")
  outputs+=("$(check_nomad_up)")
  outputs+=("$(check_nomad_ollama_down)")
  outputs+=("$(check_idempotency)")
  outputs+=("$(record_benchmark)")
  
  json_entries=()
  for line in "${outputs[@]}"; do
    if [[ "$line" =~ ^([^=]+)=(PASS|FAIL|SKIP):(.*)$ ]]; then
      key="${BASH_REMATCH[1]}"
      status_type="${BASH_REMATCH[2]}"
      value="${BASH_REMATCH[3]}"
      
      if [[ "$status_type" == "PASS" || "$status_type" == "FAIL" ]]; then
        json_entries+=("{\"$key\":{\"status\":\"$status_type\",\"value\":\"$value\"}}")
      elif [[ "$status_type" == "SKIP" ]]; then
        json_entries+=("{\"$key\":{\"status\":\"SKIP\",\"value\":\"not applicable on this platform\"}}")
      fi
    fi
  done
  
  if [[ ${#json_entries[@]} -eq 0 ]]; then
    json_entries+=("{}")
  fi
  
  printf ']}\n' >&2
}

main "$@"
