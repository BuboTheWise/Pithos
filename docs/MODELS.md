# Models

This page has two lists. **Tested** is the definitive one: exactly **two** models have run on a Pithos BC-250 in the mode shown. **Untested** is everything else. Nothing in the untested list is a recommendation or a test result.

Every BC-250 has 16 GB of memory shared by the CPU and GPU. Model weights plus KV cache have to stay under roughly **13 GiB**, less when a desktop is running. The Ollama service settings these entries were run with are in [INSTALL.md step 5](INSTALL.md#step-5-ollama-on-the-host-vulkan): Vulkan, flash attention, `q8_0` KV cache, one request at a time, `OLLAMA_CONTEXT_LENGTH=65536`, keep-alive `24h`. The installer now sets keep-alive to `-1` ([why](CLI-SPEC.md#25-keep-alive-decision)), which doesn't change fit or speed.

N.O.M.A.D. also needs the **`nomic-embed-text:v1.5`** embeddings model. It pulls this itself through the host Ollama.

## Tested (BC-250)

Exactly two models. Nothing else belongs in this table.

| # | Model | Ollama | Hugging Face | Mode | Context | Size | Archive |
|---|---|---|---|---|---|---|---|
| 1 | **Qwen3.5 9B** (Q4_K_M), the **default** | [`ollama pull qwen3.5:9b`](https://ollama.com/library/qwen3.5:9b)<br>`ollama run qwen3.5:9b` | Weights: [Qwen/Qwen3.5-9B](https://huggingface.co/Qwen/Qwen3.5-9B). GGUF: [unsloth/Qwen3.5-9B-GGUF](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF), file **`Qwen3.5-9B-Q4_K_M.gguf`** (5.68 GB of weights). Ollama's `9b` tag is that Q4_K_M build plus a 0.92 GB vision projector (**6.6 GB** on disk). | **Any mode:** desktop or headless server | 64K (65536), q8_0 KV | 6.6 GB | Download the GGUF from Hugging Face and keep a copy so the box does not depend on Ollama's registry. See [Archive a tested GGUF](#archive-a-tested-gguf). |
| 2 | **Qwen3.6 35B-A3B**, unsloth UD-IQ2_M | `ollama pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`<br>`ollama run hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`. No matching Ollama-library IQ2 tag (the library's smallest 35B tag is 23 GB and does not fit one node). | Repo: [unsloth/Qwen3.6-35B-A3B-GGUF](https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF). File: [Qwen3.6-35B-A3B-UD-IQ2_M.gguf](https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF/blob/main/Qwen3.6-35B-A3B-UD-IQ2_M.gguf) (**11.52 GB** / 10.73 GiB). Base: [Qwen/Qwen3.6-35B-A3B](https://huggingface.co/Qwen/Qwen3.6-35B-A3B). | **Headless server mode only:** no desktop or display manager running, Ollama is the only big process on the box | 64K (65536), q8_0 KV | 11.5 GB (10.7 GiB) | Same: keep the GGUF. Import with a Modelfile if the registry is down. |

Both are standard (not uncensored) Qwen builds. Dense 9B vs mixture-of-experts (~3B active). The 35B-A3B is a very aggressive 2-bit quant and **does not fit with a desktop running.** Switch to headless first (`sudo pithos toggle headless`, or `sudo systemctl isolate multi-user.target` until the CLI ships) and don't load a second chat model alongside it. The installer pulls it only with `--server-model`.

Qwen3.5-9B is a hybrid model: only **8 of its 32 layers** use attention, with 4 KV heads of dimension 256 ([config](https://huggingface.co/Qwen/Qwen3.5-9B/blob/main/config.json)). The KV cache stays small even at 64K: about **2.0 GiB at f16 and about 1.1 GiB at `q8_0`**. Token generation is limited by memory bandwidth.

Reliable on single tool calls and simple tasks. On long multi-step tool chains and complex structured (JSON) output the 9B can drift, so agent pipelines need retries.

Speeds on a Pithos unit have not been recorded yet. Run [`tools/ollama-bench.sh`](../tools/ollama-bench.sh) and post the numbers in a [hardware report](../.github/ISSUE_TEMPLATE/hardware_report.yml).

### Archive a tested GGUF

Download the GGUF from Hugging Face and keep a copy so you are not dependent on Ollama's registry. Fish examples:

```fish
# Qwen3.5 9B Q4_K_M (matches Ollama's qwen3.5:9b weights)
mkdir -p archive/models/unsloth/Qwen3.5-9B-GGUF
cd archive/models/unsloth/Qwen3.5-9B-GGUF
curl -L -O https://huggingface.co/unsloth/Qwen3.5-9B-GGUF/resolve/main/Qwen3.5-9B-Q4_K_M.gguf
# or: hf download unsloth/Qwen3.5-9B-GGUF Qwen3.5-9B-Q4_K_M.gguf --local-dir .

# Qwen3.6 35B-A3B UD-IQ2_M
mkdir -p archive/models/unsloth/Qwen3.6-35B-A3B-GGUF
cd archive/models/unsloth/Qwen3.6-35B-A3B-GGUF
curl -L -O https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF/resolve/main/Qwen3.6-35B-A3B-UD-IQ2_M.gguf
# or: hf download unsloth/Qwen3.6-35B-A3B-GGUF Qwen3.6-35B-A3B-UD-IQ2_M.gguf --local-dir .
```

Import into Ollama from the local file (fish):

```fish
# 9B (matches Ollama's qwen3.5:9b weights, without the vision projector)
printf 'FROM ./Qwen3.5-9B-Q4_K_M.gguf\n' > Modelfile
ollama create qwen3.5-9b-q4km -f Modelfile
ollama run qwen3.5-9b-q4km

# 35B-A3B IQ2_M
printf 'FROM ./Qwen3.6-35B-A3B-UD-IQ2_M.gguf\n' > Modelfile
ollama create qwen3.6-35b-a3b-iq2 -f Modelfile
ollama run qwen3.6-35b-a3b-iq2
```

Layout and hashing rules are in [The archive](#the-archive).

### How a model gets onto the tested list

1. It runs on a BC-250 with the INSTALL.md Ollama settings, at the context shown, in the mode shown, with `ollama ps` reporting 100% GPU.
2. It completes a multi-step agent task (several correct tool calls in a row, none malformed).
3. Someone records the pull command, mode, context and `tools/ollama-bench.sh` output in a hardware report.

## Untested

> **NOT TESTED by Pithos: community-reported or unverified. Use at your own risk.**

Cluster theory (untested): see [CLUSTERS.md](CLUSTERS.md).

No row below has run on a Pithos box. Pull commands that resolve are not a test. Do not treat size, speed, fit or quality notes as measurements from this project.

### 9B variants to try (untested)

The default stays `qwen3.5:9b` until a hardware report shows a variant beating it. Set one with `sudo pithos install --model <tag>`.

`qwen3.5:9b` is Ollama's **Q4_K_M** build (6.6 GB, including a 0.92 GB vision projector). The other layers keep a small fixed-size recurrent state. Speed scales roughly inversely with weight size.

| Try | Tag / pull | HF | Size | Fits | Status |
|---|---|---|---|---|---|
| 1 (speed) | [`qwen3.5:9b-mtp-q4_K_M`](https://ollama.com/library/qwen3.5:9b-mtp-q4_K_M) | [Qwen/Qwen3.5-9B](https://huggingface.co/Qwen/Qwen3.5-9B) | 9.0 GB (5.63 model + 2.43 MTP draft + 0.92 projector) | Headless, or GUI without N.O.M.A.D. (about 10.5-11 GiB at 64K, over the GUI + N.O.M.A.D. budget in [REQ-NOM](INSTALLER-REQUIREMENTS.md#memory-budget-bc-250-gui-mode-default-model-nomad-on)) | Untested |
| 2 (quality, same speed) | `hf.co/unsloth/Qwen3.5-9B-GGUF:UD-Q4_K_XL` | [unsloth/Qwen3.5-9B-GGUF](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF) | 5.97 GB | One node (GUI and headless; inside the GUI + N.O.M.A.D. budget) | Untested |
| 3 (quality) | `hf.co/unsloth/Qwen3.5-9B-GGUF:Q6_K` | [unsloth/Qwen3.5-9B-GGUF](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF) | 7.46 GB | Headless, or GUI without N.O.M.A.D. (about 9.5 GiB at 64K) | Untested |
| 4 (max quality) | [`qwen3.5:9b-q8_0`](https://ollama.com/library/qwen3.5:9b-q8_0) | [unsloth/Qwen3.5-9B-GGUF](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF) (Q8_0, 9.53 GB of weights) | 10 GB | **Headless only**, about 12 GiB at 64K | Untested |

How to compare (fish, on the box):

```fish
for m in qwen3.5:9b qwen3.5:9b-mtp-q4_K_M hf.co/unsloth/Qwen3.5-9B-GGUF:UD-Q4_K_XL hf.co/unsloth/Qwen3.5-9B-GGUF:Q6_K
    ollama pull $m
    ./tools/ollama-bench.sh $m
    ollama ps    # must show 100% GPU
    ollama stop $m
end
```

Then run the multi-step tool-call task from "How a model gets onto the tested list" through Hermes for each one. The winner is the fastest variant that passes the tool-call task without malformed calls.

**KV cache and flash attention:** keep `OLLAMA_KV_CACHE_TYPE=q8_0` with `OLLAMA_FLASH_ATTENTION=1`. Quantized KV in Ollama needs flash attention. With so few attention layers, `q8_0` saves about 1 GiB at 64K for practically no quality cost. Don't use `q4_0` KV: models with few KV heads (Qwen3.5 has 4) lose noticeably more quality, and it saves only about another 0.5 GiB.

### Reported to work (community, untested)

| Model | Ollama | Hugging Face | Size | Fits | Status |
|---|---|---|---|---|---|
| Qwen3.6 35B-A3B uncensored (heretic), mradermacher i1-IQ2_M | `ollama pull hf.co/mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF:i1-IQ2_M` | [mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF](https://huggingface.co/mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF) | 11.66 GB | One node, headless | Untested |
| Qwen3.8 27B uncensored, orcarouter IQ3_XXS | `ollama pull orcarouter/Qwen3.8-27B-Uncensored:iq3_xxs` ([registry](https://ollama.com/orcarouter/Qwen3.8-27B-Uncensored); 12.57 GB including the vision projector). **Do not** use `hf.co/orcarouter/...` for this pull: those repos are gated and Ollama gets 401 without a Hugging Face login. | [orcarouter/Qwen3.8-27B-Uncensored-GGUF](https://huggingface.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF) (gated). IQ3_XXS file 11.64 GB. | 11.64 GB (Ollama tag 12.57 GB) | One node, headless | Untested |
| Qwen3.8 27B uncensored, orcarouter Q4_K_M | `ollama pull orcarouter/Qwen3.8-27B-Uncensored:q4_K_M` (17.74 GB). Same gated-HF warning. | [orcarouter/Qwen3.8-27B-Uncensored-GGUF](https://huggingface.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF) (gated). Q4_K_M file 16.81 GB. | 16.81 GB (Ollama tag 17.74 GB) | Both nodes (llama.cpp RPC, M4) | Untested |
| Qwen3.8 27B uncensored, orcarouter Q5_K_M | No un-gated Ollama-registry tag was verified. The old `hf.co/orcarouter/...:Q5_K_M` pull 401s without Hugging Face login. | [orcarouter/Qwen3.8-27B-Uncensored-GGUF](https://huggingface.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF) (gated). Q5_K_M file 19.54 GB. | 19.54 GB | Both nodes | Untested |
| Qwen3.8 27B uncensored, orcarouter Q4_K_S | No un-gated Ollama-registry tag was verified. The old `hf.co/orcarouter/...:Q4_K_S` pull 401s without Hugging Face login. | [orcarouter/Qwen3.8-27B-Uncensored-GGUF](https://huggingface.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF) (gated). | 15.8 GB | Desktop with a 24 GB GPU | Untested |
| Qwen3.6 35B-A3B uncensored (heretic), llmfan46 Q4_K_M | `ollama pull hf.co/llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF:Q4_K_M` | [llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF](https://huggingface.co/llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF) | 21.2 GB | Laptop with 32 GB+ shared memory | Untested |

Dense 27B models are slow on this hardware in published third-party reports (about 7-20 tok/s). That is not a Pithos measurement.

**Desktop-mode small model.** Tested model #1 already runs with the desktop up. A smaller desktop-only pick is still an open decision (backlog item 10).

Older qualitative scores for these models are in the [archive](archive/MODEL-COMPARISON.md). They were estimates, not tests.

### Security / red-team assistants (untested, tool calling unproven)

> **What Pithos is for.** Defense and empowerment: your own AI on your own hardware, on equipment you own and for security testing you are explicitly authorized to do — not for attacking other people's systems. Uncensored models are a convenience for defenders, not a way around the law.

**Standard Qwen is enough for most defensive work.** Uncensored builds only matter when a standard model refuses to explain an exploit you need to patch against. Uncensored builds **other than orcarouter's** have broken Hermes tool calling in maintainer testing. Tool calling for every row below is **unproven** on a BC-250.

These models analyze output from Suricata, Zeek, CrowdSec, Wazuh, nmap and OpenVAS. **They do not protect the network.** Sensors run elsewhere: a BC-250 has one gigabit port and no mirror port, so IDS/NSM belongs on the router, a mirror-port switch or another box. Give agents **read-only** tool access, never write access to the network.

| # | Model | Quant / size | Ollama | Hugging Face | Fits | Notes | Status |
|---|---|---|---|---|---|---|---|
| B1 | OrcaCyber-Nano-1.0 (Qwen3.8-27B, defensive, not uncensored) | mix-13g 12.99 GB (Ollama tag 13.9 GB with projector) | `ollama pull orcarouter/OrcaCyber-Nano-1.0:mix-13g` ([registry](https://ollama.com/orcarouter/OrcaCyber-Nano-1.0)) | [orcarouter/OrcaCyber-Nano-1.0](https://huggingface.co/orcarouter/OrcaCyber-Nano-1.0) | One node, **very tight** | Dense 27B, expect it slow. Card: reverse engineering, vulnerability analysis, secure code review, log/alert triage. | Untested |
| B2 | OrcaSAQ-2-Cyber-27B-Uncensored | 15.68 GB | `ollama pull orcarouter/OrcaSAQ-2-Cyber-27B-Uncensored` ([registry](https://ollama.com/orcarouter/OrcaSAQ-2-Cyber-27B-Uncensored)) | [orcarouter/OrcaSAQ-2-Cyber-27B-Uncensored-GGUF](https://huggingface.co/orcarouter/OrcaSAQ-2-Cyber-27B-Uncensored-GGUF) | Both nodes | Dense. Abliterated Qwen3.8-27B. | Untested |
| B3 | Qwen3.8-27B-Uncensored (orcarouter) | IQ3_XXS 11.64 GB (Ollama 12.57 GB) / Q4_K_M 16.81 GB (Ollama `:q4_K_M` 17.74 GB) | `ollama pull orcarouter/Qwen3.8-27B-Uncensored:iq3_xxs` or `:q4_K_M` ([registry](https://ollama.com/orcarouter/Qwen3.8-27B-Uncensored)) | [orcarouter/Qwen3.8-27B-Uncensored-GGUF](https://huggingface.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF) (gated) | One node (IQ3_XXS) / both (Q4_K_M) | Dense, slow. Use the Ollama-registry tags; `hf.co/orcarouter/...` pulls 401. | Untested |
| B4 | IMPERUM Cybersecurity LLM v1.0 (Qwen3.6-35B-A3B finetune) | Q4_K_M 21.17 GB | `ollama pull hf.co/IMPERUM/Imperum-CybersecurityLLM-v1.0-GGUF:Q4_K_M` | [IMPERUM/Imperum-CybersecurityLLM-v1.0-GGUF](https://huggingface.co/IMPERUM/Imperum-CybersecurityLLM-v1.0-GGUF) | Both nodes | Blue-team SOC/DFIR. **Not uncensored.** MoE, same shape as tested model #2. No tool-calling claims. | Untested |
| B5 | Qwen3.6-35B-A3B uncensored heretic | i1-IQ2_M 11.66 GB / i1-Q4_K_M 21.17 GB | `ollama pull hf.co/mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF:i1-IQ2_M` | [mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF](https://huggingface.co/mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF) | One node / both | Same architecture as tested #2. Tool calling unproven. | Untested |
| B6 | Qwensploit V2 9B (Qwen3.5) | Q4_K_M 5.98 GB | `ollama pull hf.co/bartowski/xtools-at_Qwensploit-V2-9B-CyberSecurity-Qwen3.5-GGUF:Q4_K_M` | [bartowski/xtools-at_Qwensploit-V2-9B-CyberSecurity-Qwen3.5-GGUF](https://huggingface.co/bartowski/xtools-at_Qwensploit-V2-9B-CyberSecurity-Qwen3.5-GGUF) | One node | Merge lineage is unclear. | Untested |
| B7 | WhiteRabbitNeo V3 7B (Qwen2.5-Coder) | Q4_K_M 4.68 GB | `ollama pull hf.co/bartowski/WhiteRabbitNeo_WhiteRabbitNeo-V3-7B-GGUF:Q4_K_M` | [bartowski/WhiteRabbitNeo_WhiteRabbitNeo-V3-7B-GGUF](https://huggingface.co/bartowski/WhiteRabbitNeo_WhiteRabbitNeo-V3-7B-GGUF) | One node | Older base. Extra use restrictions in the license. | Untested |

**Plan A (two independent nodes).** Each box stays usable on its own. Node 1, headless: tested Qwen3.6-35B-A3B UD-IQ2_M as the analyst. Node 2: tested Qwen3.5 9B for fast triage/RAG. Swap in an extra from the table later and compare on the same tasks. This has not been measured on Pithos.

**Plan B (RPC cluster).** One better quant of the tested 35B-A3B: [UD-Q4_K_M, 22.13 GB](https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF) via `llama-server --rpc`. Ollama cannot do RPC. Bind the RPC port only to the cluster link (unauthenticated). Dense Qwen3.8-27B is a poor cluster target in published bake-offs (slow; weak Hermes scores). **[UNVERIFIED on Pithos.]** Published tok/s figures come from other people's tuned boards, often on 2.5 GbE; gigabit is unverified; nothing here has been measured on a Pithos unit.

## The archive

Models get pulled, gated, relicensed or renamed. Hosting sites change their terms. A Pithos box should keep working, and keep its ability to **re-share**, even if the original download disappears.

**For each archived model, keep:**

```
archive/models/<publisher>/<repo>/
  <file>.gguf            # every quant you might want, not only the one you run
  README.md              # the model card, as downloaded
  LICENSE                # the license text, as downloaded
  SOURCE.txt             # source URL, commit/revision hash, download date, base model, quantizer
  SHA256SUMS             # sha256sum of every file
```

**Rules of thumb:**

- **Two copies on two different disks**, preferably in two different boxes. The cluster switch makes copying between boxes easy.
- **Keep every quant on the archive drive.** The running box only needs one, but a neighbor with different hardware may need another.
- **Check hashes** after copying, and periodically (bit rot).
- **Respect licenses.** Archiving for local use is one thing. Re-distribution must follow each model's license. Keep the license text next to the weights so whoever inherits the drive knows the terms.
- The same approach covers knowledge content (N.O.M.A.D. ZIM files, maps): keep the source, date and hash.

Archive tooling (a `pithos archive` helper to fetch, hash and record provenance) is on the [roadmap](ROADMAP.md) and [backlog](BACKLOG.md).
