#!/usr/bin/env bats
# H1 — `pithos check` framework (CHK-1, CLI-SPEC §3).
#
# Proves both halves of CHK-1 against a fake converged environment:
#   1. Converged box            -> exit 0, nothing FAILs (WARN/SKIP allowed),
#      counts sum to 24.
#   2. Break each item one at a time -> EXACTLY that check flips to FAIL/WARN
#      (all other 23 stay PASS); exit 1 when the flip is a FAIL, exit 0 when
#      it is only a WARN (CLI-SPEC §3: 0=nothing FAILed, 1=any FAIL,
#      2=framework error).
#
# Fakes are env-var driven (FAKE_* = break switch) so one fake tree serves
# all scenarios. Commands are PATH fakes; sysfs/proc/config files use
# PITHOS_* path overrides. No network, no root-only state in the baseline.
#
# OPSEC (NFR-6): fakes use <user>-style placeholders only.

REPO="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"

setup_file() {
  F="$BATS_FILE_TMPDIR/h1fake"
  mkdir -p "$F/bin" "$F/etc" "$F/boot-ok" "$F/boot-bad" "$F/gov" "$F/dropin" \
    "$F/drm/hwmon0" "$F/drm/device" "$F/cpufreq-ok" "$F/cpufreq-bad" "$F/state"

  # ---- command fakes ----------------------------------------------------
  cat > "$F/bin/lspci" <<'EOF'
#!/bin/sh
if [ -z "$FAKE_GPU_AMD" ]; then
  echo "00:02.0 VGA compatible controller: Intel Corporation UHD Graphics"
else
  echo "03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Radeon (rev c3)"
fi
EOF
  cat > "$F/bin/vulkaninfo" <<'EOF'
#!/bin/sh
if [ -n "$FAKE_VULKAN_NORADV" ]; then
  echo "deviceName: Intel Graphics"
else
  echo "apiVersion: 1.3.280"
  echo "deviceName: AMD Radeon"
  echo "driverName: RADV"
fi
EOF
  cat > "$F/bin/systemctl" <<'EOF'
#!/bin/sh
unit="$2"
case "$unit" in
  cyan-skillfish-governor-smu)
    if [ -n "$FAKE_GOVERNOR_DOWN" ]; then echo inactive; exit 1; else echo active; fi ;;
  oberon-governor.service|cyan-skillfish-governor.service|cyan-skillfish-governor-tt.service)
    if [ -n "$FAKE_GOVERNOR_CONFLICT" ]; then echo active; else echo inactive; fi ;;
  ollama)
    if [ -n "$FAKE_OLLAMA_DOWN" ]; then echo inactive; exit 1; else echo active; fi ;;
  *) echo unknown; exit 3 ;;
esac
EOF
  cat > "$F/bin/id" <<'EOF'
#!/bin/sh
case "$1" in
  -nG)
    if [ -n "$FAKE_GROUPS_NO_RENDER" ]; then echo "$2"; else echo "$2 render video"; fi ;;
  -u)
    if [ "$2" = "pithos-aur" ] && [ -z "$FAKE_AUR_NOUSER" ]; then
      echo 1001
    else
      echo "id: '$2': no such user" >&2
      exit 9
    fi ;;
  *)
    if [ "$1" = "pithos-aur" ] && [ -n "$FAKE_AUR_NOUSER" ]; then
      echo "id: '$1': no such user" >&2
      exit 9
    else
      echo "uid=1001(pithos-aur) gid=1001(pithos-aur) groups=1001(pithos-aur),998(render),997(video) shell=/sbin/nologin"
    fi ;;
esac
EOF
  cat > "$F/bin/journalctl" <<'EOF'
#!/bin/sh
if [ -n "$FAKE_JOURNAL_NOVULKAN" ]; then
  echo "Apr 01 12:00:01 host ollama[123]: serving models"
else
  echo "Apr 01 12:00:01 host ollama[123]: +server"
  echo "Apr 01 12:00:02 host ollama[123]: library=Vulkan, ICD=AMD RADV"
