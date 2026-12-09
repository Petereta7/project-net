# Real-time spike / jump-serve trail take (R-247's owed clip), Coder A, 2026-12-09 ~07:50 local

Studio Play Solo in test spike on fcd901b3 (Rojo synced: FxStageMath 17,591 / BallSim 12,472 / Config 335,250 /
FxStageController 12,543 bytes = disk). FxStage `touch` Spike / JumpServe `perfect`, the stage's `side30` and `floor`
cameras, MCP `video_capture` (real time; drive C: now has 11 GB free). Studio rendered 59.6-60.0 fps (RenderStepped
count); the encoded clips are ~30 fps (181 frames / 5.97 s, 87 capture drops in the first clip; 0 drops in the others).
The ball's `NetSpikeTrail` was Enabled 37 render frames per take, from -0.014 s to +0.585 s around the contact
(= `Trail.Window` 0.6), Lifetime 0.1995 (the heavy trail, Life 0.15 x 1.33).

| clip | strip | verdict |
|---|---|---|
| `spike_side30.mp4` | `spike_side30_strip.jpg`, `spike_side30_trail_zoom.jpg` | **trail barely reads.** The ball drops away down the court from the contact; the pink -> violet ribbon is a faint smear under the ink burst on frames 131-132 and lost against the floor after. The ink / tongues own the frame. |
| `jumpserve_side30.mp4` | `jumpserve_side30_strip.jpg`, `jumpserve_side30_trail_zoom.jpg` | **trail reads, faintly.** A thin lavender streak behind the ball over the net, frames 31-38; low contrast against the pale sky. Its head sits ~1 ball width behind the ball (one 60 Hz step at ~150 studs/s = 2.5 studs). |
| `spike_floor.mp4` | `spike_floor_strip.jpg` | the ball passes the lens on f3 (as R-247); then the trail **sweeps across the lens as a wide violet slab** (f5-f7, ~0.1 s, a quarter of the screen): a FaceCamera ribbon right next to the camera. NEW N14 below. |
| `jumpserve_floor.mp4` | `jumpserve_floor_strip.jpg` | head-on the trail collapses to a 1-px line at the horizon (f2-f5): a FaceCamera ribbon seen along its length. Expected geometry, not a bug. |

- **N14 (P3, look):** the spike trail drawn right past the camera fills a large part of the screen for ~0.1 s
  (spike_floor f5-f7). In a match this is the receiver's view of a spike coming straight at them. The tuned skill's
  "near-camera fade" (PROCESS.md §5) is the matching fix: fade the trail's segments within a few studs of the camera.
  (Numbered N14: "N13" is the spike cue's name.)
- **N15 (P3, look):** the trail's head lags the drawn ball by one step (~2.5 studs at jump-serve speed), visible as a gap
  in jumpserve_side30 frames 32-34. Not our script order: `NetTrailTop` / `NetTrailBottom` are parented to the drawn
  ball (SpikeFx `BallFrame`), so they move with it. It looks like the engine's Trail drawing its newest point at the
  previous frame's position. A possible fix: a short lead segment (e.g. a Beam from the ball back to the trail's
  head), only if the human wants the gap gone.
- **Spike side30:** the trail adds almost nothing under the new ink; whether that is fine is a look call for the human.
- Not 60 fps: MCP video encodes ~30 fps. A 60 fps take needs `rec.py` with Studio in the foreground.
