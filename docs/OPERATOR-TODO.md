# Operator & Hardware To-Do

Human-only and physical-hardware actions that unblock the autonomous dev team and move Pithos through each milestone. Keep this list short, ordered by impact, and check items off as they are verified on real hardware.

## Up next (highest leverage)

- [ ] **M1 — Bring up a clean BC-250 test box on CachyOS:** Flash CachyOS onto a dedicated BC-250 test unit, apply the manual BIOS settings (VRAM/GTT split), and run `pithos install` twice once the dev team's Iteration 1 installer lands so we clear the `[UNVERIFIED]` hardware marks (`gfx1013` Vulkan RADV, ~15.1 GiB GTT, 700 mV governor, `ollama-vulkan`, N.O.M.A.D., Hermes).
- [ ] **Models — Run `Polygraph` on the abliterated ~9B candidate:** Once the workstation finishes its current run, score the abliterated ~9B model with [Polygraph](https://github.com/BuboTheWise/Polygraph) and verify Hermes tool-calling at `>= 65536` context so we can pin its exact digest as the M5 offline baseline LLM.
- [ ] **Video (`Opsis`) — Verify first real GPU render:** Run a 1-shot smoke test (`--test 1`) and a lip-sync preview (`--shots 010,032`) on a 24 GB GPU workstation to confirm WanGP + Claudia persona output quality and measure real per-shot render times.

## Next wave (once M1 single-box bringup passes)

- [ ] **M0/M1 — Record real BC-250 benchmarks and wall-power draw:** Run `tools/ollama-bench.sh` on the default 9B and headless server model at 64K context, plus measure wall wattage (idle, desktop, sustained server load) for `docs/MODELS.md` and `docs/HARDWARE.md`.
- [ ] **Hardware / Case — Verify clamshell open-lid thermals & 3D-printed enclosures:** Complete open-lid thermal testing and fit-check the latest printed case / bezel hardware.
- [ ] **Companions on BC-250 (`bc250-16g`):** Run `tools/opsis-install.sh` and a 1-shot 480p `Wan 2.2 TI2V-5B` test on a real BC-250 to clear the `[UNVERIFIED]` mark on BC-250 video rendering and verify Ollama `keep_alive: 0` VRAM handoff.

## Later milestones (M4, M5, M7, M8)

- [ ] **M4 — Two-box 1 GbE cluster interlink benchmark:** Connect two BC-250 units on a dumb switch and benchmark `llama.cpp` Vulkan+RPC throughput (`#24`).
- [ ] **M5 — Generate official release signing key & run the air-gapped Room Test:** Create and securely store the `BuboTheWise` offline-image signing key (`minisign` or SSH), build a 128 GB signed offline USB image, verify single-byte tamper refusal (A18), and boot a clean BC-250 with zero internet (A1–A20).
- [ ] **M7 — Physical Reticulum & travel-router Wi-Fi field test:** Test multi-box Ethernet `AutoInterface` peering (no router/DHCP/DNS), a USB-C travel-router captive-portal phone join, and an `RNode` / LoRa link.
- [ ] **M8 — Threat-simulation pass on real hardware:** Run a controlled port-scan / flood test from an untrusted client against the public community interface to verify strict admin-plane isolation and defensive-AI auto-quarantine within the 16 GB memory budget.
