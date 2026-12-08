#!/usr/bin/env bash
# model-install.sh — archive a Hugging Face GGUF and load it into Ollama.
#
# Standalone tool: https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh
#
# The archive is a plain directory of the files as published, plus SHA256SUMS
# and a Modelfile. Copy that folder to another machine (rsync, USB). The
# recipient checks hashes with sha256sum -c and runs ollama create -f Modelfile.
#
#   ./model-install.sh --help
#   ./model-install.sh pull hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M
#   ./model-install.sh archive hf.co/unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XXS
#   ./model-install.sh load ~/models/archive/unsloth/Qwen3.6-35B-A3B-GGUF
#
# Archive root: --archive, or $PITHOS_MODEL_ARCHIVE, default ~/models/archive.
# Needs curl (or wget) and python3 (v1 listing); downloads use `hf` in v1.
# Split files need llama-gguf-split.
set -euo pipefail

VERSION="1.1.0"
ARCHIVE_ROOT="${PITHOS_MODEL_ARCHIVE:-${HOME}/models/archive}"
NUM_CTX="65536"
RENDERER=""
PARSER=""
RENDERER_SET=0
PARSER_SET=0
NAME=""
PROFILE=""
TEST=0
NOTE=""
DRY_RUN=0
DELETE_SHARDS=0
CMD=""
REFS=()
FIT_BYTES=$((13 * 1024 * 1024 * 1024))

DOWNLOAD_URL="https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh"

usage() {
  cat <<'EOF'
model-install — archive a Hugging Face GGUF and load it into Ollama.

Usage:
  model-install.sh <pull|archive|load> [options] <ref-or-path>
  model-install.sh --help
  model-install.sh --version

Subcommands:
  pull <ref>      Download into the archive, merge split GGUFs, write the
                  Modelfile, then ollama create. Installing is the main job.
  archive <ref>   Download and hash only (still writes the Modelfile).
                  Never calls ollama create, never warns about fit.
  load <path>     ollama create from an existing archive folder (no network).
                  A ref works too, under the archive root.

Reference format:
  [hf.co/]<org>/<repo>:<tag>
  [hf.co/]<org>/<repo>:<exact-file>.gguf
  The hf.co/ prefix is optional; an https://huggingface.co/ URL is stripped.
  Tags match the repo file listing: an exact .gguf file, a quant subfolder
  (UD-IQ2_XXS/), a <stem>-<tag>.gguf split set, or a single loose name match.
  Split sets are selected as a whole; an ambiguous tag lists the candidates
  and never guesses.

Options:
  --name <name>       Ollama model name (default: repo plus tag, lowercased)
  --num-ctx <n>       PARAMETER num_ctx (default 65536); overrides --profile
  --profile <p>       headless | gui — pull and load only; writes that
                      profile's preset lines into the Modelfile
  --test              pull and load only; run the built-in metrics test after
                      ollama create and write results/<date>-<profile>.md
  --note <text>       Short label recorded by --test. No path, hostname, or
                      username (no / or @)
  --renderer <name>   Override the Modelfile RENDERER line
  --parser <name>     Override the Modelfile PARSER line
  --archive <dir>     Archive root. Precedence: --archive > $PITHOS_MODEL_ARCHIVE
                      > ~/models/archive
  --dry-run           Print the plan and write nothing
  -h, --help
  --version           Print the version

Dependencies:
  bash (4+), curl or wget, sha256sum — required
  python3 — v1 reads the HF file listing with it
  hf — downloads (v1); optional per spec, curl/wget target
  ollama — pull and load only (Qwen4 needs >= 0.40.21)
  llama-gguf-split — split quants only (merge shards)

Archive root:
  First of: --archive, $PITHOS_MODEL_ARCHIVE, ~/models/archive.
  Put it on any disk or USB drive.

Download (standalone, public repo main branch):
  https://raw.githubusercontent.com/BuboTheWise/Pithos/main/tools/model-install.sh
EOF
}

die() {
  printf 'model-install: %s\n' "$*" >&2
  exit 1
}

log() {
  printf 'model-install: %s\n' "$*"
}

