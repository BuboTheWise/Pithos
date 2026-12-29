# tools

- `ollama-bench.sh`: measures prompt and generation speed for Ollama models. Needs `curl` and `jq`. Point it at a box with `OLLAMA_HOST=http://<ip>:11434`. Use `--loaded` to benchmark whatever is loaded, or pass model names. Post the results in a hardware report.
- `power-harness.sh`: power + Ollama throughput/TTFT measurement harness for the [#107](../docs/POWER-TUNING.md) power-tuning work. Subcommands `state` / `idle` / `bench` / `longrun`; needs `curl` and `jq`, no sudo. Point it at a box with `OLLAMA_HOST=http://<ip>:11434`; power source via `--power wall:URL` (wattmeter) / `hwmon` (amdgpu) / `powercap` (RAPL) / `none`. Protocol and tuning matrix: [docs/POWER-TUNING.md](../docs/POWER-TUNING.md).
- `model-install.sh`: archive a Hugging Face GGUF (with `SHA256SUMS` and a `Modelfile`) and load it into Ollama. [Kryptos](https://github.com/BuboTheWise/Kryptos) is the canonical model-lifecycle tool: when base `kryptos` is on `PATH`, `pull` and `archive` delegate the download, `SHA256SUMS` and `Modelfile` steps to `kryptos install-gguf` (base install, no PyTorch/ML deps). Without `kryptos`, the script runs its built-in implementation and prints an install hint, so a standalone copy still works. `MODEL_INSTALL_ENGINE=builtin` forces the built-in path; `MODEL_INSTALL_ENGINE=kryptos` requires Kryptos. Spec: [docs/specs/model-install.md](../docs/specs/model-install.md).
- `opsis-install.sh`: optional, opt-in installer for [Opsis](https://github.com/BuboTheWise/Opsis), the local AI video production companion (WanGP / Wan 2.2 + `ffmpeg`). Never run by `pithos install`. Clones Opsis into `~/.local/share/pithos/ecosystem/Opsis`, runs its `./bootstrap.sh` (GPU autodetect, `bc250-16g` on a BC-250, `--profile` / `--gpu` overrides), and with `--with-skill` copies the Opsis Hermes skill to `~/.hermes/skills/opsis/`. Supports `--dry-run` and `--list-profiles`. See [INSTALL.md, Opsis](../docs/INSTALL.md#opsis-optional-video-companion).
- `pithos-offline-build.sh`: host-agnostic, sterile builder for a signed Pithos offline payload ([OFFLINE-USB-IMAGE-SPEC.md](../docs/specs/OFFLINE-USB-IMAGE-SPEC.md) §7.4). Runs on any Linux laptop, or on an existing air-gapped Pithos box with `--from-local <cache-dir>`. It never clones the host: it stages pinned Git bundles in a temporary directory, starting from the commits in [`offline/image.lock`](../offline/image.lock) (full 40-character SHAs only; `main`/`latest` are rejected), adds `BuboTheWise/Pithos` at its current `HEAD`, copies `pithos-offline-verify.sh` into the payload root, runs an OPSEC/sterility scan (private keys, `machine-id`, `.env`, Wi-Fi PSKs, NetworkManager connections, the build user's `/home/<user>` path, including deleted files still in bundled history), writes `manifest.json` with the SHA-256 of every payload file, and signs it as `manifest.json.sig` with `ssh-keygen -Y sign` (default) or `minisign`. Model and base-ISO slots marked `pending-pin` in the lockfile are not bundled until a SHA-256 is committed; use `--skip-models` for laptop smoke tests. No root, no `curl | sh`. Needs `git`, `python3`, `sha256sum`, and `ssh-keygen` (or `minisign`).

  Laptop smoke test (online, models skipped, disposable local community test key):

  ```bash
  git clone https://github.com/BuboTheWise/Pithos.git
  cd Pithos
  tools/pithos-offline-build.sh --dry-run --skip-models
  tools/pithos-offline-build.sh --out-dir ../pithos-offline-smoke/image --skip-models --ephemeral-test-key
  tools/pithos-offline-verify.sh --image-dir ../pithos-offline-smoke/image --pubkey ../pithos-offline-smoke/test-keys/pithos-local-community-test-key.pub
  ```

  The ephemeral key is written to `<out-dir>/../test-keys/`, outside the payload, and is labeled a local community test key. It is not an official release key. For a real community build, sign with your own key: `--sign-key ~/.ssh/pithos-signing` (an unencrypted ed25519 key) and optionally `--signer-id <handle>`. Other options: `--opsis-payload bc250|full|none`, `--base-iso <path> --base-iso-sha256 <hex>`, `--lock <path>`, `--cve-scan`, `--sign-method ssh|minisign`.

  Air-gapped self-replication on a Pithos box: put the cached repos in `<cache>/repos/<name>` (a clone) or `<cache>/repos/<name>.bundle`, and pinned model files in `<cache>/models/<id>/`, then run `tools/pithos-offline-build.sh --out-dir <dir> --from-local <cache> --sign-key <key>`. Each local repo must contain the exact commit pinned in the lockfile.

  **Wan2GP video checkpoints.** The default build is for 16 GB BC-250 hosts and includes Wan 2.2 TI2V-5B INT8 (`ti2v_2_2`), the shared `umt5-xxl` INT8 text encoder and tokenizer, and `Wan2.2_VAE.safetensors`. TI2V-5B handles both text-to-video and image-to-video. Add `--include-14b-video` for 24 GB+ hosts to include both the `i2v_2_2` and `t2v_2_2` high/low-noise pairs, together with the Wan 2.1 VAE and image-encoder files those 14B models use. Both pairs are required because Opsis falls back from `i2v_2_2` to `t2v_2_2` when a shot has no on-disk keyframe or persona portrait. The four 14B transformer files alone are about 60 GB, so keep this tier off the small default media. `s2v_2_2` lip-sync and optional LoRAs are not included in either tier.

  Each Wan2GP entry in `offline/image.lock` lists its exact paths in `required_files`. These entries remain `pending-pin` until verified hashes are committed: set `status` to `pinned`, populate `files` with every required path and its SHA-256, and set the model's `sha256`. The builder reads `<cache>/models/<id>/<file>`, falling back to `<cache>/engines/Wan2GP/ckpts/<file>`, and stages verified checkpoints once under `<payload>/engines/Wan2GP/ckpts/`. Staging uses the system temporary directory; set `TMPDIR` to a disk with enough free space for the selected models.

  Install a signed payload without network access from a trusted Pithos checkout:

  ```bash
  tools/opsis-install.sh --offline-payload <payload-dir> --pubkey <trusted-key.pub>
  ~/.local/share/pithos/ecosystem/Opsis/opsis-offline produce shots.json --backend wangp-cli --test 1
  ```

  This restores the bundled Opsis and Wan2GP commits and copies the checkpoints. It does not install Python dependencies or run the online bootstrap; the Python environment must already be available offline. The installed launcher forces `HF_HUB_OFFLINE=1` and `TRANSFORMERS_OFFLINE=1`. To run `opsis` directly, first `source <payload-dir>/offline/opsis-offline.env`. With these variables set before startup, WanGP reports a missing checkpoint as an error instead of downloading it.

- `pithos-offline-prereqs.sh`: host-tool check for any Linux laptop (`--mode build|fetch|flash|prepare|bootstrap|all`). Prints Arch / Debian / Fedora install hints. Does not assume a Pithos box.
- `pithos-usb-prepare.sh`: partition the installer stick once (`PITHOS-ISO` + ext4 `PITHOS-PAYLOAD`) and mount the payload. Refuses the host OS disk, requires `--yes` with `--device`, remounts an existing payload unless `--wipe`. `--image-file` is the CI loop-image path.
- `pithos-offline-fetch.sh`: resumable download of every pinned Melos and Opsis model **onto the stick** (`--target-usb` or a mounted `PITHOS-PAYLOAD`). `--host-cache --cache-dir` keeps the old host-disk path for CI. `--budget` prints the 128 GB USB size summary.
- `pithos-offline-pin.sh`: pin a CachyOS ISO SHA-256, a model file or directory, a local cache, or refresh repo commits to 40-character SHAs. `--target-usb` copies the ISO or GGUF onto the stick first.
- `pithos-usb-flash.sh`: write a verified CachyOS ISO onto `--device` / `--image-file`, or `--target-usb` to write the ISO already downloaded onto the stick. Always verifies the payload before and after the write. `--dry-run` writes nothing.
- `pithos usb`: curses TUI for humans; `pithos usb <step> --json` for agents. Steps: check, devices, prepare, budget, pin, fetch, build, verify, status.
- `pithos-offline-bootstrap.sh`: Step 1 / Step 2 / Step 3 air-gapped restore. Always verifies first. `--profile laptop --target <dir> --dry-run` is safe on a regular laptop. Checkpoints completed steps atomically.
- Numbered laptop guide: [docs/OFFLINE-USB-INSTALL.md](../docs/OFFLINE-USB-INSTALL.md).

- `pithos-offline-verify.sh`: standalone pre-execution verifier for a payload built by `pithos-offline-build.sh`. `pithos-offline-verify.sh --image-dir <dir> --pubkey <key.pub> [--sign-method ssh|minisign] [--json]` checks that `manifest.json` and `manifest.json.sig` exist, that the signature verifies against `--pubkey`, that every file listed in `manifest.json` exists with the recorded SHA-256 and size, and that no unlisted extra file or symlink is present. Exit `0` only if all checks pass; any failure exits `2`. There is no flag to skip signature or hash checks. A community build is verified exactly like an official one, using the builder's public key.
