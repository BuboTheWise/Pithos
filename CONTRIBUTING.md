# Contributing to Pithos

Thank you for helping. Pithos is in **pre-alpha / planning**. Right now the most valuable contributions are **real hardware results** and **careful corrections**.

## Ways to help

1. **Hardware reports.** Built a box or tried a step? File a *Hardware report* issue, including what didn't work. Reports are how `[UNVERIFIED]` marks get cleared.
2. **Benchmarks.** Run `tools/ollama-bench.sh` (needs `curl` and `jq`; set `OLLAMA_HOST` for a remote box) and post the output with your kernel, Mesa, governor and Ollama versions.
3. **Docs.** Fix errors, add measurements, simplify steps. Keep it plain and checkable.
4. **Code.** Pick an item from [docs/BACKLOG.md](docs/BACKLOG.md). Open an issue before large changes.
5. **Printable models.** Follow [hardware/PRINTING-STANDARD.md](hardware/PRINTING-STANDARD.md). Every new printed part needs a 180 mm set. The plain-language chooser is [hardware/PRINT-GUIDE.md](hardware/PRINT-GUIDE.md).

## Ground rules

- **Upstream first.** If a fix belongs in Project N.O.M.A.D., llama.cpp, Ollama, or a BC-250 community project, send it there and link it here.
- **Keep CachyOS as the reference path.** Changes for other distros (Debian is best effort) must not alter CachyOS behavior.
- **Verify links and commands.** Every URL in the docs should load. Every `ollama pull` should resolve. Don't add guessed links.
- **No personal details.** No real names, usernames, home paths (use `/home/<user>`), machine hostnames (use `<inference-host>`) or email addresses in docs, code or commit messages.
- **Mark the unproven.** Use `[UNVERIFIED]` for anything not tested on real hardware, and `[EST]` for estimates.
- **Safety first.** Any change touching power, mains wiring or the PCIe 8-pin connector needs a clear warning and a second reviewer.
- **Licenses.** Code and docs are Apache-2.0. Don't commit model weights, firmware blobs or copyrighted content. Link to the source instead.

## Pull requests

- Keep PRs small and focused. Explain *why*, and how you tested (hardware, distro, versions).
- Shell scripts: `bash`, `set -euo pipefail`, `shellcheck`-clean, idempotent, with a `--dry-run` where they change the system.
- By contributing, you agree your work is licensed under Apache-2.0 (see [LICENSE](LICENSE)).

## Agent workflow

Do not wait to be asked after an update:

1. Commit at once. Author and committer are `BuboTheWise` with the public maintainer address already used on this repo. Never a platform-generated commit address.
2. Push the working branch at once (normal push). Force-push only when the owner has approved a rewrite.
3. Open a PR, or update the existing PR body.
4. Merge onto `main` in the same turn, unless the owner held that PR for the GitHub web UI. Merge with a local merge commit as the same identity, then push `main`. Do not merge through the GitHub merge API.

OPSEC still applies: no personal names, usernames, home paths, hostnames, or extra emails in files, messages, or PR text.

## Conduct

This project follows the [Code of Conduct](CODE_OF_CONDUCT.md).
