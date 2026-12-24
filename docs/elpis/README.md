# Elpis — Pithos LiFePO4 Solar Power Case

> *Elpis* (Greek: hope) — the one thing left in Pandora's pithos. Elpis keeps Pithos, and anything else that needs power, running.

Elpis is the optional companion to the [Pithos clamshell unit](../HARDWARE.md): a second hard case, separate from the compute case. It holds:
- a 12 V 100 Ah LiFePO4 battery;
- a **Victron Phoenix 12/800** pure-sine inverter, which runs the **AC-only compute case** (the BC-250 behind its internal FlexATX PSU, fed through the C14 inlet);
- a solar charger.

**Charging:** Powerpole solar input, plus wall AC through a 24 V supply plugged into that same Powerpole port. There is **no vehicle/12 V input**.

**New in v0.4:** **2 to 4 identical cases can be chained in parallel** through Anderson SB120 ports.

**Fusing:** every fuse and fuse holder is **Blue Sea Systems**: MRBF surface-mount blocks, the SafetyHub 150, and Blue Sea MRBF, MIDI and ATO fuses. Buses are Blue Sea too.

**Status:** this is a design draft and nothing has been bought.

**How the BOM was checked:** every BOM line links to an **amazon.com/dp/ASIN page that was loaded on Nov 30, 2026**, and the title was checked.
- The price shown is Amazon's buy-box price that day.
- Where the page is live but has **no buy-box price** ("NBB"), the price comes from the alternate retailer named in that row.

---

## 1. System architecture

Elpis is a companion case, separate from the compute clamshell ([HARDWARE.md](../HARDWARE.md)): it holds power storage and conversion, and feeds the computer through an ordinary AC cord. Chaining 2-4 cases in parallel is optional (section 6); each case stays complete on its own.

**Blocks of one case:**

```mermaid
flowchart LR
  subgraph IN["SOLAR/AC IN port"]
    SRC["Renogy E.Flex 200 W x2<br/>or Mean Well GST280A24 brick"]
  end
  MPPT["SmartSolar MPPT 100/30<br/>charge control"]
  subgraph STO["Energy storage"]
    BAT["LiFePO4 12.8 V 100 Ah"]
    SHUNT["SmartShunt 500 A"]
  end
  subgraph DIST["Distribution (port plate)"]
    SW["POWER switch<br/>Blue Sea m-Series"]
    FB["5194 / 5196 MRBF blocks<br/>+ junctions, LINK fuses"]
    HUB["SafetyHub 150"]
    NEG["2128 negative bus"]
  end
  subgraph OUT["Outputs"]
    INV["Phoenix 12/800 inverter"]
    ACO["AC OUT NEMA 5-15R"]
    USB["USB-C PD 100 W"]
    PPO["12 V OUT Powerpole x2"]
  end
  LK["LINK A / LINK B<br/>Anderson SB120, max 4 cases"]

  SRC --> MPPT --> HUB
  BAT --- SW --- FB
  FB --> INV --> ACO
  FB --> HUB --> USB & PPO
  SHUNT -.-> NEG
  FB <--> LK
```

The block view above is the interface level; the exact conductors, fuses and node order are drawn in section 5 (one case) and section 6 (chained cases).

**Interfaces at a glance:**

| Port / control | Connector | Carries | Protection | Detail |
|---|---|---|---|---|
| SOLAR/AC IN | Powerpole PP45, ARES orientation | PV string (10 AWG) or 24 V brick into the MPPT; panels **or** brick, never both | Unplugging is the disconnect; MPPT capped ~17 A for the brick | section 7 |
| AC OUT | NEMA 5-15R, covered | Inverter output (~5.4 A AC for the compute case) via a C13-C14 cord to the case's C14 inlet | Upstream 125 A MRBF; inverter electronic overload | sections 2 and 9 |
| USB-C PD 100 W | Panel socket | Monitor and small USB loads, ~9 A | SafetyHub ATO 10 A | section 9 |
| 12 V OUT x2 | Powerpole PP45 | 20 A each | SafetyHub ATO 20 A each | section 9 |
| LINK A / LINK B | Anderson SB120 grey with covers | Charge and load pass-through, up to 125 A per port | Own 125 A MRBF in this case; jumper fused by both ends it plugs into | sections 5 and 6 |
| POWER switch | Blue Sea m-Series | Isolates this battery from its bus | — | section 5 |
| INVERTER toggle | Waterproof SPST with boot | Inverter remote on/off, low-current control line | — | sections 2 and 3 |
| Fans | 2 x Noctua NF-A9 FLX, push-pull over the inverter bay | Cooling; lid open whenever running | SafetyHub ATO 3 A | sections 2 and 9 |

**System-level behavior:**

