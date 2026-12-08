# BC-250 Hardware Acceptance Test Plan (MI-HW)

**Status:** pre-draft. Filled when MI-HW (card t_151be297) unblocks.
**Target enclosure:** Koah Weatherproof Hard Case 18x14x7 (ASIN B0C5Y35HVK).
**Reference:** `docs/specs/model-install.md` (`--test` metrics surface).

## Scope

BC-250 hardware acceptance (MI-HW): real-weight GGUF pull, offline load, metrics capture.
MI-HW is BLOCKED by design until MI-QA passes. This plan is a draft so execution can start the moment MI-HW unblocks.

## Prerequisites

| # | Item | Requirement |
|---|---|---|
| 0.1 | Network access on the BC-250 | For `ollama pull` from Hugging Face |
| 0.2 | Ollama installed and running | Version >= 0.40.21 (qwen4 RENDERER/PARSER) |
| 0.3 | `llama-gguf-split` on PATH | For split-quant merge |
| 0.4 | Disk space | ~47 GB free for Qwen4 UD-IQ2_XXS (two shards + merged) |
| 0.5 | Koah enclosure | ASIN B0C5Y35HVK, 18 × 14 × 7 in. (for fit check, §4) |
| 0.6 | Model-install script | `./model-install.sh` downloaded standalone to the box |

## Test Suite

### T1: Real-weight pull + archive

**Ref:** `hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS` (split quants, ~23.4 GB total).

**Steps:**

1. `./model-install.sh pull hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS --name qwen4:35b-a3b --profile headless --test --note "hw-accept-real-pull"`

2. Verify archive folder:
   - Shards present: `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf` (11,876,524,128 B), `-00002-of-00002.gguf` (11,520,258,240 B)
   - Merged file present: `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`
   - `sha256sum -c SHA256SUMS` passes
   - `Modelfile` contains `FROM ./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`, `PARAMETER num_ctx 65536`, `RENDERER qwen4`, `PARSER qwen4`

3. `ollama list` shows `qwen4:35b-a3b` (and the existing Qwen3.6 model is untouched)

4. `ollama ps` shows Qwen4 loaded

5. `--test` exit 0: `/api/generate` for "What is the capital of France?" returns `done: true`, `eval_count > 0`, response contains "Paris"

6. Results file `results/<YYYY-MM-DD>-headless.md` contains all required keys, `profile=headless`, no hostname/username/path

**Pass criteria:** All of T1 steps succeed.

---

### T2: Offline load test

**Goal:** Verify the archive folder works with network disabled — the "library and courier" use case from the spec.

**Steps:**

1. Copy the archive folder to a second directory (simulating USB transfer):
   `cp -r ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF /tmp/qwen4-offline`

2. Disable network:
   `sudo systemctl stop NetworkManager`

3. Load from the copy (two methods, both must pass):
   - `./model-install.sh load /tmp/qwen4-offline --name qwen4-offline`
   - By hand: `cd /tmp/qwen4-offline && sha256sum -c SHA256SUMS && ollama create qwen4-offline -f Modelfile`

4. Run a prompt: `ollama run qwen4-offline "Say hello in one sentence."`

5. Re-enable network: `sudo systemctl start NetworkManager`

**Pass criteria:** Both load methods succeed; the model answers a prompt.

---

### T3: Metrics capture

**Goal:** Record reproducible performance data on the BC-250 hardware, same surface as `--test` in the spec.

**Steps:**

Run T1 with `--test` (metrics are captured automatically by the script). Extract from the results file:

| Key | Value | Notes |
|---|---|---|
| `eval_rate_tok_s` | — | Tokens per second, generation |
| `prompt_eval_rate_tok_s` | — | Tokens per second, prompt eval |
| `load_duration_ms` | — | Model load time in ms |
| `processor` | — | PROCESSOR from `ollama ps` / `/api/ps` |
| `size` | — | SIZE from `ollama ps` / `/api/ps` |

**Also record (observation, not pass/fail):**
- Qwen4 lookup-table behavior on 16 GB shared memory (SSD-mapped or loaded into RAM)
- Thermal readings during load and generation (fan RPM, GPU temp if available)
- Power draw during idle, load, and generation (via any available meter)

**Pass criteria:** Metrics file written with all required keys. Observations recorded.

---

### T4: Enclosure fit check (Koah B0C5Y35HVK)

**Goal:** Verify the BC-250 board + heatsink + power cables + any daughter cards fit inside the Koah Weatherproof Hard Case 18x14x7 (ASIN B0C5Y35HVK) with connectors accessible.

**Steps:**

1. Power off and disconnect all cables from the BC-250.

2. Place the board + attached heatsink inside the Koah enclosure (18 × 14 × 7 in.).

3. Verify:
   - Board sits flat, mounting holes align with standoffs
   - Rear I/O bracket (Ethernet, USB, HDMI) fits through the enclosure's rear opening
   - Power connector(s) route to the rear opening without strain
   - Heatsink does not touch internal components that would cause shorts

4. Reconnect cables, power on, run a minimal prompt (T3 step 4 is sufficient here).

5. Record measurements: internal clearance (mm), any modifications needed (cutout, standoff spacer, etc.).

**Pass criteria:** Board + cables fit with connectors accessible. Modifications noted if any.

---

### T5: Thermal behavior under sustained load

**Goal:** Confirm the BC-250 does not overheat or shut down under sustained inference load while enclosed.

**Steps:**

1. Enclose the BC-250 per T4.

2. Load Qwen4 (as in T2).

3. Run a sustained prompt series (e.g. 10 sequential prompts of 200 tokens each) to drive sustained inference.

4. Record:
   - GPU temperature at 30s, 1m, 2m, 5m intervals
   - CPU temperature at same intervals
   - Fan speed (if accessible via `sensors` or Super I/O)
   - Any thermal shutdown or throttling events

5. Let the system idle for 10 minutes after load stops. Record cooldown behavior.

**Pass criteria:** No thermal shutdown or hardware-level throttling. Temperatures stay within safe operating range (see BC250-HARDWARE-REFERENCE.md §3).

---

## Evidence format

All test output is captured in `docs/results/hardware/<date>-BC250-<test-id>.md`, one file per test, following the same OPSEC rules as the model-install metrics (no hostname, username, or path).

---

## Open questions

1. Which thermal thresholds to set as pass/fail? (Spec says BC-250 GPU runs at 1500-2230 MHz stock; community reports on thermal limits exist but are unverified.)
2. Does the Koah enclosure provide adequate airflow for sustained load? (The case is weatherproof and sealed — consider vent cutouts or passive heat transfer through the lid.)
3. Any additional hardware-specific checks beyond those covered in remote-qa #63 (memory budget) and #71 (usable state preflight)?
