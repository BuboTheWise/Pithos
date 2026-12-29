# Offline wheelhouse

Python wheels for the offline install are downloaded onto the stick, not onto the laptop system disk.

## Stage the wheels

```fish
tools/pithos-offline-wheelhouse.sh --target-usb /run/media/<user>/PITHOS-PAYLOAD
```

The default requirements are `offline/wheelhouse-requirements.txt`: PyYAML, huggingface_hub, and mempalace. MemChorus is not published on PyPI, so the script builds that wheel from the commit pinned in `offline/image.lock` (or from `repos/MemChorus.bundle` when that bundle is already on the stick) and downloads its `mcp` extra. Wheels are downloaded for CPython 3.14 and x86_64, which is the CachyOS system Python. When `hermes/hermes-agent.bundle` is already on the stick, the pinned Hermes wheel and its Linux dependency wheels are added too. Hermes does not support a normal wheel build, so the stick build sets `HERMES_NIX_BUILD=1`. Dependency markers are evaluated for Linux x86_64 and the target Python, so Windows-only packages stay out of the wheelhouse. `SHA256SUMS` and `WHEELS.json` record the result. A second run is a no-op when the checksums still match and the MemChorus and Hermes wheels are present.

`--from-wheels <dir>` copies wheels that were already downloaded. CI uses that path.

## Offline install

`pithos install --offline` refuses to start if `wheelhouse/SHA256SUMS` is missing or a wheel hash does not match. Later install steps use:

```fish
pip install --no-index --find-links <usb-path>/wheelhouse <package>
```

Offline phase 7 then creates `~/.local/share/pithos/hermes-venv` with `pip install --no-index --find-links <wheelhouse> hermes-agent` and links `~/.local/bin/hermes`. `hermes --version` must succeed with no network. An existing `~/.hermes/hermes-agent` checkout is still left untouched. [UNVERIFIED on a BC-250]
