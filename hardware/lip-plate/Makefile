# Rebuild lip-plate exports from the OpenSCAD source.
.PHONY: all split verify

all:
	./build.sh

split:
	./build.sh

verify:
	python3 verify.py export/lip-plate-cut.svg
	python3 verify_split.py export