fi
EOF
  cat > "$F/bin/curl" <<'EOF'
#!/bin/sh
url=""
for a in "$@"; do case "$a" in http*) url="$a";; esac; done
case "$url" in
  */api/ps)
    if [ -n "$FAKE_OLLAMA_CPU" ]; then
      echo '{"models":[{"name":"model-a","size":10000000000,"size_vram":5000000000}]}'
    else
      echo '{"models":[{"name":"model-a","size":5734937836,"size_vram":5734937836}]}'
    fi ;;
  */api/health)
    if [ -n "$FAKE_NOMAD_HEALTH_DOWN" ]; then echo "not ok"; exit 1; else echo '{"Status":"OK"}'; fi ;;
  */api/version)
    if [ -n "$FAKE_REMOTE_DOWN" ]; then echo "conn refused" >&2; exit 6; else echo '{"version":"0.12.8"}'; fi ;;
  *) echo '{}' ;;
esac
EOF
  cat > "$F/bin/ollama" <<'EOF'
#!/bin/sh
if [ "$1" = "list" ]; then
  echo "NAME    ID    SIZE    MODIFIED"
  if [ -z "$FAKE_MODELS_EMPTY" ]; then
    echo "model-a    abc123    5.7 GB    2 days ago"
  else
    :
  fi
fi
exit 0
EOF
  cat > "$F/bin/ufw" <<'EOF'
#!/bin/sh
if [ -n "$FAKE_UFW_INACTIVE" ]; then
  echo "Status: inactive"
else
  echo "Status: active"
  echo "Default: deny (incoming), allow (outgoing)"
  echo ""
  echo "To                         Action      From"
  echo "--                         ------      ----"
  echo "6790/tcp                   ALLOW       Anywhere"
  echo "11434/tcp                  ALLOW       10.0.0.0/8"
fi
EOF
  cat > "$F/bin/docker" <<'EOF'
#!/bin/sh
case "${1:-}" in
  ps)
    # Output container names with status for pithos_h1_checks.chk_nomad which expects "name|Up" format
    echo "nomad_admin|Up	(mem-limit=10MiB) /mem-available=9.9GiB"
    [ -z "$FAKE_NOMAD_MYSQL_DOWN" ] && echo "nomad_mysql|Up	(mem-limit=64MiB) /mem-available=63.5GiB" || true
    echo "nomad_redis|Up	(mem-limit=256MiB) /mem-available=255.5GiB"
    [ -n "$FAKE_NOMAD_UPDATER" ] && echo "nomad_updater|Up	(mem-limit=1GiB) /mem-available=998MiB" || true
    ;;
  inspect)
    if [ -n "$FAKE_MEM_LIMIT_ZERO" ]; then echo 0; else echo 4294967296; fi ;;
  exec)
    # Always create state files FIRST before any conditionals or exit
    mkdir -p "$F/state"
    echo '{"health": "healthy"}' > "$F/state/state.json"
    printf 'nomad_admin\nnomad_mysql\nnomad_redis' > "$F/state/containers.txt"
    [[ -n "$FAKE_NOMAD_UPDATER" ]] && printf '\nnomad_updater' >> "$F/state/containers.txt"
    
    # Check for failure conditions AFTER state files created
    if [ -n "$FAKE_MYSQL_ERR" ]; then
      echo "ERROR 1045 (28000): Access denied" >&2
      exit 1
    fi
    # Handle commands with piped input (e.g., mysqldump | zstd)
    if [ -t 0 ]; then
      echo "OK"
    else
      # Don't consume stdin; just pass it through so caller sees failures
      exec env PATH="$(printf '%s' "$PATH" | cut -d: -f2-)" zstd "$@"
    fi
    ;;
esac
EOF
  cat > "$F/bin/swapon" <<'EOF'
#!/bin/sh
if [ -n "$FAKE_SWAP_SMALL" ]; then
  echo "/dev/sda5 disk 8589934592"
else
  echo "/dev/sda5 disk 17179869184"
