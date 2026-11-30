# Pithos CLI Specification (installer iteration 1)

This is the command interface for the `pithos` tool. The numbered requirements, acceptance criteria, scope, and build order are in [INSTALLER-REQUIREMENTS.md](INSTALLER-REQUIREMENTS.md). Where the two disagree, **INSTALLER-REQUIREMENTS.md wins** and this file gets fixed.

Spec version **0.2.0** (2026-11-30). It replaces 0.1.0. A table of what changed and why is at the end.

Shell examples use **fish**.

---

## 1. Command family

One entry point, `pithos`, installed to `/usr/local/bin/pithos`, with subcommands. (Arch and Debian already have an unrelated `pithos` package, a Pandora client, at `/usr/bin/pithos`. If Pithos is ever packaged, the package is named `pithos-os`.)

| Command | Iteration | Purpose |
|---|---|---|
| `pithos install` | **1** | Install **and update** everything on a CachyOS BC-250 box. Re-running it is how you update. |
| `pithos update` | **1** | Alias for `pithos install` that reuses the saved config (no new flags needed). |
| `pithos check` | **1** | Read-only verification, pass/fail per check |
| `pithos toggle` | **1** | Switch between **GUI** (desktop) and **headless** (no display manager, maximum free memory) |
| `pithos uninstall` | **1** | Remove what `pithos install` added |
| `pithos mode` | M2 | Desktop/server/cluster boot modes (design only, see §6) |
| `pithos archive` | M5 | Model provenance archive (see MODELS.md) |

Every subcommand supports `-h/--help`. `pithos install`, `pithos uninstall` and `pithos toggle` must run as root (`sudo`). `pithos check` runs as any user, and some checks report `SKIP` without root.

---

## 2. `pithos install`

```fish
sudo pithos install [OPTIONS]
```

### Options

| Option | Config key (`/etc/pithos/pithos.conf`) | Default | Meaning |
|---|---|---|---|
| `--dry-run` (alias `--plan`) | — | off | Detect only and print the plan. Writes nothing. |
| `--model <tag>` | `PITHOS_MODEL` | `qwen3.5:9b` | Default chat model, used by Ollama warm-up and as Hermes' default. Any Ollama tag or `hf.co/<repo>:<QUANT>`. A tag not on the MODELS.md tested list gets a `WARN untested-model` line but still installs. |
| `--server-model <tag>` | `PITHOS_SERVER_MODEL` | empty | Extra model **for headless mode only**, such as `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`. It is pulled, but only `pithos toggle headless` ever loads it. |
| `--no-model` | `PITHOS_PULL_MODELS=no` | pull | Skip all model pulls. |
| `--serve-lan` | `PITHOS_SERVE=lan` | `local` | Let LAN clients reach Ollama on 11434. The default, `local`, means this box only (see §2.4). |
| `--lan-cidr <cidr>` | `PITHOS_LAN_CIDR` | auto | LAN range for `--serve-lan` and for N.O.M.A.D. Defaults to the subnet of the default-route interface. |
| `--no-nomad` | `PITHOS_NOMAD=no` | install | Skip Project N.O.M.A.D. |
| `--nomad-logs` | `PITHOS_NOMAD_LOGS=yes` | off | Also run N.O.M.A.D.'s Dozzle log viewer (compose profile `logs`, port 9999, no authentication). |
| `--nomad-diskinfo` | `PITHOS_NOMAD_DISKINFO=yes` | off | Also run N.O.M.A.D.'s disk-collector (compose profile `diskinfo`, which mounts the host root read-only) for the Settings disk panel. |
| `--content-disk <path>` | `PITHOS_CONTENT_DISK` | none | Block device or `/dev/disk/by-uuid/...` to mount at `/opt/project-nomad/storage`. Without it, N.O.M.A.D. uses the root disk and prints a WARN. |
| `--no-hermes` | `PITHOS_HERMES=no` | install | Skip installing and configuring Hermes. |
| `--hermes-profile <name>` | `PITHOS_HERMES_PROFILE` | `oracle` | Hermes profile that gets created and configured. (Not `pithos`: Hermes turns every profile name into a shell command, which would shadow this CLI.) |
| `--user <name>` | `PITHOS_USER` | `$SUDO_USER` | Desktop/Hermes user. The installer stops with an error if neither is set. |
| `--gui` / `--headless` | `PITHOS_BOOT=gui\|headless` | keep current | Default boot target (`graphical.target` or `multi-user.target`). |
| `--no-system-upgrade` | `PITHOS_SYSTEM_UPGRADE=no` | upgrade | Skip `pacman -Syu`. Package installs can then fail on a stale database. |
| `--with-sensors` | `PITHOS_SENSORS=yes` | off | Install `nct6687d-dkms-git` and blacklist `nct6683`. |
| `--reboot` | — | off | Reboot automatically at the reboot boundary, then exit 3. |
| `--force` | — | off | Re-render and re-apply every Pithos-owned file even when its hash matches. Never skips preflight. |
| `--untested-debian` | — | off | Allow the best-effort Debian/Ubuntu path (§2.6). |
| `--yes` | — | **implied** | Accepted for compatibility. The installer never prompts. |
| `-v/--verbose`, `-q/--quiet` | — | | Output level. |

