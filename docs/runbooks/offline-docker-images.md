# Offline N.O.M.A.D. images

The installer stick carries the base N.O.M.A.D. images as `docker save` archives. An air-gapped install loads those archives. It does not run `docker compose pull`.

## Stage the archives

```fish
tools/pithos-offline-docker.sh --target-usb /run/media/<user>/PITHOS-PAYLOAD
```

The script reads the Pithos compose file `nomad/compose.yml` and saves every image an enabled service needs. A service with no profile is enabled by default. `--profile logs` or `--profile diskinfo` adds that optional service. Each image is resolved to a `linux/amd64` digest and saved as `repository@sha256:…`, then tagged in the archive with the compose image name so `docker load` restores the name compose expects.

`skopeo` writes each archive straight onto the stick. If only `docker` is installed, the script pulls the digest and then `docker save`s onto the stick; the daemon layer cache stays on the laptop. `--from-archives <dir> --pins <file>` copies archives that were saved earlier. `SHA256SUMS` and `IMAGES.json` record the compose image, the digest pin, and the archive hash. A second run is a no-op when the checksums still match and every compose image is present.

`pithos-offline-build.sh --target-usb` fails if any enabled compose image is missing from the stick or is not pinned by digest.

Archives land in `<mount>/nomad/images`.

## Offline install

`pithos install --offline` refuses to start if `nomad/images/SHA256SUMS` is missing, an archive hash does not match, or the archives do not match the enabled images in `nomad/compose.yml`. Phase 5 then runs `docker load` for each archive. A compose pull is refused while `PITHOS_OFFLINE=1`. [UNVERIFIED on a BC-250]