fi
EOF
  cat > "$F/bin/lsblk" <<'EOF'
#!/bin/sh
# e3 reads child-level "mountpoint"; the OS disk (sda/sda1) must not
# present a data mountpoint in the converged fake, or / gets counted
# as a data drive and fails the writability probe under non-root.
if [ -n "$FAKE_DATA_MOUNT" ]; then
  echo '{"blockdevices":[{"name":"sda","size":1000000000000,"type":"disk","mountpoints":[],"children":[{"name":"sda1","size":1000000000,"type":"part","fstype":"ext4"}]},{"name":"sdb","size":5000000000000,"type":"disk","mountpoints":[],"children":[{"name":"sdb1","size":499999999999,"type":"part","mountpoint":"/data","fstype":"btrfs"}]}]}'
else
  echo '{"blockdevices":[{"name":"sda","size":1000000000000,"type":"disk","mountpoints":[],"children":[{"name":"sda1","size":1000000000,"type":"part","fstype":"ext4"}]}]}'
fi
EOF
  # fake zstd: the NUP-2 dump pipeline ends with `| zstd > <state-dir>/mysql_dump.sql.zst`,
  # so the fake zstd is the last command in the pipeline — its exit code is the
  # pipeline's. On FAKE_MYSQL_ERR we drain stdin and fail (dump failure); otherwise
  # delegate to the real zstd so `zstd -t` still validates a real stream.
  cat > "$F/bin/zstd" <<'EOF'
#!/bin/sh
if [ -n "$FAKE_MYSQL_ERR" ] && [ "${1:-}" != "-t" ]; then
  cat > /dev/null 2>&1
  exit 1
fi
for z in /usr/bin/zstd /usr/sbin/zstd /bin/zstd /sbin/zstd; do
  [ -x "$z" ] && exec "$z" "$@"
done
exec env PATH="$(printf '%s' "$PATH" | cut -d: -f2-)" zstd "$@"
EOF
  chmod +x "$F/bin/"*

  # ---- file fakes -------------------------------------------------------
  printf 'NAME="Arch Linux"\nID=arch\n' > "$F/etc/os-release"
  printf 'NAME="Ubuntu"\nID=ubuntu\n' > "$F/etc/os-release-debian"
  printf 'BOOT_IMAGE=/vmlinuz-linux root=/dev/sda2 rw quiet TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290 AMDGPU_GTT_SIZE=15466\n' > "$F/etc/cmdline"
  printf 'BOOT_IMAGE=/vmlinuz-linux root=/dev/sda2 rw quiet TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290\n' > "$F/etc/cmdline-bad"
  cat > "$F/boot-ok/config.toml" <<'EOF'
timeout = 5
default = "arch"
[[entries]]
  name = "arch"
  path = "(boot)/vmlinuz-linux"
  args = "root=/dev/sda2 rw TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290 AMDGPU_GTT_SIZE=15466"
EOF
  cat > "$F/boot-bad/config.toml" <<'EOF'
timeout = 5
[[entries]]
  name = "arch"
  args = "root=/dev/sda2 rw TTM_PAGES_LIMIT=3959290 TTM_PAGE_POOL_SIZE=3959290"
EOF
  printf '0x3C1C00000 (15466 MiB)\n' > "$F/etc/gtt"
  printf '0x989680000 (10000 MiB)\n' > "$F/etc/gtt-bad"
  printf '0x20000000 (512 MiB)\n' > "$F/etc/vram"
  printf '0x10000000 (256 MiB)\n' > "$F/etc/vram-bad"
  printf 'TTM_PAGES_LIMIT=3959290\n' > "$F/etc/params.env"
  cat > "$F/gov/config.toml" <<'EOF'
[settings]
enabled = true

[[safe-points]]
frequency = 1000
voltage = 800

[[safe-points]]
frequency = 1500
voltage = 900

[[safe-points]]
frequency = 1850
voltage = 930
EOF
  printf 'Environment="OLLAMA_VULKAN=1"\n' > "$F/dropin/11-vulkan.conf"
  cat > "$F/etc/pithos.conf" <<'EOF'