Precedence: **flags > `/etc/pithos/pithos.conf` > defaults**. After a successful run the effective values are written back to `pithos.conf`, so `pithos update` reproduces the same install. `pithos install --print-config` prints the effective values and exits 0.

`pithos.conf` is `KEY=value` lines, read by a parser and never `source`d. It holds **no secrets**.

### Exit codes (shared by `install`, `update`, `uninstall`)

| Code | Meaning |
|---|---|
| 0 | Converged. Nothing left to do. (In `--dry-run`: nothing would change.) |
| 2 | Preflight failed (wrong OS, wrong hardware, no network, disk full, ...). Nothing was changed. |
| 3 | **Reboot required.** Everything that could be done before the reboot is done. Reboot, then run the same command again. |
| 4 | Another `pithos install/uninstall/toggle` holds the lock. |
| 10 | `--dry-run` only: changes are pending. |
| 20-29 | A phase failed. The code is 20 plus the phase number. stderr names the step. Re-running is safe. |
| 1 | Usage error (bad flag). |

### 2.1 Idempotency and update model

`pithos install` is a **convergent** installer. Every step does the same four things: **detect** the live state, **compare** it with the desired state, **apply** only the difference, and **verify**. The full contract, with acceptance criteria, is REQ-IDEM in INSTALLER-REQUIREMENTS.md. In short:

