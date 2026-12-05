#!/usr/bin/env python3
"""Print Luau for Config.luau (SoundGroups + one sound with its variants) and, optionally, a client
playback helper. Pure text output: paste the Config part into src/shared/Config.luau (numbers live
there only) and the helper into a client module.

  python3 sound_spec.py --name Spike --files OUT/spike_v0*.wav --group Effects --volume 0.9 --task T-189
  python3 sound_spec.py --name Spike --manifest OUT/manifest.json --match spike --ids 123,456,789,1011
  python3 sound_spec.py --groups --task T-189          # the SoundGroup block with crowd ducking
  python3 sound_spec.py --helper                       # SfxPlayer.luau (pool, no-repeat pick, pitch jitter)

Asset ids are left as "" (silent, the repo's convention for an unset sound) until uploaded.
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROLLOFF_MODES = ("Inverse", "Linear", "LinearSquare", "InverseTapered")


def fmt(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        s = f"{v:.3f}".rstrip("0").rstrip(".")
        return s if s not in ("-0", "") else "0"
    return f'"{v}"'


def peak_offset_s(x, rate) -> float:
    """Seconds from the file start to the loudest 10 ms (the sync point of a whoosh or swell)."""
    import numpy as np
    a = np.max(np.abs(x), axis=1)
    win = max(1, int(0.010 * rate))
    env = np.convolve(a * a, np.ones(win) / win, "same")
    return float(np.argmax(env)) / rate


def measures_for(files, manifest, match):
    import sfx_common as C
    rows = []
    if manifest:
        data = json.load(open(manifest))
        rows = [dict(r) for r in data if not match or match in os.path.basename(r["file"])]
        files = [r["file"] for r in rows]
    for i, f in enumerate(files):
        x, rate, _ = C.read_audio(f)
        if manifest:
            rows[i]["peak_offset_s"] = round(peak_offset_s(x, rate), 3)
            continue
        m = C.measure(x, rate)
        rows.append({"file": f, "momentary_max_lufs": round(m["momentary_max_lufs"], 1),
                     "true_peak_dbtp": round(m["true_peak_dbtp"], 1), "duration_s": round(m["duration_s"], 3),
                     "peak_offset_s": round(peak_offset_s(x, rate), 3)})
    return rows


def sound_block(a, rows) -> str:
    ids = [s.strip() for s in a.ids.split(",")] if a.ids else []
    t = a.task
    lines = [f"\t\t{a.name} = {{ -- {t}, {a.note or 'game-sfx'}"]
    lines.append("\t\t\tIds = {")
    n = max(len(rows), len(ids))
    for i in range(n):
        aid = f"rbxassetid://{ids[i]}" if i < len(ids) and ids[i] else ""
        r = rows[i] if i < len(rows) else {}
        desc = os.path.basename(r.get("file", f"variant {i + 1}"))
        meas = ""
        if r:
            meas = f", {r.get('momentary_max_lufs')} LUFS-M, TP {r.get('true_peak_dbtp')} dBTP, {round(r.get('duration_s', 0) * 1000)} ms"
        lines.append(f'\t\t\t\t"{aid}", -- {t}, {desc}{meas}')
    lines.append("\t\t\t},")
    lines.append(f"\t\t\tGroup = {fmt(a.group)}, -- {t}, a key of Config.SfxGroups")
    lines.append(f"\t\t\tVolume = {fmt(a.volume)}, -- {t} TUNE, 0..1 before group and player volume")
    lines.append(f"\t\t\tPitchJitterSt = {fmt(a.pitch_jitter)}, -- {t} TUNE, +/- semitones of random pitch per play")
    offs = [r["peak_offset_s"] for r in rows if r.get("peak_offset_s") is not None]
    if offs and a.peak_sync:
        lines.append(f"\t\t\tPeakOffset = {fmt(sum(offs) / len(offs))}, -- {t}, s from file start to the loudest point "
                     f"(range {min(offs):.3f}..{max(offs):.3f}); start the sound this early so the peak lands on the moment")
    if a.volume_jitter_db:
        lines.append(f"\t\t\tVolumeJitterDb = {fmt(a.volume_jitter_db)}, -- {t} TUNE, +/- dB random per play")
    if a.positional:
        lines.append(f"\t\t\tRollOffMode = {fmt(a.rolloff_mode)}, -- {t}, Enum.RollOffMode name")
        lines.append(f"\t\t\tRollOffMinDistance = {fmt(a.rolloff_min)}, -- {t}, studs, full volume inside (keep >= camera distance)")
        lines.append(f"\t\t\tRollOffMaxDistance = {fmt(a.rolloff_max)}, -- {t}, studs, silent beyond")
    else:
        lines.append(f"\t\t\tPositional = false, -- {t}, plays non-positional (UI, own sub-thump, beds)")
    if a.pool:
        lines.append(f"\t\t\tPool = {a.pool}, -- {t}, pooled voices (no Instance creation per play)")
    lines.append("\t\t},")
    return "\n".join(lines)


def groups_block(t: str) -> str:
    return f"""\t-- {t} (game-sfx): mix buses. Each Sound's SoundGroup multiplies its Volume (0..10, docs). Crowd ducks