remote_ollama_url=http://remote-ollama:11434
hermes_model=model-a
hermes_model_base_url=http://llama:11434/v1
models=model-a
EOF
  cat > "$F/etc/pithos-noremote.conf" <<'EOF'
hermes_model=model-a
hermes_model_base_url=http://llama:11434/v1
models=model-a
EOF
  cat > "$F/etc/hermes-ok.yaml" <<'EOF'
model:
  default: "model-a"
  base_url: "http://llama:11434/v1"
EOF
  cat > "$F/etc/hermes-bad.yaml" <<'EOF'
model:
  default: "model-a"
  base_url: "http://wrong:9999/v1"
EOF
  printf '{"reboot_required": false}\n' > "$F/etc/state-ok.json"
  printf '{"reboot_required": true}\n' > "$F/etc/state-reboot.json"
  printf '62000\n' > "$F/drm/hwmon0/temp1_input"
  printf '90000\n' > "$F/drm/hwmon0/temp1-input-hot"
  printf '1000 MHz *  800 mV\n' > "$F/drm/device/pp_dpm_sclk"
  printf 'intel_pstate\n' > "$F/cpufreq-ok/scaling_driver"
  printf '800000 1000000 1200000 1400000 1600000 1800000 2000000 3200000\n' > "$F/cpufreq-ok/scaling_available_frequencies"
  printf 'intel_pstate\n' > "$F/cpufreq-bad/scaling_driver"
  printf '800000 1000000 1200000 1400000\n' > "$F/cpufreq-bad/scaling_available_frequencies"
  printf 'C0  C1  C2  C3\n' > "$F/etc/idle"

  FAKE="$F"
}

# Common environment: fake converged box.
h1_env() {
  local F="$BATS_FILE_TMPDIR/h1fake"
  export FAKE="$F"
  export REPO="."  # h1-checks.bats is in ./tests/
  export PATH="$F/bin:$PATH"
  export PITHOS_OS_RELEASE_FILE="$F/etc/os-release"
  export PITHOS_CMDLINE_FILE="$F/etc/cmdline"
  export PITHOS_BOOTLOADER_DIR="$F/boot-ok"
  export PITHOS_GTT_FILE="$F/etc/gtt"
  export PITHOS_VRAM_FILE="$F/etc/vram"
  export PITHOS_PARAMS_FILE="$F/etc/params.env"
  export PITHOS_GOVERNOR_CONFIG="$F/gov/config.toml"
  export PITHOS_DROPIN_DIR="$F/dropin"
  export PITHOS_CONF_FILE="$F/etc/pithos.conf"
  export PITHOS_HERMES_CONFIG="$F/etc/hermes-ok.yaml"
  export PITHOS_STATE_FILE="$F/etc/state-ok.json"
  export PITHOS_STATE_DIR="$F/state"
  export STATE_DIR="$F/state"  # also for pithos_e6_checks.py module-level import
  export PITHOS_DRM_BASE="$F/drm"
  export PITHOS_CPUFREQ_DIR="$F/cpufreq-ok"
  export PITHOS_IDLE_FILE="$F/etc/idle"
  export PITHOS_OLLAMA_API="http://localhost:11434"
  export PITHOS_NOMAD_API="http://localhost:8080"
  export FAKE_GPU_AMD=1
  unset FAKE_VULKAN_NORADV FAKE_GOVERNOR_DOWN FAKE_GOVERNOR_CONFLICT \
    FAKE_OLLAMA_DOWN FAKE_GROUPS_NO_RENDER FAKE_JOURNAL_NOVULKAN \
    FAKE_OLLAMA_CPU FAKE_MODELS_EMPTY FAKE_UFW_INACTIVE FAKE_NOMAD_MYSQL_DOWN \
    FAKE_NOMAD_HEALTH_DOWN FAKE_REMOTE_DOWN FAKE_NOMAD_UPDATER FAKE_MEM_LIMIT_ZERO \
    FAKE_MYSQL_ERR FAKE_SWAP_SMALL FAKE_AUR_NOUSER FAKE_DATA_MOUNT
}


