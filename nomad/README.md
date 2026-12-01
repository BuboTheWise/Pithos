# N.O.M.A.D. stack on Pithos

Pithos runs [Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) (Crosstalk Solutions, Apache-2.0) from a **Pithos-maintained copy** of upstream's management compose file. Upstream's `install_nomad.sh` is Debian-only and interactive, so on CachyOS `pithos install` deploys this file directly. Decision D11 and REQ-NOM in [INSTALLER-REQUIREMENTS](../docs/INSTALLER-REQUIREMENTS.md) have the details.

| File | What it is |
|---|---|
| `upstream/management_compose.yaml` | Byte-identical copy of upstream `install/management_compose.yaml` at commit `27aa470` (2026-11-17). Only used for the diff. |
| `compose.yml` | The file Pithos deploys to `/opt/project-nomad/compose.yml`. Every change is marked `PITHOS:` and listed below. |

Check the diff with `diff -u nomad/upstream/management_compose.yaml nomad/compose.yml`. CI fails if the diff has a change that isn't in the table below.

## Service audit

Upstream compose has six services. N.O.M.A.D.'s admin creates more containers at runtime from its database (`database/seeders/service_seeder.ts`), not from compose. Upstream compose has **never** had an Ollama service: `git log -S ollama -- install/management_compose.yaml` is empty. `nomad_ollama` only exists if the admin creates it at runtime, which happens when someone installs the AI Assistant without a remote URL set. Pithos sets the remote URL first, so that container is never created (REQ-NOM-5). That is the scripted equivalent of "commenting out N.O.M.A.D.'s Ollama".

RAM figures are **[EST]** steady-state RSS at idle with light use. Story E2 replaces them with `docker stats --no-stream` readings from the reference box. Disk is the amd64 image size: compressed figures come from the registries on 2026-11-30, and unpacked figures are about 2.5× compressed **[EST]**.

| Service (container) | Verdict | Why | RAM typical | `mem_limit` | Image disk (compressed → unpacked) |
|---|---|---|---|---|---|
| `admin` (`nomad_admin`) | **Keep** | It is N.O.M.A.D.: the UI, API, downloads, RAG and the job workers. | ~0.35 GiB idle; peaks during ZIM embedding | **1g** | 568 MB → ~1.5 GB |
| `mysql` (`nomad_mysql`) | **Keep, tuned** | The admin's database (settings, services, KV store, the remote-Ollama URL). The stock 8.0 defaults use ~0.4 GiB, mostly performance_schema and the buffer pool. Pithos turns performance_schema off and sets a 64 MB buffer pool. | ~0.25 GiB | **384m** | 234 MB → ~0.6 GB; data ~0.2 GB |
| `redis` (`nomad_redis`) | **Keep** | BullMQ job queues for downloads and embedding. The admin won't start without it (`depends_on: service_healthy`). | < 30 MB | **128m** | 16 MB → ~45 MB |
| `dozzle` (`nomad_dozzle`) | **Optional, off** (profile `logs`, `--nomad-logs`) | A web log viewer. It publishes an **unauthenticated** port 9999 and mounts the Docker socket. `docker logs` and `journalctl` cover the same need. Off means the Settings → "Service Logs & Metrics" link is dead. | ~30 MB | 64m | 18 MB → ~45 MB |
| `updater` (`nomad_updater`) | **Drop** | In-UI self-update. It rewrites the image tag in `compose.yml` and recreates containers, which fights `pithos update` (drift on every run, so IDEM-1 fails). It also needs the Docker socket and write access to `/opt/project-nomad`. `pithos update` does `compose pull` + `up -d` instead. Dropping its shared volume makes the admin report the sidecar as unavailable, so the UI's update path turns off cleanly. | ~15 MB saved | n/a | 34 MB saved |
| `disk-collector` (`nomad_disk_collector`) | **Optional, off** (profile `diskinfo`, `--nomad-diskinfo`) | It only feeds the host disk-usage panel in Settings. It mounts the whole host `/` read-only. The admin's pre-download free-space check uses its own `fsSize` and doesn't need it. Off means that panel is empty. | ~10 MB | 32m | 7 MB → ~20 MB |

Dropping or disabling these three saves only about 55 MB of RAM. The reasons are security (two Docker-socket mounts, one host-root mount, one unauthenticated port) and having a single update path. The RAM savings come from tuning MySQL (about 0.15-0.2 GiB) and from never creating `nomad_ollama`.

### Runtime containers (created by the admin, not compose)