\t-- under Effects through a CompressorSoundEffect whose SideChain is the Effects group.
\tSfxGroups = {{
\t\tEffects = {{ Volume = 1 }}, -- {t} TUNE, touches, bounces, whooshes, whistle
\t\tCrowd = {{ -- {t} TUNE, crowd + ambience beds
\t\t\tVolume = 0.5,
\t\t\tDuckUnder = "Effects", -- {t}, SideChain source group
\t\t\tDuckThreshold = -30, -- {t} TUNE, dB (-80..0)
\t\t\tDuckRatio = 4, -- {t} TUNE, 1..50
\t\t\tDuckAttack = 0.1, -- {t} TUNE, s (class page range 0.1..1)
\t\t\tDuckRelease = 0.4, -- {t} TUNE, s
\t\t}},
\t\tUI = {{ Volume = 0.8 }}, -- {t} TUNE, menu ticks, grade pops (non-positional)
\t}},"""


HELPER = r'''--!strict
-- SfxPlayer (game-sfx skill template): pooled, client-only, cosmetic sound playback from Config.Sfx.
--   * one pool of Sounds per entry, created once in Init (Clone/Destroy per play adds latency and churn);
--   * picks a variant at random but never the same one twice in a row;
--   * random pitch (+/- PitchJitterSt semitones) via PlaybackSpeed = 2^(st/12) on every play;
--   * positional sounds sit on pooled Attachments under Terrain (3D); others are parented to SoundService (2D);
--   * SoundGroups with a sidechain CompressorSoundEffect for crowd ducking.
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local ContentProvider = game:GetService("ContentProvider")

local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

type Entry = {
	Ids: { string },
	Group: string,
	Volume: number,
	PitchJitterSt: number,
	PeakOffset: number?, -- whooshes: the caller starts the sound this many seconds before the moment
	VolumeJitterDb: number?,
	Positional: boolean?,
	RollOffMode: string?,
	RollOffMinDistance: number?,
	RollOffMaxDistance: number?,
	Pool: number?,
}
type Voice = { sound: Sound, attachment: Attachment? }
type Bank = { entry: Entry, voices: { [number]: { Voice } }, nextVoice: number, last: number }

local SfxPlayer = {}
local banks: { [string]: Bank } = {}
local groups: { [string]: SoundGroup } = {}
local rng = Random.new()

local function makeGroups()
	for name, spec in (Config.SfxGroups :: any) do
		local g = Instance.new("SoundGroup")
		g.Name = name
		g.Volume = spec.Volume
		g.Parent = SoundService
		groups[name] = g
	end
	for name, spec in (Config.SfxGroups :: any) do
		if spec.DuckUnder and groups[spec.DuckUnder] then
			local c = Instance.new("CompressorSoundEffect")
			c.Threshold = spec.DuckThreshold
			c.Ratio = spec.DuckRatio
			c.Attack = spec.DuckAttack
			c.Release = spec.DuckRelease
			c.SideChain = groups[spec.DuckUnder]
			c.Parent = groups[name]
		end
	end
end

local function newVoice(name: string, entry: Entry, id: string): Voice
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = id
	s.SoundGroup = groups[entry.Group]
	local a: Attachment? = nil
	if entry.Positional ~= false then
		local att = Instance.new("Attachment")
		att.Name = "Sfx" .. name
		att.Parent = Workspace.Terrain
		s.RollOffMode = (Enum.RollOffMode :: any)[entry.RollOffMode or "InverseTapered"]
		s.RollOffMinDistance = entry.RollOffMinDistance or 10
		s.RollOffMaxDistance = entry.RollOffMaxDistance or 150
		s.Parent = att
		a = att
	else
		s.Parent = SoundService
	end
	return { sound = s, attachment = a }
end

function SfxPlayer:Init()
	makeGroups()
	local toLoad: { Instance } = {}
	for name, entry in (Config.Sfx :: any) do
		local bank: Bank = { entry = entry, voices = {}, nextVoice = 1, last = 0 }
		for i, id in entry.Ids do
			if id ~= "" then
				local list = {}
				for v = 1, (entry.Pool or 3) do
					local voice = newVoice(`{name}{i}_{v}`, entry, id)
					table.insert(list, voice)
					table.insert(toLoad, voice.sound)
				end
				bank.voices[i] = list
			end
		end
		banks[name] = bank
	end
	-- Load before the first play (the first play of an unloaded Sound is late or silent).
	task.spawn(function()
		-- Community reports say a Sound may report Failure until its load has started: log, don't trust blindly.
		ContentProvider:PreloadAsync(toLoad, function(id: string, status: Enum.AssetFetchStatus)
			if status ~= Enum.AssetFetchStatus.Success then
				warn(`SfxPlayer: {id} {status.Name}`)
			end
		end)
	end)
end

-- Play entry `name` at `pos` (nil = non-positional). `volumeScale` 0..1 (power tiers), `pitchSt` offset.
function SfxPlayer:Play(name: string, pos: Vector3?, volumeScale: number?, pitchSt: number?, master: number?)
	local bank = banks[name]
	if not bank then
		return
	end
	local ids = {}
	for i in bank.voices do
		table.insert(ids, i)
	end
	if #ids == 0 then
		return -- no uploaded asset yet ("" ids)
	end
	local pick = ids[rng:NextInteger(1, #ids)]
	if #ids > 1 and pick == bank.last then
		pick = ids[(table.find(ids, pick) :: number) % #ids + 1]
	end
	bank.last = pick
	local list = bank.voices[pick]
	bank.nextVoice = bank.nextVoice % #list + 1
	local voice = list[bank.nextVoice]
	local e = bank.entry
	local st = (pitchSt or 0) + rng:NextNumber(-e.PitchJitterSt, e.PitchJitterSt)
	local db = if e.VolumeJitterDb then rng:NextNumber(-e.VolumeJitterDb, e.VolumeJitterDb) else 0
	if voice.attachment and pos then
		voice.attachment.WorldPosition = pos
	end
	voice.sound.Volume = e.Volume * (volumeScale or 1) * (master or 1) * 10 ^ (db / 20)
	voice.sound.PlaybackSpeed = 2 ^ (st / 12)
	voice.sound.TimePosition = 0
	voice.sound:Play()
end

return SfxPlayer
'''


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--name", help="Config key, e.g. Spike")
    ap.add_argument("--files", nargs="*", default=[], help="variant files (globs ok) to measure and list")
    ap.add_argument("--manifest", help="manifest.json from process_sfx.py (or a *.synth.json)")
    ap.add_argument("--match", help="only manifest rows whose file name contains this")
    ap.add_argument("--ids", help="comma list of uploaded asset ids, same order as the files")
    ap.add_argument("--group", default="Effects")
    ap.add_argument("--volume", type=float, default=0.8)
    ap.add_argument("--pitch-jitter", type=float, default=0.5, help="+/- semitones per play")
    ap.add_argument("--volume-jitter-db", type=float, default=0.0)
    ap.add_argument("--non-positional", dest="positional", action="store_false")
    ap.add_argument("--rolloff-mode", default="InverseTapered", choices=ROLLOFF_MODES)
    ap.add_argument("--rolloff-min", type=float, default=10.0)
    ap.add_argument("--rolloff-max", type=float, default=150.0)
    ap.add_argument("--pool", type=int, default=3)
    ap.add_argument("--peak-sync", action="store_true",
                    help="whooshes / swells: print PeakOffset (they sync on their peak, not their start)")
    ap.add_argument("--task", default="T-xxx", help="task id for the trailing comments")
    ap.add_argument("--note", help="short provenance note, e.g. 'own synth, CC0-free'")
    ap.add_argument("--groups", action="store_true", help="print the SfxGroups block")
    ap.add_argument("--helper", action="store_true", help="print the SfxPlayer.luau template")
    a = ap.parse_args(argv)
    if a.groups:
        print(groups_block(a.task))
    if a.name:
        files = sorted({p for g in a.files for p in glob.glob(g)})
        rows = measures_for(files, a.manifest, a.match)
        print(f"\t-- {a.task} (game-sfx): paste inside `Sfx = {{ ... }},` in Config. Fill Ids after upload; "
              f"\"\" = not uploaded (silent).")
        print(sound_block(a, rows))
    if a.helper:
        print(HELPER)
    if not (a.groups or a.name or a.helper):
        ap.print_help()
    return 0


if __name__ == "__main__":
    sys.exit(main())
