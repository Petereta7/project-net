#!/usr/bin/env python3
"""Print a Luau Config entry and a pooled-emitter builder for a flipbook sheet.

  python3 emitter_spec.py --name Burst --layout 4x4 --lifetime 0.25 --size 3 [--sheet burst_4x4.png] \
      [--asset-id 123] [--light-emission 0] [--orientation FacingCamera] [--rotation 0,360] [--zoffset -0.5] \
      [--locked] [--speed 0] [--remote]

With --sheet it reads the frames to report how long each drawing is on screen. Rules baked in (see SKILL.md):
OneShot (frame time = Lifetime / cells), Lifetime min = max, Rate 0 + :Emit(n) from script, LightInfluence 0,
LightEmission 0 by default (additive white vanishes on a bright sky or court, and additive cannot draw a dark rim).
"""
from __future__ import annotations

import argparse
import hashlib
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sheetlib as L  # noqa: E402

LAYOUT_ENUM = {"2x2": "Grid2x2", "4x4": "Grid4x4", "8x8": "Grid8x8"}
ORIENT = ["FacingCamera", "FacingCameraWorldUp", "VelocityParallel", "VelocityPerpendicular"]


def holds_of(path: str, cols: int, rows: int) -> list[int]:
    a = np.asarray(Image.open(path).convert("RGBA"))[..., 3]
    hs = [hashlib.md5(a[y0:y1, x0:x1].tobytes()).hexdigest() for _, (x0, y0, x1, y1) in
          L.cell_boxes(a.shape[0], cols, rows)]
    runs, cur = [], 1
    for i in range(1, len(hs)):
        if hs[i] == hs[i - 1]:
            cur += 1
        else:
            runs.append(cur)
            cur = 1
    runs.append(cur)
    return runs


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--name", required=True, help="Config key, e.g. Burst")
    ap.add_argument("--layout", required=True, help="2x2, 4x4, 8x8 or CxR (Custom)")
    ap.add_argument("--lifetime", type=float, required=True, help="seconds; OneShot spreads it over every cell")
    ap.add_argument("--size", type=float, required=True, help="particle size, studs")
    ap.add_argument("--sheet", help="the PNG, to report drawing timing")
    ap.add_argument("--asset-id", default="0", help="the IMAGE asset id (not the Decal id)")
    ap.add_argument("--light-emission", type=float, default=0.0)
    ap.add_argument("--brightness", type=float, default=1.0)
    ap.add_argument("--orientation", choices=ORIENT, default="FacingCamera")
    ap.add_argument("--rotation", default="0,0", help="min,max degrees (clockwise +); set per emit for smears")
    ap.add_argument("--zoffset", type=float, default=-0.5, help="studs; negative renders behind (keep it behind the ball)")
    ap.add_argument("--locked", action="store_true", help="LockedToPart: the particle follows its attachment")
    ap.add_argument("--speed", type=float, default=0.0)
    ap.add_argument("--emit", type=int, default=1, help="particles per :Emit()")
    ap.add_argument("--remote", action="store_true", help="add the remote-player attenuation (x0.6 size, 0.4 transp.)")
    a = ap.parse_args(argv)

    cols, rows = L.parse_layout(a.layout)
    cells = cols * rows
    lay = LAYOUT_ENUM.get(a.layout.lower(), "Custom")
    rmin, rmax = (float(x) for x in a.rotation.split(","))
    cell_ms = 1000 * a.lifetime / cells
    notes = []
    holds = holds_of(a.sheet, cols, rows) if a.sheet else None
    if holds:
        ms = [round(h * cell_ms) for h in holds]
        notes.append(f"{len(holds)} drawings held {','.join(map(str, holds))} cells = {','.join(map(str, ms))} ms")
        if min(ms) < 33:
            notes.append(f"WARNING a drawing lasts {min(ms)} ms (< 33): a phone at 30 fps can skip it")
    if a.lifetime > 0.45:
        notes.append("WARNING Lifetime > 0.45 s: our effects stay short (GAMEFEEL R7: <= 0.3 s, peak early)")
    if a.light_emission > 0:
        notes.append("WARNING LightEmission > 0: dark rims turn transparent and white vanishes on bright sky/court")
    if a.emit > 10:
        notes.append("WARNING > 10 particles per touch breaks the mobile budget (GAMEFEEL_IMPACT_VFX 5)")

    src = os.path.basename(a.sheet) if a.sheet else "<sheet>.png"
    out = []
    out.append(f"-- {a.name}: {src}, {a.layout} {lay}, OneShot. {cells} cells over {a.lifetime:g} s = "
               f"{cell_ms:.1f} ms per cell.")
    for n in notes:
        out.append(f"-- {n}")
    out.append(f"{a.name} = {{")
    out.append(f'\tTexture = "rbxassetid://{a.asset_id}", -- the Image asset id; a Decal id only converts in the '
               "Properties window, not from scripts")
    out.append(f'\tFlipbookLayout = "{lay}",')
    if lay == "Custom":
        out.append(f"\tFlipbookSizeX = {cols},")
        out.append(f"\tFlipbookSizeY = {rows},")
    out.append('\tFlipbookMode = "OneShot", -- frame time = Lifetime / cells; FlipbookFramerate is ignored')
    out.append(f"\tLifetime = {a.lifetime:g}, -- s; min = max so the timing is exact")
    out.append(f"\tSize = {a.size:g}, -- studs (the whole cell, padding included)")
    out.append(f"\tLightEmission = {a.light_emission:g}, -- 0 = normal blend, 1 = additive")
    out.append("\tLightInfluence = 0, -- ignore world light so the art keeps its values")
    out.append(f"\tBrightness = {a.brightness:g}, -- applies only while LightInfluence is 0")
    out.append(f'\tOrientation = "{a.orientation}",')
    out.append(f"\tRotation = {{ {rmin:g}, {rmax:g} }}, -- degrees, clockwise positive")
    out.append(f"\tZOffset = {a.zoffset:g}, -- studs toward the camera (+) or away (-), size on screen unchanged")
    out.append(f"\tLockedToPart = {'true' if a.locked else 'false'},")
    out.append(f"\tSpeed = {a.speed:g},")
    out.append(f"\tEmitCount = {a.emit},")
    if a.remote:
        out.append("\tRemote = { SizeScale = 0.6, Transparency = 0.4 }, -- other players' touches (R3); teammates 0.8")
    out.append("},")
    out.append("")
    out.append("""-- Build once at Init and pool it; per touch only move the attachment and call :Emit().
-- (Roblox: "property changes to ParticleEmitters can have a dramatic impact on performance".)
local function buildEmitter(spec: { [string]: any }, parent: Attachment): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = spec.Texture
	e.FlipbookLayout = (Enum.ParticleFlipbookLayout :: any)[spec.FlipbookLayout]
	if spec.FlipbookSizeX then
		e.FlipbookSizeX = spec.FlipbookSizeX
		e.FlipbookSizeY = spec.FlipbookSizeY
	end
	e.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	e.Lifetime = NumberRange.new(spec.Lifetime)
	e.Size = NumberSequence.new(spec.Size)
	e.Transparency = NumberSequence.new(0) -- the sheet erodes itself; do not fade on top
	e.Squash = NumberSequence.new(0)
	e.LightEmission = spec.LightEmission
	e.LightInfluence = spec.LightInfluence
	e.Brightness = spec.Brightness
	e.Orientation = (Enum.ParticleOrientation :: any)[spec.Orientation]
	e.Rotation = NumberRange.new(spec.Rotation[1], spec.Rotation[2])
	e.RotSpeed = NumberRange.new(0)
	e.Speed = NumberRange.new(spec.Speed)
	e.SpreadAngle = Vector2.zero
	e.Acceleration = Vector3.zero
	e.Drag = 0
	e.ZOffset = spec.ZOffset
	e.LockedToPart = spec.LockedToPart
	e.Rate = 0 -- nothing spawns on its own
	e.Enabled = true
	e.Parent = parent
	return e
end

-- On the contact frame:
--   attachment.WorldCFrame = CFrame.new(contactPoint - ballDir * 0.5) -- behind the ball, never over it
--   emitter:Emit(spec.EmitCount)
-- Smears: set emitter.Rotation = NumberRange.new(angle) before :Emit() for the swing direction (a cheap write).""")
    print("\n".join(out))


if __name__ == "__main__":
    main()
