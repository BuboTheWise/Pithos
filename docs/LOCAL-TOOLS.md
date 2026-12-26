# Local Desktop & Utility Tools by Disk Size

Pithos is meant to be a useful everyday computer, not only an AI box. This catalog lists the **standard** and **optional** local desktop and utility tools a Pithos box can carry, grouped into tiers by **target disk size**. Everything here is offline-first: it runs with no internet, no account, and no cloud or telemetry dependency, and it can be bundled on the signed offline USB ([OFFLINE-USB-IMAGE-SPEC](specs/OFFLINE-USB-IMAGE-SPEC.md)).

Package names target **Arch Linux / CachyOS** (the reference distro). Sizes are approximate installed footprints **[EST]** and should be measured on a real build before they are relied on.

## Disk-size baseline

- A **minimal Pithos box has a 128 GB SSD**. That is the baseline this catalog plans around.
- **Tier 1 (Standard Essentials)** is sized to fit cleanly on a **128 GB SSD** alongside the OS, the desktop, the Ollama ~9B model, and core Pithos (Hermes, N.O.M.A.D., companions).
- **Tier 2+ (Optional Expanded Packs)** target **256 GB / 512 GB+ SSDs**, or external storage such as a USB drive or the swappable `PITHOS-MODELS` partition.
- The 64 GB offline USB tier in the image spec is a *media* size for the installer stick, not the target disk of the installed box. A 64 GB stick can still carry the Tier 1 package set in its local package cache.

## Rough space budget on a 128 GB SSD

| Item | Approx. size |
|---|---|
| Usable space on a 128 GB SSD | ~119 GB |
| CachyOS base + XFCE + Mesa/Vulkan + Docker + base tools (includes LibreOffice in the offline payload) | 13–17 GB [EST] |
| Ollama + abliterated ~9B baseline + `nomic-embed-text` | ~8 GB [EST] |
| Hermes, N.O.M.A.D. images, Pithos repo and companion bundles | ~5–8 GB [EST] |
| Optional compact Kiwix starter ZIM pack | ~10–25 GB |
| **Tier 1 Standard Essentials (added tools beyond LibreOffice)** | **~3–6 GB [EST]** |
| Free headroom for user files, models, and updates | remainder |

Tier 1 is small next to the OS, models, and library, so it fits the 128 GB baseline with room to spare. Large Kiwix archives (for example full English Wikipedia, ~55 GB) are what actually compete for space on 128 GB, which is why they belong to the larger tiers.

## Tier 0: Minimal (headless / server mode)

For headless server-mode boxes, or when `--tools minimal` is chosen. Command-line only, well under 1 GB [EST]:

- `poppler` (`pdftotext`, `pdfinfo`, `pdfseparate`, `pdfunite`)
- `ffmpeg`, `imagemagick`, `7zip`, `zstd`
- `btop`, `git`, `curl`, a terminal editor (`helix` or `nano`)
- `age`, `minisign`

## Tier 1: Standard Essentials (128 GB SSD baseline, desktop builds)

Installed by default on desktop builds of a 128 GB box. Total added footprint roughly **3–6 GB [EST]** beyond the base desktop (LibreOffice is already part of the offline desktop payload).

| Category | Tool(s) | Arch / CachyOS package(s) | Purpose |
|---|---|---|---|
| Office & documents | **LibreOffice** (Writer, Calc, Impress) | `libreoffice-fresh` | Word processing, spreadsheets, presentations; opens and saves common office formats offline |
| PDF viewer & editor | **Okular** | `okular` | View, annotate, highlight, and fill PDF forms |
| PDF viewer & editor | **PDF Arranger** + `poppler` | `pdfarranger`, `poppler` | Merge, split, reorder, rotate, crop, and extract PDF pages |
| Media & MP3 player | **VLC** | `vlc` | Audio/video playback, playlists, local MP3/FLAC/video files, discs and streams on the LAN |
| Media & MP3 player | **mpv** | `mpv` | Lightweight keyboard-driven audio/video player, good on low-power boxes |
| Audio editing | **Tenacity** (preferred) or **Audacity** | `tenacity` (AUR) or `audacity` | Record and edit audio; Tenacity is the telemetry-free Audacity fork and is preferred |
| Image viewing & editing | **GIMP** | `gimp` | Photo and image editing |
| Image viewing & editing | **Inkscape** | `inkscape` | Vector graphics (SVG): logos, diagrams, signs, and print layouts, alongside LibreOffice and GIMP |
| Image viewing & editing | **ImageMagick** | `imagemagick` | Scriptable batch convert, resize, and inspect images from the CLI or by agents |
| Security & passwords | **KeePassXC** | `keepassxc` | Offline encrypted password vault (KDBX file stays on the box) |
| Security & passwords | `age`, `minisign` | `age`, `minisign` | Simple file encryption and signature verification (also used by the offline image verifier) |
| Text / code | **Geany** | `geany` | Light graphical text and code editor |
| Text / code | **Helix** | `helix` | Modern terminal editor with no configuration required |
| Text / code (optional in Tier 1) | **VSCodium** | `vscodium-bin` (AUR) | Telemetry-free VS Code build, for users who want a full IDE; larger (~0.4 GB [EST]) |
| Archives | `7zip`, `zstd` | `7zip`, `zstd` | Create and extract zip, 7z, tar, and zstd archives |
| Disks & system | **GParted** | `gparted` | Graphical partition editor for USB sticks and disks |
| Disks & system | **btop** | `btop` | Resource monitor (CPU, memory, GPU, disk, network) |

