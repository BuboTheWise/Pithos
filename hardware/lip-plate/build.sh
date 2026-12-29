#!/bin/sh
# Regenerate every file in export/ from lip-plate.scad. Run from this folder.
# Any extra arguments go to every openscad call (and the preview), for example:
#   ./build.sh -D sw_hole_d=22                      # 22 mm power button hole
#   ./build.sh -D keystone_relief=false -D nut_traps=false -D plate_t=3 -D kerf=0.2   # flat CUT version
#   make -C hardware/lip-plate                      # same as ./build.sh
set -e
OV=""
for a in "$@"; do case "$a" in -D) ;; *) OV="$OV $a" ;; esac; done
openscad -o export/lip-plate.stl -D 'view="3d"' "$@" lip-plate.scad
openscad -o export/lip-plate-cut.dxf -D 'view="cut"' "$@" lip-plate.scad
openscad -o export/lip-plate-cut.svg -D 'view="cut"' "$@" lip-plate.scad
openscad -o export/lip-plate-keystone-relief.svg -D 'view="relief"' "$@" lip-plate.scad
openscad -o export/lip-plate-backer.dxf -D 'view="backer"' "$@" lip-plate.scad
openscad -o export/lip-plate-backer.svg -D 'view="backer"' "$@" lip-plate.scad
openscad -o export/lip-plate-split-left.stl -D 'view="split-left"' "$@" lip-plate.scad
openscad -o export/lip-plate-split-right.stl -D 'view="split-right"' "$@" lip-plate.scad
openscad -o export/lip-plate-quarter-1.stl -D 'view="quarter-1"' "$@" lip-plate.scad
openscad -o export/lip-plate-quarter-2.stl -D 'view="quarter-2"' "$@" lip-plate.scad
openscad -o export/lip-plate-quarter-3.stl -D 'view="quarter-3"' "$@" lip-plate.scad
openscad -o export/lip-plate-quarter-4.stl -D 'view="quarter-4"' "$@" lip-plate.scad
openscad -o export/lip-plate-key-front.stl -D 'view="key-front"' "$@" lip-plate.scad
openscad -o export/lip-plate-key-finger.stl -D 'view="key-finger"' "$@" lip-plate.scad
# OV is intentionally word-split: it carries zero or more extra args.
# shellcheck disable=SC2086
python3 preview.py export/lip-plate-cut.svg export/lip-plate-keystone-relief.svg export/preview.png $OV
# shellcheck disable=SC2086
python3 verify.py export/lip-plate-cut.svg $OV
python3 preview_split.py export
python3 verify_split.py export
