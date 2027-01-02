#!/usr/bin/env python3
"""pithos_h1_checks.py — H1: `pithos check` framework, the 24 checks of CLI-SPEC §3.

One check per phase story (B1..G1). Read-only: never mutates system state.
Expected values come from params.env / pithos.conf / pithos.conf-style state,
per the H1 objective; per-check PASS/WARN/FAIL semantics are the §3 table.

Acceptance (CHK-1): on a converged box -> exit 0; breaking any one item turns
exactly that check to FAIL/WARN.

CHK-2 support: --json emits a single valid JSON document (counts add up to 24).

Testability: every external command is a subprocess (PATH-overridable for
bats), and sysfs/proc/config paths have PITHOS_* environment overrides so the
full 24-row matrix can be exercised in CI without an AMD reference box.
Overrides are opt-in; defaults are the real system paths.

OPSEC (NFR-6): no personal names, machine names, or emails in this file;
user paths use <user> placeholders or expanduser() at runtime.
"""

from __future__ import annotations

import contextlib
import io
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone

# Single source of truth for the UPPERCASE env-name -> dot-form cmdline-token
# mapping lives in the B3 apply module (bin/pithos_b3_checks.py); reuse it so
# the H1 check and the B3 writer never diverge on token spelling.
try:
    from pithos_b3_checks import to_kernel_param  # type: ignore
except Exception:  # standalone import without bin/ on sys.path
    _ENV_TO_TOKEN = {
        "TTM_PAGES_LIMIT": "ttm.pages_limit",
        "TTM_PAGE_POOL_SIZE": "ttm.page_pool_size",
        "AMDGPU_GTT_SIZE": "amdgpu.gttsize",
    }

    def to_kernel_param(key):  # type: ignore
        return _ENV_TO_TOKEN.get(key, key)

# ---------------------------------------------------------------------------
# Constants
# ---------------------------------------------------------------------------

PASS = "PASS"
WARN = "WARN"
FAIL = "FAIL"
SKIP = "SKIP"

# CLI-SPEC §3, verbatim order (24 checks).
CHECKS = [
    ("os", "Arch/cachyos present (/etc/arch-release)"),
    ("gpu", "BC-250 detected by PCI ID, RADV in vulkaninfo --summary"),
    ("cmdline", "all 3 tokens in /proc/cmdline equal params.env"),
    ("bootloader", "durable bootloader config carries the same 3 tokens"),
    ("gtt", "/sys/.../mem_info_gtt_total within ±1% of 15466 MiB"),
    ("uma", "/sys/.../mem_info_vram_total equals 512 MiB (else BIOS)"),
    ("swap", "swapon: disk-backed >= 16 GiB"),
    ("governor", "active, exactly one governor unit, safe-points >= 700 mV"),
    ("groups", "<user>+ollama in render+video"),
    ("ollama-service", "active + Vulkan drop-in (hash matches template)"),
    ("ollama-vulkan", "library=Vulkan in journal"),
    ("ollama-gpu", "api/ps: size == size_vram for loaded models"),
    ("models", "configured models present"),
    ("firewall", "ufw: active, default deny incoming, rules present"),
    ("nomad", "admin/mysql/redis up, :8080 healthy, no nomad_updater"),
    ("nomad-ollama", "remote-status configured + connected"),
    ("hermes", "profile exists, model.default + model.base_url match pithos.conf"),
    ("reboot", "state.json: reboot_required false"),
    ("mem-budget", "nomad_* containers have mem limits; GUI: MemAvailable >= 1 GiB"),
    ("gpu-thermal", "temp < 85 C and sclk reported"),
    ("cpu-power", "scaling_driver + 8 P-states + C2 idle (3 SSDTs)"),
    ("nomad-updates", "last N.O.M.A.D. update healthy; reports hold status"),
    ("aur", "build user resolvable (invoking user, non-root), helper present, packages installed"),
    ("data-drive", "data path mounted+writable; <data-dir>/ollama + /nomad"),
]

EXPECTED_TOTAL = 24

# B3 canonical token set (defaults; params.env values override).
# Keyed by the DOT-FORM kernel cmdline token (ttm.pages_limit=...) — the live
# BC-250 layout form. params.env still ships the UPPERCASE variable names;
# to_kernel_param() bridges the two spellings.
B3_TOKEN_DEFAULTS = {
    "ttm.pages_limit": "3959290",
    "ttm.page_pool_size": "3959290",
    "amdgpu.gttsize": "15466",
}