hf_hint() {
  cat >&2 <<'EOF'
model-install: `hf` is not on PATH. Install Hugging Face Hub, then retry:
  sudo pacman -S python-huggingface-hub
or:
  pipx install huggingface_hub
The download command is `hf`.
EOF
}

split_hint() {
  cat >&2 <<'EOF'
model-install: `llama-gguf-split` is not on PATH.
Ollama needs one GGUF. Merge the shards with: llama-gguf-split --merge <first-shard> <output>
Get the binary from the official llama.cpp GitHub releases
(https://github.com/ggml-org/llama.cpp/releases). The ubuntu-vulkan-x64
tarball contains llama-gguf-split. On Arch, check the llama.cpp package
(`pacman -F llama-gguf-split`).
EOF
}

version_lt() {
  local a="$1" b="$2" first
  first=$(printf '%s\n%s\n' "$a" "$b" | sort -V | head -n 1)
  [[ "$first" == "$a" && "$a" != "$b" ]]
}

expand_path() {
  local path="$1" rest
  if [[ "$path" == "~" ]]; then
    printf '%s\n' "$HOME"
    return 0
  fi
  rest="${path#"~/"}"
  if [[ "$rest" != "$path" ]]; then
    printf '%s/%s\n' "$HOME" "$rest"
    return 0
  fi
  printf '%s\n' "$path"
}

parse_ref() {
  local ref="$1"
  ref="${ref#hf.co/}"
  ref="${ref#https://huggingface.co/}"
  ref="${ref#http://huggingface.co/}"
  ref="${ref%/}"
  [[ "$ref" == *:* ]] || die "expected <org>/<repo>:<tag>, got: $1"
  REF_REPO="${ref%%:*}"
  REF_TAG="${ref#*:}"
  [[ "$REF_REPO" == */* && "$REF_REPO" != */*/* && -n "$REF_TAG" ]] || die "expected <org>/<repo>:<tag>, got: $1"
}

default_name() {
  local repo="$1" tag="$2" base stem
  base=$(basename "$repo")
  stem="${tag%.gguf}"
  stem="${stem%.GGUF}"
  printf '%s:%s' \
    "$(printf '%s' "$base" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9._-' '-')" \
    "$(printf '%s' "$stem" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9._-' '-')"
}

repo_dir() {
  printf '%s/%s' "$ARCHIVE_ROOT" "$1"
}

is_qwen4() {
  [[ "$1" =~ [Qq][Ww][Ee][Nn]4 ]]
}

warn_qwen4() {
  local blob="$1" ver line
  is_qwen4 "$blob" || return 0
  log "Qwen4 on a BC-250 is untested."
  if ! command -v ollama >/dev/null 2>&1; then
    log "warning: Qwen4 needs Ollama >= 0.40.21. ollama is not on PATH, so the version was not checked."
    return 0
  fi
  line=$(ollama --version 2>/dev/null || true)
  ver=$(printf '%s\n' "$line" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1 || true)
  if [[ -z "$ver" ]]; then
    log "warning: could not read the Ollama version. Qwen4 needs Ollama >= 0.40.21."
    return 0
  fi
  if version_lt "$ver" "0.40.21"; then
    log "warning: Ollama ${ver} is older than 0.40.21. Qwen4 needs Ollama >= 0.40.21."
  fi
}

warn_fit() {
  local bytes="$1"
  if (( bytes > FIT_BYTES )); then
    log "warning: these weights are over about 13 GiB, so a Pithos BC-250 may not run them. The archive is kept so a larger offline machine can load them."
  fi
}

validate_profile() {
  [[ -z "$PROFILE" ]] && return 0
  case "$PROFILE" in
    headless|gui) return 0 ;;
  esac
  die "--profile must be headless or gui, got: $PROFILE"
}

validate_note() {
  [[ -n "$NOTE" ]] || return 0
  case "$NOTE" in
    */*|*@*) die "--note must be a short label with no path, hostname, or username (no / or @), got: $NOTE" ;;
  esac
  return 0
}

validate_test() {
  [[ "$TEST" -eq 0 ]] && return 0
  case "$CMD" in
    pull|load) return 0 ;;
  esac
  die "--test is only for pull and load, after a model exists, not for $CMD"
}

validate_options() {
  validate_profile
  validate_note
  validate_test
}

next_checks() {
  local blob="$1"
  cat <<'EOF'
model-install: next checks:
  ollama ps
The PROCESSOR column is the CPU/GPU split. Compute layers on the CPU are not what you want.
EOF
  if is_qwen4 "$blob"; then
    log "On Qwen4, a CPU slice that is only the n-gram/engram lookup table (about 10.7 GiB) is expected. That figure is not a Pithos measurement."
  fi
}

fetch_json() {
  local url="$1" out="$2"
  if [[ -n "${MODEL_INSTALL_FIXTURE_DIR:-}" ]]; then
    if [[ "$url" == *"/tree/"* ]]; then
      cp "$MODEL_INSTALL_FIXTURE_DIR/tree.json" "$out"
    else
      cp "$MODEL_INSTALL_FIXTURE_DIR/model.json" "$out"
    fi
    return 0
  fi
  command -v curl >/dev/null 2>&1 || die "curl is required to read the Hugging Face file list"
  curl -fsSL "$url" -o "$out" || die "could not list ${url}"
}

select_ggufs() {
  command -v python3 >/dev/null 2>&1 || die "python3 is required to read the Hugging Face file list"
  python3 - "$1" "$2" <<'PY'
import json, os, re, sys
tree_path, tag = sys.argv[1], sys.argv[2]
raw = json.load(open(tree_path, encoding="utf-8"))
if isinstance(raw, dict):
    raw = raw.get("siblings") or raw.get("files") or []
ggufs = []
for item in raw:
    if not isinstance(item, dict):
        continue
    path = item.get("path") or item.get("rfilename") or ""
    if item.get("type") not in (None, "file"):
        continue
    if not str(path).lower().endswith(".gguf"):
        continue
    size = item.get("size")
    if size is None:
        size = (item.get("lfs") or {}).get("size") or 0
    ggufs.append((str(path), int(size)))

SPLIT = re.compile(r"^(?P<pre>.*)-(?P<idx>\d{5})-of-(?P<tot>\d{5})\.gguf$", re.I)

def family_key(path):
    m = SPLIT.match(os.path.basename(path))
    if not m:
        return None
    return (os.path.dirname(path), m.group("pre"), m.group("tot"))

def expand(path):
    key = family_key(path)
    if key is None:
        return [(p, s) for p, s in ggufs if p == path]
    group = sorted((p, s) for p, s in ggufs if family_key(p) == key)
    idxs = set(int(SPLIT.match(os.path.basename(p)).group("idx")) for p, _s in group)
    total = int(key[2])
    missing = [w for w in range(1, total + 1) if w not in idxs]
    if missing:
        sys.stderr.write("incomplete split set for %s; missing from the listing:\n" % path)
        for w in missing:
            sys.stderr.write("  %s\n" % os.path.join(key[0], "%s-%05d-of-%05d.gguf" % (key[1], w, total)))
        sys.exit(3)
    return group

def emit(group):
    for p, s in group:
        sys.stdout.write("%s\t%s\n" % (p, s))

def uniq(seq):
    out = []
    for item in seq:
        if item not in out:
            out.append(item)
    return out

tag_l = tag.lower()
if tag_l.endswith(".gguf"):
    hits = []
    for p, _s in ggufs:
        base = os.path.basename(p)
        if p == tag or base == tag or p.lower() == tag_l or base.lower() == tag_l:
            hits.append(p)
    hits = uniq(hits)
    if len(hits) != 1:
        sys.stderr.write("filename match for %s was %d file(s)\n" % (tag, len(hits)))
        for h in hits:
            sys.stderr.write("  %s\n" % h)
        sys.exit(2)
    emit(expand(hits[0]))
    sys.exit(0)

folder = [(p, s) for p, s in ggufs if any(part.lower() == tag_l for part in p.split("/")[:-1])]
if folder:
    fams = {}
    for p, _s in folder:
        k = family_key(p)
        if k is not None:
            fams.setdefault(k, set()).add(int(SPLIT.match(os.path.basename(p)).group("idx")))
    bad = []
    for k, idxs in fams.items():
        total = int(k[2])
        for w in range(1, total + 1):
            if w not in idxs:
                bad.append(os.path.join(k[0], "%s-%05d-of-%05d.gguf" % (k[1], w, total)))
    if bad:
        sys.stderr.write("incomplete split set in %s; missing from the listing:\n" % folder[0][0])
        for b in bad:
            sys.stderr.write("  %s\n" % b)
        sys.exit(3)
    emit(sorted(folder))
    sys.exit(0)

def exact_name(path):
    base = os.path.basename(path)
    bl = base.lower()
    if bl == tag_l + ".gguf" or bl.endswith("-" + tag_l + ".gguf"):
        return True
    m = SPLIT.match(base)
    return bool(m and m.group("pre").lower().endswith("-" + tag_l))

seen = set()
exact = []
for p, _s in ggufs:
    if not exact_name(p):
        continue
    key = family_key(p) or ("single", p)
    if key in seen:
        continue
    seen.add(key)
    exact.append(p)
if len(exact) == 1:
    emit(expand(exact[0]))
    sys.exit(0)
if len(exact) > 1:
    sys.stderr.write("ambiguous quant %s\n" % tag)
    for p in exact:
        sys.stderr.write("  %s\n" % p)
    sys.exit(2)

seen = set()
loose = []
for p, _s in ggufs:
    if tag_l not in os.path.basename(p).lower():
        continue
    key = family_key(p) or ("single", p)
    if key in seen:
        continue
    seen.add(key)
    loose.append(p)
if len(loose) == 1:
    emit(expand(loose[0]))
    sys.exit(0)
sys.stderr.write("no GGUF matched %s\n" % tag)
for p, _s in ggufs:
    sys.stderr.write("  %s\n" % p)
sys.exit(2)
PY
}

file_size() {
  stat -c '%s' "$1"
}

sums_drop() {
  local sums="$1" rel="$2" tmp
  [[ -f "$sums" ]] || return 0
  tmp=$(mktemp)
  awk -v p="$rel" '{
    n = index($0, "  ")
    if (n == 0 || substr($0, n + 2) != p) print
  }' "$sums" >"$tmp"
  mv "$tmp" "$sums"
}

