# Ideas under development

> **These are ideas under development.** They are untested, may change or be dropped, and are **not** part of the supported Pithos build. The reference box is still one BC-250 in the clamshell, as in [HARDWARE.md](../HARDWARE.md) and [INSTALL.md](../INSTALL.md).

Park a note here when an idea is worth writing down but is not yet a project, a milestone, or a tested hardware path. Each idea gets its own page. Keep estimates dated. Do not move anything from here into the [MODELS.md](../MODELS.md) tested table.

| Idea | Working title | Status |
|---|---|---|
| [Tesla P40 model server](tesla-model-server.md) | Undecided (eight candidates on that page) | Idea only. Headless 1- or 2-card inference box that Pithos nodes can borrow for heavier models. |
| [Node roles and discovery](node-roles-and-discovery.md) | Pithos nodes that detect each other and their roles | Idea only. Starting roles: **General Purpose** (9B, interactive), **Headless** (35B-A3B, serves the LAN), optional **AI off** (no Ollama, still advertises). |
| [Wireless mesh](wireless-mesh.md) | Infrastructure-free wireless mesh between Pithos boxes | Idea only. No router, no ISP, no administrator. **Not** the reference setup (wired Cat6 / switch stays the reference). Optional protocol layer: [Reticulum (RNS)](wireless-mesh.md#protocol-layer-reticulum) for presence, capability ads, and prompt/response text. |
