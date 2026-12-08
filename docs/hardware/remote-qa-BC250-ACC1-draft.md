[Pithos] **Remote QA Task — do not implement.** This is a testing task for the Pithos test machine's Hermes agent.

**Source kanban task:** t_4e5e9dab ([model-install] MI-HW-PREP: BC-250 hardware acceptance test plan + remote-qa issue drafts)

**Objective:** On the Pithos reference box (BC-250): pull a real-weight GGUF model (Qwen4 UD-IQ2_XXS), verify archive integrity, confirm offline load works, and run the built-in metrics test.

**Test surface:** BC-250-HW-ACCEPTANCE-PLAN.md §1 (T1: Real-weight pull + archive)

### T1.1: Pull and archive

**Steps:**

1. Ensure Ollama is installed and running (>= 0.40.21) and `llama-gguf-split` is on PATH.

2. Download the standalone model-install script:
   `wget -P ~/model-install https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh`
   `chmod +x ~/model-install/model-install.sh`

3. Run pull:
   `cd ~/model-install && ./model-install.sh pull hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS --name qwen4:35b-a3b --profile headless --test --note "hw-accept-real-pull"`

4. Verify archive folder `~/models/archive/unsloth/Qwen4-35B-A3B-GGUF/`:
   - Shards: `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf` (11,876,524,128 B) and `-00002-of-00002.gguf` (11,520,258,240 B)
   - Merged: `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`
   - `sha256sum -c SHA256SUMS` passes
   - `Modelfile` contains `FROM ./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`, `PARAMETER num_ctx 65536`, `RENDERER qwen4`, `PARSER qwen4`

5. `ollama list` shows `qwen4:35b-a3b` (existing Qwen3.6 model is untouched)

6. `ollama ps` shows Qwen4 loaded

7. `--test` exits 0: `/api/generate` for "What is the capital of France?" returns `done: true`, `eval_count > 0`, response contains "Paris"

8. Results file `results/<YYYY-MM-DD>-headless.md` contains all required keys from model-install.md §Metrics test (profile, model_ref, quant, file_sha256, ollama_version, context, eval_rate_tok_s, prompt_eval_rate_tok_s, load_duration_ms, processor, size, note), `profile=headless`, no hostname/username/path.

**Pass criteria:** All of T1.1 steps succeed.

**Evidence (required — paste real output, prose is not):**
- Archive listing: `ls -l ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF/UD-IQ2_XXS/`
- `sha256sum -c ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF/SHA256SUMS` output
- `ollama list` output
- `ollama ps` output
- Results file contents: `cat results/<date>-headless.md`

---

**OPSEC + identity:** no personal names, usernames, home paths, hostnames, or extra emails in the record; capture evidence under `BuboTheWise <bubo.the.wise@gmail.com>`.