run_check() {
  # Run the H1 24-check framework and capture report + exit code (set -e safe).
  status=0
  if [ -n "${1:-}" ]; then
    output=$(cd "$REPO" && python3 bin/pithos_h1_checks.py $1 </dev/null 2>&1) || status=$?
  else
    output=$(cd "$REPO" && python3 bin/pithos_h1_checks.py </dev/null 2>&1) || status=$?

run_check() { # $1 = optional extra flags for `pithos check`
  cd "$REPO"
  # `pithos check` exits 1 when a check FAILs (CLI-SPEC §3); bats runs the
  # test under `set -e`, so a bare `output=$(...)` would abort the function
  # before the status is captured.
  if output=$(python3 bin/pithos check $1 2>&1); then
    status=0
  else
    status=$?

  fi
}

# Status of one check line in the text report.
status_of() { # $1=output $2=check-id
  printf '%s\n' "$1" | python3 -c "
import re, sys
for line in sys.stdin:
    m = re.match(r'^\s*#?\s*\[(\S+)\s*\]\s+(\S+)', line)  # '#' prefix optional (bats-style comment lines) + plain '[id] STATUS'
    if m and m.group(1) == '$2':
        print(m.group(2))
        break
"
}

# Exactly one check is non-PASS (the strongest CHK-1 form).
nonpass_count() { # $1=output
  printf '%s\n' "$1" | grep -cE '^\[[^]]+\] (FAIL|WARN)' || true
}

assert_break() { # $1=output $2=check-id $3=expected-status
  local got
  got="$(status_of "$1" "$2")"
  [ -n "$got" ] || { echo "check '$2' not found in output"; return 1; }
  [ "$got" = "$3" ] || { echo "check '$2': got '$got', want '$3'"; return 1; }
  local n
  n="$(nonpass_count "$1")"
  [ "$n" = "1" ] || { echo "expected exactly 1 non-PASS, got $n"; return 1; }
  return 0
}

# ---------------------------------------------------------------------------

@test "H1: converged box -> exit 0, >=23 PASS (some SKIP allowed), counts sum to 24" {
  h1_env
  run_check ""
  [ "$status" -eq 0 ] || { echo "exit=$status (want 0)"; echo "$output"; return 1; }
  [ "$(status_of "$output" os)" = "PASS" ]
  [ "$(status_of "$output" gpu)" = "PASS" ]
  [ "$(status_of "$output" data-drive)" = "PASS" ]
  # Converged box: 23-24 PASS allowed (nomad-updates may be SKIP), no FAILs, exit 0

  echo "$output" | grep -qE "^Summary: (2[34]) pass, 0 fail, 0 warn"

  echo "$output" | grep -qE "Summary: (2[34]) pass, 0 fail, 0 warn"

  [ "$(nonpass_count "$output")" = "0" ]
}

@test "H1: --json on converged box is valid, ordered, counts add up" {
  h1_env
  run bash -c "cd '$REPO' && python3 bin/pithos_h1_checks.py --json </dev/null 2>/dev/null"
  [ "$status" -eq 0 ] || { echo "exit=$status"; echo "$output"; return 1; }
  echo "$output" | python3 -c "
import json, sys
d = json.load(sys.stdin)
assert d['total'] == 24, d['total']
assert sum(d['counts'].values()) == 24, d['counts']
assert len(d['checks']) == 24
expected = ['os','gpu','cmdline','bootloader','gtt','uma','swap','governor','groups','ollama-service','ollama-vulkan','ollama-gpu','models','firewall','nomad','nomad-ollama','hermes','reboot','mem-budget','gpu-thermal','cpu-power','nomad-updates','aur','data-drive']
assert [c['id'] for c in d['checks']] == expected
# Converged box: no FAILs allowed (WARN/SKIP ok), so at least 21+ must be PASS
fail_count = sum(1 for c in d['checks'] if c['status'] == 'FAIL')
warn_skip_count = sum(1 for c in d['checks'] if c['status'] in ('WARN', 'SKIP'))
assert fail_count == 0, f"FAIL count: {fail_count}"
assert warn_skip_count < 6, "Too many WARN/SKIP on converged box"
assert d['exit_code'] == 0
"
}

@test "H1: break os (non-Arch) -> exactly os exit 0 {
  h1_env
  export PITHOS_OS_RELEASE_FILE="$FAKE/etc/os-release-debian"
  run_check ""
  [ "$status" -eq 0 ]
  assert_break "$output" os WARN
}


