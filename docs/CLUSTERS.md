# Clusters: theory (untested)

> **Status: none of the cluster configurations on this page have been tested on Pithos yet.**
> Everything here is design reasoning plus published community reports from other BC-250 builders. Speeds quoted from those reports come from different software, clocks and networks, and are not Pithos results. Treat every number as a starting point for your own measurements.

## Why this page exists

Pithos is about one person being able to run useful AI on hardware they control. It doesn't need a data center, an account or an internet connection.

A single box is the whole product. It must always work on its own, with its own models, its own knowledge base and its own power.

Clustering builds on that. Individuals and communities are equal parts of the same idea: a community is a group of self-reliant individuals who choose to pool what they have. Pooling should never cost anyone the independence they started with.

Three principles apply to every cluster on this page:
- **Your box stays yours.** The person who brings a box keeps control of it: what it runs, when it's on, and what it shares.
- **Leaving is always allowed.** Anyone can take their box back at any time without breaking their own setup. A good shared setup treats a box leaving as routine.
- **Every box works alone.** Pooling adds options on top of a box that is already complete.

Nothing here depends on a vendor, a cloud service or a closed component.
- Everything is open-source software (llama.cpp, LiteLLM, Home Assistant, whisper.cpp, Piper), so you can inspect it, change it or walk away from it.

Clusters add **capacity and choice**, not raw speed. On BC-250 boards, a model that fits one box generally runs fastest on one box.

## What a cluster can and can't do (short version)

- **Bigger models:** llama.cpp RPC splits one model's layers across boxes.
  - Each box adds roughly 11-12 GiB of usable model space.
  - Every generated token has to pass through every box in turn, so generation usually gets slower as boxes are added.
  - Community reports on BC-250 show:
    - Two boxes are workable for a mixture-of-experts (MoE) model such as Qwen3.6-35B-A3B.
    - A dense 8B model lost about 30% of its generation speed when split over two boxes.
    - On gigabit Ethernet, three boxes were slower than two.
- **More users at once:** independent boxes, each running its own model behind a simple router, scale almost one-for-one. This is the most predictable kind of cluster.
- **Specialized roles:** one box runs a larger analyst model. Another runs a fast small model, embeddings for document search, speech-to-text and text-to-speech for a voice assistant, and Home Assistant.
- **Redundancy:** independent boxes fail independently. An RPC split is a single failure domain: lose one box and you lose the pooled model.

### The three building blocks

| Shape | What it gives | What it costs |
|---|---|---|
| **Pooled model** (llama.cpp RPC across boxes) | Runs a model too large for one box, or a higher-quality quant of one that barely fits | Slower per token, more power per token, fragile, one failure domain, needs the same llama.cpp build on every box. **The RPC port has no authentication** |
| **Specialized boxes** (different models per box) | Each job gets a model sized for it. Fast small model for triage and voice, larger model for analysis | Someone has to decide which box does what |
| **Replicas** (same model on several boxes behind a router) | More people or agents served at full speed, plus failover | No single model is bigger than one box |

Most real setups are a **mix**: for example, one RPC pair for the heavy model plus independent boxes for everything else.

## Starting point: two boxes, step by step

Start small, and measure before adding anything.

1. **Each box alone.**
   - Record tokens per second for the small model and for the solo 35B-A3B model.
   - Record wall watts at idle and while generating, and memory headroom.
   - This is your baseline and catches a weak board early.
2. **Two independent boxes.**
   - One analyst box, and one box for triage, embeddings and voice.
   - Optionally add a router with a fallback from the large model to the small one.
3. **Two boxes pooled over RPC** on the existing gigabit switch, then on a direct cable, then on a 2.5 GbE link (USB 3.0 adapters with Realtek RTL8156B). Compare prompt processing and generation separately.
4. **A third box, if you have one.**
   - Baseline it alone first.
   - Then try "pair + role box" before trying a three-way split.

The rest of this page is theory for three or more boxes.

## One large model or many small ones? Flexibility from different points of view

These are worked examples, not recommendations from testing. They run from one person to a whole neighbourhood. At every scale the same three principles hold: your box stays yours, leaving is always allowed, and every box works alone.

### 1. One person with a portable stack

- **Needs:** a capable assistant and a security analyst that work anywhere, with no connection and limited battery or solar.
- **Shape:** usually **one box, no cluster**.
  - Carry a fast small model for everyday use and the solo 35B-A3B model for harder questions.
  - A second box only makes sense if you need a model that won't fit on one, and it doubles power draw.
- **Join and leave:** a second box joins over one direct Ethernet cable and leaves by unplugging. No switch is needed.
- **Failure tolerance:** each box must stay fully usable on its own. Never make a solo box depend on a partner.
- **Power:** each box draws roughly 166-189 W at the wall (measured on one Pithos unit; your board may differ). Pooling two boxes roughly doubles draw without making answers faster. Run the second box only for the jobs that need it.
- **Trust and privacy:** everything stays on your hardware. Keep RPC on the direct cable only.
- **Governance:** none needed. It's yours.

