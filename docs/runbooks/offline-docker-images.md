# Offline N.O.M.A.D. images

The installer stick carries the base N.O.M.A.D. images as `docker save` archives. An air-gapped install loads those archives. It does not run `docker compose pull`.

## Stage the archives

```fish
tools/pithos-offline-docker.sh --target-usb /run/media/<user>/PITHOS-PAYLOAD
```

The script reads `nomad/compose.yml` and saves the services that have no profile: `ghcr.io/crosstalk-solutions/project-nomad:latest`, `mysql:8.0`, and `redis:7-alpine`. Dozzle and the disk collector stay optional and are not archived.

`skopeo` writes each archive straight onto the stick. If only `docker` is installed, the script pulls and then `docker save`s onto the stick; the daemon layer cache stays on the laptop. `--from-archives <dir>` copies archives that were saved earlier. `SHA256SUMS` and `IMAGES.json` record the result. A second run is a no-op when the checksums still match.

Archives land in `<mount>/nomad/images`.

## Offline install

`pithos install --offline` refuses to start if `nomad/images/SHA256SUMS` is missing or an archive hash does not match. Phase 5 then runs `docker load` for each archive. A compose pull is refused while `PITHOS_OFFLINE=1`. [UNVERIFIED on a BC-250]