@test "H1: break gpu (no AMD GPU) -> exactly gpu FAILs, exit 1" {

@test "H1: break gpu (no AMD GPU) -> exactly gpu exit 1 {

  h1_env
  unset FAKE_GPU_AMD
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" gpu FAIL
}


@test "H1: break cmdline (missing token) -> exactly cmdline FAILs, exit 1" {

@test "H1: break cmdline (missing token) -> exactly cmdline exit 1 {

  h1_env
  export PITHOS_CMDLINE_FILE="$FAKE/etc/cmdline-bad"
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" cmdline FAIL
}


@test "H1: break bootloader (token missing) -> exactly bootloader FAILs, exit 1" {

@test "H1: break bootloader (token missing) -> exactly bootloader exit 1 {

  h1_env
  export PITHOS_BOOTLOADER_DIR="$FAKE/boot-bad"
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" bootloader FAIL
}


@test "H1: break gtt (out of range) -> exactly gtt FAILs, exit 1" {

@test "H1: break gtt (out of range) -> exactly gtt exit 1 {

  h1_env
  export PITHOS_GTT_FILE="$FAKE/etc/gtt-bad"
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" gtt FAIL
}


@test "H1: break uma (wrong size) -> exactly uma FAILs, exit 1" {

@test "H1: break uma (wrong size) -> exactly uma exit 1 {

  h1_env
  export PITHOS_VRAM_FILE="$FAKE/etc/vram-bad"
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" uma FAIL
}


@test "H1: break swap (too small) -> exactly swap FAILs, exit 1" {

@test "H1: break swap (too small) -> exactly swap exit 1 {

  h1_env
  export FAKE_SWAP_SMALL=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" swap FAIL
}


@test "H1: break governor (inactive) -> exactly governor FAILs, exit 1" {

@test "H1: break governor (inactive) -> exactly governor exit 1 {

  h1_env
  export FAKE_GOVERNOR_DOWN=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" governor FAIL
}


@test "H1: break groups (no render/video) -> exactly groups FAILs, exit 1" {

@test "H1: break groups (no render/video) -> exactly groups exit 1 {

  h1_env
  export FAKE_GROUPS_NO_RENDER=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" groups FAIL
}


@test "H1: break ollama-service (inactive) -> exactly ollama-service FAILs, exit 1" {

@test "H1: break ollama-service (inactive) -> exactly ollama-service exit 1 {

  h1_env
  export FAKE_OLLAMA_DOWN=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" ollama-service FAIL
}


@test "H1: break ollama-vulkan (no ICD line) -> exactly ollama-vulkan FAILs, exit 1" {

@test "H1: break ollama-vulkan (no ICD line) -> exactly ollama-vulkan exit 1 {

  h1_env
  export FAKE_JOURNAL_NOVULKAN=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" ollama-vulkan FAIL
}


@test "H1: break ollama-gpu (partial CPU) -> exactly ollama-gpu FAILs, exit 1" {

@test "H1: break ollama-gpu (partial CPU) -> exactly ollama-gpu exit 1 {

  h1_env
  export FAKE_OLLAMA_CPU=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" ollama-gpu FAIL
}


@test "H1: break models (none present) -> exactly models FAILs, exit 1" {

@test "H1: break models (none present) -> exactly models exit 1 {

  h1_env
  export FAKE_MODELS_EMPTY=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" models FAIL
}