### 2. A family or household

- **Needs:**
  - A private assistant for several people.
  - Homework and document help.
  - A voice assistant and Home Assistant.
  - Watching over the home network.
  - Something that keeps working when the internet or power is out.
- **Shape:** **specialized boxes, possibly plus replicas.**
  - Box A: the larger analyst model.
  - Box B: the fast small model, embeddings for a family document search, speech-to-text and text-to-speech for the voice satellite, and Home Assistant.
  - Pool A and B over RPC only for occasional big jobs, and expect slower answers while pooled.
- **Join and leave:**
  - Put a router (for example the LiteLLM proxy) in front with a fixed list of boxes and a fallback model, so a box that's off or busy is skipped.
  - llama-swap can load and unload models on demand on a single box.
- **Failure tolerance:** if one box is down, the router falls back to the small model on the other. Keep every model file on every box so either box can take any role.
- **Power:** two boxes run continuously draw roughly 330-380 W. On battery, keep one box on and wake the second only when needed.
- **Trust and privacy:**
  - Everyone in the household shares the same boxes, so decide together what is logged.
  - Keep RPC and the model API on the home network, never the internet.
- **Governance:** agree on who maintains what: software updates, keeping pooled boxes on the same llama.cpp build, and backups. Anyone who brought their own box decides whether it joins the household pool, and can take it out again.

### 3. A maker space or hacker space

- **Needs:** learning and experimentation, security research on members' own equipment, many short sessions, frequently changing hardware.
- **Shape:** a **mix**.
  - A few member-contributed boxes as replicas behind a router for day-to-day use.
  - Occasional RPC experiments on an isolated bench network for large models.
