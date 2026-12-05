#!/bin/sh
# T-189 placeholder SFX set (Architect, 2026-12-05). Run from the repo root.
set -e
S=docs/skills/game-sfx/scripts
O=docs/art/sfx
g() { dir=$1; shift; mkdir -p "$O/$dir"; python3 $S/synth_sfx.py "$@" --out "$O/$dir/" > /dev/null; }

# Spike: light (p < 0.7) and heavy (p >= 0.7, -2 st lower, harder); sub thump layer for the hitter's own heavy spike;
# sweetener (boom + room) played only at p >= 0.7 (T-189 case study, NHL).
g spike spike --name spike_light --variants 4 --seed 13000 --pitch 185 --hardness 0.86 --slap 0.85 --room 0.5
g spike spike --name spike_heavy --variants 4 --seed 13100 --pitch 165 --hardness 0.95 --slap 0.95 --room 0.65
g spike impact --name spike_sub --variants 2 --seed 13200 --pitch 70 --hardness 0.12 --decay 120 --drop 0.4 --room 0.3 --slap 0.1 --sub-db 0 --tail-db -30
g spike impact --name spike_sweetener --variants 2 --seed 13300 --pitch 90 --hardness 0.5 --decay 140 --drop 0.3 --room 0.85 --slap 0.4 --tail-db -14
# Set: one clean double tap; perfect = +2 st and tap = +1 st at runtime.
g set set --name set_clean --variants 4 --seed 13400
# Dig (hard incoming): heavier, lower thud.
g dig dig --name dig --variants 4 --seed 13500
# Block: a normal touch, and a stuff (harder slap-slap + brighter room); the stuff also plays net_rattle + crowd_roar.
g block block --name block_touch --variants 4 --seed 13600
g block block --name block_stuff --variants 4 --seed 13700 --hardness 0.85 --slap 0.95 --room 0.6 --pitch 145
# Serve.
g serve serve-toss --name serve_toss --variants 2 --seed 13800
g serve serve-hit --name serve_float --variants 4 --seed 13900
# Ball on the floor, dive landing, net.
g bounce bounce --name bounce --variants 4 --seed 14000
g dive dive-land --name dive_land --variants 4 --seed 14100
g net net --name net_rattle --variants 3 --seed 14200
# Whooshes.
g whoosh windup --name windup --variants 2 --seed 14300
g whoosh passby --name passby --variants 4 --seed 14400
# Whistle.
g whistle whistle --name whistle_short --variants 1 --seed 14500 --pattern short
g whistle whistle --name whistle_long --variants 1 --seed 14510 --pattern long
g whistle whistle --name whistle_double --variants 1 --seed 14520 --pattern double
# Crowd (placeholder only: replace with CC0 / licensed walla before release).
g crowd crowd-bed --name crowd_bed --variants 1 --seed 14600 --dur 12
g crowd crowd-swell --name crowd_swell --variants 2 --seed 14700
g crowd crowd-swell --name crowd_roar --variants 2 --seed 14800 --dur 2.5 --excite 1.0
# T-199 near-miss cues (Architect, 12:20 PM PST Dec 5): tape / antenna ping (pitched by speed in code), let cord on a
# serve that clips the tape, crowd "ohh" on a just-out ball. Two takes each (Config.Audio.Banks has two id slots).
g net impact --name tape_ping --variants 2 --seed 15000 --pitch 620 --hardness 0.9 --decay 60 --drop 0.05 --room 0.3 --slap 0.5 --tail-db -28
g net net --name let_cord --variants 2 --seed 15100 --pitch 150 --hardness 0.55 --decay 45 --room 0.45 --slap 0.6
g crowd crowd-swell --name crowd_ohh --variants 2 --seed 15200 --dur 1.6 --excite 0.55
# UI.
g ui ui-tick --name ui_tick --variants 1 --seed 14900
g ui ui-confirm --name ui_confirm --variants 1 --seed 14910
g ui pop --name ui_pop --variants 1 --seed 14920
echo done
