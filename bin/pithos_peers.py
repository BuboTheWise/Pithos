#!/usr/bin/env python3
"""Peer discovery handler for Pithos CLI."""

import subprocess
import json
import os
import sys
import time
from typing import Dict, List, Optional, Any


def get_self_node_id() -> str:
    """Get this node's own ID to filter from the roster.
    
    Reads /etc/pithos/node-id or generates a UUID if not set.
    """
    try:
        with open('/etc/pithos/node-id', 'r') as f:
            return f.read().strip()
    except FileNotFoundError:
        pass
    
    import uuid
    self_id = uuid.uuid4().hex[:8]
    
    try:
        os.makedirs('/etc/pithos', exist_ok=True)
        with open('/etc/pithos/node-id', 'w') as f:
            f.write(self_id)
    except OSError:
        pass
    
    return self_id


def parse_avahi_output(output: str) -> List[Dict[str, Any]]:
    """Parse Avahi browse output to extract peer information.
    
    Args:
        output: Raw stdout from avavi-browse -rptk
        
    Returns:
        List of dicts with ipv4, port, and metadata.
    """
    peers = []
    
    # Avahi output has groups separated by asterisks
    lines = output.strip().split('\n')
    
    current_group = []
    for line in lines:
        if line.startswith('****'):
            if current_group:
                _process_avahi_group(current_group)
            current_group = []
        elif line.strip() and not line.startswith(' '):
            # Skip continuation lines or empty, only add substantive lines
            pass
        elif current_group is not None and line.strip():
            current_group.append(line.strip())
    
    if current_group:
        _process_avahi_group(current_group)
    
    return peers


def _process_avahi_group(lines: List[str]):
    """Process a single Avahi group to extract peer addresses.
    
    Args:
        lines: Lines for one peer (group from avahi-browse)
        
    Returns:
        Appends to global _current_peers list if IPv4 is found
    """
    if len(lines) < 3:
        return
    
    ipv4 = None
    
    for line in lines:
        # Address family pattern: "   ADDRESS=ipv4:x.x.x.x:port" or similar
        match = re.search(r'ADDRESS=(\w+):(.*?)(?:$|$)', line)
        if match:
            addr_type = match.group(1)
            addr_value = match.group(2).strip()
            
            if addr_type == 'ipv4':
                ipv4_match = re.search(r'(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}):(\d+)', addr_value)
                if ipv4_match:
                    ipv4 = f"{ipv4_match.group(1)}:{ipv4_match.group(2)}"
    
    # Parse TXT records for keys like node_id=xxx
    txt_keys = {}
    for line in lines:
        if 'TXT=' in line or '=KEYS=TEXT' in line:
            # Extract key=value pairs from TXT record
            parts = line.split('=', 1)
            if len(parts) == 2 and 'node_id' in parts[0].lower():
                key, value = parts[0].strip(), parts[1].strip()
                txt_keys[key.lower()] = value
    
    # Filter out localhost addresses
    if ipv4 and not str(ipv4).startswith(('127.', '0.')):
        _current_peers.append({
            'ipv4': ipv4.split(':')[0],
            'port': int(ipv4.split(':')[-1]),
            'ollama_url': f"http://{ipv4}",
            'txt_keys': txt_keys
        })


