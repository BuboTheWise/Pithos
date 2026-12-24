---
name: pithos-install
description: >
  This skill enables a local Hermes agent to safely install pithos on a CachyOS BC-250.
  It performs a deterministic, idempotent installation by invoking the pithos CLI and
  handling all exit codes appropriately (0 = converged, 2 = preflight fail, 3 = reboot
  required, 4 = locked, 1-9 = usage/error, 10 = dry-run, 20-29 = phase failures).
summary: Installs pithos on CachyOS by invoking CLI with exit-code handling and idempotency verification.
version: 0.1.0
author: BuboTheWise <bubo.the.wise@gmail.com>
---

# Hermes pithos-install Skill

## Skill Location & Install Path

The canonical skill source is `skills/pithos-install/SKILL.md` in the Pithos GitHub repository. 
The user install location is `~/.hermes/skills/pithos-install/SKILL.md`. The Hermes agent loads
skills from `$HERMES_HOME/skills/*` using its standard discovery mechanism.

**Hard rule:** This skill never modifies `~/.hermes/hermes-agent` or any file in that tree. 
It only invokes the external `pithos` CLI which may write system-wide files outside Hermes' scope.

## CLI Bootstrap

Before invoking pithos, the skill ensures the CLI is available:

1. **Check for existing CLI:** Test if `/usr/local/bin/pithos` exists and is executable.
2. **If missing:** Copy from the local clone:
   ```bash
   cp ${PITHOS_REPO_PATH:-/home/<user>/Pithos}/bin/pithos /usr/local/bin/pithos
   chmod +x /usr/local/bin/pithos
   ```
3. **Helper scripts:** Optionally ensure `bin/pithos_*.py` helpers are available (the pithos script may symlink or use its own internals).

The skill assumes the Pithos repo is at `/home/<user>/Pithos`. If a different clone location is used, it should be provided via environment variable `PITHOS_REPO_PATH` (default: `/home/<user>/Pithos`).

## Privilege Check

Before any install operation:

1. **Test sudo availability:** Run `sudo -n true`. If this fails with a password prompt, exit immediately and print the exact command for manual execution:
   ```text
   ERROR: Passwordless sudo unavailable. To proceed, run as root or configure passwordless sudo via visudo.
   ```
2. **Exit on password prompt:** Never hang on a hidden password prompt. On EINTR/ECHO/termios signal detection or after a non-zero return from `sudo -n`, treat as privilege error and stop with the message above.

## Installer Invocation

The skill always invokes:

```bash
sudo -n pithos install --no-hermes --yes
```

**Why `--no-hermes`:** Hermes is already installed and driving the run; this avoids re-installing/configuring Hermes inside the pithos-install workflow.

**Why `--yes`:** Accepted for compatibility (the installer never prompts anyway).

The skill redirects stderr/stdout to capture logs, writing to `/var/log/pithos/install-<timestamp>.log`. Example implementation:

```python
import subprocess, tempfile, pathlib, json, sys

with tempfile.NamedTemporaryFile(mode='w', suffix='.log', prefix='pithos-install-', delete=False) as logf:
    ptmp = Path(logf.name)
try:
    rc = subprocess.run(['sudo', '-n', 'pithos', 'install', '--no-hermes', '--yes'], capture_output=True, text=True)
    ptmp.write(rc.stdout + rc.stderr)
except Exception as e:
    ptmp.write(f"ERROR: {type(e).__name__}: {e}")
finally:
    logf = ptmp.open(mode='rb')
```

## Exit Code Handling

Handle exact exit codes per CLI-SPEC §2:

| Code | Action |
|------|--------|
| **0** (converged) | Run `pithos check --json` to verify state, then success. |
| **2** (preflight fail) | Print stderr from the log file, stop immediately with error. |
| **3** (reboot required) | Print "REBOOT REQUIRED" message, print log path (`/var/log/pithos/install-<timestamp>.log`), wait for user reboot (or exit 1 to let parent handle), then re-run `sudo -n pithos install --no-hermes --yes` exactly once after the reboot. |
| **4** (locked) | Print "LOCKED: another pithos install holds /run/pithos.lock", stop with error, exit 1. |
| **20-29** (phase fail) | Parse step number from stderr/code (`code - 20`), extract phase name from log, print `PHASE <N> FAILED: <message>`, append to `/var/log/pithos/failures/<ts>.log`, and exit 1. |
| **1** (usage error) | Treat as bad CLI usage; re-print help (`pithos install --help`), log, and exit 1. |
| **10** (dry-run pending) | Exit 0 (nothing changed in production). |

### Reboot Retry Logic

On exit code 3:

1. Print the reboot message and log path.
2. Sleep 5 seconds to give user time to reboot manually.
3. Check if `/proc` is remounted read-only or reboot has occurred (`/proc/cmdline` or `rootfs mounted ro`).
4. If still booted, exit with status 1.
5. Once booted, re-run the exact same command once.

### Phase Failure Recovery

On codes 20-29:

1. Extract phase from stderr (e.g., "phase 3 failed: Ollama").
2. Append error to `/var/log/pithos/failures/$(date +%s).log`.
3. Do not retry automatically; return exit code 1 with message `PHASE <N> FAILED: <message>; see /var/log/pithos/install-<ts>.log` and manual guidance.

## Idempotency Verification

After exit code 0, the skill verifies idempotency:

```python
import subprocess, re, json, sys

# Run a second pass
rc = subprocess.run(['sudo', '-n', 'pithos', 'install', '--no-hermes', '--yes'], capture_output=True, text=True)
if rc.returncode != 0:
    print(f"Idempotency check failed: exit {rc.returncode}, stderr:\n{rc.stderr}")
    sys.exit(1)

# Count "CHANGE" lines in log
logpath = '/var/log/pithos/install-<timestamp>.log'
with open(logpath) as f:
    content = f.read()
n_change = len(re.findall(r'\[CHANGE\]', content))

if n_change != 0:
    print(f"Idempotency violated: {n_change} changes occurred on second run")
    sys.exit(1)

# Run check --json to validate final state
check = subprocess.run(['pithos', 'check', '--json'], capture_output=True, text=True)
if check.returncode != 0:
    print(f"pithos check failed: {check.stderr}")
    sys.exit(1)

print("Idempotency verified.")
sys.exit(0)
```

## Usage Examples

### Manual installation via skill invocation (when integrated into Hermes workflow):

```bash
cd ~/.hermes
python3 -m pithos_install --auto-confirm --verify-idempotency
```

### Verify the skill exists and is loadable:

```bash
cat ~/.hermes/skills/pithos-install/SKILL.md
```

### Check installation status:

```bash
pithos install --status
```

### Re-run after reboot:

```bash
sudo -n pithos install --no-hermes --yes  # re-run once post-reboot
```

## Verification Steps

Before merging or deploying this spec:

1. Confirm `docs/specs/hermes-install-skill.md` exists in the repo.
2. Verify all 6 sections are present with exact commands and exit codes.
3. Test against origin/main: `git diff origin/main docs/specs/hermes-install-skill.md` should show new file, no conflict.
4. OPSEC check: scan for personal names, local usernames (`/home/<realname>`), private hostnames, LAN IPs, or emails; remove any found.
5. Confirm git author/committer identity is `BuboTheWise <bubo.the.wise@gmail.com>`.

## Exit

Push to origin/main after verification. Do not open a PR from a branch that contains this spec while issue #134 remains open; instead, merge directly via the kanban task once verified against origin.
