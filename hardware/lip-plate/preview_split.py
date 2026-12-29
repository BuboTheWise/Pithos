#!/usr/bin/env python3
"""Render split and quarter preview PNGs with OpenSCAD.

Usage: python3 preview_split.py [export_dir]
Needs openscad. Uses xvfb-run when DISPLAY is unset.
"""
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXPORT = Path(sys.argv[1] if len(sys.argv) > 1 else HERE / "export")
SCAD = HERE / "lip-plate.scad"


def run_openscad(out, view, camera, size="1000,750"):
    cmd = []
    if not os.environ.get("DISPLAY") and shutil.which("xvfb-run"):
        cmd += ["xvfb-run", "-a"]
    cmd += [
        "openscad", "-o", str(out),
        f"--imgsize={size}",
        "--projection=o",
        f"--camera={camera}",
        "--colorscheme=Tomorrow",
        "-D", f'view="{view}"',
        str(SCAD),
    ]
    subprocess.run(cmd, check=True, cwd=HERE)


def main():
    EXPORT.mkdir(exist_ok=True)
    shots = [
        ("preview-split-left.png", "split-left", "110,147,0,55,0,25,520"),
        ("preview-split-right.png", "split-right", "328,147,0,55,0,25,520"),
        ("preview-split-assembled.png", "assembled-split", "219,147,0,62,0,28,980", "1400,1000"),
        ("preview-quarter-1.png", "quarter-1", "110,54,0,55,0,25,380"),
        ("preview-quarter-2.png", "quarter-2", "328,54,0,55,0,25,380"),
        ("preview-quarter-3.png", "quarter-3", "40,200,0,55,0,25,360"),
        ("preview-quarter-4.png", "quarter-4", "398,200,0,55,0,25,360"),
        ("preview-quarter-assembled.png", "assembled-quarter", "219,147,0,62,0,28,980", "1400,1000"),
        ("preview-s180-assembled.png", "assembled-s180", "219,147,0,62,0,28,980", "1400,1000"),
        ("preview-s180-1.png", "s180-1", "73,56,0,55,0,25,280", "800,800"),
        ("preview-s180-6.png", "s180-6", "414,210,0,55,0,25,280", "800,900"),
    ]
    for shot in shots:
        name, view, camera = shot[0], shot[1], shot[2]
        size = shot[3] if len(shot) > 3 else "1000,750"
        run_openscad(EXPORT / name, view, camera, size)
        print("wrote", EXPORT / name)


if __name__ == "__main__":
    main()
