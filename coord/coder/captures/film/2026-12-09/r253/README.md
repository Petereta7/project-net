# R-253 trail re-film (C ed1ff82b, trail near-camera fade), Coder A, 2026-12-09 ~10:40 local

Studio Play Solo in test spike on 60a14546 + 04c995ce (Rojo synced: FxMath 26,842 / FxStageMath 18,789 / SpikeFx 36,230 /
Config 337,346 bytes = disk). FxStage `touch` Spike / JumpServe `perfect`, cameras `floor` and `side30`, MCP
`video_capture` (encodes ~30 fps; Studio rendered 59.6-60.0 fps by RenderStepped count). Per take a RenderStepped log of
`NetSpikeTrail.Transparency` keypoint 0 (base 0.20; 1.00 = fully faded, f = 0).

| clip | strip | verdict |
|---|---|---|
| `spike_floor.mp4` | `spike_floor_strip.jpg` | **PASS.** The ball passes the lens on f2; f3-f7 show only the ink, no violet slab (pass 2ee29f6a: slab on f5-f7). Log: a0 0.20 to +0.07 s, 0.52 / 0.88 ramp, **1.00 from +0.10 to +0.34 s** (the trail's points within 3 studs of the lens), 0.94 / 0.67 / 0.38 back to 0.20 at +0.42 s. `qa.py net` (frames dumped with cv2; no ffmpeg): flash_area **PASS 6.79 %**, flash_rate PASS (1 start), red PASS. |
| `jumpserve_floor.mp4` | `jumpserve_floor_strip.jpg` | **PASS.** Head-on, the ball arrives at the lens and passes; after it a faint 1-px line on f5, no slab. Log: 0.20 until +0.42 s, then 0.47 / 0.80 / **1.00 from +0.47 s** to the trail's end (+0.59 s). `qa.py net`: flash_area **PASS 2.59 %**, flash_rate PASS (0 starts), red PASS. |
| `spike_side30.mp4` | `spike_side30_strip.jpg` | **unchanged.** Trail enabled 37 frames, keypoint 0 never above 0.20 (f = 1 throughout). |
| `jumpserve_side30.mp4` | `jumpserve_side30_strip.jpg` | **unchanged.** 37 frames, never above 0.20; the faint lavender streak behind the ball f2-f10 as in 2ee29f6a. |

- `qa.py net` freeze FAIL on both floor takes is the single-plate artifact (no `--plate-seq`; the first frame holds the
  incoming ball / old pose): after dump frame 17 the frame-to-frame change is <= 0.03 % of the screen, nothing moves.
  Not an effect hold.
- The session's first capture encoded only 14 of 268 frames (before the contact); discarded and re-shot. Same as the
  first clip of the 2ee29f6a session (87 drops): the first MCP capture after Play starts is unreliable.
