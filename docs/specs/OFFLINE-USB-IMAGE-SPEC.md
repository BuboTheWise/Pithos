# Offline USB install image

**Status:** In progress (M5). The direct-to-USB pipeline, the `pithos usb` curses TUI and the fail-closed `pithos install --offline` verify gate are merged; see [OFFLINE-USB-INSTALL.md](../OFFLINE-USB-INSTALL.md). The stick-local pacman repo, the Hermes bundle, the wheelhouse, and the N.O.M.A.D. Docker archives are merged. Applying every phase offline on a blank BC-250 SSD and the custom bootable archiso are not done yet, and booting a BC-250 from the stick is [UNVERIFIED]. Tracked as [BACKLOG item 16](../BACKLOG.md).

**Scope:** one bootable USB drive that installs **CachyOS + Pithos** onto a BC-250 with a blank 128 GB SSD, with zero internet. This document fixes the goals, storage budget, image format, offline Hermes packaging, the `pithos install --offline` contract, the build/sign/host pipeline, and the air-gap acceptance test. Sizes marked **[EST]** are estimates to replace with measured values during M5.

Related: [ROADMAP](../ROADMAP.md) M5 "Image builder", [CLI-SPEC](../CLI-SPEC.md), [INSTALLER-REQUIREMENTS](../INSTALLER-REQUIREMENTS.md), [MODELS](../MODELS.md), [HARDWARE](../HARDWARE.md), [model-install spec](model-install.md).

---

## Core philosophy of the offline installer / image-build pipeline

**Build once online, install anywhere with zero internet.** At **image-build time**, on the networked build machine, the pipeline pulls and pre-bootstraps **all bundled BuboTheWise companion repos**, together with everything they need to run, so that a **100% air-gapped, zero-internet install** boots with as much working basic functionality out of the box as reasonably possible. Nothing on the target box should have to download a repo, a Python wheel, a Hermes skill or a baseline model after installation.

Pre-bundled at build time:

