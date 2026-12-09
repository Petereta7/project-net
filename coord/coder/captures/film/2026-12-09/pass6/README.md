# Film loop pass 6 (Coder A, 2026-12-09 ~2:45–3:00 AM PST) — test spike on 03e572da (A-275), Play Solo

Input lock on (off for exactly one injected MCP click, the Stillpoint pick), HUD hidden, hitbox visuals off (restored), ShiftLock off
(restored), character hidden for the take-off shots. Every ring is the game's own pooled rig fired by the real path (InputInject Jump for
the take-off; InputInject Technique1 for Stillpoint; a real LMB click on a drawn cell for the pick ripple), then frozen with the emitter's
TimeScale 0 ~0.05 s after it fired and filmed as stills from a camera bound after the game's camera. Live Tune for the pick run only:
`Techniques.Stillpoint.FreezeTime` 6 (clamped) and `Cooldown` 1, both reset (read back 2 / 90).

| File | What | Verdict |
|---|---|---|
| `takeoff_top_6.jpg` | real jump, `NetTakeoffFx1FloorRing` (look −Y, **EmissionDirection Back**), top, 6 studs | **Draws face-up** (was invisible in pass 4 / 5 with Front). Beige swirl, ~1.0 stud at t 0.05. |
| `takeoff_lowside_6.jpg` | same frozen ring, 6 studs off, eye 1.2 | Draws, foreshortened; faint on the wood. |
| `takeoff_34_game_distance.jpg` | same, ¾ view ~12 studs (a shoulder-camera distance) | Draws but **very small and faint**: beige 1.0–1.6 studs on beige wood barely reads. Look note for the Architect (size / tint), not a face bug. |
| `takeoff_spin_probe_t1.jpg` / `_t2.jpg` | clone of the live rig, flipbook off (whole 2×2 sheet), Lifetime 60, RotSpeed +12 (live sign, 10× slower), top, screen up = +X | **Spin sense: counter-clockwise on screen seen from above** (the sheet turns ~90–100° CCW over ~8 s = 12 °/s). So the live +90..150 °/s spins CCW viewed from above (= positive about +Y). |
| `spfloor_top_10.jpg` | real Stillpoint (contact 12.13), `NetStillpointFxSpFloor` (look −Y, **Back**), top, 10 studs | **Draws face-up**: pale ice double ring ~14 studs around the frozen ball. |
| `spfloor_lowside_14.jpg` | same, 14 studs off, eye 1.5 | Draws (flat ellipse round the ball's floor spot). |
| `sppick_top_14.jpg` | real pick click at (11.50, 0), `NetStillpointFxSpPick` (look −Y, **Back**), top, 14 studs | **Draws face-up**: white ice ripple on the picked cell. (The test-lock banner is in frame: the lock was back on.) |
| `sppick_lowside_10.jpg` | same, 10 studs off, eye 1.5 | Draws. |

**A-275 PASS:** all three live floor-flat VelocityPerpendicular layers (take-off swirl, Stillpoint SpFloor, pick ripple) now emit with
EmissionDirection Back and draw face-up from top / low side / ¾. The spike `FloorRing` layer was not filmed: no spike tier plays it
(`SpikeFxModel`: `keep = burst and tier.floor`, and no tier sets `floor`; T-258 v2 "no floor ring"), so its Back face is only pinned
offline (FxMath row 16).

Not filmed this pass: the remote take-off swirl (×0.6 size, the same rig and face rule), 60 fps motion (`rec.py`; stills only, Studio in
the background), `qa.py net` (nothing new to gate beyond "it draws"), quality 1, 2 clients.

Harness notes: under the T-107 lock a click never picks and there is no pick debug bridge, so the pick needs the lock off for one click;
`user_mouse_input` `instance_path` needs a GuiObject (an invisible 2×2 Frame at `WorldToViewportPoint(cell)` in an IgnoreGuiInset
ScreenGui works). The live Cooldown tune only applies from the next accept. A press below ~y 12 gives an empty map; at Studio's
background ~15 fps the falling ball jumps ~2.7 studs a frame, so press at y 15.5.
