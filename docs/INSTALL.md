# Install Guide for Pithos BC-250

Prerequisites are covered in [HARDWARE.md](HARDWARE.md): assemble the box, connect the lid monitor, and check that the BC-250 boots from USB.

> **Non-BC-250 hardware (auto-detected):** The AMD BC-250 is the reference low-cost Pithos platform, but `pithos install` and the offline image are designed to auto-detect whether the host is a BC-250 (`gfx1013` / Cyan Skillfish). On generic x86_64 machines that meet basic minimum requirements (64-bit Linux, `>= 16 GB` RAM recommended, `>= 64 GB` free disk), the installer cleanly skips BC-250-only hardware steps (Step 0 UMA BIOS, TTM/GTT kernel params, `cyan-skillfish-governor-smu`, and BC-250 ACPI tables) instead of failing, selects the matching Ollama backend (CUDA, ROCm, Vulkan, or CPU), and completes the full Pithos install.

**Supported OS: CachyOS x86_64 (latest).** It ships a current kernel and Mesa/Vulkan drivers, so no backports are needed. Plain Arch should behave the same but isn't tested. Debian/Ubuntu is a **best-effort, untested** appendix at the end of this guide.

---

## Primary install path

```fish
sudo pithos install
```

This is the primary install path for Pithos. It automates every phase from preflight to summary (CLI-SPEC §2). Re-running `pithos install` is how you update (CLI-SPEC §2.1).

### Options

| Flag | Default | Meaning |
|---|---|---|
| `--dry-run` / `--plan` | off | Detect and print the plan; write nothing |
| `--model <tag>` | `qwen3.5:9b` | Chat model for Ollama warm-up and Hermes |
| `--server-model <tag>` | empty | Extra model for headless mode only |
| `--no-model` | pull | Skip model pulls |
| `--serve-lan` | `local` | Let LAN clients reach Ollama on 11434 |
| `--lan-cidr <cidr>` | auto | LAN range for `--serve-lan` |
| `--no-nomad` | install | Skip Project N.O.M.A.D. |
| `--nomad-logs` | off | Dozzle log viewer (port 9999) |
| `--nomad-diskinfo` | off | Disk-collector for Settings panel |
| `--nomad-hold` | off | Freeze N.O.M.A.D. images (no pull, no recreate) |
| `--no-nomad-app-updates` | update | Skip app updates through N.O.M.A.D. API |
| `--content-disk <path>` | none | Existing filesystem mounted at `/opt/project-nomad/storage` |
| `--data-dir <path>` | none | Opt-in data drive for models + N.O.M.A.D. |
| `--no-hermes` | install | Skip Hermes |
| `--hermes-profile <name>` | `oracle` | Hermes profile to configure |
| `--user <name>` | `$SUDO_USER` | Desktop/Hermes user |
| `--gui` / `--headless` | keep current | Default boot target |
| `--no-governor` | install | Skip GPU governor (§2.7) |
| `--enable-aur` | off | Enable AUR access (community repo, opt-in): AUR helper + AUR packages like the GPU governor. A default install SKIPs all AUR phases |
| `--no-acpi-fix` | install | Skip ACPI fix |
| `--with-sensors` | off | Install `nct6687d-dkms-git` |
| `--reboot` | off | Reboot automatically |
| `--force` | off | Re-apply every file |
| `--untested-debian` | off | Allow Debian/Ubuntu path |

`--print-config` prints effective values and exits 0.

### Exit codes

| Code | Meaning |
|---|---|
| 0 | Converged. Nothing left to do. (`--dry-run`: nothing would change.) |
| 1 | Usage error (bad flag) |
| 2 | Preflight failed (wrong OS, wrong hardware, no network, disk full, …). Nothing changed. |
| 3 | **Reboot required.** Reboot, then re-run. |
| 4 | Another `pithos install/uninstall/toggle` holds the lock. |
| 10 | `--dry-run` only: changes are pending. |
| 20-29 | A phase failed (20 + phase number). Safe to re-run. |