record_sum() {
  local dir="$1" rel="$2" hash sums
  sums="$dir/SHA256SUMS"
  hash=$(cd "$dir" && sha256sum -- "$rel")
  sums_drop "$sums" "$rel"
  printf '%s\n' "$hash" >>"$sums"
}

sum_ok() {
  local dir="$1" rel="$2" line
  [[ -f "$dir/SHA256SUMS" && -f "$dir/$rel" ]] || return 1
  line=$(awk -v p="$rel" '{
    n = index($0, "  ")
    if (n > 0 && substr($0, n + 2) == p) { print; exit }
  }' "$dir/SHA256SUMS")
  [[ -n "${line}" ]] || return 1
  printf '%s\n' "$line" | (cd "$dir" && sha256sum -c - >/dev/null)
}

download_one() {
  local repo="$1" rel="$2" expect="$3" dir dest
  dir=$(repo_dir "$repo")
  dest="$dir/$rel"
  if [[ -f "$dest" && "$expect" -gt 0 && "$(file_size "$dest")" -eq "$expect" ]]; then
    log "skip-download: $rel"
    if [[ "$DRY_RUN" -eq 0 ]] && ! sum_ok "$dir" "$rel"; then
      record_sum "$dir" "$rel"
    fi
    return 0
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "download: ${repo} ${rel} (${expect} bytes)"
    return 0
  fi
  mkdir -p "$(dirname "$dest")"
  if [[ -n "${MODEL_INSTALL_FIXTURE_DIR:-}" ]]; then
    : >"$dest"
    if [[ "$expect" -gt 0 ]]; then
      truncate -s "$expect" "$dest"
    fi
  else
    if ! command -v hf >/dev/null 2>&1; then
      hf_hint
      exit 1
    fi
    hf download "$repo" "$rel" --local-dir "$dir"
  fi
  if [[ "$expect" -gt 0 && "$(file_size "$dest")" -ne "$expect" ]]; then
    die "size of ${rel} is $(file_size "$dest"), expected ${expect}"
  fi
  record_sum "$dir" "$rel"
}

