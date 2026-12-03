# Idea: Pithos nodes that detect each other and their roles

> **Status: idea under development.** Untested. Not a project yet. Not part of the supported Pithos build. Open questions remain for discovery, trust and failure handling. Nothing on this page is an implementation, a protocol spec, or a claim that any of this works on a BC-250.

Working title: **Pithos nodes that detect each other and their roles.**

Pithos boxes on the same LAN would **find each other**, **advertise what they can do right now**, and let Hermes and N.O.M.A.D. **send work to a fitting node**, with **local fallback** if nobody answers. RPC pooling is not the point. Independent boxes stay complete on their own (see [CLUSTERS.md](../CLUSTERS.md)). Roles add options on top.

This sits next to the efficiency list in [ROADMAP.md](../ROADMAP.md#efficiency-work) (item 5 / backlog 41): roles over the LAN instead of RPC, plus a precomputed Qdrant snapshot that one node can hold for others to copy.

## Why roles, not a pooled model

On BC-250 boards, a model that fits one box generally runs fastest on one box. Published third-party reports (not Pithos tests) show a dense 8B losing about 30% generation speed when split over two boards, and three boards on gigabit slower than two for a large MoE. Pooling is for **capacity**. Roles are for **not making the interactive box also carry the large model, or any model, when that work belongs elsewhere**.

A single box with no peers must still answer locally.

## Starting roles

These three names are the **starting set**. They are still an untested idea, not a shipped feature.

| Role | What it is |
|---|---|
| **General Purpose** | The interactive Pithos box: lid, keyboard, Hermes and N.O.M.A.D. as a person uses them. Runs the tested default **9B** (`qwen3.5:9b`). This is the box you sit at. |
| **Headless** | A fully headless node with no desktop. Runs the tested larger model **Qwen3.6-35B-A3B UD-IQ2_M** and **serves the network**. Other boxes call it; it is not the clamshell you type at. |
| **AI off** (optional) | Ollama is **disabled**. The node is dedicated to gaming or other non-AI work. It **still advertises itself** on the LAN so peers know it is there, **offers no AI work**, and **frees all memory** that a model would have used. |

The tested table in [MODELS.md](../MODELS.md) is unchanged: General Purpose is the 9B in any mode; Headless is the 35B-A3B in headless server mode only. Routing work by these roles has not been tested.

### Who sets the role (decided)

**Whoever runs the box sets its role manually**, the same way they pick GUI or headless today (`pithos toggle`). The exact control (a toggle, an installer flag, a file) is not designed yet; the rule is.

The software **adds intelligence around that choice**. It does not replace it:

- Each box **advertises** the role that was set, plus its capabilities (RAM, model loaded, measured tok/s, power / solar state).
- Other boxes **route work by those advertised roles**, with **local fallback** if the fitting peer is missing.
- The software may **suggest** a role (for example from RAM, measured speed, or power state). A suggestion is a hint on the box, not a change. **It never applies a role, or switches away from one, unless the person who runs the box does that by hand.**

There is no automatic election, no primary chosen by the network, and no peer that can retarget another box.

### Later possibilities (not the starting set)

Other jobs can wait until the three roles above are even worth testing:

- Embeddings, indexing, summaries (`nomic-embed-text`, library indexing, compression summaries) as a dedicated background role.
- An Aedifico weekly pass on a background node.
- A Qdrant snapshot holder that neighbors can copy from.

Do not invent those as part of v1 of this idea.

## What is not decided

These are discussion points. Do not treat any of them as chosen. The **names** of the starting roles, and the rule that a person sets a role by hand, are decided. Discovery, trust, the advert JSON, and failure handling are not.

### Discovery via mDNS / Avahi (`_pithos._tcp` TXT records)

- Browse the LAN with mDNS (Avahi on CachyOS) under a service type such as `_pithos._tcp`.
- TXT records could carry a short capability blob (or a URL to one).
- Open: service name, how much to put in TXT vs HTTP, what happens on a LAN with no multicast, and whether a USB Wi-Fi AP in front of a box is in scope (the board has no onboard Wi-Fi; see roadmap gap 2).
- A gigabit **direct cable** between two boards (see [CLUSTER-1GBE.md](../CLUSTER-1GBE.md)) takes those ports **off the household LAN**. Roles want the ordinary LAN or a switch, not that cable. The cable stays an RPC experiment.

### Trust: signed or pinned peer keys, or a pairing code

- **Ollama has no authentication.** The repo already treats the firewall and bind address as the control. An open LAN is not a trusted LAN.
- Open: pairing code on first sight, pinned public keys, or both. Who signs the capability blob. What a box does when it sees an unknown `_pithos._tcp` advert. Whether WireGuard or a reverse proxy is in front of every peer (same question as other add-ons).
- Default should be: **do not send prompts to a node you have not paired**. Local fallback if pairing is missing.

### Capability advertisement schema (JSON)

Fields people will want, not a spec:

- Role: **General Purpose**, **Headless**, or **AI off** (later: extra capability flags, not new default roles)
- RAM / free headroom (or "this model fits"). **AI off** reports that no model is loaded and that memory is free for other work.
- Model loaded (name, quant, context length): `qwen3.5:9b` on General Purpose, `hf.co/unsloth/Qwen3.6-35B-A3B-GGUF:UD-IQ2_M` on Headless, none on AI off
- Measured tok/s (prefill and generate, with the depth they were measured at — empty until [item 35](../BACKLOG.md) has numbers)
- Power state and solar status (awake, idle watts if known, Elpis state of charge / charging if present)
- API base URL and which APIs (Ollama, OpenAI-compatible). **AI off** advertises presence and no AI endpoint.

Open: required vs optional fields, units, how stale a tok/s figure is allowed to be, and whether advertising a model implies it is warm.

### Health and heartbeat

- Open: how often a node refreshes its advert, who notices a dead peer (mDNS goodbye vs HTTP probe), and what "healthy" means (Ollama up, disk free, temperature). **AI off** is healthy without Ollama.
- A sleeping node is not the same as a crashed node (see failure modes).

### Power-aware scheduling

- Heavy work (indexing, snapshot restore, model pulls, later Aedifico) when solar is plentiful or the pack is charging; never delay the user's question on the General Purpose box.
- Open: who reads Elpis state, what "plentiful" means, and the fail-open rule if the meter is missing (backlog item 47: default to "run" so jobs are not silently starved).
- Sleep / Wake-on-LAN to park a Headless node are **unproven on this board**. Do not design around them.

### Privacy defaults

- Prompts and retrieved library text must not wander to a peer the user did not choose.
- Open: log what left the box, whether embeddings of private notes ever leave, and a default of "General Purpose stays the interactive home; Headless is called only for work the 9B should not do."
- **AI off** must never receive prompts.
- Community pooling (below) makes this sharper: a neighbour's box is not your box.

### Failure modes: node sleeps, two boxes with the same role

- **General Purpose must keep working** if Headless disappears: local 9B fallback is mandatory. Do not stall the person at the keyboard waiting for the large model.
- **AI off** is never a fallback for AI work. Peers that only see AI-off nodes have no remote model.
- Open: timeouts, whether a Headless call retries locally on the 9B, and what the user sees ("large model unreachable; answering on this box").
- Two General Purpose boxes on one LAN is allowed: both advertise the 9B, because each person set that role on their own box. Neither is "the" chat node. Two Headless boxes is the same idea for the 35B. Work can go to either advertised peer; if both are gone, fall back locally. The network does not pick a winner.
- A Headless node that sleeps to save watts looks dead. Until sleep is proven, treat "off" as "not in the pool."

### How it generalizes to communities pooling

- A household pair (General Purpose + Headless, with an optional AI-off box) is the smallest case. A hall or neighbourhood is the same three roles with more peers and less trust.
- Open: does discovery stay on a dedicated VLAN, do communities pin a roster instead of browsing mDNS, and how a visitor box joins for a day and leaves without breaking anyone's solo setup ([CLUSTERS.md](../CLUSTERS.md): leaving is always allowed).
- Snapshot sharing (copy a Qdrant snapshot, copy models) fits the mission and does not need live routing. Live routing across untrusted peers needs pairing first.
- Mixed hardware (laptops, old GPUs, BC-250) should speak the same OpenAI-compatible HTTP contract (roadmap gap 3). RPC stays between identical llama.cpp builds.

## What this is not

- Not a replacement for the single-box product. One General Purpose box with no peers is still the whole product.
- Not llama.cpp RPC, not a faster pooled 35B, not a new project.
- Not an excuse to skip measuring this box (prefill at depth, warm vs cold, wall watts).
- Not a claim that mDNS, pairing, or these roles already exist in Pithos.
- Not a system that elects or silently changes a box's role. Suggestions only; the person who runs the box always sets it.

## Related

- [ROADMAP efficiency work](../ROADMAP.md#efficiency-work) and [BACKLOG](../BACKLOG.md) items 35–52 (41 is this idea).
- [CLUSTERS.md](../CLUSTERS.md) (untested cluster theory).
- [CLUSTER-1GBE.md](../CLUSTER-1GBE.md) (plain gigabit; the direct cable is the wrong path for roles).
- [CREDITS.md](../CREDITS.md) (N.O.M.A.D. is the knowledge layer; snapshot restore needs an upstream conversation).
- [MODELS.md](../MODELS.md) tested table (unchanged): 9B default, 35B-A3B headless-only.
