#!/bin/sh
# Rebuild pass 2 from the repo root: sh docs/art/sfx/pass2/src/make_pass2.sh
# (pass2/sources/ is committed; extract_sources.py is only needed to re-cut the layers from the CC0 libraries.)
set -e
S=docs/art/sfx/pass2/src
python3 $S/build.py      # 92 takes (WAV + OGG) + manifest.json; fixed seeds, identical WAVs on every run
python3 $S/measure.py    # check_sfx.py on all 184 files + phone / hit / correlation gates -> metrics.json, metrics.md
python3 $S/sheets.py     # sheets/*.png
python3 $S/reels.py      # reels/*.ogg + cue sheets
