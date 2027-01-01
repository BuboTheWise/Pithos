import sys
import os
import datetime


STATE_DIR = "/var/lib/pithos"  # Default persistent state directory (IDEM-1)
STATE_JSON = STATE_DIR + "/state.json"  # Persistent state file (c2 imports this; e6 defines the same path)


class StepResult:
    """Result of a single step in installer."""
    
    def __init__(self, step, status="OK", message=""):
        self.step = step
        self.status = status.upper()
        self.message = message

    def __repr__(self):
        return f"StepResult(step={self.step!r}, status={self.status!r})"


class StepEngine:
    """Manages install steps and produces logs."""
    
    def __init__(self, dry_run=False):
        self.dry_run = dry_run
        if not hasattr(self, 'results'):
            self.results = []
    
    def check(self, step_name, expected_state, current_state=None):
        """Generic step compare for IDEM-1/6.

        Returns StepResult with status OK/CHANGE/REBOOT/SKIP/FAIL.
        For non-dry-run: writes to log_file at end of run.
        For dry-run: prints result to stdout, no file logging.
        """
        if self.dry_run:
            result = StepResult(step_name, "CHANGE", f"Would apply {expected_state}")
            print(f"  [DRY-RUN] {result.step}: {result.message}")
            return result

        # Real run - determine status
        current = current_state or "N/A"
        if expected_state == current:
            status = "OK"
            message = f"Current: {current}, Expected: {expected_state}"
        else:
            status = "CHANGE"
            message = f"Would apply: {expected_state} (current: {current})"

        result = StepResult(step_name, status, message)

        # Store result for collect_logs() to use later
        self.results.append(result)

        return result


EXIT_SUCCESS = 0
EXIT_REBOOT_REQUIRED = 128
EXIT_DRY_RUN_CHANGED = 10
EXIT_LOCKED = 149
EXIT_PLATFORM_ERROR = 5


def aur_enabled():
    """AUR is an opt-in community feature (CLI-SPEC §2.2, AUR).

    Disabled by default so a stock install never touches the AUR. Enabled only
    when the user explicitly opts in via ``--enable-aur`` (which sets
    PITHOS_AUR=yes) or by exporting PITHOS_AUR themselves (yes/1/true).

    Returns True when AUR phases (B7 helper install, C1 AUR packages) should
    run; False (the default) when they should be SKIPPED without failing.
    """
    return os.environ.get("PITHOS_AUR", "").strip().lower() in ("yes", "1", "true")


def collect_logs(step_engine):
    """Collect and write logs to <log_dir>/install-<ts>.log.

    Builds log content from step_engine.results collected during execution.

    Returns exit code: EXIT_DRY_RUN_CHANGED if any CHANGE/REBOOT, else EXIT_SUCCESS.
    """
    # Determine log directory
    try:
        log_dir = os.environ.get("PITHOS_LOG_DIR", "/var/log/pithos")
    except Exception:
        log_dir = "/var/log/pithos"

    # Fallback if can't write to default location (no root access)
    if not os.path.exists(log_dir):
        print(f"[LOG] Cannot write to {log_dir}, using /tmp instead", file=sys.stderr)
        log_dir = "/tmp/pithos_logs"

    ts = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%d%H%M%S")
    log_file = f"{log_dir}/install-{ts}.log"

    try:
        # Build log messages from results
        log_lines = []

        if step_engine and getattr(step_engine, 'results', None):
            for r in step_engine.results:
                prefix = "[OK]" if r.status.upper() in ["OK", "SKIP"] else \
                          "[CHANGE]" if r.status == "CHANGE" else \
                          "[FAIL]" if r.status == "FAIL" else f"[{r.status}] "
                log_lines.append(f"{prefix} {r.step}: {r.message}")

        # Calculate exit code based on content
        has_changes = any(r.status in ["CHANGE", "REBOOT"] for r in step_engine.results if hasattr(step_engine, 'results'))
        exit_code = EXIT_DRY_RUN_CHANGED if has_changes else EXIT_SUCCESS

        if not log_lines:
            print(f"[LOG] No log messages to write (empty results)", file=sys.stderr)

        os.makedirs(log_dir, exist_ok=True)
        with open(log_file, "w") as f:
            f.write("\n".join(log_lines) + "\n" if log_lines else "")

        print(f"[LOG] Written {ts}.log ({len(log_lines)} lines)")
        return exit_code
    except OSError as e:
        print(f"[LOG] Failed to write log: {e}", file=sys.stderr)

    return EXIT_SUCCESS

