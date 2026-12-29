# Offline wheelhouse

Python wheels for the offline install are downloaded onto the stick, not onto the laptop system disk.

## Stage the wheels

```fish
tools/pithos-offline-wheelhouse.sh --target-usb /run/media/<user>/PITHOS-PAYLOAD
```

The default requirements are `offline/wheelhouse-requirements.txt`: PyYAML, huggingface_hub, mempalace, and MemChorus. `pip download` resolves dependencies into `PITHOS-PAYLOAD/wheelhouse`. The directory also gets `SHA256SUMS` and `WHEELS.json`. A second run is a no-op when the checksums still match.

`--from-wheels <dir>` copies wheels that were already downloaded. CI uses that path.

## Offline install

`pithos install --offline` refuses to start if `wheelhouse/SHA256SUMS` is missing or a wheel hash does not match. Later install steps use:

```fish
pip install --no-index --find-links <usb-path>/wheelhouse <package>
```

The pinned Hermes source declares its Python dependencies only for Python 3.14. A target with an older Python will not get those wheels from that declaration. Record the target Python when the stick is built. [UNVERIFIED on a BC-250]
