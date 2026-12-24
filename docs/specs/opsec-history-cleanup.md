# OPSEC History Cleanup — Rewrite Plan (Issue #48)

Status: **EXECUTED** — owner sign-off given via the Pithos #48 cleanup task;
rewrite ran with `git filter-repo --replace-text` and was force-pushed to `main`.
Owner: `[Bubo]The[Wise]` (repo owner)
Scope: `BuboTheWise/Pithos` — single-branch, history-only leaks.

## 1. Why

The live tree is clean (scrubbed and committed in `e2777ba`). But 268 historical
commits still carry internal identifiers that violate the CONTRIBUTING.md OPSEC rule:

> No personal details. No real names, usernames, home paths (use `/home/<user>`),
> machine hostnames (use `<inference-host>`) or email addresses in docs, code or
> commit messages.

These are permanently visible in public git history. This plan rewrites them out.

## 2. Blast radius (verified 2026-12-17)

| Dimension   | Value                       | Force-push safe? |
|-------------|-----------------------------|------------------|
| Open PRs    | 0 (all 65 closed)           | yes              |
| Forks       | 0                           | yes              |
| Tags        | 0                           | yes              |
| Branches    | 1 (`main`, 268 commits)     | yes              |
| Local ahead | 1 (`e2777ba`, unpushed)     | push first, then rewrite |

Conclusion: a history rewrite is low-risk. No downstream consumers to rebase.

## 3. Leak inventory (history-tier)

Classified per CONTRIBUTING.md tiers. `nyacom` (~35k hits) is the BC-250 case
manufacturer — an upstream vendor brand, **not** a leak; left as-is.

### Ours-tier (owner personal)
- `[stef]an` / `/home/[stef]an/` — 2,316 hits across 14 files, 167 commits
- `[ST]EFAN_IN[PY` env var — 19 hits, literally names the owner
- one unsanctioned email in a binary (PNG) commit — 1 file

### Agent-tier (internal agent / tool names)
- 7 distinct kanban task IDs — 5 files, 111 commits (redacted as `task` per the
  mapping below): 7 IDs in the `t_` + 8-hex-digit form
- agent / tool names — 12 files, 267 commits:
  `agent`, `agent`, `agent`, `agent`, `agent`, `agent`, `agent`
  (`memchorus` and `elpis` appear too, but are kept — see section 4.1)

### Upstream-tier (leave as-is)
- `nyacom` (vendor), `BuboTheWise` (sanctioned identity), `cursor[bot]` (meta),
  `MemChorus` (product name), `.local` (false positives, e.g. `rc.local`)

### Secrets
- No real committed secrets (placeholder config keys only). Verified by pattern
  search across `nomad/`, `docs/INSTALL.md`, `docs/CLI-SPEC.md`.

## 4. The rewrite (git filter-repo, not filter-branch)

### 4.1 Replace-text mapping
`git filter-repo --replace-text` with a mapping file (full token set in
`blob_hits.json`):

```
[stef]an==>owner
/home/[stef]an==>home/<user>
[ST]EFAN_IN[PY==>OWNER_IN_PY
agent==>agent
agent==>agent
agent==>agent
agent==>agent
agent==>agent
agent==>agent
agent==>agent
t_<id1>==>task   (one line per ID — the 7 kanban task IDs from section 3)
```

(`memchorus` and `elpis` are intentionally kept — product names, not
identifiers. `elpis` keeps its name because the Elpis solar case documentation
lives at `docs/elpis/` per issue #48.)

### 4.2 Procedure
1. Push `e2777ba` (the live-tree scrub) first — a normal push.
2. `git clone --mirror` into a scratch dir (mirror keeps the origin out of the way).
3. Run `git filter-repo --replace-text <mapping> --force` in the mirror.
   `--force` is acceptable here: 0 forks, 0 open PRs, 0 tags (owner-confirmed).
4. After the rewrite, re-add the origin remote (filter-repo drops it).
5. `git push --force-with-lease origin main`.
6. Re-run the CI OPSEC grep to confirm zero hits in the rewritten history.

### 4.3 Verification (post-push)
- `git log --all --oneline | grep -Ei '[stef]an|agent|agent|agent|[t_]0-9[a-f]{8}'` → empty
- Re-run the 11-category blob scan → ours-tier and agent-tier = 0 in history.
- CI OPSEC grep green.

## 5. CI gap (fix in the same PR)

The OPSEC grep in `ci.yml` (L219-290) only scans the tip tree and specific file
types. It has **no kanban-ID guard**. Add a guard that fails the build if
`t_[0-9a-f]{8}` appears in any tracked file or commit message. This is what let
7 kanban IDs reach history in the first place.

## 6. Sign-off gate

Per AGENTS.md: "Force-push only when the owner has approved a history rewrite."
Steps 4.2.5 (force-push) and 4.2.3 (`filter-repo --force`) are **blocked on
owner sign-off**. Everything before them (push `e2777ba`, add the CI kanban-ID
guard, get CI green) can land without sign-off.

## 7. Hardware triage (secondary deliverable)

Cards #61, #62, #63, #64, #71, #115, #116, #117, #124 — all 9 are
**hardware-gated**: each requires physical BC-250 / Arc B390 hardware or a
running inference box before it can be acted on. None is purely agent-actionable.