copy_sidecars() {
  local repo="$1" dir="$2" name
  [[ "$DRY_RUN" -eq 1 ]] && return 0
  [[ -n "${MODEL_INSTALL_FIXTURE_DIR:-}" ]] && return 0
  command -v hf >/dev/null 2>&1 || return 0
  for name in README.md LICENSE LICENSE.md; do
    if [[ -f "$dir/$name" ]]; then
      continue
    fi
    hf download "$repo" "$name" --local-dir "$dir" >/dev/null 2>&1 || true
  done
}

resolve_files() {
  local repo="$1" tag="$2" work
  work=$(mktemp -d)
  fetch_json "https://huggingface.co/api/models/${repo}/tree/main?recursive=1" "$work/tree.json"
  if ! select_ggufs "$work/tree.json" "$tag" >"$work/files.tsv"; then
    rm -rf "$work"
    die "could not match ${tag} in ${repo}"
  fi
  RESOLVED=$(cat "$work/files.tsv")
  rm -rf "$work"
}

merged_name_for() {
  # first shard basename -> combined name
  printf '%s\n' "$1" | sed -E 's/-00001-of-[0-9]{5}\.gguf$/.gguf/'
}

write_modelfile() {
  local dir="$1" rel="$2" ready="$3" name="$4" blob="$5"
  local mf r p
  mf="$dir/Modelfile"
  r="$RENDERER"
  p="$PARSER"
  if [[ "$RENDERER_SET" -eq 0 && "$PARSER_SET" -eq 0 ]] && is_qwen4 "$blob"; then
    r="qwen4"
    p="qwen4"
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if [[ "$ready" -eq 1 ]]; then
      log "modelfile: ${mf} FROM ./${rel}"
    else
      log "modelfile: ${mf} FROM commented until shards are merged"
    fi
    return 0
  fi
  {
    printf '# ollama name: %s\n' "$name"
    if [[ "$ready" -eq 0 ]]; then
      printf '# Split GGUF. Merge the shards, then uncomment FROM:\n'
      printf '#   llama-gguf-split --merge <first-shard> %s\n' "$rel"
      printf '# FROM ./%s\n' "$rel"
    else
      printf 'FROM ./%s\n' "$rel"
    fi
    printf 'PARAMETER num_ctx %s\n' "$NUM_CTX"
    if [[ -n "$r" ]]; then
      printf 'RENDERER %s\n' "$r"
    fi
    if [[ -n "$p" ]]; then
      printf 'PARSER %s\n' "$p"
    fi
  } >"$mf"
  log "modelfile: $mf"
}

