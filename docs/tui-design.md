# Pithos installer TUI — design

> **Status:** Design (spec gate). This document is the deliverable of the TUI design
> card; implementation is a separate card. It binds **REQ-TUI TUI-1..TUI-5**
> ([INSTALLER-REQUIREMENTS.md](INSTALLER-REQUIREMENTS.md)) and
> [CLI-SPEC.md](CLI-SPEC.md) §8.
>
> **Contract:** [Mitos](https://github.com/BuboTheWise/Mitos) — the TUI subclasses
> `MitosApp` and renders with **Textual** (Mitos ships Textual as its optional UI
> extra; its baseline renderer is stdlib curses, available via `--plain`).
>
> **Prior TUI work this follows:** Melos (Textual dashboard over a detached
> engine), Opsis (guided TUI over a doctor/continuity engine), and Pithos's own
> `pithos usb` curses TUI (in-repo precedent for numbered steps, status marks,
> and the human/agent dual interface).

## 1. What this document is

A binding design for the installer TUI: screen layout, widget model, how the TUI
drives the **existing B-phase engine** (`bin/pithos`, `lib/pithos_lib.py`,
`bin/pithos_*_checks.py`) without duplicating any of its logic, state and
convergence display, and error surfacing. Everything in it is testable: each
requirement traces to a section (§14), and the acceptance criteria are the
TUI-1..TUI-5 ACs verbatim.

## 2. Architecture: a presentation layer over the B-phase engine

**Principle (TUI-1).** The TUI contains **no installer logic**. Every action it
performs is a one-to-one call into `bin/pithos` (or, for single checks, into the
`pithos_h1_checks` module the CLI itself uses). There is no second token editor,
no second `params.env` parser, no second convergence loop. The engine —
`bin/pithos` + `lib/*` + `bin/pithos_*_checks.py` — is the single source of
truth for convergence, locks, OPSEC, and exit codes.

**Process model.** Two processes, one pipe:

```
┌────────────────────────┐        stdout line stream        ┌─────────────────────────┐
│  pithos tui            │  ─────────────────────────────►  │  bin/pithos <cmd>       │
│  Textual App (<50 MB,  │  (grammar §3.1) + exit code +    │  the B-phase engine:    │
│  no GPU context, no    │  `--json` where available        │  install/check/update/  │
│  writes except UI      │  ◄─────────────────────────────  │  toggle/status/next     │
│  state)                │        stdin (keys)              │  (lock, OPSEC, exit 0/2/│
└────────────────────────┘                                  │  3/4/10/20-29)          │
                                                            └─────────────────────────┘
```

- The TUI **spawns** engine invocations as subprocesses (the same binary the CLI
  runs), parses the stable line grammar, and renders state. It never imports the
  phase logic for execution; the one in-process import allowed is
  `pithos_h1_checks` **for check IDs and dispatch** (the table the CLI itself
  drives), so the TUI's "run one check" action hits the exact same code path as
  `pithos check`.
- The engine owns: the lock file (exit 4), `--dry-run` (exit 10), OPSEC (no
  prompts, no secrets in the log), retries, and all exit codes. Inherited
  unchanged.
- Dependency direction is one-way: TUI → engine. The engine has no knowledge of
  the TUI's existence (`pithos tui --plain` works on a box that has no Textual
  installed — see §11).

**Single self-contained repo.** All Pithos TUI code lives in this repo under a
small `tui/` package plus a `bin/pithos_tui` entry script:

