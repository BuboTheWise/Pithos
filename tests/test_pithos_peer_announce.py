#!/usr/bin/env python3
"""Test suite for scripts/pithos-peer-announce (issue #139).

The generator lives at `scripts/pithos-peer-announce` (hyphenated name, not
importable as a module), so tests run it directly as a subprocess instead of
`python3 -m scripts.pithos_peer_announce`. Inputs are controlled through the
documented hooks only:

  * the PITHOS_NODE_ID_FILE env var for the node-id path (spec section 2)
  * a stubbed `curl` placed first on PATH, which drives the Ollama state and
    model list deterministically ("Required Testing" in issue #139)
  * the --output / --dry-run CLI flags
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[1]
SCRIPT = REPO_ROOT / "scripts" / "pithos-peer-announce"
HEX8_RE = re.compile(r"[0-9a-f]{8}")

# The 11 TXT keys the spec advert carries in the untruncated case.
SPEC_KEYS = [
    "version", "node_id", "role", "gpu", "vram_gb", "ram_gb",
    "ollama_port", "ollama", "hermes_port", "models", "skills",
]


def run_announce(args, env_extra=None, timeout=60):
    """Run the generator directly; never leak an inherited node-id path."""
    env = dict(os.environ)
    env.pop("PITHOS_NODE_ID_FILE", None)
    if env_extra:
        env.update(env_extra)
    return subprocess.run(
        [sys.executable, str(SCRIPT), *args],
        cwd=str(REPO_ROOT),
        capture_output=True, text=True, timeout=timeout, env=env,
    )


def stub_curl(tmpdir: Path, body: str = "", exit_code: int = 0):
    """Put a fake `curl` first on PATH that prints `body`, exits `exit_code`.

    The generator probes Ollama with `curl -s --max-time 2 <tags-url>`; this
    stub makes online/offline states fully deterministic for the tests.
    """
    bin_dir = tmpdir / "bin"
    bin_dir.mkdir(parents=True, exist_ok=True)
    payload = bin_dir / "stub-response.json"
    payload.write_text(body)
    curl = bin_dir / "curl"
    curl.write_text(f'#!/bin/sh\ncat "{payload}"\nexit {exit_code}\n')
    curl.chmod(0o755)
    return {"PATH": f"{bin_dir}:{os.environ.get('PATH', '')}"}


def tags_body(models):
    """Render a model-name list as an Ollama /api/tags response body."""
    return json.dumps({"models": [{"name": m} for m in models]})


def parse_advert(path: Path) -> ET.Element:
    """Parse the generated advert; raises if it is not well-formed XML."""
    return ET.parse(path).getroot()


def txt_records_of(root: ET.Element):
    return [el.text or "" for el in root.iter("txt-record")]


def records_to_dict(records):
    out = {}
    for record in records:
        key, _, value = record.partition("=")
        out[key] = value
    return out


def test_01_generates_output_file(tmp_path):
    """The script writes a non-empty advert file on a successful run."""
    env = stub_curl(tmp_path, exit_code=7)  # Ollama unreachable
    output = tmp_path / "advert.xml"
    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr
    assert output.exists(), "Output file was not created"
    assert output.stat().st_size > 0, "Output file is empty"
    assert output.read_text().startswith("<?xml"), "Missing XML declaration"


def test_02_xml_structure(tmp_path):
    """Advert matches the Avahi structure from PEER-DISCOVERY-SPEC section 2.4."""
    node_id = "3f9a1c2e"  # example id from the spec
    env = stub_curl(tmp_path, body=tags_body(["qwen3.5:9b", "llama3.2:3b"]), exit_code=0)
    (tmp_path / "node-id").write_text(node_id)
    env["PITHOS_NODE_ID_FILE"] = str(tmp_path / "node-id")
    output = tmp_path / "advert.xml"

    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr

    root = parse_advert(output)  # not well-formed XML -> fail here
    assert root.tag == "service-group"

    name = root.find("name")
    assert name is not None and name.text == f"pithos-{node_id}"
    assert name.get("replace-wildcards") == "no"

    service = root.find("service")
    assert service is not None
    type_el = service.find("type")
    assert type_el is not None and type_el.text == "_pithos-node._tcp"
    port_el = service.find("port")
    assert port_el is not None and port_el.text == "11434"

    records = txt_records_of(root)
    # One <txt-record> per key (spec section 2.4): >= 11 elements even in the
    # minimal case, which is exactly what the issue's verification gate counts.
    assert len(records) >= 11
    fields = records_to_dict(records)
    for key in SPEC_KEYS:
        assert key in fields, f"Missing TXT key: {key}"
    assert fields["node_id"] == node_id


def test_03_txt_record_keys(tmp_path):
    """Every spec TXT key is present with sane fixed-field values."""
    env = stub_curl(tmp_path, body=tags_body(["qwen3.5:9b"]), exit_code=0)
    (tmp_path / "node-id").write_text("a1b2c3d4")
    env["PITHOS_NODE_ID_FILE"] = str(tmp_path / "node-id")
    output = tmp_path / "advert.xml"

    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr

    fields = records_to_dict(txt_records_of(parse_advert(output)))
    assert set(fields) == set(SPEC_KEYS), f"Unexpected TXT keys: {sorted(fields)}"
    assert fields["version"] == "1"
    assert fields["ollama_port"] == "11434"
    assert fields["hermes_port"] == "0"
    assert fields["node_id"] == "a1b2c3d4"
    assert fields["ollama"] == "on"
    # role defaults to worker; gpu/vram/ram are reported as whole numbers.
    assert fields["role"] and fields["role"].islower()
    int(fields["vram_gb"])
    int(fields["ram_gb"])


def test_04_model_list_inclusion(tmp_path):
    """Model names from the Ollama tags response land in the models field."""
    env = stub_curl(tmp_path, body=tags_body(["qwen3.5:9b", "llama3.2:3b"]), exit_code=0)
    (tmp_path / "node-id").write_text("deadbeef")
    env["PITHOS_NODE_ID_FILE"] = str(tmp_path / "node-id")
    output = tmp_path / "advert.xml"

    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr

    fields = records_to_dict(txt_records_of(parse_advert(output)))
    assert fields["models"] == "qwen3.5:9b,llama3.2:3b"
    assert fields["ollama"] == "on"


def test_05_node_id_created_and_reused(tmp_path):
    """Missing node-id file: an id is generated, persisted, and reused."""
    node_id_file = tmp_path / "node-id"  # does not exist yet
    env = stub_curl(tmp_path, exit_code=7)
    env["PITHOS_NODE_ID_FILE"] = str(node_id_file)

    first = tmp_path / "advert-1.xml"
    result = run_announce(["--output", str(first)], env_extra=env)
    assert result.returncode == 0, result.stderr
    assert node_id_file.exists(), "Generated node id was not persisted"
    generated = node_id_file.read_text().strip()
    assert HEX8_RE.fullmatch(generated), f"Not 8 lowercase hex: {generated!r}"
    fields1 = records_to_dict(txt_records_of(parse_advert(first)))
    assert fields1["node_id"] == generated

    second = tmp_path / "advert-2.xml"
    mtime_before = node_id_file.stat().st_mtime_ns
    result = run_announce(["--output", str(second)], env_extra=env)
    assert result.returncode == 0, result.stderr
    fields2 = records_to_dict(txt_records_of(parse_advert(second)))
    assert fields2["node_id"] == generated, "Second run must reuse the same node_id"
    assert node_id_file.stat().st_mtime_ns == mtime_before, "Node id file was rewritten"


def test_06_offline_mode(tmp_path):
    """Ollama unreachable: advert still written with ollama=off."""
    env = stub_curl(tmp_path, body="", exit_code=7)
    output = tmp_path / "advert.xml"

    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, "Offline mode must still exit 0"
    fields = records_to_dict(txt_records_of(parse_advert(output)))
    assert fields["ollama"] == "off"
    assert fields["models"] == ""


def test_07_dry_run_mode(tmp_path):
    """--dry-run prints the advert to stdout and writes no file."""
    env = stub_curl(tmp_path, exit_code=7)
    output = tmp_path / "advert.xml"

    result = run_announce(["--dry-run", "--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr
    assert "<service-group>" in result.stdout
    # The issue's verification gate: grep -c '<txt-record>' >= 11.
    assert result.stdout.count("<txt-record>") >= 11
    assert not output.exists(), "Dry run must not create the output file"


def test_08_truncation_respects_byte_budget(tmp_path):
    """A huge model list is truncated so the TXT record stays under 400 bytes."""
    many_models = [f"verylongmodelname{i:03d}:latest" for i in range(30)]
    env = stub_curl(tmp_path, body=tags_body(many_models), exit_code=0)
    (tmp_path / "node-id").write_text("cafe1234")
    env["PITHOS_NODE_ID_FILE"] = str(tmp_path / "node-id")
    output = tmp_path / "advert.xml"

    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr

    records = txt_records_of(parse_advert(output))
    fields = records_to_dict(records)
    assert fields.get("models_truncated") == "1", "Truncation flag missing"
    # Avahi joins TXT fields with single spaces; the joined payload must fit.
    joined = " ".join(records)
    assert len(joined.encode("utf-8")) <= 400, f"TXT record too large: {len(joined)} bytes"
    kept = [m for m in fields["models"].split(",") if m]
    assert 0 < len(kept) < len(many_models), "Model list should shrink but not vanish"


def test_09_xml_escaping(tmp_path):
    """Model names containing &, <, > are escaped so the XML stays well-formed."""
    env = stub_curl(tmp_path, body=tags_body(["a&b<c>d"]), exit_code=0)
    (tmp_path / "node-id").write_text("0badf00d")
    env["PITHOS_NODE_ID_FILE"] = str(tmp_path / "node-id")
    output = tmp_path / "advert.xml"

    result = run_announce(["--output", str(output)], env_extra=env)
    assert result.returncode == 0, result.stderr

    raw = output.read_text()
    assert "a&amp;b&lt;c&gt;d" in raw, "Special characters were not escaped"
    parse_advert(output)  # raises if malformed -- this is the real assertion


def test_10_unchanged_advert_is_not_rewritten(tmp_path):
    """Identical output leaves the existing file untouched (atomic write skipped)."""
    env = stub_curl(tmp_path, body=tags_body(["qwen3.5:9b"]), exit_code=0)
    (tmp_path / "node-id").write_text("deadbeef")
    env["PITHOS_NODE_ID_FILE"] = str(tmp_path / "node-id")
    output = tmp_path / "advert.xml"

    first = run_announce(["--output", str(output)], env_extra=env)
    assert first.returncode == 0, first.stderr
    before_content = output.read_text()
    before_mtime = output.stat().st_mtime_ns

    time.sleep(1.2)  # mtime granularity guard
    second = run_announce(["--output", str(output)], env_extra=env)
    assert second.returncode == 0, second.stderr
    assert output.read_text() == before_content, "Content changed between identical runs"
    assert output.stat().st_mtime_ns == before_mtime, "File rewritten despite identical content"


if __name__ == "__main__":
    import tempfile

    failures = 0
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        for i, test_fn in enumerate(tests):
            sub = root / f"case_{i:02d}"
            sub.mkdir()
            try:
                test_fn(sub)
                print(f"PASS  {test_fn.__name__}")
            except AssertionError as exc:
                failures += 1
                print(f"FAIL  {test_fn.__name__}: {exc}")
            except Exception as exc:  # noqa: BLE001 - report any failure verbatim
                failures += 1
                print(f"ERROR {test_fn.__name__}: {type(exc).__name__}: {exc}")
    sys.exit(1 if failures else 0)