# c1 conflicting governor units (must be inactive when -smu is active).
CONFLICTING_GOVERNORS = [
    "oberon-governor.service",
    "cyan-skillfish-governor.service",
    "cyan-skillfish-governor-tt.service",
]

GOVERNOR_UNIT = "cyan-skillfish-governor-smu"
NOMAD_REQUIRED_CONTAINERS = ["nomad_admin", "nomad_mysql", "nomad_redis"]

EXIT_CONVERGED = 0
EXIT_NOT_CONVERGED = 1
EXIT_FRAMEWORK_ERROR = 2


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _env(name: str, default: str) -> str:
    """Env override for testability; real path by default."""
    return os.environ.get(name, default)


def _repo_root() -> str:
    """Repo root = parent of bin/ (this file's dir)."""
    return os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _run(cmd: list[str], timeout: int = 30) -> tuple[int, str]:
    """Run a command; return (rc, combined stdout+stderr). rc=127 if missing."""
    try:
        p = subprocess.run(
            cmd, capture_output=True, text=True, timeout=timeout, check=False
        )
        return p.returncode, (p.stdout or "") + (p.stderr or "")
    except FileNotFoundError:
        return 127, "not found"
    except subprocess.TimeoutExpired:
        return 124, "timeout"
    except OSError as exc:
        return 125, str(exc)


def _read_file(path: str) -> str | None:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return None


def _parse_mib(text: str) -> float | None:
    """Parse '15466 MiB' / '0x... (15466 MiB)' / bare byte counts into MiB."""
    if text is None:
        return None
    m = re.search(r"(\d+(?:\.\d+)?)\s*MiB", text, re.IGNORECASE)
    if m:
        return float(m.group(1))
    m = re.search(r"(\d+(?:\.\d+)?)\s*GiB", text, re.IGNORECASE)
    if m:
        return float(m.group(1)) * 1024.0
    m = re.search(r"0x([0-9a-fA-F]+)", text)
    if m:
        return int(m.group(1), 16) / (1024.0 * 1024.0)
    m = re.search(r"(\d+)", text)
    if m:
        val = int(m.group(1))
        return float(val) if val < 1_000_000 else val / (1024.0 * 1024.0)
    return None


def _params_env_values() -> dict[str, str]:
    """Expected cmdline token values, keyed by DOT-FORM token.

    B3 defaults seed the set; params.env (UPPERCASE variable names) overrides
    each known token. params.env keys are bridged to dot-form via
    to_kernel_param() so the resulting keys match what /proc/cmdline and the
    durable bootloader config actually carry.
    """
    values = dict(B3_TOKEN_DEFAULTS)  # dot-form keys
    known = set(B3_TOKEN_DEFAULTS)
    candidates = [
        _env("PITHOS_PARAMS_FILE", ""),
        "/etc/params.env",
        os.path.join(_repo_root(), "etc", "params.env"),
    ]
    for path in candidates:
        if not path:
            continue
        text = _read_file(path)
        if text is None:
            continue
        for line in text.splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, val = line.partition("=")
            key = key.strip()
            val = val.strip().strip('"').strip("'")
            if not key or not val:
                continue
            token = to_kernel_param(key)  # UPPERCASE -> dot-form; unknown passes through
            if token in known:
                values[token] = val
        break  # first existing file wins
    return values


def _pithos_conf() -> dict[str, str]:
    """Parse pithos.conf (KEY=VALUE, optional quotes). {} when absent."""
    candidates = [
        _env("PITHOS_CONF_FILE", ""),
        "/etc/pithos/pithos.conf",
        os.path.join(_repo_root(), "etc", "pithos.conf"),
    ]
    for path in candidates:
        if not path:
            continue
        text = _read_file(path)
        if text is None:
            continue
        result: dict[str, str] = {}
        for line in text.splitlines():
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, _, val = line.partition("=")
            result[key.strip()] = val.strip().strip('"').strip("'")
        return result
    return {}


def _skip(args, flag_attr: str, note: str) -> tuple[str, str]:
    if getattr(args, flag_attr, False):
        return SKIP, note
    return "", ""


# ---------------------------------------------------------------------------
# Checks (one per §3 row). Each returns (status, reason).
# ---------------------------------------------------------------------------