| File | Responsibility |
|---|---|
| `bin/pithos_tui` | Entry: `pithos tui [--plain] [--check]`; chooses renderer (Textual if the `mitos[textual]` extra is importable, else the stdlib renderer). |
| `tui/app.py` | `PithosTuiApp` — `MitosApp` subclass + Textual `App` (the Melos `MelosApp(MelosGuide, App[None])` pattern). |
| `tui/adapter.py` | `PithosAdapter` (step model §4) + snapshot loading via `pithos status --json` / `pithos check --json`. |
| `tui/next_action.py` | `NextActionEngine` — decision table: snapshot → exactly one next action + the equivalent `pithos …` command. |
| `tui/remedies.py` | `RemedyRegistry` — failure cause → remedy text (§8). |
| `tui/logparse.py` | `PithosLogParser` — line grammar (§3.1) → step state + log lines. |
| `tui/engine_bridge.py` | Subprocess runner: spawn, line-buffered stream, detach/reattach, exit-code capture. |
| `tui/theme.py` | 80x24-safe Textual CSS (no truecolor, no gradients, word-status). |

**Mitos is a dependency, pinned** (per the Mitos ADOPTION contract: pin the tag;
the box gets a vendored wheel, stdlib-core fallback). Textual is pulled in only
via the optional extra; nothing in the TUI imports Textual unconditionally so
`--plain` always works.

## 3. Engine call surface (TUI-1, TUI-2, TUI-4)

Every TUI action maps to an engine call the CLI already performs — this is the
TUI-1 acceptance test: *with the engine stubbed, the TUI's actions produce the
identical phase/check calls and exit codes as the CLI.*

| TUI action | Engine invocation | Notes |
|---|---|---|
| Run install (selected phases + options) | `pithos install --phases <list> <option-flags>` | §3.2; options are flags, not TUI state (§9) |
| Re-run a single check | `pithos check <check-id> --json` | the 24 check IDs of `bin/pithos_h1_checks.py` (CHECKS; implements CLI-SPEC §3); the same `DISPATCH` code path `run_check` uses |
| Full convergence poll | `pithos check --json` | 24 rows; idle polling ≤ 1 Hz |
| Toggle install option | (flag on the next install; no separate engine call) | §9 mapping table |
| Desktop/headless mode | `pithos toggle <headless\|desktop> [--dry-run]` | existing subcommand |
| Re-converge after update | `pithos update [--dry-run]` | existing subcommand |
| Status / snapshot | `pithos status --json` | existing subcommand |
| Agent parity (one next action) | `pithos next --json` | new, §3.3 — Mitos "same path as the agent" rule |
| Stop a running job | signal the engine subprocess | TUI-level only; engine keeps its lock semantics |
| Detach | leave the engine running; record the job ref | same detach pattern as `pithos usb` |

### 3.1 Streaming line grammar — the TUI's only knowledge of phase internals

The TUI is a parser of the engine's existing stdout (no new format is invented;
this grammar is what `bin/pithos` already emits, quoted from the implementation):

- Phase banner: `[INSTALL] Phase N: <label>...`
- Step lines: `[pN] OK: …` / `CHANGE: …` / `SKIP: …` / `FAIL: …` (and the
  `StepEngine` form `[OK] step: message` / `[CHANGE]` / `[REBOOT]` / `[FAIL]`
  from `pithos_lib.collect_logs`)
- Summary: `[INSTALL] Summary:` followed by per-phase `[PASS]` / `[CHANGED]` /
  `[SKIP]` / `[FAIL]` lines
- `REBOOT` markers and the final exit code

Exit codes (shared by `install` / `update` / `uninstall`, CLI-SPEC §2):

| Code | Meaning | TUI next action |
|---|---|---|
| 0 | Converged | "Converged" banner; suggest `pithos check` |
| 2 | Preflight failed | Show preflight failures + details |
| 3 | Reboot required | Reboot banner + "re-run after reboot" |
| 4 | Locked (another installer) | "Another installer is running" + wait/stop |
| 10 | Dry-run would change | "Dry run: N changes" + run-for-real button |
| 20+N | Phase N failed (N = 1..9) | Failure groups for that phase (§8) |
| 1 | Usage error | Raw line + corrected command |

Checks arrive as the H1 JSON report (one row per ID: status word, message,
evidence). The TUI renders rows; it never re-evaluates them.

### 3.2 Design decision — `pithos install --phases <list>` (TUI-2)

