# Film loop pass 4 (Coder A, 2026-12-09 ~12:00–12:25 AM PST) — test spike on 97a09c39, through T-269 FxStage

Capture: the skill's `stepcap.py` (recue, MCP screen captures, no desktop recorder). Studio drew ~15 fps (background window: the
focus-raise wrapper was refused by the permission layer), so each strip holds the distinct 15 fps steps; every step is an exact
re-cue (emitters frozen at their clock), but the ball keeps moving during the capture (not frozen), so the ball position is only
approximate. Hitbox visuals off (the game's own HitboxVisuals setting, restored), HUD hidden on this client, input lock on.

| File | What | Verdict |
|---|---|---|
| `spike_perfect_side30_strip.jpg` | FxStage `touch Spike perfect`, side30, t 0–0.47 s | Star + ink fan read well at ~30 studs; big magenta ink peaks ~0.2 s then thins into purple flecks by 0.27 s; gone by 0.33 s. No floor ring: by design (T-258 v2 row: "no ring, no floor ring"). |
| `block_stuff_side30_strip.jpg` | `touch Block stuff`, side30 | Nothing visible: draws the SOFT row (Q-214) and side30 views the net-plane ring edge-on. |
| `block_soft_side30_strip.jpg` | `touch Block soft`, side30 | Identical to the stuff strip (same path, Q-214). |
| `block_stuff_remote_side30_strip.jpg` | `remote Block stuff`, side30 | Only a faint purple fleck at the frame's bottom edge; soft row again. |
| `takeoff_probe_1_velocity_up_invisible.jpg` | game take-off rig, velocity UP (as live), y 0.3, 3 studs, opaque magenta, frozen | Nothing: the flat quad faces the floor (Q-213). |
| `takeoff_probe_2_velocity_down_magenta.jpg` | same rig, only EmissionDirection flipped (velocity DOWN) | A clean flat ring. |
| `takeoff_probe_4_velocity_side_edge_on.jpg` | velocity sideways | Edge-on line: the quad's normal is the velocity. |
| `takeoff_probe_3_velocity_down_real_look.jpg` | the live size / colour / alpha at y 0.05, velocity down, from 6 studs | Draws, but faint: beige 1.0–1.6 studs on the wood court. |

Not filmed this pass: Stillpoint floor (same `Along = "Up"` cause, Q-213; no FxStage kind for it), dive dust, jump / float serve,
perfect receive / set, quality 1, 30 fps phone strip, 2 clients. `qa.py net` not run: with no stuff and no take-off ring there was
nothing new to gate (the spike take's gates are unchanged since pass 3's look).
