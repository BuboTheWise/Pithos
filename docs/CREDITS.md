# Standing on others' work

Pithos is about hardware, portability and power: a box that runs on a solar pack and works with no internet. It does not try to rebuild the knowledge layer. Other people already built that, did it well, and keep improving it.

## nyacom's BC-250 case

Pithos is built around [nyacom](https://github.com/nyacom)'s [AMD BC-250 Industrial Style Case for FlexATX](https://www.printables.com/model/1737913) ([backup copy](../third_party/nyacom-bc250-case/)). We did not design this case, and we do not own it. nyacom did the long work of making a compact, fully printable enclosure that uses the stock heatsink. We are supporting players in that ecosystem.

- **Buy the official printed kit** from [nyacom's eBay listing](https://www.ebay.com/itm/236997099720?var=537406080449) (U.S.). That is the best way to support them.
- **The canonical source** is [Printables model 1737913](https://www.printables.com/model/1737913). Please download, like, and post makes there. That page is the source of truth.
- **License:** [Creative Commons Attribution-NonCommercial-ShareAlike 4.0 International (CC BY-NC-SA 4.0)](https://creativecommons.org/licenses/by-nc-sa/4.0/legalcode). Credit nyacom, don't sell prints, and share adaptations under the same license. The case files are **not** covered by this repository's Apache-2.0 license. The full legal code is also in [third_party/nyacom-bc250-case/LICENSE.md](../third_party/nyacom-bc250-case/LICENSE.md).
- This repo keeps an unmodified [backup copy](../third_party/nyacom-bc250-case/) so a Pithos build can still be finished if the Printables page ever goes away. It is not a replacement for the upstream page. Improvements should go to nyacom first.

## Project N.O.M.A.D. (the knowledge layer)

[Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) ("NOMAD", from Crosstalk Solutions) describes itself as an offline-first knowledge and education server: Wikipedia, books, courses, maps and optional local AI, with no internet needed after install. Its home page is [projectnomad.us](https://www.projectnomad.us). It is licensed under Apache-2.0. At the time of writing its latest release is v1.35.2 (24 November 2026).

NOMAD is a management interface (it calls it the "Command Center") that installs and runs a set of existing open-source tools in Docker containers. According to its README:

| What it gives you | Built on |
|---|---|
| Offline Wikipedia, medical references, ebooks | [Kiwix](https://kiwix.org/) |
| AI chat with document upload and semantic search | [Ollama](https://ollama.com/) and [Qdrant](https://qdrant.tech/) (it can also use an OpenAI-compatible server such as llama.cpp) |
| Khan Academy courses with progress tracking | [Kolibri](https://learningequality.org/kolibri/) |
| Offline maps | [ProtoMaps](https://protomaps.com) |
| Encryption, encoding and analysis tools | [CyberChef](https://gchq.github.io/CyberChef/) |
| Notes | [FlatNotes](https://github.com/dullage/flatnotes) |

So most of the credit belongs to a chain of projects: the Kiwix, Kolibri and other open-source teams who make the content and tools, and the NOMAD team who package them so a non-expert can run them. Pithos benefits from all of it.

## Our stance

- **We integrate NOMAD on purpose, as the knowledge layer.** Pithos does not fork or rewrite what it does.
- **We design so NOMAD can improve without rework.** Pithos touches NOMAD only through its documented, normal interfaces: its install directory and content-disk location, and the AI Assistant setting that points at a remote Ollama or OpenAI-compatible server. Pithos adds nothing inside NOMAD's containers. When NOMAD ships a new version, Pithos re-runs its checklist instead of patching around it.
- **We link to them and credit them.** Every place Pithos mentions the library, it links to NOMAD and to the tools underneath.
- **We want to help NOMAD back.** Our plan is to:
  - send fixes and features upstream first, and keep Pithos-specific changes small and separate;
  - test NOMAD on BC-250 hardware and report what we find;
  - file clear bug reports with steps to reproduce, with personal details removed;
  - improve documentation where we find gaps.
- **We follow their contribution rules.** NOMAD asks contributors to [open an issue first](https://github.com/Crosstalk-Solutions/project-nomad/blob/main/CONTRIBUTING.md) for anything non-trivial, and says it may accept, change or decline any pull request. We respect that.
- **Pithos is an independent project.** It is not affiliated with Crosstalk Solutions, and NOMAD has not endorsed it. Nothing here implies a partnership.

## Things to know when using NOMAD on a Pithos box

These are NOMAD's own statements, repeated so builders aren't surprised:

- NOMAD's installer officially supports Debian-based systems. The [README](https://github.com/Crosstalk-Solutions/project-nomad/blob/main/README.md) says so.
- By design it has **no authentication**. NOMAD recommends controlling access at the network level and says it is not designed to be exposed directly to the internet.
- It says it has no built-in telemetry, and needs the internet only to install and when you choose to download more content.
- Its README encourages a "beefy, GPU-backed device" for the AI tools. A BC-250 setup points NOMAD at a separately running local model server, which NOMAD documents as a supported option.

## Other upstream projects Pithos depends on

[llama.cpp](https://github.com/ggml-org/llama.cpp) and [Ollama](https://ollama.com/) for inference, and the BC-250 community's documentation and measurements, including [awesome-bc250](https://github.com/kalpakprod/awesome-bc250) and [amd-bc250-docs](https://elektricm.github.io/amd-bc250-docs/hardware/specifications/). Pithos reports measurements back to them when it has something useful to share.