Selective phase runs need a CLI surface the TUI can point at. Decision: add
`--phases` to `pithos install` — a comma list of phase names from the §2.2
taxonomy, run in canonical order, unselected phases reported as `SKIP`:

```
pithos install --phases preflight,packages,system,governor-acpi,ollama,models,nomad,firewall,hermes
```

- Selected phases run exactly as in a full install (same module entry points:
  `b1.run_all_checks`, `b7/b3/b4/b5/b6`, `c1/c2`, the ollama-service steps, the
  model pulls, `e3..e6`, `f2`, `g1`); unselected ones print `SKIP: phase
  <name> not selected`.
- Dependency guards are unchanged and owned by the engine (e.g. `models` with
  `ollama` not selected → `SKIP` with reason "ollama phase not selected"; the
  engine, not the TUI, decides that).
- AC parity (TUI-2): selecting {system, ollama} in the TUI runs exactly those
  phases and reports the rest as skipped, **identical to the matching CLI
  invocation** — the TUI is the flag builder, nothing more.

### 3.3 Design decision — `pithos check <check-id>` (TUI-4) and `pithos next --json`

- `pithos check <check-id>` — run a single check (CLI-SPEC §3.1 already names
  this form). Implemented in `pithos_h1_checks` by running
  `DISPATCH[check_id](args)` — the same function `run_check` calls — and
  emitting the one-row JSON report. Unknown ID → exit 1 with the valid list.
- `pithos next --json` — exactly one next action in a stable schema
  (`{action, phase, check, command, why, eta}`), produced by the same
  `NextActionEngine` the TUI uses, so a Hermes agent and the TUI agree on "the
  one next step". The TUI calls this command; the engine stays the authority.

## 4. Step model (the 10-step plan the TUI renders)

The TUI's numbered steps are the engine's phases — **the same plan, relabeled
for humans**, with each check of CLI-SPEC §3 pinned to the step it verifies:

| # | Step | Engine phase (CLI-SPEC §2.2) | Checks that close it (CLI-SPEC §3) |
|---|---|---|---|
| 1 | Preflight | Phase 0 (`b1`) | `os`, `gpu` |
| 2 | Packages | Phase 1a (`pacman`) | — (summary `PASS`) |
| 3 | System tunables | Phase 1b (`b7` aur, `b3` gtt/cmdline/bootloader, `b4` ttm, `b5` swap, `b6` groups) | `cmdline`, `bootloader`, `gtt`, `uma`, `swap`, `groups`, `aur` |
| 4 | Governor + ACPI | Phase 2 (`c1`, `c2`) | `governor`, `cpu-power`, `gpu-thermal` |
| 5 | Ollama service | Phase 3 | `ollama-service`, `ollama-vulkan`, `ollama-gpu` |
| 6 | Models | Phase 4 | `models` |
| 7 | N.O.M.A.D. | Phase 5 (`e3..e6`) | `nomad`, `nomad-ollama`, `nomad-updates`, `mem-budget`, `data-drive` |
| 8 | Firewall | Phase 6 (`f2`) | `firewall` |
| 9 | Hermes | Phase 7 (`g1`) | `hermes` |
| 10 | Converge | Phase 8 (summary + reboot gate) | `reboot` |

Rules (Mitos contract, inherited): exactly **one** active step; the TUI opens
on the **first step that still has work** (first step with a `FAIL`/`WARN`
check, not step 1); a step marked "running" with no engine output for 60 s is
flagged **stale** with a suggested action, not left silently spinning; steps
never run out of order — the engine enforces canonical order, the TUI only
selects subsets (§3.2).

## 5. Screen layout

Baseline **80×24**, word-status only (never color alone), no truecolor, refresh
≤ 1 Hz, TUI process under 50 MB RSS with no GPU context. At ≥ 100 columns the
body splits horizontally (the Melos `on_resize` pattern); below that it stacks
vertically.

