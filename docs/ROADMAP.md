# Roadmap — Stack-Ranked Order of Operations

Status: **pre-alpha / planning.** Zero timelines or calendar dates—ordered strictly by **dependency unlock and most real-world good per unit effort**. Finish each rank cleanly before widening scope.

![Pithos Stack-Ranked Roadmap](diagrams/roadmap.svg)

Diagram source: [diagrams/roadmap.d2](diagrams/roadmap.d2). Regenerate with `d2 --theme=200 --pad=32 docs/diagrams/roadmap.d2 docs/diagrams/roadmap.svg`.


| Rank | Milestone | Focus & Why It Sits Here | Exit Criteria |
|---|---|---|---|
| **1** | **M1 — Single-Box Reproducible Install (Vertical Slice)** | **Highest leverage / unlocks everything.** Idempotent `pithos install` on CachyOS (BC-250 reference + auto-detected non-BC-250 x86_64 fallback, [BACKLOG](BACKLOG.md) #4–#7, #61): `ollama-vulkan` + `Polygraph`-verified abliterated ~9B at 64K context + N.O.M.A.D. + Hermes + firewall on. | Fresh box converges; second run reports 0 changed; M1 checklist passes on real silicon with benchmark numbers recorded |
| **2** | **M2 / M3 — Day-One Appliance UX & Outage Survival** | **Most immediate human good per effort.** Turn a working Linux box into something any neighbor or family member can use: **"Pithos Home"** unified web portal (#62), zero-manual-setup pre-seeded N.O.M.A.D. (#11), `pithos mode` boot switching (#8–#9), and **grid-down low-power / battery-survival mode** (#64). | Non-technical user opens one local page for AI + offline library; box drops to minimal wattage in survival mode while keeping library & comms alive |
| **3** | **M5 — Signed, Sterile, Self-Replicating Offline USB & Recovery Kit** | **Multiplies every working box into many.** Host-agnostic builder (`tools/pithos-offline-build.sh`) usable on any Linux laptop or air-gapped Pithos box ([OFFLINE-USB-IMAGE-SPEC](specs/OFFLINE-USB-IMAGE-SPEC.md)): pre-bootstrapped companions (`Kryptos`, `Melos`, `Opsis`, `Pinax`, `Polygraph`), 40-char commit lockfile, SHA-256 + CVE/SBOM gate (#58), signed `manifest.json` with first-class community-key parity (`--pubkey`), and encrypted **Pithos Seed / Recovery Kit** (#63). | Fresh clone builds & signs USB → air-gapped box verifies signature/hashes and boots working out of the box; single-byte tamper aborts (A18–A20); dead box identity restores cleanly |
| **4** | **M7 — Core Reticulum Mesh, Community Portal & Trust Revocation** | **Connects neighbors with zero infrastructure.** Build **Reticulum (`RNS`)** into Pithos's core (Ethernet `AutoInterface` with no router/DHCP/DNS, plus Wi-Fi, LoRa, and packet radio), signed service-announce directory, RFC 8910 travel-router Wi-Fi captive portal (#53, #54, #59), and one-click **peer mute / trust revocation** for stolen or rogue nodes (#65). | Unmanaged Ethernet nodes auto-discover opted-in services; phone joining travel-router Wi-Fi lands on plain-language portal; revoked peer is cut off cleanly |
| **5** | **M8 — Hardened Hostile-Network OS, Security Toolkit & Defensive AI** | **Protects real communities under attack.** Strict public/private plane isolation, sandboxed rate-limited community containers, optional Kali-style self-audit/vulnerability toolkit, and local **defensive-AI IDS/log monitor** that flags scans/spoofing/floods and auto-quarantines abusive peers (#60). | Public community zone cannot reach admin/Hermes plane; simulated scan or flood triggers automated quarantine and operator alert within 16 GB budget |
| **6** | **M4 — Multi-Box Cluster (`llama.cpp` Vulkan+RPC)** | **Scales intelligence past 16 GB.** `pithos-cluster.target`, head/worker roles over 1 GbE switch (#13, #14, #24) once single-box and mesh foundations are solid. | 2–3 boxes reliably serve a larger model that one box cannot fit; throughput documented honestly |
| **7** | **M6+ — Multi-Distro Parity, Creative Companions & Cloud-Free Seeding** | **Broadest reach & long-term resilience.** Debian/Ubuntu CI parity, optional creative companion polish (`Melos` #57, `Opsis`), and peer-to-peer / I2P repo seeding (Forgejo/Radicle) so code survives with zero cloud dependency. | Secondary distro passes M1 checklist; companions install cleanly without affecting base memory budget |

*Note: M0 (Docs — repo mission, architecture, hardware, install guide, models, backlog) is the living foundation maintained continuously alongside every rank.*

## Actionable now vs. waits on bare-metal BC-250 hardware


You do not have to wait for a finished Pithos box to make progress across the roadmap:

| Track | Actionable right now (VMs, containers, or workstation GPU) | Gates on a real BC-250 Pithos box |
|---|---|---|
| **M1–M3 (Core install & models)** | Installer unit/Bats tests, compose validation, `Polygraph` scoring on the abliterated ~9B model | Real `pithos install` pass on CachyOS (Limine/GRUB, `gfx1013` GTT/TTM ~15.1 GiB, 700 mV governor, `ollama-vulkan` benchmarks) |
| **Companions (`Melos`, `Opsis`, `Kryptos`, `Pinax`)** | Full end-to-end audio/video/crypto workflows on workstation GPUs (`nvidia-24g` / `amd-rocm-24g`) and CLI/CI tests | On-device BC-250 `bc250-16g` rendering (ROCm is unusable on stock `gfx1013`; a Vulkan trial decides the engine), VRAM handoff and speed verification |
| **M5 (Signed offline image & CVE gate)** | Lockfile (`offline/image.lock`), SHA-256 verification, `minisign`/`ssh-keygen` manifest signing, and `osv-scanner`/`pip-audit`/`trivy` CVE gate in CI or VMs | Bare-metal air-gapped Room Test booting from the signed USB stick |
| **M7 (Core Reticulum & captive portal)** | Multi-node Reticulum `AutoInterface` peering, signed service-announce directory, and RFC 8910 captive-portal landing page tested across 2–3 Linux VMs | Real dumb-switch multi-box mesh test + USB-C travel router and LoRa (`RNode`) field test |
| **M8 (Hardened OS & defensive AI)** | Firewall zone templates, container sandboxing, Kali-style audit module packaging, and defensive-AI log/IDS triage rules tested in VMs | Live threat-simulation pass on actual Pithos hardware without exceeding the 16 GB memory budget |

## Local desktop tools

Standard and optional offline desktop and utility tools, tiered by disk size (128 GB SSD baseline for Tier 1, 256 GB / 512 GB+ for optional expanded packs), are listed in [LOCAL-TOOLS](LOCAL-TOOLS.md) ([BACKLOG](BACKLOG.md) #66).

## Specs

Deferred specifications live in [docs/specs/](specs/):

| Spec | Covers | Status |
|---|---|---|
| [OFFLINE-USB-IMAGE-SPEC](specs/OFFLINE-USB-IMAGE-SPEC.md) | M5 hybrid bootable USB that installs CachyOS + Pithos + starter models with zero internet (64 GB and 128 GB tiers); [BACKLOG](BACKLOG.md) item 16 | In progress: USB pipeline, `pithos usb` TUI and `--offline` verify gate merged; offline phases 0–8 and bootable image pending |
| [PEER-DISCOVERY-SPEC](specs/PEER-DISCOVERY-SPEC.md) | Zero-config Ethernet peer discovery on a dumb switch: link-local addressing, Avahi `_pithos-node._tcp` advert, `pithos peers`; [BACKLOG](BACKLOG.md) item 53 | Deferred until single-box M1 bringup works (post-M1) |
| [PITHOS-MESH-TRUST-SPEC](specs/PITHOS-MESH-TRUST-SPEC.md) | Zero-trust Pithos-to-Pithos comms with frictionless opt-in bonding (SAS code or group trust key), Reticulum as the identity/control-plane backbone across Ethernet, Wi-Fi, LoRa and radio, authenticated IP data plane, and conceptual voluntary compute pooling; [BACKLOG](BACKLOG.md) item 54 | Deferred (Phase 2+), after single-box M1 bringup and v1 peer discovery (#137) |

### Future empowerment modules

- **Optional local video creation (`Opsis`)** (companion repo [BuboTheWise/Opsis](https://github.com/BuboTheWise/Opsis), opt-in online via `tools/opsis-install.sh`, pre-bundled `bc250-16g` `Wan 2.2 TI2V-5B` baseline on M5 offline images). Planned: a Vulkan engine on BC-250 if the hardware trial passes, ROCm 10 for discrete AMD and ComfyUI for Intel ([Opsis hardware spec](https://github.com/BuboTheWise/Opsis/blob/main/docs/specs/amd-intel-support.md)).

- **Optional local music creation** (deferred, post-M1; [BACKLOG](BACKLOG.md) item 57). Being able to create music is also empowering, so once the standalone local music-creation tooling is mature it will be rolled directly into Pithos as an opt-in feature module (`pithos install --with-music`) alongside local AI and offline knowledge. It stays off by default and does not block M1 (#126, #115). Optional music-creation model checkpoints can ride on the swappable `PITHOS-MODELS` partition of the offline USB ([OFFLINE-USB-IMAGE-SPEC](specs/OFFLINE-USB-IMAGE-SPEC.md) §2.2).

- **Optional simple Python local web UI for ecosystem tools** (later-stage, way down the line; [BACKLOG](BACKLOG.md) item 67). After the core CLI and Hermes workflows are proven, an optional, local-only Python web UI that wraps the existing `melos`, `opsis`, `polygraph` and `kryptos` CLI verbs for launching and monitoring jobs, previewing outputs and adjusting presets, linked from the "Pithos Home" portal (#62). Accessibility for non-technical and assistive-technology users is a first-class requirement. Off or uninstalled on headless boxes with zero impact.

- **Hardware-agnostic distributed `Opsis` render workers** (later; [BACKLOG](BACKLOG.md) item 68). Primary, first-class target, lowest common denominator first: a handful of 16 GB BC-250 Pithos boxes working together, with zero dependency on a big discrete GPU. Non-Pithos Linux, Mac, or 24 GB+ GPU hosts running `Opsis` are seamless optional peers on the same capability-based queue when available. Simple file/queue handoff and `--shard K/N`, with `opsis assemble` stitching finished clips into `final.mp4`.

## Hardware testing

|  | Item | Notes | Status |
|---|---|---|---|
| [#22](https://github.com/BuboTheWise/Pithos/issues/22) | `[ ]` Determine cover compatibility for [nyacom's case](../third_party/nyacom-bc250-case/) — neo vs classic | Was for the closed-case design ([archive](archive/README.md)); may no longer matter in the open clamshell | **Open, review** |
| [#23](https://github.com/BuboTheWise/Pithos/issues/23) | `[ ]` Build and test the single-unit closed-case cooling | Superseded: the clamshell never runs closed. Retarget to lid-open thermals of the clamshell unit | **Open, review** |
| [#24](https://github.com/BuboTheWise/Pithos/issues/24) | `[ ]` Benchmark the default 1G direct cluster interlink (two units) | `[ ]` | **Open** |

## Principles for every milestone

- **Upstream first.** Fixes that help everyone go to N.O.M.A.D., llama.cpp, Ollama or the BC-250 community projects, not into a Pithos fork.
- **Arch behavior stays the reference.** Multi-distro work must not change the CachyOS path.
- **Offline-capable.** Anything needed to rebuild a box should be archivable.
- **Mark what's unproven.** Use [UNVERIFIED] until a hardware report confirms it.
- **Most value for the least cost and effort.** Every addition must earn its cost.

## Ideas under development

Notes that are not yet projects live in [docs/ideas/](ideas/README.md). They are untested, may change or be dropped, and are not part of the supported Pithos build. Current notes include a Tesla P40 add-on and [nodes that detect each other and their roles](ideas/node-roles-and-discovery.md).

## Efficiency work

Nothing here is a Pithos speed or power result unless it says so. **[UNVERIFIED on Pithos]** unless marked otherwise.

**Key finding (calculated / third-party, not a Pithos bench):** on the two tested models the KV cache at 64K `q8_0` is small — about **1.06 GiB** for the 9B and **0.66 GiB** for the 35B-A3B (from the published Hugging Face configs). Shrinking KV further buys little. The real cost is **re-reading a long prompt**. At a published stock-board prefill of about 143 tok/s, **32K tokens is about 3.7 minutes** of prompt processing (about 7.5 minutes at 64K). Those speeds are other builders' numbers on differently tuned boards, not Pithos measurements. A cache miss or a bloated prompt costs minutes; a smaller KV does not.

Work in this order. Full list: [BACKLOG.md](BACKLOG.md) items 35–52.

1. **Measure first.** No Pithos tokens-per-second, prefill, or time-to-first-token is recorded yet. Record prefill at filled depth (2K / 8K / 16K / 32K), warm vs cold second turns (shared prefix: cache hit or full re-read), and wall watts idle / prefilling / generating. Cheap, and it decides everything else. Extends items 2, 3 and 32.
2. **Cut the idle power floor.** One Pithos unit measured about **166 W lightly loaded** and **189 W with the 9B generating**. Idle dominates joules per token and solar runtime. Measure what that 166 W is made of, then try lower GPU clocks. **Sleep and Wake-on-LAN are unproven on this board** (conflicting community reports; no documented BC-250 WoL). Treat sleep as an experiment, not a feature. Ties to Elpis runtime (item 34) and gap 6.
3. **Keep the prompt cache alive.** These hybrid models only reuse a prompt if a checkpoint exists. The installer pins a **single Ollama slot**, so Hermes and N.O.M.A.D. share it: a N.O.M.A.D. question can force a multi-minute re-read of Hermes's context. Test it, then give each client its own slot if it thrashes.
4. **Shrink what goes into the prompt.** Compress Hermes earlier on a slow node; prune old tool output without a model call; turn thinking off for routine work. If using MemChorus, keep orientation as pointers and one **shared token budget** with N.O.M.A.D.'s retrieval cap (upstream default: at most **2,500 tokens** of retrieved context on 4–8B models).
5. **Node roles over the LAN, not RPC, plus a precomputed Qdrant snapshot.** RPC pooling adds capacity, not speed. Starting roles (idea only): **General Purpose** (interactive box, `qwen3.5:9b`), **Headless** (no desktop, Qwen3.6-35B-A3B UD-IQ2_M serving the LAN), optional **AI off** (Ollama disabled, still advertises, no AI work, memory free for gaming or other work). Indexing / Aedifico / snapshot-holder jobs are later possibilities. HTTP on the ordinary LAN; local fallback. Build the knowledge index once and ship it as a Qdrant snapshot so a fresh box does not spend days embedding. [node roles and discovery](ideas/node-roles-and-discovery.md).

## Open gaps and honest truths

Pithos is early, and these are the things we know it doesn't do well yet. Writing them down is part of the design: a builder should know what they are getting.

### What Pithos is, and isn't

- **It is capability and options when there is nothing else.** Picture a household or neighbourhood with no local AI, no reliable internet and no cloud account. A box that answers questions, searches an offline library and works on a solar pack is a very large step up from nothing.
- **It is not a competitor to a 3090 rig.** A GPU workstation in an office will run bigger models, faster. Pithos does not try to win that race. It tries to be cheap, quiet, portable, low-power and self-contained.
- **It serves individuals first, then communities.** A community here means a group of empowered individuals who choose to pool what they have. Pooling should add options. It should never take away anyone's independence.
- **It is for defense and empowerment only.** Protecting and understanding your own systems and network, learning, and being self-reliant. Not for anything illegal, and not for harming others.

### Honest limits

- Small, heavily quantized models make mistakes and state wrong things confidently. Treat answers as a starting point, check them against the offline library, and don't rely on them alone for medical, legal or safety decisions.
- Clustering adds capacity, not speed. See [CLUSTERS.md](CLUSTERS.md): nothing there is tested on Pithos yet.
- Most numbers in these docs are estimates or other builders' reports. Anything not measured on Pithos is marked untested.
- One box draws roughly 166-189 W at the wall (measured on one unit). That is a real load for a solar pack.

### Gaps we are looking at

Each of these is an idea, not a commitment. Pull requests and measurements are welcome.

| # | Gap | Why it matters | Idea |
|---|---|---|---|
| 1 | **An offline library the AI can actually use** | A library you can only browse is a shelf. A model with no sources makes things up. | Make the assistant search the offline library and cite the article it used, building on what [Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) already provides for document search. Measure retrieval speed and answer quality on the box. Don't rebuild the knowledge layer. |
| 2 | **Usable by people who didn't build it** | If only the builder can operate it, it helps one person. | A first-boot guide, a single landing page on the box, and a printed one-page "how to use it". The board has no Wi-Fi, so a box that serves its own Wi-Fi needs an external access point or adapter. Document that as extra hardware, and test it. |
| 3 | **Mixed hardware** | Real communities have a mix: some BC-250 boards, some laptops, some old GPUs. | Treat the OpenAI-compatible HTTP API as the one shared contract, behind a router, so any machine can serve a model. Only pool over RPC between identical llama.cpp builds. Mixing different GPUs in one pooled model is untested. |
| 4 | **Teach mode** | Capability without skill is wasted. | Guided, offline lessons where the assistant coaches rather than just answers. Include safe exercises for securing your own systems and network. Use the education tools in the library instead of writing a new curriculum. |
| 5 | **Low-bandwidth messaging when networks are down (LoRa mesh)** | When the internet and phone networks fail, short text is still useful over long distances. | Research a gateway so a box can answer short text questions over a LoRa mesh such as [Meshtastic](https://meshtastic.org). Needs a radio (extra hardware). Check privacy and encryption before recommending anything. |
| 6 | **Power** | The solar pack is the point. A box at 166-189 W is a heavy load. | Measure idle, loaded and generating watts for each mode. Try lower GPU clock profiles. Try keeping a second box asleep until it's needed. Resize the solar and battery guidance from measured numbers. |
| 7 | **Survivability and repair** | Offline only counts if the box still works in year three. | Keep spare-part and repair notes. Add disk imaging and backups. Archive models with checksums (see `pithos-archive`). Add updates from a USB stick. Add a dust and heat check. |
| 8 | **Honest limits, stated where people will see them** | Over-promising hurts the people who trust the box most. | Show a short "what this can and can't do" notice on the box's own landing page, and keep the untested banners in the docs. |
