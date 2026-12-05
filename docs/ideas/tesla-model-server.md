# Idea: a headless Tesla P40 model server

> **Status: idea under development.** Untested. Not a project yet. Not part of the supported Pithos build. Name undecided. Figures dated **2026-12-03**. Anything marked **(est.)** is an estimate, not a measurement on a Pithos unit.

Working title only. Pithos nodes and communities could pool one chassis with **1 or 2 used Tesla P40 cards** for heavier models such as **Qwen3.8 27B** at Hermes' **64k-token** context. Atomic, single-purpose: wall power and Ethernet, one OpenAI/Ollama-compatible API, nothing else.

## Why not replace the BC-250 in Pithos

A feasibility study of swapping the BC-250 for a Tesla card concluded: **do not replace the BC-250.** It stays the **reference build** and the only hardware this repo treats as the Pithos box (portable clamshell, solar-pack story, tested models). A P40 does not fit [nyacom's case](../../third_party/nyacom-bc250-case/) plus the Koah stack. Pascal is slow at long-prompt prefill, the driver branch (R580) ends around mid-2028, and wall draw while a model is resident is a poor match for Elpis unless the box sleeps.

This idea is an **optional add-on**: a closet/garage inference server that Pithos nodes call over the LAN, with the local 9B as fallback. It is justified only when **price per GB of VRAM and sharing** matter more than speed, portability, or a long driver life.

## Will it run Qwen3.8 27B with enough context for Hermes?

Hermes needs **at least 64,000 tokens** of context and refuses smaller windows. Qwen3.8 27B has 64 layers but only **16 full-attention layers**, 4 KV heads, head_dim 256 ([HF config](https://huggingface.co/Qwen/Qwen3.8-27B/raw/main/config.json)). KV cache is small: **64 KiB/token f16, 34 KiB q8_0, 18 KiB q4_0**.

Ollama tags checked 2026-12-03: `qwen3.8:27b` is 18 GB Q4_K_M / 30 GB Q8_0; `orcarouter/Qwen3.8-27B-Uncensored` has q4_K_M 18, q5_K_M 20, q6_K 23, q8_0 30 GB (vision projector included). Text-only GGUF from [6block](https://huggingface.co/6block/Qwen3.8-27B-GGUF): Q4_K_M 16.5 GiB, Q5_K_M 18.7, Q6_K 21.0, Q8_0 26.1.

Budget: 24 GB card ≈ **22.4 GiB usable** (about 1.5 GiB CUDA overhead per card).

| Config at 64k context | Needs (GiB) | 1x P40 (22.4 usable) | 2x P40 (44.8) |
|---|---|---|---|
| Q4_K_M, q8_0 KV | 20.3 | **YES** (the one working recipe) | yes |
| Q4_K_M, f16 KV | 22.2 | no (zero headroom) | yes (23.7) |
| Q5_K_M, q8_0 KV | 22.5 | no | yes (24.0) |
| Q5_K_M, q4_0 KV | 21.5 | yes, quality risk | yes |
| Q6_K, any KV | 23.8–26.7 | **no** | yes (28.2 at f16) |
| Q8_0, any KV | 28.9–31.8 | **no** | **yes (33.3 at f16, ~11 GiB spare)** |

At 16k and 32k, Q4_K_M fits one card in every KV type; Q5_K_M fits with q8_0. Ollama's vision tower adds about 0.3–1.8 GiB; the yes/no answers stay the same.

**Concurrency:** each Hermes session needs its own 64k slot. One card = **one** Hermes user. Two cards at f16 KV ≈ **two** sessions (est.).

**Speed (published; Pascal is slow, not measured on Pithos):**

| Setup | Generation | Prompt processing | Status |
|---|---|---|---|
| 1 P40, 27B Q4, llama.cpp, empty context | **12.1 tok/s** | 251 tok/s at 0 depth, 149 at 32k | [Zenn P40 test](https://zenn.dev/phpmyadmin/articles/p40-24gb-llamacpp), measured |
| same, at 32k depth | **10.6 tok/s** | a **32k prompt ≈ 3 min** (173 s, est. from the depth sweep); 8k ≈ 35 s; **64k ≈ 8 min (extrapolated)** | same |
| 2 P40, tensor split, llama-server, 27B Q6, no MTP | **14.5 tok/s at 32k** (11.3 at 128k) | 256–267 tok/s; **32k prompt ≈ 2 min** | [p40bench](https://github.com/jdkruzr/p40bench), measured |
| same with MTP | **24.3 tok/s at 32k** (17.6 at 128k) | same prefill | p40bench |
| 2 P40, plain Ollama layer split | about 1-card speed | about 1-card speed | capacity only |

A warm prefix cache makes later turns fast. Ollama 0.34+ has MTP tags but forces one slot, had a CUDA regression ([issue 18541](https://github.com/ollama/ollama/issues/18541)), and is untested on Pascal.

Faster on the same cards: **Qwen3.6-35B-A3B** about 49 tok/s on one P40 (published); Q4 + 64k does **not** fit one card (23.4 GiB); a Q3-class quant does. Two cards: yes at any quant. Quality is below the dense 27B.

**Verdict:** one P40 works for a single Hermes user but feels slow (minutes on a cold 32k prompt, 10–12 tok/s). Two P40s are the comfortable Hermes box (Q8_0, 64k–128k, two sessions).

## The unit (atomic chassis)

One chassis, one PSU, one cooling path. Plugs into **wall power and Ethernet only**. No monitor or keyboard after setup. Variants **-1** (one P40, 24 GB) and **-2** (two P40, 48 GB) share the case, board and PSU.

| Part | Choice | Price (USD, used, 2026-12-03) |
|---|---|---|
| GPU | Tesla P40 24 GB, pulled/server-pull; burn-in on arrival | about **302** each |
| CPU | Ryzen 5 5600G (iGPU for install console, then unused) | about 129 |
| Board | Used ATX B450/B550; for -2 prefer CPU lanes **x8/x8** | about 72–94 |
| RAM / NVMe | 16 GB DDR4; 500 GB–1 TB NVMe | about 40–60 / 50–60 (est.) |
| PSU | 750 W, **at least four PCIe 6+2** outputs; PCIe-to-EPS adapters (P40 uses the EPS pinout — never a PCIe cable in that socket) | about 69 + adapters |
| Cooling | Blower/duct shroud per card; power limit 150–180 W | about 40 per card |
| Case | ATX mid-tower, front mesh, ≥330 mm GPU clearance | about 60–100 (est.) |

**Cost (est., 2026-12-03):** **-1 about 870–900 USD**, **-2 about 1,200–1,250 USD**. Cheapest single-card path: a used Z440-class workstation about 555–600 USD (est.); a poor base for a second P40.

**Power (est., no wattmeter on this build):**

| State | -1 | -2 |
|---|---|---|
| Suspended / off with wake-on-LAN | 2–5 W | 2–5 W |
| Idle, no model | 30–45 W | 40–55 W |
| Idle, model resident (P0 if not forced down) | 80–110 W | 120–170 W |
| Generating (27B) | 180–230 W | 280–380 W |

Sleep plus wake-on-LAN is what keeps the electricity small (about 45 vs 240 USD/yr at 0.30 USD/kWh, est.). A BC-250 was measured at about **166 W** lightly loaded and **189 W** with the 9B generating; a P40-1 idles lower **only if it sleeps or unloads**.

**Software:** CachyOS/Arch with `nvidia-580xx` (R580 is the last Pascal branch, support to about **mid-2028**), CUDA 12.x `sm_61`. **Ollama by default** (what Pithos and N.O.M.A.D. already speak); **llama-server** for MTP / tensor split on -2. Bind Ollama to localhost; put **Caddy or LiteLLM** (API keys) or **WireGuard** in front. Ollama has no auth. Set `OLLAMA_CONTEXT_LENGTH=65536` explicitly.

## Pooling

For a household or a small circle (about 3–10 people), not a data center.

**Discovery (in this order):**

1. A static LAN name (DHCP reservation + local DNS).
2. mDNS (`*.local`) — zero config on Linux/macOS; does not cross a VPN.
3. One config line on each client (`TESLA_URL=…` or equivalent).
4. Between sites, WireGuard.

**Wake and fallback (design only, untested):** clients try the server with a short timeout; if it is asleep, send a wake-on-LAN packet and wait about 60–90 s; if still down, use the **local Pithos model** and say so. Small/short tasks stay local; heavy work (long context, agent loops, 27B quality) goes to the server.

**Auth and fair use:** never expose port 11434 raw. Reverse proxy with per-user keys, or WireGuard-only (no public port). Quotas via LiteLLM if needed. **-1 serves one active Hermes user; -2 about two.** Queue the rest. Split electricity from a smart plug; no prompt/response logging by default. **Whoever runs the server can technically read prompts** — sensitive work stays on a local node.

**llama.cpp RPC with BC-250 nodes is a bad idea:** latency-bound on gigabit, the slowest device paces the rest, and the [RPC README](https://github.com/ggml-org/llama.cpp/tree/master/tools/rpc) calls it fragile and insecure. Use Pithos boxes as **clients and local fallback**, not as shards.

## Alternatives

| Option | VRAM | Price (cards, used, 2026-12) | 27B + 64k Hermes | Notes |
|---|---|---|---|---|
| 1× P40 | 24 GB | about 302 | Yes: Q4_K_M + q8 KV, 1 session | slow prefill, loud, driver EOL ~2028 |
| 2× P40 | 48 GB | about 604 | Yes up to Q8_0 f16 KV | cheapest 48 GB |
| **Used RTX 3090** | 24 GB | about **1,690** | Same fit as one P40 | about 3× generation, quieter, supported longer |
| **2× RTX 3060 12 GB** | 24 GB | about 700 | Yes for Q4_K_M + q8 KV | quiet, modern driver; no extra VRAM vs one P40 |

A 3090 is the better single-user speed choice. A P40 pair is the cheapest 48 GB. 2× 3060 is the safe quiet/supported choice. This add-on only wins on **USD per GB** and sharing.

## Risks and kill criteria

**Risks:** R580 end of life ~mid-2028; used-card wear and fakes; cooling/noise; idle watts if it never sleeps; slow 27B prefill on one card; software drift; a shared box is a trust model.

**Stop and reconsider if:**

1. Card ECC/Xid errors in a 24 h burn-in.
2. Generation on 27B Q4_K_M under **8 tok/s at 32k** on -1.
3. Wall idle with model loaded over **120 W** on -1 after tuning, and sleep does not work on R580.
4. Noise over **50 dB(A)** at 1 m with the power limit.
5. P40 price above about **450 USD** (a used 3090 starts to look better).
6. llama.cpp or Ollama drops **CC 6.1** before 2028 and a pinned build cannot serve current models.

## Working title (name undecided)

Eight candidates. Quick collision check only on 2026-12-03. Do a registry check before picking one.

| # | Name | Rationale |
|---|---|---|
| 1 | **Hydria** | The water-carrying jar, sibling of the pithos: carries the water to the village. |
| 2 | **Briareus** | One of the hundred-handed giants: many hands serving many users from one body. |
| 3 | **Kyathos** | The ladle that dips wine from the big jar: ladling inference out for everyone. |
| 4 | **Stamnos** | A storage jar, a pithos cousin; neutral and pronounceable. |
| 5 | **Ptynx** | An old Greek word for an owl; sits with the project's owl names. |
| 6 | **Aigolios** | Another ancient Greek owl word; obscure, unlikely to collide. |
| 7 | **Krater** | The communal mixing bowl: pooling and sharing (similar sound to an existing GPU-cluster platform). |
| 8 | **Hecatoncheir** | The hundred-handed ones: the same idea as Briareus, group name. |

## Sources

Checked 2026-12-03. Prices are used-market USD.

- Qwen configs: [Qwen3.8-27B](https://huggingface.co/Qwen/Qwen3.8-27B/raw/main/config.json), [Qwen3.6-35B-A3B](https://huggingface.co/Qwen/Qwen3.6-35B-A3B/raw/main/config.json)
- Weights: [6block/Qwen3.8-27B-GGUF](https://huggingface.co/6block/Qwen3.8-27B-GGUF); Ollama [qwen3.8](https://ollama.com/library/qwen3.8), [orcarouter uncensored tags](https://ollama.com/orcarouter/Qwen3.8-27B-Uncensored/tags)
- Hermes: [quickstart](https://hermes-agent.nousresearch.com/docs/getting-started/quickstart), [providers](https://hermes-agent.nousresearch.com/docs/integrations/providers), [FAQ](https://hermes-agent.nousresearch.com/docs/reference/faq); [Ollama context length](https://docs.ollama.com/context-length)
- Speed: [Zenn P40 llama.cpp](https://zenn.dev/phpmyadmin/articles/p40-24gb-llamacpp), [p40bench](https://github.com/jdkruzr/p40bench)
- Prices: [gpusold P40](https://gpusold.com/gpu/tesla-p40), [3090](https://gpusold.com/gpu/rtx-3090-24), [3060 12 GB](https://gpusold.com/gpu/rtx-3060-12)
- Drivers: [Arch news, NVIDIA 590 drops Pascal](https://archlinux.org/news/nvidia-590-driver-drops-pascal-support-main-packages-switch-to-open-kernel-modules/), [Phoronix on R580](https://www.phoronix.com/news/NVIDIA-580-Linux-Driver-Last-HW), [P40 datasheet](https://www.nvidia.com/content/pdf/tesla/184427-Tesla-P40-Datasheet-NV-Final-Letter-Web.pdf)
- Pooling/auth: [llama.cpp RPC](https://github.com/ggml-org/llama.cpp/tree/master/tools/rpc), [LiteLLM virtual keys](https://docs.litellm.ai/docs/proxy/virtual_keys), [N.O.M.A.D. v1.31.0](https://github.com/Crosstalk-Solutions/project-nomad/releases/tag/v1.31.0)
