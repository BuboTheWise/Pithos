# Pithos CLI Specification (installer iteration 1)

This is the command interface for the `pithos` tool. The numbered requirements, acceptance criteria, scope, and build order are in [INSTALLER-REQUIREMENTS.md](INSTALLER-REQUIREMENTS.md). Where the two disagree, **INSTALLER-REQUIREMENTS.md wins** and this file gets fixed.

Spec version **0.3.0** (2027-01-01). It replaces 0.2.0. Tables of what changed and why are at the end (0.1.0 → 0.2.0 and 0.2.0 → 0.3.0).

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
| `pithos tui` | M3 | Textual TUI on the MitOS standard: drive phases, toggles and checks from one screen (see §8) |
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
| `--model <tag>` | `PITHOS_MODEL` | `qwen3.5:9b` | Default chat model, used by Ollama warm-up and as Hermes' default. Any Ollama tag or `hf.co/<repo>:<QUANT>`. MODELS.md's tested list has exactly two models; a tag not on that list gets a `WARN untested-model` line but still installs. |
| `--server-model <tag>` | `PITHOS_SERVER_MODEL` | empty | Extra model **for headless mode only**, such as `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`. It is pulled, but only `pithos toggle headless` ever loads it. |
| `--no-model` | `PITHOS_PULL_MODELS=no` | pull | Skip all model pulls. |
| `--serve-lan` | `PITHOS_SERVE=lan` | `local` | Let LAN clients reach Ollama on 11434. The default, `local`, means this box only (see §2.4). |
| `--lan-cidr <cidr>` | `PITHOS_LAN_CIDR` | auto | LAN range for `--serve-lan` and for N.O.M.A.D. Defaults to the subnet of the default-route interface. |
| `--no-nomad` | `PITHOS_NOMAD=no` | install | Skip Project N.O.M.A.D. |
| `--nomad-logs` | `PITHOS_NOMAD_LOGS=yes` | off | Also run N.O.M.A.D.'s Dozzle log viewer (compose profile `logs`, port 9999, no authentication). |
| `--nomad-diskinfo` | `PITHOS_NOMAD_DISKINFO=yes` | off | Also run N.O.M.A.D.'s disk-collector (compose profile `diskinfo`, which mounts the host root read-only) for the Settings disk panel. |
| `--nomad-hold` / `--no-nomad-hold` | `PITHOS_NOMAD_HOLD` | off | Freeze N.O.M.A.D. images: no pull, no recreate, no app updates (NUP-8). Use it after a rollback. |
| `--no-nomad-app-updates` | `PITHOS_NOMAD_APP_UPDATES=no` | update | Don't update the apps the admin created (qdrant, kiwix, …) through its API (NUP-6). |
| `--content-disk <path>` | `PITHOS_CONTENT_DISK` | none | Block device or `/dev/disk/by-uuid/...` whose **existing** filesystem is mounted at `/opt/project-nomad/storage`. The installer never formats, partitions, or wipes it. Without the flag, N.O.M.A.D. uses the root disk and prints a WARN. |
| `--data-dir <path>` | `PITHOS_DATA_DIR` | none | Opt-in directory for Ollama models and N.O.M.A.D. content, for an extra data drive such as the optional internal 3.5-inch HDD in [nyacom's case](../third_party/nyacom-bc250-case/) (often already mounted at `/data` via fstab). Sets `OLLAMA_MODELS` to `<path>/ollama` and N.O.M.A.D. storage to `<path>/nomad`. The installer does not format or partition any drive. Without it, both stay on the OS disk. |
| `--no-hermes` | `PITHOS_HERMES=no` | install | Skip installing and configuring Hermes. |
| `--hermes-profile <name>` | `PITHOS_HERMES_PROFILE` | `oracle` | Hermes profile that gets created and configured. (Not `pithos`: Hermes turns every profile name into a shell command, which would shadow this CLI.) |
| `--user <name>` | `PITHOS_USER` | `$SUDO_USER` | Desktop/Hermes user. The installer stops with an error if neither is set. |
| `--gui` / `--headless` | `PITHOS_BOOT=gui\|headless` | keep current | Default boot target (`graphical.target` or `multi-user.target`). |
| `--no-system-upgrade` | `PITHOS_SYSTEM_UPGRADE=no` | upgrade | Skip `pacman -Syu`. Package installs can then fail on a stale database. |
| `--no-governor` | `PITHOS_GOVERNOR=no` | install | Skip the BC-250 GPU governor (§2.7). The GPU then stays at 1500 MHz. |
| `--enable-aur` | `PITHOS_AUR=yes` | off | Enable AUR access (REQ-AUR) and the AUR-only pieces it carries (GPU governor, `--with-sensors`). AUR is a community feature and **opt-in: a default install never touches the AUR** — those phases SKIP cleanly and the install proceeds. |
| `--no-acpi-fix` | `PITHOS_ACPI_FIX=no` | install | Skip the BC-250 CPU C/P-state ACPI tables (GOV-7, §2.7). By default they're added to the initramfs, which needs one reboot. |
| `--aur-build-user <name>` | `PITHOS_AUR_BUILD_USER` | `pithos` | Unprivileged user that runs `makepkg` (REQ-AUR). Never root. |
| `--aur-helper <paru\|yay\|none>` | `PITHOS_AUR_HELPER` | auto | Which helper to make sure exists for the user. `none` skips it; Pithos's own builds don't need it. |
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
- `pacman -Syu --needed --noconfirm` plus base packages: `vulkan-radeon`, `vulkan-tools`, `ufw`, `docker`, `docker-compose`, `jq`, `curl`, `git`, and `base-devel`.
- **AUR access** (REQ-AUR) — **opt-in, off by default**: a stock `pithos install` never touches the AUR; `--enable-aur` (or `PITHOS_AUR=yes`) enables the phases below. When off, the B7 helper setup, `aur_install`, and the `check aur` slice all report SKIP instead of FAIL. When enabled: CachyOS no longer preinstalls an AUR helper (installer 26.06). Detect `paru`/`yay`. If neither is there, `pacman -S --needed --noconfirm paru` from the `cachyos` repo; on plain Arch, bootstrap `paru-bin` from the AUR. No dedicated user is created: AUR builds run as the logged-in user who invoked the installer (`$SUDO_USER`; overridable with `PITHOS_AUR_BUILD_USER`, e.g. for the offline OS builder's chosen account); root is always refused. Pithos's own AUR packages are installed with `aur_install <pkg>`:
  1. clone or pull the AUR repo as the build user;
  2. root installs the repo deps from `.SRCINFO` (`--asdeps`), and an AUR-only dependency is a FAIL;
  3. the build user runs `makepkg --cleanbuild --noconfirm --nodeps`, which verifies checksums. Pithos never passes `--skipchecksums`, `--skipinteg` or `--skippgpcheck`, and refuses `SKIP` sums on non-VCS sources;
  4. root runs `pacman -U --needed --noconfirm` on the result.
  - A rebuild happens only when the AUR version (or, for `-git` packages, the upstream commit) is newer. `pithos update` is the update path.
  - Helpers aren't used for Pithos's builds, because `paru`/`yay` call `sudo` themselves and would prompt.
- Kernel parameters (dot form, the only form that goes on the kernel command line): `ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466`. These live in **one** file, `/etc/params.env` (shipped from the repo's `etc/params.env`, uppercase keys such as `TTM_PAGES_LIMIT=3959290`), which the installer, `pithos check` and the (M2) boot-entry generator all read.
  - **Limine (happy path, the supported default):** the durable source of the kernel command line is `/etc/default/limine`. Pithos appends the three tokens to the default entry — `KERNEL_CMDLINE[default]+="ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466"` — checking first, so an existing token is replaced in place and never duplicated — and then rebuilds with `limine-mkinitcpio`. A per-kernel `KERNEL_CMDLINE["..."]` override line shadows the default, so when one is present it carries the same tokens; `pithos check bootloader` names any that don't. `/boot/limine/cmdline.txt` is generated from `/etc/default/limine`; it is never edited directly.
  - **GRUB (secondary):** edit `GRUB_CMDLINE_LINUX_DEFAULT` in `/etc/default/grub`, then run `grub-mkconfig -o /boot/grub/grub.cfg`.
  - **systemd-boot (secondary, best effort):** edit `LINUX_OPTIONS` in `/etc/sdboot-manage.conf`, then run `sdboot-manage gen`.
  - Edits are token-aware. An existing `ttm.pages_limit=`, `ttm.page_pool_size=` or `amdgpu.gttsize=` token is **replaced**, never duplicated. Every other token (root, `rd.luks.*`, resume, `quiet`, ...) stays byte-for-byte.
- `/etc/modprobe.d/ttm.conf` and `/etc/tmpfiles.d/pithos-ttm.conf` get the same values (shipped from the repo's `etc/modprobe.d/ttm.conf` and `etc/tmpfiles.d/pithos-ttm.conf`).
- Swap: if there is at least 16 GiB of **disk-backed** swap (partition or file), do nothing. Otherwise create a 16 GiB swapfile. On btrfs (the CachyOS default) use `btrfs filesystem mkswapfile` in a `/swap` subvolume; otherwise `fallocate`. CachyOS's zram stays as it is.
- Groups: `--user` and `ollama` are added to `render` and `video`.
- **Reboot boundary:** if the live `/proc/cmdline` lacks the params, or the running kernel's modules directory is gone after the upgrade, set `reboot_required`, finish phases 2-5 (they don't depend on the new params), skip the GPU-dependent verify steps in phase 3, and exit **3**.

**Phase 2: GPU governor and BC-250 power** (REQ-GOV; background in §2.7)
- With AUR enabled (`--enable-aur`) and not `--no-governor`: `aur_install cyan-skillfish-governor-smu` (phase 1, REQ-AUR). Without `--enable-aur` the governor phase SKIPs (the GPU stays at 1500 MHz; the SMU governor remains available via `--enable-aur` or a manual AUR install). The package installs the shipped `default-config.toml` as its config and keeps your edits (`backup=`). Fallback: download the release tarball and verify it against its `.sha256` asset. Don't run the repo's `scripts/install.sh` unattended: it installs the repo's `config.toml`, which has `set-method = "kernel"`.
- Stop and disable any other governor unit (`oberon-governor`, `cyan-skillfish-governor`, `cyan-skillfish-governor-tt`) with a WARN. The SMU unit already declares `Conflicts=` with them.
- Config `/etc/cyan-skillfish-governor-smu/config.toml`: if it's missing, install the release's `default-config.toml` (SMU method, `frequency-range` 1000-1850 MHz, throttle 85 °C / recover 75 °C, shipped `[[safe-points]]`). Pithos **never** rewrites an existing config, with one exception: any `[[safe-points]]` voltage below **700 mV** is raised to 700 mV, with a backup and a WARN.
- `systemctl enable --now`. Restart only if the config hash changed (the governor reads its config only at start).
- **ACPI fix, default on** (GOV-7; `--no-acpi-fix` skips it): SKIP if `/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver` already exists (the BIOS already provides the tables). Otherwise:
  - fetch the latest [e-tho/bc250-acpi-fix](https://github.com/e-tho/bc250-acpi-fix/releases) release tables into `/etc/initcpio/acpi_override/` and remove any other `SSDT-*.aml` there;
  - add `acpi_override` after `microcode` in `HOOKS=` in `/etc/mkinitcpio.conf` (token-aware edit, backed up);
  - rebuild with `limine-mkinitcpio` (Limine) or `mkinitcpio -P` (GRUB);
  - record the tables' sha256 in state;
  - set `reboot_required` (exit **3**).
  - The CPU governor stays at the kernel default (`schedutil`).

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
- With `--data-dir <path>`, the Ollama drop-in sets `OLLAMA_MODELS=<path>/ollama` (the directory is created, mode `0755`, owned by `ollama`). Without the flag, models stay in Ollama's default directory on the OS disk.
- A model that is no longer configured is **not** deleted. Use `ollama rm` or `pithos uninstall --purge-models`.

**Phase 5: Project N.O.M.A.D.** (skipped with `--no-nomad`; requirements NOM-1 to NOM-11)
- Upstream `install_nomad.sh` exits on anything that isn't Debian and asks questions, so it isn't run on CachyOS. Pithos ships its own copy of upstream's compose file, [`nomad/compose.yml`](../nomad/compose.yml). The unmodified upstream copy sits beside it, and [`nomad/README.md`](../nomad/README.md) has the service audit and every change. N.O.M.A.D.'s code isn't forked; only the compose file is maintained.
- What runs: `admin`, `mysql` (tuned for low memory), `redis`. `updater` is removed (`pithos update` is the only update path). `dozzle` and `disk-collector` sit behind the compose profiles `logs` and `diskinfo` and are off unless `--nomad-logs` or `--nomad-diskinfo` is given. Every service has a `mem_limit`.
- Docker comes from pacman (`docker`, `docker-compose`). `docker.service` gets the drop-in `RequiresMountsFor=/opt/project-nomad/storage`.
- `--content-disk`: mount an existing filesystem by UUID with `nofail`. The installer **never** writes a placeholder line into `/etc/fstab`, and it never formats, partitions, or wipes a drive.
- `--data-dir <path>`: opt-in. The path must already be mounted and writable (for example `/data` from the operator's own fstab, on the optional 3.5-inch HDD in [nyacom's case](../third_party/nyacom-bc250-case/)). N.O.M.A.D. storage is `<path>/nomad`, which is what `/opt/project-nomad/storage` points at. The installer creates that directory and does not touch the partition table. If an extra non-OS disk or mount is detected and the flag is omitted, it logs `WARN data-drive-unused` and leaves models and content on the OS disk.
- Secrets (`NOMAD_APP_KEY`, `NOMAD_DB_PASSWORD`, `NOMAD_DB_ROOT_PASSWORD`, hex) and `NOMAD_URL` are generated **once** into `/var/lib/pithos/nomad.env` (0600, root) and passed with `--env-file`. The compose file holds no secrets. Pithos never deletes `/opt/project-nomad/mysql` (upstream's installer does, on re-run).
- Install `nomad/compose.yml` to `/opt/project-nomad/compose.yml` (atomic, hash-compared). Then `docker compose -p project-nomad --env-file /var/lib/pithos/nomad.env -f /opt/project-nomad/compose.yml [--profile logs] [--profile diskinfo] pull`, then `up -d --remove-orphans`. The containers already have `restart: unless-stopped`, so there is **no** `nomad.service`. On a box that used upstream's stack, `--remove-orphans` removes `nomad_updater`, `nomad_dozzle` and `nomad_disk_collector`. Their volumes and data are kept.
- **Management UI (never scripted):** the admin web UI (`nomad_admin`, `:8080`) is deployed, but its first-run setup — admin account, content selection, app installation — is user-configured at runtime in the browser. No `pithos` step drives that setup, and no check fails for an unconfigured UI: check #15 (`nomad`) verifies deployment only (services running, `:8080` answering locally), and check #16 (`nomad-ollama`) verifies the scripted remote-Ollama connection.
- **Data migration (never scripted):** the installer creates the N.O.M.A.D. storage directory and points at it (`--data-dir`, NOM-10), keeps it across re-runs (NOM-2), and never formats, partitions, or wipes a drive (NOM-4) — but moving an *existing* install's data (its content library and/or MySQL database, e.g. onto a new data drive or between boxes) is user-configured at runtime: dump/backup first (the NUP-2 `mysqldump` is the reference command), copy the storage directory and database to the target, then re-point the new install at them. No `pithos` step copies or migrates existing N.O.M.A.D. data, and no check fails for un-migrated data: the `nomad` check verifies deployment only (services running, `:8080` answering), and the update path's dump gate (NUP-2) protects schema migrations, not a one-time data move.
- **Runtime containers (never scripted):** the base deploy is exactly `nomad_admin`, `nomad_mysql`, `nomad_redis` (NOM-1). Which app containers exist — `nomad_qdrant` (the AI Assistant's vector store), `nomad_kiwix_server` (offline content), or any Supply Depot app — is user-configured at runtime in the admin UI, created by the admin when the app is installed. No `pithos` step creates them on its own: the scripted remote-Ollama setup (NOM-5) makes the admin install Qdrant as a side effect, the memory limits (NOM-6) and the app updates (NUP-6) apply to containers that already exist, and no check fails for their absence — the `nomad` check verifies deployment only (services running, `:8080` answering), and `nomad-ollama` verifies the scripted remote-Ollama connection.
- **Updater (never scripted):** N.O.M.A.D.'s own updater (upstream's `updater` sidecar) is not run — the Pithos compose runs exactly `nomad_admin`, `nomad_mysql`, `nomad_redis` (NOM-1), and on a box that used the upstream stack `up -d --remove-orphans` removes `nomad_updater`, keeping its volume. Whether N.O.M.A.D. is updated — and rolled back — is user-configured at runtime: `pithos update` (REQ-NUP) is the only update path, runs on every install/update unless `--nomad-hold` is set (NUP-8), app updates follow `--no-nomad-app-updates` (NUP-6), and rollback is manual from the retained generation (NUP-7). No `pithos` step deploys or drives the upstream updater, and no check fails for its absence — the `nomad` check verifies deployment only (services running, `:8080` answering).
- **Remote Ollama (scripted):** wait for `nomad_admin` to be healthy (up to 180 s). Then call `GET http://127.0.0.1:8080/api/ollama/remote-status`. Unless it returns `configured` and `connected`, call `POST /api/ollama/configure-remote` with `{"remoteUrl":"http://host.docker.internal:11434"}`. The admin checks `/v1/models`, saves the URL, stops any `nomad_ollama`, and installs `nomad_qdrant`. This runs before anyone can install the AI Assistant, so `nomad_ollama` is never created. If an old `nomad_ollama` exists, the installer removes the container (`docker rm -f`, which keeps its volume) and logs a `CHANGE`. Phase 6 must already allow the Docker subnets to 11434. The step re-checks after phase 6 when it runs for the first time.
- **Runtime containers:** once they exist, `nomad_qdrant` gets `docker update --memory 768m --memory-swap 1536m` and `nomad_kiwix_server` gets `384m`/`768m`, only when the current limit differs. A running `nomad_*` container that isn't in the audit gets a WARN with no limit (Supply Depot apps are the user's choice).
- **Updates (every run; REQ-NUP):** N.O.M.A.D.'s updater is gone, so this is the only update path. Skipped with `--nomad-hold`, except steps 1 and 7.
  1. **Upstream resync report.** Fetch upstream's `install/management_compose.yaml` and compare it with `nomad/upstream/management_compose.yaml`. If they differ: `WARN nomad-upstream-changed`, the diff goes to `/var/log/pithos/nomad-upstream-<ts>.diff`, and the summary lists added or removed services, image and tag changes (a MySQL major change is called out) and new env keys. The Pithos copy is still what gets deployed; it is never overwritten automatically.
  2. **Pull.** Save each service's running image ID, then `docker compose … pull`.
  3. **Dump gate.** If the `admin` or `mysql` image changed, run `mysqldump --single-transaction --routines --triggers --add-drop-database --all-databases` in `nomad_mysql`, with the password through `docker exec -e MYSQL_PWD`. The output goes to `/var/lib/pithos/backup/nomad/<ts>.sql.zst` (0600) plus `images-<ts>.json` (old image IDs), and the last 5 are kept. If the dump fails: FAIL, nothing is recreated, and the old containers keep running.
  4. **Recreate.** `up -d --remove-orphans`. Only services whose image or config changed are recreated. A new admin image runs its schema migrations on start.
  5. **Health.** Wait up to 180 s for `nomad_admin` healthy, then re-check remote Ollama. On failure: FAIL, with the dump path and the §7 rollback note.
  6. **Admin-created apps.** For each installed app, `GET /api/system/services/<name>/available-versions` (same major only). If something newer exists, snapshot Qdrant's collections first (when the app is Qdrant), then `POST /api/system/services/update`. Afterwards, re-apply the `docker update --memory` limits. `--no-nomad-app-updates` skips this step.
  7. **Retention.** After a healthy update, delete the images that the *previous* update replaced, so exactly one rollback generation stays. Never `docker system prune`.

**Phase 6: Firewall** (ufw; see §2.4)

**Phase 7: Hermes** (skipped with `--no-hermes`)
- As `--user`: if `hermes` is missing, run `curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash -s -- --non-interactive`. If it's present, run `hermes update`.
- The Hermes profile name is `oracle` (override with `--hermes-profile`). That name is the product profile, not a machine hostname. Create it if it's missing (`hermes profile create oracle`). Then set its model through the Hermes CLI (never by hand-writing files). This is Hermes' "custom endpoint" route for local Ollama:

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

### 2.7 BC-250 power stack (governor, ACPI fix)

Sources were checked on 2026-11-30. Numbers are community measurements on other boards, not on Pithos hardware; GOV-6 measures ours.

| Piece | What it does | Pithos default | Source |
|---|---|---|---|
| **`cyan-skillfish-governor-smu`** (filippor; Rust, MIT; AUR 0.4.15, 2026-11-04) | Sets GPU clock and voltage through SMU firmware calls, so it needs no kernel patch. It follows GPU load and has thermal throttling. Shipped defaults: 1000-1850 MHz, 85 °C throttle / 75 °C recover, a 500-2000 MHz voltage curve from 700 to 960 mV. Its unit has `Conflicts=` with the older governors. | **On when AUR is enabled** (`--enable-aur`; `--no-governor` skips it) — off in a default install (GOV-1 to GOV-4) | [repo (smu branch)](https://github.com/filippor/cyan-skillfish-governor), [AUR](https://aur.archlinux.org/packages/cyan-skillfish-governor-smu), [BC-250 docs: governor](https://elektricm.github.io/amd-bc250-docs/system/governor/) |
| `oberon-governor` (original two-state, C++) and `cyan-skillfish-governor-tt` | Older governors. Oberon needs the extended-frequency kernel patch to reach the top clocks, and so does `-tt`. | Disabled if found | [filippor/oberon-governor](https://github.com/filippor/oberon-governor), [BC-250 docs: governor](https://elektricm.github.io/amd-bc250-docs/system/governor/) |
| **ACPI fix** (`SSDT-CPU`, `SSDT-PST`, `SSDT-STUBS`; MIT; release v1.1.1, 2026-10-05) | The stock firmware's CPU idle table never loads, and it publishes no P-states. These tables give the CPU C-states and 8 frequency steps from 800 MHz to 3.2 GHz (it boosts to about 3.5 GHz), and clear the boot-time ACPI errors. On CachyOS they go in through the mkinitcpio `acpi_override` hook, the same way on Limine and GRUB. The older `bc250-collective` repo is archived and points here. | **On** by default, `--no-acpi-fix` (GOV-7) | [e-tho/bc250-acpi-fix](https://github.com/e-tho/bc250-acpi-fix) |
| CPU frequency governor | With the ACPI fix: `acpi-cpufreq` with the kernel default (`schedutil`). Without it there is no cpufreq at all. | Kernel default (GOV-8) | [e-tho/bc250-acpi-fix](https://github.com/e-tho/bc250-acpi-fix), [mendesrr/bc250-acpi-fix-updated-8c](https://github.com/mendesrr/bc250-acpi-fix-updated-8c) |
| `power_dpm_force_performance_level`, `pp_od_clk_voltage` | Manual GPU sysfs controls. The governor drives the clocks (SMU method), and manual writes would fight it. | Never touched (GOV-9) | [BC-250 docs: governor](https://elektricm.github.io/amd-bc250-docs/system/governor/) |
| Undervolting or overclocking (custom `[[safe-points]]`, above 2000 MHz) | Board-specific. Undervolting at the top of the curve can cause silent output corruption (a model that runs but is subtly wrong) rather than a crash. | **Never automated**; you edit the config by hand, and Pithos keeps your edit | [wdonega/bc250-llm-setup §7](https://github.com/wdonega/bc250-llm-setup), [BC-250 docs: governor](https://elektricm.github.io/amd-bc250-docs/system/governor/) |
| `linux-cachyos-bc250` repo (patched kernel and Mesa, `bc250-fixes`) | Third-party pacman repo configured with `SigLevel = Optional TrustAll`. It replaces the kernel and Mesa. | **Not used**: trust (unsigned packages) and D1 forward compatibility | [MastaG/linux-cachyos-bc250](https://github.com/MastaG/linux-cachyos-bc250) |

**What it buys for LLMs.** Without a governor the GPU sits at a fixed 1500 MHz. Prompt processing is compute-bound, so it scales with clock: on a 40-CU board, Qwen3.5-9B pp512 went from 372 tok/s at 1500 MHz to 466 at 2000 MHz (+25%), but at 181 W and **96 °C** ([bc-250.com wiki, AI inference](https://bc-250.com/wiki?article=linux%2F12-ai-inference)). Generation is mostly memory-bandwidth-bound and is capped by heat. The closest match to Pithos is a 40-CU board in [nyacom's case](../third_party/nyacom-bc250-case/) with an **ARCTIC P12 Pro** running `qwen3:14b`: it hit 85 °C after 90 s, the governor held 85 °C by stepping from 1850 to 1490 MHz, and generation went from 35.2 to 33.0 tok/s, about 6% lower. On an open bench with continuous load it lost about 15% ([rowie.at, AI box](https://rowie.at/en/ki-box/)). A well-cooled 24-CU board settles around 1700 MHz under sustained load whatever `max` says ([wdonega/bc250-llm-setup](https://github.com/wdonega/bc250-llm-setup)). One llama.cpp fork credits the governor with about 30% of its generation gain ([TechMakesArt/llama.cpp-bc250](https://github.com/TechMakesArt/llama.cpp-bc250)); that's a single source and conflicts with the thermal data above. **Expect on Pithos (stock 24 CU, [nyacom's case](../third_party/nyacom-bc250-case/), one P12 Pro, so less heat than the 40-CU reports):** faster prompt processing while the chip is cool, decode within a few percent of today's, 20-30 W less at idle with the GPU at 1000 MHz ([BC-250 docs](https://elektricm.github.io/amd-bc250-docs/system/governor/)), and less heat at idle. That matters most on an always-on box with keep-alive `-1`. GOV-6 measures the real numbers.

**Thermal risk.** The GPU should stay under about 90 °C edge under sustained load. 95 °C and up means throttling, and the fix is cooling, not voltage ([BC-250 docs](https://elektricm.github.io/amd-bc250-docs/system/governor/)). The shipped 85/75 °C throttle keeps margin, which is why Pithos keeps it. The community "sweet spot" for sustained load is 1500 MHz at 900 mV ([bc-250.com wiki](https://bc-250.com/wiki?article=linux%2F12-ai-inference)). Lowering `max` to 1500 is the documented fallback if GOV-6 fails in [nyacom's case](../third_party/nyacom-bc250-case/). Known issue: a GPU crash while the governor is running can leave a black screen that needs a hard reboot.


### 2.8 Ecosystem repo sync (`etc/pithos/repos.conf`)

**Status:** Deferred and additive, post-M1 (backlog item 56). Iteration 1 phases 0-8 are unchanged. `pithos install` and `pithos update` use **one shared manifest** of the core public Pithos ecosystem repos, so an online install/update and the M5 offline USB image ([OFFLINE-USB-IMAGE-SPEC.md](specs/OFFLINE-USB-IMAGE-SPEC.md) §2.2, §6.1) install and keep the same set of repos.

**Manifest location.** The repo ships `etc/pithos/repos.conf`, installed to `/etc/pithos/repos.conf`. On a `client` profile install ([PEER-DISCOVERY-SPEC.md](specs/PEER-DISCOVERY-SPEC.md) §8) the manifest lives under `~/.config/pithos/` instead (placeholder path under `/home/<user>`), with no system-wide files. Format: one repo per line, `KEY=value` fields, read by a parser and never `source`d. It holds **no secrets**.

**Default public bundle:**

| Order | Repo | Required | Role | Depends on |
|---|---|---|---|---|
| 10 | `BuboTheWise/Pithos` | yes (core) | Core installer, CLI, hardware configs and Pithos skill | — |
| 20 | [`MemPalace/mempalace`](https://github.com/MemPalace/mempalace) (upstream, not a fork) | **yes** | Memory store and MCP server that MemChorus builds on | — |
| 30 | `BuboTheWise/MemChorus` | **yes** | Modular memory orchestration for Hermes; installed and kept up to date | `mempalace` |
| 40 | `BuboTheWise/Aedifico` | no | Edification skill and autonomous dev-team rules | — |
| 50 | `BuboTheWise/Polygraph` | no | Local LLM verification battery | — |
| 60 | `BuboTheWise/Pinax` | no | Local-first physical Hermes companion specs and firmware | — |
| 70 | [`BuboTheWise/Kryptos`](https://github.com/BuboTheWise/Kryptos) | no | Canonical model-lifecycle tool: Hugging Face search/pull, GGUF archive with `SHA256SUMS`, Ollama `Modelfile` generation and import (`kryptos install-gguf`), plus abliteration, quantization and verification | — |
| 75 | [`BuboTheWise/Melos`](https://github.com/BuboTheWise/Melos) | offline image: pre-bundled | Local-first AI music production companion | — |
| 80 | [`BuboTheWise/Opsis`](https://github.com/BuboTheWise/Opsis) | online: no (opt-in); offline image: pre-bundled | Local AI video production companion: storyboard, Ollama VRAM handoff, Wan 2.2 render (WanGP; Vulkan planned on BC-250), shot QA and `ffmpeg` assembly | — |

**Kryptos (model lifecycle).** `BuboTheWise/Kryptos` is the canonical model-lifecycle dependency of Pithos. On Pithos / BC-250 nodes it is installed as the **base install only** (`pip install .`: `pyyaml` + `huggingface_hub`; zero PyTorch, CUDA, ROCm or `transformers`), which provides `kryptos search`, `kryptos pull` and `kryptos install-gguf`. The ML extra (`pip install '.[ml]'`, adding PyTorch and `transformers`) is optional and only for GPU forging workstations that abliterate, quantize or verify models; it is never installed by a default Pithos node install. `kryptos install-gguf` follows the [model-install](specs/model-install.md) conventions (`hf.co/<org>/<repo>:<quant>` refs, split GGUF sets, `~/models/archive/<org>/<repo>/`, `SHA256SUMS`, `Modelfile` with `PARAMETER num_ctx 65536`, optional `mmproj` projector). Its manifest line is `python=yes` with no ML extra:

```text
name=Kryptos url=https://github.com/BuboTheWise/Kryptos required=no order=70 python=yes
```

**Opsis (video production).** [`BuboTheWise/Opsis`](https://github.com/BuboTheWise/Opsis) (MIT) is an **opt-in** companion and is not part of the default bundle that `pithos install` syncs. Its own `./bootstrap.sh` installs ROCm or CUDA PyTorch and WanGP for rendering, which is heavy for a default BC-250 install, so it is installed only when asked for, with [`tools/opsis-install.sh`](../tools/opsis-install.sh) (or by hand: clone, then `./bootstrap.sh`). A builder who wants it synced by the ecosystem manifest can add it to the local overlay `repos.local.conf`; `enabled=no` is the default for the public manifest:

```text
name=Opsis url=https://github.com/BuboTheWise/Opsis required=no order=80 enabled=no
```

On a BC-250, Opsis bootstrap selects the `bc250-16g` profile (today ROCm PyTorch and Wan 2.2 TI2V-5B, which stock ROCm cannot run on `gfx1013`), and `opsis produce` unloads Ollama models with `keep_alive: 0` before rendering.

Planned Opsis engine selection ([Opsis hardware spec](https://github.com/BuboTheWise/Opsis/blob/main/docs/specs/amd-intel-support.md), all **[UNVERIFIED]**):

| Host | Profile | Engine |
|---|---|---|
| BC-250 | `bc250-16g` | stable-diffusion.cpp on Vulkan (`sdcpp`): FastWan 2.2 TI2V-5B video and FLUX.2 Klein 4B stills, no PyTorch. Ships only if the hardware trial passes. |
| BC-250, before that or if the trial fails | `cpu-orchestrator` | None. Plans, checks and assembles. `OPSIS_BC250_TORCH_INDEX` opts in to a custom ROCm build. |
| NVIDIA | `nvidia-*` | WanGP on CUDA |
| Discrete AMD | `amd-rocm-*` | WanGP on per-gfx ROCm 10 wheels |
| Intel Arc / Xe | `intel-xpu` | ComfyUI on PyTorch XPU |

`tools/opsis-install.sh` passes these choices through to Opsis bootstrap and adds no kernel, BIOS or unlock steps. The offline payload change is [OFFLINE-USB-IMAGE-SPEC §6.1.2](specs/OFFLINE-USB-IMAGE-SPEC.md). See [INSTALL.md, Opsis](INSTALL.md#opsis-optional-video-companion).

**Core philosophy of the offline installer / image-build pipeline.** At image-build time, the offline pipeline pulls and pre-bootstraps **all bundled BuboTheWise companion repos** (`Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`), plus their offline wheelhouses, Hermes skills and baseline model weights, including the abliterated ~9B Ollama model as the default baseline LLM and `Wan 2.2 TI2V-5B` for Opsis on `bc250-16g`, so a 100% air-gapped, zero-internet install boots with as much working basic functionality out of the box as reasonably possible. This applies to the offline image only; the online `pithos install` defaults are unchanged, and online Opsis stays opt-in through [`tools/opsis-install.sh`](../tools/opsis-install.sh). Details: [OFFLINE-USB-IMAGE-SPEC.md](specs/OFFLINE-USB-IMAGE-SPEC.md), "Core philosophy".

Example `repos.conf` line:

```text
name=MemChorus url=https://github.com/BuboTheWise/MemChorus required=yes order=30 depends=mempalace python=yes
```

A required repo (`mempalace`, `MemChorus`) that cannot be installed or updated is a failure reported in the summary and by `pithos check` (§3.1); an optional repo that fails is a WARN and the run continues.

**Local overlay.** Users can add their own or private repos in `/etc/pithos/repos.local.conf` (or `~/.config/pithos/repos.local.conf` for the `client` profile), same format. The overlay is local-only: it is never shipped in the public repo or in the public offline image, and `pithos update` never overwrites it. An overlay line with the same `name` as a default entry overrides that entry (for example, to point at a fork or to set `enabled=no` on an optional repo); it cannot disable `mempalace` or `MemChorus`.

**Target directories.** Each repo is cloned to `/usr/local/share/pithos/ecosystem/<name>` (or `~/.local/share/pithos/ecosystem/<name>` on a `client`), owned by `--user`. Repos are kept as checkouts for skills, docs and firmware; Python packages are installed from them as below.

**Dependency-ordered install and update.** Entries are processed by `order`, and a repo is always processed after every repo it lists in `depends`. So `mempalace` (20) is **always installed or updated before** `MemChorus` (30). For the Python memory stack:

1. Clone or update `mempalace`.
2. Install `mempalace` into the Hermes/memory Python environment (the Hermes agent venv, the interpreter Hermes runs its plugins with), from the synced upstream checkout, as an editable install or at the commit recorded in state, whichever the MemChorus install docs require at that version. MemChorus documents installing `mempalace` from PyPI (`pip install mempalace>=3.7.0`) into the Hermes agent venv; the checkout from `MemPalace/mempalace` is the source of truth for which version is installed, and online installs may satisfy it from PyPI only when that version matches the checkout.
3. Clone or update `MemChorus`.
4. Install `MemChorus` (with its `mcp` extra) into the **same** environment, so `mempalace` and `MemChorus` resolve one coherent dependency set (including the shared OpenTelemetry runtime).
5. Run `memchorus-doctor --deps-check`. A dependency mismatch is reported as a failure with the fix in §3.1.

Re-running is safe: if the checkout commit and the installed package versions already match, nothing is reinstalled (convergent, §2.1).

**Safe update behavior (`pithos update`):**

| Situation | Behavior |
|---|---|
| Clean checkout, upstream ahead | `git pull --ff-only` on the tracked branch, then reinstall in dependency order if it is a Python repo. |
| Checkout has uncommitted local edits, or untracked files that would be overwritten | **Skip** that repo with a clear warning naming the repo and path, for example `WARN repos: MemChorus has local changes, skipped`. Never `reset --hard`, never stash, never force-checkout, never clobber user work. |
| History diverged (not fast-forward) | Skip with a warning; never force. |
| Required repo missing | Clone it. |
| Optional repo missing and not disabled | Clone it. |
| `--offline <usb-path>` | No network. Sync from `<usb-path>/repos/<name>.bundle` (verified against `SHA256SUMS`) with `git fetch <bundle>` plus a fast-forward, using the same skip-on-local-edits rule. Python reinstalls use `<usb-path>/wheelhouse/` with `pip --no-index --find-links`. |
| `--dry-run` | Print per repo `OK`, `CHANGE <commit before> -> <after>`, or `SKIP <why>`; write nothing. |

`pithos uninstall` removes the ecosystem checkouts it created and leaves `repos.local.conf` and any checkout with local edits in place, reporting them.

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
| 8 | `governor` | `cyan-skillfish-governor-smu` is active, no other governor unit is active, and every safe-point voltage is ≥ 700 mV | FAIL (SKIP with `--no-governor`) |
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
| 20 | `gpu-thermal` | GPU edge temp < 85 °C and `sclk` reported (hwmon `temp1_input`, `pp_dpm_sclk`) | WARN, with the "cooling first, then lower `frequency-range.max`" hint |
| 21 | `cpu-power` | `scaling_driver` is present, 8 P-states (800000-3200000), C2 in idle states, three SSDT tables loaded (or the BIOS provides them) | WARN (SKIP with `--no-acpi-fix`) |
| 22 | `nomad-updates` | the last N.O.M.A.D. update was healthy; reports hold status and whether upstream's compose has changed since the shipped copy | WARN on `nomad-upstream-changed`, a failed last update, or hold left on for over 30 days |
| 23 | `aur` | a non-root build user is resolvable (`$SUDO_USER` or `PITHOS_AUR_BUILD_USER`); helper recorded in state is present; each Pithos AUR package is installed and not older than the AUR | SKIP when AUR is disabled (the default); otherwise WARN (newer version on AUR: "run `pithos update`"); FAIL if a Pithos AUR package is missing |
| 24 | `data-drive` | The configured data path is mounted and writable: `<data-dir>/ollama` and `<data-dir>/nomad` when `--data-dir` is set, otherwise the OS-disk model directory and `/opt/project-nomad/storage`. The line reports the mount source. | FAIL if the path is missing, not mounted, or not writable. WARN `data-drive-unused` when an extra non-OS disk or an existing mount such as `/data` was detected and `--data-dir` was not set. |

Example output on the reference box: GPU `AMD BC-250 (RADV GFX1013)`. Example output must never show a different GPU or a made-up version number.


### 3.1 Memory stack health check (`memchorus-mempalace`, deferred with §2.8)

Checking that the `MemChorus` and `mempalace` directories exist is **not** enough; the real-world failure is a broken or mismatched `mempalace` install. `pithos check` adds one operational check, run as `--user` with the Hermes/memory Python interpreter:

| id | PASS when | FAIL |
|---|---|---|
| `memchorus-mempalace` | All of: (1) `import mempalace` and `import memchorus` succeed in the Hermes/memory environment; (2) `memchorus-doctor --deps-check` reports a coherent dependency set; (3) the MemPalace connection MemChorus uses answers a read-only health/status probe (for example `mempalace status` against the resolved palace path) and a read-only recall through MemChorus (for example `memchorus-doctor --recall`) returns without a MemPalace connection error or a silent fallback to local storage. | **FAIL**, naming which step failed, the installed `mempalace` and `MemChorus` versions and commits, and one actionable fix, for example: `FAIL memchorus-mempalace: mempalace import failed in <interpreter>; run sudo pithos update to reinstall mempalace then MemChorus`. If `mempalace` is missing entirely: `run sudo pithos install`. If local edits blocked the update: name the checkout to review. The check writes nothing and never repairs on its own. |

SKIP only when Hermes is skipped (`--no-hermes`) or the memory stack is explicitly disabled. On an offline box the same check runs; the fix points at `pithos update --offline <usb-path>`.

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

Removes everything in the manifest: the AUR build directories (under the invoking user's home and the legacy `/var/lib/pithos/aur`; no user is removed, since the installer never creates one — AUR-built packages and the helper stay installed), the drop-in, the warm-up unit, the `acpi_override` hook token and the Pithos-installed SSDT tables (followed by an initramfs rebuild), Pithos ufw rules and the `DOCKER-USER` block, `/usr/local/share/pithos`, and `/etc/pithos`. Restores the backed-up bootloader, fstab and modprobe files, or, if those were edited since, removes just the Pithos tokens. Packages stay installed. Models, N.O.M.A.D. data and the Hermes profile are removed only with the matching `--purge-*` flag. Running it twice reports `0 changed` the second time. Exit codes are the same as for install.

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
- **N.O.M.A.D. broke after `pithos update` (rollback).** The installer keeps the previous images (NUP-7) and a MySQL dump taken before any admin or mysql image change (NUP-2). The block below picks the newest backup; to use another, set `ts` to the timestamp on the FAIL line:
  ```fish
  set b /var/lib/pithos/backup/nomad
  set ts (sudo ls $b | string match -rg '^images-(.+)\.json$' | tail -n 1)   # newest; or set it by hand
  # Point each tag back at the image ID it had before the update
  for line in (sudo jq -r 'to_entries[] | "\(.value.ref) \(.value.id)"' $b/images-$ts.json)
      set f (string split ' ' $line)
      sudo docker tag $f[2] $f[1]
  end
  set c docker compose -p project-nomad --env-file /var/lib/pithos/nomad.env -f /opt/project-nomad/compose.yml
  sudo $c stop admin
  # Only if the new admin ran migrations: restore the database from before the update
  set pw (sudo cat /var/lib/pithos/nomad.env | string replace -rf '^NOMAD_DB_ROOT_PASSWORD=' '')
  sudo zstdcat $b/$ts.sql.zst | sudo docker exec -i -e MYSQL_PWD=$pw nomad_mysql mysql -uroot
  set -e pw
  sudo $c up -d
  sudo pithos install --nomad-hold    # stays held (written to pithos.conf) until --no-nomad-hold
  ```
  The compose file has no `pull_policy: always`, so `up -d` uses the retagged local images. Report the breakage upstream, and release the hold once it's fixed.
- **GPU hot or unstable under load.** Check cooling first: the fan on [nyacom's case](../third_party/nyacom-bc250-case/) and backplate airflow. Then lower `[frequency-range] max` in `/etc/cyan-skillfish-governor-smu/config.toml` (1500 is the community "sweet spot"; §2.7) and run `sudo systemctl restart cyan-skillfish-governor-smu`. Pithos keeps your edit. Don't raise the voltage when the GPU is thermal-limited. If the GPU crashes and the screen goes black (a known issue with the governor running), it needs a hard reboot. Use ssh to collect `journalctl -k -b -1`.
- **Kernel params missing after a kernel update on Limine:** a second `KERNEL_CMDLINE[...]` line overrode the default. `pithos check bootloader` names the line. Re-run `sudo pithos install`.

---

## 8. `pithos tui` (M3, MitOS standard)

The TUI is a **Textual**-based presentation layer over the existing B-phase engine — it drives the same phases, checks and toggles that `pithos install`, `pithos check` and `pithos toggle` already implement. It adds no install logic of its own: the Bash engine and its exit codes remain the single source of truth, and the TUI is a front end to it, not a second implementation.

The interface follows the **MitOS** standard ([BuboTheWise/Mitos](https://github.com/BuboTheWise/Mitos)): the unified TUI contract every long-running tool inherits — numbered steps, one next action, and a way home. Pithos subclasses `MitosApp` the way a base class is inherited; app code stays in this repo. Prior TUI work in the family: [Melos](https://github.com/BuboTheWise/Melos) (music-production companion, TUI + web) and [Opsis](https://github.com/BuboTheWise/Opsis) (video-production companion, TUI).

The TUI must drive:

- **Selective phase runs** — choose which phases to run, in phase order, with the same per-phase contract as `pithos install`.
- **Option toggles** — the same flags as the CLI, including AUR access, which is **opt-in, off by default** (`--enable-aur` / `PITHOS_AUR=yes`); the TUI never flips AUR on by itself.
- **Individual check re-runs** — any single `pithos check` check can be re-run from the TUI, with the same exit semantics as the CLI.
- **Live convergence status** — streaming phase progress and per-check pass/fail/SKIP state as the engine runs, ending in the same converged / not-converged verdict the CLI reports.

Iteration 1 ships the CLI. The TUI is M3+ design, bound by REQ-TUI in INSTALLER-REQUIREMENTS.md.

---

## 9. Changes

### 0.1.0 → 0.2.0 (2026-11-30)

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
| N.O.M.A.D. updates by its own updater sidecar | `pithos update` (REQ-NUP): pull, MySQL dump gate, recreate only what changed, app updates through the admin API, one rollback generation, `--nomad-hold` | One update path; recoverable migrations |
| Governor: install, plus 700 mV guard only | Shipped default config, kept if edited; conflicting governors disabled; thermal check; ACPI fix default on with `--no-acpi-fix` (§2.7) | D14 |
| `paru` assumed present; AUR builds "as `--user`" via `paru -S` | REQ-AUR: helper detect/bootstrap; builds as the invoking non-root user (no dedicated account); `makepkg` with checksums + `pacman -U` as root; AUR access is **opt-in, off by default** (`--enable-aur` / `PITHOS_AUR=yes`) | CachyOS dropped preinstalled paru; helpers prompt for sudo; AUR is a community repo, so opting in is the user's choice |
| `nomad.service` as `User=ollama` | none; Docker restart policy | The ollama user can't drive Docker; upstream already sets restart |
| fstab `UUID=___` placeholder | `--content-disk` mounts an existing filesystem, or WARN. `--data-dir` uses a path the operator already mounted. The installer never formats a drive. | A placeholder can break boot |
| Hermes `config.json` at a hard-coded home path | Hermes installed, then configured with `hermes config set` as `$SUDO_USER` | Hermes uses `config.yaml`; OPSEC |
| Hermes on :8080 in server mode | Hermes never binds 8080 | Clashes with N.O.M.A.D. |
| `pithos-gui` script, `pithos-ollama-big.service` | `pithos toggle`; big service dropped | Port clash; one entry point |
| Dry run exits 1 | 0 / 10 | 1 means failure everywhere else |
| `--force` skips validation | `--force` only re-applies files | Preflight always runs |
| No state, log, lock, rollback or uninstall | §2.1, §5 | Idempotency has to be testable |
| Swap check needs `/swapfile` | any disk-backed swap ≥ 16 GiB; btrfs-aware | INSTALL creates a swap partition; CachyOS defaults to btrfs |
| Example output: RX 6700 XT, wrong totals | BC-250, sums must add up | Accuracy |

### 0.2.0 → 0.3.0 (2027-01-01)

| 0.2.0 | 0.3.0 | Why |
|---|---|---|
| params.env at `/usr/local/share/pithos/params.env` | `/etc/params.env` (shipped from the repo's `etc/params.env`) | Spec now states the real deployed path the code reads |
| B4 files `ttm-gpu-memory.conf` / `gpu-ttm-memory.conf` | `/etc/modprobe.d/ttm.conf` + `/etc/tmpfiles.d/pithos-ttm.conf` | Spec now matches the shipped file names |
| Limine: "edit default **and** every per-kernel line" | Happy path: `KERNEL_CMDLINE[default]+="…"` (dot form, check first) then `limine-mkinitcpio`; GRUB + systemd-boot are secondary | Limine is the reference board; `/boot/limine/cmdline.txt` is generated, not a source of truth |
| no TUI | §8 `pithos tui` (Textual, MitOS standard): selective phases, option toggles (AUR opt-in, off by default), check re-runs, live convergence status (M3+) | One screen, one next action, a way home |