def run_peers(args):
    """Main handler for pithos peers command.
    
    This function:
    1. Optionally runs Avahi browse to discover local network peers
    2. Parses peer addresses from SRV records  
    3. Builds a roster JSON with schema pithos.peers/1
    4. Optionally probes each peer's /api/tags endpoint
    
    Args:
        args: Namespace object with --dry-run, --json, --probe attributes
        
    Returns:
        Exit code (0=success, 1=error)
    """
    dry_run = getattr(args, 'dry_run', False)
    output_json = getattr(args, 'output_json', True)
    do_probe = getattr(args, 'do_probe', False)
    
    # Default timeout for Avahi browse
    timeout_s = getattr(args, 'timeout_s', 3)
    
    # In offline tests/dry-run mode: no actual discovery
    if dry_run:
        print("[PEERS] Dry-run mode - skipping actual discovery", file=sys.stderr)
        
        roster = {
            'schema': 'pithos.peers/1',
            'generated_at': time.strftime('%Y-%m-%dT%H:%M:%S%z', time.gmtime()),
            'self': {'node_id': get_self_node_id()},
            'peers': []
        }
        
        if output_json:
            print(json.dumps(roster, indent=2))
        
        return 0
    
    # Import urllib here (avoids import-time issues)
    try:
        import urllib.request
    except ImportError:
        import urllib2 as urllib
    
    try:
        # Run Avahi browse with timeout
        result = subprocess.run(
            ["avavi-browse", "-rptk", "_pithos-node._tcp"],
            capture_output=True,
            text=True,
            timeout=timeout_s
        )
    except FileNotFoundError:
        print("[PEERS] ERROR: avahi-browse not found. Please install avahi-utils.", file=sys.stderr)
        return 1
    except subprocess.TimeoutExpired:
        print("[PEERS] ERROR: Avavi browse timed out after {}s".format(timeout_s), file=sys.stderr)
        return 1
    
    # Check for errors from Avahi
    if result.returncode != 0:
        stderr = result.stderr[:500] if result.stderr else "Unknown error"
        print("[PEERS] ERROR: avavi returned code {}: {}".format(result.returncode, stderr), file=sys.stderr)
        return 1
    
    avahi_output = result.stdout
    
    # Parse the Avahi output for peer addresses
    global _current_peers
    _current_peers = []
    
    peers = parse_avahi_output(avahi_output)
    
    if not _current_peers:
        print("[PEERS] No Pithos peers discovered on local network", file=sys.stderr)
        
        roster = {
            'schema': 'pithos.peers/1',
            'generated_at': time.strftime('%Y-%m-%dT%H:%M:%S%z', time.gmtime()),
            'self': {'node_id': get_self_node_id()},
            'peers': []
        }
        
        if output_json:
            print(json.dumps(roster, indent=2))
        
        return 0
    
    # Build roster with peer info
    self_node_id = get_self_node_id()
    roster = {
        'schema': 'pithos.peers/1',
        'generated_at': time.strftime('%Y-%m-%dT%H:%M:%S%z', time.gmtime()),
        'self': {'node_id': self_node_id},
        'peers': []
    }
    
    for peer in _current_peers:
        ollama_url = f"http://{peer['ipv4']}:{peer['port']}"
        
        # Probe if requested
        probe_result = None
        if do_probe:
            try:
                tags_url = f"{ollama_url}/api/tags"
                start_time = time.time()
                
                try:
                    with urllib.request.urlopen(tags_url, timeout=2) as response:
                        elapsed = (time.time() - start_time) * 1000
                        
                        if response.status == 200:
                            data = json.loads(response.read().decode('utf-8'))
                            models = [m['name'] for m in data.get('models', []) 
                                      if m.get('name') and m['name'].lower() != '<no value>']
                            
                            probe_result = {
                                'reachable': True,
                                'latency_ms': round(elapsed, 2),
                                'models': models
                            }
                except (urllib.error.URLError, urllib.error.HTTPError, ConnectionError) as e:
                    probe_result = {'reachable': False, 'error': str(e)[:100]}
                    
            except Exception as e:
                probe_result = {'reachable': False, 'error': str(e)[:100]}
        
        roster['peers'].append({
            'node_id': peer.get('txt_keys', {}).get('node_id', '') or '',
            'ipv4': peer['ipv4'],
            'port': peer['port'],
            'ollama_url': ollama_url,
            'probe_result': probe_result if do_probe else None
        })
    
    # Output roster
    if output_json:
        print(json.dumps(roster, indent=2))
    
    return 0
