# Film loop pass 5 (Coder A, 2026-12-09) — test spike on b6438497 (A-273 + A-274), Play Solo, input lock on, HUD hidden, hitbox visuals off (restored)

Stills only (screen_capture; emitters frozen with TimeScale 0 at the noted time). Camera bound with BindToRenderStep after the game's camera.

| File | What | Verdict |
|---|---|---|
| `takeoff_live_a273_front_invisible.jpg` | real jump, take-off rig as A-273 ships it (look −Y, Front), char hidden, later tinted magenta | Nothing draws (Q-216). |
| `probe_4combos_top.jpg` | clones of the take-off rig: red look−Y+Front, blue look−Y+Back, yellow look+Y+Front, magenta look+Y+Back | Only the Back ones draw face-up. |
| `probe_4combos_velocity_facingcamera.jpg` | the same four as FacingCamera, speed 3, 0.5 s | blue + yellow rose (velocity up), red + magenta went down under the floor: Front = the look vector. |
| `takeoff_live_back_draws.jpg` | real jump, the game's rig with only EmissionDirection = Back | The ring draws (faint beige on wood). |
| `spfloor_probe_front_vs_back.jpg` | Stillpoint SpFloor clone placed as `play()` does: red Front, blue Back (+ the beige take-off ring) | Front invisible, Back draws. |
| `block_stuff_own_34.jpg` | FxStage `touch Block stuff`, t 0.1 s, ¾ view 17 studs | **A-274 works:** tier stuff, blue ink splash + burst at the tape. Our character stays standing on the floor ~6.6 studs under the contact. |
| `block_soft_own_34.jpg` | `touch Block soft`, same view | Soft row: only the faint net ring + thump, ball lifts back. Correct. |
| `block_stuff_remote_34.jpg` | `remote Block stuff`, mirrored view | Remote stuff draws (smaller ink), ball goes down on the hitter's side; no stand-in (practice opponents off → no dummy). |