do_merge() {
  # sets MERGED_REL (path relative to repo dir) and MERGE_READY=1 when the file exists
  local dir="$1"
  local -a paths=("$@")
  unset 'paths[0]'
  local count=0 p first base out_rel out
  for p in "${paths[@]}"; do
    count=$((count + 1))
  done
  first=""
  for p in "${paths[@]}"; do
    if [[ "$(basename "$p")" =~ -00001-of-[0-9]{5}\.gguf$ ]]; then
      first="$p"
    fi
  done
  if [[ -z "$first" && "$count" -eq 1 ]]; then
    MERGED_REL="${paths[1]}"
    MERGE_READY=1
    log "runnable: ${dir}/${MERGED_REL}"
    return 0
  fi
  [[ -n "$first" ]] || die "split set has no -00001-of- shard"
  base=$(basename "$first")
  out_rel="$(dirname "$first")/$(merged_name_for "$base")"
  out_rel="${out_rel#./}"
  MERGED_REL="$out_rel"
  out="$dir/$out_rel"
  if [[ -f "$out" ]] && sum_ok "$dir" "$out_rel"; then
    log "skip-merge: $out_rel"
    MERGE_READY=1
    return 0
  fi
  if [[ -f "$out" && "$(file_size "$out")" -gt 0 ]]; then
    log "skip-merge: $out_rel"
    if [[ "$DRY_RUN" -eq 0 ]]; then
      record_sum "$dir" "$out_rel"
    fi
    MERGE_READY=1
    return 0
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    if command -v llama-gguf-split >/dev/null 2>&1; then
      log "merge: $out_rel"
      MERGE_READY=1
    else
      log "merge: skipped, llama-gguf-split is not on PATH"
      MERGE_READY=0
    fi
    return 0
  fi
  if ! command -v llama-gguf-split >/dev/null 2>&1; then
    MERGE_READY=0
    return 0
  fi
  mkdir -p "$(dirname "$out")"
  log "merge: $out_rel"
  llama-gguf-split --merge "$dir/$first" "$out"
  [[ -s "$out" ]] || die "llama-gguf-split did not write $out"
  record_sum "$dir" "$out_rel"
  MERGE_READY=1
  if [[ "$DELETE_SHARDS" -eq 1 ]]; then
    log "warning: deleting published shards. The folder will no longer match the upstream files."
    for p in "${paths[@]}"; do
      rm -f "$dir/$p"
      sums_drop "$dir/SHA256SUMS" "$p"
    done
  fi
}

