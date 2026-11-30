# Install Guide for Pithos BC-250

Prerequisites are covered in [HARDWARE.md](HARDWARE.md): assemble the box, connect the lid monitor, and check that the BC-250 boots from USB.

**Supported OS: CachyOS x86_64 (latest).** It ships a current kernel and Mesa/Vulkan drivers, so no backports are needed. Plain Arch should behave the same but isn't tested. Debian/Ubuntu is a **best-effort, untested** appendix at the end of this guide.

> **Install by hand for now.** The `bin/pithos` commands described in [CLI-SPEC](CLI-SPEC.md) are still being built. Don't run `pithos install` on a real box yet; follow the steps below.

---

## Step 0: BIOS

Set the 512 MB UMA carve-out, IOMMU off, Secure Boot off, UEFI boot. Full procedure, including how to make the UMA option appear and how to set it without the BIOS menu: [BC250-GPU-MEMORY §1](hardware/BC250-GPU-MEMORY.md#1-bios-512-mb-uma-carve-out).

---

## Step 1: Install CachyOS (or Arch)

### Boot from USB → choose CachyOS installer

Keep the default kernel. The recommended bootloader is **Limine** (also the CachyOS installer default). **GRUB** is supported. The mode switch only stops the GUI (`graphical.target`); it does the same thing on either bootloader. Limine kernel-parameter steps are in [BC250-GPU-MEMORY §3.2](hardware/BC250-GPU-MEMORY.md#32-limine-cachyos). GRUB steps are in [§3.1](hardware/BC250-GPU-MEMORY.md#31-grub-used-on-the-reference-unit).

### Partition table

| Mount point | Size | Type | Notes |
|-------------|------|------|-------|
| `/boot/efi` | 512 MiB | EFI System | UEFI boot |
| `/` | ≥ 64 GiB | Linux x86-64 | Root partition |
| `[SWAP]` | ≥ 16 GiB | Linux swap | On NVMe (not the content disk) |

### User + packages

Create a normal user with sudo. Enable `networkmanager` and `bluetooth`. Install **without a desktop** (choose "No Desktop" in the installer): the box defaults to headless server mode, and step 9 adds a light XFCE desktop if you want one.

---

## Step 2: Kernel parameters

Add the three tested values to the kernel command line. **Keep every existing option** on the line (root, LUKS, `quiet`, and so on):

```
ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466
```

That gives the GPU a GTT ceiling of about 15 466 MiB (~15.1 GiB). `amdgpu.gttsize` is in MiB; a small value such as `14` would cap the GPU at 14 MiB.

### Limine (recommended)

```sh
# /etc/default/limine: append the three tokens inside KERNEL_CMDLINE[default]+="..."
sudo limine-update
```

### GRUB (supported)

```sh
# /etc/default/grub: append the three tokens inside GRUB_CMDLINE_LINUX_DEFAULT="..."
sudo grub-mkconfig -o /boot/grub/grub.cfg
```

systemd-boot (`/etc/sdboot-manage.conf`, then `sudo sdboot-manage gen`) is untested on Pithos. Full per-bootloader details: [BC250-GPU-MEMORY §2-3](hardware/BC250-GPU-MEMORY.md#2-kernel-parameters-tested).

Reboot and verify:

```sh
cat /proc/cmdline                     # all three tokens present
sudo dmesg | grep -i gtt              # about 15466M
```

---

## Step 3: GPU governor

The BC-250's APU needs a custom governor to unlock performance. An Arch Linux AUR package is available for the latest release.

```sh
# Install from AUR (requires paru or your preferred AUR helper):
paru -S cyan-skillfish-governor-smu

# Or build manually:
git clone https://github.com/filippor/cyan-skillfish-governor.git
cd cyan-skillfish-governor && git checkout smu
chmod +x scripts/install.sh
sudo ./scripts/install.sh  # installs binary, service, default config
```

**Never set minimum voltage below 700 mV in `/etc/cyan-skillfish-governor-smu/config.toml`.**

Check it's running:

```sh
systemctl status cyan-skillfish-governor-smu
cat /sys/class/drm/card*/device/pp_dpm_sclk  # * values should shift under load
```

Optional CPU C/P-state fix: [bc250-collective/bc250-acpi-fix](https://github.com/bc250-collective/bc250-acpi-fix).

---

## Step 4: Memory tuning + swap

### GPU memory limit (tmpfiles.d)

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

### Swap (16 GiB on NVMe)

```sh
sudo fallocate -l 16G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon -p 10 /swapfile
echo '/swapfile none swap sw,pri=10 0 0' | sudo tee -a /etc/fstab
```

**Practical ceiling: about 13 GiB for model plus KV cache** (16 GB physical, shared with the CPU).

---

## Step 5: Ollama on the host (Vulkan)

```sh
curl -fsSL https://ollama.com/install.sh | sh
sudo usermod -aG render,video ollama
sudo setcap cap_perfmon+ep /usr/local/bin/ollama   # lets Vulkan report real free VRAM
sudo systemctl edit ollama
```

Override (replaces the entire file via `sudo systemctl edit ollama --full`):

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

- `KEEP_ALIVE=24h` — models stay loaded for 24 hours, Hermes wakes on every turn so they rarely evict.
- `KV_CACHE_TYPE=q8_0` — use q8_0 KV cache; q4_0 can break models with few KV heads.
- `FLASH_ATTENTION=1` enables flash attention for faster inference.
- `NUM_PARALLEL=1` — single request per box (no benefit on one GPU).
- **Firewall (nftables):** allow ports 11434 (Ollama) and 8080 (N.O.M.A.D.) only from your LAN and Docker bridges (`172.16.0.0/12`). Ready-to-apply profile in this repo: [`nftables/pithos.nft`](../nftables/pithos.nft) — set the LAN interface name, then verify with `nft -c -f nftables/pithos.nft` and apply as root.

Pull the tested default model (see [MODELS.md](MODELS.md) for the full tested list):

```sh
ollama pull qwen3.5:9b
```

Optional, **headless server mode only** (no desktop running): the tested larger model.

```sh
ollama pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M
```

---

## Step 6: Project N.O.M.A.D. (stock upstream installer)

M1 uses the **unmodified upstream installer** from [Crosstalk-Solutions/project-nomad](https://github.com/Crosstalk-Solutions/project-nomad). See also the [official install guide](https://www.projectnomad.us/install).

> **[UNVERIFIED] on CachyOS: the stock installer refuses non-Debian systems.** As of 2026-11-30, upstream `install_nomad.sh` exits unless `/etc/debian_version` exists, and it installs dependencies with `apt-get`. So step 2 below fails on CachyOS as written. How Pithos runs N.O.M.A.D. on CachyOS (upstream Arch support, deploying its Docker Compose stack directly, or a Debian container/VM) is an **open decision**. Steps 1 and 3 still apply.

1. **Content disk first.** Mount it by UUID at `/opt/project-nomad/storage` *before* running the installer:
   ```
   UUID=<uuid>  /opt/project-nomad/storage  ext4  defaults,nofail  0 2
   ```
   Then run `sudo systemctl edit docker` and add:
   ```ini
   [Unit]
   RequiresMountsFor=/opt/project-nomad/storage
   ```

2. **Install (stock):**
   ```sh
   sudo pacman -S --noconfirm curl
   curl -fsSL https://raw.githubusercontent.com/Crosstalk-Solutions/project-nomad/refs/heads/main/install/install_nomad.sh -o install_nomad.sh
   less install_nomad.sh      # read it before running it
   sudo bash install_nomad.sh
   ```
   The installer checks for the system, installs Docker and sets up `/opt/project-nomad`. It detects the AMD GPU and plans a ROCm container — **ignore that**. The next step replaces it with the host Ollama.

3. **Point N.O.M.A.D. at the host Ollama.** Open `http://<box LAN IP>:8080` → Easy Setup (or AI Assistant settings). Choose remote/existing Ollama and enter **`http://<box LAN IP>:11434`**. Don't use `localhost` — inside the container that refers to itself. N.O.M.A.D. tests the URL, saves it, and stops its own `nomad_ollama` container.
   - N.O.M.A.D.'s bundled AI Assistant uses `ollama/ollama:rocm` for AMD, but ROCm doesn't support gfx1013 so it would run **CPU-only**. Host Vulkan Ollama uses the GPU. Getting a Vulkan path into N.O.M.A.D.'s container setup is upstream work tracked in the [BACKLOG](BACKLOG.md).
   - N.O.M.A.D. needs `nomic-embed-text:v1.5` for search — it pulls it through the remote Ollama.

4. **N.O.M.A.D. has no authentication.** Keep it on the LAN and never port-forward it.
5. **Disk sizing (from N.O.M.A.D. FAQ):** full Wikipedia ≈ 95 GB (125 GB with pictures), Khan Academy ≈ 50 GB, state maps 2-3 GB each, N.O.M.A.D. itself ≈ 5 GB. A 2 TB+ content disk is comfortable **[EST]**.

---

## Step 7: Sensors (optional)

[Fred78290/nct6687d](https://github.com/Fred78290/nct6687d) via DKMS, with `nct6683` blacklisted. No VRAM or VRM sensors — check the backplate temperature by touch or with an IR thermometer.

```sh
# CachyOS: from AUR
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

## Step 8: Optional 40-CU unlock

[duggasco/bc250-40cu-unlock](https://github.com/duggasco/bc250-40cu-unlock) (archived). It must be rebuilt after every kernel update (no DKMS). Running it on current kernels is **[UNVERIFIED]**. Do this only after everything else is stable.

---

## Step 9: Desktop vs server

```sh
# Server mode — saves about 1 GB of RAM:
sudo systemctl set-default multi-user.target

# Desktop mode:
sudo pacman -S xfce4 xfce4-goodies   # or your preferred DE
sudo systemctl set-default graphical.target
```

Switching modes only changes the systemd target: `graphical.target` for the desktop, `multi-user.target` with the GUI stopped. It does not depend on Limine or GRUB. M2 automates that switch. See [ARCHITECTURE](ARCHITECTURE.md#5-mode-switching).

---

## Step 10: Verification checklist

```sh
uname -r                                             # current kernel
vulkaninfo --summary | grep -i deviceName            # RADV GFX1013
cat /sys/module/ttm/parameters/pages_limit           # 3959290
cat /sys/class/drm/card*/device/mem_info_gtt_total   # 16217251840 (~15466 MiB)
systemctl status cyan-skillfish-governor-smu         # active (running)
journalctl -u ollama -b | grep 'inference compute'   # library=Vulkan
ollama ps                                            # 100% GPU
curl http://<LAN IP>:11434/v1/models                 # model list
docker ps                                            # nomad_* up, no running nomad_ollama
```

---

## Gotchas

- The `ttm.pages_limit` value from `/proc/cmdline` is applied before tmpfiles.d runs. If both exist, **tmpfiles.d wins** — always check the live value after boot.
- Don't let N.O.M.A.D.'s `nomad_ollama` container and host Ollama both bind port 11434.
- The remote Ollama URL must use the box's LAN IP (not `localhost`).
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
