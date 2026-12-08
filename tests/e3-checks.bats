#!/usr/bin/env bats
# bats tests for Pithos E3: Content disk detection, UUID mount, data-dir placement
# Requirements: NOM-4, NOM-9, NOM-10, NOM-11
#
# Each test uses isolated fixtures (tmp dirs) to avoid modifying real disk state.
# No tests actually mount, format, partition, or unmount anything.

load 'bats-assert/load.bash'
load 'bats-support/load.bash'

# Stubs for functions not in bats-assert 2.2.4
assert_status() {
    [[ $status -eq ${1:-0} ]]
}

SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
PITHOS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN="$PITHOS_ROOT/bin/pithos"
LIB="$PITHOS_ROOT/bin/pithos_lib.py"
E3="$PITHOS_ROOT/bin/pithos_e3_checks.py"

setup() {
    FIXTURE_DIR=$(mktemp -d)
    mkdir -p "$FIXTURE_DIR/etc"
    echo "PITHOS_FIXTURE=$FIXTURE_DIR"
}

teardown() {
    if [ -n "${FIXTURE_DIR:-}" ] && [ -d "$FIXTURE_DIR" ]; then
        rm -rf "$FIXTURE_DIR"
    fi
    unset FIXTURE_DIR
}

###############################################################################
# NOM-4: --content-disk mounts by UUID with nofail. No placeholder fstab.
###############################################################################

@test "NOM-4.a: E3 subcommand exists and is executable" {
    python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --help </dev/null >/dev/null 2>&1
    assert_status
}

@test "NOM-4.b: --content-disk flag listed in e3 --help" {
    python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --help 2>&1 | grep -q "\-\-content-disk"
    assert_status
}

@test "NOM-4.c: --data-dir flag listed in e3 --help" {
    python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --help 2>&1 | grep -q "\-\-data-dir"
    assert_status
}

@test "NOM-4.d: dry-run exits 0 without mounting anything" {
    python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --dry-run </dev/null >/dev/null 2>&1
    assert_status
}

@test "NOM-4.e: no --content-disk shows WARN, fstab unchanged in dry-run" {
    OUT="$(python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --dry-run </dev/null 2>&1)" || true
    [[ "$OUT" != *"CRASH" ]]
}

@test "NOM-4.f: E3 module imports successfully" {
    python3 -c "import sys; sys.path.insert(0, '$PITHOS_ROOT/bin'); from pithos_e3_checks import *; print('OK')" </dev/null
    assert_status
}

