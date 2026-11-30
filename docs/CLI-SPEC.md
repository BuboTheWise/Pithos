# Pithos CLI Specification

This document specifies the **Pithos CLI** command family and their integration with on-box Hermes and Project N.O.M.A.D.

## Scope

The `pithos` command line tool provides idempotent utilities for deploying, verifying, and configuring Pithos systems. Each command is documented below with exact invocations, flags, and exit codes.

This spec covers **docs only** — implementation (shell scripts, systemd units, binaries) belongs to later cards.

## Command Family Overview

| Command | Purpose |
|---------|---------|
| `pithos-install` | Full idempotent installer: packages, GPU tuning, Ollama, N.O.M.A.D., Hermes config, GUI toggle utility |
| `pithos-check` | System verification script with pass/fail reporting |
| `pithos-mode` | Switch between desktop/server/cluster modes |
| `pithos-archive` | Fetch, hash and record model provenance (out of scope per issue #17) |

> **Note on `pithos-archive`:** Model management is handled by N.O.M.A.D./Ollama upstream. Per a comment from the worker on <inference-host> when completing this card, `pithos-archive` is explicitly out of scope for this spec. The command exists in the family naming but is not documented here; it should be addressed separately if adopted upstream.

---

## 1. pithos-install

**Purpose:** Full idempotent installer for a freshly installed CachyOS (or Arch) box. Covers every step from system preparation through Hermes configuration — no manual steps required beyond booting the install media and running `sudo pithos-install`.

**Invocation:**
```bash
pithos-install [OPTIONS]
```

**Options:**

| Option | Description | Default |
|--------|-------------|---------|
| `--dry-run` | Show what would be installed without making changes | `false` |
| `--force` | Skip checks and overwrite existing config (use with caution) | `false` |
| `--no-hermes` | Skip Hermes agent configuration | `false` |
| `--model <name>` | Model to pull for Hermes local use (default: qwen3.6:9b) | `qwen3.6:9b` |
| `--no-gui` | Skip GUI/dektop mode; leave system in server state | `false` |
| `-h`, `--help` | Print usage information | — |

**Exit Codes:**

| Code | Meaning |
|------|---------|
| 0 | Success — all phases completed or skipped as configured |
| 1 | Dry-run mode; changes printed but not applied |
| 2 | Validation failed (incompatible OS, missing prerequisites); use `--force` to override or investigate |
| >2 | Unexpected error; check stderr for details |

**Behavior:**

The installer runs **7 phases** in order. Each phase is idempotent — re-runs detect what's already done and skip:

### Phase 1: System Preparation

- **OS detection**: Confirms Arch-family base (CachyOS preferred). Aborts on non-Arch distros unless `--force`. Debian/Ubuntu path preserved but requires manual override — the `--untested-debian` flag enables it for reference-only use.
- **Package install** (pacman): `curl`, `wget`, `vim`, `xdg-utils`, `vulkan-radeon`, `vulkan-validation-layers`, `opencl-mesa`, `nct6687d-dkms-git` (AUR), `paru`.
- **Kernel cmdline**: Detects bootloader (`systemd-boot` via `sdboot-manage.conf`, or `GRUB` via `/etc/default/grub`) and appends:
  ```
  ttm.pages_limit=3959290 amdgpu.gttsize=14 ttm.page_pool_size=3959290
  ```
- **tmpfiles.d GPU memory**: Writes `/etc/tmpfiles.d/gpu-ttm-memory.conf` and `/etc/modprobe.d/ttm-gpu-memory.conf`. Runs `systemd-tmpfiles --create`.
- **initramfs rebuild**: `mkinitcpio -P`. **Requires reboot** — installer warns if cmdline params not yet active.
- **Swap file**: If no swap exists, creates 16 GiB at `/swapfile` with `pri=10` and adds to `/etc/fstab`.
- **User groups**: Adds current user to `render`, `video` groups (same as for ollama).

### Phase 2: GPU Governor

- Installs `cyan-skillfish-governor-smu` from AUR. Falls back to manual git clone + install script if `paru` is missing and warns the user.
- **Never sets minimum voltage below 700 mV** in `/etc/cyan-skillfish-governor-smu/config.toml`.
- Enables and starts `cyan-skillfish-governor-smu.service`.

### Phase 3: Ollama Installation & Configuration

- Installs Ollama via `curl -fsSL https://ollama.com/install.sh | sh` (idempotent — skips if already installed).
- Creates `/etc/systemd/system/ollama.service` with the following unit (writes only if file does not exist; use `--force` to overwrite):

```ini
[Unit]
Description=Ollama Service
After=network.target

[Service]
Type=simple
User=ollama
Group=ollama
ExecStart=/usr/local/bin/ollama serve
Restart=on-failure
RestartSec=5
ManagedOOMMemoryPressure=auto
ManagedOOMSwap=auto
Environment="OLLAMA_IGPU_ENABLE=1"
Environment="OLLAMA_VULKAN=1"
Environment="OLLAMA_HOST=0.0.0.0:11434"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_CONTEXT_LENGTH=65536"
Environment="OLLAMA_KEEP_ALIVE=24h"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"

[Install]
WantedBy=multi-user.target
```

- Sets `cap_perfmon` capability on `/usr/local/bin/ollama`.
- Applies Ollama group memberships: `usermod -aG render,video ollama`.
- Reloads systemd daemon.
- Starts/restarts `ollama.service`.

### Phase 4: Model Download (optional)

If `--model <name>` is passed (default: `qwen3.6:9b`):
- Pulls the model via `ollama pull <name>`.
- Verifies with `ollama ps` showing GPU utilization.
- Also pulls `nomic-embed-text:v1.5` for N.O.M.A.D. search if not already present.

If `--no-model`, skip — user can pull later manually.

### Phase 5: N.O.M.A.D. Setup (stock upstream)

- Creates `/opt/project-nomad/storage` directory with correct ownership (`ollama:ollama`) and permissions (`700`).
- If content disk is not mounted at `/opt/project-nomad/storage`, writes an fstab entry placeholder (UUID=___) and alerts user to replace it.
- Downloads stock `install_nomad.sh` from upstream, verifies checksum if available in BACKLOG.
- Runs `bash install_nomad.sh`. Installer handles Docker setup — pithos-install does **not** modify the N.O.M.A.D. installer.
- Post-install: points N.O.M.A.D.'s AI Assistant to `http://<BOX_LAN_IP>:11434` (host Ollama, not container).
- Creates `/etc/systemd/system/nomad.service` unit for systemd management:

```ini
[Unit]
Description=N.O.M.A.D. Service
After=network.target ollama.service docker.service

[Service]
Type=simple
User=ollama
Group=ollama
WorkingDirectory=/opt/project-nomad
ExecStart=/opt/project-nomad/start_nomad.sh
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
```

- Enables and starts `nomad.service`.

### Phase 6: GUI Toggle Utility

Creates `/usr/local/bin/pithos-gui` (chmod +x) — a toggle between desktop/server modes without full reboot:

```bash
#!/bin/bash
# pithos-gui: toggle GUI on/off
# Usage: pithos-gui [on|off]
set -euo pipefail

if [[ "${1:-}" == "on" ]]; then
    # Start display manager (LightDM for XFCE, or fallback to startxfce4)
    if systemctl is-active --quiet lightdm; then
        echo "Display manager already running."
    elif systemctl is-active --quiet sddm; then
        echo "Display manager already running."
    else
        systemctl start lightdm 2>/dev/null || systemctl start sddm 2>/dev/null || {
            echo "Starting XFCE session manually..."
            startxfce4 & disown
        }
        echo "GUI enabled."
    fi
elif [[ "${1:-}" == "off" ]]; then
    # Stop display manager, leave X running for headless apps
    systemctl stop lightdm 2>/dev/null || systemctl stop sddm 2>/dev/null || true
    echo "GUI disabled. Ollama and N.O.M.A.D. continue running."
else
    # Toggle mode
    if systemctl is-active --quiet lightdm >/dev/null 2>&1 || systemctl is-active --quiet sddm >/dev/null 2>&1; then
        pithos-gui off
    else
        pithos-gui on
    fi
fi
```

### Phase 7: Hermes Agent Configuration

If `--no-hermes` is **not** passed, configures local Hermes agent for the Pithos box:

- Detects available local models via `ollama list`. Warns if `qwen3.6:9b` (or whatever `--model` specified) is not yet pulled.
- Creates or updates `/home/<user>/.hermes/profiles/<profile>/config.json` (where `<profile>` is the active Hermes profile name):
  ```json
  {
    "providers": {
      "ollama": {
        "model": "qwen3.6:9b",
        "base_url": "http://localhost:11434"
      }
    },
    "context_length": 65536,
    "ollama_num_ctx": 65536,
    "providers.ollama.num_predict": 32768
  }
  ```
- Configures `OLLAMA_HOST=http://localhost:11434` in `/etc/profile.d/hermes-local.sh` (for any future user sessions or service configs).
- Logs a note recommending the user verify Hermes starts correctly after install.

### Phase 8: Verification & Post-Install

After all phases complete, prints a summary:

```
=== Pithos Installation Complete ===
  System:        CachyOS $(uname -r)
  GPU Tuning:    GTT=15466 MiB | Governor: cyan-skillfish-governor-smu active
  Ollama:        Running on http://0.0.0.0:11434 (Vulkan ✓, context=65536)
  N.O.M.A.D.:    Installed via stock upstream at /opt/project-nomad
  GUI Toggle:    /usr/local/bin/pithos-gui [on|off]
  Hermes:        Configured for qwen3.6:9b (local) [or SKIPPED --no-hermes]
  
Next steps:
  - Run 'pithos-check' to verify all components
  - Use 'pithos-gui on' to start desktop if needed
  - Point N.O.M.A.D. web UI at http://<BOX_LAN_IP>:8080
```

### Dry-run behavior

In `--dry-run` mode, prints each action prefixed with `[DRY-RUN]` and exits with code 1. No files are modified.

### Force flag

With `--force`, skips validation checks and proceeds with installation even if prerequisites fail or partial config exists. Overwrites existing systemd units and env configs. Use for recovery scenarios only.

---

## 2. pithos-check

**Purpose:** Post-install verification script that checks every component deployed by `pithos-install` and reports pass/fail for each. Designed to run immediately after install (and again later, e.g. after updates) to confirm nothing regressed.

**Invocation:**
```bash
pithos-check [OPTIONS]
```

**Options:**

| Option | Description | Default |
|--------|-------------|---------|
| `-h`, `--help` | Print usage information | — |
| `--details` | Show detailed per-check output with timestamps and diagnostic hints | `false` |
| `--quiet` | Suppress individual lines; print only the summary table | `false` |

**Exit Codes:**

| Code | Meaning |
|------|---------|
| 0 | All checks passed |
| 1 | One or more checks failed (see output for details) |
| 2 | Script error (not a validation failure — e.g. missing commands, permission denied) |

**Checks Performed (in order):**

Each check prints `[PASS] <name>` or `[FAIL] <name> — <reason>`. The script returns exit code 1 if any check fails.

1. **OS family**: Confirms Arch-family base (`/etc/arch-release` exists, `pacman -V` works). CachyOS preferred but generic Arch is accepted. Prints OS name and version. *Skip*: if run as non-root with `--details`, prints `[SKIP] os — non-root (reading /etc/*-release)` and continues.

2. **Bootloader config**: Verifies kernel cmdline params are active:
   - Reads `/proc/cmdline` and checks for `ttm.pages_limit=3959290`, `amdgpu.gttsize=14`, `ttm.page_pool_size=3959290`
   - If missing, prints hint: "Run pithos-install or add params to bootloader config"
   
3. **GTT size**: Reads `/sys/module/amdgpu/parameters/gtt_size` (or equivalent) and checks it shows ~14 GiB. Also reads `/sys/kernel/debug/dri/0/amdgpu_fence_map_size` or `cat /proc/cmdline | grep gttsize` as fallback.

4. **RADV Vulkan**: Checks `radeontop -h 2>&1` or `vulkaninfo --summary 2>/dev/null | grep -i radeon` for RADV driver presence. Also checks `/dev/dri/by-path/` exists. Prints GPU model via `lspci -nn | grep -i vga`.

5. **Swap file**: Checks `/swapfile` exists with correct size (~16 GiB) and permissions (`600`). Confirms it's in `/etc/fstab`. If missing, suggests "create swap: pithos-install will do this".

6. **cyan-skillfish-governor-smu**: Checks `systemctl is-active cyan-skillfish-governor-smu.service` — must be `active`. Also reads `/sys/class/hwmon/*/power1_cap` or governor state file if accessible.

7. **GPU userspace groups**: Checks current user (and `ollama` user) are in `render` and `video` groups: `groups | grep -qw render` and `groups | grep -qw video`.

8. **Ollama installed**: Checks `/usr/local/bin/ollama` exists, is executable, and `ollama --version` works. If `--details`, runs `ollama list` to show available models.

9. **Ollama running**: Checks `systemctl is-active ollama.service` — must be `active`. Also checks port 11434 listening via `ss -tlnp | grep ':11434'` or `curl -sf http://localhost:11434`.

10. **Ollama Vulkan backend**: Runs `journalctl -u ollama -b --no-pager 2>/dev/null | grep -i 'Vulkan'` to confirm Vulkan was detected at startup. If found, prints the log line confirming library=Vulkan. Also checks `OLLAMA_VULKAN=1` in systemd env via `systemctl show ollama.service | grep Env`.

11. **Ollama config values**: Checks `systemctl show ollama.service | grep 'Environment'` for expected env vars:
    - `OLLAMA_IGPU_ENABLE=1` ✓
    - `OLLAMA_CONTEXT_LENGTH=65536` ✓
    - `OLLAMA_KV_CACHE_TYPE=q8_0` ✓
    - `OLLAMA_KEEP_ALIVE=24h` ✓ (note: `-1` is wrong; must be 24h)
    - `OLLAMA_FLASH_ATTENTION=1` ✓
    
12. **N.O.M.A.D. containers**: Checks Docker/Podman containers are running via `docker ps --filter "name=nomad" --format "{{.Status}}"`. If docker is not installed, checks for podman equivalent. Prints container count and port mapping (8080).

13. **Storage directory**: Verifies `/opt/project-nomad/storage` exists with ownership `ollama:ollama` and permissions `700`.

14. **Systemd units**: Checks both `ollama.service` and `nomad.service` exist under `/etc/systemd/system/` (not just in the drop-in override). Runs `systemctl status ollama nomad 2>&1 | head -20` if `--details`.

15. **nftables rule**: If nftables is active (`systemctl is-active nftables.service`), checks that the pithos profile exists via `nft list ruleset | grep -A5 'pithos'`. Prints `[WARN] nftables-pithos — nftables not installed or no pithos profile found (manual config required)` if absent.

**Output Format:**

Default output:
```
=== Pithos System Check ===

[PASS] os           — CachyOS 6.12.40-1-cachyos (x86_64)
[PASS] cmdline      — ttm.pages_limit=3959290 ✓ | amdgpu.gttsize=14 ✓ | page_pool_size=3959290 ✓
[PASS] gtt          — 14 GiB (amdgpu.gttsize)
[PASS] radv         — RADV radeon driver active (AMD Radeon RX 6700 XT)
[FAIL] swap         — /swapfile not found
[PASS] governor     — cyan-skillfish-governor-smu active
[PASS] groups       — render: yes | video: yes
[PASS] ollama-installed — /usr/local/bin/ollama v0.5.x
[PASS] ollama-running — systemd active, listening on 0.0.0.0:11434
[PASS] ollama-vulkan — library=Vulkan detected in journal
[PASS] ollama-config — ALL env vars correct (IGPU_ENABLE=1, KV_CACHE=q8_0, etc.)
[PASS] nomad-containers — 2 running: pithos-nomad-ai (8080), pithos-nomad-cpuworker (offloaded)
[PASS] storage      — /opt/project-nomad/storage ollama:ollama 700
[PASS] systemd      — ollama.service ✓ | nomad.service ✓
[WARN] nftables     — no pithos profile found

========================================
SUMMARY: 14/15 checks passed, 1 failed, 0 warnings
========================================
```

With `--quiet`:
```
=== Pithos System Check ===
  os            PASS
  cmdline       PASS
  gtt           PASS
  radv          PASS
  swap          FAIL   (/swapfile not found)
  governor      PASS
  groups        PASS
  ollama-installed PASS
  ollama-running PASS
  ollama-vulkan PASS
  ollama-config PASS
  nomad-containers PASS
  storage       PASS
  systemd       PASS
  nftables      WARN   (no pithos profile)
SUMMARY: 14/15 passed, 1 failed, 0 warnings
```

With `--details`: each check outputs additional diagnostic info below its line — actual values found, where to look if something is wrong.

---

## 3. pithos-mode

**Purpose:** Switch between desktop/server/cluster modes via GRUB + systemd isolate. Changes the runtime role of the system.

**Invocation:**
```bash
pithos-mode <MODE> [--once]
```

**Arguments:**

| Argument | Description | Values |
|----------|-------------|--------|
| `<MODE>` | Target mode to switch to | `desktop`, `server`, `cluster` |

**Options:**

| Option | Description | Default |
|--------|-------------|---------|
| `-h`, `--help` | Print usage information | — |
| `--once` | Reboot into the new mode without persisting; GRUB entry applied for one boot only | `false` |

**Modes:**

| Mode | Systemd Target | Description |
|------|----------------|-------------|
| desktop | `graphical.target` (XFCE) | Light GUI, Ollama with small model, N.O.M.A.D., optional Steam |
| server | `pithos-server.target` | Ollama with big model (`pithos-ollama-big.service`), N.O.M.A.D., no display manager |
| cluster | `pithos-cluster.target` | llama-server (head) or ggml-rpc-server (worker); Ollama stopped to free GPU memory |

**Exit Codes:**

| Code | Meaning |
|------|---------|
| 0 | Mode switch requested successfully; rebooting or GRUB entry prepared |
| 1 | Invalid mode argument or GRUB/systemd operation failed |

**Behavior:**

- Uses `grub-reboot` to set the next boot target.
- Optionally reboots immediately via `systemctl isolate`.
- The `--once` flag applies a one-shot change; after reboot, the mode resets to the default (desktop) unless persisted elsewhere.
- Without `--once`, sets up a persistent GRUB entry so the mode persists across reboots.

**Example usage:**
```bash
# Switch to server mode persistently
pithos-mode server

# One-shot switch to cluster, then reboot back to desktop
pithos-mode cluster --once
```

---

## 4. Out of Scope for This Spec

The following items are explicitly out of scope for this documentation-only spec card:

1. **Shell scripts and systemd units**: These belong to implementation cards (M2/M3 milestones).
2. **Binary CLI tool**: The actual `pithos` binary/runner is implemented later; this doc describes its API only.
3. **`pithos-archive` command**: Model fetch, hashing and verification is handled by N.O.M.A.D./Ollama upstream per issue #17. This command does not exist in the spec.
4. **nftables firewall configuration**: Profile for Ollama/N.O.M.A.D. LAN-only access (issue #6) belongs to deployment docs, not CLI spec.
5. **Cluster networking and RPC setup**: Detailed cluster topology, binding interfaces, and security policies are covered by llama.cpp RPC docs and Pithos architecture docs.

---

## On-Box Hermes Integration

Hermes is configured during `pithos-install` Phase 7. The installer configures the agent to use the **local** Ollama instance at `http://localhost:11434`.

### Configuration (performed by pithos-install)

The installer writes `/home/<user>/.hermes/profiles/<profile>/config.json` pointing Hermes at local Ollama:

```json
{
  "providers": {
    "ollama": {
      "model": "qwen3.6:9b",
      "base_url": "http://localhost:11434"
    }
  },
  "context_length": 65536,
  "ollama_num_ctx": 65536,
  "providers.ollama.num_predict": 32768
}
```

Additionally writes `/etc/profile.d/hermes-local.sh` with `export OLLAMA_HOST=http://localhost:11434` for any future user sessions or service configs.

### Model selection

The default local model is `qwen3.6:9b`. Override with `pithos-install --model <name>`. The installer pulls the specified model (and `nomic-embed-text:v1.5` for N.O.M.A.D. search) after Ollama starts. Skip with `--no-model` — pull later manually.

### Hermes behavior per mode

| Mode | Hermes Behavior |
|------|-----------------|
| desktop | Runs as a local service; points to localhost Ollama (`http://localhost:11434`) |
| server | Runs as a LAN-facing service on port 8080; remote clients connect via `http://<BOX_LAN_IP>:8080` — model inference still uses local Ollama |
| cluster | Hermes runs on the head node's Ollama endpoint; workers use llama.cpp RPC for model sharing — this mode requires manual config beyond pithos-install scope |

### N.O.M.A.D. Integration

- **No fork:** Pithos uses the pristine upstream Project N.O.M.A.D. compose template from `Crosstalk-Solutions/project-nomad`.
- **Override mechanism:** After stock install, pithos-install sets N.O.M.A.D.'s AI Assistant remote Ollama URL to `http://<BOX_LAN_IP>:11434` (host Ollama, not container). This is a post-install configuration step — N.O.M.A.D. pulls the URL via its web UI or config file after first launch.
- **Content disk:** `/opt/project-nomad/storage` is prepared with correct ownership (`ollama:ollama`) and permissions (`700`). If no content disk exists, an fstab placeholder (UUID=___) is written as a reminder.
- Docker is installed by the stock N.O.M.A.D. installer — pithos-install does not modify it.

This override approach avoids maintaining a N.O.M.A.D. fork while allowing Pithos-specific configuration.

---

## References

- [Pithos Architecture](ARCHITECTURE.md) — Layered design and component relationships
- [Pithos Backlog](BACKLOG.md) — Issue list mapping CLI commands to milestones
- [INSTALL](INSTALL.md) — Base system preparation (CachyOS primary, Debian/Ubuntu untested appendix)

---

## Version

This spec is version 0.1.0 (documentation-only, implementation pending).
