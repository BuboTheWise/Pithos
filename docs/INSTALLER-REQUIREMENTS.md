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
| D2 | Default model | `qwen3.5:9b`, configurable (`--model`). Finding the best variant for this board is a top priority; untested 9B candidates are in [MODELS.md](MODELS.md#9b-variants-to-try-untested). |
| D3 | Big model | `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`, optional (`--server-model`), loaded **only in headless mode** (`pithos toggle headless`). |
| D4 | Ollama source | `pacman -S ollama-vulkan`. |
| D5 | Bootloader | **Limine preferred**, GRUB supported. The installer detects either and handles it. |
| D6 | Hermes | The installer **installs** Hermes and configures it on the default 9B model. |
| D7 | Firewall | Firewall stays on (CachyOS ships ufw enabled). By default Ollama is reachable only from this box. LAN access is opt-in and scoped to the LAN. |
| D8 | Keep-alive | `OLLAMA_KEEP_ALIVE=-1`, plus a warm-up unit, plus explicit unloads on toggle. The reasoning is in CLI-SPEC §2.5. |
| D9 | Offline | Online install is fine for iteration 1. An offline image is backlog (M5). |
| D10 | Platform | CachyOS is supported and tested. Debian/Ubuntu is best effort, untested, and only behind `--untested-debian`. The reference for that path is [INSTALL.md, Appendix A](INSTALL.md#appendix-a-debian--ubuntu-best-effort-untested); the original full Debian 13 guide is kept in [the archive](archive/INSTALL-DEBIAN13.md). |
| D11 | N.O.M.A.D. on CachyOS | Run a **Pithos-maintained copy** of upstream's compose file ([`nomad/compose.yml`](../nomad/compose.yml)) with a documented diff ([`nomad/README.md`](../nomad/README.md)), using plain `docker compose`. Only what's needed runs. N.O.M.A.D.'s own Ollama is never created; N.O.M.A.D. uses the host `ollama-vulkan` at `http://host.docker.internal:11434`. The stock `install_nomad.sh` (Debian-only, interactive) is not run. No fork of N.O.M.A.D.'s code. |
| D12 | Memory | Everything has to fit in the BC-250's 16 GB with `qwen3.5:9b` at 64K, the desktop and N.O.M.A.D. running. The budget is in REQ-NOM, and containers get `mem_limit`. |
| D13 | N.O.M.A.D. updates | N.O.M.A.D.'s own updater is dropped, so `pithos update` (a re-run of the installer) is the **only** N.O.M.A.D. update path. It pulls the images, dumps MySQL first, updates the admin-created apps through the admin's own API, re-applies the limits, reports upstream compose changes **without ever overwriting the Pithos copy**, and keeps one rollback generation (REQ-NUP). |
| D14 | BC-250 power stack | **On when AUR is enabled** (AUR access is opt-in, off by default — `--enable-aur`; the GPU then stays at 1500 MHz): the `cyan-skillfish-governor-smu` GPU governor with its shipped config (max 1850 MHz, throttle 85 °C / recover 75 °C, 700 mV floor). Opt out of the governor with `--no-governor`. **Also default on** (owner decision, 2026-11-30, independent of AUR): the CPU C/P-state ACPI tables, with `--no-acpi-fix`. GOV-6 is a validation test, not a gate. **Never automated:** undervolting or editing the voltage curve, clocks above the shipped 2000 MHz top point, CU/core unlocks, third-party BC-250 kernels. (REQ-GOV) |
| D15 | AUR access | **Opt-in, off by default** (owner decision, 2027-01-01): the AUR is a community repo, so a default install never touches it. `--enable-aur` (or `PITHOS_AUR=yes`) enables the REQ-AUR phases; when off they SKIP cleanly and the install proceeds. When enabled, the installer sets up AUR access itself (REQ-AUR). It uses a helper that's already there, otherwise `paru` from the CachyOS repo, otherwise a bootstrap from the AUR. Pithos's own AUR packages are built by a dedicated unprivileged user with `makepkg` (checksums verified) and installed by root with `pacman -U`. Nothing is ever built as root, and nothing needs passwordless sudo. |
| D16 | Data drive | [nyacom's case](../third_party/nyacom-bc250-case/) can hold an optional internal 3.5-inch HDD, so the reference box may have a data drive besides the OS disk. The installer detects extra non-OS block devices and existing mounts (for example `/data` already in fstab). It never formats, partitions, or wipes a drive. Ollama models and N.O.M.A.D. storage move onto that drive only with `--data-dir <path>`. `pithos check` reports whether that path is mounted and writable. (E3, NOM-4, NOM-9 to NOM-11) |

## 3. Scope

**In iteration 1:** `pithos install` / `update` / `check` / `toggle` / `uninstall`; preflight; system upgrade and packages; kernel params on Limine and GRUB; TTM files; swap; AUR access (REQ-AUR); GPU governor and CPU ACPI fix (both default); Ollama-Vulkan with the drop-in and warm-up unit; model pulls; N.O.M.A.D. deploy; ufw rules; scripted N.O.M.A.D. remote-Ollama setup; the N.O.M.A.D. update path (REQ-NUP); container memory limits; Hermes install and config; dry-run, logs, state, backups, lock.

**Not in iteration 1 (backlog):**
- `pithos mode` with boot entries and cluster (M2/M4)
- N.O.M.A.D. Vulkan container upstream (M3)
- Offline install and image (M5)
- Debian automation beyond best effort (M6)
- 40-CU unlock, 8-core unlock, GPU undervolt or overclock curves, third-party BC-250 kernels (never automated; D14)
- N.O.M.A.D. management-UI first-run setup (admin account, content selection, app installation) — user-configured at runtime in the browser; the installer deploys the admin service but never drives its setup (M1, parked; never automated; the scripted admin-API touchpoints remain NOM-5, NOM-6, NUP-6)
- N.O.M.A.D. data migration (moving an existing install's content library and/or MySQL database — e.g. onto a new data drive or between boxes) — user-configured at runtime: dump/backup first, copy the storage and database, then re-point the target install at them. The installer creates the storage directory and points at it (`--data-dir`, NOM-10), never deletes it (NOM-2), and never formats, partitions, or wipes a drive (NOM-4), but it never copies or migrates existing N.O.M.A.D. data for you (M2, parked; never automated; the scripted schema-migration guard on updates stays NUP-2)
- N.O.M.A.D. runtime containers (`nomad_qdrant`, `nomad_kiwix_server`, and any Supply Depot app) — which app containers exist is user-configured at runtime in the admin UI, created by the admin when the app is installed; the base deploy is exactly admin, MySQL, Redis (NOM-1). The installer never creates them on its own: the remote-Ollama setup's admin installs Qdrant as a side effect (NOM-5), the memory limits (NOM-6) and app updates (NUP-6) apply to containers that already exist, and no step or check fails for absent app containers (M4, parked; never automated; the scripted touchpoints on existing containers remain NOM-5, NOM-6, NUP-6)
- N.O.M.A.D. updater (upstream's self-update sidecar) — never deployed: the Pithos compose runs exactly admin, MySQL, Redis (NOM-1), and on a box that used the upstream stack `up -d --remove-orphans` removes `nomad_updater`, keeping its volume. Whether N.O.M.A.D. is updated — and rolled back — is user-configured at runtime: `pithos update` (REQ-NUP) is the only update path, runs on every install/update unless `--nomad-hold` is set (NUP-8), app updates follow `--no-nomad-app-updates` (NUP-6), and rollback is manual from the retained generation (NUP-7). No `pithos` step deploys or drives the upstream updater, and no step or check fails for its absence — the `nomad` check verifies deployment only (services running, `:8080` answering) (M5, parked; never automated; the scripted update path remains REQ-NUP)
- An automatic N.O.M.A.D. rollback command (iteration 1 keeps the dump and the previous images, and documents the manual rollback)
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
| IDEM-7 | **Update path, unpinned.** | A re-run performs `pacman -Syu`, `ollama pull` for each configured model, `hermes update`, and the N.O.M.A.D. update sequence in REQ-NUP. When upstream has nothing new, IDEM-1 still holds. |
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
| SYS-1 | Full upgrade plus `--needed` repo packages. AUR packages go through REQ-AUR only. | `pacman -Qi` shows every listed package. No `makepkg` runs as root. |
| SYS-2 | Kernel params come from the single file `params.env` (deployed at `/etc/params.env`): `ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466`. | After the reboot, `/proc/cmdline` contains exactly one of each dot-form token. |
| SYS-3 | **Limine is the happy path.** Edit the durable file `/etc/default/limine` (not the generated `/boot/limine/cmdline.txt`): append the **dot-form** tokens via `KERNEL_CMDLINE[default]+=" ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466"` (check-before-append), and fix any per-kernel `KERNEL_CMDLINE["..."]` line the same way, then run `limine-mkinitcpio`. Tokens are dot-form lowercase — UPPERCASE `TTM_PAGES_LIMIT`-style keys are not valid kernel params. GRUB (SYS-4) and systemd-boot (SYS-5) are **secondary** paths. | On the Limine board, the tokens land in `/etc/default/limine`'s `KERNEL_CMDLINE[default]`, a line with old values (for example `4194304`) gets replaced, other tokens (root, `rd.luks.*`) are byte-identical, and the params survive a kernel update (re-run `limine-mkinitcpio`). |
| SYS-4 | GRUB: edit `GRUB_CMDLINE_LINUX_DEFAULT`, then run `grub-mkconfig`. | Same as SYS-3, on the GRUB reference box. |
| SYS-5 | systemd-boot: best effort (`sdboot-manage`). | Unit test only (fixture file). No hardware AC. |
| SYS-6 | TTM modprobe and tmpfiles drop-ins hold the same values, in `/etc/modprobe.d/ttm.conf` and `/etc/tmpfiles.d/pithos-ttm.conf` (the correct names — not the legacy `ttm-gpu-memory.conf` / `gpu-ttm-memory.conf`). | `/sys/module/ttm/parameters/pages_limit` = 3959290, and `mem_info_gtt_total` ≈ 15466 MiB. `pithos check` verifies exactly those two file names. |
| SYS-7 | Swap: ≥ 16 GiB disk-backed. Create a btrfs-aware swapfile only if short. | It accepts an existing 16 GiB partition (no change). On a btrfs root with no swap, it creates `/swap/swapfile` and the swapfile is active after the reboot. |
| SYS-8 | Groups `render` and `video` for `--user` and `ollama`. | `id -nG` shows them. |

### REQ-AUR: AUR access (phase 1)

**Opt-in, off by default** (owner decision, 2027-01-01): the AUR is a community repo, and opting into it is the user's choice. `--enable-aur` (or `PITHOS_AUR=yes` / `1` / `true`) enables this section; without it, every REQ-AUR phase reports **SKIP** (not FAIL) and the rest of the install runs unchanged. `pithos check`'s `aur` slice likewise SKIPs when disabled.

As of 2026-11-30, **CachyOS doesn't preinstall an AUR helper**: installer 26.06 removed `paru` and recommends Shelly instead ([CachyOS installer changelog](https://wiki.cachyos.org/cachyos_basic/changelogs/gui_installer/)). `paru` is still a prebuilt, signed package in the `cachyos` repo ([dashboard: paru 2.2.1](https://dashboard.cachyos.org/package/cachyos/x86_64/paru)), and older installs may already have `paru` or `yay`. Pithos needs the AUR for `cyan-skillfish-governor-smu` (AUR-only) and, with `--with-sensors`, `nct6687d-dkms-git`.

**Why Pithos doesn't build through the helper:** run as a user, `paru -S` / `yay -S` call `sudo pacman` themselves. That prompts for a password, which fails with no TTY (IDEM-12), unless Pithos grants passwordless sudo, which it won't. So the helper is set up for **the user's** convenience and for detection. Pithos's own AUR packages go through the build function below, which needs neither sudo nor a prompt.

| ID | Requirement | AC |
|---|---|---|
| AUR-0 | **Opt-in gate.** AUR access (AUR-1 to AUR-7, the governor, `--with-sensors`) is enabled only when `PITHOS_AUR` is `yes`/`1`/`true` (set by `--enable-aur`), which defaults to off. When off, the phases and the `aur` check slice report SKIP and are skipped entirely — no helper detection, no builds, no AUR network access. Enabling it must not change any non-AUR behavior. | A stock `pithos install` on a box with no `paru` and no `yay` completes without any AUR activity and reports the AUR phase as SKIP (exit 0). The same box with `--enable-aur` proceeds to the AUR-1/AUR-3 path. `PITHOS_AUR=no` behaves like the default. |
| AUR-1 | **Helper present.** Detect in order: `paru`, `yay` (either is enough; record which in state). If neither is found and `pacman -Si paru` succeeds (CachyOS repo), `pacman -S --needed --noconfirm paru`. Otherwise (plain Arch), bootstrap `paru-bin` from the AUR through AUR-3. Shelly is detected and reported, but Pithos doesn't drive it (its non-interactive interface isn't a documented contract). `PITHOS_AUR_HELPER=none` skips the helper (Pithos's builds still work). | Fresh CachyOS 26.06+: `paru` gets installed from the repo through pacman, with no build. A box with `yay`: nothing is installed, and the log shows `OK aur-helper yay`. A plain Arch container: `paru-bin` is built by the build user and installed. A second run changes nothing. |
| AUR-2 | **Build user.** No dedicated user is created: the build runs as the logged-in user who invoked the installer — `SUDO_USER` when run under sudo, or `PITHOS_AUR_BUILD_USER=<user>` when set (this is how the offline OS builder names its account, e.g. `pithos`). Root is always refused. Build directories under `<home>/.cache/pithos/aur/<pkg>` are 0700 and owned by that user. | Running under sudo, the build runs as the invoking user and `/etc/passwd` gains no new account. Setting `PITHOS_AUR_BUILD_USER=root` exits 2. `/proc/<makepkg pid>/status` shows a non-zero UID during a build. |
| AUR-3 | **Build and install function** (`aur_install <pkg>`), non-interactive: (1) fetch or update the AUR git repo (`https://aur.archlinux.org/<pkg>.git`) as the build user; (2) read `.SRCINFO`; if a dependency is itself only in the AUR, FAIL with its name (Pithos doesn't resolve AUR-to-AUR chains); (3) as root, `pacman -S --needed --noconfirm --asdeps` the repo `depends` and `makedepends`; (4) as the build user, `makepkg --cleanbuild --noconfirm --nodeps` with **no** `--skipchecksums`, `--skipinteg` or `--skippgpcheck`; (5) as root, `pacman -U --needed --noconfirm` the built package file(s); (6) log the PKGBUILD's git commit and sha256. | The governor builds and installs on a fresh box with stdin closed. No process runs `makepkg` as UID 0, and no `sudo` is called by the build user. |
| AUR-4 | **Checksum policy** (unpinned, but verified). makepkg verifies every source against the PKGBUILD's `sha256sums`/`b2sums`/… (its default). Pithos also refuses a PKGBUILD where a **non-VCS** source has `SKIP` as its checksum (VCS sources such as `git+https://…` are allowed `SKIP`, which is how `-git` packages work). `validpgpkeys` are honoured: an unknown key is a FAIL naming the key, never an automatic import. | A fixture PKGBUILD with a tampered tarball sum fails, and nothing is installed. A fixture with `SKIP` on a tarball fails with `aur-checksum-skip`. `nct6687d-dkms-git` (git source) builds. |
| AUR-5 | **Idempotent and updating.** Install only if missing. On every `pithos install` / `update`, compare the installed version (`pacman -Q`) with the AUR's (`.SRCINFO` after `git pull`, or the AUR RPC `info`). Rebuild only when the AUR version is newer. For `-git` packages, rebuild only when the upstream commit has changed (`makepkg --nobuild` + `pkgver()`). The helper itself, if it came from a repo, is updated by `pacman -Syu`. | Converged box: no clone or build, and the log shows `OK aur cyan-skillfish-governor-smu 0.4.15-1`. Bump the fixture AUR version: exactly one rebuild, then the service restarts once (GOV-4). |
| AUR-6 | **Failure isolation.** An AUR build failure is a FAIL for that package's phase only. The installed version stays, and the rest of the install continues (NFR-4). A network failure to `aur.archlinux.org` is retried 3 times. | Break the fixture's build: the governor phase FAILs, the old governor stays running, Ollama and N.O.M.A.D. phases still run, and the exit code is 1. |
| AUR-7 | **Cleanup.** Keep the last built package per AUR package in `<home>/.cache/pithos/aur/<pkg>/` for reinstall or rollback. Delete build trees after success. `pithos uninstall` removes the build directories (the invoking user's `~/.cache/pithos/aur` and any legacy `/var/lib/pithos/aur`), but leaves the installed packages and the helper. | The disk use of `~/.cache/pithos/aur` stays under 200 MB after a governor rebuild. Uninstall removes the directories, and a second uninstall reports 0 changed. |

### REQ-GOV: GPU governor and BC-250 power (phase 2)

Background and sources are in [CLI-SPEC §2.7](CLI-SPEC.md#27-bc-250-power-stack-governor-acpi-fix). Without a governor the GPU stays at 1500 MHz all the time. With one, it idles at 1000 MHz and ramps to 1850-2000 MHz under load. Community reports say that saves 20-30 W at idle and speeds up prompt processing, while decode speed (memory-bound) changes little and is limited by heat.

| ID | Requirement | AC |
|---|---|---|
| GOV-1 | **On when AUR is enabled** (`--enable-aur`; `--no-governor` skips the governor; AUR access itself is off by default — a stock install SKIPs this phase). Install `cyan-skillfish-governor-smu` from the AUR through REQ-AUR. As of 2026-11-30 it's AUR-only, with no CachyOS repo package; if the CachyOS repos ever carry it, the repo package is used instead. Fallback: the GitHub release tarball, checked against its `.sha256` asset. Enable and start the service. A running `oberon-governor`, `cyan-skillfish-governor` or `cyan-skillfish-governor-tt` is stopped and disabled with a WARN (only one frequency controller may run), but its package isn't removed. | `systemctl is-active cyan-skillfish-governor-smu` = active. Exactly one governor unit is active. `pp_dpm_sclk` shows about 1000 MHz at idle and higher under `ollama run`. Without `--enable-aur`: the phase is SKIP, no governor unit exists, and the GPU stays at 1500 MHz. |
| GOV-2 | **Config ownership.** Pithos doesn't write a voltage curve. The AUR package installs the release's `default-config.toml` as `/etc/cyan-skillfish-governor-smu/config.toml`, marked `backup=` (so pacman keeps your edits on upgrade). The tarball fallback must do the same, and **not** install the repo's `config.toml`, which uses `set-method = "kernel"`. Pithos never rewrites an existing file. | Fresh box: the config matches `default-config.toml` from the installed release. With a hand-edited config, a re-run leaves it byte-identical. |
| GOV-3 | **700 mV floor.** No `[[safe-points]]` voltage below 700 mV. | A fixture config at 650 mV becomes 700 mV with a WARN, the file is backed up, and only that value changes. A config at 750 mV is left alone. |
| GOV-4 | **Restart only on change.** The governor restarts only when its config hash changes (it reads the config once at start). | A converged re-run leaves `ActiveEnterTimestamp` unchanged (IDEM-2). |
| GOV-5 | **Thermal visibility.** `pithos check` reports the GPU edge temperature (amdgpu hwmon `temp1_input`) and the current `sclk`. | Check `gpu-thermal` WARNs when edge temp is ≥ 85 °C at check time, and gives the "cooling first, then lower `frequency-range.max`" hint. |
| GOV-6 | **Hardware validation** on the reference box ([nyacom's case](../third_party/nyacom-bc250-case/), one ARCTIC P12 Pro) and the second board. Run a 10-minute sustained `ollama run` on the default model, once with the governor and once without (`systemctl stop`). | Record peak and settled GPU edge temp, settled `sclk`, prompt-eval and eval tok/s, and wall watts at idle and under load in a hardware report. Pass: settled edge temp < 90 °C, no GPU reset or `amdgpu` ring timeout in `journalctl -k`, and idle power lower with the governor. If it fails, the documented fix is `[frequency-range] max = 1500` (a hand edit; GOV-2 keeps it). |
| GOV-7 | **CPU C/P-state ACPI fix, default on** (`--no-acpi-fix` skips it, independently of `--no-governor`). Install the [e-tho/bc250-acpi-fix](https://github.com/e-tho/bc250-acpi-fix) release tables (`SSDT-CPU`, `SSDT-PST`, `SSDT-STUBS`) into `/etc/initcpio/acpi_override/`. Remove any other `SSDT-*.aml` there (duplicates fail to load). Add the `acpi_override` hook after `microcode` in `HOOKS`, or after the first hook (`base`/`systemd`) if there's no `microcode` (token-aware edit, backed up). Rebuild the initramfs (`limine-mkinitcpio` on Limine, `mkinitcpio -P` on GRUB). Reboot boundary (exit 3). **SKIP** if cpufreq already works before the fix (`/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver` exists, which means the BIOS provides the tables). There are no published checksums, so the release tables' sha256 is recorded in state and logged; a change is a `CHANGE` that needs a reboot, not a silent swap. | After the reboot: `journalctl -k` shows the three tables loaded through ACPI table upgrade, `scaling_available_frequencies` lists 8 steps from 800000 to 3200000, and `cpupower idle-info` shows C2. A re-run changes nothing. Fresh box: the first run exits 3 (REBOOT), and the second run after the reboot exits 0. With `--no-acpi-fix`: no change to mkinitcpio.conf. Uninstall removes the hook token and the tables, and rebuilds. Works the same on the Limine board and on the GRUB reference box, because the change is in the initramfs, not the bootloader. |
| GOV-8 | **CPU governor:** leave the kernel default (`schedutil` on `acpi-cpufreq`). Pithos never forces `performance`. | `pithos check` reports the scaling driver and governor (INFO). No Pithos file sets a CPU governor. |
| GOV-9 | **Hands off the GPU sysfs knobs.** Pithos never writes `power_dpm_force_performance_level` or `pp_od_clk_voltage`. The governor owns them, and manual writes fight it. | `grep -r` of the installer finds neither path being written. |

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
| NOM-4 | `--content-disk` mounts an **existing** filesystem by UUID with `nofail`. No placeholder fstab lines. If the device has no filesystem, the step FAILs. The installer never formats, partitions, or wipes any drive. | Without the flag, fstab is unchanged and a WARN is shown. A device with no filesystem is not formatted. |
| NOM-9 | **Extra data drive (E3).** [nyacom's case](../third_party/nyacom-bc250-case/) supports an optional internal 3.5-inch HDD, so the reference box may have a data drive besides the OS disk. Every run detects non-OS block devices and existing mounts (for example `/data` already listed in fstab) and logs them. Detection does not mount, unmount, partition, or otherwise change those devices. | A box with a second disk mounted at `/data` via fstab: the log names the device and `/data`. `findmnt` and the partition table are unchanged. |
| NOM-10 | **Opt-in placement.** `--data-dir <path>` puts Ollama models (`OLLAMA_MODELS=<path>/ollama`) and N.O.M.A.D. content (`<path>/nomad`, used as `/opt/project-nomad/storage`) on that path. The path must already exist, be a mounted filesystem, and be writable. The installer creates only those two directories. Without the flag, models and N.O.M.A.D. storage stay on the OS disk, and a detected extra drive logs `WARN data-drive-unused`. | `--data-dir /data` stores models under `/data/ollama` and N.O.M.A.D. storage at `/data/nomad`. Omitting the flag on a box that has `/data` logs the WARN and writes nothing on `/data`. |
| NOM-11 | **`pithos check` data drive.** Check `data-drive` reports whether the configured data path is mounted and writable (the OS-disk paths when `--data-dir` is unset). | Unmounted or not writable: FAIL. Configured and writable: PASS. Extra drive present but not selected: WARN `data-drive-unused`. |
| NOM-5 | **Scripted remote Ollama.** After `nomad_admin` is healthy, `GET /api/ollama/remote-status`. If it isn't configured and connected, `POST /api/ollama/configure-remote` with `{"remoteUrl":"http://host.docker.internal:11434"}`. This happens before anyone can install the AI Assistant, so `nomad_ollama` is never created. | A fresh install ends with `remote-status` = `{configured:true, connected:true}`, `nomad_qdrant` exists, and `docker ps -a` has no `nomad_ollama`. A re-run makes no POST. |
| NOM-6 | **Memory limits.** The compose services have `mem_limit` (admin 1g, mysql 384m, redis 128m, dozzle 64m, disk-collector 32m). The admin-created containers get `docker update --memory` (qdrant 768m, kiwix 384m) on every run when the limit differs. The admin recreates these on app updates, so the re-run restores the limit. | `docker inspect -f '{{.HostConfig.Memory}}'` matches the table for each container. A re-run on a converged box changes nothing. |
| NOM-7 | **Upstream drift check.** Defined in NUP-4. | See NUP-4. |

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

**Model allowance.** Under that rule, the chat model's weights plus its 64K KV cache can use at most 14.4 − 2.5 − 2.6 − 0.8 − 0.35 − 0.4 ≈ **7.75 GiB** in GUI mode with N.O.M.A.D. on. `qwen3.5:9b` uses 7.15. Of the [untested 9B candidates](MODELS.md#9b-variants-to-try-untested), UD-Q4_K_XL fits (≈ 6.6). Q6_K (≈ 7.95), the MTP build (≈ 9.4) and q8_0 (≈ 10.3) don't fit next to the desktop and N.O.M.A.D.; they are for headless, or GUI without N.O.M.A.D.

What the dropped services save, and what tuning saves: the dropped and optional containers are only about 55 MB, and they go for security and update-path reasons. The real savings are MySQL tuning (about 0.15-0.2 GiB) and never creating `nomad_ollama` (0.5 GiB or more plus a ~3 GB image, CPU-only on gfx1013) **[EST]**.

**Headless with the 35B-A3B server model** doesn't fit with N.O.M.A.D. running. Weights alone are 10.7 GiB, and with KV and buffers it's about 12 GiB or more **[EST]**. So `pithos toggle headless` with a server model also stops the N.O.M.A.D. stack and unloads `nomic-embed-text` (TGL-3). Headless with the 9B keeps N.O.M.A.D. running.

| ID | Requirement | AC |
|---|---|---|
| NOM-8 | Validate the budget on hardware. | On the reference box in GUI mode after warm-up, with N.O.M.A.D. idle, Firefox on the N.O.M.A.D. UI and one Hermes chat: `ollama ps` shows 100% GPU for both models, `MemAvailable` ≥ 1 GiB, and `docker stats --no-stream` readings are recorded in nomad/README (they replace the [EST] values). |

### REQ-NUP: N.O.M.A.D. updates (phase 5, every run)

N.O.M.A.D.'s updater sidecar is dropped (nomad/README), so this section **is** N.O.M.A.D.'s update path. It runs on every `pithos install` / `pithos update` unless `--nomad-hold` is set. The order is: check upstream compose (NUP-4) → pull (NUP-1) → if an image changed, dump MySQL (NUP-2) → `up -d` (NUP-1) → health (NUP-5) → update the admin-created apps (NUP-6) → re-apply limits (NOM-6) → prune old images (NUP-7).

| ID | Requirement | AC |
|---|---|---|
| NUP-1 | **Pull, then recreate only what changed.** Record each compose service's running image ID. Run `docker compose … pull`, then `up -d --remove-orphans`. Compose recreates only services whose image or config changed. The compose file has no `pull_policy: always` (nomad/README change 8), so images change only in this step. | No upstream change: no container's `StartedAt` changes (IDEM-2) and the log says `OK nomad images current`. Retag a fake new `redis:7-alpine` locally and re-run: only `nomad_redis` is recreated, and the log names its old and new image IDs. |
| NUP-2 | **MySQL dump before any image change.** If NUP-1's pull changed the image of `admin` or `mysql` (the admin runs `node ace migration:run --force` on every start, so a new admin image can migrate the schema), first run `mysqldump --single-transaction --routines --triggers --add-drop-database --all-databases` inside `nomad_mysql`. The password goes in through the environment (`docker exec -e MYSQL_PWD`), never argv. Write the dump to `/var/lib/pithos/backup/nomad/<ts>.sql.zst` (0600) together with `images-<ts>.json` (the old image IDs and digests). Keep the last 5. **If the dump fails, don't recreate anything:** the old containers keep running, the step FAILs, and the rest of the install continues. | Simulated admin image change: a dump exists before the new `nomad_admin` starts (dump mtime < container `StartedAt`), and `zstd -t` passes. With mysql stopped, the dump fails, the step FAILs, and `nomad_admin` still runs the old image. No dump when nothing changed. `ps` and the log never show the password. |
| NUP-3 | **No major MySQL jumps.** The Pithos compose pins the MySQL **major** (`mysql:8.0`). If upstream's compose moves to another major (for example `8.4`), NUP-4 WARNs and Pithos stays on `8.0` until a maintainer changes the Pithos copy. Major upgrades rewrite the data directory and can't be undone by switching the image back. | Upstream fixture with `mysql:8.4` → `WARN nomad-upstream-changed … mysql major`, and the deployed image is still `mysql:8.0`. |
| NUP-4 | **Upstream resync check, never auto-overwrite.** Fetch upstream `install/management_compose.yaml` (main) and compare it with the shipped `nomad/upstream/management_compose.yaml`. If they differ: `WARN nomad-upstream-changed`, write a unified diff to `/var/log/pithos/nomad-upstream-<ts>.diff`, and summarize added or removed services, image or tag changes (MySQL major called out), and new `replaceme` or env keys. Then keep deploying the **Pithos** copy. A network failure is a WARN. Separately, if `/opt/project-nomad/compose.yml` was hand-edited, back it up and restore the Pithos copy (IDEM-3). | Upstream fixture with an extra service: the WARN, the diff file and the summary line naming the service appear, and the deployed file is unchanged. A hand-edited `/opt/project-nomad/compose.yml` is restored, and a backup exists. |
| NUP-5 | **Health gate after recreate.** Wait up to 180 s for `nomad_admin` to be healthy, then re-run the NOM-5 remote-status check. | When healthy: `OK`. When not: FAIL with the rollback pointer (CLI-SPEC §7) and the dump path. The installer doesn't roll back by itself. |
| NUP-6 | **Admin-created apps (qdrant, kiwix, and any other installed app).** Update them **through the admin's API** so its database stays in sync, never with `docker run` behind its back. For each installed app: `GET /api/system/services/<name>/available-versions` (the admin already offers only same-major tags). If a newer tag exists, `POST /api/system/services/update` with `{service_name, target_version}`. Before updating `nomad_qdrant`, take a snapshot of each collection (Qdrant `POST /collections/<c>/snapshots`). Then re-apply NOM-6 limits, because the admin recreates the container without them. `PITHOS_NOMAD_APP_UPDATES=no` turns this off. | With an older qdrant tag installed (fixture), the update runs, a snapshot exists, and afterwards `HostConfig.Memory` = 768m. When no update is available: no POST, and limits unchanged. |
| NUP-7 | **One rollback generation.** After a successful update (NUP-5 passed), remove images that the update **before** this one replaced. Keep the images this update replaced, so exactly one previous generation stays on disk. Never `docker system prune`. | After two successive simulated updates, `docker images` holds the current and the previous image for each changed service, and nothing older. |
| NUP-8 | **Hold.** `--nomad-hold` (`PITHOS_NOMAD_HOLD=yes`) skips NUP-1, NUP-2, NUP-6 and NUP-7. It still runs NUP-4 (report only), the config convergence and the limits. Used after a rollback until upstream fixes the problem. | With hold set and a newer image available: no pull, no recreate, and `INFO nomad held` in the summary. |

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
| CHK-1 | The 24 checks in CLI-SPEC §3, with expected values from `params.env`/`pithos.conf`. | On a converged box: exit 0. Breaking each item (one at a time) turns exactly that check to FAIL/WARN. |
| CHK-2 | `--json` output for agents. | Valid JSON, and the counts add up. |
| TGL-1 | `pithos toggle headless/gui` per CLI-SPEC §4. | Headless: no display manager, server model at 100% GPU. GUI: server model unloaded, 9B at 100% GPU. |
| TGL-2 | `--persist` sets the default target. | The target survives a reboot. |
| TGL-3 | Headless **with a server model**: stop the N.O.M.A.D. stack (`docker compose stop` plus the runtime `nomad_*` containers) and unload `nomic-embed-text`, then warm the server model. `gui` starts N.O.M.A.D. again. `--keep-nomad` overrides with a WARN. Headless without a server model leaves N.O.M.A.D. running. | After `toggle headless` with the 35B set: no running `nomad_*` containers, and the 35B at 100% GPU. After `toggle gui`: the containers are up and NOM-5 status is connected. |
| UNI-1 | `pithos uninstall` reverses the manifest and keeps packages. | After uninstall, `pithos check` shows Pithos-specific checks as FAIL/SKIP, the bootloader file matches the backup (or has the Pithos tokens removed), and a second uninstall reports 0 changed. |

### REQ-TUI: TUI (MitOS presentation layer, outside iteration 1)

The TUI is a **presentation layer over the existing B-phase engine**, not a second installer. It subclasses the [Mitos](https://github.com/BuboTheWise/Mitos) contract (`MitosApp`) — the inherited TUI thread shared with [Melos](https://github.com/BuboTheWise/Melos) and [Opsis](https://github.com/BuboTheWise/Opsis) as prior TUI work — and renders with **Textual** (Mitos's optional UI extra; the baseline renderer is stdlib curses). It drives the same engine the CLI drives and adds no logic of its own. Design detail: [CLI-SPEC.md](CLI-SPEC.md) §8.

| ID | Requirement | AC |
|---|---|---|
| TUI-1 | **Presentation only.** The TUI calls the existing B-phase engine (CLI §2.2 phases, §3 checks) and reuses its exit codes, lock, `--dry-run` (exit 10) and OPSEC; it does not re-implement convergence or token editing. | With the engine stubbed, the TUI's actions produce the identical phase/check calls and exit codes as the CLI; no second token editor or `params.env` parser exists. |
| TUI-2 | **Selective phase runs.** The TUI lets the operator pick which phases run, mapping to the existing flags/phases (CLI §2.2), instead of an all-or-nothing `pithos install`. | Selecting {system, ollama} runs exactly those phases and reports the others as skipped, identical to the matching CLI invocation. |
| TUI-3 | **Option toggles.** The TUI toggles install options live; **AUR is opt-in, off by default** and its toggle maps to `--enable-aur` / `PITHOS_AUR=yes`. `--with-sensors`, `--serve-lan`, `--no-governor`, `--no-acpi-fix` toggle the same way. | Toggling AUR on then installing matches `pithos install --enable-aur`; with it off (default) the AUR phase SKIPs, matching a stock install. |
| TUI-4 | **Individual check re-runs.** Any single one of the 24 checks (CLI §3) can be run alone from the TUI, through the same check code path as `pithos check`. | Running `gpu-memory` alone from the TUI returns the same result/exit code as `pithos check gpu-memory` on a converged box. |
| TUI-5 | **Live convergence status.** The TUI streams per-phase `OK/CHANGE/SKIP/WARN/FAIL` and the exit code / `REBOOT` state as they happen, always showing the one next action (Mitos contract). | On a fresh box, the TUI shows the `REBOOT` next-action after phase 1 and the final exit 0 after the post-reboot re-run, with no re-implementation of the convergence loop. |

### REQ-OPS: Opsis companion (outside iteration 1)

These bind the opt-in `tools/opsis-install.sh` and the offline payload. `pithos install` still never installs Opsis. Details are in the [Opsis hardware spec](https://github.com/BuboTheWise/Opsis/blob/main/docs/specs/amd-intel-support.md).

| ID | Requirement | AC |
|---|---|---|
| OPS-1 | Opsis on a BC-250 must not need ROCm, a patched kernel or an unlock (D14) to install. Rendering, if offered, uses the installed Vulkan driver. | `tools/opsis-install.sh` exits 0 on a stock BC-250. |
| OPS-2 | The Vulkan engine becomes the BC-250 default only after the Opsis trial records `go` (an 81-frame 832x480 clip in at most 1800 s that passes QA). Otherwise the board installs as `cpu-orchestrator`. | `opsis doctor --json` matches the recorded verdict. |
| OPS-3 | A render stays inside the memory freed by unloading Ollama (8.7 GiB ceiling, REQ-NOM). Opsis caps the engine at 8 GiB. | No OOM kill and no N.O.M.A.D. restart during one render in GUI mode. |
| OPS-4 | On non-BC-250 hosts the same command lets Opsis pick CUDA, ROCm 10 or Intel XPU. | `--dry-run` on each host class names the matching profile. |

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
| 9 | `pithos-gui` vs `pithos mode` vs `pithos-ollama-big.service` on the same port | `pithos toggle` in iteration 1; big service dropped; `pithos mode` is M2 |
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
| 22 | N.O.M.A.D. updater dropped, but no update path defined beyond `compose pull` | REQ-NUP (D13) |
| 23 | Governor in the spec, but nothing on what config it uses, on thermals, the ACPI fix or the CPU governor; INSTALL linked the archived ACPI repo | REQ-GOV GOV-1 to GOV-9 (D14); e-tho/bc250-acpi-fix |
| 24 | INSTALL's governor fallback ran the repo's `install.sh`, which installs `config.toml` with `set-method = "kernel"` | GOV-2: release tarball plus `default-config.toml` (`smu`) |
| 25 | ACPI fix opt-in (earlier draft of D14) | Default on, with `--no-acpi-fix` (owner decision) |
| 26 | "`paru` from the CachyOS repo" and "AUR builds run as `--user`" with `paru -S`: CachyOS no longer installs paru (installer 26.06), and paru running as the user calls `sudo` interactively, which fails without a TTY | REQ-AUR (D15): helper detect/bootstrap, builds as the invoking non-root user (no dedicated account), makepkg + `pacman -U`; AUR access is opt-in, off by default (`--enable-aur`) |

## 7. Build order (epics and stories for the board)

Arrows are dependencies. Stories in the same epic can usually run in parallel after the first one.

- **A. Framework** (blocks everything)
  - A1 `pithos` entry point and subcommands, flag/config parsing, `--print-config`, exit codes; delete the old `bin/pithos install` stub
  - A2 Step engine (detect, compare, apply, verify), output format, `--dry-run`
  - A3 Logging, `state.json`, lock, reboot boundary (exit 3), `--reboot`
  - A4 Atomic writes, manifest, backups
  - A5 bats harness, shellcheck CI, Arch container dry-run job, OPSEC grep job, N.O.M.A.D. compose diff job (only the changes listed in nomad/README)
- **B. Preflight and system** (after A): B1 preflight, B2 repo packages, B7 AUR access (REQ-AUR: helper detection and bootstrap, build user, the build-and-install function with checksum policy), B3 kernel-param token editor + Limine + GRUB + sdboot, B4 TTM files, B5 swap, B6 groups
- **C. Governor and power** (after B2, B7): C1 install, conflict handling, config ownership and the 700 mV guard (GOV-1 to GOV-4, GOV-9); C2 the ACPI fix (default) with the mkinitcpio hook and reboot boundary (GOV-7, GOV-8, after B3); C3 thermal check and the hardware run on both boards (GOV-5, GOV-6)
- **D. Ollama** (after B2): D1 package, drop-in, warm-up unit; D2 model pulls
- **E. N.O.M.A.D.** (after B2): E1 Docker plus mount drop-in; E2 deploy `nomad/compose.yml` with persistent secrets, profiles and the CI diff check; E3 content disk (detect extra non-OS disks and existing mounts such as `/data`, never format, opt-in `--data-dir`; NOM-4, NOM-9 to NOM-11); E4 scripted remote Ollama (NOM-5, after D1 and F1); E5 runtime-container limits and the hardware budget run (NOM-6, NOM-8); E6 the update path: pull/recreate, MySQL dump gate, upstream resync report, app updates through the admin API, image retention, hold (NUP-1 to NUP-8, after E2 and E4)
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
- **N.O.M.A.D. schema migrations** run automatically when a new admin image starts, and can't be undone except by restoring the NUP-2 dump. That's why the dump gates every admin or mysql image change.
- **AUR trust:** an AUR PKGBUILD is code from the internet that runs at build time. Mitigations: the build runs as the invoking logged-in user (never root), mandatory checksums, logged PKGBUILD hashes, and only the packages Pithos lists. The build user has their own privileges, but a malicious PKGBUILD still produces the package that root installs. Pithos installs very few AUR packages (governor, optional sensors) for that reason.
- **ACPI fix default on:** it changes the initramfs on every box. If a modded BIOS already injects similar tables that cpufreq doesn't detect, they can clash. The tables fail to load (boot continues) and `pithos check cpu-power` WARNs; `--no-acpi-fix` plus a re-run removes them.
- **Governor and GPU resets:** community docs report that a GPU crash while the governor is running can leave a black screen that needs a hard reboot. It's rare at stock clocks; GOV-6 watches for ring timeouts. Headless Pithos boxes can still be reached over ssh.
- **Unpinned updates** can break things. That is D1 by design. Mitigations: `pithos check` after every update, and the pacman-cache rollback note in CLI-SPEC §7 (for example llama.cpp issue 33369 on Vulkan).
- **Ollama MTP drafting on Vulkan/gfx1013** is untested. It only matters if a `-mtp` model tag is adopted (MODELS.md).
- **Opsis video on BC-250** is unproven. Stock ROCm lacks `gfx1013`, and community reports call Vulkan video very slow. The video weights (about 9.2 GB) exceed the Ollama ceiling, so the engine relies on its own memory fitting. The trial in the [Opsis hardware spec](https://github.com/BuboTheWise/Opsis/blob/main/docs/specs/amd-intel-support.md) decides it.