Tier 1 rules:

- Prefer the telemetry-free option when there is a choice (Tenacity over Audacity, VSCodium over VS Code).
- No tool in Tier 1 may require an online account or phone home. Disable update checks and crash reporting where a tool offers the setting.
- Tier 1 must not change the 16 GB memory budget of the AI stack: these are ordinary desktop apps that run only when opened.

## Tier 2+: Optional Expanded Packs (256 GB / 512 GB+ SSDs or external storage)

Opt-in packs for larger disks, workstation builds, or specialty roles. Each pack can be installed on its own.

### Creative & Media Pack

| Tool | Package | Purpose |
|---|---|---|
| **Kdenlive** | `kdenlive` | Non-linear video editing |
| **Blender** | `blender` | 3D modeling, animation, and video editing |
| **Melos** | companion repo [BuboTheWise/Melos](https://github.com/BuboTheWise/Melos) | Local AI music creation (opt-in module) |
| **Opsis** | companion repo [BuboTheWise/Opsis](https://github.com/BuboTheWise/Opsis) | Local AI video creation (opt-in module) |

Inkscape is part of Tier 1, so it is already installed on the 128 GB baseline.

Approx. **2–4 GB [EST]** for the apps, not counting Melos/Opsis model weights, which are tiered separately on the `PITHOS-MODELS` partition.

### Maker & Engineering Pack

| Tool | Package | Purpose |
|---|---|---|
| **FreeCAD** | `freecad` | Parametric 3D CAD |
| **OpenSCAD** | `openscad` | Code-driven 3D CAD, easy for agents to generate |
| **KiCad** | `kicad`, `kicad-library` | Electronics schematic and PCB design |
| **OrcaSlicer** | `orca-slicer` (AUR) | 3D-printer slicing |

Approx. **4–8 GB [EST]**, mostly KiCad libraries.

### Radio & Field Comms Pack

| Tool | Package | Purpose |
|---|---|---|
| **SDR++** | `sdrpp` (AUR) | Software-defined radio receiver |
| **Direwolf** | `direwolf` (AUR) | Packet radio / APRS TNC |
| **JS8Call** | `js8call` (AUR) | Weak-signal keyboard messaging over HF |
| **CHIRP** | `chirp` (AUR) | Radio programming |
| **Reticulum** (`rns` / `lxmf` / `nomadnet`) | `python-rns`, `python-lxmf`, `nomadnet` (pip or AUR) | Mesh networking and messaging across Ethernet, Wi-Fi, LoRa, and radio (Rank 4 / M7) |

Approx. **1–2 GB [EST]**. Needs the matching radio hardware. Amateur radio transmission requires the appropriate license.

### Security & Self-Audit Pack (M8)

Defensive, Kali-style tools for auditing **your own** systems and network:

| Tool | Package | Purpose |
|---|---|---|
| `nmap` | `nmap` | Discover hosts and open services on your own network |
| **Wireshark** (+ `tshark`) | `wireshark-qt`, `wireshark-cli` | Inspect your own network traffic |
| `osv-scanner` | `osv-scanner` | Known-vulnerability scan of dependencies (also the offline build CVE gate) |
| `trivy` | `trivy` | Container, filesystem, and SBOM vulnerability scanning |
| `lynis` | `lynis` | Host hardening audit |

Approx. **1–2 GB [EST]**. Tied to Rank 5 / M8.

## Tier summary

| Tier | Target disk | Contents | Added footprint |
|---|---|---|---|
| **Tier 0: Minimal** | Any, headless/server mode | CLI utilities only | < 1 GB [EST] |
| **Tier 1: Standard Essentials** | **128 GB SSD baseline**, desktop builds | LibreOffice, Okular + PDF Arranger, VLC + mpv, Tenacity/Audacity, GIMP + Inkscape + ImageMagick, KeePassXC, `age`/`minisign`, Geany/Helix, archives, GParted, btop | ~3–6 GB [EST] |
| **Tier 2+: Optional Expanded Packs** | **256 GB / 512 GB+** SSD or external storage | Creative & Media, Maker & Engineering, Radio & Field Comms, Security & Self-Audit | ~1–8 GB per pack [EST], plus model weights |

## How install and the offline builder choose tiers

Planned behavior ([BACKLOG](BACKLOG.md) #66):

- `pithos install --tools minimal|standard|expanded` selects the tier explicitly.
- With no flag, the tier is chosen automatically from the **target disk size**:
  - headless/server mode → `minimal`
  - desktop build on a disk under ~200 GB (the 128 GB baseline) → `standard` (Tier 1)
  - desktop build on a 256 GB or larger disk → `standard` plus a prompt or config list of expanded packs (`expanded`)
- Individual packs can be added later, for example `pithos tools add creative` or `pithos tools add radio`, from the local package cache when offline.
- The offline image builder records the chosen tier and package list in `manifest.json`, and every bundled package is covered by `SHA256SUMS` and the signature like any other payload file.
- On a 128 GB box, expanded packs can still be used from external storage (USB drive) without filling the internal SSD.

Status: **planned**. The catalog is the agreed list; the `--tools` flag and automatic disk-size selection are not implemented yet.
