# Pithos

<p align="center"><img src="assets/images/pithos-hero.jpg" alt="Pithos: a portable local-AI server in a rugged hard case" width="720"></p>

<p align="center"><em>Photos were retouched to clean up the background.</em></p>

> Every evil flew out of the jar. Only Hope stayed inside, under the rim, and did not fly out.
>
> after Hesiod, *Works and Days* (c. 700 BC)

**An offline AI and knowledge box that you own, and that keeps working when the grid and the internet don't.**

A *pithos* is the large Greek storage jar from the story usually told as "Pandora's box". When everything else had escaped the jar, hope was still inside. This project tries to build that kind of container: a sturdy box that holds what a community needs when things go wrong.

## Why Pithos exists

When an AI and your reference library live on someone else's servers, whoever runs them decides what it is allowed to say, what it is allowed to do, and whose truth it tells. Pithos puts the model, the library, and the keys on open hardware you own and can inspect, audit, and repair, so nobody else holds the leash. It is built to be copied, shared, and improved by the people who use it, and to help neighbors stand on their own feet together.

**Companion song — "Hope Stayed in the Jar":** Pithos was already underway to solve these exact problems when we came across [Telosapien](https://www.youtube.com/@telosapien)'s song ["Working as Intended (Official Original)"](https://www.youtube.com/watch?v=Z6_ENp_fO_Y), which lays out the same warning better than almost anything else. Please go watch it and support Telosapien's work. *"Hope Stayed in the Jar"* is our musical response to that video—agreeing with its warning, then answering it with dark hope: people who hold their own keys, keep their own knowledge, and stand together with their neighbors.

- Listen: [hope-stayed-in-the-jar.mp3](assets/audio/hope-stayed-in-the-jar.mp3)
- Lyrics & philosophy: [docs/hope-stayed-in-the-jar-wip.md](docs/hope-stayed-in-the-jar-wip.md)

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

**What Pithos is for.** Pithos is about defense and empowerment: running your own AI on your own hardware so you can understand, monitor and protect your own network and systems. Use it on equipment you own and for security testing you are explicitly authorized to do. It is not for attacking other people's systems, stealing or disrupting anything, or anything illegal or nefarious. Some models listed here are uncensored because a security assistant should not refuse to explain how an attack works when you are trying to stop it. That is a convenience for defenders, not a way around the law, and what you do with it is on you.

## 1. Parts (BOM)

Full list with links and prices: **[docs/HARDWARE.md, Bill of materials](docs/HARDWARE.md#bill-of-materials-one-unit)**.

| Part | Reference choice |
|---|---|
| Compute | ASRock/AMD **BC-250** (Cyan Skillfish APU, GPU gfx1013, 16 GB shared GDDR6) |
| Board case | [nyacom](https://github.com/nyacom)'s BC-250 FlexATX printed case ([buy the official kit on eBay](https://www.ebay.com/itm/236997099720?var=537406080449); [Printables 1737913](https://www.printables.com/model/1737913); [backup copy](third_party/nyacom-bc250-case/)), with the **Apevia ITX-PFC500W** PSU inside |
| Clamshell | **Koah Weatherproof Hard Case 18×14×7** |
| Display | **ARZOPA Z1RC 16"** 2.5K portable monitor, magnet-mounted in the lid |
| Keyboard | **Logitech MX Keys Mini for Business** (Logi Bolt receiver in the box) |
| Power entry | One fused IEC C14 inlet. Grid, a power station's AC outlet, or Elpis |

The listed parts come to about **US $450** plus the board, drives, cables and filament (late-2026 prices).

## 2. Build

Assemble the clamshell: [docs/HARDWARE.md](docs/HARDWARE.md) (layout, ports, power, **safety**). Check the PCIe 8-pin polarity with a multimeter before the first power-on.

## 3. Install

The primary path is the `pithos` CLI. From the repository root, first preview the install (exit code 10 means changes are pending):

```fish
sudo python3 bin/pithos install --dry-run
```

Then install and verify:

```fish
sudo python3 bin/pithos install; and python3 bin/pithos check
```

If the installer exits with code 3, reboot and rerun `sudo python3 bin/pithos install`. Other exit codes and recovery are listed in [INSTALL.md](docs/INSTALL.md#exit-codes).


**CachyOS is the supported OS**, with **Limine** as the recommended bootloader (**GRUB** is supported). The mode switch only stops the GUI (`graphical.target`) and works the same with either bootloader. Follow [docs/INSTALL.md](docs/INSTALL.md): BIOS memory split, CachyOS, kernel parameters, GPU governor, host Ollama on Vulkan, N.O.M.A.D., then the verification checklist. Debian/Ubuntu is kept as a **best-effort, untested** appendix: [INSTALL.md, Appendix A](docs/INSTALL.md#appendix-a-debian--ubuntu-best-effort-untested), with the original full Debian 13 guide in [docs/archive/INSTALL-DEBIAN13.md](docs/archive/INSTALL-DEBIAN13.md).

BIOS and kernel memory settings: [docs/hardware/BC250-GPU-MEMORY.md](docs/hardware/BC250-GPU-MEMORY.md).

## 4. Models

Exactly **two** models are tested on a BC-250. Nothing else is. Full tables, KV/context notes, archive commands and the untested lists are in [docs/MODELS.md](docs/MODELS.md).

| Model | Ollama | Hugging Face | Mode | Size | Archive |
|---|---|---|---|---|---|
| **Qwen3.5 9B** (Q4_K_M), the **default** | [`ollama pull qwen3.5:9b`](https://ollama.com/library/qwen3.5:9b) | Weights: [Qwen/Qwen3.5-9B](https://huggingface.co/Qwen/Qwen3.5-9B). GGUF: [unsloth/Qwen3.5-9B-GGUF](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF), file **`Qwen3.5-9B-Q4_K_M.gguf`**. Ollama's `9b` tag is that Q4_K_M plus a vision projector. | Desktop or headless server | 6.6 GB | Download the GGUF from Hugging Face and keep a copy so you are not dependent on Ollama's registry. Example: `curl -L -O https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/main/Qwen3.5-9B-Q4_K_M.gguf`, then `printf 'FROM ./Qwen3.5-9B-Q4_K_M.gguf\n' > Modelfile; ollama create qwen3.5-9b-q4km -f Modelfile`. |
| **Qwen3.6 35B-A3B**, unsloth UD-IQ2_M | `ollama pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` | Repo: [unsloth/Qwen3.6-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF). File: [Qwen3.6-35B-A3B-UD-IQ2_M.gguf](https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF/blob/main/Qwen3.6-35B-A3B-UD-IQ2_M.gguf) (11.52 GB). Base: [Qwen/Qwen3.6-35B-A3B](https://huggingface.co/Qwen/Qwen3.6-35B-A3B). | **Headless server mode only** | 11.5 GB (10.7 GiB) | Same: `curl -L -O https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF/resolve/main/Qwen3.6-35B-A3B-UD-IQ2_M.gguf`, then `printf 'FROM ./Qwen3.6-35B-A3B-UD-IQ2_M.gguf\n' > Modelfile; ollama create qwen3.6-35b-a3b-iq2 -f Modelfile`. |

<p align="center"><img src="assets/images/pithos-power-189w.jpg" alt="Plug-in meter reading about 189 W while the prototype runs Qwen3.5 9B" width="480"><br><em>About 189 W at the wall while running the Qwen3.5 9B (prototype, plug-in meter).</em></p>

> **NOT TESTED by Pithos: community-reported or unverified. Use at your own risk.** 9B variants, "reported to work" models, and security / red-team assistants live only in [MODELS.md, Untested](docs/MODELS.md#untested). None of those rows is a test result.

## 5. Optional extras

- **[Elpis](docs/elpis/README.md)**, the companion solar power case: a LiFePO4 battery, a Victron inverter, solar and AC charging, and daisy-chain ports for 2-4 cases. Elpis (hope) is what stayed in Pandora's jar.
- **Cluster mode:** two or three boxes on a gigabit switch (for example a NETGEAR GS305E) can split a larger model with llama.cpp RPC. Design only, milestone M4. See [ARCHITECTURE §6](docs/ARCHITECTURE.md#6-clustering). An untested alternative is [nodes that detect each other and their roles](docs/ideas/node-roles-and-discovery.md) over the ordinary LAN, without RPC.
- **Other machines** (a laptop, a desktop GPU) can use the box over the LAN or share its model archive.
- **[Opsis](https://github.com/BuboTheWise/Opsis)**, the local AI video production companion (MIT; renders with Apache 2.0 Wan 2.2 through [WanGP](https://github.com/deepbeepmeep/Wan2GP), and assembles with `ffmpeg`). It is the visual sister of [Melos](https://github.com/BuboTheWise/Melos): Melos makes the song, Opsis plans, checks and assembles the pictures. It is optional and never installed by `pithos install`; add it with [`tools/opsis-install.sh`](tools/opsis-install.sh). See [INSTALL.md, Opsis](docs/INSTALL.md#opsis-optional-video-companion).

## Who it's for

- Households and neighborhoods in outage-prone areas (wildfire country, rural grids, storm paths).
- Preparedness and mutual-aid groups, CERT teams, and off-grid builders.
- Self-hosters who want a private assistant that isn't tied to a subscription.

## More docs

| Doc | Contents |
|---|---|
| [ARCHITECTURE](docs/ARCHITECTURE.md) | The software layers, from base OS to clustering |
| [CLUSTERS](docs/CLUSTERS.md) | Cluster theory (untested): RPC pooling, specialized boxes, replicas |
| [CLUSTER-1GBE](docs/CLUSTER-1GBE.md) | Plain gigabit (untested): no switch for 2 nodes, 1GbE switch for 3+ |
| [CREDITS](docs/CREDITS.md) | Standing on others' work: [nyacom](https://github.com/nyacom)'s [case](third_party/nyacom-bc250-case/), N.O.M.A.D., and upstream tools |
| [ROADMAP](docs/ROADMAP.md) / [BACKLOG](docs/BACKLOG.md) | Milestones, starter issues, and [open gaps](docs/ROADMAP.md#open-gaps-and-honest-truths) |
| [INSTALLER-REQUIREMENTS](docs/INSTALLER-REQUIREMENTS.md) / [CLI-SPEC](docs/CLI-SPEC.md) | Requirements, acceptance criteria and command spec for the `pithos` installer and updater (`install`, `check`, `toggle`, `uninstall`). Implemented in [`bin/pithos`](bin/pithos); use [INSTALL.md](docs/INSTALL.md) |
| [nomad/](nomad/README.md) | Pithos-maintained N.O.M.A.D. compose file: service audit, memory limits, diff from upstream |
| [BC250-HARDWARE-REFERENCE](docs/hardware/BC250-HARDWARE-REFERENCE.md) | Board details, power, LEDs, quirks |
| [CONTRIBUTING](CONTRIBUTING.md) | How to help, including hardware reports |
| [archive/](docs/archive/README.md) | Dropped designs and old docs, kept for reference only |
| [ideas/](docs/ideas/README.md) | Ideas under development (untested, not part of the supported build) |
| [OFFLINE-USB-IMAGE-SPEC](docs/specs/OFFLINE-USB-IMAGE-SPEC.md) | Deferred M5 spec: hybrid bootable USB that installs CachyOS + Pithos offline (64 GB and 128 GB tiers) |
| [PEER-DISCOVERY-SPEC](docs/specs/PEER-DISCOVERY-SPEC.md) | Deferred post-M1 spec: zero-config Ethernet peer discovery on a dumb switch (`pithos peers`) |
| [PITHOS-MESH-TRUST-SPEC](docs/specs/PITHOS-MESH-TRUST-SPEC.md) | Deferred Phase 2+ spec: zero-trust mesh with opt-in bonding and Reticulum as the multi-transport backbone |

## Relationship to Project N.O.M.A.D.

[Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) (Crosstalk Solutions, Apache-2.0) supplies the offline library and AI chat front end. Pithos points it at the host's Vulkan Ollama instead of its bundled ROCm container, which can't use the gfx1013 GPU. Fixes that help everyone go **upstream**, not into a fork. Pithos is an independent community project, not affiliated with Crosstalk Solutions, ASRock or AMD. Credit, stance, and how Pithos integrates N.O.M.A.D.: [CREDITS.md](docs/CREDITS.md).

## Credits

Pithos stands on other people's work. The board case this box is built around was **designed by [nyacom](https://github.com/nyacom)**. Please [buy the official printed kit on eBay](https://www.ebay.com/itm/236997099720?var=537406080449) to support them, and treat the [Printables page](https://www.printables.com/model/1737913) as the canonical source. This repo keeps an unmodified [backup copy](third_party/nyacom-bc250-case/) so a build can still be finished if that page ever goes away; it is not a replacement for the upstream. The case files are licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode), not Apache-2.0.

Full credit, including Project N.O.M.A.D. and other upstream tools: [CREDITS](docs/CREDITS.md).

## Safety

This project involves mains wiring, high-current 12 V power, lithium batteries and hot electronics. Get help if you aren't qualified. Never run the box with the lid closed. Nothing here is a substitute for real emergency services.

## License

Pithos's own work is under the [Apache License 2.0](LICENSE), the same license as Project N.O.M.A.D. Third-party models, firmware and content keep their own licenses. In particular, [nyacom](https://github.com/nyacom)'s case files in [third_party/nyacom-bc250-case](third_party/nyacom-bc250-case/) are **not** under Apache-2.0; they are [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode).

> **Bring your own hardware:** While the AMD BC-250 is our reference low-cost build, `pithos install` and the offline image auto-detect non-BC-250 x86_64 machines and gracefully skip BC-250-only tuning (TTM/GTT/governor) so anyone can run Pithos on whatever hardware they have that meets basic RAM and disk minimums (see [HARDWARE.md](docs/HARDWARE.md#running-pithos-on-non-bc-250-hardware)).
