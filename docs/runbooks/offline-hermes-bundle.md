# Offline Hermes bundle

The installer stick carries a git bundle of `hermes-agent` pinned to the full commit in `offline/image.lock`. The build never reads a live `~/.hermes/hermes-agent` checkout.

## Stage the bundle

```fish
python3 bin/pithos usb hermes
```

Or, against a mounted payload:

```fish
tools/pithos-offline-hermes.sh --target-usb /run/media/<user>/PITHOS-PAYLOAD
```

This writes `hermes/hermes-agent.bundle` and `hermes/PIN.json` (commit and SHA-256). A second run is a no-op when the pin already matches.

## Offline install

`pithos install --offline` refuses to start if the bundle or pin is missing, or if the hash does not match. Phase 7 then clones the bundle into the target user's `~/.hermes/hermes-agent` only when that directory does not exist. An existing checkout is left untouched. The phase does not run the network installer, `hermes setup`, or `hermes update`.

It writes a local Ollama config only when `~/.hermes/config.yaml` is absent, and installs the Pithos skill under `~/.hermes/skills/pithos/` only when that file is absent.

The Python environment that makes `hermes --version` work is the wheelhouse slice. Until that slice is on the stick, a restored source tree alone is not a finished Hermes install. [UNVERIFIED on a BC-250]