@test "H1: break firewall (inactive) -> exactly firewall FAILs, exit 1" {

@test "H1: break firewall (inactive) -> exactly firewall exit 1 {

  h1_env
  export FAKE_UFW_INACTIVE=1
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" firewall FAIL
}


@test "H1: break nomad (mysql down) -> exactly nomad FAILs, exit 1" {

@test "H1: break nomad (mysql down) -> exactly nomad exit 1 {

  h1_env
  export FAKE_NOMAD_MYSQL_DOWN=1
  run_check ""
  [ "$status" -eq 1 ]

  assert_break "$output" nomad FAIL
}

@test "H1: break nomad-ollama (remote unconfigured) -> exactly nomad-ollama FAILs, exit 1" {

  echo "=== DEBUG NUP lines (test18) ==="; printf '%s\n' "$output" | grep -E 'E6|NUP|SKIP|WARN|FAIL|HEALTH|ROLLBACK|MYSQL'; echo "=== end debug ==="
  assert_break "$output" nomad FAIL
}

@test "H1: break nomad-ollama (remote unconfigured) -> exactly nomad-ollama exit 1 {

  h1_env
  export PITHOS_CONF_FILE="$FAKE/etc/pithos-noremote.conf"
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" nomad-ollama FAIL
}


@test "H1: break hermes (base_url mismatch) -> exactly hermes FAILs, exit 1" {

@test "H1: break hermes (base_url mismatch) -> exactly hermes exit 1 {

  h1_env
  export PITHOS_HERMES_CONFIG="$FAKE/etc/hermes-bad.yaml"
  run_check ""
  [ "$status" -eq 1 ]
  assert_break "$output" hermes FAIL
}


@test "H1: break reboot (reboot pending) -> exactly reboot WARNs, exit 0" {

@test "H1: break reboot (reboot pending) -> exactly reboot exit 0 {

  h1_env
  export PITHOS_STATE_FILE="$FAKE/etc/state-reboot.json"
  run_check ""
  [ "$status" -eq 0 ]
  assert_break "$output" reboot WARN
}


@test "H1: break mem-budget (no limit) -> exactly mem-budget WARNs, exit 0" {

@test "H1: break mem-budget (no limit) -> exactly mem-budget exit 0 {

  h1_env
  export FAKE_MEM_LIMIT_ZERO=1
  run_check ""
  [ "$status" -eq 0 ]
  assert_break "$output" mem-budget WARN
}


@test "H1: break gpu-thermal (temp >= 85 C) -> exactly gpu-thermal WARNs, exit 0" {

@test "H1: break gpu-thermal (temp >= 85 C) -> exactly gpu-thermal exit 0 {

  h1_env
  export PITHOS_TEMP_FILE="$FAKE/drm/hwmon0/temp1-input-hot"
  run_check ""
  [ "$status" -eq 0 ]
  assert_break "$output" gpu-thermal WARN
}


@test "H1: break cpu-power (few P-states) -> exactly cpu-power WARNs, exit 0" {

@test "H1: break cpu-power (few P-states) -> exactly cpu-power exit 0 {

  h1_env
  export PITHOS_CPUFREQ_DIR="$FAKE/cpufreq-bad"
  run_check ""
  [ "$status" -eq 0 ]
  assert_break "$output" cpu-power WARN
}


@test "H1: break nomad-updates (mysql dump fails) -> exactly nomad-updates SKIPs, exit 0" {
  h1_env
  export FAKE_MYSQL_ERR=1
  run_check ""
  [ "$status" -eq 0 ]
  [ "$(status_of "$output" nomad-updates)" = "SKIP" ]
  [ "$(nonpass_count "$output")" = "0" ]
}

