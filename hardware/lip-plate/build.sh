#!/bin/sh
# Regenerate every file in export/ from lip-plate.scad. Run from this folder.
# Defaults build the PRINT version. For a flat CUT version add:
#   -D keystone_relief=false -D nut_traps=false -D plate_t=<sheet thickness> -D kerf=<measured kerf>
set -e
openscad -o export/lip-plate.stl -D 'view="3d"' lip-plate.scad
openscad -o export/lip-plate-cut.dxf -D 'view="cut"' lip-plate.scad
openscad -o export/lip-plate-cut.svg -D 'view="cut"' lip-plate.scad
openscad -o export/lip-plate-keystone-relief.svg -D 'view="relief"' lip-plate.scad
openscad -o export/lip-plate-backer.dxf -D 'view="backer"' lip-plate.scad
openscad -o export/lip-plate-backer.svg -D 'view="backer"' lip-plate.scad
python3 preview.py export/lip-plate-cut.svg export/lip-plate-keystone-relief.svg export/preview.png
