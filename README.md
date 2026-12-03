# Pithos

**An offline AI and knowledge box that you own, and that keeps working when the grid and the internet don't.**

A *pithos* is the large Greek storage jar from the story usually told as "Pandora's box". When everything else had escaped the jar, hope was still inside. This project tries to build that kind of container: a sturdy box that holds what a community needs when things go wrong.

## Mission

Pithos helps people and communities keep a capable AI assistant and a deep offline library under their own control, on hardware they can afford, powered by whatever electricity is available.

- **Works when things are down.** Power outages, wildfire evacuations, Santa Ana wind shutoffs, a dead cell tower, a cabin running on solar. The library and the assistant don't depend on a connection.
- **Owned, not rented.** It runs on your hardware and your network, with no accounts and no cloud. No one can switch it off remotely, change the terms, or read your questions.
- **Local AI as something people keep.** Open models get pulled, gated and relicensed. Pithos keeps verified local copies of models and knowledge so access doesn't depend on a hosting site's decisions.
- **Built to be shared.** Every box is built the same way. Neighbors can swap parts, copy each other's archives, and link boxes together to run models none of them could run alone.

## What it is

One BC-250 board in a weatherproof clamshell case: a portable monitor in the lid, a keyboard in the base, CachyOS, host Ollama on Vulkan, and [Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) for offline Wikipedia, medical references, maps and courses. It runs from any 120 V AC source, including the optional Elpis solar power case.

This repo has one goal: **get that box working, with the same parts and process the reference build uses.** Follow the steps below in order.

> **Status: pre-alpha.** Many details are still marked **[UNVERIFIED]** until a hardware report confirms them. You should be comfortable with a Linux terminal and with basic electrical safety.

**Ways to use it.** The portable monitor is meant to be removable and to live in its own sleeve case (BOM row 33) when it is not in use, screen toward the lid side of the case, with its cables. That lets a Pithos box run as a **headless server** (the BC-250 runs its local services, reached over the network, no screen), as a **server with a borrowed screen** (take the monitor out of its sleeve and use it with a laptop), or as the all-in-one **clamshell** with the monitor back on the lid. This is intent, not a spec: see "Intended use" in [hardware/lip-plate/README.md](hardware/lip-plate/README.md).

## 1. Parts (BOM)

Full list with links and prices: **[docs/HARDWARE.md, Bill of materials](docs/HARDWARE.md#bill-of-materials-one-unit)**.

| Part | Reference choice |
|---|---|
| Compute | ASRock/AMD **BC-250** (Cyan Skillfish APU, GPU gfx1013, 16 GB shared GDDR6) |
| Board case | **nyacom** BC-250 FlexATX printed case, with the **Apevia ITX-PFC500W** PSU inside |
| Clamshell | **Koah Weatherproof Hard Case 18×14×7** |
| Display | **ARZOPA A1M 17.3"** portable monitor, magnet-mounted in the lid |
| Keyboard | **Logitech MX Keys Mini** |
| Power entry | One fused IEC C14 inlet. Grid, a power station's AC outlet, or Elpis |

The listed parts come to about **US $450** plus the board, drives, cables and filament (late-2026 prices).

## 2. Build

Assemble the clamshell: [docs/HARDWARE.md](docs/HARDWARE.md) (layout, ports, power, **safety**). Check the PCIe 8-pin polarity with a multimeter before the first power-on.

## 3. Install

**CachyOS is the supported OS**, with **Limine** as the recommended bootloader (**GRUB** is supported). The mode switch only stops the GUI (`graphical.target`) and works the same with either bootloader. Follow [docs/INSTALL.md](docs/INSTALL.md): BIOS memory split, CachyOS, kernel parameters, GPU governor, host Ollama on Vulkan, N.O.M.A.D., then the verification checklist. Debian/Ubuntu is kept as a **best-effort, untested** appendix.

BIOS and kernel memory settings: [docs/hardware/BC250-GPU-MEMORY.md](docs/hardware/BC250-GPU-MEMORY.md).

## 4. Models

Two models are tested and working on a BC-250. Details, and the untested "reported to work" list, are in [docs/MODELS.md](docs/MODELS.md).

| Model | Command | Mode |
|---|---|---|
| Qwen3.5 9B (default) | `ollama pull qwen3.5:9b` | Desktop or headless server |
| Qwen3.6 35B-A3B, unsloth UD-IQ2_M | `ollama pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` | **Headless server mode only** |

## 5. Optional extras

- **[Elpis](docs/elpis/README.md)**, the companion solar power case: a LiFePO4 battery, a Victron inverter, solar and AC charging, and daisy-chain ports for 2-4 cases. Elpis (hope) is what stayed in Pandora's jar.
- **Cluster mode:** two or three boxes on a gigabit switch (for example a NETGEAR GS305E) can split a larger model with llama.cpp RPC. Design only, milestone M4. See [ARCHITECTURE §6](docs/ARCHITECTURE.md#6-clustering).
- **Other machines** (a laptop, a desktop GPU) can use the box over the LAN or share its model archive.

## Who it's for

- Households and neighborhoods in outage-prone areas (wildfire country, rural grids, storm paths).
- Preparedness and mutual-aid groups, CERT teams, and off-grid builders.
- Self-hosters who want a private assistant that isn't tied to a subscription.

## More docs

| Doc | Contents |
|---|---|
| [ARCHITECTURE](docs/ARCHITECTURE.md) | The software layers, from base OS to clustering |
| [ROADMAP](docs/ROADMAP.md) / [BACKLOG](docs/BACKLOG.md) | Milestones and starter issues |
| [INSTALLER-REQUIREMENTS](docs/INSTALLER-REQUIREMENTS.md) / [CLI-SPEC](docs/CLI-SPEC.md) | Requirements, acceptance criteria and command spec for the `pithos` installer and updater (`install`, `check`, `toggle`, `uninstall`). **Not built yet**; install by hand from INSTALL.md |
| [nomad/](nomad/README.md) | Pithos-maintained N.O.M.A.D. compose file: service audit, memory limits, diff from upstream |
| [BC250-HARDWARE-REFERENCE](docs/hardware/BC250-HARDWARE-REFERENCE.md) | Board details, power, LEDs, quirks |
| [CONTRIBUTING](CONTRIBUTING.md) | How to help, including hardware reports |
| [archive/](docs/archive/README.md) | Dropped designs and old docs, kept for reference only |

## Relationship to Project N.O.M.A.D.

[Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) (Crosstalk Solutions, Apache-2.0) supplies the offline library and AI chat front end. Pithos points it at the host's Vulkan Ollama instead of its bundled ROCm container, which can't use the gfx1013 GPU. Fixes that help everyone go **upstream**, not into a fork. Pithos is an independent community project, not affiliated with Crosstalk Solutions, ASRock or AMD.

## Safety

This project involves mains wiring, high-current 12 V power, lithium batteries and hot electronics. Get help if you aren't qualified. Never run the box with the lid closed. Nothing here is a substitute for real emergency services.

## License

[Apache License 2.0](LICENSE), the same license as Project N.O.M.A.D. Third-party models, firmware and content keep their own licenses.
