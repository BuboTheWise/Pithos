# Installer requirements: iteration 1

This file is the source of truth for the first `pithos install` build. It holds the scope, the owner's decisions, numbered requirements with testable acceptance criteria, non-functional requirements, and a build order for splitting the work into board tickets. The command interface is in [CLI-SPEC.md](CLI-SPEC.md), and where the two disagree, this file wins.

Status: **ready to decompose** (2026-11-30). Shell examples use **fish**.

---

## 1. Goal

Start from a fresh CachyOS install on a clamshell BC-250 Pithos box (BIOS already set as in [INSTALL step 0](INSTALL.md#step-0-bios)) and run one command:

```fish
sudo pithos install
```

Running it gets the box to "Ollama on Vulkan at 100% GPU with the default model loaded, Hermes online on that model, N.O.M.A.D. up, firewall on". Running the same command again later **updates** the box, and on an already-current box it changes nothing.

## 2. Owner decisions (2026-11-30)

| # | Topic | Decision |
|---|---|---|
| D1 | Version pinning | **None.** We aim to stay forward compatible, so the installer runs unpinned and real breakage drives fixes. The installer is also the updater. Known upstream regressions go in troubleshooting notes, never in pins. |
| D2 | Default model | `qwen3.5:9b`, configurable (`--model`). Finding the best variant for this board is a top priority; candidates are in [MODELS.md](MODELS.md#9b-variants-to-test-on-the-bc-250). |
| D3 | Big model | `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`, optional (`--server-model`), loaded **only in headless mode** (`pithos toggle headless`). |
| D4 | Ollama source | `pacman -S ollama-vulkan`. |
| D5 | Bootloader | **Limine preferred**, GRUB supported. The installer detects either and handles it. |
| D6 | Hermes | The installer **installs** Hermes and configures it on the default 9B model. |
| D7 | Firewall | Firewall stays on (CachyOS ships ufw enabled). By default Ollama is reachable only from this box. LAN access is opt-in and scoped to the LAN. |
| D8 | Keep-alive | `OLLAMA_KEEP_ALIVE=-1`, plus a warm-up unit, plus explicit unloads on toggle. The reasoning is in CLI-SPEC §2.5. |
| D9 | Offline | Online install is fine for iteration 1. An offline image is backlog (M5). |
| D10 | Platform | CachyOS is supported and tested. Debian/Ubuntu is best effort, untested, and only behind `--untested-debian`. |
| D11 | N.O.M.A.D. on CachyOS | Run a **Pithos-maintained copy** of upstream's compose file ([`nomad/compose.yml`](../nomad/compose.yml)) with a documented diff ([`nomad/README.md`](../nomad/README.md)), using plain `docker compose`. Only what's needed runs. N.O.M.A.D.'s own Ollama is never created; N.O.M.A.D. uses the host `ollama-vulkan` at `http://host.docker.internal:11434`. The stock `install_nomad.sh` (Debian-only, interactive) is not run. No fork of N.O.M.A.D.'s code. |
| D12 | Memory | Everything has to fit in the BC-250's 16 GB with `qwen3.5:9b` at 64K, the desktop and N.O.M.A.D. running. The budget is in REQ-NOM, and containers get `mem_limit`. |

## 3. Scope

**In iteration 1:** `pithos install` / `update` / `check` / `toggle` / `uninstall`; preflight; system upgrade and packages; kernel params on Limine and GRUB; TTM files; swap; governor; Ollama-Vulkan with the drop-in and warm-up unit; model pulls; N.O.M.A.D. deploy; ufw rules; scripted N.O.M.A.D. remote-Ollama setup; container memory limits; Hermes install and config; dry-run, logs, state, backups, lock.

**Not in iteration 1 (backlog):**
- `pithos mode` with boot entries and cluster (M2/M4)
- N.O.M.A.D. Vulkan container upstream (M3)
- Offline install and image (M5)
- Debian automation beyond best effort (M6)
- 40-CU unlock (never automated)
- Hermes gateways and messaging
- Model benchmarking automation (`tools/ollama-bench.sh` stays manual)

## 4. Requirements

Each requirement has acceptance criteria (AC) that can be checked on the reference box without a person in the loop. "Fresh box" means CachyOS as installed per INSTALL step 1, with no Pithos files.

### REQ-IDEM: Idempotency and update contract (applies to every phase)

| ID | Requirement | Acceptance criteria |
|---|---|---|
| IDEM-1 | **Converge.** Every step does detect, compare, apply on difference, verify. | Run `pithos install` twice on a fresh box (with the reboot in between when exit 3). The final run exits 0 and its log has **zero** `CHANGE` lines. |
| IDEM-2 | **No needless restarts.** | Across a converged re-run, `ActiveEnterTimestamp` of `ollama`, `docker`, the governor and N.O.M.A.D. containers' start times stay the same. |
| IDEM-3 | **Repairs drift.** | Hand-edit the Ollama drop-in, delete a Pithos ufw rule, remove a kernel token from the bootloader file, then re-run. Each is restored, and only the affected service restarts (once). |
| IDEM-4 | **Recovers from a crash.** | `kill -9` the installer during phases 1, 3, 5 and 7 (one test each). Re-running converges with no manual cleanup, and no file is left half-written (atomic writes). |
| IDEM-5 | **Reboot boundary.** | On a fresh box the first run exits **3** with `REBOOT` in the summary. After a reboot the second run exits 0. With `--reboot`, the box reboots itself. |
| IDEM-6 | **Dry run is read-only.** | `--dry-run` on a fresh box lists `CHANGE` lines and exits 10. On a converged box it exits 0. `find / -newer <marker> -xdev` shows no changes outside `/tmp`. |
| IDEM-7 | **Update path, unpinned.** | A re-run performs `pacman -Syu`, `ollama pull` for each configured model, `hermes update`, and N.O.M.A.D. `compose pull` + `up -d`. When upstream has nothing new, IDEM-1 still holds. |
| IDEM-8 | **Live state wins.** | Delete `/var/lib/pithos/state.json` and re-run. The result is identical to a normal converged run. |
| IDEM-9 | **Backups.** | Before the first edit of `/etc/default/limine`, `/etc/default/grub`, `/etc/sdboot-manage.conf` or `/etc/fstab`, a copy exists in `/var/lib/pithos/backup/<ts>/`. |
| IDEM-10 | **Lock.** | A second concurrent `pithos install` exits 4 within 1 s. |
| IDEM-11 | **Logs.** | `/var/log/pithos/install-<ts>.log` exists (0600), every step has an `OK/CHANGE/SKIP/WARN/FAIL` line, and `grep` finds no N.O.M.A.D. secret or token in it. |
| IDEM-12 | **Never prompts.** | Runs to completion with stdin closed (`</dev/null`) and no TTY. |

### REQ-PRE: Preflight (phase 0)

| ID | Requirement | AC |
|---|---|---|
| PRE-1 | Supported platform is Arch-family. Anything else exits 2 unless `--untested-debian`. | On a Debian container, exit 2 and a message naming the flag. |
| PRE-2 | Must be a BC-250 GPU (Cyan Skillfish / gfx1013). | On other hardware or a VM: exit 2. On the reference box: PASS. (Confirm the PCI ID on the reference box with `lspci -nn` and record it in params.env **[UNVERIFIED]**.) |
| PRE-3 | Detect the bootloader: Limine, GRUB, or systemd-boot. | It reports the right one on the Limine board and on the GRUB reference box. |
| PRE-4 | Disk and network checks. | It fails with a clear message when `/` has < 40 GB free or when `archlinux.org` is unreachable. |
| PRE-5 | Prints a WARN (not a failure) when UMA ≠ 512 MiB or Secure Boot is on. | It shows the WARN with a link to BC250-GPU-MEMORY §1. |

### REQ-SYS: System (phase 1)

| ID | Requirement | AC |
|---|---|---|
| SYS-1 | Full upgrade plus `--needed` packages. AUR builds run as `--user`. | `pacman -Qi` shows every listed package. No `makepkg` runs as root. |
| SYS-2 | Kernel params come from the single file `params.env`: `ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466`. | After the reboot, `/proc/cmdline` contains exactly one of each token. |
| SYS-3 | Limine: edit `KERNEL_CMDLINE[default]` and every per-kernel `KERNEL_CMDLINE["..."]`, then run `limine-mkinitcpio`. | On the Limine board, a line with old values (for example `4194304`) gets replaced, other tokens (root, `rd.luks.*`) are byte-identical, and the params survive a kernel update. |
| SYS-4 | GRUB: edit `GRUB_CMDLINE_LINUX_DEFAULT`, then run `grub-mkconfig`. | Same as SYS-3, on the GRUB reference box. |
| SYS-5 | systemd-boot: best effort (`sdboot-manage`). | Unit test only (fixture file). No hardware AC. |
| SYS-6 | TTM modprobe and tmpfiles files hold the same values. | `/sys/module/ttm/parameters/pages_limit` = 3959290, and `mem_info_gtt_total` ≈ 15466 MiB. |
| SYS-7 | Swap: ≥ 16 GiB disk-backed. Create a btrfs-aware swapfile only if short. | It accepts an existing 16 GiB partition (no change). On a btrfs root with no swap, it creates `/swap/swapfile` and the swapfile is active after the reboot. |
| SYS-8 | Groups `render` and `video` for `--user` and `ollama`. | `id -nG` shows them. |

### REQ-GOV: GPU governor (phase 2)

| ID | Requirement | AC |
|---|---|---|
| GOV-1 | Install `cyan-skillfish-governor-smu` (AUR, with a git fallback). Service enabled and active. | `systemctl is-active` = active, and `pp_dpm_sclk` moves under load. |
| GOV-2 | Minimum voltage is **never below 700 mV**. | A config at 650 mV is raised to 700 with a WARN. A config at 750 mV is left alone. |

### REQ-OLL: Ollama (phase 3)

| ID | Requirement | AC |
|---|---|---|
| OLL-1 | `ollama-vulkan` from pacman. | `/usr/bin/ollama` exists and `pacman -Qi ollama-vulkan` succeeds. |
| OLL-2 | Settings live **only** in the drop-in `10-pithos.conf` (CLI-SPEC §2.2). | `systemctl show ollama -p Environment` contains every key. The packaged unit file is unchanged (`pacman -Qkk ollama` is clean). |
| OLL-3 | `CAP_PERFMON` comes from `AmbientCapabilities`, not `setcap`. | Still present after `pacman -S ollama` reinstalls. |
| OLL-4 | Vulkan is used. | `journalctl -u ollama -b` has `library=Vulkan`. |
| OLL-5 | Warm-up unit loads the default model before the display manager. | After a reboot into GUI mode, `/api/ps` shows the default model with `size_vram == size`. |
| OLL-6 | Bind address follows CLI-SPEC §2.4. | Default without N.O.M.A.D.: `ss -ltn` shows `127.0.0.1:11434` only. |

### REQ-MOD: Models (phase 4)

| ID | Requirement | AC |
|---|---|---|
| MOD-1 | Pull `PITHOS_MODEL` (default `qwen3.5:9b`). | It shows in `ollama list`. A second run downloads 0 bytes. |
| MOD-2 | `--server-model` is pulled but loaded only by `pithos toggle headless`. | In GUI mode, `/api/ps` never lists the server model. |
| MOD-3 | `nomic-embed-text:v1.5` is pulled when N.O.M.A.D. is on. | It shows in `ollama list`. |
| MOD-4 | Untested tags print a WARN but are allowed. | `--model qwen3.5:9b-q8_0` installs and logs `WARN untested-model`. |
| MOD-5 | Models are never deleted by `install`. | Removing a model from config and re-running leaves it in `ollama list`. |
| MOD-6 | If `PITHOS_MODEL`'s size plus its 64K KV cache is over the model allowance in REQ-NOM (7.75 GiB with GUI and N.O.M.A.D. on), print `WARN over-budget`. It still installs. | `--model qwen3.5:9b-q8_0` logs `WARN over-budget`. `qwen3.5:9b` doesn't. |

### REQ-NOM: Project N.O.M.A.D. (phase 5)

The service audit (keep/drop/optional with reasons, RAM and disk per container) is in [`nomad/README.md`](../nomad/README.md#service-audit). In short, Pithos runs **admin, mysql (tuned) and redis** from compose, plus **qdrant and kiwix**, which the admin creates at runtime. It **drops** `updater` and the never-created `nomad_ollama`. **`dozzle` and `disk-collector` are optional and off** (compose profiles `logs` and `diskinfo`).

| ID | Requirement | AC |
|---|---|---|
| NOM-1 | Deploy `nomad/compose.yml` (the Pithos copy) to `/opt/project-nomad/compose.yml` and run `docker compose -p project-nomad --env-file /var/lib/pithos/nomad.env -f /opt/project-nomad/compose.yml pull` then `up -d`. Optional profiles come only from `--nomad-logs` / `--nomad-diskinfo`. | `diff -u nomad/upstream/management_compose.yaml nomad/compose.yml` shows only the changes listed in nomad/README (CI). On the box, `docker ps` shows exactly `nomad_admin`, `nomad_mysql`, `nomad_redis` (plus `nomad_qdrant` and `nomad_kiwix_server` once created). No `nomad_updater`, `nomad_dozzle`, `nomad_disk_collector` or `nomad_ollama`. |
| NOM-2 | Secrets are generated once (hex only) into `/var/lib/pithos/nomad.env` (0600, root) and reused. The compose file holds no secrets. `/opt/project-nomad/mysql` is never deleted. | Re-run: `nomad.env` is byte-identical, the containers aren't recreated (IDEM-2), and N.O.M.A.D. data survives. Deleting a key from `nomad.env` makes compose refuse to start (`:?`) and the step FAIL, not start with an empty password. |
| NOM-3 | No `nomad.service`. The containers' restart policy covers restarts. `docker.service` has `RequiresMountsFor=/opt/project-nomad/storage`. | After a reboot, the containers are up. |
| NOM-4 | `--content-disk` mounts by UUID with `nofail`. No placeholder fstab lines. | Without the flag, fstab is unchanged and a WARN is shown. |
| NOM-5 | **Scripted remote Ollama.** After `nomad_admin` is healthy, `GET /api/ollama/remote-status`. If it isn't configured and connected, `POST /api/ollama/configure-remote` with `{"remoteUrl":"http://host.docker.internal:11434"}`. This happens before anyone can install the AI Assistant, so `nomad_ollama` is never created. | A fresh install ends with `remote-status` = `{configured:true, connected:true}`, `nomad_qdrant` exists, and `docker ps -a` has no `nomad_ollama`. A re-run makes no POST. |
| NOM-6 | **Memory limits.** The compose services have `mem_limit` (admin 1g, mysql 384m, redis 128m, dozzle 64m, disk-collector 32m). The admin-created containers get `docker update --memory` (qdrant 768m, kiwix 384m) on every run when the limit differs. The admin recreates these on app updates, so the re-run restores the limit. | `docker inspect -f '{{.HostConfig.Memory}}'` matches the table for each container. A re-run on a converged box changes nothing. |
| NOM-7 | **Upstream drift check.** Fetch upstream `install/management_compose.yaml`. If it defines a service that isn't in the Pithos copy or the dropped list, print `WARN nomad-upstream-drift <service>` and keep deploying the Pithos copy. | Add a fake service to a fixture of upstream's file: the WARN appears and the deploy is unchanged. |

#### Memory budget (BC-250, GUI mode, default model, N.O.M.A.D. on)

The board has 16 GB of GDDR6 shared by the CPU and GPU. The BIOS carves out 512 MiB as UMA VRAM (which holds the framebuffer), which leaves about **15.4 GiB `MemTotal`** **[EST: record `free -m` on the reference box]**. `amdgpu.gttsize=15466` is a **ceiling**, not a reservation: it lets the GPU map up to ~15.1 GiB of that same RAM. Ollama's model, the desktop and the containers all draw from one pool. Ollama also reads "free VRAM" from that shared pool. That's why the warm-up unit loads the model before the display manager (OLL-5), and why the containers need hard limits.

GiB. "Ceiling" means that row's `mem_limit`, or a realistic peak where nothing can be limited.

| Item | Typical | Ceiling | Source |
|---|---|---|---|
| `qwen3.5:9b` weights (Q4_K_M, including the 0.92 GB vision projector) | 6.15 | 6.15 | 6.6 GB, MODELS.md |
| KV cache, 64K, `q8_0`, flash attention | 1.0 | 1.0 | 1.1 GB, MODELS.md |
| Vulkan compute buffers and driver | 0.6 | 0.8 | [EST] |
| `nomic-embed-text:v1.5` (stays loaded: `KEEP_ALIVE=-1`, `MAX_LOADED_MODELS=2`) | 0.35 | 0.35 | 274 MB + context [EST] |
| Ollama server/runner, CPU side | 0.3 | 0.4 | [EST] |
| **Ollama subtotal** | **8.4** | **8.7** | |
| Kernel, systemd, NetworkManager, journald, governor | 0.6 | 0.8 | [EST] |
| `dockerd` + `containerd` | 0.15 | 0.2 | [EST] |
| XFCE session | 0.5 | 0.7 | [EST] |
| Firefox (N.O.M.A.D. UI and a few tabs) | 1.0 | 1.5 | [EST], no limit |
| Hermes (one session) | 0.25 | 0.4 | [EST] |
| **Host subtotal** | **2.5** | **3.6** | |
| `nomad_admin` | 0.35 | 1.0 | `mem_limit` |
| `nomad_mysql` (tuned) | 0.25 | 0.375 | `mem_limit` |
| `nomad_redis` | 0.03 | 0.125 | `mem_limit` |
| `nomad_qdrant` | 0.2 | 0.75 | `docker update` |
| `nomad_kiwix_server` | 0.1 | 0.375 | `docker update` |
| **N.O.M.A.D. subtotal** | **0.93** | **2.6** | |
| **Total** | **≈ 11.8** | | |
| **Headroom** (page cache for ZIM reads, Supply Depot apps, spikes) | **≈ 3.6** | | |

**Budget rule (testable):** Ollama ceiling + host typical + the sum of N.O.M.A.D. limits ≤ `MemTotal` − 1 GiB. Here that's 8.7 + 2.5 + 2.6 = **13.8 ≤ 14.4**. Every container from the [service audit](../nomad/README.md#service-audit) has to keep that true. Optional profiles add 0.1 GiB. Supply Depot apps the user installs come out of the headroom, and `pithos check` WARNs on any running `nomad_*` container without a limit.

**Model allowance.** Under that rule, the chat model's weights plus its 64K KV cache can use at most 14.4 − 2.5 − 2.6 − 0.8 − 0.35 − 0.4 ≈ **7.75 GiB** in GUI mode with N.O.M.A.D. on. `qwen3.5:9b` uses 7.15. Of the [9B candidates](MODELS.md#9b-variants-to-test-on-the-bc-250), UD-Q4_K_XL fits (≈ 6.6). Q6_K (≈ 7.95), the MTP build (≈ 9.4) and q8_0 (≈ 10.3) don't fit next to the desktop and N.O.M.A.D.; they are for headless, or GUI without N.O.M.A.D.

What the dropped services save, and what tuning saves: the dropped and optional containers are only about 55 MB, and they go for security and update-path reasons. The real savings are MySQL tuning (about 0.15-0.2 GiB) and never creating `nomad_ollama` (0.5 GiB or more plus a ~3 GB image, CPU-only on gfx1013) **[EST]**.

**Headless with the 35B-A3B server model** doesn't fit with N.O.M.A.D. running. Weights alone are 10.7 GiB, and with KV and buffers it's about 12 GiB or more **[EST]**. So `pithos toggle headless` with a server model also stops the N.O.M.A.D. stack and unloads `nomic-embed-text` (TGL-3). Headless with the 9B keeps N.O.M.A.D. running.

| ID | Requirement | AC |
|---|---|---|
| NOM-8 | Validate the budget on hardware. | On the reference box in GUI mode after warm-up, with N.O.M.A.D. idle, Firefox on the N.O.M.A.D. UI and one Hermes chat: `ollama ps` shows 100% GPU for both models, `MemAvailable` ≥ 1 GiB, and `docker stats --no-stream` readings are recorded in nomad/README (they replace the [EST] values). |

### REQ-FW: Firewall (phase 6)

| ID | Requirement | AC |
|---|---|---|
| FW-1 | ufw active, deny incoming. If `sshd` is enabled, ssh is allowed before ufw is enabled. | `ufw status verbose` shows active / deny (incoming). An ssh session survives the run. |
| FW-2 | Rules follow CLI-SPEC §2.4 and are tagged `pithos`. The 11434 allow covers only the Docker subnets (`docker0` and `project-nomad_default`, from `docker network inspect`). | From another LAN host: 11434 refused by default, open with `--serve-lan`. From `nomad_admin`: `curl http://host.docker.internal:11434/v1/models` works. |
| FW-3 | Docker-published ports (8080; 9999 with `--nomad-logs`; the runtime apps' ports such as Kiwix 8090 and Qdrant 6333/6334) are limited to the LAN and Docker ranges through `DOCKER-USER`. | From a non-LAN source (a test netns or VLAN): dropped. From the LAN: allowed. **[UNVERIFIED]** until run on hardware. |
| FW-4 | Re-runs reconcile only rules tagged `pithos`. | A hand-added non-Pithos rule survives. A stale Pithos rule is removed. |

### REQ-HER: Hermes (phase 7)

| ID | Requirement | AC |
|---|---|---|
| HER-1 | Install Hermes as `--user` with `install.sh --non-interactive` when missing; otherwise run `hermes update`. | `hermes --version` works for the user, and nothing is created under `/root`. |
| HER-2 | Create profile `oracle` (configurable) and set provider `custom`, `base_url http://127.0.0.1:11434/v1`, `model.default` = `PITHOS_MODEL`, `context_length 65536`, using the Hermes CLI. | `hermes -p oracle config get model.default` returns the configured model. |
| HER-3 | Smoke test. | `hermes -p oracle chat -q "reply with OK"` answers. On failure: WARN plus log path, and install still exits 0. |
| HER-4 | No real names, home paths or hostnames in any Pithos file or log. | The OPSEC grep (NFR-6) is clean. |

### REQ-CHK, REQ-TGL, REQ-UNI

| ID | Requirement | AC |
|---|---|---|
| CHK-1 | The 19 checks in CLI-SPEC §3, with expected values from `params.env`/`pithos.conf`. | On a converged box: exit 0. Breaking each item (one at a time) turns exactly that check to FAIL/WARN. |
| CHK-2 | `--json` output for agents. | Valid JSON, and the counts add up. |
| TGL-1 | `pithos toggle headless/gui` per CLI-SPEC §4. | Headless: no display manager, server model at 100% GPU. GUI: server model unloaded, 9B at 100% GPU. |
| TGL-2 | `--persist` sets the default target. | The target survives a reboot. |
| TGL-3 | Headless **with a server model**: stop the N.O.M.A.D. stack (`docker compose stop` plus the runtime `nomad_*` containers) and unload `nomic-embed-text`, then warm the server model. `gui` starts N.O.M.A.D. again. `--keep-nomad` overrides with a WARN. Headless without a server model leaves N.O.M.A.D. running. | After `toggle headless` with the 35B set: no running `nomad_*` containers, and the 35B at 100% GPU. After `toggle gui`: the containers are up and NOM-5 status is connected. |
| UNI-1 | `pithos uninstall` reverses the manifest and keeps packages. | After uninstall, `pithos check` shows Pithos-specific checks as FAIL/SKIP, the bootloader file matches the backup (or has the Pithos tokens removed), and a second uninstall reports 0 changed. |

## 5. Non-functional requirements

| ID | Requirement |
|---|---|
| NFR-1 | Bash, `shellcheck`-clean, `set -euo pipefail`. One file per phase under `lib/`. No Python on the box. |
| NFR-2 | Unattended. No prompts, including inside upstream scripts (Hermes `--non-interactive`; N.O.M.A.D. stock installer not run on CachyOS). |
| NFR-3 | A fresh install, excluding model downloads, finishes in under 30 minutes on the reference box over typical home broadband. Long pulls show progress. |
| NFR-4 | Network operations retry 3 times with backoff. A failed model pull doesn't undo finished phases. |
| NFR-5 | Unit tests (bats) for parsers and token editors, with fixtures for Limine/GRUB/sdboot files that include LUKS and multi-kernel cases. An Arch container runs the dry-run path in CI. Hardware ACs are run on the reference box (GRUB) and the second board (Limine). |
| NFR-6 | **OPSEC.** No personal names, usernames, home paths, hostnames or emails in the repo, examples, logs or test fixtures. Use `<user>`, `<profile>`, `<host>`. CI greps for a denylist and for `/home/[a-z]` outside placeholders. |
| NFR-7 | Agent-run friendly. Every command is non-interactive, exit codes are documented, `--json` exists for `check`, and AC verification can be scripted. Dev-agent tickets carry no "ask for approval before acting" steps. |
| NFR-8 | Forward compatible. The installer detects capabilities, not versions. For example it checks `ufw` and `limine-mkinitcpio` exist, not specific versions. Upstream changes surface as clear FAIL messages that name the step. |

## 6. Contradictions resolved in this revision

| # | Was | Now |
|---|---|---|
| 1 | `amdgpu.gttsize=14` in CLI-SPEC, BACKLOG #5 and the check | `15466` everywhere, from `params.env` |
| 2 | GRUB generator writes `ttm.pages_limit=4194304`; the check calls that value bad | Generator is M2 and must read `params.env` (CLI-SPEC §6) |
| 3 | systemd-boot/GRUB only; INSTALL recommended GRUB | Limine preferred, GRUB supported |
| 4 | "7 phases" while 8 were listed | Phases 0-8, defined |
| 5 | `--no-model` and `--untested-debian` used but not defined | Defined in CLI-SPEC §2 |
| 6 | Dry run exits 1; the code exits 0 | 0 or 10 |
| 7 | `/swapfile` required; INSTALL makes a swap partition | Any disk-backed swap ≥ 16 GiB |
| 8 | Keep-alive 24h (spec) vs "forever, 2 models" (ARCHITECTURE) | `-1`, `MAX_LOADED_MODELS=2` everywhere |
| 9 | `pithos-gui` vs `pithos-mode` vs `pithos-ollama-big.service` on the same port | `pithos toggle` in iteration 1; big service dropped; `pithos mode` is M2 |
| 10 | `nomad.service` as `User=ollama` | Removed; Docker restart policy |
| 11 | fstab `UUID=___` placeholder vs "mount the content disk first" | `--content-disk` or WARN |
| 12 | Example output showed the wrong GPU and wrong totals | Rules in CLI-SPEC §3 |
| 13 | Ollama written only when its unit is absent (never, after install.sh) | pacman package plus drop-in |
| 14 | `bin/pithos install` stub (fake vulkan binary, `ollama serve llama`, `/etc/default/ollama`) | Replaced by the phases here; the stub is deleted by story A1 |
| 15 | nftables profile (issue #6) vs CachyOS ufw | ufw only; `nftables/pithos.nft` removed |
| 16 | Stock `install_nomad.sh` on CachyOS | D11 |
| 17 | Hermes `config.json` with a hard-coded home path; Hermes on :8080 | Hermes CLI config as `$SUDO_USER`; never on 8080 |
| 18 | "Unmodified upstream compose" (earlier draft of D11) vs the earlier approach of an edited compose file with N.O.M.A.D.'s Ollama removed | Pithos-maintained copy with a documented diff (D11, `nomad/`) |
| 19 | Remote-Ollama URL as a manual UI step with the LAN IP (and "scripting is M3") | Scripted in M1 (NOM-5) with `host.docker.internal`, so a DHCP change doesn't break it |
| 20 | No memory accounting for N.O.M.A.D.; all six upstream services run, MySQL at defaults | Audit, budget table, `mem_limit` (NOM-6), 35B headless stops N.O.M.A.D. (TGL-3) |
| 21 | ufw allowed 11434 from all of `172.16.0.0/12` | Only the actual Docker subnets (FW-2) |

## 7. Build order (epics and stories for the board)

Arrows are dependencies. Stories in the same epic can usually run in parallel after the first one.

- **A. Framework** (blocks everything)
  - A1 `pithos` entry point and subcommands, flag/config parsing, `--print-config`, exit codes; delete the old `bin/pithos install` stub
  - A2 Step engine (detect, compare, apply, verify), output format, `--dry-run`
  - A3 Logging, `state.json`, lock, reboot boundary (exit 3), `--reboot`
  - A4 Atomic writes, manifest, backups
  - A5 bats harness, shellcheck CI, Arch container dry-run job, OPSEC grep job, N.O.M.A.D. compose diff job (only the changes listed in nomad/README)
- **B. Preflight and system** (after A): B1 preflight, B2 packages/AUR-as-user, B3 kernel-param token editor + Limine + GRUB + sdboot, B4 TTM files, B5 swap, B6 groups
- **C. Governor** (after B2): C1 install plus the 700 mV guard
- **D. Ollama** (after B2): D1 package, drop-in, warm-up unit; D2 model pulls
- **E. N.O.M.A.D.** (after B2): E1 Docker plus mount drop-in; E2 deploy `nomad/compose.yml` with persistent secrets, profiles and the CI diff check; E3 content disk; E4 scripted remote Ollama (NOM-5, after D1 and F1); E5 runtime-container limits, the upstream drift WARN, and the hardware budget run (NOM-6 to NOM-8)
- **F. Firewall** (after D1, E2): F1 ufw rules, F2 `DOCKER-USER` block (hardware-validated)
- **G. Hermes** (after D2): G1 install/update as user, G2 profile config plus smoke test
- **H. `pithos check`** (one check per phase story; H1 framework after A2), H2 `--json`
- **I. `pithos toggle`** (after D1, G2)
- **J. `pithos uninstall`** (after A4, all phases)
- **K. Docs** (last): reconcile INSTALL.md with the shipped behaviour and update the issue template

Critical path: A1 → A2 → A3 → B3 → D1 → E2 → F1 → H, then the hardware AC run on both boards.

## 8. Known risks

- **Docker vs ufw** (FW-3) is the riskiest piece. It needs a hardware test early.
- **Memory budget** figures are mostly [EST] until NOM-8 runs. Embedding big ZIMs grows Qdrant past its limit (it gets OOM-killed, not the model). Supply Depot apps come out of the headroom.
- **N.O.M.A.D. API drift:** NOM-5 depends on `/api/ollama/configure-remote` and `remote-status`. If upstream changes them, the step FAILs with the endpoint named (NFR-8), and the manual UI step is the fallback.
- **Unpinned updates** can break things. That is D1 by design. Mitigations: `pithos check` after every update, and the pacman-cache rollback note in CLI-SPEC §7 (for example llama.cpp issue 33369 on Vulkan).
- **Ollama MTP drafting on Vulkan/gfx1013** is untested. It only matters if a `-mtp` model tag is adopted (MODELS.md).
