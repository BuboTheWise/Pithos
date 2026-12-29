#!/usr/bin/env python3
"""Copy lip-plate STLs into bed-size folders and write reproducible zip bundles."""
import shutil
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXPORT = HERE / "export"
STL = HERE / "stl"

SETS = {
    "one-piece": ["lip-plate.stl"],
    "300mm": [
        "lip-plate-split-left.stl",
        "lip-plate-split-right.stl",
        "lip-plate-key-front.stl",
    ],
    "256mm": [
        "lip-plate-quarter-1.stl",
        "lip-plate-quarter-2.stl",
        "lip-plate-quarter-3.stl",
        "lip-plate-quarter-4.stl",
        "lip-plate-key-front.stl",
        "lip-plate-key-finger.stl",
    ],
    "180mm": [
        "lip-plate-s180-1.stl",
        "lip-plate-s180-2.stl",
        "lip-plate-s180-3.stl",
        "lip-plate-s180-4.stl",
        "lip-plate-s180-5.stl",
        "lip-plate-s180-6.stl",
        "lip-plate-s180-7.stl",
        "lip-plate-key-front.stl",
        "lip-plate-key-finger.stl",
    ],
}

PREVIEWS = {
    "one-piece": EXPORT / "preview.png",
    "300mm": EXPORT / "preview-split-assembled.png",
    "256mm": EXPORT / "preview-quarter-assembled.png",
    "180mm": EXPORT / "preview-s180-assembled.png",
}


def copy_set(name, files):
    dest = STL / name
    dest.mkdir(parents=True, exist_ok=True)
    for old in dest.glob("*.stl"):
        old.unlink()
    for filename in files:
        shutil.copy2(EXPORT / filename, dest / filename)
    preview = PREVIEWS[name]
    if preview.is_file():
        shutil.copy2(preview, dest / "preview.png")


def write_zip(name):
    dest = STL / name
    archive = STL / f"printset-{name}.zip"
    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for path in sorted(dest.iterdir()):
            if path.suffix.lower() in {".stl", ".md", ".png"}:
                info = zipfile.ZipInfo(path.name)
                info.date_time = (2026, 1, 1, 0, 0, 0)
                info.compress_type = zipfile.ZIP_DEFLATED
                zf.writestr(info, path.read_bytes())
    print("wrote", archive)


def main():
    for name, files in SETS.items():
        copy_set(name, files)
        write_zip(name)


if __name__ == "__main__":
    main()