| Container | Pithos policy | RAM typical | Limit (applied by `pithos install` with `docker update`) | Disk |
|---|---|---|---|---|
| `nomad_ollama` | **Never created.** The remote URL is set before the AI Assistant can be installed. `pithos check` FAILs if it exists. | ~0.5 GiB+ saved **[EST]**, plus a ROCm image that only runs CPU-only on gfx1013 | n/a | ~3 GB+ image saved **[EST]** |
| `nomad_qdrant` (`qdrant/qdrant:v1.16`) | **Keep.** The admin installs it automatically when the remote Ollama URL is saved. It is the RAG vector store. | ~0.2 GiB with small collections. It grows with embedded chunks. | **768m** | 72 MB → ~0.2 GB; data on the content disk |
| `nomad_kiwix_server` (`kiwix-serve:3.8.1`) | **Keep** once content is chosen in Easy Setup. It is the offline library. | ~0.1 GiB. ZIM reads go through the page cache, which can be reclaimed. | **384m** | 26 MB → ~70 MB; ZIMs on the content disk |
| Supply Depot apps (CyberChef, Flatnotes, Kolibri, Stirling-PDF, Jellyfin, …) | **Not installed by Pithos.** They are user choice in the UI. Each one eats into the headroom row of the memory budget. Jellyfin and Stirling-PDF are the large ones, 0.3-1 GiB each **[EST]**. | n/a | none (WARN in `pithos check`) | per app |

**Embedding big ZIMs is the memory risk.** Qdrant keeps vectors in RAM by default. Full Wikipedia is millions of 768-dimension chunks, which is several GiB. The 768m limit turns that into an OOM-kill and restart of Qdrant instead of the model spilling to the CPU. For large ZIMs, use N.O.M.A.D.'s browse-only ("skip embedding") choice.

## Changes from upstream (the documented diff)

| # | Change | Reason |
|---|---|---|
| 1 | Header comment with the upstream source and commit | Provenance |
| 2 | `replaceme` → `${NOMAD_APP_KEY:?}`, `${NOMAD_URL:?}`, `${NOMAD_DB_PASSWORD:?}`, `${NOMAD_DB_ROOT_PASSWORD:?}` | Secrets are generated **once** into `/var/lib/pithos/nomad.env` (0600, hex only, so no `$` escaping) and passed with `--env-file`. The compose file holds no secrets and is the same on every box. `:?` makes compose refuse to start if a secret is missing, so it never starts on an empty password. |
| 3 | `mem_limit` on every service (admin 1g, mysql 384m, redis 128m, dozzle 64m, disk-collector 32m) | Memory budget |
| 4 | MySQL `command:` flags (performance_schema off, 64M buffer pool, 8M log buffer, 50 connections, table cache 256, no binlog) | Memory budget. A binlog isn't needed for a single-node local database. |
| 5 | `updater` service and the `nomad-update-shared` volume (top level and admin mount) removed | One update path (`pithos update`) |
| 6 | `dozzle` → `profiles: ["logs"]` | Off by default (unauthenticated port, Docker socket) |
| 7 | `disk-collector` → `profiles: ["diskinfo"]` | Off by default (host root mount) |
| 8 | `pull_policy: always` removed (admin, disk-collector) | Images change only during `pithos update`'s explicit `compose pull`. Then `up -d` never swaps an image behind the installer's back, which `--nomad-hold`, the pre-update MySQL dump and rollback all depend on (REQ-NUP). |

Not changed: images and tags (unpinned, D1), ports, `extra_hosts: host.docker.internal:host-gateway`, volumes and paths, healthchecks, log rotation.

## How N.O.M.A.D. reaches the host Ollama

- The admin already has `extra_hosts: host.docker.internal:host-gateway`. Pithos sets the remote URL to **`http://host.docker.internal:11434`**, which resolves to the `docker0` gateway (usually `172.17.0.1`). The URL holds no LAN IP, so it still works when DHCP changes the box's address.
- Ollama listens on `0.0.0.0:11434` when N.O.M.A.D. is on. ufw allows 11434 only from the Docker network subnets: `docker0` and `project-nomad_default`, read from `docker network inspect`, normally inside `172.16.0.0/12`. Other LAN hosts are refused unless `--serve-lan` is set.
- Scripted, after `nomad_admin` is healthy: `GET /api/ollama/remote-status`. If it isn't `{configured: true, connected: true}`, then `POST /api/ollama/configure-remote` with `{"remoteUrl": "http://host.docker.internal:11434"}`. The admin tests `/v1/models`, saves the URL, stops any `nomad_ollama`, and installs Qdrant. Both calls are idempotent.

## Resyncing with upstream

1. Copy the new upstream file over `upstream/management_compose.yaml` and note the commit.
2. Re-apply the changes above to `compose.yml`. `git merge-file nomad/compose.yml <old upstream> <new upstream>` does a three-way merge that keeps the Pithos edits.
3. Re-check the service audit for any new service: keep, drop or optional, with a reason, RAM, disk and a limit. Then update the budget in INSTALLER-REQUIREMENTS §4 REQ-NOM.
4. The installer does this check on every run: if upstream's current file has a service that isn't in `compose.yml` or in the dropped list, it prints `WARN nomad-upstream-drift` and keeps using the Pithos copy.