```
┌─ Pithos installer — status: RUNNING step 5/9 ────────────────────────────────┐
│ ▶ NEXT: Pull missing model qwen3.5:9b — 1 left, ~4 min — press Enter          │
├────────────────────────────────────┬─────────────────────────────────────────┤
│ STEPS                              │ CHECKS  18 pass · 3 fail · 2 skip · 1 warn│
│  1  done     Preflight             │  gpu             PASS  amdgpu + Vulkan ok│
│  2  done     Packages              │  cmdline         PASS  3/3 tokens        │
│  3  done     System tunables       │  gtt             PASS  15466 MiB (±1%)   │
│  4  done     Governor + ACPI       │  uma             FAIL  set BIOS UMA 512M │
│  5  active   Ollama service  ●     │  ollama-service  PASS  unit enabled      │
│  6  pending  Models                │  models          FAIL  qwen3.5:9b missing│
│  7  pending  N.O.M.A.D.            │  ...                             ...     │
│  8  pending  Firewall              │                                    │
│  9  pending  Hermes                │                                    │
│  10 pending  Converge              │                                    │
├────────────────────────────────────┴─────────────────────────────────────────┤
│ OPTIONS  [off] AUR (opt-in)   [off] serve-lan   [off] no-governor   [off] no-acpi │
├──────────────────────────────────────────────────────────────────────────────┤
│ LOG  (press l for raw)   [p5] CHANGE: drop-in rewritten; reloaded once        │
├──────────────────────────────────────────────────────────────────────────────┤
│ Enter=run  s=start step  r=re-run  1-9=step  c=check  t=options  l=log  q=detach  ?=help │
└──────────────────────────────────────────────────────────────────────────────┘
```

Panels:

1. **Header** — title + status word (`IDLE` / `RUNNING step N/9` / `CONVERGED` /
   `REBOOT NEEDED` / `LOCKED` / `STALE`).
2. **Next-action banner** — the Mitos contract's "one next action, always
   visible": what, how many, rough ETA, why, and `Enter` to run it. Exactly one.
3. **Step rail** — the 10 steps of §4 with status marks (`done` / `active` /
   `pending` / `skipped` / `failed`); the active one highlighted; `1-9` jumps.
4. **Check table** — the 24 rows of CLI-SPEC §3: ID, status word
   (`PASS`/`FAIL`/`WARN`/`SKIP`), one-line why. Cursor on a row; `r` re-runs
   **that one check** (§3.3); changed rows since the last render get a `*`
   marker (diff, not a repaint storm).
5. **Options strip** — the live toggles of §9 with state words `[on]`/`[off]`;
   AUR shown as **opt-in, off by default**.
6. **Log pane** — human summary by default; `l` toggles the raw engine stream
   (the §3.1 lines verbatim).
7. **Footer** — context keys only, labeled in words. A key that is not valid
   right now is not shown.

Modals (opened over the main screen, dismissed with `Esc`): confirm (y/n),
failure groups (§8), step detail (evidence for a row), help.

## 6. Widget model (Textual)

Follows the Melos conventions exactly: `ui-*` widget IDs, `BINDINGS` on the
app, `ModalScreen` subclasses for dialogs, one `set_interval` ticker, `on_resize`
layout switch, `priority=True` on detach bindings.

```
PithosTuiApp(MitosApp, App[None])          # tui/app.py — MelosApp pattern
├─ Static     #ui-header                   header: title + status word
├─ Static     #ui-next                     next-action banner (one)
├─ Static     #ui-alert                    stale / attention banner (hidden when none)
├─ Horizontal #ui-body                     (vertical when < 100 cols)
│  ├─ Vertical #ui-left
│  │  ├─ Static    #ui-steps              step rail (10 rows, one active)
│  │  └─ Static    #ui-options            options strip (state words)
│  └─ DataTable  #ui-checks               24 rows: Check | Status | Why
│                        cursor_type="row"
├─ RichLog    #ui-log                      markup off; human ⇄ raw on `l`
└─ Footer     (context keys)

ModalScreen  ConfirmModal      (y / n) — long or destructive actions, AUR enable
ModalScreen  FailureScreen     failures grouped by cause + remedy (§8)
ModalScreen  StepDetailModal   evidence + exact engine command for a row
ModalScreen  HelpModal         keymap + what the TUI does / does not do
```