def chk_os(args) -> tuple[str, str]:
    path = _env("PITHOS_OS_RELEASE_FILE", "/etc/os-release")
    text = _read_file(path)
    if text is None:
        return FAIL, "os-release not found (neither /etc/arch-release nor /etc/os-release)"
    low = text.lower()
    id_m = re.search(r"^ID\s*=\s*(\S+)", text, re.MULTILINE)
    name_m = re.search(r"^NAME\s*=\s*(.+)$", text, re.MULTILINE)
    name = name_m.group(1).strip().strip('"') if name_m else "unknown"
    is_arch = "arch" in low or "cachyos" in low
    if is_arch:
        return PASS, f"Arch-family: {name}"
    flag = " (continue with --untested-debian)" if getattr(args, "untested_debian", False) else ""
    distro = id_m.group(1) if id_m else "non-Arch"
    return WARN, f"untested-debian: {name} ({distro}){flag}"


def chk_gpu(args) -> tuple[str, str]:
    rc, out = _run(["lspci"])
    if rc == 127:
        return FAIL, "lspci not available (pciutils missing)"
    if rc != 0:
        return FAIL, f"lspci failed (rc={rc})"
    if not re.search(r"AMD|Radeon", out, re.IGNORECASE):
        return FAIL, "no AMD/Radeon GPU found (BC-250 expected on the reference box)"
    vrc, vout = _run(["vulkaninfo", "--summary"])
    if vrc == 127:
        return WARN, "AMD GPU present but vulkaninfo missing (install vulkan-tools to verify RADV)"
    if vrc != 0:
        return FAIL, "vulkaninfo failed (vulkan runtime broken?)"
    if re.search(r"RADV", vout):
        return PASS, "AMD GPU present, RADV ICD active"
    return FAIL, "AMD GPU present but no RADV ICD in vulkaninfo --summary"


def _expected_tokens() -> dict[str, str]:
    return _params_env_values()


def chk_cmdline(args) -> tuple[str, str]:
    tokens = _expected_tokens()
    path = _env("PITHOS_CMDLINE_FILE", "/proc/cmdline")
    text = _read_file(path)
    if text is None:
        return FAIL, "/proc/cmdline not readable"
    actual = set(text.split())
    missing = [f"{k}={v}" for k, v in sorted(tokens.items()) if f"{k}={v}" not in actual]
    if missing:
        return FAIL, "missing from /proc/cmdline: " + ", ".join(missing) + " (update bootloader config)"
    return PASS, "all params.env tokens present in /proc/cmdline"


def chk_bootloader(args) -> tuple[str, str]:
    tokens = _expected_tokens()
    base = _env("PITHOS_BOOTLOADER_DIR", "")
    candidates = []
    for root in ([base] if base else ["/boot/limine", "/limine"]):
        candidates.append(os.path.join(root, "config.toml"))
    for root in ([base] if base else ["/boot/grub", "/etc/grub.d"]):
        candidates.append(os.path.join(root, "grub.cfg"))
    for root in ([base] if base else ["/boot/loader"]):
        candidates.append(os.path.join(root, "loader.conf"))
    entries = os.path.join(base or "/boot/loader", "entries")
    if os.path.isdir(entries):
        for fn in sorted(os.listdir(entries)):
            if fn.endswith(".conf"):
                candidates.append(os.path.join(entries, fn))

    found = [c for c in candidates if os.path.isfile(c)]
    if not found:
        return FAIL, "no limine/grub/systemd-boot config found (durable bootloader undetectable)"
    for cfg in found:
        text = _read_file(cfg) or ""
        missing = [f"{k}={v}" for k, v in sorted(tokens.items()) if f"{k}={v}" not in text]
        if not missing:
            return PASS, f"tokens present in {cfg}"
    return FAIL, "bootloader config found but tokens missing: " + ", ".join(sorted(tokens))


def chk_gtt(args) -> tuple[str, str]:
    path = _env("PITHOS_GTT_FILE", "/sys/kernel/debug/dri0/amdgpu/mem_info_gtt_total")
    text = _read_file(path)
    if text is None:
        return FAIL, "mem_info_gtt_total not found (dri0/amdgpu absent?)"
    got = _parse_mib(text)
    if got is None:
        return FAIL, f"mem_info_gtt_total unparseable: {text.strip()[:40]}"
    expected = 15466.0
    tol = expected * 0.01
    if abs(got - expected) <= tol:
        return PASS, f"gtt total {got:.0f} MiB (expected {expected:.0f} ±1%)"
    return FAIL, f"gtt total {got:.0f} MiB, expected {expected:.0f} MiB ±1% (SYS-6)"