store_ref() {
  # download + checksum + sidecar + merge attempt + Modelfile
  # sets MODEL_NAME, MODEL_DIR, MERGE_READY, MERGED_REL, TOTAL_BYTES
  local ref="$1" repo tag dir path size total files
  parse_ref "$ref"
  repo="$REF_REPO"
  tag="$REF_TAG"
  if [[ -n "$NAME" ]]; then
    MODEL_NAME="$NAME"
  else
    MODEL_NAME=$(default_name "$repo" "$tag")
  fi
  dir=$(repo_dir "$repo")
  MODEL_DIR="$dir"
  resolve_files "$repo" "$tag"
  files="$RESOLVED"
  total=0
  while IFS=$'\t' read -r path size; do
    [[ -n "$path" ]] || continue
    log "resolve: ${path} ${size}"
    total=$((total + size))
    download_one "$repo" "$path" "$size"
  done <<<"$files"
  TOTAL_BYTES="$total"
  if [[ "$DRY_RUN" -eq 0 ]]; then
    mkdir -p "$dir"
    copy_sidecars "$repo" "$dir"
  else
    log "archive-dir: $dir"
  fi
  local -a paths=()
  while IFS=$'\t' read -r path size; do
    [[ -n "$path" ]] || continue
    paths+=("$path")
  done <<<"$files"
  # shellcheck disable=SC2068
  do_merge "$dir" ${paths[@]+"${paths[@]}"}
  write_modelfile "$dir" "$MERGED_REL" "$MERGE_READY" "$MODEL_NAME" "${repo}:${tag}"
}

create_model() {
  local name="$1" dir="$2" blob="$3"
  if [[ "$MERGE_READY" -ne 1 ]]; then
    split_hint
    die "archived the shards and wrote a Modelfile comment. Merge them, then: ollama create ${name} -f Modelfile"
  fi
  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "ollama-create: ${name}"
    log "ollama-run: ollama run ${name}"
    return 0
  fi
  if ! command -v ollama >/dev/null 2>&1; then
    die "ollama is not on PATH. The archive is at ${dir}. From that folder: ollama create ${name} -f Modelfile"
  fi
  log "ollama-create: ${name}"
  (cd "$dir" && ollama create "$name" -f Modelfile)
  log "ollama-run: ollama run ${name}"
  next_checks "$blob"
}