Key bindings:

| Key | Action | Engine call |
|---|---|---|
| `Enter` | Run the one next action | per banner (§3) |
| `s` | Start/resume the active step | `pithos install --phases <rest>` |
| `r` | Re-run the highlighted check / active step | `pithos check <id>` / phase |
| `1`–`9`, `0` | Jump to a step | selection only (no engine call) |
| `c` | Full 24-check pass | `pithos check --json` |
| `t` | Toggle an option (cycle strip) | flag for the next install |
| `x` | Stop the running job (asks y/n) | SIGTERM to engine subprocess |
| `q` / `Ctrl+C` | Detach — the job keeps running | job ref to disk |
| `l` | Toggle raw log | — |
| `?` | Help | — |
| `y` / `n` | In modals | — |

Widget → contract responsibility (every Mitos rule lands on a concrete widget):

| Mitos rule (contract) | Enforced by |
|---|---|
| Numbered steps, one active | `#ui-steps` + `PithosAdapter` (exactly-one invariant) |
| One next action, always visible | `#ui-next` + `NextActionEngine` |
| `s` re-runs the **current** step only | `action_start_step` → `#ui-steps` cursor |
| Stale detection | `#ui-alert` + ticker (60 s silence) |
| Failures grouped by cause + remedy | `FailureScreen` + `RemedyRegistry` |
| Raw log on demand, summary default | `#ui-log` + `l` |
| Context keys in the footer | `Footer` + per-state binding set |
| `q` detaches (job survives), `x` stops | `action_quit_detach` / `action_stop_job` |
| 80x24, no truecolor, word-status | `theme.py` + `on_resize` |
| Agent parity | `pithos next --json` (§3.3) |

## 7. State and convergence display (TUI-1, TUI-5)

**Snapshot** — the only TUI-owned state, rebuilt from the engine on every tick:

```
snapshot = {
  steps:   [ {id, label, state: done|active|pending|skipped|failed, note} x10 ],
  checks:  [ {id, status: PASS|FAIL|WARN|SKIP, message} x24 ],   # from `pithos check --json`
  options: {aur: off, serve_lan: off, no_governor: off, no_acpi_fix: off, ...},
  lock:    free|held,
  last:    {exit_code, phase, reboot_pending, changed},          # from the run
  stale:   bool,
}
```

**Two update modes**, one 1 Hz ticker (no polling storms):

1. **Idle** — `pithos status --json` + `pithos check --json`. The check table
   and step states are *engine output*, never re-derived.
2. **Active run** — the engine subprocess streams the §3.1 grammar; each line
   updates the step state, the log pane, and (on `REBOOT`/summary lines) the
   next-action banner. On process exit, the exit code resolves the banner
   (§3.1 table).

**Rendering rules.** Exactly one active step. Rows that changed since the last
render get a `*` (diff highlight). **Converged** banner when the engine reports
exit 0 and all 24 checks are `PASS`. **Reboot** flow (TUI-5): exit 3 → banner
"Reboot needed — `<reason>`" with actions *Reboot now* (`pithos install
--reboot` form, engine-owned) and *I rebooted — re-run* (`pithos update`),
which on success shows exit 0. No re-implementation of the convergence loop:
the loop is `install` → exit 3 → `update` → exit 0, and the TUI is only the
arrow between the boxes.

**Stale** — active step, no engine output for 60 s: `STALE` status word +
suggested action (wait, `x` to stop, or `l` to see the last line). Never a
silent spinner.

## 8. Error surfacing (TUI-1, TUI-5)

**Exit code → status word → action** (the §3.1 table is the single mapping; the
TUI adds nothing to it). Rules inherited from the engine: the lock (exit 4) is
the engine's, OPSEC (no prompts, no secrets in the log) is the engine's, and
dry-run (exit 10) is reported as a *would-change* banner with a run-for-real
button — the TUI never silently escalates a dry run into a real one.