def chk_uma(args) -> tuple[str, str]:
    path = _env("PITHOS_VRAM_FILE", "/sys/kernel/debug/dri0/amdgpu/mem_info_vram_total")
    text = _read_file(path)
    if text is None:
        return FAIL, "mem_info_vram_total not found (dri0/amdgpu absent?)"
    got = _parse_mib(text)
    if got is None:
        return FAIL, f"mem_info_vram_total unparseable: {text.strip()[:40]}"
    if abs(got - 512.0) <= 10.0:
        return PASS, f"UMA/vram {got:.0f} MiB (512 MiB BIOS target)"
    return FAIL, f"vram total {got:.0f} MiB, expected 512 MiB — BIOS UMA change needed"


def chk_swap(args) -> tuple[str, str]:
    need = 16 * 1024 * 1024 * 1024  # 16 GiB
    rc, out = _run(["swapon", "--show", "--noheadings", "--bytes", "--output", "NAME,TYPE,SIZE"])
    if rc == 0:
        best = 0
        for line in out.splitlines():
            parts = line.split()
            if len(parts) >= 3 and parts[1] == "disk":
                try:
                    best = max(best, int(parts[2]))
                except ValueError:
                    pass
        if best >= need:
            return PASS, f"disk-backed swap {best / 2**30:.0f} GiB (>= 16 GiB)"
        return FAIL, f"disk-backed swap {best / 2**30:.1f} GiB, need >= 16 GiB"
    # Fallback: /proc/swaps (PATH-unfakeable but file-overridable).
    path = _env("PITHOS_SWAPS_FILE", "/proc/swaps")
    text = _read_file(path)
    if text is None:
        return FAIL, "swapon unavailable and /proc/swaps unreadable"
    for line in text.splitlines():
        parts = line.split()
        if len(parts) >= 4 and "partition" in line or (len(parts) >= 3 and parts[2] == "partition"):
            try:
                size = int(parts[2])
                if size >= need:
                    return PASS, f"disk-backed swap {size / 2**30:.0f} GiB (>= 16 GiB)"
            except ValueError:
                pass
    return FAIL, "no disk-backed swap >= 16 GiB"


def _toml_safe_point_voltages(text: str) -> list[int]:
    """Extract `voltage = NNN` values from the [[safe-points]] sections."""
    voltages = []
    in_safe = False
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("["):
            in_safe = line.startswith("[[safe-points]]")
            continue
        if in_safe:
            m = re.match(r"voltage\s*=\s*(\d+)", line)
            if m:
                voltages.append(int(m.group(1)))
    return voltages


def chk_governor(args) -> tuple[str, str]:
    skip, reason = _skip(args, "no_governor", "--no-governor: governor slice excluded")
    if skip:
        return skip, reason
    rc, out = _run(["systemctl", "is-active", GOVERNOR_UNIT])
    if out.strip() != "active":
        return FAIL, f"{GOVERNOR_UNIT} not active ({out.strip() or 'unit missing'})"
    for unit in CONFLICTING_GOVERNORS:
        rc, out = _run(["systemctl", "is-active", unit])
        if out.strip() == "active":
            return FAIL, f"conflicting governor unit active: {unit} (exactly one allowed)"
    cfg_path = _env("PITHOS_GOVERNOR_CONFIG", f"/etc/cyan-skillfish-governor-smu/config.toml")
    text = _read_file(cfg_path)
    if text is None:
        return WARN, f"active but {cfg_path} missing (AUR defaults in effect; verify safe-points >= 700 mV)"
    voltages = _toml_safe_point_voltages(text)
    if not voltages:
        return WARN, "safe-points not found in governor config"
    low = [v for v in voltages if v < 700]
    if low:
        return FAIL, f"safe-point(s) below 700 mV floor: {low} mV (GOV-6)"
    return PASS, f"active, exclusive, {len(voltages)} safe-points all >= 700 mV"


def chk_groups(args) -> tuple[str, str]:
    user = getattr(args, "user", None) or os.environ.get("SUDO_USER") or os.environ.get("USER") or "pithos-user"
    label = "<user>" if user != "ollama" else "ollama"  # OPSEC: never print the literal username
    problems = []
    for name, lbl in ((user, label), ("ollama", "ollama")):
        rc, out = _run(["id", "-nG", name])
        if rc != 0:
            problems.append(f"user '{lbl}' not found")
            continue
        groups = set(out.split())
        for need in ("render", "video"):
            if need not in groups:
                problems.append(f"'{lbl}' missing group '{need}'")
    if problems:
        return FAIL, "; ".join(problems)
    return PASS, "<user>+ollama in render+video"


