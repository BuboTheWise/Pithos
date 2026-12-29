#!/usr/bin/env python3
"""List, pin, and check N.O.M.A.D. images from the Pithos compose file."""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request

DIGEST_RE = re.compile(r"^sha256:[0-9a-f]{64}$")


def all_compose_images(path):
    """Return every image declared in the compose file, including profiled services."""
    images = []
    in_services = False
    with open(path, encoding="utf-8") as fh:
        for raw in fh:
            line = raw.split("#", 1)[0].rstrip()
            if line.startswith("services:"):
                in_services = True
                continue
            if not in_services:
                continue
            if line and not line.startswith(" ") and not line.startswith("\t"):
                break
            stripped = line.strip()
            if stripped.startswith("image:"):
                image = stripped.split(":", 1)[1].strip().strip("\"'")
                if image and image not in images:
                    images.append(image)
    return images


def compose_images(path, profiles=()):
    """Return image refs for services enabled by the given compose profiles.

    A service with no profiles is enabled by default. A profiled service is
    included only when one of its profiles was requested.
    """
    wanted = set(profiles)
    images = []
    service = None
    service_profiles = []
    in_services = False
    image = None

    def flush():
        if not service or not image:
            return
        if service_profiles and not (wanted & set(service_profiles)):
            return
        if image not in images:
            images.append(image)

    with open(path, encoding="utf-8") as fh:
        for raw in fh:
            line = raw.split("#", 1)[0].rstrip()
            if not line.strip():
                continue
            if line.startswith("services:"):
                in_services = True
                continue
            if not in_services:
                continue
            if line and not line.startswith(" ") and not line.startswith("\t"):
                break
            if line.startswith("  ") and not line.startswith("    ") and line.strip().endswith(":"):
                flush()
                service = line.strip()[:-1]
                service_profiles = []
                image = None
                continue
            stripped = line.strip()
            if service and stripped.startswith("profiles:"):
                service_profiles = re.findall(r"[A-Za-z0-9_-]+", stripped.split(":", 1)[1])
                continue
            if service and stripped.startswith("image:"):
                image = stripped.split(":", 1)[1].strip().strip("\"'")
    flush()
    return images


def archive_name(image):
    return image.replace("/", "_").replace(":", "_").replace("@", "_") + ".tar"


def split_image(image):
    if "@" in image:
        name, digest = image.split("@", 1)
        return name, None, digest
    if image.count(":") >= 1 and "/" in image.split(":")[0]:
        name, tag = image.rsplit(":", 1)
        return name, tag, None
    if ":" in image and "/" not in image:
        name, tag = image.rsplit(":", 1)
        return name, tag, None
    return image, "latest", None


def _get(url, headers):
    req = urllib.request.Request(url, headers=headers)
    last = None
    for attempt in range(5):
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return resp.headers, resp.read()
        except urllib.error.HTTPError as exc:
            last = exc
            if exc.code != 429 or attempt == 4:
                raise
            time.sleep(2 + attempt * 2)
    raise last


def resolve_digest(image, platform="linux/amd64"):
    """Resolve a compose image tag to a linux/amd64 digest."""
    name, tag, digest = split_image(image)
    if digest:
        if not DIGEST_RE.match(digest):
            raise SystemExit("not a sha256 digest: %s" % image)
        return digest
    if name.startswith("ghcr.io/"):
        registry = "ghcr.io"
        repo = name[len("ghcr.io/"):]
        token_url = "https://ghcr.io/token?service=ghcr.io&scope=repository:%s:pull" % repo
    else:
        registry = "registry-1.docker.io"
        repo = name if "/" in name else "library/" + name
        token_url = "https://auth.docker.io/token?service=registry.docker.io&scope=repository:%s:pull" % repo
    _hdrs, token_body = _get(token_url, {})
    token = json.loads(token_body)["token"]
    headers = {
        "Authorization": "Bearer " + token,
        "Accept": ", ".join([
            "application/vnd.oci.image.index.v1+json",
            "application/vnd.docker.distribution.manifest.list.v2+json",
            "application/vnd.oci.image.manifest.v1+json",
            "application/vnd.docker.distribution.manifest.v2+json",
        ]),
    }
    hdrs, body = _get("https://%s/v2/%s/manifests/%s" % (registry, repo, tag), headers)
    doc = json.loads(body)
    os_name, arch = platform.split("/", 1)
    for manifest in doc.get("manifests") or []:
        plat = manifest.get("platform") or {}
        if plat.get("os") == os_name and plat.get("architecture") == arch and not plat.get("variant"):
            digest = manifest.get("digest") or ""
            if DIGEST_RE.match(digest):
                return digest
    digest = hdrs.get("Docker-Content-Digest") or ""
    if not DIGEST_RE.match(digest):
        raise SystemExit("could not resolve a digest for %s" % image)
    return digest


def pinned_ref(image, digest):
    name, _tag, _digest = split_image(image)
    return "%s@%s" % (name, digest)


def load_pins(path):
    doc = json.load(open(path, encoding="utf-8"))
    pins = {}
    for row in doc.get("images") or []:
        pins[row["image"]] = row["digest"]
    return pins


def check_stick(compose, image_dir, profiles=()):
    images = compose_images(compose, profiles)
    if not images:
        print("no enabled compose images in %s" % compose, file=sys.stderr)
        return 1
    manifest_path = os.path.join(image_dir, "IMAGES.json")
    if not os.path.isfile(manifest_path):
        print("missing %s" % manifest_path, file=sys.stderr)
        return 1
    doc = json.load(open(manifest_path, encoding="utf-8"))
    recorded = {row.get("image"): row for row in doc.get("images") or []}
    missing = []
    for image in images:
        row = recorded.get(image)
        archive = os.path.join(image_dir, archive_name(image))
        digest = (row or {}).get("digest") or ""
        pinned = (row or {}).get("pinned") or ""
        if row is None or not os.path.isfile(archive) or not DIGEST_RE.match(digest) or not pinned.endswith(digest):
            missing.append(image)
    extra = sorted(set(recorded) - set(images))
    if missing or extra:
        if missing:
            print("compose images missing from the stick: %s" % ", ".join(missing), file=sys.stderr)
        if extra:
            print("stick archives are not in the compose file: %s" % ", ".join(extra), file=sys.stderr)
        return 1
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compose", required=True)
    parser.add_argument("--profile", action="append", default=[])
    parser.add_argument("--all", action="store_true", help="include profiled compose services")
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list")
    resolve = sub.add_parser("resolve")
    resolve.add_argument("image")
    sub.add_parser("resolve-all")
    check = sub.add_parser("check")
    check.add_argument("--image-dir", required=True)
    args = parser.parse_args(argv)
    images = all_compose_images(args.compose) if args.all else compose_images(args.compose, args.profile)
    if args.cmd == "list":
        for image in images:
            print(image)
        return 0
    if args.cmd == "resolve":
        print(resolve_digest(args.image))
        return 0
    if args.cmd == "resolve-all":
        failed = 0
        for image in images:
            try:
                digest = resolve_digest(image)
            except Exception as exc:
                print("%s UNRESOLVED %s" % (image, exc), file=sys.stderr)
                failed = 1
                continue
            if not DIGEST_RE.match(digest):
                print("%s UNRESOLVED bad digest" % image, file=sys.stderr)
                failed = 1
                continue
            print("%s %s" % (image, digest))
        return failed
    return check_stick(args.compose, args.image_dir, args.profile)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except urllib.error.URLError as exc:
        print("pithos_nomad_images: %s" % exc, file=sys.stderr)
        sys.exit(1)