**Failures are grouped by cause, never dumped raw** (Mitos rule): a failing
phase surfaces as one or more cause groups, each with a remedy. The `RemedyRegistry`
starts from the engine's own failure messages (each `FAIL` line carries the
reason — the TUI groups, it does not diagnose):

| Cause (as the engine reports it) | Remedy shown |
|---|---|
| Locked — another installer running (exit 4) | Wait for it, or stop it (`x`) and retry. Never both locks at once. |
| Reboot required (exit 3) | Reboot, then *I rebooted — re-run* (engine decides what re-runs). |
| Preflight failed (exit 2) | Show the failing `b1` checks; `pithos check --details` for evidence. |
| Ollama service down (phase 5) | Step 5 failed — re-run step 5 (`r`); check the unit with `pithos check ollama-service`. |
| Model pull failed (phase 6) | Engine already retried 3× with backoff — re-run (`r`), or import from the USB payload (offline). |
| Governor / ACPI off (phase 4) | Re-run step 4; if the box is not a reference box, toggle `no-governor` / `no-acpi-fix` (`t`). |
| AUR enabled but offline / repo missing | AUR is opt-in — `t` to switch it off, or fix the network, then re-run step 3. |
| Hermes phase failed (phase 9) | Best-effort step — see its log lines (`l`); it does not block the converged banner. |
| Anything unknown | `l` for the raw engine lines + `pithos check <id>` for the specific check. |

Two hard rules: **color never carries information alone** (words, always), and
**secrets never appear** (the engine already keeps them out of its log; the TUI
renders that log verbatim and adds nothing).

## 9. Options panel (TUI-3)

Toggles are **stateless in the TUI**: flipping one only changes the flags of
the next engine invocation. There is no TUI-owned option store — the mapping
table *is* the state.

| Option | Default | Engine flag | Notes |
|---|---|---|---|
| AUR | **off** (opt-in) | `--enable-aur` / `PITHOS_AUR=yes` | Community repo — enabling shows the confirm modal (it adds a non-stock source). Toggling AUR on then installing ≡ `pithos install --enable-aur`; off (default) → the AUR phase `SKIP`s, matching a stock install (TUI-3 AC). |
| Serve Ollama on LAN | off | `--serve-lan` | Firewall phase follows. |
| No governor | off | `--no-governor` | Non-reference-box escape hatch. |
| No ACPI fix | off | `--no-acpi-fix` | Same. |
| No models | off | `--no-model` | Phase 6 `SKIP`s. |
| No N.O.M.A.D. | off | `--no-nomad` | Phase 7 `SKIP`s. |
| N.O.M.A.D. hold | off | `--nomad-hold` | NUP hold honored by the engine. |
| Model tags | engine default | `--model` / `--server-model` | Input row, not a toggle. |
| Data dir / content disk | — | `--data-dir` / `--content-disk` | Input rows. |
| Desktop / headless mode | — | `pithos toggle <mode>` | Existing subcommand, called directly. |

Every option row in the TUI displays its **current state word** and, on hover
in the step-detail modal, the exact flag it will build — so the operator can
see the engine command before running it.

## 10. Keymap and help text

The bindings of §6 plus `y`/`n` in modals. The help screen states, verbatim:

> The TUI adds no installer logic — every action is one `bin/pithos` call.
> The B-phase engine (install phases, the 24 checks, locks, exit codes) is the
> single source of truth; the TUI renders it. Run `pithos tui --plain` for the
> stdlib renderer (no extra dependencies), `pithos next --json` for agents, and
> `pithos check --details` for check evidence. AUR is opt-in and off by default.

## 11. CLI surface this design adds

Four entries, none changing engine semantics:

1. `pithos tui [--plain]` — the TUI entry. Default renderer is Textual when the
   `mitos[textual]` extra is importable; `--plain` forces the stdlib renderer,
   so the TUI is usable on a box with no extra packages installed.
