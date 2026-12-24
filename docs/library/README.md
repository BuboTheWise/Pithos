# Pithos offline library

A small reading shelf that ships inside the repository, so every fresh offline Pithos checkout has something worth reading before anything is downloaded. It has two parts:

- **[`lore/`](lore/)**: nine public-domain myths and works of philosophy behind the project's names and outlook (about 0.7 MB).
- **[`essentials/`](essentials/)**: five U.S. Government practical manuals covering first aid, survival, emergency preparedness, food preservation and basic electricity (about 14.6 MB).

`essentials/` is the zero-dependency offline baseline: plain PDF files that any reader can open with no services running. [Project N.O.M.A.D.](https://github.com/Crosstalk-Solutions/project-nomad) handles the full multi-GB library (offline Wikipedia, medical references, books and courses) once its ZIM files are downloaded. This shelf does not replace N.O.M.A.D.; it covers the gap before N.O.M.A.D. content is installed, and works even if it never is.

The whole folder is about 15.3 MiB, under the 25 MB cap set for it.

## `lore/`: myths and ideas

Pithos (Greek *pithos*, a large storage jar) is named after the jar in Hesiod's story of Pandora. Every evil flew out, and only Elpis (Hope) stayed inside under the rim. Elpis is the name of the companion solar power case; Hermes, the messenger, is the name of the agent software the box runs; Athena's owl is echoed in the owl names of the BC-250 boxes. Prometheus, who gave fire and the arts to people, runs through several of these works. The philosophy titles speak to the project's self-reliance theme: knowing what is in your control, and standing on your own feet.

Each file is an EPUB 3 ebook built from the Project Gutenberg plain-text edition. The Gutenberg header, license and production notes were removed; the works themselves, with prefaces, introductions and notes where the edition has them, are reproduced in full. Every ebook ends with a "Source and License" page.

| File | Title | Author | Translator | Why it's here | Public-domain source | Size |
|---|---|---|---|---|---|---|
| [`lore/hesiod-works-and-days-theogony.epub`](lore/hesiod-works-and-days-theogony.epub) | *Works and Days* & *Theogony* | Hesiod | Hugh G. Evelyn-White (1914) | *Works and Days* tells the Pandora story: Prometheus steals fire, Pandora opens the jar (*pithos*), and Elpis (Hope) stays inside. *Theogony* gives the genealogy of the gods, including Prometheus. Also includes the short fragments of Hesiod's lost works that follow *Works and Days* in this edition, and the translator's endnotes. | [Project Gutenberg #348](https://www.gutenberg.org/ebooks/348) | 50 KiB |
| [`lore/aeschylus-prometheus-bound.epub`](lore/aeschylus-prometheus-bound.epub) | *Prometheus Bound* | Aeschylus | E. D. A. Morshead | Prometheus, chained to a rock for giving fire and the arts to humankind, and Hermes sent by Zeus to demand his submission. | [Project Gutenberg #8714](https://www.gutenberg.org/ebooks/8714) (play extracted) | 28 KiB |
| [`lore/homeric-hymns.epub`](lore/homeric-hymns.epub) | *The Homeric Hymns* | Anonymous | Hugh G. Evelyn-White (1914) | All 33 hymns plus the second hymn to Apollo, including the long *Hymn to Hermes* (IV) and the hymns *To Athena* (XI and XXVIII). | [Project Gutenberg #348](https://www.gutenberg.org/ebooks/348) (hymns extracted) | 73 KiB |
| [`lore/aesops-fables.epub`](lore/aesops-fables.epub) | *Aesop's Fables* (300 fables) | Aesop | George Fyler Townsend | Short, plain stories with a practical moral; old shared lore that needs no network. Includes the preface, life of Aesop, footnotes and index. | [Project Gutenberg #21](https://www.gutenberg.org/ebooks/21) | 97 KiB |
| [`lore/plato-apology.epub`](lore/plato-apology.epub) | *Apology* | Plato | Benjamin Jowett | Socrates defends free inquiry and the examined life before the Athenian court. Includes Jowett's introduction. | [Project Gutenberg #1656](https://www.gutenberg.org/ebooks/1656) | 35 KiB |
| [`lore/mary-shelley-frankenstein.epub`](lore/mary-shelley-frankenstein.epub) | *Frankenstein; or, The Modern Prometheus* | Mary Wollstonecraft Shelley | (original English) | The modern Prometheus story: a maker responsible for what he creates. The 1831 text as published by Project Gutenberg. | [Project Gutenberg #84](https://www.gutenberg.org/ebooks/84) | 189 KiB |
| [`lore/marcus-aurelius-meditations.epub`](lore/marcus-aurelius-meditations.epub) | *Meditations* | Marcus Aurelius | George Long | Stoic practice: focus on what is in your own control. Includes Long's biographical sketch and introduction; the indexes are omitted. | [Project Gutenberg #15877](https://www.gutenberg.org/ebooks/15877) | 159 KiB |
| [`lore/epictetus-enchiridion.epub`](lore/epictetus-enchiridion.epub) | *The Enchiridion* (Manual) | Epictetus | George Long | Opens with "Of things some are in our power, and others are not." | [Project Gutenberg #10661](https://www.gutenberg.org/ebooks/10661) (Encheiridion extracted) | 18 KiB |
| [`lore/ralph-waldo-emerson-self-reliance.epub`](lore/ralph-waldo-emerson-self-reliance.epub) | *Self-Reliance* (1841) | Ralph Waldo Emerson | (original English) | The self-reliance theme in plain words. | [Project Gutenberg #2944](https://www.gutenberg.org/ebooks/2944) (essay extracted from *Essays: First Series*) | 26 KiB |

All translators above published their translations before 1929, and the works are in the public domain in the United States.

`lore/` total: 691,554 bytes (about 0.66 MiB).

## `essentials/`: practical starter shelf

These are works of the U.S. Federal Government, which are not subject to copyright protection in the United States under [17 U.S.C. § 105](https://www.copyright.gov/title17/92chap1.html#105). They are kept as PDFs so the diagrams stay intact. Document metadata was rewritten to name the publishing agency; page content is unchanged apart from image recompression where noted.

| File | Title | Publisher | Why it's here | Source | Size |
|---|---|---|---|---|---|
| [`essentials/us-army-first-aid-fm-4-25-11.pdf`](essentials/us-army-first-aid-fm-4-25-11.pdf) | *First Aid*, FM 4-25.11 (with Change 1, 2004), 227 pages | Headquarters, Departments of the Army, the Navy, and the Air Force | Bleeding, breathing, shock, fractures, burns, environmental injuries, rescue and transport. | [Internet Archive: FM4-25x11](https://archive.org/details/FM4-25x11) | 2.94 MiB |
| [`essentials/us-army-survival-fm-21-76.pdf`](essentials/us-army-survival-fm-21-76.pdf) | *Survival*, FM 21-76, 233 pages | Headquarters, Department of the Army | Shelters, water procurement, firecraft, food, plants, navigation, signaling, and survival in different climates. Chapters 1-23. | [Internet Archive: FM2176USARMYSURVIVALMANUAL](https://archive.org/details/FM2176USARMYSURVIVALMANUAL) | 2.99 MiB |
| [`essentials/fema-are-you-ready.pdf`](essentials/fema-are-you-ready.pdf) | *Are You Ready? An In-depth Guide to Citizen Preparedness*, IS-22 (August 2004), 204 pages | Federal Emergency Management Agency (FEMA) | Emergency planning, disaster supplies kit, shelter, water sources and treatment, and hazard-specific guidance. Images recompressed to reduce size (22.1 MB original to 3.1 MiB). | [Internet Archive: FemaEmergencyHandbook-areYouReady](https://archive.org/details/FemaEmergencyHandbook-areYouReady) | 3.12 MiB |
| [`essentials/usda-complete-guide-to-home-canning.pdf`](essentials/usda-complete-guide-to-home-canning.pdf) | *Complete Guide to Home Canning*, Agriculture Information Bulletin No. 539, 170 pages | USDA Extension Service | Guides 1-7: principles, fruit, tomatoes, vegetables, poultry and meat, fermented foods and pickles, jams and jellies. Scanned grayscale edition. | [Internet Archive: completeguidetoh00unit](https://archive.org/details/completeguidetoh00unit) | 3.71 MiB |
| [`essentials/us-navy-neets-module-1-matter-energy-direct-current.pdf`](essentials/us-navy-neets-module-1-matter-energy-direct-current.pdf) | *Navy Electricity and Electronics Training Series, Module 1: Introduction to Matter, Energy, and Direct Current*, NAVEDTRA 14173 (September 1998), 283 pages | U.S. Navy | Basic electricity: matter, static electricity, magnetism, direct current, batteries, conductors and circuits. | [Internet Archive: NEETSModule01](https://archive.org/details/NEETSModule01) | 1.84 MiB |

`essentials/` total: 15,313,206 bytes (about 14.60 MiB).

These manuals are older editions. First-aid and food-preservation guidance changes over time, so check newer official guidance when you can get it.

## Formats

- EPUBs open in any EPUB reader (for example Foliate, Calibre or Thorium).
- PDFs open in any PDF viewer (for example Okular, Evince or a browser).