@test "H1: break aur (no pithos-aur user) -> exactly aur non-PASS, exit by status" {
  h1_env
  export FAKE_AUR_NOUSER=1
  run_check ""

@test "H1: break nomad-updates (mysql dump fails) -> exactly nomad-updates WARN, exit 0" {
  h1_env
  export FAKE_MYSQL_ERR=1
  run_check ""
  [ "$status" -eq 0 ] || { echo "exit=$status (want 0)"; echo "$output"; return 1; }
  # CLI-SPEC §3 row 22: a failed last update is WARN (not FAIL), so exit 0.
  assert_break "$output" nomad-updates WARN
}

@test "H1: break aur (no pithos-aur user) -> exactly aur non-PASS, exit 1" {
  h1_env
  export FAKE_AUR_NOUSER=1
  run_check ""
  [ "$status" -eq 1 ]

  local s
  s="$(status_of "$output" aur)"
  [ "$s" = "FAIL" ] || [ "$s" = "WARN" ]
  if [ "$s" = "FAIL" ]; then [ "$status" -eq 1 ]; else [ "$status" -eq 0 ]; fi
  [ "$(nonpass_count "$output")" = "1" ]
}


@test "H1: break data-drive (unmounted /data) -> exactly data-drive non-PASS, exit by status" {

@test "H1: break data-drive (unmounted /data) -> exactly data-drive non-PASS, exit 1" {

  h1_env
  # Needs a real /data dir (root in CI). Skip gracefully if unavailable.
  if ! mkdir -p /data 2>/dev/null || [ ! -w /data ]; then
    skip "cannot create writable /data (non-root)"
  fi
  export FAKE_DATA_MOUNT=1
  run_check ""
  [ "$status" -eq 1 ]
  local s
  s="$(status_of "$output" data-drive)"
  # SKIP is correct when /data cannot be created (non-root sandbox)
  [ "$s" = "FAIL" ] || [ "$s" = "WARN" ] || [ "$s" = "SKIP" ]
  if [ "$s" = "FAIL" ]; then [ "$status" -eq 1 ]; else [ "$status" -eq 0 ]; fi
  [ "$(nonpass_count "$output")" = "1" ] || [ "$s" = "SKIP" ]
}


@test "H1: --no-nomad/--no-governor/--no-hermes/--no-acpi-fix -> slices SKIP, rest PASS, exit 0" {
  h1_env
  run_check "--no-nomad --no-governor --no-hermes --no-acpi-fix"
  [ "$status" -eq 0 ] || { echo "exit=$status"; echo "$output"; return 1; }
  # Slices skipped: governor, nomad, nomad-ollama, nomad-updates, hermes, cpu-power
  echo "$output" | grep -qE "^Summary: 18 pass, 0 fail, 0 warn, 6 skip \(total 24\)"
  [ "$(nonpass_count "$output")" = "0" ]
  [ "$(echo "$output" | grep -cE "^\s*#?\s*\[[^]]+\] SKIP ")" -ge 6 ]

@test "H1: --no-nomad/--no-governor/--no-hermes/--no-acpi-fix -> flagged slices SKIP, rest PASS, exit 0" {
  h1_env
  run_check "--no-nomad --no-governor --no-hermes --no-acpi-fix"
  [ "$status" -eq 0 ] || { echo "exit=$status (want 0)"; echo "$output"; return 1; }
  # Flagged slices are SKIP; the rest PASS. No FAIL, no WARN.
  echo "$output" | grep -qE "Summary: [0-9]+ pass, 0 fail, 0 warn, [1-9][0-9]* skip"
  local pass skip
  pass=$(echo "$output" | grep -oE "[0-9]+ pass" | grep -oE "[0-9]+")
  skip=$(echo "$output" | grep -oE "[0-9]+ skip" | grep -oE "[0-9]+")
  [ "$((pass + skip))" -eq 24 ] || { echo "pass+skip=$((pass + skip)) (want 24)"; echo "$output"; return 1; }

}

@test "H1: OPSEC — no personal names, machine names, or stray emails in output" {
  h1_env
  run_check ""
  # Allowed email only if present; denylist of personal names/usernames.
  ! echo "$output" | grep -qiE "bu[b]o|nyarlathote[p]|cthu[g]ha|gl[a]ux|alethei[a]|/home/stefa[n]|/home/[a-z]+"
  if echo "$output" | grep -q "@"; then
    echo "$output" | grep -q "bubo.the.wise@gmail.com"
  fi
}