- A second run on a converged box changes nothing, restarts nothing, and ends with `0 changed`.
- **No version pinning.** Re-running is the update path. It runs a full `pacman -Syu` (Arch never does partial upgrades), runs `ollama pull` for each configured model (only changed layers download), `hermes update`, and a N.O.M.A.D. compose `pull` + `up -d`. When something upstream breaks, it is handled in [troubleshooting](#7-troubleshooting-notes), not with a pin.
- State is read from the live system. `/var/lib/pithos/state.json` only records history, backups and `reboot_required`. Deleting it is always safe.
- Files Pithos owns are written atomically (temp file, then rename) and tracked in `/var/lib/pithos/manifest`. Files Pithos edits but doesn't own (`/etc/default/limine`, `/etc/default/grub`, `/etc/fstab`) are backed up to `/var/lib/pithos/backup/<timestamp>/` before the first edit, then changed token by token.
- Log: `/var/log/pithos/install-<timestamp>.log` (mode 0600). Each line is `[phase/step] OK|CHANGE|SKIP|WARN|FAIL message`. Secrets are never logged.
- Lock: `flock /run/pithos.lock`.

### 2.2 Phases

The phases always run in this order. Each one ends with its own verify step. A phase that is already converged prints `OK` lines and does nothing else.

**Phase 0: Preflight (read-only, runs in `--dry-run` too)**
- Platform: CachyOS or another Arch-family system (`/etc/arch-release`) is supported. Any other OS exits 2 unless `--untested-debian` is set.
- Hardware: exits 2 if no BC-250 GPU is found (AMD Cyan Skillfish, gfx1013; match on the PCI ID and `vulkaninfo` device name). Prints a WARN if the UMA carve-out isn't 512 MiB (`mem_info_vram_total`; BIOS stays manual) or if Secure Boot is on.
- Bootloader: detect **Limine** (`/etc/default/limine`), **GRUB** (`/etc/default/grub` and `grub-mkconfig`), or **systemd-boot** (`/etc/sdboot-manage.conf`). If none is found, exit 2 with a pointer to manual steps.
- Disk: at least 40 GB free on `/` (plus 12 GB more with `--server-model`). Network: `archlinux.org`, `ollama.com`, `huggingface.co`, `github.com`, `ghcr.io` are reachable.
- Firewall: ufw is installed. (CachyOS enables it at install time with deny incoming and allow outgoing.)

**Phase 1: System**
- `pacman -Syu --needed --noconfirm` plus base packages: `vulkan-radeon`, `vulkan-tools`, `ufw`, `docker`, `docker-compose`, `jq`, `curl`, `git`, `base-devel`, and `paru` (CachyOS repo; built from AUR on plain Arch). AUR builds run as `--user`, never as root.
- Kernel parameters: `ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466`. These live in **one** file, `/usr/local/share/pithos/params.env`, which the installer, `pithos check` and the (M2) boot-entry generator all read.
  - **Limine (preferred):** edit `KERNEL_CMDLINE[default]` **and** every per-kernel `KERNEL_CMDLINE["..."]` line in `/etc/default/limine`, then run `limine-mkinitcpio`.
  - **GRUB (supported):** edit `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, then run `grub-mkconfig -o /boot/grub/grub.cfg`.
  - **systemd-boot (best effort):** edit `LINUX_OPTIONS` in `/etc/sdboot-manage.conf`, then run `sdboot-manage gen`.
  - Edits are token-aware. An existing `ttm.pages_limit=`, `ttm.page_pool_size=` or `amdgpu.gttsize=` token is **replaced**, never duplicated. Every other token (root, `rd.luks.*`, resume, `quiet`, ...) stays byte-for-byte.
- `/etc/modprobe.d/ttm-gpu-memory.conf` and `/etc/tmpfiles.d/gpu-ttm-memory.conf` get the same values.
- Swap: if there is at least 16 GiB of **disk-backed** swap (partition or file), do nothing. Otherwise create a 16 GiB swapfile. On btrfs (the CachyOS default) use `btrfs filesystem mkswapfile` in a `/swap` subvolume; otherwise `fallocate`. CachyOS's zram stays as it is.
- Groups: `--user` and `ollama` are added to `render` and `video`.
- **Reboot boundary:** if the live `/proc/cmdline` lacks the params, or the running kernel's modules directory is gone after the upgrade, set `reboot_required`, finish phases 2-5 (they don't depend on the new params), skip the GPU-dependent verify steps in phase 3, and exit **3**.

**Phase 2: GPU governor**
- Install `cyan-skillfish-governor-smu` (AUR via paru, as `--user`). If AUR fails, build from `github.com/filippor/cyan-skillfish-governor` branch `smu`.
- Config `/etc/cyan-skillfish-governor-smu/config.toml`: the installer **refuses to write any minimum voltage below 700 mV**. If an existing config has a lower value, it is raised to 700 mV and a WARN is printed.
- Enable and start the service.

**Phase 3: Ollama (Vulkan)**
- `pacman -S --needed ollama-vulkan` (pulls `ollama`). The binary is `/usr/bin/ollama`, models live in `/var/lib/ollama`, and the unit is the package's `ollama.service`.
- Pithos settings go **only** in the drop-in `/etc/systemd/system/ollama.service.d/10-pithos.conf`. The packaged unit is never edited. If the drop-in's hash differs from the rendered template, it is rewritten, followed by `daemon-reload` and **one** restart. If nothing changed, nothing restarts.

```ini
# /etc/systemd/system/ollama.service.d/10-pithos.conf  (owned by pithos install)
[Service]
Environment="OLLAMA_VULKAN=1"
Environment="OLLAMA_IGPU_ENABLE=1"
Environment="OLLAMA_HOST=127.0.0.1:11434"      # see 2.4: 0.0.0.0:11434 when N.O.M.A.D. or --serve-lan is on
Environment="OLLAMA_CONTEXT_LENGTH=65536"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_MAX_LOADED_MODELS=2"       # chat model + nomic-embed-text
Environment="OLLAMA_KEEP_ALIVE=-1"             # see 2.5
Environment="OLLAMA_NO_CLOUD=1"                # all-local box
AmbientCapabilities=CAP_PERFMON                # Vulkan reports real free VRAM; survives package updates (setcap would not)
ManagedOOMMemoryPressure=auto
ManagedOOMSwap=auto
OOMScoreAdjust=-500
```

- `pithos-ollama-warm.service` (oneshot, `After=ollama.service`, `Before=display-manager.service`, `WantedBy=multi-user.target`) loads the current default model (§2.5) with one empty request, so the chat model gets GPU memory **before** a desktop or browser does.
- Verify: `systemctl show ollama -p Environment` matches the drop-in, `journalctl -u ollama -b` shows `library=Vulkan`, and after warm-up `/api/ps` reports `size_vram == size` (100% GPU).

**Phase 4: Models** (skipped with `--no-model`)
- `ollama pull` for `PITHOS_MODEL`, `nomic-embed-text:v1.5` (when N.O.M.A.D. is on), and `PITHOS_SERVER_MODEL` (if set). A pull of a model that's already up to date downloads nothing. Pulls are retried 3 times with backoff.
- A model that is no longer configured is **not** deleted. Use `ollama rm` or `pithos uninstall --purge-models`.

**Phase 5: Project N.O.M.A.D.** (skipped with `--no-nomad`; requirements NOM-1 to NOM-8)
- Upstream `install_nomad.sh` exits on anything that isn't Debian and asks questions, so it isn't run on CachyOS. Pithos ships its own copy of upstream's compose file, [`nomad/compose.yml`](../nomad/compose.yml). The unmodified upstream copy sits beside it, and [`nomad/README.md`](../nomad/README.md) has the service audit and every change. N.O.M.A.D.'s code isn't forked; only the compose file is maintained.
- What runs: `admin`, `mysql` (tuned for low memory), `redis`. `updater` is removed (`pithos update` is the only update path). `dozzle` and `disk-collector` sit behind the compose profiles `logs` and `diskinfo` and are off unless `--nomad-logs` or `--nomad-diskinfo` is given. Every service has a `mem_limit`.
- Docker comes from pacman (`docker`, `docker-compose`). `docker.service` gets the drop-in `RequiresMountsFor=/opt/project-nomad/storage`.
- `--content-disk`: mount it by UUID with `nofail`. The installer **never** writes a placeholder line into `/etc/fstab`.
- Secrets (`NOMAD_APP_KEY`, `NOMAD_DB_PASSWORD`, `NOMAD_DB_ROOT_PASSWORD`, hex) and `NOMAD_URL` are generated **once** into `/var/lib/pithos/nomad.env` (0600, root) and passed with `--env-file`. The compose file holds no secrets. Pithos never deletes `/opt/project-nomad/mysql` (upstream's installer does, on re-run).
- Install `nomad/compose.yml` to `/opt/project-nomad/compose.yml` (atomic, hash-compared). Then `docker compose -p project-nomad --env-file /var/lib/pithos/nomad.env -f /opt/project-nomad/compose.yml [--profile logs] [--profile diskinfo] pull`, then `up -d --remove-orphans`. The containers already have `restart: unless-stopped`, so there is **no** `nomad.service`. On a box that used upstream's stack, `--remove-orphans` removes `nomad_updater`, `nomad_dozzle` and `nomad_disk_collector`. Their volumes and data are kept.
- **Remote Ollama (scripted):** wait for `nomad_admin` to be healthy (up to 180 s). Then call `GET http://127.0.0.1:8080/api/ollama/remote-status`. Unless it returns `configured` and `connected`, call `POST /api/ollama/configure-remote` with `{"remoteUrl":"http://host.docker.internal:11434"}`. The admin checks `/v1/models`, saves the URL, stops any `nomad_ollama`, and installs `nomad_qdrant`. This runs before anyone can install the AI Assistant, so `nomad_ollama` is never created. If an old `nomad_ollama` exists, the installer removes the container (`docker rm -f`, which keeps its volume) and logs a `CHANGE`. Phase 6 must already allow the Docker subnets to 11434. The step re-checks after phase 6 when it runs for the first time.
- **Runtime containers:** once they exist, `nomad_qdrant` gets `docker update --memory 768m --memory-swap 1536m` and `nomad_kiwix_server` gets `384m`/`768m`, only when the current limit differs. A running `nomad_*` container that isn't in the audit gets a WARN with no limit (Supply Depot apps are the user's choice).
- **Upstream drift:** fetch upstream's `install/management_compose.yaml`. A service missing from both the Pithos copy and the dropped list gets `WARN nomad-upstream-drift <service>`. Deploying the Pithos copy continues.

