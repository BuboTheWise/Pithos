#!/usr/bin/env python3
"""Mocked runner for the Phase 4 wiring tests (issue #131-C).

Imports bin/pithos directly and replaces _cmd with an ollama recorder
(no network, no real `ollama` binary), then calls _run_phase_four() and
prints:

  MARKERS:<comma-separated marker files observed>
  RESULT=<step>|<status>|<message>   (or RESULT=None)

Markers/behavior:
  p4_list       written when `ollama list` runs; content = rc it would return.
                Installed tags come from env P4_INSTALLED (comma-separated,
                empty = none). Env P4_LIST_RC overrides the rc.
  p4_pulls.log  one line per `ollama pull` invocation (tag in argument order).
                rc comes from env P4_PULL_RC (default 0).

Env knobs: P4_INSTALLED, P4_LIST_RC, P4_PULL_RC. time.sleep is disabled so a
failing-pull retry test stays fast.

Usage: phase4_driver.py <repo-bin-dir> <workdir> [dry] [--no-model]
                        [--model TAG] [--server-model TAG]
"""
import os
import sys
from pathlib import Path

BIN_DIR = Path(sys.argv[1]).resolve()
WORKDIR = Path(sys.argv[2]).resolve()
FLAGS = list(sys.argv[3:])


def main():
    sys.path.append(str(BIN_DIR))  # real pithos_lib for bin/pithos imports

    import importlib.util
    from importlib.machinery import SourceFileLoader
    loader = SourceFileLoader("pithos_cli", str(BIN_DIR / "pithos"))
    spec = importlib.util.spec_from_loader("pithos_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    sys.modules["pithos_cli"] = mod
    spec.loader.exec_module(mod)

    pulls_log = WORKDIR / "p4_pulls.log"

    def fake_cmd(*args, **kw):
        if args[0] == "ollama" and len(args) > 1 and args[1] == "list":
            (WORKDIR / "p4_list").write_text(os.environ.get("P4_LIST_RC", "0"))
            installed = [t for t in os.environ.get("P4_INSTALLED", "").split(",") if t.strip()]
            out = "NAME\tID\tSIZE\tMODIFIED\n" + "".join(
                f"{t}\tabc123\t1.0 GB\tnow\n" for t in installed)
            return (int(os.environ.get("P4_LIST_RC", "0")), out, "")
        if args[0] == "ollama" and len(args) > 1 and args[1] == "pull":
            with open(pulls_log, "a") as fh:
                fh.write(args[2] + "\n")
            return (int(os.environ.get("P4_PULL_RC", "0")), "", "")
        return (1, "", f"unexpected command: {args}")

    mod._cmd = fake_cmd
    mod.time.sleep = lambda s: None  # retry backoff must not slow the suite

    args = argparse_ns(mod, "dry" in FLAGS)
    step_engine = mod.StepEngine(dry_run=args.dry_run)
    fail = mod._run_phase_four(step_engine, args)

    if fail is None:
        print("RESULT=None")
    else:
        print(f"RESULT={fail.step}|{fail.status}|{fail.message}")

    markers = sorted(p.name for p in WORKDIR.iterdir() if p.name.startswith("p4_"))
    print("MARKERS:" + ",".join(markers))


def argparse_ns(mod, dry_run):
    ns = mod.argparse.Namespace(
        dry_run=dry_run,
        no_model="--no-model" in sys.argv,
        model=None,
        server_model=None,
    )
    for flag, attr in (("--model", "model"), ("--server-model", "server_model")):
        if flag in sys.argv:
            i = sys.argv.index(flag) + 1
            setattr(ns, attr, sys.argv[i])
    return ns


if __name__ == "__main__":
    main()