cmd_archive() {
  local ref
  [[ ${#REFS[@]} -eq 1 ]] || die "archive takes one ref"
  validate_test
  ref="${REFS[0]}"
  store_ref "$ref"
  log "archived: ${MODEL_DIR}"
  log "share the folder as-is. A recipient runs: sha256sum -c SHA256SUMS"
  if [[ "$MERGE_READY" -eq 1 ]]; then
    log "from that folder: ollama create ${MODEL_NAME} -f Modelfile"
  else
    split_hint
    log "Modelfile notes the merge. After merging, ollama create ${MODEL_NAME} -f Modelfile"
  fi
}

cmd_pull() {
  local ref
  [[ ${#REFS[@]} -eq 1 ]] || die "pull takes one ref"
  [[ -z "$NAME" || ${#REFS[@]} -eq 1 ]] || die "--name applies to one ref"
  ref="${REFS[0]}"
  warn_qwen4 "$ref"
  store_ref "$ref"
  warn_fit "$TOTAL_BYTES"
  create_model "$MODEL_NAME" "$MODEL_DIR" "$ref"
}

cmd_load() {
  local target dir name blob line
  [[ ${#REFS[@]} -eq 1 ]] || die "load takes one archive directory or ref"
  target="${REFS[0]}"
  if [[ -d "$target" ]]; then
    dir=$(cd "$target" && pwd)
  else
    parse_ref "$target"
    dir=$(repo_dir "$REF_REPO")
    [[ -d "$dir" ]] || die "no archive at ${dir}"
  fi
  [[ -f "$dir/Modelfile" ]] || die "no Modelfile in ${dir}"
  if [[ -n "$NAME" ]]; then
    name="$NAME"
  else
    line=$(awk -F': ' '$1 == "# ollama name" { print $2; exit }' "$dir/Modelfile")
    # The comment is "# ollama name: foo". awk -F': ' splits off the value.
    name=$(sed -n 's/^# ollama name: //p' "$dir/Modelfile" | head -n 1)
  fi
  [[ -n "$name" ]] || die "pass --name (the Modelfile has no ollama name comment)"
  blob=$(cat "$dir/Modelfile")
  warn_qwen4 "$blob"
  if grep -q '^# FROM \./' "$dir/Modelfile"; then
    local first rel
    first=$(find "$dir" -name '*-00001-of-*.gguf' -printf '%P\n' | head -n 1)
    [[ -n "$first" ]] || die "Modelfile is waiting on a merge, and no -00001-of- shard is in ${dir}"
    rel="$(dirname "$first")/$(merged_name_for "$(basename "$first")")"
    rel="${rel#./}"
    if [[ ! -s "$dir/$rel" ]]; then
      if [[ "$DRY_RUN" -eq 1 ]]; then
        log "merge: $rel"
      elif command -v llama-gguf-split >/dev/null 2>&1; then
        llama-gguf-split --merge "$dir/$first" "$dir/$rel"
        record_sum "$dir" "$rel"
      else
        split_hint
        die "cannot load until the shards are merged"
      fi
    fi
    MERGE_READY=1
    write_modelfile "$dir" "$rel" 1 "$name" "$blob"
  fi
  if [[ -f "$dir/Modelfile" ]]; then
    rel=$(sed -n 's/^FROM \.\///p' "$dir/Modelfile" | head -n 1)
    if [[ -n "$rel" && -f "$dir/$rel" ]]; then
      warn_fit "$(file_size "$dir/$rel")"
    fi
  fi
  MERGE_READY=1
  create_model "$name" "$dir" "$blob"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --version) printf 'model-install %s\n' "$VERSION"; exit 0 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --profile)
      [[ $# -ge 2 ]] || die "--profile needs a value (headless | gui)"
      PROFILE="$2"; shift 2 ;;
    --test) TEST=1; shift ;;
    --note)
      [[ $# -ge 2 ]] || die "--note needs a value"
      NOTE="$2"; shift 2 ;;
    --delete-shards) DELETE_SHARDS=1; shift ;;
    --name)
      [[ $# -ge 2 ]] || die "--name needs a value"
      NAME="$2"; shift 2 ;;
    --num-ctx)
      [[ $# -ge 2 ]] || die "--num-ctx needs a value"
      NUM_CTX="$2"; shift 2 ;;
    --renderer)
      [[ $# -ge 2 ]] || die "--renderer needs a value"
      RENDERER="$2"; RENDERER_SET=1; shift 2 ;;
    --parser)
      [[ $# -ge 2 ]] || die "--parser needs a value"
      PARSER="$2"; PARSER_SET=1; shift 2 ;;
    --archive)
      [[ $# -ge 2 ]] || die "--archive needs a directory"
      ARCHIVE_ROOT=$(expand_path "$2"); shift 2 ;;
    pull|archive|load)
      [[ -z "$CMD" ]] || die "unexpected extra command: $1"
      CMD="$1"; shift ;;
    --) shift; REFS+=("$@"); break ;;
    -*) die "unknown option: $1" ;;
    *) REFS+=("$1"); shift ;;
  esac
done

[[ -n "$CMD" ]] || { usage; exit 1; }
[[ ${#REFS[@]} -gt 0 ]] || die "${CMD} needs a ref or path"
validate_options
ARCHIVE_ROOT=$(expand_path "$ARCHIVE_ROOT")

case "$CMD" in
  archive) cmd_archive ;;
  pull) cmd_pull ;;
  load) cmd_load ;;
esac