2. `pithos install --phases <list>` — selective runs (TUI-2, §3.2).
3. `pithos check <check-id>` — single-check re-run (TUI-4, §3.3; CLI-SPEC §3.1
   already names this form).
4. `pithos next --json` — one next action, stable schema (agent parity, §3.3).

Everything else the TUI uses (`install`, `check --json`, `update`, `toggle`,
`status --json`, the exit codes, the lock, `--dry-run`) already exists.

## 12. Testing and conformance

- **Contract conformance** — `mitos.testing.check_app` runs in CI against the
  Pithos app (the Mitos ADOPTION gate: conformance on every TUI merge).
- **TUI-1 AC (stubbed engine)** — a stub `bin/pithos` that emits the §3.1
  grammar and fixed exit codes; assert the TUI actions produce the identical
  argv and observe the identical exit codes; assert no second `params.env`
  parser or token editor exists in `tui/`.
- **TUI-2 AC** — TUI selection {system, ollama} ≡ CLI `--phases system,ollama`
  (same calls, same skips).
- **TUI-3 AC** — AUR on ≡ `--enable-aur`; AUR off (default) → `SKIP`, stock
  behavior.
- **TUI-4 AC** — one check from the TUI ≡ `pithos check <id>` (same result,
  same exit code).
- **TUI-5 AC** — fresh box: the TUI shows the `REBOOT` next-action after
  phase 1 (System), and the final exit 0 after the post-reboot re-run, with no
  re-implementation of the convergence loop (`tui/` contains no loop logic).
- **Layout** — 80×24 and 136×40 smoke renders; no truecolor; TUI RSS < 50 MB;
  no GPU context in the TUI process.
- **Detach/reattach** — `q` leaves the engine running; reattach resumes the
  same step states (job ref on disk, as `pithos usb` does).
- **OPSEC** — committed docs and code carry no hostnames, agent names, or
  secrets (this file is the template).

## 13. Out of scope (kept out by design)

No new installer path: the TUI never installs, checks, or rewrites config
itself. No second config file. No daemon: the TUI is a foreground presentation
process; long work is always an engine subprocess. No GPU rendering in the TUI
process. Opsis companion install stays a separate engine concern (REQ-OPS); the
TUI shows it only as an option row that maps to its existing entry point.

## 14. Traceability

| Requirement | Section(s) |
|---|---|
| TUI-1 presentation only, identical calls/exit codes | §2, §3, §3.1, §12 |
| TUI-2 selective phase runs | §3.2, §4, §9 |
| TUI-3 option toggles, AUR opt-in default off | §9 |
| TUI-4 individual check re-runs | §3.3, §6, §12 |
| TUI-5 live convergence status, REBOOT flow, one next action | §7, §8, §10 |

## 15. References

- [CLI-SPEC.md](CLI-SPEC.md) §2.2 (phases), §3 (the 24 checks), §8 (TUI)
- [INSTALLER-REQUIREMENTS.md](INSTALLER-REQUIREMENTS.md) — REQ-TUI, REQ-OPS
- [Mitos](https://github.com/BuboTheWise/Mitos) — `docs/DESIGN.md`,
  `docs/ADOPTION.md`, the `MitosApp` contract (steps, next action, remedies,
  log, keymap, conformance kit)
- [Melos](https://github.com/BuboTheWise/Melos) — `src/melos/tui.py`
  (Textual + `MitosApp` pattern: `ui-*` IDs, modals, detach, `on_resize`)
- [Opsis](https://github.com/BuboTheWise/Opsis) — guided TUI over a doctor
  engine (prior TUI work)
- This repo — `bin/pithos` (phases, CLI surface, exit codes),
  `bin/pithos_h1_checks.py` (the 24 checks, `DISPATCH`), `lib/pithos_lib.py`
  (`StepEngine`), `bin/pithos_usb.py` (in-repo TUI precedent)
