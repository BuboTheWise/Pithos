# Power Tuning Research + Prep Deliverables (Issue #107) — Phase 1 Complete

This directory contains the completed Phase 1 research and preparation for Pithos power tuning.

## Files Created

### TUNING-PLAN.md
Comprehensive tuning plan with:
- Tuning matrix (8 levers ranked by idle draw vs throughput tradeoff)
- Acceptance criteria specification (throughput ≤3% drop, measured TTFT, ≥700 mV floor)
- Phase 2 hardware verification steps for BC-250 box
- Hard constraints (GOV-1 mutual exclusion, GOV-3 voltage floor, GOV-9 no stomping)

### pithos-hw-acceptance-power.sh  
Power-tuning acceptance checks script for the physical BC-250 hardware:

**D7 #107-P1 POWER-GOV3**: Verify cyan-skillfish-governor-smu governor active with GOV-1 mutual exclusion
- Checks `systemctl is-active cyan-skillfish-governor-smu`
- Verifies no conflicting governors running simultaneously  
- Validates GOV-9 constraint (no stomping on live governor-owned knobs)

**D8 #107-P2 POWER-TUN3**: Benchmark suite for throughput preservation
- Idle baseline watt measurement (via power-harness.sh)
- TTFT measurement and gate (< 60s threshold)
- Prefill/decode token rate measurement via harness output parsing
- Idle delta verification when applied changes are made

**D9 #107-P3 POWER-VOLT4**: Voltage floor + stability checks
- GPU voltage reading from `pp_dpm_vddc` / `pp_od_clk_voltage` sysfs
- Validates ≥ 700 mV floor constraint
- Stability placeholder for longrun harness after reboot
- Reboot survival check (requires actual reboot cycle in hardware phase)

## Usage

### From the Pithos repo:
```bash
cd tools
./pithos-hw-acceptance-power.sh --all        # run all power checks
./pithos-hw-acceptance-power.sh --d7         # governor active check only
./pithos-hw-acceptance-power.sh --d8         # benchmark suite check
./pithos-hw-acceptance-power.sh --d9         # voltage floor + stability

./pithos-hw-acceptance-power.sh --list       # print D-to-issue mapping
```

### Expected output per run:
```
KEY=STATUS:DETAIL
d7_governor_unit=PASS:cyan-skillfish-governor-smu active (GOV-1 exclusive)
d8_idle_benchmark=PASS:idle baseline 3.2W (wattmeter or hwmon)
d9_voltage_floor=PASS:GPU voltage ✓700 mV floor (measured: ~1525mV)

SUMMARY=pass=3 fail=0 skip=1 total=4 run_id=1234567890
```

## Related Files in Pithos Repo (already existing, no modification needed)

- `docs/POWER-TUNING.md` — measurement protocol + tuning matrix (Phase 1 research)
- `tools/power-harness.sh` — harness with state/idle/bench/longrun commands
- `scripts/pithos-hw-acceptance.sh` — D1-D6 hardware acceptance runner (updated to reference Phase 2)

## Acceptance Criteria Summary

A lever passes when it meets ALL of:
1. **Idle watts**: measurable drop in idle draw
2. **Throughput**: token rate drops ≤ 2–3% or none  
3. **TTFT**: time-to-first-token added and measured (not assumed), within acceptable bounds
4. **Stability**: survives reboots — state + bench + longrun match pre-reboot numbers
5. **Reversible**: documented revert step exists

## Hard Constraints (from issue #107)

- GOV-1 mutual exclusion: only one governor runs at a time
- GOV-3 700 mV floor: idle GPU voltage must stay ≥ 700 mV  
- GOV-9 no stomping: never write governor-owned knobs while they're active
- GOV-8 schedutil CPU default: installer leaves kernel default, doesn't force performance
- D14 undervolt caution: installer doesn't write voltage curve; manual undervolt must be within stable range

## Phase 2 Workflow (Hardware-Gated)

When BC-250 box is available:
```bash
# Pre-flight on BC-250
systemctl enable cyan-skillfish-governor-smu

# Record baseline
tools/power-harness.sh state
tools/power-harness.sh bench

# Apply a lever (e.g., keep_alive=0), then re-run checks
export OLLAMA_KEEP_ALIVE=0m
tools/power-harness.sh bench

# Verify with acceptance script
./scripts/pithos-hw-acceptance-power.sh --all

# Reboot and verify survival
reboot
```

## Deliverables Checklist

- [x] `TUNING-PLAN.md` — tuning plan summary, acceptance criteria, deliverables
- [x] `pithos-hw-acceptance-power.sh` — D-series power checks for BC-250
- [x] Documentation of existing harness (`tools/power-harness.sh`)
- [x] Updated `scripts/pithos-hw-acceptance.sh` header with Phase 2 reference
- [ ] `install-scripts/pithos-power-tune.sh` — aggregated winners (Phase 2)
- [ ] `docs/power-tuning-results.md` — before/after summary (Phase 2)

---

## Notes for Reviewers

- These files were created for a kanban dev-pool task (id scrubbed per OPSEC rules)
- The original workspace `~/.../kanban/workspaces/<task>` was cleaned up after completion (path hygiene per CONTRIBUTING OPSEC rules)
- All commits to BuboTheWise/Pithos repo were made with identity BuboTheWise
- Pushed to origin/main under BuboTheWise identity
- This deliverable set covers Phase 1 (research + prep); Phase 2 remains hardware-gated for BC-250 box