See [CLI-SPEC §2](CLI-SPEC.md#2-pithos-install) for the full contract.

---

## Phases covered by `pithos install`

`pithos install` runs 9 phases in order. Each detects the live state, compares with the desired state, applies only the difference, and verifies. A converged phase prints `OK` and does nothing.

| Phase | What |
|---|---|
| 0 | Preflight (platform, hardware, bootloader, disk, network, firewall) |
| 1 | System: `pacman -Syu`, kernel parameters (ttm, gttsize), AUR access (opt-in, `--enable-aur`), swap, groups |
| 2 | GPU governor (`cyan-skillfish-governor-smu`, requires AUR), ACPI fix |
| 3 | Ollama Vulkan + drop-in + warm-up |
| 4 | Models (pull) |
| 5 | Project N.O.M.A.D. (compose, secrets, remote-Ollama, updates) |
| 6 | Firewall (ufw rules for Docker subnets and LAN) |
| 7 | Hermes (install, profile config, verify) |
| 8 | Summary (print what changed, WARNs, next steps) |

Skip individual phases with `--no-governor` / `--no-acpi-fix` / `--no-nomad` / `--no-hermes`. The AUR (governor, sensors, and any AUR packages) is a community repo and **opt-in**: a default install SKIPs it; pass `--enable-aur` to include it.

---

## Manual steps (not automated by the installer)

### Step 0: BIOS

Set the 512 MB UMA carve-out, IOMMU off, Secure Boot off, UEFI boot. Full procedure, including how to make the UMA option appear and how to set it without the BIOS menu: [BC250-GPU-MEMORY §1](hardware/BC250-GPU-MEMORY.md#1-bios-512-mb-uma-carve-out).

### Step 1: Install CachyOS (or Arch)

#### Boot from USB → choose CachyOS installer

Keep the default kernel. For the boot manager, keep the CachyOS default, **Limine**: it's the Pithos preference, and a second BC-250 runs it without trouble. **GRUB** is also supported (the reference unit uses it, only because it was switched to GRUB while troubleshooting). `pithos install` detects either one. The mode switch only stops the GUI (`graphical.target`); it does the same thing on either bootloader. Kernel-parameter details: [BC250-GPU-MEMORY §2-3](hardware/BC250-GPU-MEMORY.md#2-kernel-parameters-tested).

#### Partition table

| Mount point | Size | Type | Notes |
|---|---|---|---|
| `/boot/efi` | 512 MiB | EFI System | UEFI boot |
| `/` | ≥ 64 GiB | Linux x86-64 | Root partition |
| `[SWAP]` | ≥ 16 GiB | Linux swap | On NVMe (not the content disk) |

#### User + packages

Create a normal user with sudo. Enable `networkmanager` and `bluetooth`. Install **without a desktop** (choose "No Desktop" in the installer): the box defaults to headless server mode, and step 9 adds a light XFCE desktop if you want one.

### Step 9: Desktop vs server

```fish
# Headless — saves about 1 GB of RAM and is required for the 35B-A3B model:
sudo systemctl set-default multi-user.target

# Desktop:
sudo pacman -S xfce4 xfce4-goodies   # or your preferred DE
sudo systemctl set-default graphical.target
```

Switching modes only changes the systemd target: `graphical.target` for the desktop, `multi-user.target` with the GUI stopped. It does not depend on Limine or GRUB. `pithos toggle` (CLI-SPEC §4) switches between the two at runtime, unloading and loading the right models: `sudo pithos toggle headless` / `sudo pithos toggle gui`.

### Manual GPU memory tuning (optional override)

`pithos install` writes `/etc/modprobe.d/ttm-gpu-memory.conf` and `/etc/tmpfiles.d/gpu-ttm-memory.conf` with `ttm.pages_limit=3959290 page_pool_size=3959290`. If you prefer to set them manually:

```sh
echo "options ttm pages_limit=3959290 page_pool_size=3959290" | sudo tee /etc/modprobe.d/ttm-gpu-memory.conf

printf 'w /sys/module/ttm/parameters/pages_limit - - - - 3959290\n\
w /sys/module/ttm/parameters/page_pool_size - - - - 3959290\n' | sudo tee /etc/tmpfiles.d/gpu-ttm-memory.conf

# Apply immediately without reboot:
sudo systemd-tmpfiles --create
```

Verify after reboot (check `/proc/cmdline` — params there are applied before tmpfiles.d; tmpfiles.d wins if both exist):

```sh
cat /sys/module/ttm/parameters/pages_limit        # should be 3959290
cat /sys/class/drm/card*/device/mem_info_gtt_total  # should be 16217251840 (~15466 MiB)
```

### Manual Ollama drop-in (optional override)

`pithos install` writes `/etc/systemd/system/ollama.service.d/10-pithos.conf`. If you prefer to set it manually:

```fish
sudo mkdir -p /etc/systemd/system/ollama.service.d
sudo $EDITOR /etc/systemd/system/ollama.service.d/10-pithos.conf
```

Put the Pithos settings in that **drop-in**. Don't edit the packaged unit, which pacman replaces on updates:

```ini
[Service]
Environment="OLLAMA_VULKAN=1"
Environment="OLLAMA_IGPU_ENABLE=1"
Environment="OLLAMA_HOST=127.0.0.1:11434"
Environment="OLLAMA_CONTEXT_LENGTH=65536"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_MAX_LOADED_MODELS=2"
Environment="OLLAMA_KEEP_ALIVE=-1"
Environment="OLLAMA_NO_CLOUD=1"
AmbientCapabilities=CAP_PERFMON
ManagedOOMMemoryPressure=auto
ManagedOOMSwap=auto
OOMScoreAdjust=-500
```

```fish
sudo systemctl daemon-reload
sudo systemctl enable --now ollama
```

- `KEEP_ALIVE=-1`: the model stays loaded until something deliberately unloads it. That way it never has to reload into memory the desktop has since taken, which would drop it below 100% GPU. Reasoning: [CLI-SPEC §2.5](CLI-SPEC.md#25-keep-alive-decision).
- `KV_CACHE_TYPE=q8_0` (needs `FLASH_ATTENTION=1`): halves KV memory. Don't use `q4_0`, which can break models with few KV heads.
- `MAX_LOADED_MODELS=2`: the chat model plus N.O.M.A.D.'s embedding model.
- `NUM_PARALLEL=1`: one request at a time (no benefit on one GPU).
- `AmbientCapabilities=CAP_PERFMON` lets Vulkan report real free VRAM. It replaces `setcap`, which a package update would wipe.
- **Firewall:** CachyOS ships **ufw** on (deny incoming). Leave it on. With `OLLAMA_HOST=127.0.0.1` only this box can reach Ollama. For N.O.M.A.D. (Docker) or other LAN machines, set `OLLAMA_HOST=0.0.0.0:11434` and open the port only to those ranges, for example:
  ```fish
  # Docker subnets only (run after step 5 has created project-nomad_default):
  for net in bridge project-nomad_default
      for cidr in (sudo docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{end}}' $net | string split -n ' ')
          sudo ufw allow from $cidr to any port 11434 proto tcp comment pithos
      end
  end
  sudo ufw allow from 192.168.1.0/24 to any port 11434 proto tcp comment pithos  # your LAN, only if you want LAN clients
  ```
  Docker-published ports (N.O.M.A.D. 8080, Kiwix 8090, Qdrant 6333/6334, and 9999 if you enable the log viewer) **bypass ufw**. See [CLI-SPEC §2.4](CLI-SPEC.md#24-network-exposure-and-firewall).

Pull the tested default model. Exactly two models are on the tested list; everything else in [MODELS.md](MODELS.md) is untested. Archive the GGUF from Hugging Face if you do not want to depend on Ollama's registry (commands in MODELS.md).

```sh
ollama pull qwen3.5:9b
```

Optional, **headless server mode only** (no desktop running): the other tested model.

```sh
ollama pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M
```

### Manual GPU governor and ACPI fix (optional override)

`pithos install` installs the GPU governor and ACPI fix **when AUR is enabled** (`--enable-aur`; the governor is AUR-only and AUR access is off by default). Manual steps follow for those who want to set them by hand (opt out of the installer's automated steps with `--no-governor` / `--no-acpi-fix`).

**GPU governor.** Without one the GPU sits at a fixed 1500 MHz. `cyan-skillfish-governor-smu` idles it at 1000 MHz and ramps it to 1850 MHz under load. It throttles at 85 °C, recovers at 75 °C, and needs no kernel patch. It's in the AUR only.

```fish
paru -S --needed cyan-skillfish-governor-smu     # or: yay -S --needed …
# Only one GPU governor may run:
for u in oberon-governor cyan-skillfish-governor cyan-skillfish-governor-tt
    systemctl is-active -q $u; and sudo systemctl disable --now $u
end
sudo systemctl enable --now cyan-skillfish-governor-smu
```

- Keep the shipped `/etc/cyan-skillfish-governor-smu/config.toml`. **Never set a voltage below 700 mV.** If you build from source, don't keep the repo's `config.toml` (it has `set-method = "kernel"`); use `default-config.toml`.
- Don't undervolt or overclock with Pithos. If the GPU runs hot, fix the cooling first, then lower `[frequency-range] max` (for example to 1500) and run `sudo systemctl restart cyan-skillfish-governor-smu`.

**Items never automated (D14).** The following advanced GPU behaviors are **user-configured at runtime**, never attempted by any `pithos` step or check:
- **Undervolt / voltage curve tuning.** Adjusting the GPU voltage/frequency relationship beyond the shipped floor is a manual configuration; Pithos does not generate, apply, or verify custom voltage curves.
- **Clocks above the shipped top point (2000 MHz).** Running frequencies higher than the installed firmware's maximum is unsupported and must be set manually if attempted.
- **CU / core unlocks.** Enabling compute units or core functionality beyond what the firmware provides requires manual BIOS/UEFI or kernel-level intervention; Pithos does not enable or verify such unlocks.
- **Third-party BC‑250 kernels.** Using custom kernels from other projects (including BC‑250 based variants) is outside Pithos's scope and must be explicitly selected by the user.

```fish
systemctl status cyan-skillfish-governor-smu
cat /sys/class/drm/card*/device/pp_dpm_sclk     # ~1000 MHz idle, higher under load
cat /sys/class/drm/card*/device/hwmon/hwmon*/temp1_input   # GPU edge, millidegrees C
```

**CPU C/P-state ACPI fix.** It gives the CPU idle states and frequency scaling, which lowers idle power and heat. Inference speed doesn't change. Use [e-tho/bc250-acpi-fix](https://github.com/e-tho/bc250-acpi-fix) (the older `bc250-collective` repo is archived). The same steps work on Limine and GRUB, because the tables live in the initramfs. Skip this if `/sys/devices/system/cpu/cpu0/cpufreq/scaling_driver` already exists (your BIOS provides the tables).

```fish
sudo mkdir -p /etc/initcpio/acpi_override
sudo rm -f /etc/initcpio/acpi_override/SSDT-*.aml          # duplicates fail to load
for t in SSDT-CPU SSDT-PST SSDT-STUBS
    sudo curl -fsSLo /etc/initcpio/acpi_override/$t.aml https://github.com/e-tho/bc250-acpi-fix/releases/latest/download/$t.aml
end
sudo sed -i '/^HOOKS=/ { /acpi_override/! s/microcode/& acpi_override/ }' /etc/mkinitcpio.conf
if test -e /etc/default/limine; sudo limine-mkinitcpio; else; sudo mkinitcpio -P; end
sudo reboot
# After the reboot:
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_available_frequencies   # 8 steps, 800000 to 3200000
```

---

## Swap (optional manual)

`pithos install` creates a 16 GiB swapfile if none exists. On a btrfs root (the CachyOS default) `fallocate` swapfiles don't work; use `sudo btrfs subvolume create /swap; sudo btrfs filesystem mkswapfile --size 16g /swap/swapfile` instead.

```sh
sudo fallocate -l 16G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon -p 10 /swapfile
echo '/swapfile none swap sw,pri=10 0 0' | sudo tee -a /etc/fstab
```

**Practical ceiling: about 13 GiB for model plus KV cache** (16 GB physical, shared with the CPU).

---

## Project N.O.M.A.D. (manual steps)

`pithos install` deploys Project N.O.M.A.D. automatically. The compose file is a **Pithos-maintained copy** of upstream's: [`nomad/compose.yml`](../nomad/compose.yml). Upstream's `install_nomad.sh` won't run on CachyOS: it exits unless `/etc/debian_version` exists, and it uses `apt-get`. The Pithos copy runs only admin, MySQL (tuned) and Redis. It drops the self-updater, makes the log viewer and disk-collector optional, and puts a memory limit on every container. [`nomad/README.md`](../nomad/README.md) has the service audit and the diff, and REQ-NOM in [INSTALLER-REQUIREMENTS](INSTALLER-REQUIREMENTS.md) has the memory budget.

> **The management UI is user-configured at runtime.** `pithos install` deploys N.O.M.A.D. — including the admin web UI at `:8080` — but never drives its first-run setup. Admin account, content selection, and app installation happen in the browser. The only scripted touchpoints are the remote-Ollama URL (item 3) and the runtime-container memory limits; there is no step or check that fails for an unconfigured UI.

> **Moving an existing N.O.M.A.D. data set is a manual, runtime operation.** `pithos install` creates the storage directory, points the compose file at it, and never deletes it (NOM-2) — but it does not copy or move an existing install's content library or MySQL database. To move N.O.M.A.D. data (onto a new data drive or between boxes): stop the containers, take a `mysqldump` of the database (the NUP-2 reference command), copy the storage directory and the dump to the target, then re-point the new install at them. The installer never formats, partitions, or wipes a drive (NOM-4).

> **Runtime containers are user-configured at runtime.** The base deploy is exactly `nomad_admin`, `nomad_mysql`, `nomad_redis` (NOM-1). The app containers — `nomad_qdrant` (the AI Assistant's vector store), `nomad_kiwix_server` (offline content), or any Supply Depot app — are created in the browser when you install the app that needs them. `pithos` never creates them on its own: the scripted remote-Ollama setup (item 3) makes the admin install Qdrant as a side effect, and the item-3 `docker update` limits apply once the containers exist. App updates go through the admin's API (NUP-6). There is no step or check that fails for absent app containers.

> **The N.O.M.A.D. updater is user-configured at runtime.** The Pithos compose does not run upstream's `updater` sidecar — the base deploy is exactly `nomad_admin`, `nomad_mysql`, `nomad_redis` (NOM-1), and on a box that used the upstream stack the re-run's `--remove-orphans` removes `nomad_updater`, keeping its volume. Whether N.O.M.A.D. is updated — and rolled back — is your call at runtime: `pithos update` is the only update path and runs on every install/update unless you set `--nomad-hold`; app updates follow `--no-nomad-app-updates`; rollback is manual from the retained generation (NUP-7). There is no step or check that fails for the updater's absence — the `nomad` check verifies deployment only (services running, `:8080` answering).

The manual steps are:

1. **Content disk first.** Mount it by UUID at `/opt/project-nomad/storage`:
   ```
   UUID=<uuid>  /opt/project-nomad/storage  ext4  defaults,nofail  0 2
   ```
   Then run `sudo systemctl edit docker` and add:
   ```ini
   [Unit]
   RequiresMountsFor=/opt/project-nomad/storage
   ```

2. **Docker, secrets, compose** (fish, from the repo root):
   ```fish
   sudo pacman -S --needed docker docker-compose
   sudo systemctl enable --now docker
   sudo install -d -m 0755 /opt/project-nomad /opt/project-nomad/storage
   sudo install -m 0644 nomad/compose.yml /opt/project-nomad/compose.yml
   # Secrets: generate ONCE. Re-running this would lock you out of the existing database.
   if not sudo test -f /var/lib/pithos/nomad.env
       sudo install -d -m 0700 /var/lib/pithos
       printf 'NOMAD_APP_KEY=%s\nNOMAD_DB_PASSWORD=%s\nNOMAD_DB_ROOT_PASSWORD=%s\nNOMAD_URL=http://%s:8080\n' \
           (openssl rand -hex 24) (openssl rand -hex 24) (openssl rand -hex 24) (ip -4 route get 1.1.1.1 | string match -rg 'src (\S+)') \
           | sudo install -m 0600 /dev/stdin /var/lib/pithos/nomad.env
   end
   sudo docker compose -p project-nomad --env-file /var/lib/pithos/nomad.env -f /opt/project-nomad/compose.yml up -d
   ```
   Add `--profile logs` (Dozzle on 9999) or `--profile diskinfo` (disk panel) only if you want them.

3. **Point N.O.M.A.D. at the host Ollama.** First allow the Docker subnets to reach 11434 (step 5, `OLLAMA_HOST=0.0.0.0:11434`). Then, **before** you install the AI Assistant in the UI:
   ```fish
   curl -s http://127.0.0.1:8080/api/ollama/remote-status
   curl -s -X POST http://127.0.0.1:8080/api/ollama/configure-remote \
       -H 'Content-Type: application/json' -d '{"remoteUrl":"http://host.docker.internal:11434"}'
   ```
   The admin tests the URL, saves it, and installs Qdrant. `nomad_ollama` is never created. `host.docker.internal` comes from the admin's `extra_hosts: host-gateway`, so it keeps working when the box's LAN IP changes. (In the UI this is AI Assistant → remote Ollama.)
   - N.O.M.A.D.'s bundled AI Assistant uses `ollama/ollama:rocm` for AMD, but ROCm doesn't support gfx1013 so it would run **CPU-only**. Host Vulkan Ollama uses the GPU. Getting a Vulkan path into N.O.M.A.D.'s container setup is upstream work tracked in the [BACKLOG](BACKLOG.md).
   - N.O.M.A.D. needs `nomic-embed-text:v1.5` for search. It pulls it through the remote Ollama.
   - Cap the runtime containers once they exist: `sudo docker update --memory 768m --memory-swap 1536m nomad_qdrant` and `sudo docker update --memory 384m --memory-swap 768m nomad_kiwix_server`.

4. **N.O.M.A.D. has no authentication.** Keep it on the LAN and never port-forward it.
5. **Disk sizing (from N.O.M.A.D. FAQ):** full Wikipedia ≈ 95 GB (125 GB with pictures), Khan Academy ≈ 50 GB, state maps 2-3 GB each, N.O.M.A.D. itself ≈ 5 GB. A 2 TB+ content disk is comfortable **[EST]**.

---

## Sensors (optional)

[Fred78290/nct6687d](https://github.com/Fred78290/nct6687d) via DKMS, with `nct6683` blacklisted. No VRAM or VRM sensors — check the backplate temperature by touch or with an IR thermometer.

```sh
# CachyOS: from AUR (or `pithos install --enable-aur --with-sensors`)
paru -S nct6687d-dkms-git

# Arch manual: git clone + makepkg
git clone https://github.com/Fred78290/nct6687d.git
cd nct6687d && makepkg -si
```

Blacklist conflicting driver:

```sh
echo "blacklist nct6683" | sudo tee /etc/modprobe.d/blacklist-nct6683.conf
sudo mkinitcpio -P
```

---

## Optional 40-CU unlock

[duggasco/bc250-40cu-unlock](https://github.com/duggasco/bc250-40cu-unlock) (archived). It must be rebuilt after every kernel update (no DKMS). Running it on current kernels is **[UNVERIFIED]**. Do this only after everything else is stable.

---

## Opsis (optional video companion)

[Opsis](https://github.com/BuboTheWise/Opsis) (MIT) is the local AI video production companion in the BuboTheWise ecosystem, alongside [Melos](https://github.com/BuboTheWise/Melos), [Kryptos](https://github.com/BuboTheWise/Kryptos), [Pinax](https://github.com/BuboTheWise/Pinax) and [Polygraph](https://github.com/BuboTheWise/Polygraph). It does not replace a video engine: [WanGP](https://github.com/deepbeepmeep/Wan2GP) renders with Apache 2.0 **Wan 2.2** weights, and Opsis adds the deterministic pieces a small model can drive: a beat-locked storyboard (`shots.json`), automatic Ollama VRAM handoff, a shot QA retry loop, and an `ffmpeg` assembler that strips metadata.

**Opt-in only.** `pithos install` never installs Opsis, and a default Pithos install is unchanged. Install it as your normal user (not root):

```sh
tools/opsis-install.sh --list-profiles          # show detected GPUs and the profile Opsis would pick
tools/opsis-install.sh                         # clone Opsis, autodetect the GPU, run its ./bootstrap.sh
tools/opsis-install.sh --with-skill            # also copy the Opsis Hermes skill to ~/.hermes/skills/opsis/
tools/opsis-install.sh --profile bc250-16g      # force a profile
tools/opsis-install.sh --dry-run                # print what would happen; write nothing
```

The script clones `https://github.com/BuboTheWise/Opsis.git` into `~/.local/share/pithos/ecosystem/Opsis` (change with `--dir`), fast-forwards a clean checkout on later runs, skips the update if the checkout has local changes, and runs Opsis's own `./bootstrap.sh`. Extra bootstrap options can follow `--`, for example `tools/opsis-install.sh -- --skip-models`. It never touches `~/.hermes/hermes-agent`. By hand, the same steps are:

```sh
git clone https://github.com/BuboTheWise/Opsis.git ~/.local/share/pithos/ecosystem/Opsis
cd ~/.local/share/pithos/ecosystem/Opsis && ./bootstrap.sh
opsis doctor --json
```

`./bootstrap.sh` is a one-time setup. It links `opsis` into `~/.local/bin`, so later you just run `opsis ...` (make sure `~/.local/bin` is on `PATH`).

**GPU profiles.** `./bootstrap.sh` detects NVIDIA, discrete AMD ROCm, and the BC-250 (`gfx1013`, 16 GB unified memory), and picks the supported GPU with the most memory. On a BC-250 it selects **`bc250-16g`**: ROCm PyTorch, a conservative memory budget, and low-VRAM **Wan 2.2 TI2V-5B** defaults at 480p-704p. `opsis produce` unloads loaded Ollama models with `keep_alive: 0` before every render, so the video model gets the shared memory, and restores them afterward. On larger GPUs it scales up on its own to `nvidia-24g` or `amd-rocm-24g` (Wan 2.2 14B). Override the choice with `--profile <name>` or `--gpu <index>` on `bootstrap.sh`, `opsis doctor`, `opsis profiles` or `opsis produce`, which matters on a machine with two video cards.

**Personas, looks and previews.** Portable persona bundles (`--persona <name>`, `--look <preset>`, `opsis persona pull|import|list|show`) keep a character's face, never-list and named wardrobe looks consistent across shots, with per-shot overrides in `shots.json`. Before a full render, preview a few shots: `opsis produce shots.json --test` renders the first 3, `--test 1` renders the first one, and `--shots 001,010,027` renders only those shots, with the preview audio trimmed to match.

**Honest expectations.** A BC-250 / Pithos box can run the workflow end to end, but it is much slower than a discrete 24 GB GPU. Use it for short clips, 480p drafts, previews and unattended renders. A 24 GB GPU (for example an RTX 3090) renders full multi-minute 720p videos much faster. Opsis video rendering on a BC-250 is **[UNVERIFIED]** by a Pithos hardware report.

> **Known limit:** stock ROCm PyTorch has no `gfx1013` kernels, so `bc250-16g` cannot render on a stock BC-250 today. A Vulkan engine for BC-250, ROCm 10 wheels for discrete AMD and a ComfyUI path for Intel are planned in the [Opsis hardware spec](https://github.com/BuboTheWise/Opsis/blob/main/docs/specs/amd-intel-support.md).

**Offline / air-gapped installs.** Following the core philosophy of the offline installer / image-build pipeline, the deferred offline USB image pre-bundles and pre-bootstraps all bundled BuboTheWise companions (`Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`) at build time, with their offline wheelhouses, Hermes skills and baseline weights, so a 100% air-gapped install works out of the box. For Opsis the pre-bundled payload is: `BuboTheWise/Opsis`, the pinned WanGP checkout, an offline wheelhouse for `bc250-16g` (plus optional discrete GPU profiles), the Apache 2.0 Wan 2.2 weights (at minimum TI2V-5B for standalone 16 GB BC-250 boxes, with optional A14B FP8 and S2V packs for 24 GB+ GPUs), and cached persona bundles. See [OFFLINE-USB-IMAGE-SPEC §6.1.1](specs/OFFLINE-USB-IMAGE-SPEC.md), and §6.1.2 there for the planned Vulkan baseline.

---

## Verification

```sh
pithos check    # exit 0 = all checks passed
```

Or verify manually:

```sh
uname -r                                             # current kernel
vulkaninfo --summary | grep -i deviceName            # RADV GFX1013
cat /sys/module/ttm/parameters/pages_limit           # 3959290
cat /sys/class/drm/card*/device/mem_info_gtt_total   # 16217251840 (~15466 MiB)
systemctl status cyan-skillfish-governor-smu         # active (running)
journalctl -u ollama -b | grep 'inference compute'   # library=Vulkan
ollama ps                                            # 100% GPU
curl http://127.0.0.1:11434/v1/models                # model list
sudo ufw status verbose                              # active, deny (incoming)
docker ps                                            # nomad_* up, no running nomad_ollama
```

---

## Install via Hermes (`pithos-install` skill)

Prefer to let a local Hermes agent drive the install? The repo ships an idempotent
installer skill. Copy it from this repo into your Hermes skills directory, then ask
Hermes to "install pithos".

```bash
mkdir -p ~/.hermes/skills/pithos-install
cp /home/<user>/Pithos/skills/pithos-install/SKILL.md ~/.hermes/skills/pithos-install/SKILL.md
```

The skill lives at `~/.hermes/skills/pithos-install/SKILL.md` (resolved from
`$HERMES_HOME/skills/`). It will:

- Bootstrap the pithos CLI if missing (`cp ${PITHOS_REPO_PATH:-/home/<user>/Pithos}/bin/pithos /usr/local/bin/pithos`)
- Verify passwordless sudo before proceeding
- Run `sudo -n pithos install --no-hermes --yes`, logging to `/var/log/pithos/`
- Handle every exit code (0 converged, 2 preflight fail, 3 reboot required, 4 locked, 1-9 usage, 10 dry-run, 20-29 phase failures)
- On success, run `pithos check --json` to verify idempotency and final state
- Never modify `~/.hermes/hermes-agent`

Full contract and usage: [Hermes pithos-install Skill Spec](specs/hermes-install-skill.md).

---


## Toggle headless / gui

```fish
sudo pithos toggle headless    # stop desktop, free memory
sudo pithos toggle gui         # start desktop
pithos toggle status           # current mode, loaded models, free memory
```

See [CLI-SPEC §4](CLI-SPEC.md#4-pithos-toggle).

---

## Uninstall

```fish
sudo pithos uninstall --dry-run    # print what would be removed, nothing else
sudo pithos uninstall              # actually remove Pithos ownership
```

### Prerequisites

- Root access (`sudo`).
- A running `pithos` installation (the manifest in `/var/lib/pithos/state.json`).

### What it removes

- **AUR build directory.** The AUR build tree under the invoking user's home and any legacy `/var/lib/pithos/aur` (the built packages and the helper itself stay installed; no user is removed, since the installer never creates one).
- **Ollama drop-in.** `/etc/systemd/system/ollama.service.d/10-pithos.conf`, the warm-up unit (`pithos-ollama-warm.service`), and the params file (`/usr/local/share/pithos/params.env`).
- **Bootloader edits.** Token-aware removal of the three kernel parameters from Limine, GRUB, or systemd-boot. If the backed-up file differs, only the Pithos tokens are stripped; otherwise the original file is restored.
- **Initramfs.** The `acpi_override` hook token (and `SSDT-*.aml` tables) from `/etc/initcpio/acpi_override`, followed by a rebuild (`limine-mkinitcpio` or `mkinitcpio -P`). Sets `reboot_required` — exit code **3**.
- **Modprobe + tmpfiles.d.** `/etc/modprobe.d/ttm-gpu-memory.conf` and `/etc/tmpfiles.d/gpu-ttm-memory.conf`.
- **Ufw rules.** Pithos-tagged ufw rules and the `DOCKER-USER` block in `/etc/ufw/after.rules`.
- **Pithos directories.** `/usr/local/share/pithos` and `/etc/pithos` are deleted.
- **State, log, lock.** All three are cleaned.

### Data retention

Models, N.O.M.A.D. data, and the Hermes profile are **not removed** by default. To purge them, pass the matching flag:

| Flag | Removes |
|---|---|
| `--purge-models` | Ollama models (via `ollama rm`) |
| `--purge-nomad` | N.O.M.A.D. data directory and compose files |
| `--purge-hermes` | The configured Hermes profile |

### Expected behavior

- The first run removes everything described above and reports `0 changed` on the second run.
- Re-running `pithos uninstall` on a box where Pithos was already removed prints `0 changed` and exits 0.
- Packages installed by `pithos install` (e.g., `ollama-vulkan`, Docker, GPU governor) **remain installed** — you must `pacman -Rns` them manually if you want them gone.
- Exit codes are the same as `pithos install`: **0** (converged), **2** (preflight failed), **3** (reboot required), **4** (lock held), **1** (usage error).

### Before you uninstall

1. If you added a content disk or data disk specifically for Pithos, unmount and remove the corresponding `/etc/fstab` line.
2. If N.O.M.A.D. hosts content you want to keep, ensure you have a `mysqldump` backup and an external copy of the storage directory.
3. Verify you have SSH access or physical console ready — after reboot the kernel parameters and initramfs tables are gone, which may affect GPU memory and CPU power states.

### Manual cleanup (optional)

`pithos uninstall` does not uninstall the underlying packages. To fully reverse the install you may want to:

```fish
# Ollama (if no other use):
sudo systemctl stop ollama
sudo pacman -Rns ollama-vulkan ollama

# GPU governor:
sudo systemctl disable --now cyan-skillfish-governor-smu
sudo pacman -Rns cyan-skillfish-governor-smu

# Any other AUR or pacman packages the installer pulled:
sudo pacman -Rns <package-names>
```

---

## Gotchas

- The `ttm.pages_limit` value from `/proc/cmdline` is applied before tmpfiles.d runs. If both exist, **tmpfiles.d wins** — always check the live value after boot.
- N.O.M.A.D.'s `nomad_ollama` container should never exist. If it does, `docker rm -f nomad_ollama` and set the remote URL again.
- The remote Ollama URL is `http://host.docker.internal:11434` (not `localhost`, which inside the container means the container itself). Ollama must listen on `0.0.0.0` with the Docker-subnet ufw rule from step 5.
- After an `ollama` update, if speed drops or `ollama ps` stops showing 100% GPU, see the Vulkan regression note in [CLI-SPEC §7](CLI-SPEC.md#7-troubleshooting-notes).
- Suspend isn't documented as working on the BC-250. Leave it disabled for now.

---

## Appendix A: Debian / Ubuntu (best effort, UNTESTED)

**Best effort, untested.** No one has run this path end to end on a BC-250. Use the CachyOS steps above unless you have a reason not to. Debian installs use GRUB, which is supported; the recommended CachyOS bootloader is Limine. On Debian, follow steps 0, 2 (with `update-grub` instead of `grub-mkconfig`) and 4, and use these differences. The original full Debian guide is in the [archive](archive/INSTALL-DEBIAN13.md). The backports lines below are for Debian 13; Ubuntu has no `trixie-backports` and needs its own current Mesa source.

### OS + backports

```sh
# Debian 13 "trixie" or Ubuntu 24.04+
sudo apt update && sudo apt install -y curl wget vim

# **Mesa backports are mandatory** — stock Mesa leaves you with llvmpipe (CPU rendering):
echo "deb http://deb.debian.org/debian trixie-backports main" | sudo tee /etc/apt/sources.list.d/backports.list
sudo apt update
sudo apt install -y mesa-vulkan-drivers/trixie-backports libgl1-mesa-dri/trixie-backports
```

### GPU governor (manual .deb)

```sh
wget https://github.com/filippor/cyan-skillfish-governor/releases/download/v0.4.15/cyan-skillfish-governor-smu_0.4.15-1_amd64.deb
sudo apt install ./cyan-skillfish-governor-smu_0.4.15-1_amd64.deb
```

- The config file lives at `/etc/cyan-skillfish-governor-smu/config.toml`. **Never set minimum voltage below 700 mV.** Restart the service after edits.

### GPU memory (initramfs + update-initramfs)

Replace the `tmpfiles.d` step in this doc's Section 4 with:

```sh
# Same tmpfiles.d config — it works on Debian too
# But you must also rebuild initramfs for modprobe.d:
echo "options ttm pages_limit=3959290 page_pool_size=3959290" | sudo tee /etc/modprobe.d/ttm-gpu-memory.conf
printf 'w /sys/module/ttm/parameters/pages_limit - - - - 3959290\n\
w /sys/module/ttm/parameters/page_pool_size - - - - 3959290\n' | sudo tee /etc/tmpfiles.d/gpu-ttm-memory.conf

# Debian: rebuild initramfs to pick up modprobe config
sudo update-initramfs -u
```

### Swap (identical)

Same `fallocate`/`swapon`/`fstab` commands as Section 4.

### N.O.M.A.D. installer note

Upstream names Ubuntu 26.04/24.04 and Debian 12 as supported. **Debian 13 is expected to work but isn't on the list.** The installer checks for a Debian-based x86_64 system and uses get.docker.com for Docker installation.

### Kernel cmdline (if Debian)

If your distro doesn't provide `sdboot-manage`, edit `/etc/default/grub` and run:

```sh
sudo update-grub   # or sudo update-bootloader on some configs
```

Debian's approach is **untested** — the primary verified path is CachyOS per this doc. Keep a working Arch/CachyOS install as your fallback if you experiment with Debian.

### Standard local desktop tools (default on 128 GB+ desktop builds)

Desktop installs include the Tier 1 offline productivity suite documented in [LOCAL-TOOLS.md](LOCAL-TOOLS.md) (~4–6 GiB: LibreOffice, Okular + PDF Arranger, VLC/mpv, Tenacity/Audacity, GIMP + Inkscape + ImageMagick, KeePassXC, Geany/Helix, and archive/disk utilities). Together with CachyOS, the ~9B baseline LLM, Melos, and Opsis `TI2V-5B`, total disk use is ~52–70 GiB, leaving ample headroom on a minimal 128 GB SSD. Larger Tier 2+ packs (Kdenlive, FreeCAD, KiCad, SDR/radio, M8 security tools) remain opt-in for 256 GB+ drives.
