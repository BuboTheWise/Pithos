# Starter backlog

Issues are drafted here first and will be filed once the GitHub repo exists. Each one is tied to a [milestone](ROADMAP.md). Labels: `good first issue`, `hardware`, `docs`, `upstream`.

| # | Milestone | Title | Summary | Labels |
|---|---|---|---|---|
| 1 | M0 | First hardware report: BC-250 on CachyOS (primary) | Run [INSTALL](INSTALL.md) by hand and file a hardware report. Clear the [UNVERIFIED] marks on kernel version, Mesa/Vulkan driver, and the governor. Debian/Ubuntu path preserved in this doc but **untested**. | hardware |
| 2 | M0 | Benchmark the two tested BC-250 models | Run `tools/ollama-bench.sh` on `qwen3.5:9b` and `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` (headless server mode) at the tested 64K context, and add the numbers to MODELS.md. | hardware, good first issue |
| 3 | M0 | Measure power draw per mode | Measure watts at the wall for idle, desktop, and sustained server load. Validate the solar/Segway Cube estimates in HARDWARE.md. | hardware |
| 4 | M1 | `pithos install` / `update`: idempotent installer and updater (iteration 1) | Spec: [INSTALLER-REQUIREMENTS](INSTALLER-REQUIREMENTS.md) (requirements, ACs, build order A-K) and [CLI-SPEC](CLI-SPEC.md). Phases 0-8: preflight; system (pacman -Syu, kernel params on Limine/GRUB from `params.env`, TTM, swap, groups); governor (700 mV floor); `ollama-vulkan` + drop-in + warm-up; models (`qwen3.5:9b` default, optional headless-only `--server-model`); N.O.M.A.D. from upstream compose; ufw; Hermes install + config; summary. No version pins. | |
| 5 | M1 | `pithos check`: 18 read-only checks | Spec: CLI-SPEC §3. Expected values come from `params.env` (GTT 15466 MiB) and `pithos.conf`. `--quiet`, `--details`, `--json`. Exit 0 = no FAIL, 1 = any FAIL, 2 = script error. | |
| 6 | M1 | Firewall: ufw rules for Ollama and N.O.M.A.D. | CachyOS ships ufw on. Ollama is local-only by default; Docker bridges and, if chosen, the LAN are allowed to 11434. Docker-published 8080/9999 are restricted through `DOCKER-USER` (Docker bypasses ufw). Replaces `nftables/pithos.nft`. Spec: CLI-SPEC §2.4. | |
| 7 | M1 | Run N.O.M.A.D. on CachyOS | Decided (D11): deploy upstream `management_compose.yaml` + helper scripts unmodified, secrets generated once. Also propose Arch support and a non-interactive mode upstream. Record the N.O.M.A.D. version tested. | upstream |
| 8 | M2 | Boot entries for desktop/server/cluster (Limine + GRUB) | Read kernel params from `params.env` (fix the hard-coded `4194304` in `scripts/grub-pithos-generator.sh`). Drop `pithos-ollama-big.service` (port clash). | |
| 9 | M2 | `pithos mode` CLI | `pithos mode {desktop,server,cluster} [--once]`. Needs a one-shot mechanism on Limine as well as GRUB. Runtime GUI/headless switching is `pithos toggle` (M1, #20). | |
| 10 | M2 | Choose the desktop-mode small model | Choose the model that fits next to XFCE + Firefox + N.O.M.A.D., with measured memory use. | hardware |
| 11 | M3 | Script N.O.M.A.D.'s remote Ollama URL | Find a supported way (API/config) to set the AI Assistant remote URL without the web UI. If none exists, propose one upstream. | upstream |
| 12 | M3 | Propose a Vulkan Ollama option in N.O.M.A.D.'s AMD container path | Upstream feature request/PR: use the standard `ollama/ollama` image with `/dev/dri` (Vulkan) where ROCm doesn't support the GPU (e.g. gfx1013). | upstream |
| 13 | M4 | llama.cpp Vulkan+RPC build and cluster units | Pinned build recipe, `ggml-rpc-server` worker unit bound to the cluster interface, head `llama-server` unit. | |
| 14 | M4 | Cluster benchmark: 1 vs 2 vs 3 boxes | Measure tokens/s and maximum model size, and document capacity versus speed honestly. | hardware |
| 15 | M5 | `pithos-archive`: fetch, hash and record model provenance | Fetch to `archive/models/...` with README, LICENSE, SOURCE.txt and SHA256SUMS. Add a verify command. | good first issue |
| 16 | M5 | Offline image | CachyOS-based image with the governor, `ollama-vulkan`, Hermes and the default model preinstalled, plus a local package cache, so a box installs with no internet. Not iteration 1 (D9). | |
| 17 | M6 | Per-distro package map and CI matrix | Map Debian/Fedora/Arch package names for layers 1-3, and run container-based install tests. | upstream |
| 19 | M4 | Optional cluster mode: 27B Q4/Q5 at full 65k for Hermes, every box stays solo-capable | See the archived [clustering proposal](archive/PROPOSAL-optional-clustering-hermes-65k.md). Cluster head serves Qwen3.8-27B Q4_K_M/Q5_K_M at full 65k via llama.cpp RPC (item 13); `pithos-mode` (M2) returns any box to full solo. Success: quality uplift over 9B+ULTRA with honest capacity-vs-speed metrics (item 14). | hardware |
| 20 | M1 | `pithos toggle gui\|headless` | Runtime switch. It unloads and loads models (the server model only in headless) and switches the Hermes default. Spec: CLI-SPEC §4. | |
| 21 | M1 | `pithos uninstall` | Reverses the manifest, restores backups, keeps packages; `--purge-*` flags. Spec: CLI-SPEC §5. | |
| 22 | M0 | Pick the best 9B variant for the BC-250 | A/B test `qwen3.5:9b` against the candidates in [MODELS.md](MODELS.md#9b-variants-to-test-on-the-bc-250) (MTP draft, UD-Q4_K_XL, Q6_K, q8_0) at 64K: speed, 100% GPU, tool-call task. The winner becomes the installer default. | hardware |