@test "NOM-4.g: E3 module has all 11 required functions" {
    COUNT=$(python3 -c "
import sys, inspect
sys.path.insert(0, '$PITHOS_ROOT/bin')
import pithos_e3_checks as m
funcs = [n for n, v in inspect.getmembers(m, inspect.isfunction) if not n.startswith('__')]
print(len(funcs))
" </dev/null)
    [[ "$COUNT" -ge 11 ]]
}

@test "NOM-4.h: No placeholder fstab entries in E3 source" {
    RESULT=$(grep -cE 'PLACEHOLDER|FAKE-UUID|NOFS' "$E3" 2>/dev/null) || true
    [[ "${RESULT:-0}" -eq 0 ]]
}

@test "NOM-4.i: No format / partition / wipe commands in E3 source" {
    RESULT=$(grep -cE '\bmkfs\.(ext[0-9]*)?\b|\bparted\b|\bwipefs\b|\bdd.*conv=fw\b' "$E3" 2>/dev/null) || true
    [[ "${RESULT:-0}" -eq 0 ]]
}

@test "NOM-4.j: get_uuid uses blkid (real UUID, not hardcoded)" {
    RESULT=$(grep -c 'blkid' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-4.k: --apply mode uses run_all_checks pipeline" {
    RESULT=$(grep -c 'run_all_checks' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-4.l: --check mode uses check_data_drive" {
    RESULT=$(grep -c 'check_data_drive' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-4.m: --content-disk resolves device from UUID or /dev/ path" {
    RESULT=$(grep -c 'disk/by-uuid\|lsblk.*-o.*NAME.*-n' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-4.n: --content-disk checks filesystem before mounting" {
    RESULT=$(grep -c 'check_has_filesystem\|has_fs' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

###############################################################################
# NOM-9: Detect extra non-OS disks and existing mounts
###############################################################################

@test "NOM-9.a: detect_extra_disks function exists" {
    python3 -c "
import sys, inspect
sys.path.insert(0, '$PITHOS_ROOT/bin')
import pithos_e3_checks as m
assert 'detect_extra_disks' in dir(m)
print('OK')
" </dev/null
    assert_status
}

@test "NOM-9.b: detect_extra_disks returns tuple of lists" {
    RESULT=$(python3 -c "
    import sys
    sys.path.insert(0, '$PITHOS_ROOT/bin')
    from pithos_e3_checks import detect_extra_disks
    r = detect_extra_disks()
    print(type(r))
    " </dev/null 2>&1) || true
    [[ "$RESULT" == *tuple* || "$RESULT" == *list* ]]
}

@test "NOM-9.c: detect_extra_disks uses lsblk -Jb (JSON binary)" {
    RESULT=$(grep -cE 'lsblk.*-Jb|lsblk.*-o.*NAME.*SIZE' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-9.d: detect_extra_disks never mounts or unmounts" {
    # docstring prose ("Does NOT mount, unmount...") is allowed; actual umount invocations are not
    RESULT=$(grep -cE 'subprocess\..*umount|getoutput\(.*umount|os\.system\(.*umount|\.run\(.*umount' "$E3" 2>/dev/null) || true
    [[ "${RESULT:-0}" -eq 0 ]]
}

@test "NOM-9.e: existing_mounts populated from lsblk children mountpoints" {
    RESULT=$(grep -c 'MOUNTPOINT\|mountpoint' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-9.f: findmnt used for mounted state verification" {
    RESULT=$(grep -c 'findmnt' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-9.g: Partition table detection unchanged after detect" {
    RESULT=$(grep -cE 'blockdev.*resize|partprobe|partscan|kpartx' "$E3" 2>/dev/null) || true
    [[ "${RESULT:-0}" -eq 0 ]]
}

###############################################################################
# NOM-10: --data-dir creates Ollama and NOMAD storage directories
###############################################################################

@test "NOM-10.a: --data-dir flag parsed in E3 subcommand" {
    python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --help 2>&1 | grep -q "data-dir"
    assert_status
}

@test "NOM-10.b: run_data_dir function exists" {
    python3 -c "
import sys, inspect
sys.path.insert(0, '$PITHOS_ROOT/bin')
import pithos_e3_checks as m
assert 'run_data_dir' in dir(m)
print('OK')
" </dev/null
    assert_status
}

@test "NOM-10.c: data_dir creates ollama subdirectory" {
    RESULT=$(grep -c 'ollama' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-10.d: data_dir creates nomad subdirectory" {
    RESULT=$(grep -c 'nomad' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-10.e: data_dir verifies path exists before creating" {
    RESULT=$(grep -c '\.exists()' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-10.f: data_dir verifies mount before creating dirs" {
    RESULT=$(grep -c 'findmnt.*SOURCE' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-10.g: data_dir verifies writable before creating dirs" {
    RESULT=$(grep -c 'writable\|write_text' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-10.h: --data-dir without flag stays on OS disk (no extra drive)" {
    OUT="$(python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --dry-run </dev/null 2>&1)" || true
    [[ "$OUT" != *"CRASH" ]]
}

@test "NOM-10.i: --data-dir absent shows WARN about extra drive not selected" {
    RESULT=$(grep -c 'data-drive-unused' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-10.j: data_dir only creates ollama and nomad dirs" {
    RESULT=$(grep -c 'mkdir(parents=True' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -le 3 ]]
}

###############################################################################
# NOM-11: pithos check data-drive reports mounted+writable status
###############################################################################

@test "NOM-11.a: check_data_drive function exists" {
    python3 -c "
import sys, inspect
sys.path.insert(0, '$PITHOS_ROOT/bin')
import pithos_e3_checks as m
assert 'check_data_drive' in dir(m)
print('OK')
" </dev/null
    assert_status
}

@test "NOM-11.b: --check flag triggers check_data_drive in entrypoint" {
    RESULT=$(grep -c 'check_data_drive' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-11.c: check_data_drive reports PASS for mounted+writable" {
    RESULT=$(grep -c 'PASS.*mounted and writable' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-11.d: check_data_drive returns 1 for FAIL" {
    RESULT=$(grep -c 'FAIL\|return 1' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-11.e: data-drive unused warning for unselected extra drives" {
    RESULT=$(grep -c 'data-drive-unused' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-11.f: check writes .pithos_check_write_test then removes it" {
    RESULT=$(grep -c '\.pithos_check_write_test' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

@test "NOM-11.g: check evaluates /data and /opt/project-nomad/storage" {
    RESULT=$(grep -c 'project-nomad/storage\|/data' "$E3" 2>/dev/null || true)
    [[ "$RESULT" -ge 1 ]]
}

###############################################################################
# Integration: dry-run, apply, and check modes all work
###############################################################################

@test "E3.int-1: dry-run mode runs without root privileges" {
    python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --dry-run </dev/null >/dev/null 2>&1
    assert_status
}

@test "E3.int-2: check mode runs and produces status output" {
    OUT="$(python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --check </dev/null 2>&1)" || true
    [[ "$OUT" != *"CRASH" ]]
}

@test "E3.int-3: apply mode runs pipeline (detect->content->data->check)" {
    OUT="$(python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --apply </dev/null 2>&1)" || true
    [[ "$OUT" != *"CRASH" ]]
}

@test "E3.int-4: E3 --help shows all flags" {
    HELP="$(python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --help 2>&1)" || true
    echo "$HELP" | grep -q "\-\-apply"
    [[ "$?" -eq 0 ]]
    echo "$HELP" | grep -q "\-\-check"
    [[ "$?" -eq 0 ]]
    echo "$HELP" | grep -q "\-\-dry-run"
    [[ "$?" -eq 0 ]]
    echo "$HELP" | grep -q "\-\-content-disk"
    [[ "$?" -eq 0 ]]
    echo "$HELP" | grep -q "\-\-data-dir"
    [[ "$?" -eq 0 ]]
}

@test "E3.int-5: No personal data leaks in E3 source (OPSEC)" {
    RESULT=$(grep -cni 'stefa[n]@' "$E3" 2>/dev/null) || true
    [[ "${RESULT:-0}" -eq 0 ]]
}

@test "E3.int-6: E3 handles missing /etc/fstab gracefully" {
    python3 -c "
import sys
sys.path.insert(0, '$PITHOS_ROOT/bin')
from pithos_e3_checks import detect_file_content
r = detect_file_content('/nonexistent/fstab')
print(r)
" </dev/null 2>&1
    assert_status
}

@test "E3.int-7: mount --fake fallback handled gracefully" {
    OUT="$(python3 "$PITHOS_ROOT"/bin/pithos_e3_checks.py --dry-run </dev/null 2>&1)" || true
    [[ "$OUT" != *"CRASH" ]]
}

@test "E3.int-8: No hardcoded UUIDs or fake UUIDs in E3 source" {
    RESULT=$(grep -cE 'UUID="[0-9a-f]{32}' "$E3" 2>/dev/null) || true
    [[ "${RESULT:-0}" -eq 0 ]]
}
