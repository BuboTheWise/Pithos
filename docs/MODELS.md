# Models

This page has two lists. **Tested and working** is the definitive one: each entry has run on a Pithos BC-250 in the mode shown. **Reported to work** is everything else, and none of it has been tested by us.

Every BC-250 has 16 GB of memory shared by the CPU and GPU. Model weights plus KV cache have to stay under roughly **13 GiB**, less when a desktop is running. The Ollama service settings these entries were run with are in [INSTALL.md step 5](INSTALL.md#step-5-ollama-on-the-host-vulkan): Vulkan, flash attention, `q8_0` KV cache, one request at a time, `OLLAMA_CONTEXT_LENGTH=65536`, keep-alive `24h`. The installer now sets keep-alive to `-1` ([why](CLI-SPEC.md#25-keep-alive-decision)), which doesn't change fit or speed.

## Tested and working (BC-250)

| # | Model | Pull / run | Mode | Context | Size on disk | Notes |
|---|---|---|---|---|---|---|
| 1 | **Qwen3.5 9B** (Ollama library, Q4_K_M), the **default** | `ollama pull qwen3.5:9b`<br>`ollama run qwen3.5:9b` | **Any mode:** desktop or headless server | 64K (65536), q8_0 KV | 6.6 GB | The known-good default and the one to install first. Dense 9B. Reliable on single tool calls and simple tasks. On long multi-step tool chains and complex structured (JSON) output it can drift, so agent pipelines need retries. |
| 2 | **Qwen3.6 35B-A3B**, [unsloth UD-IQ2_M](https://huggingface.co/unsloth/Qwen3.6-35B-A3B-GGUF) | `ollama pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`<br>`ollama run hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` | **Headless server mode only:** no desktop or display manager running, Ollama is the only big process on the box | 64K (65536), q8_0 KV | 11.5 GB (10.7 GiB) | Mixture of experts (~3B active), so it's fast for its size. A very aggressive 2-bit quant. **Doesn't fit with a desktop running.** Switch to headless first (`sudo pithos toggle headless`, or `sudo systemctl isolate multi-user.target` until the CLI ships) and don't load a second chat model alongside it. The installer pulls it only with `--server-model`. |

Both are standard (not uncensored) Qwen builds. Speeds haven't been recorded yet. Run [`tools/ollama-bench.sh`](../tools/ollama-bench.sh) and post the numbers in a [hardware report](../.github/ISSUE_TEMPLATE/hardware_report.yml).

N.O.M.A.D. also needs the **`nomic-embed-text:v1.5`** embeddings model. It pulls this itself through the host Ollama.

### How a model gets onto the tested list

1. It runs on a BC-250 with the INSTALL.md Ollama settings, at the context shown, in the mode shown, with `ollama ps` reporting 100% GPU.
2. It completes a multi-step agent task (several correct tool calls in a row, none malformed).
3. Someone records the pull command, mode, context and `tools/ollama-bench.sh` output in a hardware report.

## 9B variants to test on the BC-250

> **Untested candidates.** These tags and files exist (checked 2026-11-30), but no Pithos box has run them. The default stays `qwen3.5:9b` until one of them beats it in a hardware report. Set one with `sudo pithos install --model <tag>`.

`qwen3.5:9b` is Ollama's **Q4_K_M** build (6.6 GB, which includes a 0.92 GB vision projector). Qwen3.5-9B is a hybrid model: only **8 of its 32 layers** use attention, with 4 KV heads of dimension 256 ([config](https://huggingface.co/Qwen/Qwen3.5-9B/blob/main/config.json)). So the KV cache stays small even at 64K: about **2.0 GiB at f16 and about 1.1 GiB at `q8_0`**. The other layers keep a small fixed-size recurrent state. Token generation is limited by memory bandwidth, so speed scales roughly inversely with weight size.

| Try | Tag / pull | Size | What it should change | Fits |
|---|---|---|---|---|
| 1 (speed) | [`qwen3.5:9b-mtp-q4_K_M`](https://ollama.com/library/qwen3.5:9b-mtp-q4_K_M) | 9.0 GB (5.63 model + 2.43 MTP draft + 0.92 projector) | Same Q4_K_M weights plus Qwen's own multi-token-prediction head. Current Ollama turns MTP speculative drafting on automatically for its llama.cpp engine when a draft is present (it passes `--spec-type draft-mtp`). Output should be unchanged and decoding faster. **Unknown whether it works on Vulkan/gfx1013.** If it's slower or unstable, set `draft_num_predict` to 0 or go back to `qwen3.5:9b`. | Headless, or GUI without N.O.M.A.D. (about 10.5-11 GiB at 64K, over the GUI + N.O.M.A.D. budget in [REQ-NOM](INSTALLER-REQUIREMENTS.md#memory-budget-bc-250-gui-mode-default-model-nomad-on)) |
| 2 (quality, same speed) | [`hf.co/unsloth/Qwen3.5-9B-GGUF:UD-Q4_K_XL`](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF) | 5.97 GB | Unsloth's dynamic 4-bit keeps sensitive layers at higher precision. Aimed at fewer JSON/tool-call slips than plain Q4_K_M at about the same speed. | GUI and headless (inside the GUI + N.O.M.A.D. budget) |
| 3 (quality) | [`hf.co/unsloth/Qwen3.5-9B-GGUF:Q6_K`](https://huggingface.co/unsloth/Qwen3.5-9B-GGUF) | 7.46 GB | Close to lossless. Expect roughly 25% slower decoding than Q4_K_M. | Headless, or GUI without N.O.M.A.D. (about 9.5 GiB at 64K, just over the GUI + N.O.M.A.D. budget) |
| 4 (max quality) | [`qwen3.5:9b-q8_0`](https://ollama.com/library/qwen3.5:9b-q8_0) | 10 GB | Effectively lossless, and about 40% slower than Q4_K_M. | **Headless only**, about 12 GiB at 64K |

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

## Reported to work (untested by us)

> **Unverified.** These came from earlier planning and community reports. Their pull commands resolve (checked 2026-11-30), but **no Pithos box has run them.** Treat any speed, quality or fit claim as a guess until it moves to the table above.

| Model | Pull | Size | Where it might fit | Notes |
|---|---|---|---|---|
| Qwen3.6 35B-A3B uncensored (heretic), [mradermacher i1-IQ2_M](https://huggingface.co/mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF) | `ollama pull hf.co/mradermacher/Qwen3.6-35B-A3B-uncensored-heretic-i1-GGUF:i1-IQ2_M` | 11.7 GB | BC-250, server mode | Uncensored version of tested model #2, slightly larger. |
| Qwen3.8 27B uncensored, [orcarouter IQ3_XXS](https://huggingface.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF) | `ollama pull hf.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF:IQ3_XXS` | 11.6 GB | BC-250, server mode | Dense 27B, so expect it to be much slower than the 35B-A3B. **Gated repo** (see below). IQ2_M (10.5 GB) is also available. |
| Qwen3.8 27B uncensored, orcarouter Q4_K_M / Q5_K_M | `ollama pull hf.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF:Q4_K_M` | 16.8 / 19.5 GB | 2-3 BC-250 cluster (llama.cpp RPC, M4), or a 24 GB GPU | Cluster mode isn't built yet. Clustering adds capacity, not speed. Gated. |
| Qwen3.8 27B uncensored, orcarouter Q4_K_S | `ollama pull hf.co/orcarouter/Qwen3.8-27B-Uncensored-GGUF:Q4_K_S` | 15.8 GB | Desktop with a 24 GB GPU (e.g. RTX 3090) | Gated. |
| Qwen3.6 35B-A3B uncensored (heretic), [llmfan46 Q4_K_M](https://huggingface.co/llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF) | `ollama pull hf.co/llmfan46/Qwen3.6-35B-A3B-uncensored-heretic-GGUF:Q4_K_M` | 21.2 GB | Laptop with 32 GB+ shared memory (e.g. Framework, Vulkan) | |

**Gated orcarouter repo.** Accept its terms on Hugging Face while logged in and add your Ollama public key to your HF account ([HF Ollama docs](https://huggingface.co/docs/hub/ollama)), or `ollama pull` fails with 401. Keep the downloaded files in the archive so other boxes don't need the gate. Check the license before re-sharing.

**Uncensored builds.** A preparedness tool shouldn't refuse first-aid, chemistry or electrical questions, so uncensored builds are welcome on the "reported" list: orcarouter "Uncensored" releases, and heretic builds ([p-e-w/heretic](https://github.com/p-e-w/heretic)) with their mradermacher imatrix quants. Propose additions with a pull command that resolves and, ideally, a hardware report.

**Desktop-mode small model.** Tested model #1 already runs with the desktop up. A smaller desktop-only pick is still an open decision (backlog item 10).

Older qualitative scores for these models are in the [archive](archive/MODEL-COMPARISON.md). They were estimates, not tests.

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
- **Respect licenses.** Archiving for your own use is one thing. Re-distribution must follow each model's license. Keep the license text next to the weights so whoever inherits the drive knows the terms.
- The same approach covers knowledge content (N.O.M.A.D. ZIM files, maps): keep the source, date and hash.

Archive tooling (a `pithos-archive` helper to fetch, hash and record provenance) is on the [roadmap](ROADMAP.md) and [backlog](BACKLOG.md).