**Phase 6: Firewall** (ufw; see §2.4)

**Phase 7: Hermes** (skipped with `--no-hermes`)
- As `--user`: if `hermes` is missing, run `curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --non-interactive`. If it's present, run `hermes update`.
- Create the profile if it's missing (`hermes profile create <profile>`). Then set its model through the Hermes CLI (never by hand-writing files). This is Hermes' "custom endpoint" route for local Ollama:

```fish
hermes -p oracle config set model.provider custom
hermes -p oracle config set model.base_url http://127.0.0.1:11434/v1
hermes -p oracle config set model.default qwen3.5:9b
hermes -p oracle config set model.context_length 65536
```

- Verify: a one-shot `hermes -p <profile> chat -q "reply with OK"` returns within the timeout. If it doesn't, print a WARN (not a FAIL) with the log path. Gateways and messaging are out of scope.

**Phase 8: Summary**
- Print what changed, what was skipped, any WARNs, and next steps (the N.O.M.A.D. URL `http://<box LAN IP>:8080`, `pithos check`). Write `pithos.conf`. Exit 0 (or 3 if a reboot is pending).

### 2.3 Dry run

`--dry-run` runs phase 0 and the detect/compare part of every later step. Output is one line per step: `OK`, `CHANGE <what>`, `REBOOT`, or `SKIP <why>`. It writes nothing outside `/tmp`, including no log file under `/var/log`. Exit 0 means nothing would change, 10 means changes are pending, and 2 means preflight failed.

