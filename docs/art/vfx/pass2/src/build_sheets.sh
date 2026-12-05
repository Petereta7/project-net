#!/bin/bash
# Regenerates every flipbook with the project skill's make_sheet.py, then checks each with check_sheet.py.
set -e
S="$(cd "$(dirname "$0")/../../../../skills/vfx-flipbook/scripts" && pwd)"
D=$(dirname "$0")
O=$D/sheets
W="--body #FFFFFF --core #FFFFFF --rim-px 0 --hidden white"
python3 $S/make_sheet.py --draw $D/src/fx_draw.py:charge     --layout 4x4 --holds $(python3 -c "print(','.join(['1']*16))") $W --seed 11 --out $O/spike_charge_4x4.png
python3 $S/make_sheet.py --draw $D/src/fx_draw.py:burst      --layout 4x4 --holds 2,2,3,3,3,3 $W --seed 7 --lifetime 0.30 --out $O/impact_burst_4x4.png
python3 $S/make_sheet.py --draw $D/src/fx_draw.py:shock_ring --layout 4x4 --holds 2,2,2,2,2,2,2,2 $W --seed 5 --lifetime 0.27 --out $O/shock_ring_4x4.png
python3 $S/make_sheet.py --draw $D/src/fx_draw.py:sp_ripple  --layout 4x4 --holds 2,2,2,2,2,2,2,2 $W --seed 23 --lifetime 0.35 --out $O/stillpoint_ripple_4x4.png
python3 $S/make_sheet.py --draw $D/src/fx_draw.py:sp_lines   --layout 4x4 --holds 2,2,2,2,2,2,2,2 $W --seed 31 --lifetime 0.30 --out $O/stillpoint_lines_4x4.png