- **Join and leave:**
  - Boxes are lent, not donated. A member can reclaim theirs at any time, so the router config should tolerate boxes disappearing.
  - Mixed hardware (different memory, or non-BC-250 machines) is fine for replicas.
  - For an RPC split, give smaller boxes fewer layers (llama.cpp's tensor-split option) and keep the llama.cpp build identical.
  - There is no automatic discovery in stock llama.cpp RPC. The member list is a config file someone edits.
- **Failure tolerance:** replicas degrade gracefully. Treat RPC experiments as disposable.
- **Power:** budget per box, and switch off idle ones. A shared space usually has mains power, but heat in a small room adds up quickly.
- **Trust and privacy:**
  - **Don't join untrusted boxes into an RPC pool on a shared network.** The RPC server has no authentication, and llama.cpp warns never to run it on an open network. Any peer can return wrong results, and the protocol wasn't designed to withstand hostile peers.
  - Run RPC only on a separate, physically controlled bench switch or VLAN with no route to the members' LAN or the internet.
  - Members shouldn't send private data through boxes they don't control.
- **Governance:** a short written policy covering authorized testing only, own or permitted targets, who maintains the router, how boxes are labelled and returned, and what is logged. The space may set rules for its shared network, but a member's box remains under that member's control: they choose what it runs and can leave at any time.

### 4. A clinic, school or library

- **Needs:**
  - Reliable, boring service for staff or patrons.
  - Offline document search over the institution's own material.
  - Privacy obligations.
  - Predictable power use.
- **Shape:** **replicas plus specialized boxes. Avoid RPC pooling for production.**
  - Two identical boxes running the same proven model behind a router give failover and room for several users.
  - A separate box handles embeddings and document search.
  - Pooled models stay in testing until measured.
- **Join and leave:** the institution's own boxes are managed by the institution, changes are planned, and the router has a static list. New boxes are tested alone before being added. If staff or volunteers lend their own boxes, the same principles apply: lent, not surrendered; their decision; returnable at any time. Nobody should be required to bring a personal box.
- **Failure tolerance:** design for one box down at any time. Keep a spare box with all model files.
- **Power:** each box draws roughly 166-189 W. Plan battery runtime from your own wall-meter readings.
- **Trust and privacy:**
  - No outside boxes join.
  - The model API is reachable only on the internal network, behind access control.
  - RPC, if used at all, runs on a dedicated cable or switch.
  - Check local rules before putting sensitive records into any AI system, local or not.
- **Governance:**
  - A named role, not a specific person, owns updates.
  - Keep a written list of models in use, with their licenses.
  - State clearly that answers are assistance, not professional judgment.

### 5. An emergency or off-grid response team

- **Needs:**
  - Works with no internet and on solar or battery.
  - Fast answers from reference material.
  - Voice in noisy, hands-busy conditions.
  - Keeps going when boxes fail or get moved.
- **Shape:** **independent boxes first; pool only when there's power to spare.**
  - Every box carries the same small model, the solo 35B-A3B model and the same knowledge base, so any box can do any job.
  - A router with fallback turns several boxes into one endpoint.
  - RPC pooling is a luxury for when power is plentiful.
- **Join and leave:** boxes come and go with people and vehicles. Use a static router list with health checks and short timeouts, and never make one box's service depend on another's. A responder who brings their own box can pull it out at any time and still have a complete working system.
- **Failure tolerance:** assume boxes fail. Replicas plus identical model files on every box give the most resilience. A pooled model fails as soon as any member does.
- **Power:**
  - This is the binding constraint. Count watt-hours per box: one battery case of about 1,150 Wh usable runs one box for a few hours under load.
  - Run as few boxes as the job needs, switch off idle ones, and prefer the small model for routine work.
  - The 2.5 GbE switch draws about 9 W at most and can run from 12 V.
- **Trust and privacy:**
  - Team boxes only.
  - Isolate the team network.
  - RPC never on any network that strangers or other agencies share.
- **Governance:** a simple checklist covering who powers what, which box is the router, and how logs are handled after the event. Personal boxes go home with their keepers, along with their logs.

### 6. A neighbourhood or community mesh

- **Needs:** neighbours who each have a box choosing to share capacity, for example a shared larger model or extra capacity during an outage, while each household keeps its own box.
- **Shape:** **independent boxes behind shared routers, not one pooled model.**
  - Each person keeps running their own box.
  - A community router can send requests to any box whose keeper has opted in, and only within the limits that person sets (hours, models, battery reserve).
  - Pooling one model across strangers' boxes over RPC is **not recommended**: it can't be secured, it's a single failure domain, and it's slower.
- **Join and leave:**
  - Opt-in and opt-out at any time.
  - A participant leaving is normal, not an outage.
  - Heterogeneous boxes are fine because each one serves whatever model fits it.
  - Stock tools don't do automatic discovery. Keeping the router list by hand is a feature: it's explicit consent.
- **Failure tolerance:** good, as long as every household still has its own working box.
- **Power:** each household pays for and controls its own power. Agree on quiet hours or a battery-reserve threshold below which a box stops serving others.
- **Trust and privacy:**
  - **Never expose llama.cpp RPC on a shared switch or mesh.** It is unauthenticated, so bind it only to a cable or network you physically control.
  - Share only the model API (OpenAI-compatible HTTP), behind the router, with per-person keys and TLS if it crosses anyone else's network.
  - Whoever runs a box can see the prompts sent to it. Don't send anything private to a box you don't control.
  - Each household's own network stays separate from the community network.
- **Governance:**
  - A short shared agreement: participation is voluntary, use is lawful and defensive only, own systems or explicit permission only, no logging of others' prompts by default, and clear contacts for problems.
  - Decisions should be easy to make and easy to leave. The community coordinates; it doesn't take control of anyone's box.

## Security baseline for any cluster

- **llama.cpp RPC has no authentication or encryption.**
  - Bind workers to a dedicated back-channel interface (`ggml-rpc-server -H <back-channel IP>`).
  - Firewall the port to the head box's address only.
  - Never forward it, never expose it to a shared or public network, and never pool it with untrusted machines.
- Put the model API on the LAN only, behind a firewall, and add keys at the router if more than one household uses it.
- Run the same llama.cpp build on every pooled box. Update them together and test with a known prompt after each model load.
- Stop Ollama on boxes that are acting as RPC workers (Ollama itself can't do RPC).
- Every box stays solo-capable: its own models, its own knowledge base, its own power.

## Networking notes

- The BC-250 board has one gigabit Realtek port, USB 3.0 ports and a single M.2 slot used by the boot drive.
  - Faster links come from USB 3.0 2.5 GbE adapters (Realtek RTL8156B; check that `ethtool -i` shows the `r8152` driver).
  - Choose network equipment from vendors you trust.
- Community reports show RPC traffic during generation averaging around 100 Mbit/s. Generation is limited mostly by **latency**, not bandwidth.
  - A faster link mainly helps prompt processing and model loading.
  - Whether 2.5 GbE helps generation on Pithos is **untested**.
- For two boxes, a direct cable needs no switch. For three or more, use a dedicated switch or VLAN for the back channel, separate from the household or community LAN.
- Jumbo frames are untested here. Measure before enabling them.
- Getting the most from plain gigabit (untested): no switch for 2 nodes, 1GbE switch for 3+. See [CLUSTER-1GBE.md](CLUSTER-1GBE.md).

## Other software

| Tool | Status on BC-250 (from public reports) |
|---|---|
| llama.cpp RPC (Vulkan) | Works; the most-used option |
| Ollama | Single box only, no RPC |
| LiteLLM proxy | Router, load balancing and fallback across independent boxes |
| llama-swap | Swaps models on demand on one box; not a multi-box splitter |
| distributed-llama | Experimental Vulkan. Needs 2 or 4 boxes. Untested on BC-250 |
| exo | CPU-only on Linux |
| vLLM | No support for this GPU |
| Petals | Inactive project, CUDA-oriented |

## Help us replace theory with data

If you test any of this, please share:
- Your board settings (CU count, clocks, memory split).
- Your llama.cpp build.
- The model file and quant.
- Network type.
- Prompt and generation tokens per second.
- Wall watts.

Pull requests with measured numbers are very welcome.

> Pithos is for protecting and understanding your own systems and network, and for authorized testing only. It is not for anything illegal or for harming others.