### 2.4 Network exposure and firewall

The firewall stays on. CachyOS ships **ufw** enabled (deny incoming, allow outgoing). Pithos uses ufw and **does not** install firewalld or a second nftables ruleset. `nftables/pithos.nft` is superseded; it is removed by the implementation story.

| Setting | `OLLAMA_HOST` | ufw rules added (comment `pithos`) |
|---|---|---|
| Default (`local`), N.O.M.A.D. off | `127.0.0.1:11434` | none |
| Default (`local`), N.O.M.A.D. on | `0.0.0.0:11434` | allow 11434/tcp only from the Docker subnets: `docker0` and `project-nomad_default`, read from `docker network inspect` (normally inside `172.16.0.0/12`) |
| `--serve-lan` | `0.0.0.0:11434` | the rule above, plus allow 11434/tcp from `--lan-cidr` |

- If ufw is installed but inactive, the installer first adds `allow ssh` when `sshd` is enabled (so you don't lock yourself out), then enables ufw.
- **Docker bypasses ufw** for published ports. N.O.M.A.D. publishes 8080 (UI), 9999 (log viewer, only with `--nomad-logs`) and the runtime apps' ports (Kiwix 8090, Qdrant 6333/6334, plus any Supply Depot app). None of them have authentication. The installer adds a Pithos-managed `DOCKER-USER` block to `/etc/ufw/after.rules` that accepts established traffic and new connections from `--lan-cidr` and Docker bridges, and drops everything else. **[UNVERIFIED]** on CachyOS's iptables-nft backend; hardware validation is a required step for this story.
- Re-runs reconcile the rules: Pithos-tagged rules that aren't in the desired set are deleted, and missing ones are added. Rules not tagged `pithos` are never touched.

### 2.5 Keep-alive decision

`OLLAMA_KEEP_ALIVE=-1` (never unload on a timer), plus the warm-up unit, plus explicit unloads in `pithos toggle`.

- **Why not the 5-minute default:** on a 16 GB shared-memory board, an unloaded model has to reload into whatever memory is left. If the desktop, a browser or N.O.M.A.D. has grown in the meantime, Ollama partially offloads to the CPU and loses 100% GPU. That's the failure the owner hit, and the reason `24h` was set.
- **Why `-1` over `24h`:** `24h` still unloads after a quiet day, so the same reload race comes back the next morning. `-1` keeps the model resident until something deliberately evicts it. Ollama still evicts an idle model when a *different* model needs the memory, so `-1` doesn't block switching models.
- **The cost:** that memory is never given back, even when the box is idle. On a box whose job is inference, that's what we want. `pithos toggle` (and `ollama stop <model>`) are the deliberate ways to release it.
- **Boot order:** `pithos-ollama-warm.service` loads the default model before the display manager starts, so the model gets its memory first.

### 2.6 Debian / Ubuntu: best effort, untested

Only with `--untested-debian`. The phases are the same, with apt, `update-initramfs`, `update-grub`, the governor `.deb` and `trixie-backports` Mesa (see INSTALL.md Appendix A). On Debian the stock `install_nomad.sh` is run unmodified. Every Debian-specific step logs `WARN untested-debian`, and the summary says **UNTESTED PLATFORM**. No acceptance criteria apply on Debian in iteration 1.

---

## 3. `pithos check`

```fish
pithos check [--quiet | --details | --json]
```

Read-only. Each check prints `[PASS]`, `[FAIL]`, `[WARN]` or `[SKIP]`, plus a one-line reason. It reads expected values from `params.env` and `pithos.conf`. Exit codes: 0 if nothing FAILed (WARN and SKIP are allowed), 1 if any check FAILed, 2 on a script error. The summary counts must add up (`N pass, N fail, N warn, N skip`).

| # | id | PASS when | FAIL/WARN |
|---|---|---|---|
| 1 | `os` | `/etc/arch-release` exists. Reports name and kernel. | Non-Arch: WARN `untested-debian` |
| 2 | `gpu` | BC-250 (Cyan Skillfish, gfx1013) found by PCI ID, and `vulkaninfo --summary` shows RADV | FAIL |
| 3 | `cmdline` | all three tokens in `/proc/cmdline` equal `params.env` | FAIL, names the bootloader file to fix |
| 4 | `bootloader` | the durable config (Limine/GRUB/sdboot) holds the same tokens, so they survive kernel updates | FAIL |
| 5 | `gtt` | `mem_info_gtt_total` is within ±1% of 15466 MiB | FAIL |
| 6 | `uma` | `mem_info_vram_total` = 512 MiB | WARN (BIOS) |
| 7 | `swap` | at least 16 GiB of disk-backed swap is active | FAIL |
| 8 | `governor` | `cyan-skillfish-governor-smu` is active and the config min voltage is ≥ 700 mV | FAIL |
| 9 | `groups` | `--user` and `ollama` are in `render` and `video` (`id -nG`) | FAIL |
| 10 | `ollama-service` | active; drop-in present with hash matching the template | FAIL |
| 11 | `ollama-vulkan` | `library=Vulkan` in this boot's journal | FAIL |
| 12 | `ollama-gpu` | `/api/ps` shows the default model with `size_vram == size` | FAIL (WARN if the model isn't loaded) |
| 13 | `models` | every configured model shows in `ollama list` | FAIL |
| 14 | `firewall` | ufw active, default deny incoming, Pithos rules match config; 11434 not reachable from outside the allowed ranges | FAIL |
| 15 | `nomad` | `nomad_admin`, `nomad_mysql`, `nomad_redis` running, `:8080` answers locally, and no `nomad_updater` (nor `nomad_dozzle`/`nomad_disk_collector` unless their flag is set) | FAIL (SKIP if `--no-nomad`) |
| 16 | `nomad-ollama` | `remote-status` is configured and connected, and no `nomad_ollama` container exists | FAIL |
| 17 | `hermes` | profile exists, `model.default` and `model.base_url` match config | FAIL (SKIP if `--no-hermes`) |
| 18 | `reboot` | `reboot_required` is false | WARN |
| 19 | `mem-budget` | every audited `nomad_*` container has the `mem_limit` from REQ-NOM; in GUI mode `MemAvailable` ≥ 1 GiB with the default model loaded | WARN; also WARN per unlimited `nomad_*` container |

Example output on the reference box: GPU `AMD BC-250 (RADV GFX1013)`. Example output must never show a different GPU or a made-up version number.

---

## 4. `pithos toggle`

```fish
sudo pithos toggle                # flip between gui and headless
sudo pithos toggle headless       # stop the desktop, free maximum memory
sudo pithos toggle gui            # start the desktop
pithos toggle status              # print the current mode, loaded models, free memory
sudo pithos toggle headless --persist   # also make it the boot default
sudo pithos toggle headless --keep-nomad   # with a server model: don't stop N.O.M.A.D. (WARN, may not fit)
```

- **headless**: unload chat models (`keep_alive: 0`), `systemctl isolate multi-user.target`, then warm `PITHOS_SERVER_MODEL` if set (otherwise `PITHOS_MODEL`). **With a server model**, also stop the N.O.M.A.D. stack (`docker compose stop` plus the runtime `nomad_*` containers) and unload `nomic-embed-text` first. The 35B doesn't fit next to them (memory budget in REQ-NOM). `--keep-nomad` overrides this with a WARN. If a server model is set and Hermes is configured, the Hermes profile's `model.default` switches to it. The previous value is saved in state.
- **gui**: unload the server model, restore the Hermes default, warm `PITHOS_MODEL` (before the desktop takes memory), `systemctl isolate graphical.target`, then start the N.O.M.A.D. containers again if toggle stopped them.
- `--persist` also runs `systemctl set-default` for that target.
- The server model (for example the 35B-A3B UD-IQ2_M) **is never loaded in GUI mode**. `pithos toggle gui` unloads it first.
- Works with any bootloader. It needs no GRUB or Limine entries.
- Exit 0 on success, 1 on failure, 4 if the lock is held.

---

## 5. `pithos uninstall`

```fish
sudo pithos uninstall [--dry-run] [--purge-models] [--purge-nomad] [--purge-hermes]
```

Removes everything in the manifest: the drop-in, the warm-up unit, Pithos ufw rules and the `DOCKER-USER` block, `/usr/local/share/pithos`, and `/etc/pithos`. Restores the backed-up bootloader, fstab and modprobe files, or, if those were edited since, removes just the Pithos tokens. Packages stay installed. Models, N.O.M.A.D. data and the Hermes profile are removed only with the matching `--purge-*` flag. Running it twice reports `0 changed` the second time. Exit codes are the same as for install.

---

## 6. `pithos mode` (M2, design only, not iteration 1)

Desktop/server/cluster boot modes. Iteration 1 only needs `pithos toggle`. When M2 is built:
- It must support **Limine** (preferred) and GRUB. `grub-reboot` alone isn't enough. A one-shot boot on Limine needs its own mechanism, which is an open design question for M2.
- Boot entries take their kernel params from `params.env`. (`scripts/grub-pithos-generator.sh` currently hard-codes `ttm.pages_limit=4194304`. That's a known bug; fix it in M2.)
- `pithos-ollama-big.service` is **dropped**. A second Ollama on port 11434 clashes with `ollama.service`. Model switching happens through `pithos toggle` and the warm-up unit.

---

## 7. Troubleshooting notes

- **Vulkan slowdown after an `ollama` update.** llama.cpp [issue 33369](https://github.com/ggml-org/llama.cpp/issues/33369) (reported on a BC-250): builds from b12818 on push weights to the CPU, and prompt processing gets about 5× slower. If `pithos check ollama-gpu` fails, or speed drops after an update, roll back the package from the pacman cache until the issue is fixed:
  ```fish
  ls /var/cache/pacman/pkg/ | string match '*ollama*'
  sudo pacman -U /var/cache/pacman/pkg/ollama-<older>.pkg.tar.zst /var/cache/pacman/pkg/ollama-vulkan-<older>.pkg.tar.zst
  ```
  This is a troubleshooting step, not a pin. The next `pithos update` upgrades again.
- **Model not 100% GPU after a reload:** `sudo systemctl restart pithos-ollama-warm` (or `sudo pithos toggle headless`) to reload it while memory is free.
- **Kernel params missing after a kernel update on Limine:** a second `KERNEL_CMDLINE[...]` line overrode the default. `pithos check bootloader` names the line. Re-run `sudo pithos install`.

---

## 8. Changes from 0.1.0

| 0.1.0 | 0.2.0 | Why |
|---|---|---|
| `amdgpu.gttsize=14`, check expects ~14 GiB | `15466` from `params.env`; check expects 15466 MiB ±1% | Value is in MiB; tested set is in BC250-GPU-MEMORY.md |
| systemd-boot + GRUB only | Limine (preferred), GRUB, systemd-boot best effort | Owner preference; second board runs Limine |
| `curl \| sh` Ollama to `/usr/local/bin`, unit written only if absent | `pacman -S ollama-vulkan`, drop-in rewritten on hash drift | install.sh's own unit meant Pithos settings were never applied |
| `qwen3.6:9b` default | `qwen3.5:9b` default, configurable | `qwen3.6:9b` doesn't exist |
| `KEEP_ALIVE=24h`, no MAX_LOADED_MODELS | `-1`, `MAX_LOADED_MODELS=2`, warm-up unit | §2.5 |
| `OLLAMA_HOST=0.0.0.0` always, firewall out of scope | localhost by default; ufw rules only for Docker or `--serve-lan` | Keep the firewall on |
| Stock `install_nomad.sh` on CachyOS | Pithos-maintained copy of upstream's compose (`nomad/`, documented diff); stock installer only on Debian | Upstream installer is Debian-only and asks questions; load only what's needed |
| All six upstream services, MySQL defaults, no limits | admin, mysql (tuned), redis; updater dropped; dozzle and disk-collector optional; `mem_limit` everywhere | 16 GB memory budget; one update path; fewer Docker-socket mounts |
| Remote-Ollama URL typed in the UI (LAN IP) | Scripted via N.O.M.A.D.'s API with `host.docker.internal:11434` | Unattended; `nomad_ollama` never created; survives DHCP |
| `nomad.service` as `User=ollama` | none; Docker restart policy | The ollama user can't drive Docker; upstream already sets restart |
| fstab `UUID=___` placeholder | `--content-disk` or WARN | A placeholder can break boot |
| Hermes `config.json` at a hard-coded home path | Hermes installed, then configured with `hermes config set` as `$SUDO_USER` | Hermes uses `config.yaml`; OPSEC |
| Hermes on :8080 in server mode | Hermes never binds 8080 | Clashes with N.O.M.A.D. |
| `pithos-gui` script, `pithos-ollama-big.service` | `pithos toggle`; big service dropped | Port clash; one entry point |
| Dry run exits 1 | 0 / 10 | 1 means failure everywhere else |
| `--force` skips validation | `--force` only re-applies files | Preflight always runs |
| No state, log, lock, rollback or uninstall | §2.1, §5 | Idempotency has to be testable |
| Swap check needs `/swapfile` | any disk-backed swap ≥ 16 GiB; btrfs-aware | INSTALL creates a swap partition; CachyOS defaults to btrfs |
| Example output: RX 6700 XT, wrong totals | BC-250, sums must add up | Accuracy |
