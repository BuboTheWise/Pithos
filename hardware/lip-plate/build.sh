#!/bin/sh
# Regenerate every file in export/ from lip-plate.scad. Run from this folder.
set -e
openscad -o export/lip-plate.stl -D 'view="3d"' lip-plate.scad
openscad -o export/lip-plate-cut.dxf -D 'view="cut"' lip-plate.scad
openscad -o export/lip-plate-cut.svg -D 'view="cut"' lip-plate.scad
openscad -o export/lip-plate-keystone-relief.svg -D 'view="relief"' lip-plate.scad
python3 preview.py export/lip-plate-cut.svg export/lip-plate-keystone-relief.svg export/preview.png
