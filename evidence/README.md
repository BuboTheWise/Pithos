# Evidence schema — #107 power tuning

How measurement evidence is stored for the power-tuning work
(`docs/POWER-TUNING.md`, `tools/power-harness.sh`). Every before/after
claim in a phase-2 report must point at a file in this tree; a number
with no file is an estimate, and estimates say so.

## Layout

```
evidence/
  README.md                          # this file (schema + rules)
  <YYYY-MM-DD>-<phase>-<topic>/      # one directory per measurement session
    NOTES.md                         # required — run context (template below)
    <box>/<subcommand>.json          # harness stdout (state|idle|bench|longrun)
    <box>/*.csv                      # harness sample CSVs, if any
```

`<box>` is the Ollama host the run targeted (e.g. `<box-a>`, `<box-b>`, …). One
session directory per sitting; never mix boxes in one file.

## Rules

1. **Provenance is mandatory.** Every session dir has a `NOTES.md`
   recording: date (UTC), box(es) + Ollama version + model + prompt
   (quote the harness's `prompt` field, do not paraphrase), power
   source actually used, how the harness was invoked, and what was
   already true on the box before the run (loaded models, governors,
   anything anomalous observed).
2. **Power-source honesty.** `power_source` in the JSON is the source
   the numbers came from. A harness run executed *remotely* (harness on
   one machine, Ollama on another) with `--power none` reports
   `power_*` fields as `null` — that is correct, not missing data. Do
   not backfill `null` watts from chip-reported figures or prior wall
   readings; prior readings (issue #5) are cited in NOTES.md as
   context, labelled `[PRIOR]`.
3. **Comparability.** Before/after pairs must use the same model,
   same prompt, same `predict`, same box. Cross-box comparisons are
   labeled as cross-box and never used for a lever verdict (the boxes
   are identical models on identical hardware, but firmware/BIOS can
   differ; verdicts are per-box).
4. **Medians, not means, for TTFT.** Single-round TTFT spikes
   (model eviction, network hiccups) are real but noisy; the harness
   reports medians for exactly this reason. Quote the median.
5. **Failures are evidence too.** A failed round (`"error":
   "request failed"`) stays in the committed JSON. If a whole
   subcommand fails, commit its `.err` alongside and say so in
   NOTES.md — a silent re-run is the opposite of what this schema is
   for.
6. **No secrets, no absolute paths.** `~/` or `${HOME}` only.

## File formats (harness v0, `power-harness.sh` @ phase 1)

### `state.json`
```json
{
  "ts": "YYYYMMDDTHHMMSSZ",
  "host": "http://<box>:11434",
  "ollama_version": "…",
  "loaded": [],                  // /api/ps at snapshot time
  "power_source": "…",
  "power_now_w": null,           // null when --power none
  "gpu_edge_temp_c": null,
  "cpu": {"governor": "…", "driver": "…", "epp": "…"},
  "gpu_sclk": "…|n/a",
  "kernel_cmdline": ["…"],
  "governor_units_active": ["…"]
}
```
Caveat: `state` reads **local** sysfs. Run it *on the box* for box
CPU/governor/clock fields; run it remotely and those fields describe
the runner, not the box (label it in NOTES.md if so).

### `bench.json`
```json
{
  "cmd": "bench",
  "ts": "…",
  "model": "qwen3.5:9b",
  "prompt": "built-in default prompt",   // or the --prompt-file name
  "power_source": "none|hwmon|powercap|wall:<url>",
  "idle_baseline_w_avg": null,
  "rounds": [
    {
      "round": 1,
      "ttft_s": 0.0, "prefill_tok_s": 0.0, "decode_tok_s": 0.0,
      "prefill_tokens": 0, "decode_tokens": 0, "load_s": 0.0,
      "prefill_w_avg": null, "prefill_w_max": null,
      "decode_w_avg": null, "decode_w_max": null
      // failed round instead: {"round": 1, "error": "request failed"}
    }
  ],
  "medians": {"ttft_s": 0.0, "prefill_tok_s": 0.0, "decode_tok_s": 0.0}
}
```

### `longrun.json`
Stability loop; one generation per iteration, per-iteration CSV
(`t, watts, temp_c` columns plus per-iteration decode rate), and a
flag when decode tok/s drops > 3 % versus the first iteration.
Committed JSON + CSV together.

### `idle.json`
Idle sample over `--secs N` (default 60), optionally `--unloaded`
(keep_alive=0, model evicted first — the keep_alive lever).
`power_*` null under `--power none`; the value then is the Ollama-side
idle behaviour (loaded/evicted), not watts.

### Sample CSVs
`t(epoch), watts, temp_c` — blank where unavailable. CSVs live
beside their JSON under the same `<box>/` dir.

## Lever verdict record (phase 2, per lever)

A lever's verdict is NOT a single file — it is the *pair* of sessions
around the change, plus the apply/revert commands. Record in the
session dir's NOTES.md:

```
## Lever N — <name> (from docs/POWER-TUNING.md matrix)
- applied:   <exact command / unit / sysfs write, timestamp UTC>
- reverted:  <exact command, timestamp UTC>
- before:    evidence/<dir-before>/<box>/bench.json
- after:     evidence/<dir-after>/<box>/bench.json
- longrun:   evidence/<dir-after>/<box>/longrun.json (pass/fail flag)
- verdict:   pass|fail|n/a  — idle ΔW, decode Δ%, TTFT Δ
- stock-CU fallback: <measured|not-applicable>  (clock/voltage levers)
```