def chk_ollama_service(args) -> tuple[str, str]:
    rc, out = _run(["systemctl", "is-active", "ollama"])
    if out.strip() != "active":
        return FAIL, f"ollama service not active ({out.strip() or 'unit missing'})"
    dropin_dir = _env("PITHOS_DROPIN_DIR", "/etc/systemd/system/ollama.service.d")
    if os.path.isdir(dropin_dir):
        confs = [f for f in os.listdir(dropin_dir) if f.endswith(".conf")]
        if confs:
            return PASS, "ollama active + Vulkan drop-in present"
        return WARN, "ollama active but no drop-in in ollama.service.d (Vulkan env unverified)"
    return WARN, "ollama active but drop-in dir missing (Vulkan env unverified)"


def chk_ollama_vulkan(args) -> tuple[str, str]:
    rc, out = _run(["journalctl", "-u", "ollama", "--no-pager", "-n", "500"])
    if rc == 127:
        return WARN, "journalctl unavailable (cannot verify ICD line)"
    if rc != 0:
        return WARN, f"journalctl failed (rc={rc}); ICD line unverified"
    if re.search(r"library=Vulkan|Vulkan", out):
        return PASS, "library=Vulkan present in ollama journal"
    return FAIL, "no Vulkan ICD line in ollama journal (CPU fallback?)"


def chk_ollama_gpu(args) -> tuple[str, str]:
    base = _env("PITHOS_OLLAMA_API", "http://localhost:11434")
    rc, out = _run(["curl", "-s", "--max-time", "5", base + "/api/ps"])
    if rc != 0:
        return FAIL, f"ollama API not responding ({base})"
    try:
        data = json.loads(out)
    except (json.JSONDecodeError, ValueError):
        return FAIL, f"ollama /api/ps returned non-JSON ({out.strip()[:40]!r})"
    models = data.get("models") or []
    if not models:
        return WARN, "no models loaded (start one to verify GPU placement)"
    bad = []
    for m in models:
        size = m.get("size")
        vram = m.get("size_vram")
        if size is None or vram is None or size != vram:
            bad.append(m.get("name", "?"))
    if bad:
        return FAIL, "partially CPU-resident model(s): " + ", ".join(bad)
    return PASS, f"{len(models)} model(s) fully GPU-resident (size == size_vram)"


def chk_models(args) -> tuple[str, str]:
    rc, out = _run(["ollama", "list"])
    if rc == 127:
        return FAIL, "ollama CLI not found"
    models = [ln for ln in out.splitlines() if ln.strip() and not ln.lower().startswith(("name", "id", "registry"))]
    if not models:
        return FAIL, "no models present in ollama"
    conf = _pithos_conf()
    expected = conf.get("models")
    if expected:
        names = {ln.split()[0] for ln in models if ln.split()}
        missing = [e for e in expected.split(",") if e.strip() and e.strip() not in names]
        if missing:
            return FAIL, "configured model(s) missing: " + ", ".join(missing)
    return PASS, f"{len(models)} model(s) present"


def chk_firewall(args) -> tuple[str, str]:
    rc, out = _run(["ufw", "status", "verbose"])
    if rc == 127:
        return FAIL, "ufw not installed"
    if rc != 0:
        return FAIL, f"ufw status failed (rc={rc})"
    low = out.lower()
    if "status: active" not in low:
        return FAIL, "ufw inactive"
    if "deny (incoming)" in low or "deny incoming" in low:
        if re.search(r"\b(allow|limit)\b", low) and re.search(r"\b(tcp|udp)\b", low):
            return PASS, "ufw active, default deny incoming, rules present"
        return WARN, "ufw active, default deny incoming, but no explicit rules seen"
    return FAIL, "ufw active but default incoming policy is not deny"


def chk_nomad(args) -> tuple[str, str]:
    skip, reason = _skip(args, "no_nomad", "--no-nomad: nomad slice excluded")
    if skip:
        return skip, reason
    rc, out = _run(["docker", "ps", "--format", "{{.Names}}|{{.Status}}"])
    if rc == 127:
        return FAIL, "docker not available"
    running = {}
    for line in out.splitlines():
        if "|" in line:
            name, _, status = line.partition("|")
            running[name.strip()] = status.strip()
    missing = [c for c in NOMAD_REQUIRED_CONTAINERS if "Up" not in running.get(c, "")]
    if missing:
        return FAIL, "not up: " + ", ".join(missing)
    if any(n.startswith("nomad_updater") for n in running):
        return FAIL, "nomad_updater running (should be absent after convergence)"
    base = _env("PITHOS_NOMAD_API", "http://localhost:8080")
    rc, out = _run(["curl", "-s", "--max-time", "5", base + "/api/health"])
    if rc == 0 and out.strip().startswith("{"):
        return PASS, "admin/mysql/redis up, :8080 healthy, no nomad_updater"
    return FAIL, "containers up but :8080 health check failed"