- **The compute case is AC-only fed.** There is no DC feed to it; Elpis's AC OUT connects to its C14 inlet with the standard cord (intro; section 2).
- **Each case monitors only itself.** The SmartShunt sits so all of this case's battery current passes through it while link current bypasses it (section 5).
- **One inverter per AC load, ever.** Inverter outputs are never joined on the AC side; Phoenix inverters cannot be paralleled on AC (section 6).
- **Charging is per-case but shared.** Each case's MPPT charges through its own SafetyHub branch into whatever battery it is connected to; all cases use identical LiFePO4 settings (sections 6-7).

## 2. Decisions

| Topic | Decision |
|---|---|
| Compute-case feed | **AC only.** A NEMA 5-15P to C13 cord runs from AC OUT to the compute case's C14 inlet. |
| Inverter | **Victron Phoenix 12/800 120 V VE.Direct (PIN121800500)**: 650 W at 25 °C / 560 W at 40 °C, 1,500 W peak, 6.5 W no-load, minimum battery 100 Ah ([Victron manual](https://www.victronenergy.com/upload/documents/Manual-Inverter-VE.Direct-250VA-1200VA-EN-NO-SE.pdf)). The 12/1200 is an optional alternative (section 4). |
| Battery | **LiTime 12 V 100 Ah Xtra-Mini**: 100 A BMS, low-temperature charge cut-off, Bluetooth, **up to 4 in parallel** ([LiTime](https://www.litime.com/products/12v-100ah-xtra-mini-bluetooth-small-lifepo4-battery), [datasheet](https://litimesolutions.com/cdn/shop/files/L12V100-100-XTRA-MINI-BT-4-A55.pdf)). |
| Solar / AC charging | 2 x Renogy E.Flex 200 W in parallel, **or** a Mean Well GST280A24, into one SOLAR/AC IN Powerpole port, then a **Victron SmartSolar MPPT 100/30**. |
| Main protection | MRBF **125 A** in a **Blue Sea 5194** right at the battery, **4 AWG** main runs, Blue Sea m-Series **POWER** switch, SmartShunt. |
| Distribution | **Blue Sea 5196** common-source MRBF block as the + junction (outputs: inverter, SafetyHub, LINK A). **Blue Sea 5194** (independent circuits: battery, system, LINK B). **SafetyHub 150** for the small branches. **Blue Sea 2128** as the − bus. |
| Parallel link | **Two Anderson SB120 ports (LINK A / LINK B)** on the plate. Each is wired to the + junction through its **own 125 A Blue Sea MRBF** and to the − bus on the **load side of the SmartShunt**. Jumpers are **2 AWG, 0.6 m**. **Maximum 4 cases.** |
| Case | **Koah 25 x 20 x 12 wheeled**: still the smallest Koah that fits cleanly (v0.3 fit check, section 10). |
| Cooling | Lid open whenever it runs. Two Noctua 92 mm fans in the plate push and pull air across the inverter, with a baffle between the inverter and the battery. |

---

## 3. Load and inverter sizing

| BC-250 load | Board W | AC at inverter (÷0.82 PSU, est.) |
|---|---|---|
| Idle | 75 | ~91 W |
| Typical mixed | 120 | ~146 W |
| Heavy (stock peak) | 235 | ~287 W |
| Overclock stress | 320 | ~390 W |

**Why the 12/800 is enough:**
- At 40 °C it delivers 560 W, which covers the overclocked BC-250 plus ~170 W of other loads.
- Its 1,500 W peak covers PSU inrush.
- Battery current is ~62 A continuous at 650 W, and a ~147 A surge for a few seconds.

**Inverter settings:**
- Low-voltage **shutdown 11.6 V / restart 12.8 V / alarm 12.0 V**.
- **ECO mode OFF.**
- Remote on/off wired to the INVERTER toggle.
- The BC-250 runs `shutdown` at ~15 % state of charge (SoC), read from the SmartShunt over Bluetooth with `victron-ble`.
- **When cases are chained:** use the **lowest** SoC among the connected cases, or the summed Ah.

---

## 4. Runtime

**Basis:**
- Inverter DC draw = AC load + no-load draw + AC x (1/max efficiency − 1).
- Plus 23 W of DC loads (monitor on USB-C, fans, Victron gear).
- Usable energy is **1,150 Wh per case**. No sun is assumed.

| Scenario | At battery | 1 case | 2 cases | 3 cases | **4 cases (max)** |
|---|---|---|---|---|---|
| Idle | 131 W | 8.8 h | 17.6 h | 26 h | **35 h** |
| Typical mixed | 192 W | 6.0 h | 12.0 h | 18 h | **24 h** |
| Heavy LLM | 348 W | 3.3 h | 6.6 h | 9.9 h | **13 h** |

**12/1200 vs 12/800:** the **12/1200** (PIN122122500, [Amazon B07P7RNRJ5](https://www.amazon.com/dp/B07P7RNRJ5); no buy-box price; ~$279.65 at West Marine/Backwoods) gives the same runtime within ±2 %, from Victron datasheet figures.
- It costs +$42 and +2.2 kg.
- It needs 2 AWG and its own 150 A fuse.
- Victron lists its minimum battery as 150 Ah, more than one case's 100 Ah. Two or more linked cases would meet that minimum.

---

## 5. Wiring: one case

```mermaid
flowchart LR
  subgraph PLATE["Port plate"]
    PV["SOLAR / 24V-AC IN<br/>Powerpole PP45"]
    SW["POWER<br/>Blue Sea m-Series"]
    REM["INVERTER toggle"]
    USB["USB-C PD 100 W"]
    ACO["AC OUT 5-15R"]
    PPO["12 V OUT<br/>Powerpole x2"]
    LA["LINK A<br/>SB120"]
    LB["LINK B<br/>SB120"]
    FANS["2x Noctua 92 mm"]
  end

  BAT["LiFePO4 12.8 V 100 Ah"]
  SHUNT["SmartShunt 500 A"]
  NEG["- bus<br/>Blue Sea 2128"]

  subgraph F94["Blue Sea 5194 (independent)"]
    C1["c1 BATTERY<br/>MRBF 125 A"]
    C2["c2 SYSTEM<br/>MRBF 125 A"]
    C3["c3 LINK B<br/>MRBF 125 A"]
  end

  subgraph F96["Blue Sea 5196 (common = + junction)"]
    J(("+ junction"))
    O1["o1 INVERTER<br/>MRBF 125 A"]
    O2["o2 SAFETYHUB<br/>MRBF 125 A"]
    O3["o3 LINK A<br/>MRBF 125 A"]
  end

  HUB["SafetyHub 150<br/>MIDI 40 A: MPPT<br/>ATO 10 A: USB-C<br/>ATO 20 A x2: Powerpole<br/>ATO 3 A: fans"]
  MPPT["SmartSolar MPPT 100/30"]
  INV["Phoenix 12/800"]

  BAT -- "4 AWG ≤7 in" --> C1 -- "4 AWG" --> SW -- "4 AWG" --> C2 -- "4 AWG" --> J
  J --- O1 -- "4 AWG" --> INV
  J --- O2 -- "4 AWG" --> HUB
  J --- O3 -- "2 AWG" --> LA
  J -- "2 AWG" --> C3 -- "2 AWG" --> LB
  PV -- "10 AWG" --> MPPT -- "8 AWG" --> HUB
  HUB --> USB & PPO & FANS
  REM -.-> INV
  INV -- "14 AWG cord" --> ACO
  BAT -- "4 AWG" --> SHUNT -- "4 AWG" --> NEG
  NEG -- "2 AWG" --- LA & LB
  NEG -.- INV & MPPT & HUB
```

**Why the parts sit where they do:**
- **SmartShunt placement.** The link negatives land on the **load side** of the shunt (the 2128 − bus), and the link positives land on the system side of the POWER switch. All current into or out of this case's battery passes through its own shunt. All current passing through to other cases bypasses it. **So each case's SmartShunt reads only its own battery**, whether that current is charge from a neighbor or load from this case.
- **Every conductor is fused at each end that can feed it.**
  - The battery run is fused at the battery (c1) and at the junction (c2), because once cases are linked the junction can be fed from the chain.
  - The inverter, SafetyHub and each LINK port have their own 125 A MRBF at the junction.
  - **Each jumper is protected at both ends** by the two cases' LINK fuses.
- **POWER switch.** POWER OFF disconnects **this battery** from its own bus.
  - **When linked, the bus, AC OUT and USB-C can stay live from the chain.**
  - **Unplug the LINK jumpers to fully de-energize a case.** The plate is labelled to say so.

---

## 6. Parallel link: chaining 2-4 cases

```mermaid
flowchart LR
  A["Case 1<br/>LINK B"] -- "jumper 2 AWG 0.6 m" --- B1["Case 2<br/>LINK A | LINK B"]
  B1 -- "jumper" --- C1["Case 3<br/>LINK A | LINK B"]
  C1 -- "jumper" --- D["Case 4<br/>LINK A"]
```

**Layout:** a daisy chain. The end cases use one port; the middle cases pass through, A to + junction to B. A star layout is never needed with 4 cases or fewer.

**Sizing, for a maximum of 4 cases:**

| Item | Spec | Reason |
|---|---|---|
| Connector | **Anderson SB120, grey (12 V), 2 AWG contacts** | Rated far above the link fuse (Anderson's UL rating with 2 AWG is about 240 A). Grey is the standard 12 V key. SB175 is not justified, because the link is fused at 125 A. |
| Port fuse (each port, each case) | **Blue Sea MRBF 125 A (5184)** in the 5194/5196 blocks | 2 AWG ampacity (~170-210 A at 105 °C) is above 125 A. The worst-case link current stays under the fuse (see below). |
| Pass-through conductors (port to fuse to junction) | **2 AWG** tinned; the − side goes to the 2128 bus | Carries pass-through current of up to 125 A per port. |
| Jumper | **0.6 m (24 in), 2 AWG** red/black tinned, SB120 housing at both ends; **1 m maximum** | Loop resistance is ~0.8 mΩ including contacts: ~0.05 V at 60 A, so the batteries share current well. Each end is fused by the case it plugs into. |
| Buses | 5196: 300 A per block / 240 A per circuit. 2128: 250 A | The worst-case currents for 4 cases stay inside these ratings. |

**Worst-case link current:**
- **Case:** one end case's battery is disconnected by its BMS while all its outputs run at full load: inverter 650 W (~62 A) + Powerpole outputs 40 A + USB-C 9 A ≈ **111 A**, all supplied through one jumper. That is under the 125 A fuse.
- **Normal use:** each case mostly feeds its own loads, and link current is the sharing difference, typically **< 30 A**.
- **With the 12/1200 option:** a full 1,000 W in a BMS-off case could exceed 125 A, and then the link fuse blows, which is the intended behavior.

**Fault current check (why MRBF and not Class T):**
- A fault at one case's junction is fed by its own battery plus up to 3 others through the link fuses.
- LiTime specifies ≤ 40 mΩ internal resistance per battery, including the BMS, and the BMS has short-circuit protection.
- Even assuming a very low 4 mΩ per battery, 3 batteries deliver ~9.6 kA, within the **MRBF's 10 kA at 14 V** interrupting rating. Realistic resistance (10-20 mΩ) gives ~2-4 kA.
- **This is one of the reasons for the 4-case limit:** beyond 4, use Class T on the links (Blue Sea 5007100 block + 5113 125 A fuse).

**Why the limit is 4 cases:**
- **LiTime allows up to 4 in parallel (4P)**, using the same model and BMS, ideally bought within a month of each other.
- It stays within MRBF interrupting capacity.
- It stays within bus ratings and chain voltage drop.

**Plate label next to LINK A/B:**

> **PARALLEL LINK · MAX 4 CASES · 125 A FUSED · SB120 GREY 12 V**
> Same battery model only · match voltage within 0.1 V · all POWER OFF before plugging in · one inverter per AC load, **never connect inverter outputs together** · when linked, this case stays live from the chain until the LINK is unplugged.

**Linking procedure:**
1. **Use only matched batteries:** LiTime 12 V 100 Ah Xtra-Mini, same BMS rating, bought close together. Never mix brands or models.
2. **Equalize first:** charge every case to full, or bring them to the same SoC. Check with a meter or SmartShunt that resting voltages are **within 0.1 V** of each other.
3. **Turn all POWER switches OFF and all INVERTER toggles OFF.** Then plug in the jumpers.
4. Turn POWER on one case at a time, waiting a few seconds between each, then switch on the inverters you need.
5. **AC:** each inverter feeds its own loads only. **Never connect two inverter outputs together** (for example with a double-male cord or a shared power strip). Phoenix inverters cannot be paralleled on AC.
6. **Chargers:** every case's MPPT can run on its own (solar or Mean Well) and they all charge the shared bank. Use the same LiFePO4 charge settings everywhere (absorption 14.2-14.4 V, float 13.5 V). Do not join the cases' MPPTs and shunts into one VE.Smart network, because a single shunt cannot represent all the batteries.
7. **Unlinking:** turn every inverter OFF and every POWER switch OFF, then unplug. **Never unplug an SB120 under load.**

---

## 7. Solar and AC charging (per case)

**Two E.Flex panels in parallel:**
- Short-circuit current is 22.6 A, under the 100/30's 35 A limit. The 100/20 is ruled out (20 A limit).
- Cold open-circuit voltage is ~23.8 V.

**Mean Well GST280A24:**
- 24 V is above the MPPT's start threshold.
- **Cap the MPPT at ~17 A** in VictronConnect.
- Recharge from empty takes ~5 h per case.

**Input rules:**
- Plug in the panels **or** the brick, never both.
- PP45 connectors in ARES orientation; meter the polarity before first use.

---

## 8. BOM, per case

Prices are as loaded from Amazon on Nov 30, 2026. **NBB** means the page is live but has no buy-box price; in those rows the price comes from the alternate retailer shown.

| # | Part | Spec | Qty | Link | Unit $ | Line $ |
|---|---|---|---|---|---|---|
| 1 | Koah Wheeled Hard Case 25 x 20 x 12 (KO-WHC252012) | Interior 564 x 437 x 274 mm | 1 | [B09RQBMS6N](https://www.amazon.com/dp/B09RQBMS6N) (NBB; $307.47 from a third-party seller) · alternate: [Best Buy $199.99](https://www.bestbuy.com/product/koah-weatherproof-wheeled-hard-case-with-customizable-foam-25-x-20-x-12-inch/J39HHY2G9W) | 199.99 | 199.99 |
| 2 | LiTime 12 V 100 Ah Xtra-Mini | 100 A BMS, low-temperature cut-off, Bluetooth, 4P max | 1 | [B0BXNJBFH3](https://www.amazon.com/dp/B0BXNJBFH3) | 271.65 | 271.65 |
| 3 | Victron Phoenix 12/800 120 V NEMA 5-15R (PIN121800500) | 650 W, 1,500 W peak | 1 | [B076T8MW4F](https://www.amazon.com/dp/B076T8MW4F) (NBB) · alternate: [Powerwerx $238](https://powerwerx.com/victron-pin121800500-phoenixinverter-12800-120v) | 238.00 | 238.00 |
| 4 | Victron VE.Direct Bluetooth Smart dongle | Inverter setup | 1 | [B01D7RI7L6](https://www.amazon.com/dp/B01D7RI7L6) | 39.95 | 39.95 |
| 5 | Victron SmartSolar MPPT 100/30 (SCC110030210) | 35 A PV short-circuit current, 30 A charge | 1 | [B073ZJ3L13](https://www.amazon.com/dp/B073ZJ3L13) (NBB) · alternate: [Powerwerx $135.15](https://powerwerx.com/victron-scc110030210-smartsolar-mppt-10030) | 135.15 | 135.15 |
| 6 | Victron SmartShunt 500 A (SHU050150050) | Per-battery monitor | 1 | [B0856PHNLX](https://www.amazon.com/dp/B0856PHNLX) (NBB) · alternate: [Powerwerx $100.30](https://powerwerx.com/victron-energy-shu050150050-smartshunt-500a) | 100.30 | 100.30 |
| 7 | **Blue Sea 6006** m-Series on/off | POWER switch, 300 A | 1 | [B00445KFZ2](https://www.amazon.com/dp/B00445KFZ2) | 27.56 | 27.56 |
| 8 | **Blue Sea 5194** MRBF surface-mount block, independent | Circuits: c1 BATTERY, c2 SYSTEM, c3 LINK B; M8 studs | 1 | [B0753HBG6N](https://www.amazon.com/dp/B0753HBG6N) | 78.95 | 78.95 |
| 9 | **Blue Sea 5196** MRBF surface-mount block, common | + junction; outputs INVERTER / SAFETYHUB / LINK A | 1 | [B0753F35Q8](https://www.amazon.com/dp/B0753F35Q8) | 59.33 | 59.33 |
| 10 | **Blue Sea 5184 MRBF fuse 125 A** | 10 kA at 14 V; 6 used + 1 spare | 7 | [B001IY7EI8](https://www.amazon.com/dp/B001IY7EI8) (low stock, so order early) | 20.91 | 146.37 |
| 11 | **Blue Sea 2128** MaxiBus 250 A (2 x 5/16 in studs + 6 x #10 screws) | − bus on the shunt's load side | 1 | [B00821YF1E](https://www.amazon.com/dp/B00821YF1E) | 27.28 | 27.28 |
| 12 | **Blue Sea 7748 SafetyHub 150** | 4 MIDI + 6 ATO, built-in negative bus | 1 | [B0053BTSEK](https://www.amazon.com/dp/B0053BTSEK) | 158.47 | 158.47 |
| 13 | **Blue Sea 5251 MIDI 40 A** (pair) | MPPT output | 1 | [B01LWJPYDY](https://www.amazon.com/dp/B01LWJPYDY) | 22.98 | 22.98 |
| 14 | **Blue Sea 5237 ATO 3 A** | Fans | 1 | [B00C503XFM](https://www.amazon.com/dp/B00C503XFM) | 17.05 | 17.05 |
| 15 | **Blue Sea 5241 ATO 10 A** | USB-C PD | 1 | [B004H4HUG2](https://www.amazon.com/dp/B004H4HUG2) | 8.85 | 8.85 |
| 16 | **Blue Sea 5243 ATO 20 A** (2-pack) | Powerpole outputs x2, plus spares | 2 | [B000TYXOLY](https://www.amazon.com/dp/B000TYXOLY) | 5.99 | 11.98 |
| 17 | Powerwerx PanelPole2 | SOLAR/AC IN; 12 V OUT | 2 | [B097QDKJJ2](https://www.amazon.com/dp/B097QDKJJ2) | 30.01 | 60.02 |
| 18 | Anderson Powerpole PP45 bonded (10 sets) | 10/12 AWG Powerpole contacts | 1 | [B0784PHRD1](https://www.amazon.com/dp/B0784PHRD1) | 29.99 | 29.99 |
| 19 | 12 V USB-C PD 100 W panel socket | Monitor power | 1 | [B0FSKRK47L](https://www.amazon.com/dp/B0FSKRK47L) | 19.19 | 19.19 |
| 20 | Noctua NF-A9 FLX 92 mm | Push-pull plate fans | 2 | [B00NEMG9B0](https://www.amazon.com/dp/B00NEMG9B0) | 18.95 | 37.90 |
| 21 | Mean Well GST280A24-C6P | 24 V, 280 W AC charging brick | 1 | [B07V2PN8CB](https://www.amazon.com/dp/B07V2PN8CB) | 123.94 | 123.94 |
| 22 | Veepeak 15 A flanged NEMA 5-15R | AC OUT on the plate | 1 | [B0CC978TZ4](https://www.amazon.com/dp/B0CC978TZ4) | 8.79 | 8.79 |
| 23 | SF Cable 2 ft 14 AWG NEMA 5-15P to C13 | #1: compute-case cord. #2: cut off the C13 end for the inverter-to-AC OUT pigtail | 2 | [B00OSKF9RC](https://www.amazon.com/dp/B00OSKF9RC) | 3.54 | 7.08 |
| 24 | Waterproof SPST toggle, 20 A, with boot (5-pack) | INVERTER remote | 1 | [B0C2V4RWBH](https://www.amazon.com/dp/B0C2V4RWBH) | 7.99 | 7.99 |
| 25 | SB120 flush panel mount with cover (2-pack) | LINK A / LINK B bezels | 1 | [B0CGZZMKPY](https://www.amazon.com/dp/B0CGZZMKPY) | 13.89 | 13.89 |
| 26 | Genuine Anderson SB120 grey + 2 AWG contacts (2 housings, 4 contacts) | LINK port connectors | 1 | [B0CMKB1B6V](https://www.amazon.com/dp/B0CMKB1B6V) | 29.99 | 29.99 |
| 27 | 2 AWG tinned marine cable, 5 ft red + 5 ft black | LINK pass-through runs | 1 | [B0DTNX7S3S](https://www.amazon.com/dp/B0DTNX7S3S) | 39.99 | 39.99 |
| 28 | 4 AWG tinned marine cable, 5 ft red + 5 ft black | Main runs (~1.8 m red needed) | 2 | [B0G6JZWWBT](https://www.amazon.com/dp/B0G6JZWWBT) | 25.59 | 51.18 |
| 29 | 8 AWG tinned marine wire, 10 ft red + 10 ft black | MPPT battery side; SafetyHub negative-bus feed | 1 | [B0BG2LKDCN](https://www.amazon.com/dp/B0BG2LKDCN) | 25.99 | 25.99 |
| 30 | 10 AWG 2-conductor tinned, 10 ft | PV input | 1 | [B0D927MVZZ](https://www.amazon.com/dp/B0D927MVZZ) | 18.99 | 18.99 |
| 31 | 12/2 tinned marine duplex, 25 ft | Powerpole outputs | 1 | [B01MFDHI64](https://www.amazon.com/dp/B01MFDHI64) | 43.02 | 43.02 |
| 32 | 14/2 tinned marine duplex, 25 ft | USB-C | 1 | [B0CDSDZN4L](https://www.amazon.com/dp/B0CDSDZN4L) | 19.99 | 19.99 |
| 33 | 18/2 tinned marine duplex, 25 ft | Fans, inverter remote | 1 | [B0CDSFW728](https://www.amazon.com/dp/B0CDSFW728) | 20.99 | 20.99 |
| 34 | Tinned lug kit, 2/4/6/8 AWG, with adhesive heat-shrink | Heavy terminations | 1 | [B08TGK8BKR](https://www.amazon.com/dp/B08TGK8BKR) | 23.36 | 23.36 |
| 35 | Wirefy heat-shrink terminal kit, 22-10 AWG | Small terminations | 1 | [B07124B886](https://www.amazon.com/dp/B07124B886) (NBB; $37.99 from another seller) | 37.99 | 37.99 |
| 36 | Marine Board HDPE, 1/4 in, 24 x 24 in | Base plate, baffle, port plate | 2 | [B077DT3MC9](https://www.amazon.com/dp/B077DT3MC9) | 19.12 | 38.24 |
| | **Per-case total** | | | | | **≈ $2,202** |

**Parallel-link jumper:** you need **one jumper per pair of adjacent cases** (n − 1 per chain), so 3 jumpers for 4 cases.

| Part | Qty per jumper | Link | $ |
|---|---|---|---|
| Genuine Anderson SB120 grey + 2 AWG contacts (2 housings, 4 contacts) | 1 | [B0CMKB1B6V](https://www.amazon.com/dp/B0CMKB1B6V) | 29.99 |
| 2 AWG tinned, 5 ft red + 5 ft black (one pack makes 2 x 0.6 m jumpers) | 0.5 | [B0DTNX7S3S](https://www.amazon.com/dp/B0DTNX7S3S) | 20.00 |
| **Per jumper** | | | **≈ $50** |

No ready-made 2 AWG SB120-to-SB120 jumper was found on Amazon. The 5 AWG JMYSD cable ([B0B3S1FVQT](https://www.amazon.com/dp/B0B3S1FVQT)) is not recommended, because it is lighter than spec.

**Chain totals:**
- 2 cases ≈ $4,454
- 3 cases ≈ $6,707
- 4 cases ≈ $8,959

These assume the jumper parts are bought as listed. You need only one Mean Well brick in total, so subtract **$123.94 for each case after the first** if you share it.

**Why the total went up from v0.3 (~$1,746):**
- Every wire, lug, plate and fuse is now its own verified line instead of one estimated "wire lot".
- Blue Sea fusing: two MRBF blocks and seven MRBF fuses instead of one block.
- The link hardware (~$125 per case).
- Verified prices that came in higher: SafetyHub $158.47 (was ~$148), Mean Well $123.94 (was ~$95).

Wire spools are partly used, so a multi-case build shares rolls and costs less per case.

**Tools (not in the BOM):** a hydraulic or hammer crimper for 2/4 AWG lugs and SB120 contacts; a Powerpole crimper.

---

## 9. Wire and fuse table (per case)

| Circuit | Max current | Wire | Blue Sea protection |
|---|---|---|---|
| Battery + → 5194 c1 | ≤100 A (BMS) | 4 AWG, ≤7 in | MRBF 125 A (c1) |
| c1 → POWER → c2 → + junction | ≤100 A | 4 AWG | MRBF 125 A at both ends (c1, c2) |
| Junction → inverter + | ~62 A, 147 A surge | 4 AWG | MRBF 125 A (5196 o1) + inverter's internal 150 A |
| Junction → SafetyHub | ≤93 A (sum of branch fuses) | 4 AWG | MRBF 125 A (5196 o2) |
| Junction → LINK A / LINK B (pass-through) | ≤125 A | 2 AWG | MRBF 125 A (5196 o3 / 5194 c3) |
| LINK A/B − → 2128 − bus | ≤125 A | 2 AWG | — (negative) |
| Battery − → SmartShunt → 2128 | ≤100 A | 4 AWG | — |
| MPPT battery side | 30 A | 8 AWG | SafetyHub MIDI 40 A (5251) |
| PV/AC IN → MPPT | ≤22.6 A | 10 AWG | Unplugging the Powerpole is the disconnect |
| USB-C PD | ~9 A | 14 AWG | ATO 10 A (5241) |
| Powerpole outputs x2 | 20 A each | 12 AWG | ATO 20 A (5243) each |
| Fans | <0.2 A | 18 AWG | ATO 3 A (5237) |
| Inverter → AC OUT | ~5.4 A AC | 14 AWG cord | Inverter's electronic overload protection |
| Small negatives | — | as above | SafetyHub's built-in negative bus, fed from the 2128 with 8 AWG |
| Jumper (between cases) | ≤125 A | 2 AWG, 0.6 m (1 m max) | MRBF 125 A in **each** case's LINK circuit |

---

## 10. Case fit and port plate

**Case choice (from the v0.3 fit check):**
- **Koah 22 x 17 x 8** ([B09MMHQHH3](https://www.amazon.com/dp/B09MMHQHH3); live, NBB) and **22 x 17 x 10 wheeled** ([B09R3YFGYZ](https://www.amazon.com/dp/B09R3YFGYZ); live, NBB) do not fit the battery, the 12/800 with clearance for its plug and terminals, and the distribution parts.
- **Koah 25 x 20 x 12 wheeled** fits:
  - inverter along the length (~400 x 230 mm with plug and terminal clearance);
  - 10 mm baffle;
  - battery upright (229 x 138 mm);
  - a ~145 mm strip across the width for the 5194, 5196, SafetyHub, SmartShunt and 2128;
  - plate at about 225 mm, with cable storage above it and in the lid.
- Measure the base/lid split before building. If the base is shallow, lay the battery on its side and turn the inverter across the case.

![Elpis preliminary top-down internal bay and recessed bezel port-plate layout](elpis-layout-preliminary.png)

Vector source: [elpis-layout-preliminary.svg](elpis-layout-preliminary.svg). Preliminary to-scale layout of the 564 × 437 mm interior. The ~145 mm distribution strip is drawn across the width at the right end, because a flat MPPT beside the battery only fits in that arrangement. Published footprints of the 5194, 5196, SafetyHub 150, SmartShunt and 2128 do not all fit in one 145 × 437 mm column, so the SafetyHub 150, SmartShunt and 2128 are drawn smaller than scale in that strip. Verify the Koah base/lid split before cutting.

**Port plate (no 12 V input):**
- **POWER** (Blue Sea m-Series), with the label "isolates this battery; when linked, unplug LINK to fully de-energize"
- **INVERTER** toggle
- **SOLAR/AC IN** Powerpole
- **12 V OUT** Powerpole x2
- **USB-C PD 100 W**
- **AC OUT** (NEMA 5-15R, covered)
- **LINK A / LINK B** (SB120 with covers), with the max-4 label
- Two 92 mm push-pull fan cut-outs over the inverter bay

---

## 11. Weight

| Item | kg |
|---|---|
| Battery | 9.0 (datasheet) |
| Phoenix 12/800 | 5.5 |
| MPPT | 1.3 |
| Blue Sea blocks, SafetyHub, shunt, switch, bus | ~2.4 |
| Link ports + 2 AWG runs | ~0.8 |
| Plate parts and fans | ~0.5 |
| Wire, lugs, plate, baffle | ~2.8 |
| Case | ~5.5 |
| **Per case** | **≈ 28 kg (~61 lb)** |

The Mean Well brick (~1.2 kg) rides in the lid. Each jumper weighs ~0.5 kg.

---

## 12. Install guide

> **Status caveat:** this is still a design draft and nothing has been bought (intro). The plate, baffle and LINK bezels have no final geometry yet — open item 1 in section 14 (TODO(open)). Do not energize any case until every step below is complete.

**Tools beyond the BOM:** a hydraulic or hammer crimper for 2/4 AWG lugs and SB120 contacts, and a Powerpole crimper (section 8). Terminal torque values are specified nowhere in this repo — **TODO(open)**: source them from the Blue Sea and Victron datasheets before final assembly.

**Steps:**

1. **Fit check.** Measure the Koah 25 x 20 x 12 base/lid split; if the base is shallow, lay the battery on its side and turn the inverter across the case (section 10).
2. **Plate parts.** Cut the HDPE base plate, the baffle between the inverter bay and the battery, and the port plate with its two 92 mm fan cut-outs over the inverter bay (sections 2 and 10). Final dimensions are open item 1 — TODO(open).
3. **Mount hardware.** Battery upright in its strip; SmartShunt and the Blue Sea blocks positioned exactly as drawn in section 5; the baffle between inverter and battery per the cooling decision (section 2).
4. **Wire it.** One conductor at a time, straight from the table in section 9; tin and crimp every termination with adhesive heat-shrink lugs (BOM rows 34-35). Check against section 5: every conductor fused at each end that can feed it. Bond each inverter chassis ground; the Phoenix's neutral floats by default (FJ1).
5. **Port plate and labels.** Mount POWER, INVERTER toggle, SOLAR/AC IN, 12 V OUT x2, USB-C PD, covered AC OUT and the LINK A/B bezels per section 10; apply the POWER label ("isolates this battery; when linked, unplug LINK to fully de-energize") and the LINK label quoted in section 6.
6. **Configure the inverter before first power-on.** Via the VE.Direct Bluetooth dongle: low-voltage shutdown 11.6 V / restart 12.8 V / alarm 12.0 V, ECO mode OFF, remote wired to the INVERTER toggle (section 3).
7. **Configure chargers.** Identical LiFePO4 settings on every MPPT — absorption 14.2-14.4 V, float 13.5 V; cap the Mean Well input at ~17 A in VictronConnect (section 7). Panels or brick into SOLAR/AC IN, never both; meter PP45 polarity before first use (section 7); do not join the cases' MPPTs and shunts into one VE.Smart network.
8. **First power-on — one case, alone.** INVERTER toggle OFF, then close POWER (keeps capacitor inrush down — section 13); confirm resting voltage and that the SmartShunt reads this case's battery only. Then connect the compute case through a C13-C14 cord from AC OUT and verify it boots (intro; section 2).
9. **Linking 2-4 cases.** Follow the procedure in section 6 verbatim: matched batteries equalized within 0.1 V, all POWER switches and INVERTER toggles OFF before plugging jumpers, POWER on one case at a time. Never join inverter outputs on AC (section 6).
10. **Commissioning test** (section 13): single case first; then two linked cases with one inverter loaded to ~600 W — both SmartShunts must show the current shared and each reading only its own battery; IR-check the SB120 contacts and lugs.
11. **Shutdown automation.** Set the BC-250 `shutdown` at ~15 % SoC, read from the SmartShunt over Bluetooth with `victron-ble`; when cases are chained, act on the lowest SoC among them or the summed Ah (section 3).
12. **Transport prep** (sections 11 and 13): INVERTER OFF, then POWER OFF, then unplug LINK jumpers and PV/AC; each case weighs ~28 kg plus its jumpers (~0.5 kg each), the Mean Well brick rides in the lid; no air travel (UN3480, 1,280 Wh per case).

## 13. Safety and transport

- **No air travel:** 1,280 Wh per case. Shipping is UN3480 Class 9.
- **Before moving cases:** INVERTER OFF, then POWER OFF, then unplug LINK jumpers and PV/AC.
- **Closing POWER:** keep the INVERTER toggle OFF, to limit capacitor inrush.
- **Grounding:** bond each inverter chassis. The Phoenix's neutral floats by default (FJ1).
- **Commissioning:**
  - Test each case alone first.
  - Then test two linked cases. Load one case's inverter to ~600 W and confirm both SmartShunts show the current shared and each reading only its own battery.
  - IR-check the SB120 contacts and lugs.

---

## 14. Open items

1. Tape-measure the Koah 25 x 20 x 12 base and lid depth, then design the plate, baffle and LINK bezels in OpenSCAD.
2. The Victron items and the Koah case have no Amazon buy-box price today. Buy from the alternate retailers listed, or recheck Amazon.
3. Choose a crimper for 2 AWG SB120 contacts, or have the jumpers crimped by a shop.
