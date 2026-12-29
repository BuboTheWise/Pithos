# Printing standard

**Accessibility is a priority.** Anyone with the cheapest common printer, a 180 mm bed, must be able to build every part. The 180 mm set is the default. A bigger bed is a convenience. It is never a requirement.

## The rule

1. Every 3D-printable part ships a small-printer set.
2. In that set, every piece fits a 180 x 180 mm bed with room to spare.
3. Design target: each piece is at most **170 x 170 mm** in X and Y when laid flat for printing.
4. Keep the one-piece file and any larger-bed sets. Do not delete them.
5. A part that is already 170 x 170 mm or smaller counts as compliant. Its one-piece file is the small-printer set.

## Joints

Use the same joint on every split:

- A flush bowtie key, dropped in from the top.
- 1.75 mm filament pins through the key and the plate.
- `print_tol` default **0.20 mm**, added to the key pockets and the pin holes.
- Put joints in solid plastic, away from seals, magnets, fan openings, and mounting holes.
- The plate in this repo is 3.175 mm thick. Do not use M3 heat-set inserts in a plate that thin.

## Names and folders

Small-printer pieces are named `<part>-s180-<n>.stl`, for example `lip-plate-s180-1.stl`.

Each part keeps its print files in bed-size folders:

- `stl/180mm/` the default set
- `stl/256mm/`
- `stl/300mm/`
- `stl/one-piece/`

Each folder holds every file needed for that choice: the pieces and the keys. Nothing else.

## Print orientation and material

- Print flat parts upside down when the top face should be smooth and the pockets should open upward.
- Use PETG or ASA. PLA softens in a hot car and inside a warm case.
- Use a brim when the bed has room. On a 180 mm bed, skip the brim if the piece is close to 170 mm.
- Turn on elephant-foot compensation, about 0.1 to 0.2 mm.

## Checks

`python3 hardware/check_print_standard.py` scans every STL under `hardware/`. CI fails if a model has no 180 mm set, if a small-printer piece is larger than 170 x 170 mm, or if a mesh is not manifold.

A part may be listed in [`print-exemptions.md`](print-exemptions.md) only when it physically cannot be split. An empty list is the normal state.

How to choose a folder: [`PRINT-GUIDE.md`](PRINT-GUIDE.md).
