# Architecture

Pithos is built in layers. Each layer depends only on the ones below it, so each can be swapped, upstreamed or ported without touching the rest.

```
┌──────────────────────────────────────────────────────────────┐
│ 6. Clustering       llama.cpp RPC across 2-3 Pithos units (M4) │
├──────────────────────────────────────────────────────────────┤
│ 5. Mode switching   desktop / server / cluster targets (M2)  │
├──────────────────────────────────────────────────────────────┤
│ 4. Knowledge        Project N.O.M.A.D., stock installer (M3) │
│                     → AI Assistant uses host Ollama          │
├──────────────────────────────────────────────────────────────┤
│ 3. Inference        host-native Ollama + llama.cpp, Vulkan   │
├──────────────────────────────────────────────────────────────┤
│ 2. BC-250 enablement  current kernel/Mesa, ttm/GTT,          │
│                       GPU governor, sensors, (40-CU unlock)  │
├──────────────────────────────────────────────────────────────┤
│ 1. Base OS          CachyOS (Arch); Debian best effort       │
└──────────────────────────────────────────────────────────────┘
          hardware: Pithos clamshell cyberdeck (docs/HARDWARE.md)
```

## 1. Base OS

- **Supported:** CachyOS x86_64, installed with no desktop. It ships a current kernel and Mesa, which the gfx1013 GPU needs, with no backports. See [INSTALL](INSTALL.md).
- **Best effort, untested:** Debian 13 + `trixie-backports` (appendix in INSTALL, full old guide in the [archive](archive/INSTALL-DEBIAN13.md)).
- **Distro-independent by design.** Layers 2-6 are plain systemd units, config drop-ins and shell, with per-distro package lists kept in one place. Other distros arrive at [M6](ROADMAP.md). No snaps or PPAs.

## 2. BC-250 enablement

Everything needed to make the GPU usable:

| Piece | Why |
|---|---|
| Current kernel + Mesa (CachyOS) | Old Mesa (e.g. stock Debian trixie 25.0.7) can't drive gfx1013 with RADV; Debian needs backports |
| Kernel params `amdgpu.sg_display=0 ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466` | Display stability; 15466 MiB (~15.1 GiB) GTT ceiling — tested values, not the 16 GiB default, which is more than the OS can hand out after the 512 MB carve-out. The primary box currently runs driver defaults (`pages_limit`=8162647, `page_pool_size`=0; verified 2026-11-26) |
| modprobe.d + tmpfiles.d ttm settings, `mkinitcpio -P` | Makes the GTT size stick (tmpfiles.d wins last) |
| 16 GiB swapfile | Headroom when loading models |
| `cyan-skillfish-governor-smu` (AUR) | Without it the GPU is stuck at 1500 MHz |
| BIOS: 512 MB UMA, IOMMU off, Secure Boot off | Required memory layout; unsigned optional modules |
| Optional: nct6687d sensors, ACPI fix, 40-CU unlock | Monitoring and performance |

All of this is specific to the hardware and owned by Pithos. Where community projects already exist (the governor, bc250_memcfg, the ACPI fix), Pithos packages or references them instead of forking.

## 3. Inference

