# Roadmap

Status: **pre-alpha / planning.** The milestones are ordered by dependency. Dates are deliberately left out until hardware testing starts.

| | Milestone | Outcome | Exit criteria |
|---|---|---|---|
| **M0** | **Docs** | This repo: mission, architecture, hardware, install guide, models, backlog | Owner review; first hardware report filed |
| **M1** | **Reproducible install (Arch/CachyOS primary)** | **CachyOS + host Vulkan Ollama (`ollama-vulkan`) + Project N.O.M.A.D. (upstream images, Pithos-maintained compose with memory limits) + Hermes on the default 9B, firewall on.** One idempotent installer and updater, `pithos install`, as specified in [INSTALLER-REQUIREMENTS](INSTALLER-REQUIREMENTS.md) (BIOS stays manual; Limine preferred, GRUB supported). Debian/Ubuntu is best effort and **untested**. | On a fresh CachyOS install: the second run reports 0 changed (REQ-IDEM); the checklist passes (Vulkan RADV GFX1013, GTT ~15.1 GiB (15466 MiB), governor active, Ollama 100% GPU, N.O.M.A.D. up with no `nomad_ollama` running); benchmark numbers recorded |
| **M2** | **Mode switch** | Boot entries for desktop/server/cluster on Limine and GRUB, `pithos mode` CLI (runtime GUI/headless switching via `pithos toggle` already ships in M1) | Switching modes survives a reboot; desktop and server each hit their memory budgets |
| **M3** | **N.O.M.A.D. integration** | Offline content pre-seeding (content disk, firewall, embeddings and scripted remote-Ollama configuration already ship in M1). A Vulkan path for N.O.M.A.D.'s own container is proposed **upstream**. | A fresh box reaches a working N.O.M.A.D. + AI chat + pre-seeded content with no manual web-UI steps |
| **M4** | **Cluster** | llama.cpp Vulkan+RPC build, `pithos-cluster.target`, cluster network on the NETGEAR switch, head/worker roles | 2-3 boxes serve a model that one box can't fit; results documented honestly |
| **M5** | **Image builder** | CachyOS-based image with layers 1-3, first-boot wizard, offline package cache | Flash USB → working box with no internet |
| **M6** | **Multi-distro testing** | Package lists per distro family; CI matrix. Push changes upstream to N.O.M.A.D. wherever upstream will accept them. | A Debian/Ubuntu path (best effort, untested today) passes the M1 checklist |

## Hardware testing

|  | Item | Notes | Status |
|---|---|---|---|
| [#22](https://github.com/BuboTheWise/Pithos/issues/22) | `[ ]` Determine nyacom case cover compatibility — neo vs classic | Was for the closed-case design ([archive](archive/README.md)); may no longer matter in the open clamshell | **Open, review** |
| [#23](https://github.com/BuboTheWise/Pithos/issues/23) | `[ ]` Build and test the single-unit closed-case cooling | Superseded: the clamshell never runs closed. Retarget to lid-open thermals of the clamshell unit | **Open, review** |
| [#24](https://github.com/BuboTheWise/Pithos/issues/24) | `[ ]` Benchmark the default 1G direct cluster interlink (two units) | `[ ]` | **Open** |

## Principles for every milestone

- **Upstream first.** Fixes that help everyone go to N.O.M.A.D., llama.cpp, Ollama or the BC-250 community projects, not into a Pithos fork.
- **Arch behavior stays the reference.** Multi-distro work must not change the CachyOS path.
- **Offline-capable.** Anything needed to rebuild a box should be archivable.
- **Mark what's unproven.** Use [UNVERIFIED] until a hardware report confirms it.

## Ideas under development

Notes that are not yet projects live in [docs/ideas/](ideas/README.md). They are untested, may change or be dropped, and are not part of the supported Pithos build.
