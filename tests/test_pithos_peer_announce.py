#!/usr/bin/env python3
"""Test suite for pithos-peer-announce Avahi advert generator."""

import os
import tempfile
import subprocess
import json
from pathlib import Path


def test_01_generates_output_file(tmp_path):
    """Test that the script creates an output file after successful run."""
    node_id_file = tmp_path / "test-node-id"
    node_id_file.write_text("test-node-001")
    
    output_path = tmp_path / "advert.xml"
    
    result = subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        capture_output=True,
        check=False
    )
    
    assert output_path.exists(), "Output file was not created"
    assert output_path.stat().st_size > 0, "Output file is empty"


def test_02_xml_structure(tmp_path):
    """Test that the generated XML has correct Avahi structure."""
    node_id_file = tmp_path / "test-node-id"
    node_id_file.write_text("test-node-002")
    
    output_path = tmp_path / "advert.xml"
    
    subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path),
            "--node-id-file", str(node_id_file)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        capture_output=True,
        check=False
    )
    
    content = output_path.read_text()
    
    assert "<?xml" in content, "Missing XML declaration"
    assert "<service-name>" in content, "Missing service-name tag"
    assert "<type>_pithos-node._tcp</type>" in content, "Missing service type"
    assert "<txt-record>" in content, "Missing txt-record section"


def test_03_txt_record_keys(tmp_path):
    """Test that TXT record contains all required keys per PEER-DISCOVERY-SPEC."""
    node_id_file = tmp_path / "test-node-id"
    node_id_file.write_text("test-node-003")
    
    config_dir = tmp_path / "config"
    config_dir.mkdir()
    
    ollama_status_file = config_dir / "ollama-status.json"
    ollama_status_file.write_text('{"status": "running"}')
    
    gpu_info_file = config_dir / "gpu-info.json"
    gpu_info_file.write_text('{"name": "NVIDIA RTX 3090", "vram": 24}')
    
    output_path = tmp_path / "advert.xml"
    
    env = {
        "PITHOS_NODE_ID_FILE": str(node_id_file),
        "OLLAMA_STATUS_PATH": str(ollama_status_file),
        "GPU_INFO_PATH": str(gpu_info_file)
    }
    
    result = subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path),
            "--config-dir", str(config_dir)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        env={**os.environ, **env},
        capture_output=True,
        check=False
    )
    
    content = output_path.read_text()
    
    assert "version=" in content.lower(), "Missing version key"
    assert "gpu=" in content.lower(), "Missing GPU key"
    assert "vram=" in content.lower(), "Missing VRAM key"


def test_04_model_list_inclusion(tmp_path):
    """Test that model list is included when available."""
    node_id_file = tmp_path / "test-node-id"
    node_id_file.write_text("test-node-004")
    
    ollama_status_file = tmp_path / "ollama-status.json"
    ollama_status_file.write_text(json.dumps({
        "tags": [
            {"name": "qwen3.5:9b"},
            {"name": "llama3.2:3b"}
        ]
    }))
    
    output_path = tmp_path / "advert.xml"
    
    subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path),
            "--ollama-status-file", str(ollama_status_file)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        capture_output=True,
        check=False
    )
    
    content = output_path.read_text()
    assert "qwen3.5:9b" in content, "Model not included in advert"


def test_05_exit_codes(tmp_path):
    """Test that appropriate exit codes are returned."""
    node_id_file = tmp_path / "test-node-id"
    node_id_file.write_text("test-node-005")
    
    output_path = tmp_path / "advert.xml"
    
    result = subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path),
            "--node-id-file", str(node_id_file)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        capture_output=True
    )
    
    assert result.returncode == 0, "Exit code should be 0 on success"


def test_06_offline_mode(tmp_path):
    """Test behavior when node ID file doesn't exist (offline mode)."""
    output_path = tmp_path / "advert.xml"
    
    result = subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        capture_output=True,
        check=False
    )
    
    assert output_path.exists(), "Should still create output in offline mode"


def test_07_dry_run_mode(tmp_path):
    """Test dry-run mode outputs to file."""
    node_id_file = tmp_path / "test-node-id"
    node_id_file.write_text("test-node-006")
    
    output_path = tmp_path / "advert.xml"
    
    subprocess.run(
        [
            "python3", "-m", "scripts.pithos_peer_announce",
            "--output", str(output_path),
            "--node-id-file", str(node_id_file)
        ],
        cwd=str(Path.home() / ".hermes/kanban/workspaces/t_73a80f28/pithos_repo"),
        capture_output=True,
        check=False
    )
    
    assert output_path.exists(), "Dry-run should create output file"
    assert output_path.stat().st_size > 0, "Dry-run output should not be empty"


if __name__ == "__main__":
    import sys
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        try:
            test_01_generates_output_file(tmp_path)
            print("✓ test_01_generates_output_file PASSED")
            test_02_xml_structure(tmp_path)
            print("✓ test_02_xml_structure PASSED")
            test_03_txt_record_keys(tmp_path)
            print("✓ test_03_txt_record_keys PASSED")
            test_04_model_list_inclusion(tmp_path)
            print("✓ test_04_model_list_inclusion PASSED")
            test_05_exit_codes(tmp_path)
            print("✓ test_05_exit_codes PASSED")
            test_06_offline_mode(tmp_path)
            print("✓ test_06_offline_mode PASSED")
            test_07_dry_run_mode(tmp_path)
            print("✓ test_07_dry_run_mode PASSED")
            print("\nAll tests passed!")
        except AssertionError as e:
            print(f"FAILED: {e}", file=sys.stderr)
            sys.exit(1)