- **Host-native Ollama with the Vulkan backend**, running as a systemd service on `0.0.0.0:11434` and firewalled to the LAN and Docker bridges. Defaults: flash attention on, `q8_0` KV cache, keep-alive forever, up to 2 loaded models (chat + embeddings).
- **llama.cpp** built with `-DGGML_VULKAN=ON -DGGML_RPC=ON` for cluster mode and benchmarking ([build docs](https://github.com/ggml-org/llama.cpp/blob/master/docs/build.md)).
- Why on the host and not in a container: N.O.M.A.D.'s bundled AMD container is ROCm-based, and ROCm doesn't support gfx1013, so it runs on the CPU. The standard `ollama/ollama` Docker image does include Vulkan ([Ollama Docker docs](https://docs.ollama.com/docker)), so a containerized Vulkan path is possible later. That's a change for **N.O.M.A.D. upstream**, not for Pithos M1.

## 4. Knowledge: Project N.O.M.A.D.

- **M1 to M5: the stock upstream installer, unmodified** ([Crosstalk-Solutions/project-nomad](https://github.com/Crosstalk-Solutions/project-nomad)). Pithos adds nothing inside N.O.M.A.D. It only:
  1. prepares the content disk at `/opt/project-nomad/storage` (and makes Docker wait for that mount);
  2. runs the upstream `install_nomad.sh`;
  3. sets N.O.M.A.D.'s AI Assistant **remote Ollama URL** to `http://<LAN IP>:11434`, so N.O.M.A.D. stops its own `nomad_ollama` container.
- **N.O.M.A.D. has no authentication**, so Pithos keeps it on the LAN.
- **Open issue on CachyOS:** upstream `install_nomad.sh` only runs on Debian-based systems (it checks `/etc/debian_version` and uses `apt-get`). How Pithos runs it on CachyOS is undecided; see [INSTALL step 6](INSTALL.md#step-6-project-nomad-stock-upstream-installer). The preference is still an upstream fix, never a Pithos fork.

```
 browser ──► N.O.M.A.D. (Docker, :8080) ──► host Ollama (:11434, Vulkan) ──► BC-250 GPU
                  │                                   ▲
                  └── content disk                    └── other LAN clients (laptop, Home Assistant, ...)
                      /opt/project-nomad/storage
```

## 5. Mode switching

One box, three roles, picked at boot (and switchable later):

| Mode | systemd target | Runs | Stops |
|---|---|---|---|
| **Desktop** | `graphical.target` (XFCE) | Ollama with the small model, N.O.M.A.D., optional Steam | big model |
| **Server** | `pithos-server.target` | Ollama with the big model (`pithos-ollama-big.service`), N.O.M.A.D. | display manager |
| **Cluster** | `pithos-cluster.target` | `llama-server` (head) or `ggml-rpc-server` (worker) | Ollama (frees GPU memory) |

- Implemented as GRUB menu entries passing `systemd.unit=<target>`, plus a `pithos-mode` CLI that uses `grub-reboot` for one-shot switches and `systemctl isolate` where safe.
- Units and the CLI use the `pithos-` prefix (package name `pithos-os` or similar) to avoid clashing with the existing `pithos` package in Debian and Arch, an unrelated Pandora radio client.
- **Status:** design only (M2).

## 6. Clustering

Two or three identical Pithos clamshell units on a gigabit switch can pool memory to run models too big for one box.

```
 head box                                  worker boxes
 llama-server --rpc w1:50052,w2:50052 ◄──► ggml-rpc-server -H <cluster IP> -p 50052 -c
   :8081 (OpenAI-compatible API)
```

- Uses llama.cpp RPC ([tools/rpc README](https://github.com/ggml-org/llama.cpp/blob/master/tools/rpc/README.md)). `-c` enables the local tensor cache on workers.
- **Security:** upstream describes RPC as fragile and insecure. Bind it **only** to the dedicated cluster network or interface, never the general LAN or the internet.
- **Expectations:** clustering adds **capacity** (a bigger model or a higher-quality quant), not speed. Over gigabit Ethernet, generation is usually slower than one box running a model that fits. **[UNVERIFIED on BC-250]**
- Ollama is stopped on all cluster nodes. Clients use the head's `:8081` endpoint, and N.O.M.A.D. can keep using a single box's Ollama.
- **Status:** design only (M4).
- **Hermes sizing:** an older [clustering proposal](archive/PROPOSAL-optional-clustering-hermes-65k.md) (archived) targets a 2-box 27B Q4/Q5 at full 65k for agent workloads, with every box retaining full solo operation; backlog item 19.

## Clients and tiers

Laptops, phones and other machines reach a box through a browser or API. Bigger machines (e.g. an RTX 3090 desktop) can serve higher tiers and share the same [model archive](MODELS.md#the-archive).

## Image builder (later)

[M5](ROADMAP.md) wraps layers 1-3 (and the N.O.M.A.D. pre-seed) into a flashable CachyOS-based image, so a new box can be set up from a single USB stick, offline.