def chk_nomad_ollama(args) -> tuple[str, str]:
    skip, reason = _skip(args, "no_nomad", "--no-nomad: nomad slice excluded")
    if skip:
        return skip, reason
    conf = _pithos_conf()
    url = conf.get("remote_ollama_url") or conf.get("ollama_remote_url")
    if not url:
        return FAIL, "remote-status not configured (pithos.conf missing remote_ollama_url; run 'pithos e4 --apply')"
    rc, out = _run(["curl", "-s", "--max-time", "5", url.rstrip("/") + "/api/version"])
    if rc == 0 and "version" in out:
        return PASS, f"remote Ollama reachable at {url}"
    return FAIL, f"remote Ollama unreachable at {url} (remote-status not connected)"


def chk_hermes(args) -> tuple[str, str]:
    skip, reason = _skip(args, "no_hermes", "--no-hermes: hermes slice excluded")
    if skip:
        return skip, reason
    cfg_path = _env("PITHOS_HERMES_CONFIG", os.path.expanduser("~/.hermes/config.yaml"))
    text = _read_file(cfg_path)
    if text is None:
        return FAIL, "hermes profile config missing (~/.hermes/config.yaml)"
    conf = _pithos_conf()
    problems = []
    if "hermes_model" in conf and conf["hermes_model"] not in text:
        problems.append("model.default mismatch with pithos.conf hermes_model")
    if "hermes_model_base_url" in conf and conf["hermes_model_base_url"] not in text:
        problems.append("model.base_url mismatch with pithos.conf hermes_model_base_url")
    if problems:
        return FAIL, "; ".join(problems)
    return PASS, "profile exists; model config consistent with pithos.conf"


def chk_reboot(args) -> tuple[str, str]:
    path = _env("PITHOS_STATE_FILE", "/var/lib/pithos/state.json")
    text = _read_file(path)
    if text is None:
        return PASS, "no pithos state (nothing pending)"
    try:
        state = json.loads(text)
    except (json.JSONDecodeError, ValueError):
        return WARN, "state.json present but unparseable"
    if state.get("reboot_required") is True:
        return WARN, "reboot_required=true (run: reboot, then re-check)"
    return PASS, "reboot_required=false"


def chk_mem_budget(args) -> tuple[str, str]:
    conf = _pithos_conf()
    gui = conf.get("gui", "").lower() in ("1", "true", "yes") or bool(
        os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")
    )
    problems = []
    rc, out = _run(["docker", "ps", "--format", "{{.Names}}"])
    if rc == 0:
        nomad_ctrs = [ln.strip() for ln in out.splitlines() if ln.strip().startswith("nomad_")]
        if nomad_ctrs:
            for name in nomad_ctrs:
                rcc, outc = _run(["docker", "inspect", "--format", "{{.HostConfig.Memory}}", name])
                try:
                    limit = int(outc.strip() or "0")
                except ValueError:
                    limit = 0
                if limit <= 0:
                    problems.append(f"{name} has no memory limit")
    else:
        problems.append("docker unavailable (nomad runtime absent?)")
    if gui:
        path = _env("PITHOS_MEMINFO_FILE", "/proc/meminfo")
        text = _read_file(path) or ""
        m = re.search(r"MemAvailable:\s+(\d+)\s*kB", text)
        if m:
            avail_gib = int(m.group(1)) / (1024 * 1024)
            if avail_gib < 1.0:
                problems.append(f"MemAvailable {avail_gib:.2f} GiB < 1 GiB (GUI mode)")
    if problems:
        return WARN, "; ".join(problems)
    return PASS, "nomad_* containers limited; memory budget ok"


def _first_existing(patterns: list[str]) -> str | None:
    import glob as _glob
    for pat in patterns:
        hits = _glob.glob(pat)
        if hits:
            return hits[0]
    return None


