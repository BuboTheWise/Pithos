# Model install (with built-in archive)

**Status:** reference spec. A v1 (`tools/gguf-ollama.sh`) is already on `main` in BuboTheWise/Pithos. Milestone 1 renames that script to `tools/model-install.sh`. This document is the reference that v1 and later work should meet. Installing a model into Ollama is the main job. Archiving is built in, and is also available on its own via the `archive` subcommand.
**Repo path for this spec:** `docs/specs/model-install.md`

**Kryptos delegation:** [Kryptos](https://github.com/BuboTheWise/Kryptos) is the canonical model-lifecycle dependency of Pithos ([CLI-SPEC.md](../CLI-SPEC.md) §2.8). From `tools/model-install.sh` 1.8.0, `pull` and `archive` hand the archive, `SHA256SUMS` and `Modelfile` step to base `kryptos install-gguf ... --no-create` when `kryptos` is on `PATH`. `kryptos install-gguf` implements the conventions in this spec (reference format and quant matching, split sets, `~/models/archive/<org>/<repo>/`, `sha256sum`-compatible `SHA256SUMS`, relative `FROM`, `PARAMETER num_ctx 65536`, Qwen4 `RENDERER`/`PARSER`, commented `FROM` when split shards are not merged) and adds an `mmproj` vision projector as a second `FROM` line. The Pithos steps around it stay in the script: busy-box checks, name-clash check, `ollama create`, `--test`, `--smoke-test`, `--prune-shards`, and `load`. When `kryptos` is not installed, the built-in implementation runs unchanged and the script prints an install hint (`pip install git+https://github.com/BuboTheWise/Kryptos`, base install only). `MODEL_INSTALL_ENGINE=builtin` forces the built-in path; `MODEL_INSTALL_ENGINE=kryptos` stops with that hint if Kryptos is missing. The script stays standalone: a downloaded copy works with no Kryptos and no repo.

## Why

Pithos is an open, offline-first local-AI build on 16 GB BC-250 boards. The main job of this tool is to install a model into Ollama. Models get pulled, gated, relicensed or renamed. A Pithos unit should keep working, and keep its ability to pass models on, even when the original download disappears. Installing a model also archives it, so the models you saved stay in your own hands. In the Pithos story, hope is what stayed in the jar. The built-in archive does the same job.

A Pithos unit is also a **library and a courier**. The archive, built in and also available on its own via the `archive` subcommand, stores models the unit cannot run itself, so a stronger offline machine (for example a 24 GB RTX 3090 box) can load them later with no internet.

## Goals

1. **Install like Ollama, from Hugging Face.** One command in the `ollama pull hf.co/...` style that ends with a runnable Ollama model. Installing is the main job.
2. **Archive, built in.** Keep the published GGUF files in a plain directory, with checksums and a ready-to-use Modelfile. Archiving happens as part of install, and is also available on its own via the `archive` subcommand.
3. **Load offline.** Any Linux machine with Ollama can load an archived folder with no internet and no script.
4. **Handle split GGUFs.** Merge split shards into one file, because Ollama's Modelfile `FROM` needs a single file and `ollama pull hf.co/...` refuses split GGUFs.
5. **Keep it simple.** Plain files, a few commands, few dependencies.
6. **Standalone and portable.** The tool is one file. It stays part of Pithos, but anyone can download just that file and run it on any Linux machine, with or without the rest of the repo. See [Standalone tool](#standalone-tool).

## Non-goals

- No manifests, metadata databases or provenance records beyond `SHA256SUMS` and the Modelfile.
- No `export`, `list`, `verify` or other subcommands. Use `ls`, `du`, `rsync` and `sha256sum -c`.
- No web UI, daemon, scheduler or background service.
- No checking whether a model fits the local machine before archiving it.
- No automatic model search.
- No hardware fit recommender. File-size fit math is unreliable on the BC-250's 16 GB shared memory and on models like Qwen4 whose lookup table runs from SSD. The one-line size warning on `pull` and `load` stays a warning. It is not a recommendation.
- No model-quality testing (see the tested list in `docs/MODELS.md`).
- No committing model weights to the repo.

## Reference profiles

Both profiles are 16 GB shared-memory BC-250 boards.

| Profile | Setup | Baseline today |
|---|---|---|
| Desktop profile | GUI plus model | `qwen3.5:9b`, 6.7 GB in use |
| Headless profile (BC-250 node) | No desktop, model only, Arch Linux with Ollama | Qwen3.6-35B-A3B UD-IQ2_M, 12 GB in use, 64k context |

Weights plus KV cache have to stay under roughly 13 GiB, less with a desktop running. The tool uses ~13 GiB only for a one-line fit warning on local loads.

## Command line

Target script: `tools/model-install.sh`. Milestone 1 renames the v1 script `tools/gguf-ollama.sh` to `tools/model-install.sh`. This document does not rename the file. In this spec, `<tool>` means `./model-install.sh` when downloaded on its own, or `tools/model-install.sh` inside the repo. Both behave the same.

```fish
<tool> --help       # works standalone
<tool> --version    # prints the tool version, e.g. model-install 1.1.0
```

```fish
<tool> pull    <ref> [--name <name>] [--num-ctx <n>] [--profile headless|gui] [--test] [--note <text>] [--archive <dir>] [--dry-run]
<tool> archive <ref> [--name <name>] [--num-ctx <n>] [--archive <dir>] [--dry-run]
<tool> load    <directory-or-ref> [--name <name>] [--profile headless|gui] [--test] [--note <text>] [--archive <dir>] [--dry-run]
```

### Reference format

```
[hf.co/]<org>/<repo>:<tag>
[hf.co/]<org>/<repo>:<exact-file>.gguf
```

- The `hf.co/` prefix is optional. A `https://huggingface.co/` URL prefix is also stripped.
- The tag resolves against the repo's file listing, like Ollama's quant tags. Matching order:
  1. Exact file name or path ending in `.gguf`.
  2. A quant subfolder named like the tag (for example `UD-IQ2_XXS/`).
  3. A file `<repo-stem>-<tag>.gguf` or `<tag>.gguf`, including split sets (`<stem>-<tag>-00001-of-0000N.gguf`).
  4. A single loose match on the file name.
- A split set is selected as a whole. If a shard is missing from the listing, the tool stops with an error.
- If the tag matches more than one quant, the tool stops and lists the candidates. It never guesses.

### `pull`

Installing a model is `pull`. It archives the published files (the built-in archive), then creates the Ollama model.

1. Resolve the ref and download the GGUF file(s) into the archive (same as `archive`). If those files are already in the archive and pass `SHA256SUMS`, skip the file listing and the download. Do not use the network.
2. If the quant is split, merge the shards into one file with `llama-gguf-split --merge <first-shard> <merged>.gguf`. Before that, compare MemAvailable plus real disk swap (not zram) with the largest tensor in the shards (from the GGUF header, or the largest shard if the header cannot be read). If memory is short, stop the ollama service for the merge and add a temporary swap file (btrfs `mkswapfile`, otherwise `fallocate` + `mkswap` + `swapon`) sized to the gap plus margin. That needs sudo. If sudo is unavailable or declined, stop and print the commands to do it by hand. A non-zero exit from `llama-gguf-split` deletes the partial merged file and does not record a checksum. A merged file is recorded only when its size is within 1% of the sum of the shard sizes. The script never runs `ollama pull`. If the Modelfile has no live `FROM` of a local `.gguf`, or the Ollama name is already a much larger library model, it stops.
3. Write the `Modelfile` (see below).
4. Run `ollama create <name> -f Modelfile` from the model folder.
5. Print `ollama run <name>`.

If the model is too large for this machine, `pull` still archives it, then prints one fit warning. It does not fail only because of size.

### `archive`

`archive` is the built-in archive on its own. It stores the model and does not call `ollama create`. Install (`pull`) does this same archive step, then creates the Ollama model.

1. Resolve the ref. If the published GGUF files are already in the archive and pass `SHA256SUMS`, skip the rest of this command's network access.
2. Download the published GGUF file(s) as published, keeping repo subfolders. Skip this when step 1 already verified them.
3. Write or update `SHA256SUMS` (standard `sha256sum` format, paths relative to the model folder).
4. Copy `README.md` (model card) and `LICENSE`/`LICENSE.md` over HTTPS if the repo has them. Skip quietly if not.
5. Write the `Modelfile`.
6. If the quant is split and `llama-gguf-split` is on `PATH`, also create the merged file so the folder is ready to load. If the merge tool is missing, keep the shards and write the Modelfile with `FROM` commented out and the merge command shown.
7. Do **not** call `ollama create`.

`archive` never refuses or warns about a model being too big for the local machine.

### `load`

1. Accept a folder path, or a ref that maps to `<archive-root>/<org>/<repo>`.
2. Require a `Modelfile` in that folder.
3. If the Modelfile's `FROM` is commented out because the shards are unmerged, merge them if `llama-gguf-split` is available, then fix the Modelfile. Otherwise stop and print the merge command.
4. Run `ollama create <name> -f Modelfile`. The name comes from `--name`, else from the `# ollama name:` comment in the Modelfile.
5. Use no network. Must work with the machine offline. `load` never lists or downloads files. Skipping the network for files that already pass `SHA256SUMS` is a `pull` and `archive` rule, not a `load` rule.

A recipient who has no copy of the tool does the same by hand:

```fish
cd <copied-folder>
sha256sum -c SHA256SUMS
ollama create <name> -f Modelfile
```

### Options

| Option | Meaning |
|---|---|
| `--name <name>` | Ollama model name. Default: repo name (without `-GGUF`) plus quant, lowercased, e.g. `qwen3.6-35b-a3b:ud-iq2_m` |
| `--num-ctx <n>` | `PARAMETER num_ctx` written to the Modelfile. Default `65536`. Overrides the profile preset when both are set |
| `--profile headless\|gui` | On `pull` and `load` only. Writes that profile's preset lines into the Modelfile. With no `--profile`, the Modelfile keeps today's behavior |
| `--test` | On `pull` and `load` only, after the model is created. Runs the built-in metrics test and writes a results file. Not a new subcommand |
| `--note <text>` | Short label recorded by `--test` (other load present, or not). No hostname, username, or path |
| `--archive <dir>` | Archive root. Overrides `$PITHOS_MODEL_ARCHIVE`. Default `~/models/archive` |
| `--dry-run` | Print the plan (files to download, merge, Modelfile, create, test). Write nothing |
| `--renderer`, `--parser` | Override the family lines in the Modelfile |
| `--param key=value` | Repeatable. Adds or replaces a `PARAMETER` line (v1.7). `num_ctx=N` is the same as `--num-ctx N` |
| `--force` | Override the busy-box check and the name-clash refusal (v1.7) |
| `--wait <seconds>` | Wait up to that long for an idle box instead of aborting (v1.7) |
| `--smoke-test` | On `pull` and `load`, idle box only: short `--verbose` prompt, report offload, `CPU_Mapped`, predicted memory and OOM; non-zero exit on partial offload or OOM (v1.7) |
| `--prune-shards` | Delete this quant's shards after a verified merge and create. Alias `--delete-shards` (v1.7) |
| `--gguf-split <path>` | Path to `llama-gguf-split` (v1.7) |

### Profiles

`--profile` is optional. The presets live inside the single script, so a standalone copy has the same lines. They only change the generated Modelfile. They do not search for a model and they do not decide whether a quant fits.

| Profile | Matches | Preset lines | Note in the Modelfile |
|---|---|---|---|
| `headless` | Headless profile (BC-250 node): no desktop | `PARAMETER num_ctx 65536` | `# profile: headless` |
| `gui` | Desktop profile: GUI plus model | `PARAMETER num_ctx 65536` | `# profile: gui` and `# shares memory with the desktop` |

Both presets use the same context. The gui line is a reminder that the desktop is using the same 16 GB, not a different context size. `--num-ctx` replaces `num_ctx` when it is also passed. Family `RENDERER` and `PARSER` lines are unchanged.

With no `--profile`, the Modelfile is what it is today: `PARAMETER num_ctx 65536` unless `--num-ctx` is set, and no profile comment.

### Archive root

First of: `--archive`, `$PITHOS_MODEL_ARCHIVE`, `~/models/archive`. Put it on any disk or USB drive.

## Archive layout

One folder per repo, files as published:

```
~/models/archive/
├── unsloth/
│   ├── Qwen3.6-35B-A3B-GGUF/
│   │   ├── Qwen3.6-35B-A3B-UD-IQ2_M.gguf      # 11.52 GB, as published
│   │   ├── Modelfile
│   │   ├── SHA256SUMS
│   │   ├── README.md                          # if published
│   │   └── LICENSE                            # if published
│   └── Qwen4-35B-A3B-GGUF/
│       └── UD-IQ2_XXS/
│           ├── Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf   # 11,876,524,128 bytes
│           ├── Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf   # 11,520,258,240 bytes (mostly the ~10.7 GiB lookup table)
│           └── Qwen4-35B-A3B-UD-IQ2_XXS.gguf                  # merged, for Ollama
│       ├── Modelfile
│       ├── SHA256SUMS
│       ├── README.md
│       └── LICENSE
```

Notes:

- **Published shards are kept.** They are the archival copy that matches upstream. The merged file is an extra convenience copy.
- The merged file is named after the first shard with `-00001-of-0000N` removed, and sits in the same folder as the shards.
- **Sharing = copying the folder** (USB, `rsync`, over the cluster link). The recipient runs `sha256sum -c SHA256SUMS`.
- **Multiple quants in one repo:** the folder holds all of them, but there is one `Modelfile`, pointing at the last quant pulled or archived. See open questions.
- **`--test` writes** `results/<YYYY-MM-DD>-<profile>.md` in that same folder. It is a plain text file, not a database.

## Modelfile

Rules:

- Relative `FROM ./<file>.gguf`, pointing at the single file or the merged file.
- `PARAMETER num_ctx 65536` by default.
- Family-specific lines when known. Qwen4 gets `RENDERER qwen4` and `PARSER qwen4` (needs Ollama >= 0.40.21). Other families keep Ollama's defaults.
- One comment line, `# ollama name: <name>`, so `load` knows the default name. Ollama ignores comments.
- With `--profile`, also write the preset lines from the table above, including the `# profile:` comment. Without `--profile`, do not write a profile comment.

Single file (Qwen3.6, the tested headless-profile model):

```
# ollama name: qwen3.6-35b-a3b:ud-iq2_m
FROM ./Qwen3.6-35B-A3B-UD-IQ2_M.gguf
PARAMETER num_ctx 65536
```

Split, merged (Qwen4):

```
# ollama name: qwen4:35b-a3b
FROM ./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf
PARAMETER num_ctx 65536
RENDERER qwen4
PARSER qwen4
```

Split, not yet merged (merge tool missing when archived). Not ready to load until merged:

```
# ollama name: qwen4:35b-a3b
# Split GGUF. Merge the shards, then uncomment FROM:
#   llama-gguf-split --merge UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf
# FROM ./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf
PARAMETER num_ctx 65536
RENDERER qwen4
PARSER qwen4
```

## Idempotency

- `pull` and `archive` make no network calls when the local GGUF files for that ref pass `SHA256SUMS`. No file listing and no download. If a file has no checksum yet, record one after a successful download so a later run can skip.
- v1 does **not** do this. `store_ref`, used by `pull` and `archive`, calls `resolve_files` on every run. That fetches the Hugging Face file listing even when the files are already present, and the skip check is file size, not `SHA256SUMS`. `load` does not call `resolve_files`.
- A merged file that passes `SHA256SUMS` and is within 1% of the shard sizes is not merged again. A partial merge (no checksum, or the wrong size) is deleted and merged again. Its checksum is not recorded.
- Re-running `pull` on an archived model re-runs `ollama create`, which is harmless.
- Interrupted downloads: partial files are kept as `<file>.part` and resumed on re-run. They are never recorded in `SHA256SUMS`.

## Metrics test

`--test` is a flag on `pull` and `load`, not a new subcommand. It runs after `ollama create` succeeds. `archive` does not accept it. `--dry-run` prints that a test would run and writes nothing.

The prompts and the field list live in the script, next to the profile presets. Timing comes from Ollama's local HTTP API, not from scraping `ollama run --verbose` text, which can change between versions. The computed rates are the same numbers that `ollama run --verbose` prints.

1. `POST http://localhost:11434/api/generate` with `stream` false and the fixed prompt `What is the capital of France?`. `POST /api/chat` is fine instead, if it returns the same timing fields. Read `done`, `response`, `total_duration`, `load_duration`, `prompt_eval_count`, `prompt_eval_duration`, `eval_count`, and `eval_duration`. Durations are nanoseconds. The call passes when the command exits 0, `done` is true, `eval_count` is greater than 0, and `response` is non-empty and contains `Paris`.
2. Compute `prompt_eval_rate_tok_s` as `prompt_eval_count / (prompt_eval_duration / 1e9)` and `eval_rate_tok_s` as `eval_count / (eval_duration / 1e9)`. `load_duration_ms` is `load_duration / 1e6`.
3. Optionally send a second fixed prompt, a short sentence repeated until it is a large fraction of `num_ctx`. Record its rates separately. The first prompt is the one the results file must contain.
4. Processor split and size come from `ollama ps`, or from `GET http://localhost:11434/api/ps`. Also record `ollama --version`.

`curl` does the HTTP call. It is already how the tool can download files, so `--test` adds no dependency. Parse the JSON with plain bash and `sed`. `jq` may be used when it is already on `PATH`, as an optional fast path. `jq` and `python3` are not required. Do not write the request URL into the results file.

The results file is `results/<YYYY-MM-DD>-<profile>.md` inside the model's archive folder (UTC date). With no `--profile`, the name uses `unset`. If that file already exists, add `-2`, `-3`, and so on. One file holds a short markdown table for a person and a `key=value` block for a machine. No second file.

Required keys:

| Key | Source |
|---|---|
| `profile` | `headless`, `gui`, or `unset` |
| `model_ref` | The ref that was pulled or loaded, or the Ollama name |
| `quant` | The tag or quant folder |
| `file_sha256` | SHA256 of the GGUF `FROM` points at |
| `ollama_version` | `ollama --version` |
| `context` | `num_ctx` from the Modelfile |
| `eval_rate_tok_s` | `eval_count / (eval_duration / 1e9)` from the generate JSON. Same figure `ollama run --verbose` prints as eval rate |
| `prompt_eval_rate_tok_s` | `prompt_eval_count / (prompt_eval_duration / 1e9)`. Same figure `--verbose` prints as prompt eval rate |
| `load_duration_ms` | `load_duration / 1e6` from the generate JSON. Same load time `--verbose` prints |
| `processor` | PROCESSOR from `ollama ps`, or the processor field from `/api/ps` |
| `size` | SIZE from `ollama ps`, or the size field from `/api/ps` |
| `note` | `--note` text, or empty |

Do not write a hostname, a username, a home directory, or any other path. `file_sha256` is the hash, not the path of the file. `--note` is a short label such as `ollama only` or `desktop and browser`. Reject a note that contains `/` or `@`.

```
# model-install test

profile=headless
model_ref=hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS
quant=UD-IQ2_XXS
file_sha256=<64 hex chars>
ollama_version=0.40.21
context=65536
eval_rate_tok_s=12.4
prompt_eval_rate_tok_s=40.1
load_duration_ms=3200
processor=100% GPU
size=12 GB
note=ollama only
```

## Publishing results

A results file has no hostname, username, or path, so it can be committed.

1. Copy `results/<date>-<profile>.md` from the archive folder into the repo at `docs/results/<model>/<date>-<profile>.md`.
2. Open a pull request with that file. Do not commit weights.
|3. `docs/MODELS.md` keeps a tested-models table per reference profile, built from those files. Desktop/gui is a desktop machine. Headless is a BC-250 node.

The tool does not push to the repo. Publishing is a copy and a pull request.

## Standalone tool

The script is its own portable, self-contained tool. It stays in the Pithos repo, but anyone must be able to download just that one file and run it.

**Requirements**

- **One file.** No sourcing other repo files, no repo-relative paths, no Pithos config, no reliance on the current directory. Paths come from arguments, environment variables or `~`.
- **Download URL** (public repo, `main` branch):

  ```
  https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh
  ```

- **`--help` and `--version`** work standalone. `--help` lists the three subcommands, the reference format, the options (including `--profile` and `--test`), the archive root, the dependencies and the download URL.
- **Version string** inside the script (for example `VERSION="1.1.0"`), bumped when behavior changes, so a downloaded copy can say what it is.
- **Optional published SHA256** so a download can be checked: `tools/model-install.sh.sha256` next to the script in the repo, or the hash listed in `docs/MODELS.md`. Proposed: the `.sha256` file next to the script, updated in the same commit as the script.
- **Same behavior inside the repo and standalone.** Covered by a test (acceptance test 14).
- **Archiving stays portable too:** an archived folder plus this one script is enough to load the model on another machine.

**Dependencies**

| Tool | Needed for | Required? | Arch install |
|---|---|---|---|
| `bash` (4+) | runs the script | required | base system |
| `curl` **or** `wget` | file listing and downloads over HTTPS | required (one of them) | base system / `sudo pacman -S curl wget` |
| `sha256sum` | checksums | required | base system (coreutils) |
| `ollama` | `pull`, `load` (Qwen4 needs >= 0.40.21) | for loading only | already on a Pithos unit |
| `llama-gguf-split` | merging split quants | split quants only | see below |
| `python3` | v1 uses it to read the HF file listing | v1 only; to be removed | base system |
| `hf` | not needed (see below) | optional | `sudo pacman -S python-huggingface-hub` or `pipx install huggingface_hub` |

Public repos need no Hugging Face login. `load` needs only `ollama` (plus `llama-gguf-split` if the folder holds unmerged shards).

**Getting `llama-gguf-split` on Arch**

```fish
# Option 1: distro package, if it ships the tool
sudo pacman -S llama-cpp
pacman -Ql llama-cpp | string match '*llama-gguf-split*'

# Option 2: official llama.cpp release tarball (pick the current release tag)
set tag b<NNNN>
wget https://github.com/ggml-org/llama.cpp/releases/download/$tag/llama-$tag-bin-ubuntu-vulkan-x64.tar.gz
tar xzf llama-$tag-bin-ubuntu-vulkan-x64.tar.gz
fish_add_path (dirname (path resolve (find . -name llama-gguf-split | head -n 1)))
llama-gguf-split --help
```

- Release asset names change between llama.cpp releases, so check the release page for the exact file name.
- To build from source instead: clone llama.cpp, then `cmake -B build && cmake --build build --target llama-gguf-split`. The binary is `build/bin/llama-gguf-split`.
- Once the tool is on `PATH`, the script finds it. The script must never depend on where it was downloaded.

**Downloading from Hugging Face without the `hf` CLI: recommended**

It is feasible, and it is the recommendation. Checked against the public Hugging Face API on 2026-12-07:

- **File listing:** `https://huggingface.co/api/models/<org>/<repo>/tree/main?recursive=1` returns JSON with each file's `path`, `size`, and for large files `lfs.oid`, which is the file's SHA256. For Qwen4 UD-IQ2_XXS shard 2, `lfs.oid` is `419b9385...dc4b4`, which matches the `x-linked-etag` header on download.
- **Download:** `https://huggingface.co/<org>/<repo>/resolve/main/<path>` redirects (302) to the CDN and supports byte ranges (`accept-ranges: bytes`), so `wget -c` and `curl -L -C -` can resume an interrupted download.

```fish
wget -c -O <dest> https://huggingface.co/<org>/<repo>/resolve/main/<path>
# or
curl -L -C - -o <dest> https://huggingface.co/<org>/<repo>/resolve/main/<path>
```

What this buys: one fewer dependency, nothing to install with pip or pipx, and the upstream SHA256 is available before the download, so the tool can verify each file after download and before recording it in `SHA256SUMS`.

Rules:

- Use `curl` if present, else `wget`. `hf` is not required for any command.
- The JSON listing is parsed without `python3`. Use a small, careful extraction of `path`, `size` and `lfs.oid` for the entries in the listing (for example with `awk`/`sed`), or keep `python3` only if that proves unreliable. See open questions.
- Download to `<file>.part` and rename when complete, so a partial file is never mistaken for a finished one and never enters `SHA256SUMS`.
- Verify a finished download against the upstream SHA256 when the listing has one.
- Gated repos are out of scope for v1.

## Licenses and sharing

- Archiving for local use is fine. **Re-distribution must follow each model's license.** Most GGUFs used here are Apache-2.0 or MIT; some are not.
- Keep the model card and license in the folder when available, so a recipient has the terms with no internet.
- The project does not commit weights to the repo and does not host models.

## First use case: the BC-250 node installs the Qwen4 test model (acceptance test #1)

The BC-250 node is the headless-profile workhorse: Arch Linux, Ollama, currently running `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M`. The first real test is to download just the script onto the BC-250 node and use it to install the Qwen4 test model, `unsloth/Qwen4-35B-A3B-GGUF` UD-IQ2_XXS. Installing archives the shards as part of the job. The sequence also runs `archive` on its own first, to show that subcommand.

**What is needed**

| Item | Detail |
|---|---|
| Model | `unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS`, two split shards: 11,876,524,128 + 11,520,258,240 bytes = 23,396,782,368 bytes (about 23.4 GB) |
| Merge | Required. `llama-gguf-split --merge` makes one file of about 23.4 GB |
| Disk | About 47 GB free for shards plus merged file |
| Ollama | >= 0.40.21, with `RENDERER qwen4` / `PARSER qwen4` in the Modelfile |
| Current model | The existing Qwen3.6 model in Ollama is not changed. The test uses a separate Ollama name |

**Command sequence (fish)**

```fish
# 0. Checks
ollama --version                 # must be 0.40.21 or newer
df -h ~                          # need about 47 GB free for this model
command -v llama-gguf-split      # if empty, install it (see "Getting llama-gguf-split on Arch")

# 1. Get the standalone script
mkdir -p ~/model-install
cd ~/model-install
wget https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh
chmod +x model-install.sh
./model-install.sh --version
./model-install.sh --help

# 2. Optional: check the script against the published hash
wget https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh.sha256
sha256sum -c model-install.sh.sha256

# 3. Archive the two shards (download only, about 23.4 GB)
./model-install.sh archive hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS

# 4. Install: merge the shards, write the Modelfile, ollama create, record a headless result
./model-install.sh pull hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS --name qwen4:35b-a3b --profile headless --test --note "ollama only"

# 5. Check the archive
cd ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF
ls -l UD-IQ2_XXS
cat Modelfile
sha256sum -c SHA256SUMS

# 6. Check Ollama and run a test prompt
ollama list
ollama run qwen4:35b-a3b "What is the capital of France?"
ollama ps

# 7. Offline re-run: load from the archive with the network disabled
sudo systemctl stop NetworkManager  # or disconnect the network another way
~/model-install/model-install.sh load ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF --name qwen4:35b-a3b
ollama run qwen4:35b-a3b "Say hello in one sentence."
sudo systemctl start NetworkManager
```

Step 4 skips the downloads from step 3 and goes straight to the merge. When the files from step 3 pass `SHA256SUMS`, step 4 does not contact the network. Running only step 4 (`pull`) also works; step 3 is there to show that `archive` alone stores the model.

**Pass criteria**

1. The script downloads with `wget`, runs from `~/model-install` with no repo checkout, and `--version` and `--help` print.
2. The archive `~/models/archive/unsloth/Qwen4-35B-A3B-GGUF/` contains:
   - `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf` (11,876,524,128 bytes) and `-00002-of-00002.gguf` (11,520,258,240 bytes), the published shards;
   - `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`, the merged file;
   - `SHA256SUMS`, and `sha256sum -c SHA256SUMS` passes;
   - `Modelfile` with `FROM ./UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`, `PARAMETER num_ctx 65536`, `RENDERER qwen4`, `PARSER qwen4`.
3. `ollama list` shows `qwen4:35b-a3b`, and still shows the existing Qwen3.6 model.
4. `ollama ps` shows the Qwen4 model loaded.
5. `--test` exits 0. `/api/generate` for `What is the capital of France?` returns `done` true, `eval_count` greater than 0, and a non-empty `response` that contains `Paris`. The results file records `eval_rate_tok_s`.
6. With networking disabled, `load` from the archive succeeds and the model answers a prompt.
7. Record for the open question on Qwen4 memory: the PROCESSOR split, memory in use, and prompt and generation tok/s in the results file. Those tok/s match what `ollama run --verbose` prints. These are observations, not pass/fail.
8. `--profile headless --test` writes `results/<YYYY-MM-DD>-headless.md` in the model folder. The file has every required key, `profile=headless`, and no hostname, username, or path. That file is the first one to publish under `docs/results/`.

**Disk note:** if the BC-250 node does not have about 47 GB free, `--delete-shards` is not the answer, because it removes the archival copy. Free space, or use another disk as the archive root (`--archive` or `$PITHOS_MODEL_ARCHIVE`).

## Worked examples

### Single file: Qwen3.6-35B-A3B UD-IQ2_M (tested headless-profile model)

```fish
<tool> pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M
# resolves: Qwen3.6-35B-A3B-UD-IQ2_M.gguf (11.52 GB)
# -> ~/models/archive/unsloth/Qwen3.6-35B-A3B-GGUF/{Qwen3.6-35B-A3B-UD-IQ2_M.gguf, Modelfile, SHA256SUMS}
# -> ollama create qwen3.6-35b-a3b:ud-iq2_m -f Modelfile
# prints: ollama run qwen3.6-35b-a3b:ud-iq2_m
```

### Split file: Qwen4-35B-A3B UD-IQ2_XXS (untested on a BC-250)

The full standalone sequence for this model on the BC-250 node, with pass criteria, is in [First use case](#first-use-case-the-bc-250-node-installs-the-qwen4-test-model-acceptance-test-1).

```fish
<tool> archive hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS
# resolves: UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf (11,876,524,128 bytes)
#           UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf (11,520,258,240 bytes)
# merges to: UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf (if llama-gguf-split is present)

# On any Linux machine with Ollama, offline:
<tool> load ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF
# or by hand:
cd ~/models/archive/unsloth/Qwen4-35B-A3B-GGUF
sha256sum -c SHA256SUMS
ollama create qwen4:35b-a3b -f Modelfile
```

## Error cases

| Case | Behavior |
|---|---|
| Ref has no `:<tag>` or wrong shape | Stop. Show the expected `<org>/<repo>:<tag>` form |
| Repo not found, or network down during `pull`/`archive` | Stop with the URL that failed, unless the local files for that ref already pass `SHA256SUMS`. Then do not use the network. Leave no checksum for partial files |
| Tag matches nothing | Stop. List the repo's GGUF files |
| Tag matches several quants | Stop. List the candidates so the user can pass an exact file name |
| Split set missing a shard in the listing | Stop. Name the missing shard |
| Neither `curl` nor `wget` is present and a download is needed | Stop with install hints for both |
| Downloaded file's SHA256 differs from the upstream `lfs.oid` | Delete or rename the bad file, stop, say which file failed |
| Split quant and `llama-gguf-split` missing | `archive`: keep shards, commented `FROM`. `pull`/`load`: archived, stop before `ollama create`, print the merge command |
| `llama-gguf-split` exits non-zero, or the merged file is not within 1% of the shard sizes | Delete the partial merged file. Do not record its checksum. Stop. The shards stay. Do not run `ollama pull` |
| Not enough RAM for the largest tensor (MemAvailable plus disk swap, not zram) | Stop ollama, add a temporary swap file with sudo, and remove it when the script exits. If sudo is unavailable or declined, stop and print the hand commands |
| Modelfile `FROM` is not a local `.gguf`, or the Ollama name is already a much larger library model | Stop before `ollama create`. Do not run `ollama pull` |
| `ollama` missing | `archive` works. `pull`/`load`: archive kept, stop, print the by-hand `ollama create` line |
| Ollama older than 0.40.21 and the model is Qwen4 | Warn, continue |
| Not enough disk space for shards plus merged file (split ~2x) | Stop before merging with a clear message (check free space first) |
| Model likely too big for this machine | `archive`: no warning. `pull`/`load`: one-line warning, continue |
| `load` folder has no Modelfile | Stop. Say the folder is not an archive folder |
| `--profile` is not `headless` or `gui` | Stop. List the two names |
| `--test` on `archive` | Stop. `--test` is only for `pull` and `load`, after a model exists |
| `--note` contains `/` or `@` | Stop. Ask for a short label with no path, hostname, or username |
| `--test` and the generate request fails | Keep the archive. Stop and say the metrics test failed |

## Acceptance criteria and tests

Automated tests use mocked download/`ollama`/`llama-gguf-split` and fixture file listings (v1: `tests/gguf-ollama-mock.sh`). Real-file tests run by hand on a Linux box with Ollama.

1. **First use case (BC-250 node, Qwen4 split model, standalone script):** follow [First use case](#first-use-case-the-bc-250-node-installs-the-qwen4-test-model-acceptance-test-1). `wget` the single script onto the BC-250 node, archive and pull `unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS` with `--name qwen4:35b-a3b --profile headless --test`, and check: merged GGUF, `SHA256SUMS` and `Modelfile` in the archive; `ollama list` shows `qwen4:35b-a3b`; `ollama ps` shows it loaded; `--test` exits 0 and `/api/generate` returns `done` true, `eval_count` greater than 0, and a non-empty response containing `Paris`, with `eval_rate_tok_s` recorded; an offline re-run of `load` succeeds; `results/<date>-headless.md` has the required keys and no hostname, username, or path.
2. **Ref parsing:** `hf.co/org/repo:TAG`, `org/repo:TAG`, and a `huggingface.co` URL all resolve to the same files.
3. **Tag resolution:** a quant tag, a quant subfolder and an exact `.gguf` name each select the right file or split set. Ambiguous and unknown tags stop and list candidates.
4. **Single-file archive:** `archive unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` creates `unsloth/Qwen3.6-35B-A3B-GGUF/` with the GGUF, `SHA256SUMS`, `Modelfile`, and does not call `ollama create`. `sha256sum -c SHA256SUMS` passes.
5. **Single-file pull:** `pull` does the above, runs `ollama create`, and prints `ollama run <name>`. `ollama run <name>` answers a prompt.
6. **Split-merge test:** `pull`/`archive` on `unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS` downloads both shards (sizes 11,876,524,128 and 11,520,258,240 bytes) and produces `UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS.gguf`. The merged file loads in Ollama (`ollama create`, then a prompt), and the published shards are still present.
7. **Split without merge tool:** `archive` keeps the shards, writes the commented Modelfile with the merge command, and explains how to get `llama-gguf-split`.
8. **Offline load test:** copy an archive folder to another directory or machine, with the network disabled. Both `<tool> load <folder>` and the by-hand `ollama create <name> -f Modelfile` succeed, for a single-file model and a merged split model.
9. **Idempotency:** running `archive` or `pull` twice skips downloads and merges, leaves file contents unchanged, and makes no network call on the second run when `SHA256SUMS` passes. `load` still uses no network.
10. **Fit warning:** a quant over ~13 GiB produces no warning from `archive` and one line from `pull`/`load`.
11. **Dry run:** `--dry-run` prints the plan and creates nothing.
12. **Simplicity:** no new subcommands beyond `pull`, `archive`, `load`; no manifest or database files in the archive.
13. **OPSEC:** no personal names, usernames, home paths (use `~` or `/home/<user>`), hostnames or emails in code, docs or tests.
14. **Standalone copy:** copy only `tools/model-install.sh` into an empty temp directory outside the repo and run the mock suite against that copy. Every test passes with the same results as the in-repo copy. `--help` and `--version` work there.
15. **No repo ties:** `rg` on the script finds no `source`/`.` of other repo files and no repo-relative paths. Once the plain-HTTPS download work is done, it also runs with `python3` and `hf` absent from `PATH`.
16. **Profile preset:** `pull` or `load` with `--profile headless` writes `PARAMETER num_ctx 65536` and `# profile: headless`. `--profile gui` writes the same `num_ctx` plus `# profile: gui` and `# shares memory with the desktop`. With no `--profile`, the Modelfile has no profile comment and keeps today's `num_ctx` behavior. `--num-ctx` overrides the preset number.
17. **Metrics test:** `--test` writes `results/<date>-<profile>.md` containing `profile`, `model_ref`, `quant`, `file_sha256`, `ollama_version`, `context`, `eval_rate_tok_s`, `prompt_eval_rate_tok_s`, `load_duration_ms`, `processor`, `size`, and `note`. Rates and load time are computed from the `/api/generate` (or `/api/chat`) JSON fields, not from `ollama run --verbose` text, and they match what `--verbose` prints. Processor and size come from `ollama ps` or `/api/ps`. The file contains no hostname, username, or path. `--note` text is stored. A note containing `/` or `@` is rejected. The test uses `curl` and bash/`sed` only. `jq` is optional.
18. **Safe merge:** a non-zero `llama-gguf-split` deletes the partial merged file and records no checksum. A merged file whose size is not within 1% of the shard sum is deleted and not checksummed. A `--name` that Ollama already has, built from different blobs (for example an Ollama library model), is refused unless `--force`, and `ollama create` is not called. `ollama pull` is never run. When MemAvailable plus disk swap (not zram) is below the largest tensor, the script stops instead of merging if sudo cannot add swap.
19. **Interrupted merge (v1.7):** the merge writes `<merged>.gguf.merging` and renames it only after the size check. Ctrl-C or TERM kills the merge, deletes the partial file, removes any temporary swap, restarts Ollama if the script stopped it, and exits 130 or 143. An OOM kill (exit 137) is reported as such.
20. **Resume (v1.7):** a re-run reuses shards and a merged file that pass `SHA256SUMS` and goes straight on to the Modelfile and create, offline. A complete hand-made merge (GGUF magic, size within 1% of the shards) is adopted. Any other unrecorded file at the merged path is refused, never deleted.
21. **Busy box (v1.7):** stopping Ollama, `ollama create`, `--test` and `--smoke-test` need an idle box. Busy means established connections on the Ollama port, API requests in the Ollama journal within the last `MODEL_INSTALL_BUSY_WINDOW` seconds (default 120), or GPU busy at 30% or more. No readable signal counts as busy. `ollama ps` and `/api/ps` are shown for information only, because `ollama ps` can be empty while serving. `--wait N` polls up to N seconds. `--force` overrides. Download and merge with Ollama running do not need an idle box.
22. **Family defaults and `--param` (v1.7):** Qwen4 Modelfiles get `RENDERER qwen4`, `PARSER qwen4`, `num_ctx 65536`, `temperature 1.0`, `top_p 0.95`, `top_k 20`, `min_p 0.01`, `presence_penalty 1.5`. `--param key=value` (repeatable) adds or replaces a `PARAMETER` line. Nothing else (for example `draft_num_predict`) is ever written unless passed with `--param`.
23. **Smoke test (v1.7):** `--smoke-test` (idle box only) runs a short `ollama run --verbose` prompt and reports eval rate, offloaded N/M layers, `CPU_Mapped` sizes, the scheduler `predicted` line and any OOM from the Ollama and kernel journals. It exits non-zero when not all layers are on the GPU or on OOM. A large `CPU_Mapped` buffer alone (about 11 GB for Qwen4's engram table) is not a failure.
24. **Prune (v1.7):** `--prune-shards` (alias `--delete-shards`) deletes this quant's shards and their `SHA256SUMS` lines only after a verified merge and a successful create. Without the flag nothing is deleted.

## v1.7: trying new quants on a busy node

v1.7 targets the workflow of trying new GGUF quants on a 16 GB BC-250 node that is serving an agent over the Ollama API.

- **Default name includes the quant:** `<repo without -GGUF, lowercase>:<quant, lowercase>`, for example `qwen4-35b-a3b:ud-iq2_xs`. `--name` overrides it.
- **One Modelfile per quant:** `Modelfile.<quant>` sits next to `Modelfile` (the last one written). Each records `# source:` and `# ollama name:`; a re-run without `--name` reuses the recorded name. `load <ref>` copies the matching `Modelfile.<quant>` to `Modelfile`.
- **Merge memory:** when MemAvailable plus disk swap is short, the script first adds a temporary swap file with Ollama still running (`btrfs filesystem mkswapfile` on btrfs, `fallocate` + `mkswap` elsewhere; `/var/tmp` preferred, tmpfs skipped) and removes it after the merge. It stops Ollama only as a last resort, only when the box is idle, and always restarts it.
- **Disk check:** counts only bytes still missing, plus the merge output when the merged file is not yet recorded, so a re-run of a finished archive never fails it.
- **Tools:** the listing parser runs on any POSIX awk (mawk or gawk). `llama-gguf-split` is found via `--gguf-split PATH`, `$LLAMA_GGUF_SPLIT`, `PATH`, then `/usr/bin`, `/usr/local/bin`, `/opt/llama.cpp/bin` (CachyOS/Arch: `sudo pacman -S llama.cpp` gives `/usr/bin/llama-gguf-split`).
- **Ollama environment hint:** before create, the script prints whether `OLLAMA_FLASH_ATTENTION` and `OLLAMA_KV_CACHE_TYPE` are set on the service and how to set them with `systemctl edit ollama`. It never edits systemd units.
- **Root:** the script refuses to run as root (`MODEL_INSTALL_ALLOW_ROOT=1` overrides) and uses sudo, interactively when there is a terminal, only for swap and service control.

## v1 gaps to review (as of `main` at `6324d40`)

Found by reading the v1 code and mock test, not by running it on hardware:

- **Rename:** Milestone 1 renames the existing v1 `tools/gguf-ollama.sh` to `tools/model-install.sh`. This spec uses the new name and URL. The script file is not renamed in the spec commit.
- `--delete-shards` exists in v1. It deletes the published shards after a merge, which works against the archive goal. Remove it, or keep it off by default and say plainly that it drops the archival copy.
- Idempotent skip checks file size, not the recorded checksum (see Idempotency).
- One `Modelfile` per repo folder, overwritten by the last quant archived.
- **Offline re-run:** v1 `pull` and `archive` hit the network on every run. Both call `store_ref`, which calls `resolve_files` and fetches the Hugging Face file listing even when the GGUF files are already present and would pass `SHA256SUMS`. That is not a `load` gap. `load` (`cmd_load`) reads the local folder and the Modelfile and does not fetch the listing. The requirement is the opposite of the v1 behavior: `pull` and `archive` skip the network when the local files pass `SHA256SUMS`, and `load` stays fully offline.
- **Standalone:** the raw URL for `tools/model-install.sh` is the target. On v1, the raw URL for `tools/gguf-ollama.sh` works (checked 2026-12-07) and `--help` runs from an empty directory. `--version` does not exist yet (`unknown option: --version`). The header comment shows `tools/gguf-ollama.sh` in its examples, which is fine as a comment but should also show `./model-install.sh` after the rename (and `./gguf-ollama.sh` until then).
- **Dependencies:** v1 reads the file listing with `curl` and `python3`, and downloads with `hf`. To be portable, move listing and downloads to `curl` or `wget` over plain HTTPS and drop the `python3` and `hf` requirements.
- **`--profile` and `--test`:** specified here, not implemented in v1 at `6324d40`. Presets and the metrics test stay inside the one script when they are added.

## Open questions

1. **Qwen4 on 16 GB:** does Ollama leave Qwen4's ~10.7 GiB lookup table on the SSD and map it as needed, or load it into memory? If it maps it, the UD-IQ2_XXS build may fit a 16 GB board. If not, it won't. Nobody has published this result yet. This does not block archiving.
2. **Disk use for split models:** keep both the shards and the merged file (~2x the published size, about 47 GB for Qwen4 UD-IQ2_XXS)? Proposed: yes, by default.
3. **Multiple quants per repo:** resolved in v1.7: one `Modelfile.<quant>` per quant, plus `Modelfile` for the last one written.
4. **Checksum on skip:** decided for the network gate. `pull` and `archive` skip the network only when the local files pass `SHA256SUMS`. A size-only skip is the v1 behavior, not the requirement.
5. **Other families:** which families besides Qwen4 need `RENDERER`/`PARSER` lines?
6. **Tool name:** decided. The target script is `tools/model-install.sh`. Milestone 1 renames v1 `tools/gguf-ollama.sh` to that name. Subcommands stay `pull`, `archive`, and `load`.
7. **JSON parsing without python3:** parse the HF listing with `awk`/`sed` in bash, or keep `python3` as a dependency? Proposed: bash only, since the listing is a flat array of file entries.
8. **Published script hash:** commit `tools/model-install.sh.sha256`, or list the hash in `docs/MODELS.md`? Proposed: the `.sha256` file.