| Companion | What the build pre-bundles | Baseline weights / assets |
|---|---|---|
| [`BuboTheWise/Kryptos`](https://github.com/BuboTheWise/Kryptos) | Repo bundle, base wheelhouse (`pyyaml`, `huggingface_hub`; no PyTorch/ML extra on BC-250 nodes), Hermes skill if the repo ships one | Model archives it manages |
| [`BuboTheWise/Melos`](https://github.com/BuboTheWise/Melos) | Repo bundle, offline wheelhouse, Hermes skill / plugin | Its packaged starter Sonic Profile library; music model checkpoints only as an optional pack |
| [`BuboTheWise/Opsis`](https://github.com/BuboTheWise/Opsis) | Repo bundle, pinned [WanGP](https://github.com/deepbeepmeep/Wan2GP) checkout, offline wheelhouse for the `bc250-16g` ROCm profile (plus optional discrete GPU profiles), Hermes skill. Planned: Vulkan engine instead of WanGP and ROCm on BC-250 (§6.1.2) | Apache 2.0 **Wan 2.2 TI2V-5B** for `bc250-16g`; optional A14B FP8 / S2V packs for 24 GB+ GPUs; cached persona bundles (§6.1.1) |
| [`BuboTheWise/Pinax`](https://github.com/BuboTheWise/Pinax) | Repo bundle (specs and firmware), Hermes skill if the repo ships one | Firmware images it ships |
| [`BuboTheWise/Polygraph`](https://github.com/BuboTheWise/Polygraph) | Repo bundle, offline wheelhouse for its `requirements.txt`, Hermes skill | Its fixtures and validation data |

Baseline models: the **abliterated ~9B Ollama model** is the default baseline LLM on the offline image, archived with its `SHA256SUMS` and `Modelfile` (via `kryptos install-gguf` conventions) and imported into Ollama during the offline install. The exact abliterated ~9B build and tag are pinned in `manifest.json` at build time. `Wan 2.2 TI2V-5B` is the baseline video model for Opsis on `bc250-16g` (planned: its FastWan distillate with FLUX.2 Klein 4B for stills, §6.1.2).

Build-time pre-bootstrap means the pipeline does the networked work in advance: clone and pin each repo at a recorded commit, resolve and download each wheelhouse for the target Python and GPU profile, collect each companion's Hermes skill, and fetch and hash the baseline weights. The offline install then only copies, installs from local files (`pip --no-index --find-links`), imports models, and places skills in the Hermes skills directory (`~/.hermes/skills/`), never inside `~/.hermes/hermes-agent`. Each companion is smoke-checked offline after install (for example `opsis doctor --json`, `kryptos --help`, `ollama ps`).

Size tiers still apply where storage is tight: heavier optional packs (Opsis A14B FP8 / S2V for 24 GB+ GPUs, large music checkpoints, large Kiwix archives) ride on the swappable `PITHOS-MODELS` partition or a separate creative USB, so a small stick can still carry the baseline set. Every bundled file is listed in `SHA256SUMS`, signed, and passes the OPSEC scan (no personal names, usernames, home paths or hostnames).

Anyone who clones Pithos can build and tune this image themselves, and every build, official or community, is protected against poisoned installers by the same contract (§7.4).

---

- **Non-BC-250 hardware fallback (auto-detected):** If the target machine is not an AMD BC-250 (`gfx1013`) and meets minimum RAM/disk requirements, the offline installer skips BC-250-only kernel/GTT/governor steps instead of failing, selects the appropriate GPU/CPU backend (NVIDIA CUDA, discrete AMD ROCm/Vulkan, or CPU), and completes the Pithos + companion install cleanly ([BACKLOG](../BACKLOG.md) #61).

## 1. North-star scenario: the "Room Test"

> You are in a room with one BC-250 box that has a blank 128 GB SSD, and one USB drive. There is no internet.

The user:

1. Plugs in the USB drive and boots the BC-250 from it (BIOS set as in [INSTALL step 0](../INSTALL.md#step-0-bios)).
2. Runs **one** offline install flow from the live environment.
3. Removes the USB, reboots, and lands in a **working local AI box**:

| Layer | Required end state |
|---|---|
| OS | CachyOS installed on the 128 GB SSD, **Limine** bootloader (preferred; GRUB supported, D5), kernel params `ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466` (GTT ceiling 15 466 MiB) live in `/proc/cmdline` |
| Power | BC-250 GPU governor `cyan-skillfish-governor-smu` with its shipped config (never below the **700 mV** floor), CPU ACPI C/P-state fix (D14) |
| Inference | `ollama-vulkan` with the Pithos drop-in (Vulkan, `OLLAMA_CONTEXT_LENGTH=65536`, q8_0 KV, `OLLAMA_KEEP_ALIVE=-1`, `OLLAMA_NO_CLOUD=1`) and the warm-up unit; default model 100% GPU |
| Hermes | Hermes CLI + Desktop/Webapp installed from a self-contained bundle, pre-seeded for local Ollama at `127.0.0.1:11434`, webapp bound to `127.0.0.1`, **zero Nous Portal sign-in**, Pithos skill installed |
| Pithos | `pithos` CLI on `PATH`; `pithos check` green (offline-exempt checks listed in §8) |
| Models | Starter pack: `qwen3.5:9b` (default, D2) + `nomic-embed-text:v1.5` embedder |
| Firewall | `ufw` on (deny incoming, allow outgoing), Ollama local-only (D7) |
| Account | One local user created by the installer; no cloud account of any kind |

**Definition of "basic functionality":** the box boots, answers a Hermes prompt through the local 9B model, and `pithos check` reports no FAIL — all with the network cable unplugged and Wi-Fi disabled.

**Non-goals (M5 first release):** cluster mode, the optional headless 35B-A3B server model as a default (it may be an optional extra on larger USB drives), Secure Boot signing, LUKS passphrase automation, Debian/Ubuntu. Compact Kiwix ZIM packs for N.O.M.A.D. are supported as optional offline data on 64 GB and 128 GB USB sticks.

---

## 2. Storage budget

### 2.1 128 GB SSD (target install)

A "128 GB" SSD holds about 128 GB decimal ≈ 119 GiB; budgets below use decimal GB and include headroom.

| Item | Size (GB) | Notes |
|---|---|---|
| EFI system partition | 1.0 | FAT32, Limine |
| CachyOS base + XFCE + LibreOffice + Mesa/`vulkan-radeon` + `vulkan-tools` + docker + base tools | 13–17 [EST] | Minimal desktop (XFCE + LibreOffice) included |
| Governor + ACPI fix + Pithos files | < 0.1 | AUR-built governor ships **pre-built** on the USB (§4) |
| `ollama-vulkan` | ~2 [EST] | |
| Hermes self-contained bundle (CLI + gateway + Desktop/Webapp) | 1–2 [EST] | Unpacked `agent-payload` |
| N.O.M.A.D. base images (admin, mysql, redis) | ~2.5 [EST] | Compose images carried as `docker save` archives; runtime app containers (qdrant, kiwix) optional |
| Swap | 17.2 | 16 GiB disk-backed swap, as CLI-SPEC phase 1 requires |
| `qwen3.5:9b` | 6.6 | MODELS.md (Q4_K_M + vision projector) |
| `nomic-embed-text:v1.5` | ~0.3 | |
| Logs, caches, local pacman cache copy (optional) | 1–3 | |
| **Subtotal** | **≈ 44–51** | |
| **Free headroom** | **≈ 77–84** | Room for extra models, an archive copy, N.O.M.A.D. content, updates |

Optional: `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` (11.5 GB, headless only, D3) fits easily in the headroom when carried.

### 2.2 USB drive layout (64 GB and 128 GB target tiers)

The laptop builder writes models, the base ISO, repo bundles and the payload **directly onto the installer stick**. The host system disk is not the download cache.

`tools/pithos-usb-prepare.sh` partitions the stick once:

| Partition | Label | FS | Size | Contents |
|---|---|---|---|---|
| 1 | `PITHOS-ISO` | ext4 area, then the CachyOS ISO written into it | pinned ISO plus headroom (8 GiB default) | Bootable ISO area. After the ISO is on the stick it is SHA-256 checked and written here; a full-size ISO is also written to the start of the disk so the hybrid image can boot, then `PITHOS-PAYLOAD` is restored at the saved sector. |
| 2 | `PITHOS-PAYLOAD` | **ext4** | remainder of the stick | `cache/` (resumable downloads, `.part` files, `TMPDIR`), `image/` (signed payload: repos, models, `manifest.json`, signature), `.pithos-usb/` (layout and checkpoints) |

**Why ext4:** model files exceed 4 GiB, so FAT32 cannot hold them. The CachyOS live session mounts ext4 out of the box. The installer finds partitions **by label**, never by device name.

The older four-partition sketch (`PITHOS-BOOT`, live root, compact payload, swappable `PITHOS-MODELS`) remains the target for the later custom `archiso` image. Until that image exists, the 128 GB stick uses the two-partition layout above so a laptop with a small system disk can still build the installer.

Default human entrypoint: `pithos usb` from a clone. Agent entrypoint: `pithos usb status --json`, then the named step. Destructive steps require an explicit `--device` plus `--yes`.

- **64 GB USB (Standard — maps cleanly onto a 128 GB SSD):** Full OS + XFCE + LibreOffice + Pithos + Hermes + N.O.M.A.D. + starter models (`qwen3.5:9b` + `nomic-embed-text:v1.5`, ~7 GB) + optional compact Kiwix starter ZIM pack (e.g., medical, survival, iFixit, and a mini/top-100k Wikipedia ZIM, ~10–25 GB), with room to spare. Everything copies comfortably onto a 128 GB BC-250 SSD.
- **128 GB USB (Full — expanded models + knowledge library):** Everything in the 64 GB tier plus room for a second/headless model (e.g., 35B-A3B MoE at 11.5 GB or coding/vision alternates) and large Kiwix archives (such as full English Wikipedia without images ~55 GB, plus medical/engineering ZIMs). When the optional `kiwix/` pack exceeds remaining SSD headroom on a 128 GB SSD, the installer copies only what fits (or lets N.O.M.A.D. mount large ZIMs directly from the USB).
- *(A 32 GB stick remains viable as a minimal models-only fallback with no Kiwix ZIMs and only the starter 9B + embedder pack.)*
- `PITHOS-MODELS` can be rewritten independently (copy other models or ZIM files onto it) without rebuilding the boot image. The installer finds partitions **by label**, never by device name.
- Optional music-creation model checkpoints for the planned opt-in local music-creation feature module ([BACKLOG](../BACKLOG.md) item 57, deferred until the standalone tooling matures) can ride on the swappable `PITHOS-MODELS` partition, for example on 128 GB USB sticks, without bloating the default 64 GB image.
- The **Opsis video payload** (§6.1.1) follows the core philosophy above: the `bc250-16g` baseline (Opsis, pinned WanGP, ROCm wheelhouse, Wan 2.2 TI2V-5B, persona bundles) is pre-bundled for air-gapped installs. Its optional heavier 24 GB+ packs (A14B FP8 / S2V) ride on the swappable `PITHOS-MODELS` partition, or on a separate creative USB, so small sticks stay lightweight. §6.1.2 describes the planned Vulkan baseline.

---

## 3. Image format: tradeoff and recommendation

| Criterion | (a) Custom CachyOS live ISO (`archiso`) + local pacman cache + scripted offline installer `pithos-usb-install` | (b) Golden raw disk image (`dd` to SSD) |
|---|---|---|
| Matches CachyOS | Yes — CachyOS is itself built with `archiso` | No; bypasses the CachyOS installer and its hardware detection |
| Target disk differences (exact SSD size, NVMe vs SATA) | Installer partitions the actual disk | Needs first-boot `growpart`/`resize2fs`/btrfs resize; fails on smaller disks |
| Unique identity | Fresh install: new machine-id, SSH host keys, user, filesystem UUIDs | Every clone shares machine-id, SSH host keys, any baked secrets/tokens unless regenerated on first boot |
| Bootloader | Limine installed normally by the flow | Boot entries embed partition UUIDs/paths from the golden machine |
| Update reuse | Same convergent `pithos install` phases as online install | Image is a frozen snapshot; updates are separate |
| Speed / simplicity for the user | Slightly longer install (minutes) | Fastest to write; simplest flow |
| Build complexity | Higher (archiso profile + local repo) | Lower initially, higher to make safe (regen hooks) |

**Recommendation: (a) custom live ISO with an offline installer.** It produces a clean, unique, correctly partitioned system on whatever 128 GB SSD is present, keeps Limine setup normal, and reuses the convergent `pithos install` phases instead of maintaining a second install path. Option (b) stays documented as a fallback for cloning many identical boxes on identical SSDs; if ever built, it **must** regenerate `/etc/machine-id`, SSH host keys and all secrets on first boot, grow the root filesystem, and ship no credentials.

### 3.1 Flow (option a)

1. Boot the USB → CachyOS live session (offline).
2. `sudo pithos-usb-install` (one command; non-interactive apart from target-disk confirmation and the new user's password):
   - verifies the USB payload (§5);
   - partitions and formats the target SSD (EFI + btrfs root), installs the CachyOS base from the local pacman repo (`pacstrap` with a USB-only `pacman.conf`), installs Limine;
   - `arch-chroot` and runs `pithos install --offline <usb-path>` with the saved config;
   - copies the starter models from `PITHOS-MODELS`.
3. Reboot into the SSD.

---

## 4. Packages and offline sources

- **Local pacman repository** on `PITHOS-PAYLOAD`: every package the CachyOS base and Pithos phases need (including dependencies), with a repo database. The offline `pacman.conf` lists only this repo; online mirrors are commented out so a missing package fails loudly instead of hanging on a network timeout.
- **AUR packages** (`cyan-skillfish-governor-smu`, optional sensors): built ahead of time in the build pipeline by an unprivileged build user, checksums verified, and shipped as signed `.pkg.tar.zst` files. No `makepkg` on the air-gapped box. AUR trust rules from REQ-AUR still apply at build time.
- **No system upgrade step offline:** `--offline` implies the effect of `--no-system-upgrade`; the payload is a consistent snapshot.
- **N.O.M.A.D.:** images shipped as `docker save` archives and loaded with `docker load`; never `compose pull`.
- **Kernel params** are still written from `/usr/local/share/pithos/params.env` into the Limine (or GRUB) config exactly as in CLI-SPEC phase 1.

---

## 5. Zero-login Hermes offline packaging

Upstream `install.sh` needs the network (downloads `uv`, clones the repo, fetches wheels, optional browser/node packages) and launches `hermes setup`, which steers toward Nous Portal. The offline image avoids both:

1. **Bundle:** ship the self-contained Linux Hermes Desktop **AppImage** (x86_64), which carries the `agent-payload` — Hermes CLI, background gateway, Desktop and Webapp (including Kanban). Fallback: a pre-built Python **wheelhouse** plus a source snapshot, installed with `pip --no-index --find-links`. Record which one was used in `manifest.json`.
2. **No setup wizard:** never run `hermes setup`; any upstream installer call uses `--skip-setup` / `--non-interactive`.
3. **Pre-seeded config** for the Pithos profile (`oracle`, per HER-2), written before Hermes first starts:
   - provider `custom`, `base_url: http://127.0.0.1:11434/v1`, `model.default: qwen3.5:9b`, `context_length: 65536`;
   - `webapp.host: 127.0.0.1`; `webapp.public_url` unset (setting either to a non-loopback value turns on the remote sign-in gate);
   - no Nous Portal provider, no saved Nous credentials, no OAuth-backed provider;
   - messaging gateways off.
4. **Pithos skill** pre-installed under the user's Hermes skills directory (`~/.hermes/skills/pithos/`), owned by `--user`, never root (HER-1).
5. **Verification:** first launch of Desktop, Webapp and CLI on the air-gapped box shows no sign-in prompt; `hermes -p oracle chat -q "reply with OK"` answers from local Ollama.

Exact config keys must be re-checked against the Hermes version bundled at build time and recorded in the manifest.

---

## 6. `pithos install --offline <usb-path>` contract

```fish
sudo pithos install --offline <usb-path> [OPTIONS]
```

`<usb-path>` is the mount point of `PITHOS-PAYLOAD` (the installer also locates `PITHOS-MODELS` by label). All existing `pithos install` options keep their meaning unless listed below.

### 6.1 Offline manifest

```text
<usb-path>/
  manifest.json        # what the payload contains
  SHA256SUMS           # hash of every payload file, including manifest.json
  SHA256SUMS.minisig   # minisign signature of SHA256SUMS
  SHA256SUMS.asc       # optional GPG signature
  repo/                # local pacman repo
  aur/                 # pre-built AUR packages
  hermes/              # AppImage or wheelhouse
  nomad/images/        # docker save archives
  pithos/              # Pithos repo snapshot
  repos/               # ecosystem repo bundles from repos.conf (CLI-SPEC §2.8)
    Pithos.bundle
    mempalace.bundle   # upstream MemPalace/mempalace
    MemChorus.bundle
    Aedifico.bundle
    Polygraph.bundle
    Pinax.bundle
    Kryptos.bundle
    Melos.bundle
    Opsis.bundle       # companion baseline; see §6.1.1
    repos.conf         # copy of the manifest used to build repos/
  wheelhouse/          # Python wheels for offline installs, incl. mempalace + MemChorus
```

**Ecosystem repos (`repos/`).** `repos/` holds a git bundle (or a bare clone) of every **public** repo listed in the shared ecosystem manifest `repos.conf` ([CLI-SPEC.md](../CLI-SPEC.md) §2.8): `BuboTheWise/Pithos`, upstream [`MemPalace/mempalace`](https://github.com/MemPalace/mempalace) (**required**), `BuboTheWise/MemChorus` (**required**, depends on `mempalace`), `BuboTheWise/Aedifico`, `BuboTheWise/Polygraph`, `BuboTheWise/Pinax` and [`BuboTheWise/Kryptos`](https://github.com/BuboTheWise/Kryptos) (model lifecycle; bundled as source, and `wheelhouse/` carries only its base dependencies `pyyaml` and `huggingface_hub`, never PyTorch or the `ml` extra). Following the core philosophy above, the bundled BuboTheWise companions [`BuboTheWise/Melos`](https://github.com/BuboTheWise/Melos) (local AI music production) and [`BuboTheWise/Opsis`](https://github.com/BuboTheWise/Opsis) (local AI video production, MIT) are also pre-bundled at build time as `Melos.bundle` and `Opsis.bundle`, with their wheelhouses, Hermes skills and baseline weights, so an air-gapped install has them working out of the box. The Opsis runtime pieces (pinned WanGP checkout, wheelhouse, Wan 2.2 weights, persona bundles) are described in §6.1.1. Online, Opsis stays an opt-in add-on installed with [`tools/opsis-install.sh`](../../tools/opsis-install.sh). Each bundle carries the full history of its tracked branch plus the commit it was built from, so `pithos install --offline` and a later `pithos update --offline <usb-path>` can clone or fast-forward from it with no network. Every file under `repos/` is listed in `SHA256SUMS` and covered by its signature. The existing `pithos/` snapshot stays the bootstrap source for the installer itself and must be the same commit as `repos/Pithos.bundle`.

`manifest.json` also records, per repo in `repos/`: `name`, source URL, commit, branch, `required`, `depends` and the bundle file and its sha256; plus the wheel list in `wheelhouse/` with versions.

**Offline memory stack.** `wheelhouse/` includes the `mempalace` and MemChorus wheels (MemChorus with its `mcp` extra) and all of their dependencies, so the memory stack installs with zero internet (`pip --no-index --find-links <usb-path>/wheelhouse`). The offline install follows the same dependency order as online: `mempalace` first, then MemChorus, into the Hermes/memory environment, then the operational `memchorus-mempalace` check ([CLI-SPEC.md](../CLI-SPEC.md) §3.1). The embedding model MemPalace downloads on first use must also be carried on the payload (or in `PITHOS-MODELS`) if MemPalace is expected to work air-gapped; record it in `manifest.json`.

#### 6.1.1 Opsis video payload (pre-bundled baseline, tiered extras)

> The ROCm and WanGP baseline here cannot render on a stock BC-250. See §6.1.2 for the planned Vulkan replacement.

For the upcoming Pithos image-build pipeline, completely offline (air-gapped) installation of [`BuboTheWise/Opsis`](https://github.com/BuboTheWise/Opsis), the local AI video production companion, requires pre-bundling Opsis together with its engine, wheels, weights and personas. Following the core philosophy above, the **BC-250 baseline is pre-bundled** so air-gapped builds include video generation out of the box. The payload is **tiered** so small sticks can stay lightweight: the heavier 24 GB+ packs are optional extras. Each item is recorded in `manifest.json` with size, sha256 and license:

| Tier | Contents | Target |
|---|---|---|
| Minimal stick (optional) | No Opsis payload, for space-constrained media only | Small fallback sticks |
| BC-250 baseline (pre-bundled) | `repos/Opsis.bundle` (`BuboTheWise/Opsis`); the pinned [WanGP](https://github.com/deepbeepmeep/Wan2GP) checkout as `opsis/wangp.bundle` at the commit in Opsis `pins.json`; `opsis/wheelhouse/` with the `bc250-16g` ROCm wheels (PyTorch, torchvision and torchaudio from the ROCm wheel index, plus WanGP `requirements.txt` and their dependencies, for the target Python version); Apache 2.0 **Wan 2.2 TI2V-5B** weights (`Wan-AI/Wan2.2-TI2V-5B`) as the minimum for standalone 16 GB BC-250 boxes; cached persona bundles (`opsis/personas/<id>/`, `persona.json` plus reference images) | Air-gapped Pithos / BC-250 creative builds |
| 24 GB+ add-on (optional) | Everything in the BC-250 tier, plus the wheelhouse for the discrete GPU profiles in use (`nvidia-24g` CUDA wheels and/or `amd-rocm-24g` ROCm wheels), plus the optional Apache 2.0 **A14B FP8** pack (`Wan-AI/Wan2.2-I2V-A14B`, `Wan-AI/Wan2.2-T2V-A14B`, and the LightX2V 4-step LoRA) and the **S2V** pack (`Wan-AI/Wan2.2-S2V-14B`) for lip-sync | Air-gapped discrete 24 GB+ GPU hosts |

```text
<usb-path>/
  repos/Opsis.bundle         # BuboTheWise/Opsis (pre-bundled baseline)
  opsis/                     # Opsis video payload (baseline, plus tiered extras)
    wangp.bundle             # pinned WanGP checkout (commit from Opsis pins.json)
    wheelhouse/              # bc250-16g ROCm wheels; optional nvidia-24g / amd-rocm-24g wheels
    models/                  # Wan-AI--Wan2.2-TI2V-5B (minimum); optional A14B FP8 and S2V packs
    personas/                # cached persona bundles: <id>/persona.json + reference images
    pins.json                # copy of the Opsis pins.json used for this payload
```

Offline install of the Opsis payload: clone Opsis from `repos/Opsis.bundle`, place the WanGP checkout from `opsis/wangp.bundle` where Opsis bootstrap expects it (`engines/Wan2GP`), install from `opsis/wheelhouse/` with `pip --no-index --find-links`, copy `opsis/models/` into the Opsis `models/` directory, and copy `opsis/personas/` into the Opsis persona cache (`~/.cache/opsis/personas/`). Then run `./bootstrap.sh --skip-models` (plus `--profile bc250-16g` on a BC-250 if autodetection is not wanted) with no network. Only Apache 2.0 models listed in Opsis `pins.json` are bundled. Persona bundles are included only when their license allows redistribution. Every file under `opsis/` is listed in `SHA256SUMS` and covered by its signature. `manifest.json` records `opsis_payload` (`bc250` baseline by default; `gpu24` with the 24 GB+ add-on; `none` only on minimal sticks), the Opsis and WanGP commits, the wheel profile(s), and the model and persona lists. Sizes of the Wan 2.2 weights are **[UNVERIFIED]** here; measure them at build time and record them in `manifest.json`.

#### 6.1.2 Opsis Vulkan baseline for BC-250 (planned, gated)

Status: **[UNVERIFIED]**. Stock ROCm PyTorch has no `gfx1013` kernels, so the ROCm and WanGP baseline in §6.1.1 cannot render on a stock BC-250 today ([BC250-HARDWARE-REFERENCE](../hardware/BC250-HARDWARE-REFERENCE.md)). The [Opsis hardware spec](https://github.com/BuboTheWise/Opsis/blob/main/docs/specs/amd-intel-support.md) defines a Vulkan replacement and a hardware trial with a `go` or `no-go` verdict. §6.1.1 stays in force until the `sdcpp` backend has shipped in Opsis. After that, this section replaces the BC-250 tier of §6.1.1.

| ID | Requirement | Acceptance |
|---|---|---|
| OV-1 | The `bc250` tier carries the pinned stable-diffusion.cpp Linux Vulkan release (MIT) instead of WanGP, PyTorch and ROCm wheels. `offline/image.lock` records its 40-character commit and the SHA-256 of the release zip. | The lockfile has both values; the `bc250` plan lists no Wan2GP repo and no PyTorch wheels. |
| OV-2 | The tier carries the six Apache-2.0 weight files pinned under `sdcpp` in Opsis `pins.json`: FastWan 2.2 TI2V-5B Q6_K, umT5-XXL Q4_K_M, Wan 2.2 VAE, FLUX.2 Klein 4B Q4_0, Qwen3-4B Q4_K_M and FLUX.2 VAE (about 14.5 GB). The WanGP INT8 and Qwen-Image checkpoints leave this tier. | Every file's SHA-256 matches Opsis `pins.json` and is in `SHA256SUMS`. |
| OV-3 | `tools/opsis-install.sh --offline-payload` restores the engine to `engines/sdcpp/` and the weights to `models/sdcpp/`, and writes `profile: bc250-16g`, `render_backend: sdcpp`, `sdcpp_dir` and `sdcpp_models` to the Opsis config. | With no network, `opsis doctor --json` reports `bc250-16g` and a passing `gpu_compute` check. |
| OV-4 | The `opsis-offline` launcher needs no WanGP or Hugging Face settings for this tier. | `opsis-offline produce shots.json --test 1 --json` renders one shot with no `--backend` flag and no network. |
| OV-5 | The 24 GB+ add-on keeps WanGP, its CUDA or ROCm wheelhouse and its checkpoints, and adds the WanGP copies of TI2V-5B, umT5-XXL and the VAE that left the baseline. | A plan built with `--include-14b-video` still contains every file WanGP needs for `ti2v_2_2`, `i2v_2_2` and `t2v_2_2`. |
| OV-6 | Rendering uses the Vulkan driver Pithos already installs. No patched kernel, BIOS change or unlock (D14). Ollama models are unloaded before each render. | `ollama ps` is empty during a render. |
| OV-7 | If the verdict is `no-go`, this section is void. The builder keeps §6.1.1, and its help text states that the `bc250` tier cannot render on a stock BC-250. | `--help` or the build log carries that statement. |

A16 is read with `--backend sdcpp` for payloads built under this section.

#### 6.1.3 Melos Vulkan baseline for BC-250 (planned)

Status: **[UNVERIFIED]**. Stock ROCm PyTorch has no `gfx1013` kernels, so Melos on a BC-250 uses Vulkan via `acestep.cpp` (MIT) and MIT GGUF weights instead of ROCm PyTorch ([Melos engine spec](https://github.com/BuboTheWise/Melos/blob/main/docs/specs/engine-install.md)).

Scope limit: an offline source build of `acestep.cpp` is not planned. It needs the `ggml` submodule, which a plain `git bundle` of the superproject does not carry, plus cmake, a C++ compiler, `glslc` and Vulkan headers. `git bundle` also cannot be checked out by Melos's directory copy. Until a prebuilt Linux Vulkan binary set is published and pinned by SHA-256, the `bc250` payload carries only the GGUF weights, and the engine itself must be built once while online with `melos bootstrap --vulkan`.

| ID | Requirement | Acceptance |
|---|---|---|
| MV-1 | The `bc250` Melos pack carries the four MIT GGUF weights from `Serveurperso/ACE-Step-1.5-GGUF` (about 5.6 GB) under `melos/checkpoints/gguf/`, each with `bytes` and SHA-256 in `offline/image.lock` and `SHA256SUMS`, matching Melos `docs/specs/engine-pins.json`. | Every file hash matches Melos `docs/specs/engine-pins.json`. |
| MV-2 | `tools/pithos-offline-bootstrap.sh` prints `melos bootstrap --from-media $TARGET --vulkan` for the `bc250` profile (never `--rocm`), followed by a line saying the acestep.cpp engine must already be built by an online `melos bootstrap --vulkan`. | Grep of `tools/pithos-offline-bootstrap.sh` shows `--vulkan` on the BC-250 hint line. |
| MV-3 | The safetensors ACE-Step 1.5 weights stay in the lock for discrete CUDA/ROCm hosts. Default images are unchanged in size when Melos is not selected. | Default 64 GB image size is unchanged when Melos is not selected. |
| MV-4 | `tools/pithos-offline-build.sh` accepts destination `melos/checkpoints` for the GGUF entries. A later prebuilt engine binary set is a separate change. | The builder stages the four GGUF files. |

**Local overlay repos.** A builder can drop their own or private repos into an optional local overlay directory on their own USB stick (for example `repos.local/` with a `repos.local.conf`), used only by that builder's offline install. Local overlay repos are **never** included in the public hosted ISO or payload, and the public build pipeline refuses to package a `repos.local.conf` or `repos.local/`.

`manifest.json` (schema version 1) records: `schema`, `pithos_version`, `built_at`, `hermes_bundle` (`appimage` | `wheelhouse`) and its version, the package list with versions, image archives, the model list (name, size, sha256, license file), and the kernel params snapshot. It holds **no secrets** and no personal paths or hostnames.

### 6.2 Behaviour

| Step | Rule |
|---|---|
| Verify | Check the signature on `SHA256SUMS` against the Pithos release public key shipped in the repo, then `sha256sum -c SHA256SUMS`. **Fail closed:** any missing file, bad hash, missing or bad signature stops before any change, exit 2. The trusted key is the published `BuboTheWise` release key by default, or the community builder's public key when the operator passes `--pubkey <builder.pub>`; both are verified by the same pipeline (§7.4). There is no unsigned mode: an unsigned payload is refused. |
| Preflight | Skip the online reachability checks of normal preflight. Require the payload mounts and enough SSD space (≥ 40 GB free, as online). |
| Network | **Zero network calls.** No mirrors, registries, GitHub, Hugging Face or Ollama pulls. Model "pulls" become copies from `PITHOS-MODELS` (or `ollama create` from an archive folder), verified against the manifest hashes. |
| Phases | Same phases 0–8 and the same convergent detect/compare/apply/verify logic as online install. |
| Idempotent | Re-running on a converged box changes nothing, restarts nothing, and ends with `0 changed` (IDEM-1). Re-running after an interruption finishes the remaining steps. |
| Exit codes | Same as `pithos install` (0 converged, 2 preflight/verification failed, 3 reboot required, 4 locked). |
| Later online | Once the box has internet, plain `sudo pithos install` / `pithos update` updates it normally. |

### 6.3 Network-namespace test

```bash
sudo unshare -rn -- bash -c 'ip link set lo up; pithos-usb-install --yes --disk <test-disk>'
sudo unshare -rn -- pithos install --offline /run/media/PITHOS-PAYLOAD
```

Both must succeed with no network interfaces besides loopback. Any step that tries the network fails in this test, which is the point.

---

## 7. Build, signing and hosting pipeline

### 7.1 Build contract

`tools/build-offline-usb.sh` (to be written in M5):

- Runs on a networked build machine; inputs are a pinned **snapshot date** of the CachyOS/Arch repos (offline media must be internally consistent, unlike the unpinned online installer), the Pithos commit, and the Hermes bundle version.
- Produces: the hybrid ISO, `PITHOS-PAYLOAD` contents, the default `PITHOS-MODELS` starter pack, `manifest.json`, `SHA256SUMS`, and a build log listing every input with its hash.
- Reproducible target: two builds from the same inputs give identical hashes (fixed timestamps, sorted file lists). Record any unavoidable nondeterminism.
- OPSEC scan of all outputs (no personal names, usernames, home paths, hostnames).
- Companion pre-bootstrap (core philosophy above; to be written with the pipeline): pulls and pre-bootstraps all bundled BuboTheWise companions (`Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`) with their offline wheelhouses, Hermes skills and baseline weights, including the abliterated ~9B Ollama model as the default baseline LLM. For Opsis this includes the pinned WanGP checkout, the `bc250-16g` ROCm wheelhouse, Wan 2.2 TI2V-5B and cached persona bundles (§6.1.1), or the Vulkan set in §6.1.2 once it ships.
- Optional `--opsis-payload bc250|gpu24|none` (default `bc250`): selects the Opsis tier; `gpu24` adds the discrete GPU wheelhouses and the A14B FP8 / S2V packs, and `none` builds a minimal stick without Opsis.

### 7.2 Signing

- `SHA256SUMS` covers every artifact; signed with **minisign** (primary, small and simple) and optionally GPG.
- The public key lives in the repo and is printed in release notes; verification is part of the installer (§6.2).
- Community builders sign with their own local key and publish their own public key; their images are verified exactly like official releases when the operator trusts that key with `--pubkey <builder.pub>` (§7.4).

### 7.3 Hosting (later)

| Channel | Use |
|---|---|
| Cloudflare R2 | Multi-GB ISO/payload/model files; zero egress fees |
| GitHub Releases | `manifest.json`, `SHA256SUMS`, signatures, release notes (small files) |
| BitTorrent | `.torrent` + magnet link with web seeds pointing at R2, for peer and censorship-resistant distribution |

Model redistribution must follow each model's license; ship `LICENSE` files with every model (as [model-install](model-install.md) does).

### 7.4 Community-Buildable & Anti-Poisoning Security Contract

**Principle: anyone can build it, and every build is verified the same way.** The image builder and its tuning knobs belong to everyone who has Pithos, and every image that comes out of it, whether released by `BuboTheWise` or built by a community member, goes through the identical commit-pinning, `SHA-256` verification, manifest signing and pre-execution verification pipeline. Community builds are first-class equals of official releases. The only difference between them is **which public key the operator chooses to trust**: the published `BuboTheWise` key (the default) or a community builder's own key (`--pubkey <builder.pub>`). Choosing a builder's key is an act of trust in that builder, not an override, a bypass, or a degraded mode.

#### 7.4.1 Anyone with a clean clone can build and tune the image

- The image builder (`tools/build-offline-usb.sh`, M5) and all of its tuning knobs, including `--opsis-payload bc250|gpu24|none`, model tiers and profile selection, run locally from a plain clone:

  ```bash
  git clone https://github.com/BuboTheWise/Pithos.git
  cd Pithos
  tools/build-offline-usb.sh --opsis-payload bc250
  ```

- No private servers, private registries, hosted build service or proprietary build infrastructure is required. Every input comes from public upstreams (GitHub, the CachyOS/Arch snapshot, PyPI and its ROCm/CUDA wheel indexes, Hugging Face) or from the clone itself, and every input is pinned and hashed as below.
- A community builder may change pins, tiers and model sets in the committed lockfile (§7.4.2) and rebuild. The result is a community build, signed with the builder's own key (§7.4.4).
- The builder needs network access only to fetch pinned inputs; the target box never does.

#### 7.4.2 Exact commit pinning (build time)

- Every bundled repo and engine, including `Pithos`, `Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`, `MemChorus`, `Aedifico`, `MemPalace`, `WanGP`, `ACE-Step` and Hermes, is pinned to a **full 40-character Git commit SHA** in a committed lockfile (`offline/image.lock`, to be added with the pipeline).
- Floating references (`main`, `master`, `latest`, unpinned tags or branches) are forbidden as build inputs. The build resolves each pin, checks out exactly that commit, and aborts if the checked-out commit does not match the lockfile.
- Optional: where an upstream signs its tags or commits, the builder may also verify that signature (`git verify-tag` / `git verify-commit`) against the upstream's published key, and records the result in the build log.
- `manifest.json` records the commit actually bundled for every repo and engine, so the installed box can be checked against the lockfile (A17).

#### 7.4.3 Hash-pinned artifacts and zero `curl | sh` (build time)

- Every downloaded artifact is verified against a `SHA-256` digest committed in the lockfile **before** it enters the image: OS images and packages (including pre-built AUR packages), Python wheels (`pip download`/`pip install --require-hashes` with a hash-pinned requirements file), binary tools, model weights (GGUF, safetensors and Ollama archives, including the abliterated ~9B baseline and the Wan 2.2 weights), and persona bundles.
- Any mismatch, or any artifact with no committed digest, **aborts the build**. Nothing unverified is written to the image.
- **Unverified `curl | sh` (or `wget | sh`) pipes are forbidden** in both the builder and the offline installer. Any installer script fetched from the network is downloaded to a file, hash-checked against the lockfile, and only then run.
- The build log lists every input with its pinned commit or digest and the verification result.

#### 7.4.4 Signed `manifest.json` (build time)

- At the end of the build, the builder writes `manifest.json` containing the `SHA-256` of every payload file on the stick (repos, engines, wheelhouses, packages, scripts, models, persona bundles), plus the recorded commits, tiers and profiles. `SHA256SUMS` (§6.1) stays as the flat checksum list and must agree with `manifest.json`.
- The builder signs `manifest.json` cryptographically with **minisign** (primary) or `ssh-keygen -Y sign`, producing `manifest.json.minisig` (or `manifest.json.sig`). `SHA256SUMS` is signed as in §7.2.
- **Official releases** are signed with the published `BuboTheWise` signing key, whose public key ships in the repo and is printed in release notes.
- **Community builds** are signed with the builder's own local key, generated and kept by that builder. A community-signed image is a complete, valid image under this contract; it is not marked unsigned, unofficial-but-allowed, or second class.
- The private signing key never goes on the stick or into the repo. `manifest.json` records the signing scheme and the public-key fingerprint, never a secret.

#### 7.4.5 Mandatory pre-execution verification (install time, on the target machine)

Before the offline installer executes **any** bundled script, extracts **any** wheelhouse, installs **any** package, or loads **any** model, it:

1. Selects the trusted public key: the published `BuboTheWise` release key by default, or the key given by `--pubkey <builder.pub>` for a community build.
2. Verifies the signature on `manifest.json` (and on `SHA256SUMS`) against that trusted key.
3. Checks every payload file's `SHA-256` against `manifest.json`, and checks that `SHA256SUMS` agrees with it.
4. Only after all checks pass does it run bundled scripts, extract wheelhouses, or load models.

Rules:

- **Refuse hard by default:** a missing signature, a signature that does not verify against the trusted key, a missing manifest, a missing file, or any hash mismatch stops the installer with exit 2 before anything on the stick is executed and before the target SSD is touched.
- There is **no silent fallback** to another key, to an unsigned payload, or to "verify later". A community build checked against the default `BuboTheWise` key fails the signature check and stops; the operator installs it by explicitly trusting its builder with `--pubkey <builder.pub>`, after which the exact same checks run.
- There is no flag that skips signature or hash verification.
- Verification needs no network.

#### 7.4.6 Acceptance

Covered by A18–A20 in §8: tampering aborts before execution, community builds verify as first-class equals under their builder's key, and a clean clone can build the image with no private infrastructure.

---

## 8. Acceptance criteria and air-gap verification

Setup: reference BC-250, blank 128 GB SSD, the USB drive, **Ethernet cable unplugged and Wi-Fi disabled in BIOS/UEFI**. Capture `ip -br link` and `journalctl` output as evidence.

| # | Check | Pass condition |
|---|---|---|
| A1 | Boot | USB boots to the live session with no network |
| A2 | Verify | Tampering with one payload byte makes the installer stop with exit 2 before touching the SSD |
| A3 | Install | `sudo pithos-usb-install` completes; log shows no network attempts |
| A4 | Namespace | The §6.3 `unshare -rn` run succeeds |
| A5 | Reboot | SSD boots through Limine; `/proc/cmdline` contains `ttm.pages_limit=3959290 ttm.page_pool_size=3959290 amdgpu.gttsize=15466` |
| A6 | Identity | Two installs from the same USB have different `/etc/machine-id` and SSH host keys |
| A7 | `pithos check` | Exit 0. Checks that inherently need the internet are `SKIP` with reason `offline`, never FAIL |
| A8 | GPU | `ollama ps` shows `qwen3.5:9b` at 100% GPU; journal shows `library=Vulkan` |
| A9 | Governor | `cyan-skillfish-governor-smu` active; no safe-point below 700 mV |
| A10 | Hermes | CLI, Desktop and Webapp start with **no sign-in prompt**; `hermes -p oracle chat -q "reply with OK"` answers locally |
| A11 | Prompt | A real question to Hermes returns an answer from the local model |
| A12 | Firewall | `ufw status` active; 11434 not reachable from another machine |
| A13 | Idempotent | Second `sudo pithos install --offline <usb-path>` ends with `0 changed` |
| A14 | Disk | `df -h /` matches the §2.1 budget within reason; ≥ 60 GB free |
| A15 | Models partition | Swapping `PITHOS-MODELS` for one with a different model set installs that set |
| A16 | Opsis baseline (builds with the Opsis payload) | With no network, `opsis doctor --json` reports the expected profile (`bc250-16g` on a BC-250), and `opsis produce shots.json --test 1 --backend wangp-cli --json` renders one shot from the bundled TI2V-5B weights. Payloads built under §6.1.2 use `--backend sdcpp` |
| A17 | Companion baseline | With no network, every bundled companion (`Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`) is present at its recorded commit, its Hermes skill is in `~/.hermes/skills/`, and its offline smoke check passes; `ollama list` shows the abliterated ~9B baseline LLM recorded in `manifest.json` |
| A18 | Anti-poisoning: tamper abort | On a copy of the stick, flip one byte in turn in a bundled script, a wheel, a model file, `manifest.json` and the manifest signature. In every case both `sudo pithos-usb-install` and `sudo pithos install --offline <usb-path>` stop with exit 2 **before executing any bundled script, extracting any wheelhouse or loading any model**, and before touching the SSD. Removing the signature entirely is refused the same way. Repeat with an official release and with a community build (using `--pubkey <builder.pub>`); both behave identically |
| A19 | Community builds are first-class | A community build signed with the builder's own key installs successfully with `--pubkey <builder.pub>` and passes the same checks as an official release. The same community build without `--pubkey` (checked against the default `BuboTheWise` key) is refused with exit 2; an official release checked with an unrelated `--pubkey` is refused with exit 2. No run proceeds unsigned or falls back to another key |
| A20 | Community-buildable | From a fresh `git clone https://github.com/BuboTheWise/Pithos.git` on a machine with no `BuboTheWise` credentials or private infrastructure, `tools/build-offline-usb.sh` builds an image, honours `--opsis-payload`, model-tier and profile selection, pins every repo and engine to the 40-character commits in the committed lockfile, verifies every downloaded artifact against its committed `SHA-256`, and signs `manifest.json` with the builder's local key. The build log shows no `curl \| sh` and no floating `main`/`latest` inputs |

The Room Test passes when A1–A14 pass on the reference box. The security contract (§7.4) additionally requires A18–A20.

---

## 9. Open questions (for M5)

- Measured sizes for the CachyOS base, `ollama-vulkan`, the Hermes bundle and N.O.M.A.D. images (replace every **[EST]**).
- Whether the first release includes N.O.M.A.D. at all, or installs it but leaves content for later.
- Whether the live session offers a minimal text menu for non-builders (ties to BACKLOG item 27).
- Desktop environment on the image (CachyOS default vs a lighter option).
- LUKS: encrypted install as an option, with the passphrase typed at boot.

- **Self-replicating Pithos boxes (core requirement) and laptop builds:** The image builder must run cleanly both on any standard Linux laptop/workstation and **directly on an existing Pithos box**—including while completely air-gapped—by re-exporting its own verified local package cache, bundled companion repos, wheelhouses, and model weights onto a fresh USB stick and signing the new `manifest.json` with the operator's key. One working Pithos box can seed an entire community with zero internet.

- **Sterile, host-agnostic, OPSEC-clean builds (never clone the host):** Whether built on a laptop (any Linux distro) or self-replicated on an air-gapped Pithos box, the builder starts from a clean, SHA-256-verified official CachyOS ISO and immutable cached artifacts in a sterile staging workspace—**never** cloning the host OS, `/home`, SSH keys, Wi-Fi/Tailscale/Headscale configs, hostnames, or `/etc/machine-id`. An automated pre-sign OPSEC/sterility check verifies zero host-identifying or secret material is present before signing `manifest.json`.
