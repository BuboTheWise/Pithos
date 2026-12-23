# Pithos peer discovery over a dedicated Ethernet link

**Status:** Deferred. Specification only. **Do not start this before core single-box Pithos bringup is proven on real hardware.** Nothing here is implemented or tested on a BC-250. Tracked as [BACKLOG](../BACKLOG.md) item 53.

**Scope:** N Pithos boxes plugged into one dumb, unmanaged Ethernet switch with **no DHCP server, no router and no internet**. Plugging a box in makes it discoverable by the others, so whichever box runs the Hermes orchestrator (or an Aedifico team) can see it and use its Ollama. This document fixes the v1 assumptions, the addressing and firewall setup, the mDNS advert, the `pithos peers` CLI contract, where Reticulum fits, the orchestrator hook, the non-goals and the acceptance test.

Related: [node roles and discovery (idea)](../ideas/node-roles-and-discovery.md), [wireless mesh (idea)](../ideas/wireless-mesh.md), [CLI-SPEC §2.4 firewall](../CLI-SPEC.md#24-network-exposure-and-firewall), [CLUSTER-1GBE](../CLUSTER-1GBE.md), [CLUSTERS](../CLUSTERS.md), [BACKLOG](../BACKLOG.md) items 13, 41, 51, 52.

---

## 1. Goal and v1 design assumptions

### 1.1 Scenario

> Five Pithos boxes are connected by Ethernet cables to one unmanaged switch. The switch has no DHCP, no router and no internet uplink.

- Each box gets an address by itself, with no configuration.
- Each box finds the others and reads what each one offers (GPU, memory, models, whether it runs Hermes).
- Plugging in a new box adds it to the roster. Unplugging it removes it.
- The box running the Hermes orchestrator (a laptop or a lead Pithos box) reads that roster and sends work to peers.

Two boxes joined by a direct cable (no switch, [CLUSTER-1GBE §A](../CLUSTER-1GBE.md#a-two-nodes-no-switch)) are the same case with N = 2.

### 1.2 Assumptions (v1)

| # | Assumption | Consequence |
|---|---|---|
| A1 | **The Ethernet port is dedicated to the Pithos peer link.** | The peer-link config owns this port. A BC-250 has one gigabit port, so while it is on the peer switch the box is off the household LAN and the internet. That is expected ([CLUSTER-1GBE §A](../CLUSTER-1GBE.md#a-two-nodes-no-switch)). |
| A2 | **No DHCP, no router, no internet.** A DHCP server may still appear. | Addressing uses IPv4 and IPv6 link-local addresses, which need no server. If a DHCP server does answer, its lease is accepted as well and nothing breaks. |
| A3 | **Every node runs Ollama on `0.0.0.0:11434`, serving some model.** | A peer's models are reachable over plain HTTP once its IP is known. |
| A4 | **Trusted local switch: no malice between participants.** | v1 has no pairing, keys, PKI or mTLS. It must work out of the box. Hardening is a later phase (§5.4). |
| A5 | **Every box stays solo-capable.** | Discovery never becomes a dependency. A box with no peers keeps answering locally ([CLUSTERS](../CLUSTERS.md)). |
| A6 | **Boxes advertise; they do not decide.** | No election, no primary chosen by the network, and no peer can change another box's role. Whoever runs a box sets its role by hand ([node roles](../ideas/node-roles-and-discovery.md#who-sets-the-role-decided)). |

### 1.3 Addressing: link-local on the peer port

Pithos's CachyOS install enables **NetworkManager** ([INSTALL](../INSTALL.md)), so v1 configures the peer port through NetworkManager and gives a `systemd-networkd` equivalent for boxes that use it. Only one of them may manage the port.

**NetworkManager (default on Pithos):**

```bash
IF=$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="ethernet"{print $1; exit}')
sudo nmcli connection add type ethernet ifname "$IF" con-name pithos-peer \
    ipv4.method link-local ipv6.method link-local \
    ipv4.never-default yes ipv6.never-default yes
sudo nmcli connection up pithos-peer
```

- `ipv4.method link-local` gives a `169.254.0.0/16` address (RFC 3927) with duplicate-address detection and no DHCP.
- `ipv6.method link-local` keeps the automatic `fe80::/64` address.
- `never-default` keeps the peer link from becoming a default route.

To tolerate a DHCP server (A2) while keeping link-local as the fallback, use `ipv4.method auto` instead. NetworkManager falls back to a link-local address when DHCP gets no answer. **[UNVERIFIED]** on CachyOS; confirm in the acceptance test (§7).

**systemd-networkd (alternative):** `/etc/systemd/network/20-pithos-peer.network`

```ini
[Match]
Name=enp1s0

[Network]
DHCP=yes
LinkLocalAddressing=yes
IPv6AcceptRA=no

[DHCP]
UseDNS=no
UseDomains=no
```

`LinkLocalAddressing=yes` enables both IPv4 and IPv6 link-local addresses. `DHCP=yes` takes a lease only if a server exists. This differs on purpose from the RPC back-channel file in [CLUSTER-1GBE](../CLUSTER-1GBE.md#2-static-ips-and-binding), which uses static `10.250.0.0/24` addresses and `LinkLocalAddressing=no`. A box should use one or the other on the peer port, not both.

Check the result:

```bash
ip -br addr show "$IF"     # expect 169.254.x.x/16 and fe80::.../64
ethtool "$IF" | grep -E 'Speed|Duplex'   # expect 1000Mb/s, Full
```

### 1.4 Ollama binding and firewall

- Ollama listens on `0.0.0.0:11434` (A3), set in the Pithos drop-in `/etc/systemd/system/ollama.service.d/10-pithos.conf` ([CLI-SPEC §2.2](../CLI-SPEC.md#22-phases)).
- The firewall stays on. Pithos uses **ufw** and adds no second ruleset ([CLI-SPEC §2.4](../CLI-SPEC.md#24-network-exposure-and-firewall)). Peer rules carry the comment `pithos-peer` so re-runs can reconcile them without touching other rules.

| Port | Protocol | Allowed from | Why |
|---|---|---|---|
| 5353 | UDP | the peer interface, multicast | mDNS / DNS-SD discovery (Avahi) |
| 11434 | TCP | `169.254.0.0/16` and `fe80::/10` on the peer interface | Ollama API for peers |
| Hermes API/dashboard port (optional, only on boxes that expose Hermes to peers) | TCP | same link-local ranges on the peer interface | Orchestrator-to-worker Hermes, if used |
| 29716, 42671 | UDP | peer interface, only if the optional Reticulum experiment is enabled (§4) | Reticulum `AutoInterface` |

Example (peer mode on):

```bash
sudo ufw allow in on "$IF" proto udp to any port 5353 comment 'pithos-peer'
sudo ufw allow in on "$IF" proto tcp from 169.254.0.0/16 to any port 11434 comment 'pithos-peer'
sudo ufw allow in on "$IF" proto tcp from fe80::/10 to any port 11434 comment 'pithos-peer'
```

Notes:

- Ollama has no authentication. Scoping 11434 to the link-local ranges on the dedicated peer port is the v1 control, the same approach as CLI-SPEC §2.4. If a DHCP server hands out addresses outside `169.254.0.0/16`, those clients are not allowed by these rules; add that subnet explicitly only if it is part of the trusted peer link.
- Single-box defaults do not change. A box that is not in peer mode keeps the CLI-SPEC §2.4 rules.
- `pithos check` should later gain a peer-mode firewall check in the style of check 14 (`firewall`).

---

## 2. v1 discovery plane: link-local IP + Avahi mDNS / DNS-SD

### 2.1 Why this

- Avahi is the standard Linux mDNS responder. It works on link-local addresses with no DNS server.
- Ollama, Hermes and Git already speak HTTP/TCP over IP. Discovery only has to answer "who is there, at which IP, offering what".
- No new runtime, no bridge, no extra daemon beyond Avahi.

### 2.2 Service type and instance name

- Service type: **`_pithos-node._tcp.local`**. The SRV port is the node's Ollama port (`11434`).
- Instance name: `pithos-<node_id>`. **Do not use the OS hostname**, so private hostnames are not broadcast.
- `node_id`: 8 lowercase hex characters, generated once and stored in `/etc/pithos/node-id`. It is random, not derived from hardware serials or MAC addresses.

### 2.3 TXT capability record

| Key | Example | Meaning |
|---|---|---|
| `version` | `1` | Advert schema version. Readers ignore unknown keys. |
| `node_id` | `3f9a1c2e` | Stable random ID (§2.2) |
| `role` | `worker` or `orchestrator` | Set by whoever runs the box. `orchestrator` means this box currently runs the Hermes orchestrator. It is a label, not an election (A6). |
| `gpu` | `bc250` | Short GPU identifier |
| `vram_gb` | `16` | Usable GPU memory, whole GB |
| `ram_gb` | `16` | System memory, whole GB |
| `ollama_port` | `11434` | Ollama port |
| `ollama` | `on` or `off` | `off` covers the "AI off" case: present, but takes no AI work |
| `models` | `qwen3.5:9b,nomic-embed-text:v1.5` | Comma-separated list of models on disk (`ollama list`) |
| `hermes_port` | `0` | Hermes port if exposed to peers, otherwise `0` |
| `skills` | `pithos-music-producer` | Comma-separated list of skills this box can run; may be empty |

Rules:

- Keep the whole TXT record small (target under 400 bytes). If `models` or `skills` does not fit, truncate the list and add `models_truncated=1`; `--probe` (§3.3) then gets the full list from `/api/tags`.
- Put nothing private in the advert: no hostnames, user names, owner details or paths. Anyone on the switch can read mDNS.
- The TXT record is a hint. The live state comes from probing (`/api/tags`, `/api/ps`). This follows the node-roles rule that peers route by advertised capability, not by role name.

### 2.4 Publishing and refreshing

Two options; v1 may start with the static file.

1. **Static Avahi service file**, rewritten when models change: `/etc/avahi/services/pithos-node.service`

   ```xml
   <?xml version="1.0" standalone='no'?>
   <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
   <service-group>
     <name replace-wildcards="no">pithos-3f9a1c2e</name>
     <service>
       <type>_pithos-node._tcp</type>
       <port>11434</port>
       <txt-record>version=1</txt-record>
       <txt-record>node_id=3f9a1c2e</txt-record>
       <txt-record>role=worker</txt-record>
       <txt-record>gpu=bc250</txt-record>
       <txt-record>vram_gb=16</txt-record>
       <txt-record>ram_gb=16</txt-record>
       <txt-record>ollama_port=11434</txt-record>
       <txt-record>ollama=on</txt-record>
       <txt-record>models=qwen3.5:9b</txt-record>
       <txt-record>hermes_port=0</txt-record>
       <txt-record>skills=</txt-record>
     </service>
   </service-group>
   ```

   Avahi reloads changed files in `/etc/avahi/services/` on its own.

2. **Dynamic registration** through the Avahi D-Bus API from a small `pithos-peer-announce.service`, which updates the TXT record in place.

Refresh triggers: Ollama starts or stops, a model is pulled or removed, the role is changed by hand, and a periodic refresh (for example every 5 minutes) as a safety net. `avahi-daemon` must be enabled, and Avahi must be allowed to use the peer interface.

---

## 3. `pithos peers` CLI contract

`pithos peers` is read-only, runs as any user, and never changes another box.

| Command | Output |
|---|---|
| `pithos peers` | Human-readable table: node ID, role, IPv4, GPU, VRAM, models, Ollama state |
| `pithos peers --json` | JSON roster (§3.2) on stdout, nothing else |
| `pithos peers --probe` | Also queries each peer's Ollama and adds live results (§3.3). Combines with `--json`. |
| `pithos peers --timeout <s>` | Browse time; default 3 seconds |

Exit codes: `0` success (an empty roster is success), `2` error (Avahi not running, peer interface down, bad option). Same convention as `pithos check` for script errors ([CLI-SPEC §3](../CLI-SPEC.md#3-pithos-check)).

### 3.1 Discovery steps

1. Browse `_pithos-node._tcp` with `avahi-browse -rptk _pithos-node._tcp` (parsable output) for `--timeout` seconds.
2. Parse each resolved record: instance name, address, port, TXT keys.
3. Drop this box's own record (match `node_id`).
4. Prefer the IPv4 link-local address; keep the IPv6 link-local address as `ipv6`.
5. Sort by `node_id` so output is stable.

### 3.2 JSON roster

```json
{
  "schema": "pithos.peers/1",
  "generated_at": "2026-12-23T14:40:00-08:00",
  "self": { "node_id": "3f9a1c2e", "role": "orchestrator" },
  "peers": [
    {
      "node_id": "a17b04d9",
      "role": "worker",
      "ipv4": "169.254.23.41",
      "ipv6": "fe80::1a2b:3c4d:5e6f:7a8b",
      "gpu": "bc250",
      "vram_gb": 16,
      "ram_gb": 16,
      "ollama": "on",
      "ollama_url": "http://169.254.23.41:11434",
      "models": ["qwen3.5:9b"],
      "models_truncated": false,
      "hermes_port": 0,
      "skills": []
    }
  ]
}
```

The addresses above are documentation examples.

### 3.3 `--probe`

For each peer with `ollama=on`:

- `GET <ollama_url>/api/tags` gives the models on disk. This replaces the TXT `models` list.
- `GET <ollama_url>/api/ps` gives the models currently loaded.
- Record `latency_ms` (round trip of `/api/tags`) and `reachable` (`true`/`false`).
- Per-peer timeout: 2 seconds. One slow peer must not block the roster.

Added fields per peer: `"probe": { "reachable": true, "latency_ms": 1.8, "models": ["..."], "loaded": ["..."] }`.

A peer that advertises but does not answer the probe stays in the roster with `reachable: false`, so the orchestrator can see it and skip it.

---

## 4. Reticulum: where it fits

This section follows an earlier read-only Reticulum assessment (December 2026). Its conclusion: **optional and experiment-only; not a base dependency and not part of the reference setup.**

### 4.1 What Reticulum's `AutoInterface` does natively

- **Zero-infrastructure discovery.** `AutoInterface` finds peers on a local Ethernet segment with IPv6 link-local multicast. It needs no DHCP, no router and no DNS, and works on a dumb switch or a direct cable, as long as Ethernet frames pass between ports.
- **Cryptographic identity.** An address is a hash of a public key (X25519 + Ed25519). Announces are signed, and links are encrypted end to end.
- **Capability announces.** A signed `Announce` can carry application data. The earlier test sent an 80-byte JSON capability blob (`role`, `model`, context size, `awake`) and a listener received it.
- **Many carriers, one stack.** The same destinations work later over Wi-Fi, serial and LoRa radio, with no IP plan. This is Reticulum's real strength for Pithos: the no-cable, no-router, possibly off-grid case.

### 4.2 Where it does not fit v1

- **The data plane is HTTP/TCP/IP.** Ollama (`0.0.0.0:11434`), the Hermes Kanban API and Git all speak HTTP or TCP over IP. Reticulum is not an IP router, so carrying Ollama over it needs a custom bridge (an RNS request handler forwarding to local Ollama, plus a head-side shim).
- **Throughput and overhead on a 1 GbE switch.** The earlier loopback test (one machine, not a BC-250) measured about 8 MB/s at best through one Python core, against roughly 110 MB/s for plain TCP on gigabit. Link setup took about 21-32 ms and path resolution about 0.4 s on loopback. Streaming tokens and moving model files or Git data through that path adds cost for no gain on a switch.
- **Extra dependency and constraints.**
  - Its license is not open source by the OSI/Debian definition (field-of-use conditions). Install it on request from PyPI or the AUR; never vendor it, and keep it out of the base image and offline bundles.
  - It has effectively one maintainer, who has stepped back from public support, and the protocol is still changing. Pin versions if it is ever used.
  - Its private identity keys were observed written world-readable (mode 644) under a normal umask. Run it with `umask 077` and a `0700` config directory.
  - Announces are signed but **not encrypted**: anyone on the segment can read the capability data.
  - `AutoInterface` needs UDP 29716 and 42671 open on the peer interface.
- **On a LAN it adds nothing over mDNS for discovery.** mDNS carries the same capability data with no new dependency.

### 4.3 Verdict: hybrid, Reticulum optional and later

| Layer | v1 | Optional Phase 2 / experiment |
|---|---|---|
| Addressing | IPv4 + IPv6 link-local | unchanged |
| Discovery | Avahi mDNS `_pithos-node._tcp` | Reticulum `AutoInterface` signed `Announce` carrying `node_id`, link-local IPv4, Ollama and Hermes ports |
| Data plane (Ollama, Hermes, Git) | Plain HTTP/TCP over link-local IP | **unchanged**: stays on IP at wire speed |
| Identity / trust | none (trusted switch, A4) | Reticulum identity as the later trust layer |
| Off-grid links (LoRa, radio) | out of scope | Reticulum for short control messages, presence and (later) messaging |

- **v1 uses link-local IP + Avahi/mDNS**, so Ollama and Hermes work at wire speed with nothing extra installed.
- **Reticulum stays an optional Phase 2 discovery, identity and control-plane layer.** It can advertise each node's link-local IP and endpoints through signed announces, add cryptographic identity, and later reach nodes over radio. It does not replace the IP data plane.
- Keep `enable_transport` off by default, and do not enable `rnsd` at boot by default.
- Over LoRa, only short, stateless messages are realistic. A 64k-token context is roughly 250 KB, which takes minutes to tens of minutes per turn at LoRa rates, and Hermes resends its context each turn.

Suggested experiment (after v1 works): on two boxes on the peer switch, announce capabilities with `AutoInterface`, confirm each side learns the other's link-local IP, and record RAM and CPU use. Stop if it is no better than mDNS on the switch, costs more than about 300 MB of RAM, or no one tests a no-infrastructure pair within about 6 months.

---

## 5. Orchestrator and Aedifico integration (minimal v1)

### 5.1 Hook

The box running the Hermes orchestrator (a laptop or a lead Pithos box on the switch) runs:

```bash
pithos peers --probe --json
```

It then has, for each peer: the Ollama base URL (`ollama_url`, and `<ollama_url>/v1` for OpenAI-compatible clients), the models on disk and loaded, GPU and memory, skills, and whether the peer answered.

Example use by an orchestrator or agent:

1. Run `pithos peers --probe --json`.
2. Pick a peer whose `probe.models` contains the model the job needs and whose `ollama` is `on`.
3. Send the job to `<ollama_url>/v1` (or the native `/api/...` endpoints).
4. If no fitting peer answers, run the job locally (A5).

### 5.2 Division of work

- **Pithos** owns addressing, discovery, the advert, the firewall rules and `pithos peers`.
- **Aedifico** (and Hermes orchestrators) own task routing, scheduling and team protocol. They consume the JSON roster; Pithos does not route work.
- The same roster works on a trusted switch with no internet and on a home LAN, because it only depends on mDNS and link-local or LAN addresses.

### 5.3 Orchestrator advert

A box running the orchestrator sets `role=orchestrator` in its advert so peers and people can see which box is coordinating. v1 does not define an orchestrator service or protocol. Advertising a Kanban endpoint is left for later, when Aedifico defines what workers need.

### 5.4 Later hardening (not v1)

Because v1 assumes a trusted switch (A4), these are deferred:

- Pairing or approval of new peers (`pithos peers approve <node_id>`), pinned keys or a shared cluster key.
- mTLS or an authenticating proxy in front of Ollama, since Ollama has no authentication.
- Signed capability adverts (for example Reticulum announces, §4.3).
- Separate rules for shared or community networks. On an open LAN the earlier node-roles note stands: do not send prompts to a node you have not accepted.

---

## 6. v1 non-goals

Out of scope for the current core features:

- Peer-to-peer messaging (LXMF, chat).
- Shared file or data sync, and distributed storage.
- Multi-box `llama.cpp` RPC tensor or layer splitting, which stays in M4 (BACKLOG items 13, 14, 19).
- Zero-trust pairing, cryptographic identity or mTLS (§5.4).
- Task routing and scheduling (Aedifico).
- Automatic role election or changing another box's role (A6).
- Wi-Fi or radio discovery.

The discovery substrate (a stable `node_id`, a capability advert, and a known peer IP) is enough for those features to be added later without changing v1.

---

## 7. Acceptance test: dumb switch, no DHCP, no router, no internet

Setup: two Pithos boxes (repeat with five), one unmanaged gigabit switch, Ethernet cables only. No DHCP server, no router, no internet uplink. Both boxes have peer mode configured (§1.3, §1.4, §2.4).

| # | Step | Pass condition |
|---|---|---|
| P1 | Plug both boxes into the switch and wait about 10 seconds | Each box shows a `169.254.x.x/16` and an `fe80::/64` address on the peer port; link is 1000 Mb/s full duplex |
| P2 | `ping` the other box's `169.254.x.x` | Replies |
| P3 | `avahi-browse -rptk _pithos-node._tcp` | The other box's `pithos-<node_id>` record appears with its TXT keys; the instance name is not the OS hostname |
| P4 | `pithos peers` | Table lists the other box |
| P5 | `pithos peers --json` | Valid JSON per §3.2, the other box listed, own `node_id` not in `peers` |
| P6 | `pithos peers --probe --json` | `probe.reachable: true`, `probe.models` matches the other box's `ollama list` |
| P7 | `curl http://<peer-ip>:11434/api/tags` | HTTP 200 with the model list |
| P8 | `curl http://<peer-ip>:11434/api/generate` with a small prompt | A completion comes back from the peer's model |
| P9 | Pull or remove a model on one box | The other box sees the updated `models` list within one refresh interval |
| P10 | Unplug one box | It disappears from `pithos peers` after the mDNS goodbye or record expiry; the remaining box still answers locally |
| P11 | Plug it back in | It reappears without manual steps |
| P12 | Connect a DHCP server to the switch (optional tolerance check) | Boxes keep working; discovery still lists peers |
| P13 | From a port that is not on the peer link, or from an address outside the link-local ranges | Port 11434 is not reachable (ufw) |
| P14 | Five boxes on the switch | Each box's `pithos peers --json` lists the other four |
| P15 | Reboot a box | Peer mode, advert and firewall rules come back without manual steps |

Record results in a hardware report. Mark anything not run as untested.

---

## 8. Node profiles and non-BC-250 laptops (`pithos install --profile auto|bc250|workstation|client`)

**Status:** Deferred and additive, post-M1. The M1 single-box BC-250 bringup (#126, #115) stays the primary Iteration 1 path and is unchanged by this section. The `workstation` and `client` profiles are later additions on top of it.

Every machine that runs Hermes is in some sense its own "Pithos": it may run alone, or it may have other boxes to use. Today `pithos install` assumes BC-250 hardware: phase 0 exits 2 when no BC-250 GPU (AMD Cyan Skillfish, `gfx1013`) is found ([CLI-SPEC §2.2](../CLI-SPEC.md#22-phases)). A non-BC-250 laptop or desktop that wants to find, orchestrate or later bond with a Pithos cluster therefore needs a profile that installs only the parts it needs. One intelligent `pithos install` picks the right profile.

### 8.1 Profile selection

`pithos install --profile auto|bc250|workstation|client`. The default is `auto`.

| Detected hardware | Profile |
|---|---|
| AMD `gfx1013` GPU / BC-250 board signature (the existing phase 0 check) | `bc250` |
| Discrete CUDA or ROCm GPU in a desktop or workstation, no BC-250 signature | `workstation` |
| Any other laptop or desktop (integrated graphics only, or no usable compute GPU) | `client` |

- `--profile` always overrides detection. `--profile laptop` is accepted as an alias for `client`.
- `auto` prints the detected profile and the reason before doing anything; `--dry-run` lists, per step, what the chosen profile would install and what it would skip.
- An unknown profile name exits 2.

### 8.2 What each profile installs and skips

| | **`bc250`** (full appliance) | **`workstation`** (GPU worker) | **`client`** (laptop / orchestrator companion) |
|---|---|---|---|
| Phases 0-8 of the BC-250 install | **Installs** all of them | Skips | Skips |
| BC-250 kernel params, TTM files, GTT 15466 MiB | Installs | **Skips** | **Skips** |
| GPU governor (700 mV safe-point floor), CPU ACPI fix | Installs | **Skips** | **Skips** |
| 16 GiB swapfile | Installs | **Skips** | **Skips** |
| `ollama-vulkan` and model pulls | Installs | Skips (uses the machine's existing CUDA/ROCm Ollama if present) | Skips |
| N.O.M.A.D. | Installs | Skips | Skips |
| Hermes | Installs and configures (phase 7) | Installs the Hermes Pithos skill only; never modifies an existing Hermes checkout | Installs the Hermes Pithos skill into `~/.hermes/skills/` only; never modifies an existing Hermes checkout |
| `bin/pithos` CLI (`pithos peers`, later `pithos bond` / `unbond` / `trust`) | Installs | Installs | Installs |
| Dedicated Ethernet peer-port link-local profile (`pithos-peer`, §1.3) | Installs | **Skips** overwriting any NIC; may add `pithos-peer` only on a port the owner names | **Skips** all NIC changes; never overwrites laptop Wi-Fi or Ethernet NetworkManager profiles |
| `pithos-peer-announce` (Avahi `_pithos-node._tcp`, §2) | Installs | Optional; advertises its CUDA/ROCm GPU, VRAM and models on the existing LAN, tailnet, or a named peer port | Browse only (Avahi client, non-invasive); does not advertise unless the owner opts in |
| ufw peer rules | Adds interface-scoped rules (§1.4) | Does not change host firewall rules unless the owner enables announcing | **No host firewall changes** |
| Local Ollama | Required | Optional check | Optional check (reports whether a local Ollama answers; installs nothing) |

### 8.3 `client` details

- A client reaches Pithos nodes either by plugging into a Pithos dumb switch (often through a USB Ethernet adapter; Realtek-based adapters are fine) or over an existing LAN or Tailscale/Headscale network. On a dumb switch the adapter gets a link-local address by itself, because NetworkManager falls back to a link-local address when DHCP gets no answer (the behaviour P12 checks); the client profile does not need to write a profile for it.
- mDNS over a routed LAN or a tailnet does not cross routers. On those networks `pithos peers` should also accept a static list of peer addresses in the client's own config (for example `~/.config/pithos/peers.conf`, placeholder path under `/home/<user>`) so the roster still works. The exact format is open (§9).
- The client profile never touches BC-250 kernel params, the GPU governor, swap, bootloader entries or host networking.
- `pithos uninstall` on a client removes only what the client profile installed.
- Bonding a client into a zero-trust Reticulum mesh is covered in [PITHOS-MESH-TRUST-SPEC §4.4](PITHOS-MESH-TRUST-SPEC.md#44-client-laptop--orchestrator-nodes-as-first-class-peers).

---

## 9. Open questions

- Exact expiry time for an unplugged peer (mDNS TTL and cache behaviour on Avahi defaults). Measure in P10.
- Whether `ipv4.method auto` with link-local fallback behaves as expected on CachyOS (P12).
- Whether Avahi and `nss-mdns` are installed by default on the Pithos CachyOS install, or must be added by the installer.
- Whether laptops used as orchestrators have an Ethernet port, or need a USB Ethernet adapter (Realtek-based adapters are fine).
- Whether Hermes on worker boxes should be reachable by the orchestrator at all in v1, or only Ollama.
