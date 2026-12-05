# Archive

Material that no longer describes the current Pithos design but still has reference value. Nothing in here is maintained. Don't build from it without checking the current docs first.

**Current design:** one BC-250 in a Koah **clamshell** case that runs with the lid open ([HARDWARE.md](../HARDWARE.md)), **CachyOS** as the supported OS ([INSTALL.md](../INSTALL.md)), the tested model list in [MODELS.md](../MODELS.md), and the [Elpis](../elpis/README.md) solar power case.

| Item | What it was | Why it's archived | Still useful for |
|---|---|---|---|
| [closed-case-apache-nyacom/](closed-case-apache-nyacom/HARDWARE-SINGLE.md) | Closed-case single unit: unmodified [nyacom](https://github.com/nyacom) FlexATX case ([backup copy](../../third_party/nyacom-bc250-case/)) inside a vented Apache 5800, pull fan, external hood, reed-switch caps; 1G/5GbE cluster wiring. Includes its D2 diagrams, BOM CSVs and the `airflow_calc.py`, `make_svgs.py`, `nyacom_measure.py`, `render_diagrams.sh` tools. | Replaced by the open-lid clamshell design. | STL measurements of [nyacom's case](../../third_party/nyacom-bc250-case/), airflow math, fan and filter research, cluster cabling and switch notes. |
| [INSTALL-DEBIAN13.md](INSTALL-DEBIAN13.md) | The original Debian 13 + backports install guide. | CachyOS is now the supported OS. Debian is best effort and **untested**. | Anyone attempting the Debian appendix in INSTALL.md. |
| [MODEL-COMPARISON.md](MODEL-COMPARISON.md) | Qualitative Hermes agent scores for three models. | Estimates, not measurements, and it contradicted the model list. | The scoring rubric and five-task method. |
| [PROPOSAL-optional-clustering-hermes-65k.md](PROPOSAL-optional-clustering-hermes-65k.md) | Proposal for 2-box clustering of a 27B model at 65k context for Hermes. | Written against the dropped closed-case design. Clustering itself is still milestone M4. | Single-box baseline notes for the 9B model; cluster success criteria. |

The archived tools still run from their new location (`docs/archive/closed-case-apache-nyacom/tools/`); their output paths were updated to the archived `diagrams/` folder.
