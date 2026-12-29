#!/bin/sh
# Regenerate every file in export/ and stl/ from lip-plate.scad. Run from this folder.
# Any extra arguments go to every openscad call (and the preview), for example:
#   ./build.sh -D sw_hole_d=22
#   make -C hardware/lip-plate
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
for n in 1 2 3 4 5 6 7; do
    openscad -o "export/lip-plate-s180-$n.stl" -D "view=\"s180-$n\"" "$@" lip-plate.scad
done
# OV is intentionally word-split: it carries zero or more extra args.
# shellcheck disable=SC2086
python3 preview.py export/lip-plate-cut.svg export/lip-plate-keystone-relief.svg export/preview.png $OV
# shellcheck disable=SC2086
python3 verify.py export/lip-plate-cut.svg $OV
python3 preview_split.py export
python3 verify_split.py export
python3 pack_print_sets.py
python3 ../check_print_standard.py ..
