# Pithos mesh trust: zero-trust bonding and the Reticulum multi-transport backbone

**Status:** Deferred (Phase 2+). Specification only. **Do not start this before core single-box Pithos bringup is proven on real hardware (#126, #115) and v1 trusted dumb-switch peer discovery (#137) is complete.** Nothing here is implemented or tested on a BC-250. Tracked as [BACKLOG](../BACKLOG.md) item 54.

**Scope:** How Pithos-to-Pithos communication moves from v1's "trusted switch" assumption ([PEER-DISCOVERY-SPEC](PEER-DISCOVERY-SPEC.md) A4) to **zero trust by default**, while staying **easy by design for a small group to come together**. This document fixes the intended Reticulum backbone across physical mediums, the control/identity plane vs. data plane split, the licensing and packaging boundary, the zero-trust security model and capability scopes, two frictionless bonding methods, revocation, the conceptual voluntary compute-pooling layer, and a phased plan with an acceptance sketch.

Related: [PEER-DISCOVERY-SPEC](PEER-DISCOVERY-SPEC.md), [wireless mesh (idea)](../ideas/wireless-mesh.md), [node roles and discovery (idea)](../ideas/node-roles-and-discovery.md), [CLI-SPEC §2.4 firewall](../CLI-SPEC.md#24-network-exposure-and-firewall), [CLUSTERS](../CLUSTERS.md), [Elpis](../elpis/README.md), [BACKLOG](../BACKLOG.md) items 31, 41, 53.

---

## 1. Status and sequencing

| Stage | Work | Gate |
|---|---|---|
| M1 | Core single-box Pithos bringup (#126, #115) | must pass first |
| v1 (post-M1) | Trusted dumb-switch peer discovery: link-local IP, Avahi `_pithos-node._tcp`, `pithos peers` (#137, children #138-#141) | must pass before Phase 2 |
| **Phase 2a** | Zero-trust bonding, `pithos bond` / `unbond` / `trust list`, Reticulum `AutoInterface` identity and control plane, authenticated IP data-plane handoff | this spec |
| **Phase 2b** | Radio / LoRa / packet radio / SDR transport profiles | after Phase 2a |
| **Phase 3+** | Voluntary compute and agent pooling (concept / research only, §6) | after Phase 2 |

Rules that carry over from v1 and from the project principles:

- **Every box stays solo-capable.** Trust, bonding and the mesh never become a dependency for local use.
- **Boxes advertise; they do not decide.** No peer can change another box's role or grant itself access.
- **Pithos owns the substrate** (identity, trust store, firewall enforcement, CLI). Task routing and team protocol stay with Aedifico and Hermes orchestrators.

---

## 2. Core multi-transport architecture: the Reticulum backbone

### 2.1 Intent

Long term, **Reticulum is the core network transport for Pithos across physical mediums**: Ethernet, Wi-Fi, LoRa/RNode, packet radio and SDR. One cryptographic identity per box, created at install, works the same whichever medium carries the traffic. v1 peer discovery stays on plain link-local IP + mDNS for wire-speed Ollama ([PEER-DISCOVERY-SPEC §4.3](PEER-DISCOVERY-SPEC.md#43-verdict-hybrid-reticulum-optional-and-later)); this spec builds the trust and identity layer on top of that substrate and does not change v1 behaviour until the owner turns mesh trust on.

### 2.2 Transports

| Medium | Reticulum interface | Phase | Notes |
|---|---|---|---|
| Ethernet (dumb switch, direct cable) | `AutoInterface` | 2a | IPv6 link-local multicast discovery, no DHCP or router. Needs UDP 29716 and 42671 on the peer interface. |
| Wi-Fi (one USB adapter; 802.11s mesh optional) | `AutoInterface` over the Wi-Fi link or mesh interface | 2b | See [wireless mesh](../ideas/wireless-mesh.md) |
| LoRa | `RNodeInterface` / `RNodeMultiInterface` | 2b | Extra radio, not a base BOM line. Very low bandwidth. |
| Packet radio (AX.25 / KISS TNC) | `KISSInterface` / `AX25KISSInterface` | 2b | Short control messages only |
| SDR | `PipeInterface` or `TCPClientInterface` to a modem such as a KISS-compatible SDR modem | 2b | Experimental; modem choice open |

Over LoRa and packet radio only short, stateless messages are realistic. A 64k-token context is roughly 250 KB, which takes minutes to tens of minutes per turn at LoRa rates ([PEER-DISCOVERY-SPEC §4.3](PEER-DISCOVERY-SPEC.md#43-verdict-hybrid-reticulum-optional-and-later)). Radio carries presence, bonding, capability announces and small control messages, not model streams.

### 2.3 Control/identity plane vs. data plane

| Plane | Carried by | Contents |
|---|---|---|
| **Control / identity plane** | Reticulum, over any medium | Cryptographic identities, signed capability announces, bonding handshakes, revocation notices, low-bandwidth mesh control and (later) messaging |
| **Data plane** | Direct IP (HTTP/TCP) over Ethernet or Wi-Fi, when present | Ollama inference, Hermes delegation, Git, model and file transfer, at wire speed |

- When Ethernet or Wi-Fi is present, heavy Ollama / Hermes / Git streams **stay on direct IP**. They are **authenticated by the bonded Reticulum identity**, so the data plane gets the trust guarantees of the identity plane without passing bulk data through Reticulum.
- Reason: the earlier loopback test measured about 8 MB/s at best through one Python Reticulum core, against roughly 110 MB/s for plain TCP on gigabit. Routing token streams or model files through Reticulum on a switch adds cost for no gain.
- When only a slow medium exists (LoRa, packet radio), there is no IP data plane. Only control-plane traffic is expected.

**Authenticated data-plane handoff (Phase 2a design; mechanism decided in §9.1):**

1. A bonded peer connects to a small Pithos peer gateway on the peer interface: one TLS 1.3 listener on TCP **11444** (§9.1). Ollama itself has no authentication, so it is never exposed directly to unbonded sources.
2. The client authenticates by TLS 1.3 client certificate (mTLS). On first `pithos mesh enable` each box generates a self-signed certificate from its Reticulum Ed25519 identity key; a bonded peer's certificate is pinned in the trust store (§3.4), so the gateway verifies the caller against exactly that certificate and nothing else. No CA is involved; the pinned certificate is the trust anchor, and it is bound to the peer's Reticulum identity.
3. The gateway checks the peer's granted scopes (§3.3) and forwards only the requests those scopes allow (for example `ollama:infer` allows `/api/generate`, `/api/chat`, `/api/tags`, `/v1/...`; model pull and delete are not included).
4. One gateway fronts Ollama by default and, only when the box exposes them, Hermes and Git, with path-based routing decided by the peer's scopes. The same single listener serves all services, so `pithos mesh enable|disable` reconciles one firewall rule (§3.2).

### 2.4 Licensing and packaging boundary

- Pithos is **Apache-2.0**. The upstream Python Reticulum reference implementation (`rns`) is under the **Reticulum License**, which is **not open source by the OSI definition** (field-of-use conditions, including a restriction on creating AI/ML training datasets).
- **Never vendor, copy or bundle Reticulum source or packages into Pithos source, the base image or offline bundles.** Treat it as an **optional external install** (for example `pip install rns` in a dedicated venv) that the owner chooses and whose license the owner reads. This page is not legal advice.
- The Reticulum **protocol** is public domain. Keep the spec open to **OSI-licensed interoperable Reticulum implementations** (for example Rust or C++ implementations) if they become mature and protocol-compatible. Interoperability must be verified against the reference implementation before any such implementation is adopted.
- Pin the Reticulum version if it is used.

### 2.5 Key handling

- Each box has one Reticulum identity, created when mesh trust is first enabled.
- Upstream Reticulum was observed writing private identity keys **world-readable (mode 644)** under a normal umask. Pithos must prevent this:
  - Run Reticulum and any Pithos mesh process with `umask 077`.
  - Keep the Reticulum config directory `0700` and every identity key file **`0600`**.
  - After first start and on every `pithos check` run in mesh mode, verify and, if needed, tighten permissions; report a FAIL if a key is readable by group or others.
- Identity keys are never copied to other boxes, USB trust media (§4.2 carries a group key, never a box identity key) or logs.

---

## 3. Zero-trust-by-default Pithos-to-Pithos security model

### 3.1 Default state

- A fresh box with mesh trust enabled starts **zero-trust**: it has no bonded peers and grants nothing to anyone.
- Unbonded peers **may announce presence**: v1 `_pithos-node._tcp` mDNS adverts and Reticulum `Announce` packets are still received and listed, so the owner can see who is nearby and choose to bond.
- **Zero services are reachable by an unbonded box**: no Ollama, no Hermes, no Kanban, no files, no Git.
- Announces are signed but not encrypted, so anyone on the medium can read capability data. Keep announces free of private data, as in [PEER-DISCOVERY-SPEC §2.3](PEER-DISCOVERY-SPEC.md#23-txt-capability-record).

### 3.2 Compatibility with v1

v1 peer mode ([PEER-DISCOVERY-SPEC §1.4](PEER-DISCOVERY-SPEC.md#14-ollama-binding-and-firewall)) opens Ollama 11434 to the whole link-local range on the peer interface, because v1 assumes a trusted switch. Phase 2a adds an explicit **mesh trust mode**:

| Mode | Who can reach Ollama / Hermes from the peer port |
|---|---|
| Single-box (default) | Nobody; CLI-SPEC §2.4 rules |
| v1 peer mode (trusted switch) | Any peer on the link-local ranges (unchanged v1 behaviour) |
| **Mesh trust mode** | Only bonded peers, through the authenticated gateway (§2.3), and only within granted scopes |

Turning on mesh trust mode replaces the v1 "allow link-local to 11434" rules with rules that allow only the gateway port; the gateway then enforces bonding and scopes. Discovery ports (mDNS 5353, Reticulum `AutoInterface` UDP 29716/42671) stay open on the peer interface so presence still works. **v1 trusted-switch peer mode remains the default after Phase 2a**; mesh trust mode is a per-box opt-in via `pithos mesh enable` (§9.1).

### 3.3 Per-peer capability scopes

Bonding grants a set of scopes per peer. Scopes are additive; a bonded peer with no scopes can prove its identity but reach no service.

| Scope | Allows |
|---|---|
| `ollama:infer` | Inference and model listing on this box's Ollama (`/api/generate`, `/api/chat`, `/api/tags`, `/api/ps`, `/v1/...`). Not pull, delete or create. |
| `hermes:delegate` | Sending delegated tasks to this box's Hermes API, if Hermes is exposed to peers |
| `kanban:worker` | A worker reading assigned cards and reporting results on this box's board, if this box runs the orchestrator |
| `mesh:relay` | Forwarding Reticulum mesh traffic for others through this box (`enable_transport`); off unless granted |

Default scopes proposed at bonding: `ollama:infer` only. The owner can change scopes per peer.

### 3.4 Trust store

Stored in `/etc/pithos/trust/`:

| Path | Mode | Contents |
|---|---|---|
| `/etc/pithos/trust/` | `0700` | Trust store directory |
| `/etc/pithos/trust/peers/<peer_id>.json` | `0600` | One file per bonded peer: Reticulum identity hash and public key, the peer's pinned mTLS certificate (§2.3), optional label, granted scopes, bonding method (`sas` or `group`), group id if bonded by group key, membership certificate if bonded by group (§4.2, §9.1), bonded time |
| `/etc/pithos/trust/groups/<group_id>.pub` | `0644` | Public part of an accepted group trust key (public, not secret) |
| `/etc/pithos/trust/groups/<group_id>.key` | `0600` | Group signing key, only on the box that created the group |
| `/etc/pithos/trust/revoked.json` | `0600` | Revoked peer identities and revoked groups |

- `peer_id` is the Reticulum identity hash (or a short prefix of it), never the OS hostname.
- The trust store holds no hostnames, user names or owner details.
- `pithos check` in mesh mode verifies these permissions.

---

## 4. Frictionless opt-in bonding: easy by design to come together

Bonding is always **opt-in** and always needs an action by the owner of each box (or a group key the owner deliberately placed). No box bonds on discovery alone.

### 4.1 Method A: one-step short code (SAS), `pithos bond <peer>`

1. The owner runs `pithos bond <peer>` on box A, naming a peer seen in the discovery list (by `node_id`, `peer_id` or list index).
2. The two boxes run an authenticated key exchange over a Reticulum `Link` using their X25519/Ed25519 identities.
3. Both boxes derive and display the **same 6-digit Short Authentication String** (§9.1), computed from the handshake transcript (both identities and ephemeral keys), so a machine-in-the-middle produces different codes on the two sides.
4. The owner compares the two displays. Confirming on **both** sides bonds the peers with the default scopes. Declining or a timeout aborts with nothing stored.
5. `pithos bond <peer> --scopes ollama:infer,hermes:delegate` sets non-default scopes at bonding time.

Headless boxes: the code is shown on the console, in `pithos trust pending`, or through the local Hermes/desktop UI. Bonding completes in seconds on Ethernet or Wi-Fi; over LoRa it is slower but still only a few small messages.

### 4.2 Method B: shared group trust key (USB or QR)

For a small trusted group, or one owner with several Pithos boxes:

1. On one box, `pithos trust group create <name>` creates a group signing keypair and a **group trust file**: group id, group public key, default scopes for group members, creation time, and an Ed25519 signature by the group key over those fields.
2. `pithos trust group export --usb <mountpoint>` writes the file to a USB stick; `pithos trust group export --qr <file.png>` renders it as a QR code. The group **private** key never leaves the creating box unless the owner explicitly exports it to manage the group elsewhere.
3. Each other box runs `pithos trust group import <file-or-scan>`, shows the group id and fingerprint, and accepts it.
4. Membership certificates (§9.1): a new member presents its Reticulum identity to a box that holds the group signing key (normally the creating box) over an authenticated Reticulum link; that box signs a **per-box membership certificate** (group id, member identity, the group's default scopes, signed by the group key) and hands it to the member. Any box that imported the group (holding `groups/<group_id>.pub`) then **bonds automatically on first contact** over the switch or radio when it sees a valid, non-revoked membership certificate, granting the group's default scopes. The group private key stays on the creating box unless the owner exports it to manage the group elsewhere; revoking one member is a local `revoked.json` entry, with no group re-key or USB/QR redistribution.

Security note: anyone holding the group trust file can join that group. Treat the USB stick or QR code like a shared key and keep it within the trusted group. Group membership does not grant more than the group's default scopes.

### 4.3 Listing and revocation

| Command | Effect |
|---|---|
| `pithos trust list [--json]` | Lists bonded peers (peer id, label, scopes, bonding method, group), accepted groups, and pending bond requests |
| `pithos trust pending` | Shows incoming bond requests with their SAS |
| `pithos unbond <peer>` | Removes the peer from the trust store at once, closes its open gateway sessions, and records it in `revoked.json` |
| `pithos trust group revoke <group_id>` | Stops accepting that group; unbonds peers bonded only through it |

- Revocation is **local and immediate**, with **zero central server**.
- A revoked peer is treated as unbonded from that moment: no service is reachable.
- Propagating revocation to other group members (a signed revocation list over the mesh) is a Phase 2b question; until then each box revokes for itself.

### 4.4 Client (laptop / orchestrator) nodes as first-class peers

**Status:** Deferred and additive, post-M1, like the node profiles in [PEER-DISCOVERY-SPEC §8](PEER-DISCOVERY-SPEC.md#8-node-profiles-and-non-bc-250-laptops-pithos-install---profile-autobc250workstationclient).

A laptop or desktop installed with `pithos install --profile client` (or auto-detected as `client`) takes part in the zero-trust Reticulum mesh as a **first-class cryptographic peer**, not as a guest:

- **Own identity.** The client generates its own Reticulum identity on first `pithos mesh enable`, with the same key rules as any box (§2.5): `umask 077`, config directory `0700`, identity key `0600`. Because a client has no system-wide Pithos install, its identity and trust store live in the user's own config directory (for example `~/.config/pithos/`, a placeholder under `/home/<user>`) instead of `/etc/pithos/trust/`, with the same modes.
- **Same bonding.** The client bonds with a Pithos cluster using the exact same flows as a BC-250 box: Method A, `pithos bond <peer>` with the matching SAS shown on both sides (§4.1), or Method B, the shared USB/QR group trust key (§4.2). It uses the same `pithos unbond` and `pithos trust list` commands (§4.3).
- **Same scopes.** A bonded client gets scopes like any peer (§3.3). An orchestrator laptop typically holds `ollama:infer` and `hermes:delegate` toward worker boxes; a BC-250 running the board may grant the laptop `kanban:worker` in the other direction.
- **No lock-out.** Turning on mesh trust mode on the BC-250 boxes replaces the v1 "allow link-local to 11434" rules with bonded-only access (§3.2). A bonded client keeps working through the authenticated gateway; an unbonded client can still see presence but reaches no service, like any unbonded peer. The laptop is never locked out merely because it is not BC-250 hardware.
- **Any path.** The client can bond and work over a Pithos dumb switch (often via a USB Ethernet adapter), a LAN, or Tailscale/Headscale, as long as the Reticulum interface or IP path reaches the cluster.
- **No BC-250 changes.** Bonding never installs BC-250 kernel params, the GPU governor, swap or host networking changes on the client; the `client` profile rules in PEER-DISCOVERY-SPEC §8.2 apply.
- **Workstation profile.** A `workstation` GPU worker follows the same identity, bonding and scope rules as a `bc250` box.

Suggested acceptance addition for Phase 2a: bond a `client` laptop to a mesh-trust-mode BC-250 by SAS and by group key; confirm the laptop can list models and run inference on the box afterwards, and that `pithos unbond` on either side cuts it off.

---

## 5. CLI contract summary (Phase 2a)

| Command | Purpose |
|---|---|
| `pithos mesh enable` / `pithos mesh disable` | Turn mesh trust mode on or off; creates the identity on first enable |
| `pithos bond <peer> [--scopes <list>]` | Method A SAS bonding |
| `pithos unbond <peer>` | Revoke a peer |
| `pithos trust list [--json]` / `pithos trust pending` | Inspect trust state |
| `pithos trust group create\|export\|import\|revoke` | Method B group trust key |

All commands are idempotent, support `--dry-run` where they change system state, and never print private keys.

---

## 6. Conceptual future layer: voluntary compute and agent pooling ("encrypted SETI@home for anything")

**Concept / research only (Phase 3+). Not planned for implementation.**

A Pithos owner could later opt in to **"submit their hardware"** to a Reticulum-connected mesh so a group can pool compute and agent capacity for **arbitrary shared workloads**: research, coding, media work, community tools and anything else the group cares about, with privacy and **no cloud landlord**. The intended setting is a small group of people who directly trust each other; the cryptographic layer protects privacy and integrity rather than assuming strangers.

Open engineering questions that must be solved before any implementation:

- **Workload sandboxing and isolation** on a 16 GB BC-250: containers or microVMs, GPU sharing limits, no access to the owner's files, models or memory store.
- **Thermal, solar and power caps**: integration with [Elpis](../elpis/README.md) state of charge and charging, and with power tuning, so pooled work never starves the owner's own use or drains a battery.
- **Abuse and denial-of-service prevention**: rate limits, quotas, job size limits, and the ability to stop all pooled work instantly.
- **Verifiable work**: proving a job ran and produced the claimed result.
- **Optional cryptographic accounting and incentives**: recording contributed work, if a group ever wants that.
- **Privacy of job data**: what a submitting peer learns about a worker, and what a worker learns about the submitter.

---

## 7. Non-goals

- Changing v1 peer discovery behaviour for boxes that do not enable mesh trust mode.
- Carrying Ollama, Hermes or Git bulk traffic through Reticulum on Ethernet or Wi-Fi.
- Bundling Reticulum into Pithos source, images or offline bundles.
- Peer-to-peer messaging and file or data sharing (future features that can build on this trust layer).
- Task routing and scheduling (Aedifico).
- Implementing compute pooling (§6).

---

## 8. Phased implementation and acceptance sketch

### 8.1 Phase 2a: zero-trust bonding and authenticated IP handoff

Deliverables: mesh trust mode, identity creation with `0600` keys, trust store, `pithos bond` (SAS), `pithos trust group` (USB/QR), `pithos unbond`, `pithos trust list`, Reticulum `AutoInterface` identity/control plane, authenticated gateway in front of Ollama with scopes.

| # | Test (two or more BC-250 boxes on a dumb switch, no DHCP, router or internet) | Pass condition |
|---|---|---|
| T1 | Fresh boxes with mesh trust enabled, no bonding | Each sees the others in discovery; `curl http://<peer>:11434/api/tags` and the gateway port from an unbonded peer fail |
| T2 | `pithos bond <peer>` on both boxes | Both show the same SAS; confirming on both bonds them |
| T3 | SAS mismatch (simulated relay between the boxes, offline test) | Codes differ; bonding can be declined and nothing is stored |
| T4 | Bonded peer with `ollama:infer` | Inference through the gateway succeeds; `/api/pull` and `/api/delete` are refused |
| T5 | Group key via USB on three boxes | All three bond on first contact with the group's default scopes |
| T6 | Group key via QR | Same result as T5 |
| T7 | `pithos unbond <peer>` | Peer's next request is refused immediately; `pithos trust list` no longer shows it as bonded |
| T8 | Permissions | Identity keys, trust store files and directory match §2.5 and §3.4 modes |
| T9 | Throughput | Bonded Ollama inference over the IP data plane is within measurement noise of v1 direct IP |
| T10 | Packaging | No Reticulum source or package in the repo, base image or offline bundles |
| T11 | Reboot | Mesh trust mode, identity, bonds and firewall rules return without manual steps |
| T12 | Disable mesh trust mode | v1 peer mode or single-box rules are restored exactly |

Record results in a hardware report. Mark anything not run as untested.

### 8.2 Phase 2b: radio, LoRa and SDR transport profiles

- Define interface profiles for RNode LoRa, packet radio KISS and SDR modems.
- Presence, bonding and revocation notices must work over a slow link.
- Measure time to bond and announce size on each medium.

### 8.3 Phase 3: voluntary compute-pooling research spike

- A written study answering the §6 questions, with a go / no-go recommendation. No implementation.

---

## 9. Decisions and deferred questions

### 9.1 Resolved (Phase 2a)

1. **Data-plane authentication: identity-bound mTLS, not a Reticulum-link nonce** (§2.3). The gateway is a TLS 1.3 listener requiring a client certificate; each box's certificate is self-signed from its Reticulum Ed25519 identity key at first `pithos mesh enable`, and a bonded peer's certificate is pinned in the trust store (§3.4). Rationale: the data plane stays at wire speed on standard TLS tooling; the Reticulum core (measured around 8 MB/s on loopback against roughly 110 MB/s for plain TCP) stays out of the hot path, and link setup (21–32 ms) and path resolution (about 0.4 s) are not paid on every new session; per-peer certificate pinning needs no CA and no certificate distribution beyond the trust store this spec already defines; the same mechanism fronts Ollama, Hermes and Git identically. The nonce-over-Reticulum-Link variant is rejected: it needs an RNS-to-TCP session correlation the reference implementation does not provide, and it would couple the data plane to the Reticulum version pin and license question (§2.4).
2. **Gateway: one gateway, one TLS listener, TCP 11444.** The single listener fronts Ollama by default and, only when the box exposes them, Hermes and Git, with path-based routing decided by the peer's scopes (§3.3). One entry point means one firewall rule to reconcile on `pithos mesh enable|disable` (§3.2). 11444 is adjacent to Ollama's 11434 and collides with none of the other Pithos, N.O.M.A.D. or Reticulum ports (5353, 29716, 42671, 8080, 9999, 8090, 6333, 6334).
3. **Default mode: v1 trusted-switch peer mode stays the default after Phase 2a.** Mesh trust mode is a per-box opt-in (`pithos mesh enable`); single-box mode is unchanged. Rationale: non-goal §7 (do not change v1 peer discovery behaviour for boxes that do not enable mesh trust mode) and the project principle that a box must work out of the box; changing the default would silently tighten access for every existing peer-mode setup at the same moment the new machinery lands.
4. **SAS format: 6 digits** (§4.1). Derived with a keyed hash (HMAC-SHA256 truncated to 6 decimal digits) over the handshake transcript (both identities and ephemeral keys), shown on both boxes, confirmed on both sides; declining or a timeout aborts with nothing stored. Rationale: six digits is the fastest visual comparison, is the SAS form NIST SP 800-63B recommends, and is trivially scriptable in `pithos trust pending`. A 4-word form may be added later as an opt-in for voice comparison; it is not the default.
5. **Group membership proof: per-box membership certificates signed by the group key** (§4.2). A new member obtains its certificate from a box holding the group signing key (normally the creating box) over an authenticated Reticulum link; the group private key stays on the creating box unless the owner exports it. Any box holding the group's public key accepts a valid, non-revoked certificate on first contact. Rationale: revoking one member is a local `revoked.json` entry with no group re-key and no USB/QR redistribution to the whole group; a leaked member certificate leaks that member, not the group; and the layout matches the trust store already in §3.4 (`groups/<group_id>.pub` on members, `groups/<group_id>.key` on the creator only).

### 9.2 Deferred (tracked, not Phase 2a)

- Revocation propagation across a group (§4.3): Phase 2b. Until then each box revokes for itself.
- Which OSI-licensed Reticulum implementations are mature and interoperable enough to consider (§2.4): evaluated against the reference implementation's protocol when the Phase 2a identity and gateway work lands; until then `rns` is pinned.