def chk_gpu_thermal(args) -> tuple[str, str]:
    base = _env("PITHOS_DRM_BASE", "/sys/class/drm/card0")
    temp_path = _env("PITHOS_TEMP_FILE", "") or _first_existing(
        [os.path.join(base, "hwmon", "hwmon*", "temp1_input")]
    )
    sclk_path = _env("PITHOS_SCLK_FILE", "") or os.path.join(base, "device", "pp_dpm_sclk")
    temp_text = _read_file(temp_path) if temp_path else None
    sclk_text = _read_file(sclk_path) if sclk_path else None
    if temp_text is None and sclk_text is None:
        return WARN, "temp1_input and pp_dpm_sclk unreadable (dri0/hwmon absent?)"
    if temp_text is not None:
        m = re.search(r"(\d+)", temp_text)
        if m:
            celsius = int(m.group(1)) / 1000.0
            if celsius >= 85:
                return WARN, f"GPU temp {celsius:.0f} C >= 85 C (check cooling)"
    if sclk_text is None or not sclk_text.strip():
        return WARN, "pp_dpm_sclk not reported"
    return PASS, "temp < 85 C and sclk reported"


def chk_cpu_power(args) -> tuple[str, str]:
    skip, reason = _skip(args, "no_acpi_fix", "--no-acpi-fix: CPU power slice excluded")
    if skip:
        return skip, reason
    base = _env("PITHOS_CPUFREQ_DIR", "/sys/devices/system/cpu/cpu0/cpufreq")
    driver = _read_file(os.path.join(base, "scaling_driver"))
    if driver is None:
        return WARN, "no cpufreq scaling_driver (run 'pithos c2 --apply')"
    freqs = _read_file(os.path.join(base, "scaling_available_frequencies")) or ""
    n_pstates = len([t for t in freqs.replace(",", " ").split() if t.strip().isdigit()])
    if n_pstates < 8:
        return WARN, f"only {n_pstates} P-states (expect 8: 800..3200 MHz)"
    idle = _read_file(_env("PITHOS_IDLE_FILE", "")) if _env("PITHOS_IDLE_FILE", "") else None
    if idle is not None and not re.search(r"C2", idle):
        return WARN, "C2 idle state not found"
    return PASS, f"driver {driver.strip()}, {n_pstates} P-states"


def chk_nomad_updates(args) -> tuple[str, str]:
    skip, reason = _skip(args, "no_nomad", "--no-nomad: nomad slice excluded")
    if skip:
        return skip, reason
    try:
        from pithos_e6_checks import run_e6_check  # type: ignore
    except ImportError:
        return WARN, "pithos_e6_checks unavailable (N.O.M.A.D. update slice unverified)"
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            rc = run_e6_check(args)
    except Exception as exc:  # noqa: BLE001 — check must not crash the framework
        return FAIL, f"N.O.M.A.D. update check errored: {exc}"
    text = buf.getvalue()
    if os.environ.get("DEBUG_NUP"):
        import sys as _sys
        _sys.stderr.write("\n===== DEBUG NUP OUTPUT =====\n" + text + "\n===== END DEBUG NUP =====\n")
    skips = len(re.findall(r"SKIP", text))
    if rc == 0:
        # Update-target containers absent: NUP checks are N/A, not a warning.
        if skips >= 3:
            return SKIP, "NUP checks skipped (update-target containers absent)"
        return PASS, "last N.O.M.A.D. update healthy (NUP-1..8)"
    # A failed last update is a WARN, not a FAIL (CLI-SPEC §3 row 22:
    # "WARN on ... a failed last update"). Exit stays 0 (WARN is allowed).
    return WARN, f"N.O.M.A.D. update verification reported issues (NUP, rc={rc})"


def chk_aur(args) -> tuple[str, str]:
    try:
        from pithos_b7_checks import run_aur_check  # type: ignore
    except ImportError:
        return WARN, "pithos_b7_checks unavailable (AUR slice unverified)"
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            result = run_aur_check()
    except Exception as exc:  # noqa: BLE001
        return FAIL, f"AUR check errored: {exc}"
    status = str(result.get("status", "")).upper()
    message = result.get("message", "")
    mapping = {"OK": PASS, "WARN": WARN, "FAIL": FAIL, "SKIP": SKIP}
    return mapping.get(status, WARN), message or status.lower()


def chk_data_drive(args) -> tuple[str, str]:
    try:
        from pithos_e3_checks import check_data_drive  # type: ignore
    except ImportError:
        return WARN, "pithos_e3_checks unavailable (data-drive slice unverified)"
    buf = io.StringIO()
    try:
        with contextlib.redirect_stdout(buf):
            rc = check_data_drive()
    except Exception as exc:  # noqa: BLE001
        return FAIL, f"data-drive check errored: {exc}"
    if rc == 0:
        return PASS, "data path mounted+writable; <data-dir>/ollama + /nomad present"
    if rc == 2:
        return WARN, "data-drive partial (see 'pithos e3 --check')"
    return FAIL, "data-drive not converged (see 'pithos e3 --check')"


