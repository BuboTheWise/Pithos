# Power tuning — measurement protocol + tuning matrix

Phase 1 of the #107 power-tuning work: the **harness** and the **tuning matrix**
(headless, no box required). Phase 2 — actually changing levers on a BC-250 and
measuring the before/after deltas — is the gated hardware card and depends on
everything here.

- Issue: [#107](https://github.com/BuboTheWise/Pithos/issues/107) — "lower idle
  draw without hurting Ollama inference"
- Prior wall readings (from [#5](https://github.com/BuboTheWise/Pithos/issues/5),
  do not re-derive): ~**166 W** lightly loaded, ~**189 W** with Qwen3.5 9B
  generating, ~200 W under heavy load. All approximate.
- Companion tool: [`tools/power-harness.sh`](../tools/power-harness.sh)

## Why idle draw dominates

The box is idle the vast majority of its life (home + off-grid solar/battery,
the Elpis pack). Battery autonomy scales with **idle** watts, not peak watts.
A 10 W idle reduction is worth far more than a 10 W peak reduction. Every lever
below is therefore judged primarily on its **idle-watt** effect, secondarily on
whether it costs throughput.

## Hard constraints (from #107 + installer requirements)

- **Throughput:** token rate (prompt *and* generation) may drop **≤ 2–3%, or
  none**. The GPU must ramp to full clocks as soon as a request arrives.
- **TTFT:** added time-to-first-token must be **measured, not assumed**.
- **Voltage floor:** idle GPU voltage stays **≥ 700 mV** (GOV-3). Voltage
  experiments stop at that floor — see also [#61](https://github.com/BuboTheWise/Pithos/issues/61).
- **Governor exclusivity (GOV-1):** `oberon-governor`,
  `cyan-skillfish-governor`, `cyan-skillfish-governor-tt` must **not** run
  simultaneously. The installer ships `cyan-skillfish-governor-smu` (≈1000–1850
  MHz, throttle 85 °C, recover 75 °C).
- **No stomping a live governor (GOV-9):** do not write
  `power_dpm_force_performance_level` or `pp_od_clk_voltage` while a governor
  owns them. Stop the governor first, or it will fight you.
- **CPU default (GOV-8):** the installer leaves the kernel default (`schedutil`)
  and does **not** force `performance`.
- **Undervolt (D14):** the installer does not write a voltage curve; undervolt
  and clocks above the shipped 2000 MHz point are not automated. Keep any manual
  undervolt inside a stable range and re-measure stability.
- **Core default:** treat the unlocked-core config (extra CUs) as the project
  default, but the unlock is still **untested**. Validate every tune on the
  unlocked config and always record a **stock-CU fallback** (see bottom).

## Measurement protocol

**One fixed model, one fixed prompt set**, identical for every before/after
run. The harness defaults are that fixed point:
`qwen3.5:9b` (or your chosen bench model) + the built-in VLAN prompt. Never
compare a run at `predict=64` against a run at `predict=512` — the token counts
drive both throughput *and* power.

For **each lever**, in this order:

1. `state` — snapshot the *current* power/clock/governor/PSU-adjacent state
   (JSON). This is your "before" record and your reversibility receipt.
2. `bench` — the reference numbers at this state: idle baseline watts, TTFT,
   prompt tok/s, generation tok/s, plus power in the prefill and decode windows.
3. Apply **one** lever.
4. `state` — snapshot the new state ("after" record).
5. `bench` — the new reference numbers.
6. `longrun` — stability: N generations, per-iteration CSV, flags a >3% decode
   drop. Run after every clock/voltage/governor change, and across a reboot.
7. Reboot, repeat `state` + `bench` + `longrun` — confirms the change **survives
   reboots** (an acceptance criterion).

Compare the two `bench` outputs. A lever **passes** if idle watts drop and
throughput loss is ≤ 2–3% (or none) and `longrun` stays stable across reboots.
A lever **fails** if throughput drops > 3%, TTFT grows materially, or stability
degrades — revert it (see the reversibility column) and keep the previous state.

### Reading the numbers

- **Idle watts** = the headline metric. Compare `idle_baseline_w_avg` across
  states. For the wall figure, point `POWER_URL` at a wattmeter (or
  `--power wall:URL`); the in-box `hwmon` source is the amdgpu package draw and
  **excludes** PSU losses, NVMe, and fans — it is the dominant consumer on this
  APU board but not the wall number.
- **prefill_tok_s / decode_tok_s** come from Ollama's own final-chunk counters
  (`prompt_eval_*`, `eval_*`), not from wall-clock guesswork. These are the
  throughput gate.
- **ttft_s** = request start → first token (not first header byte). This is the
  "must be measured" number.
- **Temperature + stability** from the sampler CSVs and `longrun`.

### Reproducing a measurement

```sh
# before
tools/power-harness.sh state  | tee ~/pithos-power-harness/state-before.json
tools/power-harness.sh bench  --model qwen3.5:9b --rounds 3   # fixed model + prompt
# ... apply ONE lever ...
# after
tools/power-harness.sh state  | tee ~/pithos-power-harness/state-after.json
tools/power-harness.sh bench  --model qwen3.5:9b --rounds 3
tools/power-harness.sh longrun --model qwen3.5:9b --iters 20
# reboot, then re-run state + bench + longrun to prove it survives
```

## Tuning matrix

Each row: the lever, how to change it, the expected idle/throughput effect, the
reversibility step, and the rules it is bound by. Order matters — **lowest-risk,
highest-idle-yield first**; a cheap win at the top of the list often makes the
riskier levers unnecessary.

| # | Lever | How to change | Expected idle Δ | Expected throughput Δ | Reversibility | Bound by |
|---|-------|---------------|-----------------|-----------------------|---------------|----------|
| 1 | **Ollama `keep_alive`** | env/CLI: currently `-1` (model stays resident). Compare `0` (unload between requests) | **Large potential drop** (GPU idle clock/voltage can fall to floor; DRAM self-refresh) | TTFT **up** (reload from disk on next request) — must be measured | set `keep_alive` back to `-1` | none (pure config); measure TTFT both ways |
| 2 | **CPU governor / EPP** | `scaling_governor` (schedutil default per GOV-8) + `energy_performance_preference`. Try `powersave`+EPP `power` vs `balance_performance` vs `performance` | Small (CPU is a minor idle consumer on an APU board) | ~none if not forcing `performance` | set back to kernel default (`schedutil`) | GOV-8 (don't force performance) |
| 3 | **GPU dynamic-clock governor** | Shipped `cyan-skillfish-governor-smu` (≈1000–1850 MHz, throttle 85 °C / recover 75 °C). Compare against the other units, one at a time | Moderate (governor can drop clocks lower at idle than pinned-max) | ~none (ramps on demand) — verify with `bench` + `longrun` | `systemctl disable` the non-shipped unit; `systemctl enable cyan-skillfish-governor-smu` | GOV-1 (exclusivity); GOV-9 (don't write DPM/OD while it owns them) |
| 4 | **Idle GPU clock/voltage floor** | Governor's idle point. Keep **≥ 700 mV** (GOV-3) | Moderate (lower idle voltage = lower idle draw, down to the floor) | ~none (idle only) | revert governor's idle point | GOV-3 (≥ 700 mV); GOV-9 |
| 5 | **Undervolt (voltage curve)** | `pp_od_clk_voltage` — **only after stopping the governor** (GOV-9). Stay inside a stable range; above the 2000 MHz point is not automated (D14) | Moderate (peak-power reduction → thermally enables higher sustained clocks) | **Risk of instability** if pushed past the stable curve — `longrun` across reboot is the gate | restore the shipped curve / re-enable `cyan-skillfish-governor-smu` | D14; GOV-9; GOV-3 floor |
| 6 | **ASPM / PCIe / platform power saving** | `pcie_aspm` policy, kernel/BIOS PCIe power management | Small (PCIe link + chipset idle) | ~none | restore `pcie_aspm` policy | none (reversible BIOS/sysfs) |
| 7 | **Fan curve vs thermals** | governor fan table / fan daemon | ~none on watts (fans are a tiny load) but **enables** higher sustained clocks by keeping thermals in range | **Positive** (headroom) if cooler; avoid fan noise | restore the shipped fan table | pairs with #3/#5 |
| 8 | **PSU efficiency at low load** | Apevia ITX-PFC500W (core BOM). Low-load efficiency curve determines how much of the *wall* watts the idle *box* draw costs | **Affects wall figure only** (PSU losses) | none | hardware — PSU swap if the curve is poor at low load | wall-vs-box gap; measure with `wall:` source |

### Why this order

`keep_alive` (#1) is the only lever with a **config-only, high-yield** profile
and no voltage/clock risk — it is the first thing to test because unloading the
model between requests is the single biggest idle-draw lever on an APU box, and
its only cost (TTFT) is exactly the number the harness is built to measure. The
CPU/governor/ASPM levers (#2, #3, #6) are low-risk platform config. The
clock/voltage/undervolt levers (#4, #5, #7) are where real idle power lives but
also where stability risk lives, so they come after the cheap wins and each one
is gated by `longrun`-across-reboot. The PSU (#8) is a hardware fact about the
wall-vs-box gap, not a tune — measure it, don't over-tune it.

### Vulkan backend (measured, not a lever)

The inference path is Ollama → llama.cpp (Vulkan). The backend itself is fixed
for this work — it is not a tunable knob — but every matrix row is validated
*through* it: `prefill_tok_s` / `decode_tok_s` / `ttft_s` are the Vulkan
backend's numbers, and a lever that regresses them fails the ≤ 2–3%
throughput gate regardless of how much idle power it saves. If a lever is
suspected of breaking the Vulkan path (driver/governor interaction), that is a
stability failure to revert, not a backend retune.

## Acceptance (per #107)

- **A measurable drop in idle watts** (the wall figure, measured with the
  `wall:` source, not assumed).
- **Throughput loss ≤ 2–3%, or none**, on both prompt and generation token
  rates (the `prefill_tok_s` / `decode_tok_s` gate).
- **Added TTFT measured, not assumed** (the `ttft_s` gate).
- **Stable across reboots** (`state` + `bench` + `longrun` after a reboot match
  the pre-reboot numbers within noise).
- **Written up in docs** with an optional install script or systemd unit.
- **Reversible** — every accepted lever has a revert step above, and `state`
  records the "before" receipt.

## Stock-CU fallback

The unlocked-core config (extra CUs enabled) is treated as the default, but the
unlock is **untested** and [INSTALL.md step 8](INSTALL.md) / D14 still describe
the 40-CU unlock as optional and off by default. Before a tune *depends* on the
unlocked cores, confirm that unlocked-core is the intended default. For every
lever that touches clocks/voltage, also record the result on the **stock** core
count, because a clock/voltage point that is stable with extra CUs may not be
stable without them (and vice-versa). The stock-CU fallback is: the last known
good `state` snapshot on stock cores + the shipped
`cyan-skillfish-governor-smu`, which is exactly what the `state` / `bench` pair
produces.

## Deliverables

- [x] `tools/power-harness.sh` — `state` / `idle` / `bench` / `longrun`,
  multi power-source (wall / hwmon / powercap / none), JSON + CSV, no sudo,
  bash + curl + jq, Ollama REST only.
- [x] `docs/POWER-TUNING.md` — this protocol + matrix.
- [ ] Phase 2 (gated, needs a BC-250 box): apply levers in matrix order, record
  before/after with the harness, promote the winners into an install script /
  systemd unit, and record the stock-CU fallback.
