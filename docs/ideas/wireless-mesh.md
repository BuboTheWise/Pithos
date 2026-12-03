# Idea: infrastructure-free wireless mesh between Pithos boxes

> **Status: idea under development.** Untested. Not a project yet. **Not** part of the supported Pithos build, and **not** the reference setup. Wired Ethernet remains the reference path: a direct Cat6 cable for two nodes, a 1GbE switch for three or more ([CLUSTER-1GBE.md](../CLUSTER-1GBE.md)). Nothing on this page is a measurement on a BC-250.

Working title: **Infrastructure-free wireless mesh between Pithos boxes.**

Boxes that **find and join each other** with **no router, no ISP and no administrator** fits the project's empowerment goal. The value is that idea: neighbours can pool without asking a carrier or a hall IT desk. This page is one way that *might* work on Linux. **If this exact technology is never used, the idea still stands.** Ordinary bridged access points (or a cheap travel router in AP mode) are the simpler fallback when someone is willing to run a small AP.

The BC-250 has **no onboard Wi-Fi**. Any wireless path needs an adapter whose driver actually supports the mode you pick. Check the stick in your hand; do not buy from a product name on this page.

## Why not for the 35B worker

The [reference topology](node-roles-and-discovery.md#reference-topology-current-plan) sends whole jobs from a General Purpose head to a headless 35B worker over **plain TCP Ollama** (port 11434). That traffic wants a stable, full-duplex, dedicated link.

Wi-Fi mesh is **half duplex** and **shares airtime**. Typical one-hop useful throughput on a decent 802.11n/ac link is often in the **100–400 Mbit/s** range, and a single-radio mesh **roughly halves** that again for each extra hop (the relay cannot send and receive at once on the same channel). Latency is variable. Those figures are **typical of published mesh/Wi-Fi experience, not measured on Pithos.** They sit **below** the board's **1 GbE** port.

So: **bad fit** for a 35B worker returning long generations, versus direct Cat6 or a switch. Use wireless when a cable cannot exist (another building, Elpis in a field, a community with no ISP). Keep the worker on copper when you can.

## Two Linux options (and one point-to-point note)

### 1990s ad-hoc: IBSS

IBSS (Independent Basic Service Set, "ad-hoc") is still in Linux: a shared SSID, **no access point**, every station talks to stations it can hear. Kernel docs: [wireless modes](https://wireless.docs.kernel.org/en/latest/en/users/documentation/modes.html), [iw VIF / IBSS](https://wireless.docs.kernel.org/en/latest/en/users/documentation/iw/vif.html).

Limits that matter here:

- **Flat.** There is **no inherent multi-hop routing**. A talks to B, B to C; A does not reach C unless you add routes yourself.
- **Weak or fiddly security.** `iw` can join an IBSS with no encryption, or old WEP-style keys. wpa_supplicant can do WPA2-PSK on IBSS (`mode=1`, `proto=RSN`); that is still a shared passphrase, not SAE mesh. Open IBSS is not acceptable for a Pithos LAN.
- **Patchy drivers.** The kernel [driver table](https://wireless.docs.kernel.org/en/latest/en/users/drivers.html) lists IBSS per driver; many chips that work as a station do not do IBSS well.

Useful as a two-node experiment. Not the mesh to plan a neighbourhood on.

### Modern: 802.11s, then batman-adv

**802.11s** is the Wi-Fi mesh amendment. It is **native in Linux mac80211**: create a **mesh point** interface, join a mesh ID, and peers with the same ID and channel form links. Kernel docs: [iw mesh](https://wireless.docs.kernel.org/en/latest/en/users/documentation/iw.html), [VIF mesh point](https://wireless.docs.kernel.org/en/latest/en/users/documentation/iw/vif.html). 802.11s can forward through a middle node (unlike IBSS).

**SAE** (WPA3-Personal style authentication for mesh) is the way to keep the mesh from being an open SSID. **`iw` cannot do SAE.** Bring the mesh up with **wpa_supplicant** (`mode=5`, `key_mgmt=SAE`). That is what the [ath10k mesh page](https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k/mesh.html) documents: `iw` for an open mesh (do not use that on Pithos), wpa_supplicant for SAE.

**batman-adv** is a **layer-2** routing protocol in the Linux kernel. It presents a `bat0` that looks like one switch spanning every node, over Wi-Fi or Ethernet. Kernel docs: [batman-adv](https://docs.kernel.org/networking/batman-adv.html). Common practice is 802.11s for the radio link (peering, SAE) and batman-adv for multi-hop, with 802.11s forwarding turned off (`mesh_fwding 0`) so the two routing planes do not fight. That combination is **untested on Pithos**.

### Point-to-point: Wi-Fi Direct

**Wi-Fi Direct (P2P)** is a different thing: two devices negotiate a group, one becomes group owner. Linux support is in wpa_supplicant over nl80211 ([P2P howto](https://wireless.docs.kernel.org/en/latest/en/developers/p2p/howto.html)). It is a **pair**, not a neighbourhood mesh. Worth knowing as a two-box spare; it does not replace 802.11s for three or more nodes.

## Hardware: check the adapter, do not trust a product name

Mesh (or IBSS) needs the **chip and driver** to advertise that interface mode. The kernel [driver table](https://wireless.docs.kernel.org/en/latest/en/users/drivers.html) (read 2026-12-03) is the source for the families below. **Note (6) on that table means "only some devices."** Driver source listing a mode is not a retail-dongle guarantee.

| Driver family | Mesh point (802.11s) | IBSS | Source |
|---|---|---|---|
| **ath9k** / **ath9k_htc** | yes | yes | kernel driver table |
| **ath10k** | yes (some devices) | yes (some devices) | kernel driver table, note 6 |
| **mt76** | yes | yes | kernel driver table |
| **iwlwifi** (Intel) | **no** | yes | kernel driver table |
| **Many Realtek** (rtl8187, rtl8xxxu, rtw88, …) | **no** or unknown | mixed | kernel driver table (rtl8187 mesh **no**; others unknown/`?`). rtw88 advertised mesh point during development and **removed** it in 2024 because it did not work (linux-wireless) |

**Do not pick an Amazon title from this page.** Plug the adapter in and read what **this kernel** says:

```fish
# Look for "mesh point" and "IBSS" under Supported interface modes
iw list
# or a short extract:
iw list | rg -A 12 'Supported interface modes'
```

If `mesh point` is missing, 802.11s will not come up on that stick. If `IBSS` is missing, ad-hoc will not. Station-only chips are common. Also read **valid interface combinations** in the same `iw list` dump (see below).

## One USB adapter per box (the practical constraint)

Each Pithos box, as built today, has **one USB Wi-Fi adapter** in this idea (the board has no onboard radio; a first stick is already extra hardware). That is **one radio**.

With **one radio** a box **cannot** be a mesh node and also serve a client network or hotspot **cleanly**:

- One radio on **one channel** shares airtime between **receiving** from a neighbour and **forwarding** (or talking to a phone/laptop). That **cuts throughput again at each hop**, on top of the half-duplex hit already in the table below.
- A mesh backhaul and a hotspot on the same radio compete for the same air. It is possible on some drivers; it is not a good client experience.

A **second adapter per box** is the **suggested upgrade for any mesh experiment** (idea note only — **not** a line in the supported [HARDWARE.md](../HARDWARE.md) BOM). Then:

- Radio A carries the **mesh backhaul** on a **dedicated channel**, ideally **5 GHz**.
- Radio B **serves clients or a hotspot** (2.4 GHz is fine for phones).

Two radios make this much easier. Check both sticks with `iw list`. Do not invent a model number here.

Some drivers advertise **concurrent** mesh plus AP or station on **one** adapter. Builders must check `iw list` for **valid interface combinations** (kernel VIF docs: [mac80211 vif](https://wireless.docs.kernel.org/en/latest/en/users/documentation/iw/vif.html)). Typical print looks like `#{ managed } <= 1, #{ AP, mesh point } <= 1, … #channels <= 1`. If `#channels <= 1`, both faces **share one channel and one airtime budget**. That **works, but it is slow**. Treat it as a lab trick, not a plan for a hall full of phones.

```fish
iw list | rg -A 20 'valid interface combinations'
```

### Temporary second adapter

The box is meant to be **flexible**. For a mesh session, plug in a **second USB Wi-Fi adapter**, use it, then **unplug it**. That is not a permanent hardware change and **not** a BOM line.

- The **second radio** carries the **mesh backhaul**, ideally on **5 GHz**.
- The **first adapter** (the stick already doing station, hotspot, or nothing — the board has no onboard Wi-Fi) **keeps its normal role**. Do not rebuild that interface to join the mesh.
- Names below (`wlan1`, `phy1`, `mesh0`) are **examples**. Discover the real ones after you plug in: `iw dev` and `iw phy`. **Untested on Pithos.**

Bring the mesh up only in memory for this session (no systemd enable, no NetworkManager connection that survives reboot):

```fish
# after plugging in: which phy/dev appeared?
iw phy
iw dev

# example: new phy is phy1 — create a mesh point on THAT phy only
sudo iw phy phy1 interface add mesh0 type mp
# then SAE wpa_supplicant on mesh0 as in test §2, address on mesh0 (or bat0)
# leave wlan0 / phy0 alone
```

Tear down **before** unplugging so the rest of the node's networking stays intact:

```fish
# stop only the mesh supplicant (pid/interface you started — not the box's normal Wi-Fi)
sudo pkill -f 'wpa_supplicant -i mesh0'
sudo ip addr flush dev mesh0
# if you attached batman-adv for this session:
# sudo ip link set mesh0 nomaster
# sudo ip link delete bat0
sudo ip link set mesh0 down
sudo iw dev mesh0 del
# now unplug the second stick
iw dev   # phy1 / extra wlan should be gone; first adapter unchanged
```

**Hot-unplug must not break the node.** Mesh must **not** be persistent by default: no `systemctl enable` for the mesh wpa_supplicant, no installer drop-in that assumes the second stick is always there. If someone yanks the adapter, the kernel should drop that phy; the first adapter, Ethernet, Ollama and Hermes stay up. If a daemon was bound only to `mesh0`, it should fail that path and **local-fallback**, not hang the box.

[Node roles and discovery](node-roles-and-discovery.md) should treat the mesh link as an **optional advertised capability** that **appears when the session is up and disappears when it is torn down** (or the stick is gone). Peers route on live capability, not on a role name that still says "mesh" after the radio left.

## Performance (typical, not Pithos)

| Fact | What to take from it |
|---|---|
| Half duplex, one channel | A relay hop costs about **half** the airtime of a one-hop link, before contention. |
| One radio doing mesh + clients | Receive and forward (or hotspot) **share the same airtime again**. Worse than mesh-only. |
| Two radios (suggested) | Backhaul on one channel (ideally 5 GHz), clients on the other. Still wireless, still below 1GbE, but the hops do not also pay for the hotspot. |
| Shared medium | Neighbours, DFS, and the 2.4 GHz mess all steal time. Latency jumps. |
| Typical useful one-hop | Roughly **100–400 Mbit/s** on 802.11n/ac class radios in the real world — **not** the PHY sticker, **not** measured here. |
| vs BC-250 1GbE | Copper wins for the 35B worker. Wireless is for when copper cannot run. |

## Where it might fit

- A second building or a tent with **no cable** to the first box.
- **Elpis** field nodes that should join without plugging into a house router.
- Community pooling **without an ISP** and without someone running a DHCP empire.

When an AP is acceptable, **bridged access points** (or one travel router) are less work than 802.11s + batman-adv. Use the mesh idea when the point is that **there is no infrastructure**.

## Protocol layer: Reticulum

**Idea only. Untested on Pithos. Not a partnership, endorsement, or a plan to vendor this stack into the repo.**

[Reticulum](https://reticulum.network/) is a cryptography-based networking stack for local and wide-area networks that is meant to keep working at very high latency and very low bandwidth. It is a **complete stack**: it does not need IP, but it can ride on IP (TCP or UDP). No kernel module is required; the reference implementation ([Reticulum Network Stack / RNS](https://github.com/markqvist/Reticulum/), Python, PyPI package [`rns` 1.6.2](https://pypi.org/project/rns/)) runs in userland. The protocol was dedicated to the public domain in 2016; the **reference implementation** is the spec. Manual: [What is Reticulum?](https://reticulum.network/manual/whatis.html), [Getting Started](https://reticulum.network/manual/gettingstartedfast.html), [Interfaces](https://reticulum.network/manual/interfaces.html).

It is **transport-agnostic**: the same destinations work over Ethernet, Wi-Fi, LoRa, packet radio, serial, or a tunnel. That is the interesting part for this page. 802.11s and batman-adv (above) are still the Linux **radio/LAN** idea. RNS would sit **on top** as an optional protocol for presence, small messages, capability adverts, and **prompt/response text** when a cable cannot exist.

### Addressing and encryption (from the current manual)

Verified on [reticulum.network](https://reticulum.network/) and [whatis](https://reticulum.network/manual/whatis.html) / [Building Networks](https://reticulum.network/manual/networks.html):

- **No central address authority.** Anyone can create destinations. Destinations are 16-byte (128-bit) hashes, bound to an identity's public key, not to a location.
- **No source addresses** on packets. Unencrypted links and unencrypted packets to destinations are not a thing: destinations drop unencrypted packets.
- Identity keys are **512-bit Curve25519 keysets** (X25519 + Ed25519). Encrypted tokens use ephemeral ECDH on Curve25519, **AES-256-CBC**, HMAC-SHA256. Forward secrecy is the default for links.
- Link setup is **3 packets / 297 bytes**; keeping a link open is quoted at **0.44 bit/s**.

### Interfaces (current manual)

From [Configuring Interfaces](https://reticulum.network/manual/interfaces.html) (checked 2026-12-03). Types, not a shopping list:

| Type | Carrier |
|---|---|
| `AutoInterface` | Local Ethernet / Wi-Fi. Peer discovery over IPv6 link-local, payload over UDP. **No DHCP/router required.** Default config uses this. Firewall: UDP **29716** and **42671**. |
| `TCPServerInterface` / `TCPClientInterface` | TCP over IPv4/IPv6 (including over the Internet). |
| `BackboneInterface` | Fast listener/client, Linux and Android; compatible with the TCP types. The manual shows it over a Yggdrasil tun as well. |
| `UDPInterface` | UDP over IP. |
| `I2PInterface` | [I2P](https://geti2p.net/); needs an I2P daemon next to `rnsd`. |
| `RNodeInterface` / `RNodeMultiInterface` | LoRa via [RNode](https://reticulum.network/manual/hardware.html). Extra radio, **not** a Pithos BOM line. |
| `KISSInterface` / `AX25KISSInterface` | Packet-radio TNCs in KISS mode, including AX.25. |
| `SerialInterface` | Raw serial. |
| `PipeInterface` | stdio / external programs. |
| Custom Python interface modules | Anything else you write. |

Install (official): `pip install rns`. First run writes a default config at `~/.reticulum/config`. `rnsd --exampleconfig` dumps a commented template. Daemon: `rnsd`. Interface status: `rnstatus` (the manual's `ifconfig`-like tool; it prints **Peers** on AutoInterface). File copy: `rncp`. Prefer a **venv** on Pithos so this never becomes a system package.

### How a Pithos box could use it

Optional layer. The box must still work with RNS uninstalled.

- **Presence and pairing.** Announce a destination; peers learn a hash, not a DHCP name.
- **Capability advertisement.** Same idea as [node-roles](node-roles-and-discovery.md): route on **live capability**, not a role name. An RNS path is an **optional advertised capability** that **appears while `rnsd` and an interface are up, and disappears when they are not** (same rule as the temporary second Wi-Fi stick).
- **Small messages.** Status, “I am awake”, short notices. Fits LoRa and packet radio.
- **Prompt/response worker pattern** (see below). Carry **prompt text** and **reply text** between a head and a worker. Ollama stays local to the worker; RNS does not replace TCP 11434 on Cat6.
- **Not the path for bulk.** Model files, embedding dumps, and Qdrant snapshots **can** move (`rncp` exists) but belong on **Wi-Fi / Ethernet / Cat6**. Index/snapshot **sync over LoRa is a bad idea**; see the time table.

Do not enable `rnsd` as a boot service by default. Same hot-unplug rule as the temporary adapter: yanking a LoRa stick or a mesh iface must not take down Ethernet, the first Wi-Fi stick, Ollama, or Hermes.

### Prompt/response, not a streamed Ollama pipe

Sending **prompt text** and getting **reply text** back over RNS is probably fine. The positives (encrypted destinations, no central infra, the same app over Wi-Fi *or* LoRa) are the point. Soften the old instinct that “inference cannot touch a slow link.”

**Pattern (idea):**

1. Head (General Purpose, Hermes) already has the conversation. It sends the **prompt bytes** (typically a few KiB of text) to a worker destination.
2. Worker runs Ollama **on the box** (`stream: false`), waits for the **full reply**, sends the reply bytes back on the same link.
3. Head prints the reply. Local fallback if the destination does not answer.

That is **request/response**, not live token streaming, and not exposing port 11434 on the slow radio. The [reference topology](node-roles-and-discovery.md#reference-topology-current-plan) **fast path** is still **plain TCP Ollama on Cat6**. Use RNS when that path does not exist (field node, no cable, optional LoRa hop).

**Better on Wi-Fi/Ethernet / Cat6:** streaming long output token-by-token, bulk embeddings, model files, Qdrant snapshots.

### Bandwidth reality (published rates → time estimates)

**Not measured on Pithos.** Times below are **payload-only**: `size × 8 / bitrate`. They ignore RNS framing, retries, hops, contention, LoRa duty-cycle, and generation time on the GPU. Treat them as **order-of-magnitude**, then measure (§7).

Published numbers (RNS 1.6.2 manual / site, checked 2026-12-03):

- Usable performance envelope: about **150 bit/s to 1200 Mbit/s** ([Get Started](https://reticulum.network/start.html)).
- Medium floor: greater than **5 bit/s**, MTU **500 bytes** ([whatis](https://reticulum.network/manual/whatis.html)).
- Example `rnstatus` rates in the manual: `RNodeInterface` **1.30 kbps**, `AutoInterface` **10.00 Mbps**, shared instance **1.00 Gbps** ([using](https://reticulum.network/manual/using.html)).
- Documented RNode example: bandwidth **125 kHz**, spreading factor **8**, coding rate **5** (4/5) ([interfaces](https://reticulum.network/manual/interfaces.html)). LoRa PHY bitrate from those three, using the usual Semtech formula `SF * BW / 2^SF * 4/(4+CR)` with `CR = 1` for coding rate 4/5: **3.125 kbps**. That is a **calculation from the example parameters**, not a Pithos measurement, and it is **not** claimed to be the same radio as the 1.30 kbps `rnstatus` example.

Chosen sizes (typical text, not captures): **2 KiB prompt**, **4 KiB reply**, **16 KiB long reply**, **100 MiB** snapshot (bulk).

| Payload | RNode example 1.30 kbps | LoRa PHY 3.125 kbps (calc.) | Envelope low 150 bit/s | AutoInterface example 10 Mbps |
|---|---|---|---|---|
| 2 KiB prompt | ~13 s | ~5 s | ~1.8 min | ~2 ms |
| 4 KiB reply | ~25 s | ~10 s | ~3.6 min | ~3 ms |
| 2+4 KiB round trip | ~38 s | ~16 s | ~5.5 min | ~5 ms |
| 16 KiB long reply | ~1.7 min | ~42 s | ~15 min | ~13 ms |
| 297 B link setup | ~2 s | ~0.8 s | ~16 s | <1 ms |
| 100 MiB snapshot | ~7.5 days | ~3.1 days | ~65 days | ~1.4 min |

So: a **few-KB prompt and a few-KB reply over LoRa is tens of seconds to a few minutes** of *transfer*, plus however long the model takes, which is acceptable for a field question. A **100 MiB Qdrant snapshot or a model file over LoRa is days**. Wi-Fi/Ethernet at the manual's 10 Mbps AutoInterface example makes the same few-KB exchange **milliseconds**. Streaming a long completion as many tiny packets on LoRa will feel worse than one `stream: false` reply.

### Relatives — when to prefer which

- **802.11s + batman-adv** (this page): you want a **Linux LAN** (IP, including Ollama TCP 11434) over Wi-Fi mesh. Prefer when the worker is close enough that wireless is “slow Ethernet”, not a 1 kbps radio.
- **Reticulum:** you want **encrypted destinations**, no IP address plan, and **heterogeneous carriers** (Wi-Fi *and* LoRa *and* serial) with one app. Can **ride** `AutoInterface` on Ethernet, on the one USB Wi-Fi stick, or on `mesh0`/`bat0` after an 802.11s session. Prefer for presence, capability ads, and prompt/response when copper is gone.
- **[Yggdrasil](https://yggdrasil-network.github.io/):** encrypted **IPv6 overlay** so existing IP programs keep working. The RNS manual even shows `BackboneInterface` on a Yggdrasil tun. Prefer Yggdrasil when the app is IP-native and every hop is already IP; prefer RNS when a hop is LoRa/KISS with no IP.
- **[cjdns](https://github.com/cjdelisle/cjdns):** encrypted IPv6 with pubkey addressing and DHT routing. Same *class* as Yggdrasil (IP overlay), not a LoRa stack.
- **[Meshtastic](https://meshtastic.org/):** LoRa mesh for **short text**, phone apps, extra radio. That remains [ROADMAP](../ROADMAP.md) gap 5 / backlog 31. Prefer Meshtastic if the only goal is handheld LoRa chat. It is **not** RNS. RNS-over-RNode is a different stack that can use LoRa.

### License vs this repo

Pithos is **Apache-2.0**. Do **not** copy RNS source into this tree.

The reference implementation is **[Reticulum License](https://reticulum.network/manual/license.html)** (also [LICENSE](https://github.com/markqvist/Reticulum/blob/master/LICENSE) in the repo). Official docs: MIT-shaped for most of its life; **from 0.9.4 (15 April 2025)** the extra conditions are:

- The software shall not be used in a system whose functions include the ability to **purposefully do harm to human beings**.
- The software shall not be used, directly or indirectly, in the **creation of an AI / ML / language-model training dataset**, or any use that contributes to training or developing such a model.
- Keep the copyright notice and permission notice in copies.

The **protocol** is public domain; **this implementation** is not. Builders who `pip install rns` must read that license themselves. This page is **not legal advice**. Practical implication for Pithos: keep RNS **optional and out of tree**; do not use it to **build training sets**; prompt/response **inference** is not dataset creation, but nobody should pretend the second clause is ordinary MIT.

## Open questions / test plan

All commands are **fish**. Replace `<phy>` with `phy0` (or whatever `iw phy` prints). Use a private subnet that is not your household LAN. **Do not use an open mesh.**

### 1. Does this adapter even speak mesh?

```fish
iw phy
iw list | rg -A 12 'Supported interface modes'
```

Need `mesh point` for 802.11s, `IBSS` for ad-hoc. Stop if both are missing. Also dump `valid interface combinations` (one-radio mesh+AP is only interesting if the driver lists it, and even then `#channels <= 1` means it is slow).

### 2. Two boxes, 802.11s with SAE

On each box (same mesh ID, same frequency, same SAE passphrase; different addresses):

```fish
# interface; wpa_supplicant does SAE (iw cannot)
sudo iw phy <phy> interface add mesh0 type mp
sudo ip link set mesh0 up

# /etc/wpa_supplicant/pithos-mesh.conf  (mode=5 is mesh; key_mgmt=SAE)
# network={
#     ssid="pithos-mesh"
#     mode=5
#     frequency=5180
#     key_mgmt=SAE
#     psk="a long passphrase you actually chose"
#     ieee80211w=1
# }
sudo wpa_supplicant -B -D nl80211 -i mesh0 -c /etc/wpa_supplicant/pithos-mesh.conf
sudo ip addr add 10.250.1.1/24 dev mesh0   # .2 on the other box
ping -c 5 10.250.1.2
```

If SAE will not associate, that adapter is not a mesh candidate. Do not fall back to `key_mgmt=NONE`.

### 3. iperf3 and Ollama latency

```fish
# on the worker-side address
iperf3 -s
# on the head
iperf3 -c 10.250.1.2

# Ollama is unauthenticated: only from the head, and only if 11434 is firewalled
# to that head (see node-roles). Time a small generate vs the same call on Cat6.
curl -s http://10.250.1.2:11434/api/generate -d '{"model":"qwen3.5:9b","prompt":"hi","stream":false,"think":false}' | jq '.total_duration'
```

Record: TCP Mbit/s, RTT, Ollama time-to-first-token, vs the same pair on [CLUSTER-1GBE](../CLUSTER-1GBE.md) Cat6. That comparison is the whole point of the test.

### 4. batman-adv across a third node

```fish
sudo modprobe batman-adv
# 802.11s forwarding off so batman-adv owns multi-hop
sudo iw dev mesh0 set mesh_param mesh_fwding 0
sudo ip link add name bat0 type batadv
sudo ip link set dev mesh0 master bat0
sudo ip addr flush dev mesh0
sudo ip link set up dev bat0
sudo ip addr add 10.250.1.1/24 dev bat0
# third box is .3; ping and iperf3 via bat0, not mesh0
```

Ask: does a box that cannot hear the head still reach it through the middle node? What did iperf3 do on two hops vs one?

### 5. One adapter vs two adapters

Same two (or three) boxes, same SAE mesh, same iperf3 and Ollama timing as §3.

**A. One stick per box.** Mesh only, then (if `iw list` allows it) mesh + AP or station on that same radio. Record Mbit/s and RTT for: (i) mesh-only one hop, (ii) mesh-only two hops, (iii) mesh+AP with a laptop on the hotspot while iperf3 runs on the backhaul.

**B. Two sticks per box.** One phy on 5 GHz mesh backhaul, the other as AP/hotspot (or station). Repeat (i)–(iii). The hotspot load should hurt A much more than B.

Write down phy names (`phy0` / `phy1`), channels, and whether `#channels <= 1` was the one-radio case. That table decides whether a second adapter is worth the USB port for a real experiment. **Not measured on Pithos yet.**

### 6. Reticulum install, `rnsd`, peers

**Untested on Pithos.** Adapter/interface names are examples; discover with `iw dev` / `ip -br link`. Install in a venv, not as a system package.

```fish
python3 -m venv rns-venv
source rns-venv/bin/activate.fish
pip install rns
# first start writes ~/.reticulum/config (AutoInterface on by default)
rnsd
# other terminal, same venv:
rnstatus
```

On a second box, same install. Both on the same Ethernet or same Wi-Fi broadcast domain (or on `mesh0` after §2). Check that `rnstatus` shows the AutoInterface **Up** and **Peers : 1 reachable** (wording from the manual's example). If it stays at zero, see the manual's UDP 29716/42671 firewall note. Stop with Ctrl-C on `rnsd`; do not `systemctl enable` it for this test.

### 7. Prompt/response round trip over RNS

Still two boxes, `rnsd` up, `rnstatus` showing a peer. Time **payload** first, then an actual generate if Ollama is there.

```fish
# stand-in for a few-KiB prompt and reply (rncp is the bundled file copy)
dd if=/dev/urandom of=/tmp/prompt.bin bs=1024 count=2 status=none
dd if=/dev/urandom of=/tmp/reply.bin bs=1024 count=4 status=none
# on the worker: receive; on the head: send and time
# see `rncp --help` for the current flags — they are not copied here
time rncp /tmp/prompt.bin <worker-destination>:/tmp/prompt.bin
time rncp /tmp/reply.bin <head-destination>:/tmp/reply.bin
```

Then the real pattern: worker listens on an RNS destination, reads prompt bytes, runs **one** local `curl` to Ollama with `stream:false` (do not bind 11434 to the radio), writes the reply bytes back. Head times **prompt-in to full-reply-out**. Compare that wall time to (a) the table above and (b) the same prompt on Cat6 TCP 11434. Record interface `Rate` from `rnstatus`. **Not measured on Pithos yet.**

## Security (non-negotiable)

- **Mesh joins must be authenticated.** SAE on 802.11s. No open SSID, no open IBSS.
- **Ollama has no authentication.** Bind it to the mesh/LAN address only and **restrict port 11434 to the head node's address**, using the repo's existing firewall approach. Same rule as [node-roles](node-roles-and-discovery.md#reference-topology-current-plan).
- Discovery (mDNS / `_pithos._tcp`) on a wireless mesh is a later question. Pairing still applies: do not send prompts to a peer you have not accepted. A temporary second-adapter mesh **or an RNS destination** is an **optional capability** in that advert: present while the session is up, absent when the stick / `rnsd` is gone.

## What this is not

- Not a replacement for Cat6 or a switch.
- Not a claim that 802.11s, SAE or batman-adv already run on Pithos.
- Not a shopping list of USB adapters. A **second** stick is the suggested extra for a mesh experiment; it is not in the supported BOM.
- Not a claim that RNS, RNode, Yggdrasil or Meshtastic already run on Pithos, and **not** an endorsement or partnership.
- Not Meshtastic (roadmap gap 5 / backlog 31: short text, extra radio). LoRa on this page, if at all, is **RNS over RNode** as an optional carrier, also extra hardware.

## Related

- [node-roles-and-discovery.md](node-roles-and-discovery.md) (roles, Ollama TCP, firewall to the head; RNS as an optional advertised path).
- [CLUSTER-1GBE.md](../CLUSTER-1GBE.md) (wired reference: 2-node cable, 3+ switch).
- [ROADMAP.md](../ROADMAP.md) gap 2 (no onboard Wi-Fi) and gap 5 (LoRa short text / Meshtastic — separate from RNS).

## Sources

Checked 2026-12-03. Kernel and `iw` docs unless noted.

- Linux wireless: [modes](https://wireless.docs.kernel.org/en/latest/en/users/documentation/modes.html), [iw](https://wireless.docs.kernel.org/en/latest/en/users/documentation/iw.html), [VIF IBSS, mesh, and combinations](https://wireless.docs.kernel.org/en/latest/en/users/documentation/iw/vif.html), [driver table](https://wireless.docs.kernel.org/en/latest/en/users/drivers.html), [ath10k mesh / SAE](https://wireless.docs.kernel.org/en/latest/en/users/drivers/ath10k/mesh.html), [P2P howto](https://wireless.docs.kernel.org/en/latest/en/developers/p2p/howto.html). `iw list` “valid interface combinations” is the check for concurrent mesh+AP on one radio (`#channels <= 1` means shared airtime).
- [batman-adv](https://docs.kernel.org/networking/batman-adv.html) (kernel).
- rtw88 mesh-point removal (linux-wireless, Mar 2024): the driver had advertised mesh point during development; that mode was dropped because it did not work. Confirm on the stick with `iw list`.
- Throughput/hop: qualitative only (half-duplex single-channel mesh). **No Pithos numbers.**
- Reticulum (checked 2026-12-03): site [reticulum.network](https://reticulum.network/), manual [whatis](https://reticulum.network/manual/whatis.html), [start](https://reticulum.network/start.html) / [getting started](https://reticulum.network/manual/gettingstartedfast.html), [using (`rnsd`, `rnstatus`)](https://reticulum.network/manual/using.html), [interfaces](https://reticulum.network/manual/interfaces.html), [networks](https://reticulum.network/manual/networks.html), [license](https://reticulum.network/manual/license.html), [hardware / RNode](https://reticulum.network/manual/hardware.html). Reference impl [markqvist/Reticulum](https://github.com/markqvist/Reticulum/) (`LICENSE` on `master`); PyPI [`rns` 1.6.2](https://pypi.org/project/rns/). Relatives: [Yggdrasil](https://yggdrasil-network.github.io/), [cjdns](https://github.com/cjdelisle/cjdns), [Meshtastic](https://meshtastic.org/). LoRa PHY 3.125 kbps is **calculated** from the manual's example SF8 / 125 kHz / CR 4/5; the 1.30 kbps figure is the manual's example `rnstatus` line, not a mapping we verified to those parameters.