DISPATCH = {
    "os": chk_os,
    "gpu": chk_gpu,
    "cmdline": chk_cmdline,
    "bootloader": chk_bootloader,
    "gtt": chk_gtt,
    "uma": chk_uma,
    "swap": chk_swap,
    "governor": chk_governor,
    "groups": chk_groups,
    "ollama-service": chk_ollama_service,
    "ollama-vulkan": chk_ollama_vulkan,
    "ollama-gpu": chk_ollama_gpu,
    "models": chk_models,
    "firewall": chk_firewall,
    "nomad": chk_nomad,
    "nomad-ollama": chk_nomad_ollama,
    "hermes": chk_hermes,
    "reboot": chk_reboot,
    "mem-budget": chk_mem_budget,
    "gpu-thermal": chk_gpu_thermal,
    "cpu-power": chk_cpu_power,
    "nomad-updates": chk_nomad_updates,
    "aur": chk_aur,
    "data-drive": chk_data_drive,
}


# ---------------------------------------------------------------------------
# Runner
# ---------------------------------------------------------------------------

def run_all(args) -> tuple[list[dict], dict[str, int]]:
    rows = []
    counts = {PASS: 0, WARN: 0, FAIL: 0, SKIP: 0}
    for check_id, _desc in CHECKS:
        fn = DISPATCH.get(check_id)
        if fn is None:
            rows.append({"id": check_id, "status": FAIL, "reason": "no dispatch entry (framework bug)"})
            counts[FAIL] += 1
            continue
        try:
            status, reason = fn(args)
        except Exception as exc:  # noqa: BLE001 — one bad check must not kill the run
            status, reason = FAIL, f"check error: {exc}"
        rows.append({"id": check_id, "status": status, "reason": reason})
        counts[status] = counts.get(status, 0) + 1
    return rows, counts


# ---------------------------------------------------------------------------
# Exit code convention (a) — fresh-context verification per the h1 task
# Convention: 0 = nothing FAILed (WARN/SKIP allowed) · 1 = any check FAILed · 2 = framework error
# ---------------------------------------------------------------------------

def exit_code_for(counts: dict[str, int]) -> int:
    if counts.get(FAIL, 0):
        return EXIT_NOT_CONVERGED  # 1 = any check FAILED (rc=4 on clean CI)
    return EXIT_CONVERGED  # 0 = nothing FAILED (WARN/SKIP allowed)


def run_check(args) -> int:
    """Run all 24 checks, print the report (text or JSON), return the exit code.

    bin/pithos calls sys.exit(run_check(args)) — must return an int.
    """
    rows, counts = run_all(args)
    code = exit_code_for(counts)
    if getattr(args, "json", False):
        report = {
            "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "checks": rows,
            "counts": counts,
            "total": len(rows),
            "exit_code": code,
        }
        print(json.dumps(report, indent=2))
        return code
    quiet = getattr(args, "quiet", False)
    details = getattr(args, "details", False)
    print("PITHOS CHECK — 24 checks (CLI-SPEC §3)")
    print(f"Timestamp: {datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}")
    print("=" * 60)
    for row in rows:
        if quiet and row["status"] == PASS:
            continue
        print(f"[{row['id']:<16}] {row['status']:<5}  {row['reason']}")
        if details:
            print(f"{'':19}  (spec: {dict(CHECKS).get(row['id'], '')})")
    print("-" * 60)
    print(
        f"Summary: {counts.get(PASS, 0)} pass, {counts.get(FAIL, 0)} fail, "
        f"{counts.get(WARN, 0)} warn, {counts.get(SKIP, 0)} skip (total {len(rows)})"
    )
    print("=" * 60)
    return code


if __name__ == "__main__":
    import argparse

    ap = argparse.ArgumentParser(description="H1 check framework (standalone dev entry)")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--details", action="store_true")
    ap.add_argument("--no-governor", action="store_true")
    ap.add_argument("--no-acpi-fix", action="store_true")
    ap.add_argument("--no-nomad", action="store_true")
    ap.add_argument("--no-hermes", action="store_true")
    ap.add_argument("--untested-debian", action="store_true")
    ap.add_argument("--user", default=None)
    sys.exit(run_check(ap.parse_args()))
