# Getting the most from plain gigabit (untested)

> **Status: nothing on this page has been tested on Pithos yet.** It is reasoning plus other builders' public reports. Commands are fish shell. Change one thing at a time and record the result, so you know what helped.

This page is two cases. Do them in **value-per-cost order**: free tuning first, then a two-node direct cable, and a 1GbE switch plus a third node last. Stop when you have what you need. Every addition must earn its cost.

- **A. Two nodes:** no switch. A plain Cat6 cable between the two boards' gigabit ports (auto-MDI-X).
- **B. Three or more nodes:** a 1GbE switch. Unmanaged is enough; managed is optional for VLAN isolation.

Do not add 2.5 GbE adapters here. Those are [later](#later-needs-a-faster-link-or-a-second-port).

## Do this in order (most value for least cost)

| Step | Cost / what you gain |
|---|---|
| **0. Free tuning** | **Cost:** nothing extra. **Gain:** you know if the link is 1 Gb/s, and you cut avoidable delay. |
| **A. Two nodes, direct Cat6** | **Cost:** one patch cable, no switch. **Gain:** a private pooled pair. |
| **B. 1GbE switch and a third node** | **Cost:** a switch plus another whole box. **Gain:** more capacity, variety and independent jobs — not a faster pooled model (published 18-26% slower on gigabit). |

## What to expect, honestly

- RPC traffic during generation averaged about **107 Mbit/s** in a published two-board report, roughly 11% of gigabit ([report](https://github.com/4claps/bc250-llama-cluster/blob/main/docs/ministral-single-vs-rpc.md)). The link isn't full. Generation is limited by **waiting**: each token has to cross from one board to the other and back, and in a layer split only one board computes at a time.
- Tuning mostly **cuts latency and chatter**. It will not turn a pooled pair into a fast one. A realistic aim is to remove avoidable losses and to know your number. Treat any gain beyond a few percent as a pleasant surprise.
- Model loading and long-prompt processing do use the bandwidth, so those benefit most from a clean link.
- If the model fits on one box, one box is faster. Pool only for capacity.
- On gigabit, a **third** board made Qwen3.6-35B-A3B **18-26% slower** than two boards (see [CLUSTERS.md](CLUSTERS.md)). Three or more boxes are for **capacity, variety and independent workloads**, not for making one pooled model faster. A dense 8B model lost about 30% generation speed when split over two boards on 2.5 GbE (same report).

---

## Free tuning first

**Cost / what you gain:** nothing extra / a measured baseline and less link chatter. Do this on whatever gigabit path you already have, before you add a cable layout or a switch.

### Do these 6 things in order (free)

1. **Check the port is 1000 Mb/s, full duplex.** If it is 100 Mb/s, swap the cable. **Cost / gain:** none / you find a bad cable before you blame RPC.
2. **Give each box a static IP** on a private subnet with no gateway, and bind RPC to it. **Cost / gain:** none / RPC stays on that link only.
3. **Baseline `ping` and `iperf3`.** Save the numbers. **Cost / gain:** none / you know latency and throughput before you change anything.
4. **Turn off link power saving (EEE)** and re-run step 3. Keep it only if it helps. **Cost / gain:** none / less wake-up delay on small RPC bursts.
5. **Optional: try a larger MTU.** Keep it only if load or prompt speed improves. **Cost / gain:** none / fewer packets on big transfers; generation likely unchanged.
6. **Run a solo llama-bench**, then RPC with the lean flags below. Fill in the table. **Cost / gain:** none / you know whether pooling is even worth the next step.

Commands are in [Shared steps](#shared-steps).

---

## A. Two nodes: no switch

**Cost / what you gain:** one Cat6 patch cable, no switch / a private pooled pair.

A direct cable is enough. Plug a plain Cat5e or Cat6 patch cable into the gigabit port on each board. The 1000BASE-T standard includes automatic crossover (**auto-MDI-X**), so the ports sort out the wiring themselves; no special crossover cable is needed. See [Medium-dependent interface](https://en.wikipedia.org/wiki/Medium-dependent_interface).

Give each box a **static private IP** on a subnet nothing else uses, for example `10.250.0.0/24`: head `10.250.0.1`, worker `10.250.0.2`. **No gateway** and no DNS on this link. Bind the RPC worker to that private IP.

### One port, so the cable takes the LAN

The BC-250 has **one gigabit port** and no onboard Wi-Fi ([source](https://github.com/kalpakprod/awesome-bc250/blob/main/docs/en/10-wifi-bt.md)). While that port is on the direct cable, the box is **off your LAN and the internet**.

That means, unless you add a second path (USB Wi-Fi, another Ethernet adapter, or a console):

- You cannot SSH in from another machine on the household LAN.
- You cannot pull models, packages or git updates until you unplug the cluster cable and plug the LAN back in.
- You manage the boxes from a local keyboard and screen, or you do updates before you plug the cluster cable, then copy results off later.

If you do add a second path, keep it off the RPC path. RPC must use only the `10.250.0.x` addresses. Check with `ip route get 10.250.0.2`.

### Do these 6 things in order (two nodes)

1. **Plug a Cat6 cable between the two gigabit ports** (auto-MDI-X; no switch) and check 1000 Mb/s full duplex. **Cost / gain:** one patch cable / a private wire with nothing else on it.
2. **Give each box a static IP** on `10.250.0.0/24` with no gateway, and bind the RPC worker to it (`-H 10.250.0.2`). **Cost / gain:** none / RPC cannot wander onto the LAN (the LAN is unplugged).
3. **Baseline `ping` and `iperf3` on the cable.** **Cost / gain:** none / you know this path, not the household LAN.
4. **Turn off EEE** and re-run step 3. Keep it only if it helps. **Cost / gain:** none / less delay on a quiet dedicated link.
5. **Optional: try a larger MTU.** Keep it only if the numbers improve. **Cost / gain:** none / faster model load and long prompts, maybe.
6. **Run the llama.cpp RPC test**, compare to one box alone, fill in the table (`Link: cable`). **Cost / gain:** the cable you already plugged in / a measured two-node pooled model.

Details for steps 1–6 are in [Shared steps](#shared-steps).

---

## B. Three or more nodes: 1GbE switch (last)

**Cost / what you gain:** a 1GbE switch plus another whole box / more capacity, variety and independent jobs, not a faster pooled model.

A direct cable cannot join three boards: each has one port. You need a **1GbE switch**. Do this only after the two-node cable is measured and you still need another box's worth of work.

- **Unmanaged is enough** for a cluster-only switch (boards plus, if you want, a laptop for measurements).
- **Managed is optional**, and only worth it if you want VLAN isolation between the RPC back channel and a household LAN.

There is **no switch row in the current one-unit BOM** ([HARDWARE.md](HARDWARE.md#bill-of-materials-one-unit)). The README cluster extras name a **NETGEAR GS305E** as an example of a gigabit switch ([README §5](../README.md#5-optional-extras)). That is an example, not a BOM line. Any honest 1GbE switch with enough ports will do for this untested plan.

### Cluster-only switch vs shared LAN

| Setup | Good | Catch |
|---|---|---|
| **Cluster-only switch** | RPC stays on a private wire. You can reach the boxes from a laptop on the same switch. | Don't uplink it to the household router during RPC tests. |
| **Your existing shared LAN** | Easiest. Boxes keep their usual LAN address. | Weakest: RPC has no authentication, and household traffic shares the wire. Use a firewall. See the [security baseline](CLUSTERS.md#security-baseline-for-any-cluster). |

A three-way **split of one model** over gigabit is expected to be **slower** than two (the 18-26% figure above). Prefer a **pooled pair plus extra boxes with their own roles** (fast small model, embeddings, voice), as in [CLUSTERS.md](CLUSTERS.md). Test a three-way split only to see whether your numbers match the published ones.

Give the cluster link static private IPs, for example head `10.250.0.1`, worker one `10.250.0.2`, worker two `10.250.0.3`. Bind each RPC worker to its private IP. If the switch is cluster-only, **no gateway** on that subnet.

### Do these 6 things in order (three or more)

1. **Plug every box into a 1GbE switch** (unmanaged is enough) and check 1000 Mb/s full duplex. Cluster-only switch, or firewall 50052 on a shared LAN. **Cost / gain:** the switch / three boards can talk; a laptop on that switch can still reach them.
2. **Give each box a static IP** on `10.250.0.0/24` with no gateway on a cluster-only switch, and bind each RPC worker to its private IP. **Cost / gain:** none / RPC stays on the cluster subnet.
3. **Baseline `ping` and `iperf3`** from the head to each worker. **Cost / gain:** none / you see whether the switch added delay.
4. **Turn off EEE** on every box and re-run step 3. Keep it only if it helps. **Cost / gain:** none / same as two-node, now through the switch.
5. **Optional: try a larger MTU** if **every** box and the switch accept it. A cheap unmanaged switch may not. **Cost / gain:** none / only keep it if load or prompt speed improves.
6. **Run the llama.cpp RPC test** against the two-node baseline, then with the third board added (`Link: switch`). **Cost / gain:** the extra box / more capacity or a separate role; expect a three-way *split* of 35B-A3B to be 18-26% slower.

Details for steps 1–6 are in [Shared steps](#shared-steps).

---

## Shared steps

### 1. Check the link

Find the interface name, then check speed, duplex and the driver:

```fish
ip -br link
set IF enp1s0    # use your own name from the list above
sudo ethtool $IF | grep -E 'Speed|Duplex|Link detected'
ethtool -i $IF | grep -E 'driver|version'
ip -s link show $IF    # watch the error and drop counters
```

Expect `Speed: 1000Mb/s`, `Duplex: Full`, and the `r8169` driver (the board's Realtek RTL8111H port is described on the [BC-250 specifications page](https://elektricm.github.io/amd-bc250-docs/hardware/specifications/)).

If it shows 100Mb/s, swap the cable first. Community notes say the Realtek `r8169` driver can drop links or fall to 100 Mbit on some boards ([report](https://github.com/kalpakprod/awesome-bc250/blob/main/docs/en/10-wifi-bt.md)); that's a general pattern, not confirmed for every unit. Repeat the check after a reboot.

### 2. Static IPs and binding

NetworkManager (Rocky; also common on Arch):

```fish
sudo nmcli connection add type ethernet ifname $IF con-name pithos-backend \
    ipv4.method manual ipv4.addresses 10.250.0.2/24 ipv6.method disabled
sudo nmcli connection up pithos-backend
```

systemd-networkd (Arch): create `/etc/systemd/network/20-pithos-backend.network`:

```ini
[Match]
Name=enp1s0

[Network]
Address=10.250.0.2/24
LinkLocalAddressing=no
```

Then `sudo systemctl restart systemd-networkd`. See the [NetworkManager `nmcli` manual](https://networkmanager.dev/docs/api/latest/nmcli.html) and [systemd.network](https://www.freedesktop.org/software/systemd/man/latest/systemd.network.html).

Rules for this link:

- Stop Ollama on a box that acts as an RPC worker (it can't do RPC and holds memory).
- **RPC has no authentication.** Bind the worker to its private IP only (`-H 10.250.0.2`). Firewall port 50052 to the head's address only. From a third machine, `nc -vz 10.250.0.2 50052` should fail.
- Avoid `--split-mode tensor`. In current llama.cpp source its communicator code makes a worker listen on all interfaces on an extra port ([source](https://github.com/ggml-org/llama.cpp/blob/master/ggml/src/ggml-rpc/ggml-rpc.cpp)). Stay on the default layer split.

### 3. Baseline: latency and throughput

On the worker:

```fish
iperf3 -s -B 10.250.0.2
```

On the head:

```fish
ping -c 20 10.250.0.2 | tail -2                    # quick look
sudo ping -c 500 -i 0.01 10.250.0.2 | tail -2      # rtt min/avg/max/mdev (needs root for this interval)
iperf3 -c 10.250.0.2 -t 20                          # one stream, head to worker
iperf3 -c 10.250.0.2 -t 20 -R                       # reverse direction
iperf3 -c 10.250.0.2 -t 20 -P 4                     # four streams
```

See the [iperf3 documentation](https://software.es.net/iperf/). A healthy gigabit link usually reports around 940 Mbit/s of TCP payload [EST]. Record average **and** spread (`mdev`) of ping. A steady low round-trip time matters more here than peak throughput. If one direction is clearly slower, suspect the cable or the port.

### 4. Link power saving (EEE) and other quirks

Energy-Efficient Ethernet can add wake-up delay on an idle link, which RPC's small bursts of traffic would hit.

```fish
sudo ethtool --show-eee $IF
sudo ethtool --set-eee $IF eee off
sudo ethtool --show-eee $IF
```

Re-run the ping and iperf3 steps. See the [ethtool manual](https://man7.org/linux/man-pages/man8/ethtool.8.html). Not every driver supports it, and the setting is lost at reboot. If it helps, make it permanent with a small systemd unit or NetworkManager dispatcher script.

Look at, but don't change blindly, these settings. Each is a "try it and compare" item:

```fish
ethtool -c $IF     # interrupt coalescing: lower waits mean lower latency, more CPU work
ethtool -k $IF | grep -E 'tcp-segmentation|generic-segmentation|generic-receive|rx-checksum|tx-checksum'    # offloads
ethtool -g $IF     # ring sizes
```

- The Linux `r8169` driver has some coalescing support ([source](https://github.com/torvalds/linux/blob/master/drivers/net/ethernet/realtek/r8169_main.c)). Try `sudo ethtool -C $IF rx-usecs 0` only if `ethtool -c` shows it is supported, and re-measure ping.
- If you see odd drops or garbled output with offloads on, turn them off one by one with `ethtool -K $IF tso off gso off gro off` and compare. This usually costs CPU, so it is a diagnostic, not a recommendation.

#### TCP tuning (low value here)

llama.cpp already turns off Nagle's algorithm on its RPC sockets (`TCP_NODELAY`, [source](https://github.com/ggml-org/llama.cpp/blob/master/ggml/src/ggml-rpc/transport.cpp)). On a clean private link with no packet loss, congestion control (cubic vs BBR) and bigger buffers should make little difference to small per-token messages [EST]. Only try these if iperf3 shows retransmits or a throughput ceiling below about 900 Mbit/s:

```fish
sysctl net.ipv4.tcp_congestion_control net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem
sudo sysctl -w net.ipv4.tcp_slow_start_after_idle=0    # keep the window open between bursts
```

Meanings are in the [kernel ip-sysctl documentation](https://docs.kernel.org/networking/ip-sysctl.html). Leave the default congestion control unless you can measure a gain. Changes made with `sysctl -w` last until reboot.

### 5. Optional: larger MTU (jumbo frames)

Jumbo frames cut the number of packets for big transfers (model loading, long prompts). They do **not** reduce the latency of small per-token messages [EST], so don't expect generation to speed up.

Both ends of the link and any switch in between must use the same MTU, or large packets are silently dropped. A cheap unmanaged switch may not support jumbo frames at all; check its data sheet.

```fish
ip -d link show $IF | grep -o 'maxmtu [0-9]*'     # largest MTU the driver accepts
sudo ip link set dev $IF mtu 9000
ping -M do -s 8972 -c 5 10.250.0.2                # 8972 = 9000 - 28 header bytes; must succeed with no fragmentation
```

If the maximum shown is below 9000, use that number (minus 28 for the ping size) on both ends. The Linux driver's per-chip limits are in [r8169_main.c](https://github.com/torvalds/linux/blob/master/drivers/net/ethernet/realtek/r8169_main.c); how it applies to this board's chip is untested. Verify with the ping test, not by assumption. Background: [Arch Wiki on jumbo frames](https://wiki.archlinux.org/title/Jumbo_frames).

Keep it only if load time or prompt speed improves and nothing breaks. To undo: `sudo ip link set dev $IF mtu 1500`.

### 6. llama.cpp RPC settings that keep traffic lean

All flags below are in the llama.cpp docs ([RPC README](https://github.com/ggml-org/llama.cpp/blob/master/tools/rpc/README.md), [rpc-server options](https://github.com/ggml-org/llama.cpp/blob/master/tools/rpc/rpc-server.cpp), [llama-server options](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md)). Use an identical Vulkan + RPC build on every box (`-DGGML_VULKAN=ON -DGGML_RPC=ON`).

**Worker** (bind to the private IP only):

```fish
ggml-rpc-server -H 10.250.0.2 -p 50052 -c
```

- `-c` keeps a local cache of tensors so reloading a model doesn't resend them. There's one community report of a stale cache giving garbage output: if answers look wrong, delete `~/.cache/llama.cpp/rpc` and test with a known prompt.
- Use `GGML_RPC_DEBUG=1` on the worker only when diagnosing; logging costs time.

**Head** (the box that runs the model API):

```fish
llama-server -m $MODEL --rpc 10.250.0.2:50052 -ngl 99 -sm layer -ts 0.5,0.5 \
    -fa on -ctk q8_0 -ctv q8_0 -b 2048 -ub 512 -np 1
```

For a third worker, add another `--rpc` host: `--rpc 10.250.0.2:50052,10.250.0.3:50052` and a matching `-ts` split from measured free memory.

| Flag | Why it matters on gigabit |
|---|---|
| `--rpc host:port[,host:port]` | Adds the remote boards. Use the private IPs, never a LAN address. |
| `-sm layer` | Default. Splits layers and KV cache across devices, so each token crosses each boundary once. Other split modes are experimental or heavier on the network. Stay on layer. |
| `-ts a,b` | Share of the model per device, from measured free memory. The order follows the device list, and the RPC device is reported to be listed first; check with `--list-devices`. Tune by measurement. |
| `-ngl 99` | All layers on GPUs, none on CPU. A CPU fallback adds slow hops. |
| `-fa on` | Flash attention. Needed for a quantized V cache. A gain from it on Pithos is untested. |
| `-ctk q8_0 -ctv q8_0` | Smaller KV cache in memory. KV lives with its layers, so long context uses memory, not extra network traffic [EST]. Avoid q4_0 for Qwen3.5/3.6 (see MODELS.md). |
| `-b` / `-ub` | Prompt batch sizes (defaults 2048 / 512). Bigger `-ub` means fewer round trips while processing a prompt, at the cost of memory. Try 512, 1024, 2048 and watch memory headroom. It doesn't change generation. |
| `-np 1` | One slot on the pooled model. More slots share the same limited memory. |

**Why a mixture-of-experts (MoE) model suits pooling:** with a layer split, only one activation vector per token (roughly the model's hidden size times a few bytes) crosses the wire at each split point, however big the model is [EST]. An MoE model such as Qwen3.6-35B-A3B has a large total size but few active parameters per token, so two boards can hold it and still compute each token quickly. Dense models of the same size compute far more per token, so they are slow however good the link is. Note this does *not* mean an MoE sends less data per token. It means it is the kind of model where pooling pays off.

**Fewer round trips is the real lever.** Serve one request at a time (`-np 1`), don't add a third board for a model that fits on two, and keep the link free of other traffic.

#### Test commands

Use `llama-bench` for repeatable numbers (same pattern as the cluster measurements):

```fish
set MODEL ~/models/Qwen3.6-35B-A3B-UD-Q4_K_M.gguf   # use your own path and the same file on every box
# solo (needs a model that fits one box; use the IQ2_M file for this)
llama-bench -m $MODEL -ngl 99 -fa on -ctk q8_0 -ctv q8_0 -p 512 -n 128 -d 0,4096 -r 3 -o md | tee bench-solo.md
# pooled over RPC (two nodes)
llama-bench -m $MODEL --rpc 10.250.0.2:50052 -ngl 99 -fa on -ctk q8_0 -ctv q8_0 -p 512 -n 128 -d 0,4096 -r 3 -o md | tee bench-rpc-1g.md
```

Record prompt speed (`pp`) and generation speed (`tg`) separately. Time the model load too.

Estimate the load time first: a 20 GiB model at about 110 MB/s of real gigabit throughput takes roughly 3 minutes the first time, and much less on later loads when `-c` has cached it [EST].

## Measurement table

Copy this, one row per run, and change one thing between rows.

| Run | What changed | Date (PT, 24 h) | llama.cpp build | Model + quant | Link | MTU | EEE | Link speed | iperf3 Mbit/s | Ping avg / mdev (ms) | pp512 tok/s | tg128 tok/s | Load time (s) | Wall W idle / gen | Notes |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 0 | Solo, no RPC | | | | none | n/a | n/a | n/a | n/a | n/a | | | | | |
| 1 | RPC, default settings | | | | cable / switch | 1500 | on | | | | | | | | |
| 2 | EEE off | | | | | 1500 | off | | | | | | | | |
| 3 | MTU raised | | | | | | | | | | | | | | |
| 4 | `-ub` changed | | | | | | | | | | | | | | |
| 5 | Third board added (switch) | | | | switch | | | | | | | | | | |

Also record: board settings (CU count, clocks, memory split), kernel and Mesa versions, the `ethtool -i` driver line, and whether anything else used the network during the run. For two-node runs, Link is `cable`. For three or more, Link is `switch`.

## Later (needs a faster link or a second port)

- USB 3.0 2.5 GbE adapters (Realtek RTL8156B). Whether they help generation on Pithos is untested.
- A second network port on each board, so one port can be a private back channel and the other your LAN.
- A managed switch with VLANs, or a switch rated for jumbo frames.
- RDMA transport in llama.cpp needs an RDMA-capable network card (RoCEv2) or Thunderbolt 5 between Apple computers, so it doesn't apply to BC-250 boards ([RPC README](https://github.com/ggml-org/llama.cpp/blob/master/tools/rpc/README.md)).

## Share your results

Open a pull request with your filled-in table, your llama.cpp build and your board settings. A single honest measured row is worth more than any estimate on this page.

> Pithos is for protecting and understanding your own systems and network, and for authorized testing only. It is not for anything illegal or for harming others.
