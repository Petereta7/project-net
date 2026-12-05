# Game feel: impact, responsiveness, "feel it through the screen" (Dec 4 2026, synthesis)

The human asked for complete research on how to make receives, sets, spikes and blocks feel impactful and responsive. Three parallel notes
go with this one, with sources, per-action recipe tables and measurements of our code:
- [GAMEFEEL_IMPACT_VFX.md](GAMEFEEL_IMPACT_VFX.md): hit-stop, impact frames, bursts, ball squash and trail, body flash, tiers, readability, mobile budget.
- [GAMEFEEL_CAMERA_AUDIO_HAPTICS.md](GAMEFEEL_CAMERA_AUDIO_HAPTICS.md): screen shake, FOV punch, sound layering, haptics, comfort settings.
- [GAMEFEEL_RESPONSIVENESS.md](GAMEFEEL_RESPONSIVENESS.md): a trace from input to feedback per action, prediction, buffering, failure feedback, a measurement plan.

None of it is verified in Studio; the numbers are starting values the human tunes by eye, ear and hand.

## What's wrong today (from the code at b11817d)
1. **Every touch feels the same:** one white puff and one thump sound per touch. Only the spike is a little bigger, and nothing scales with power or timing.
2. **The puff covers the ball** for 0.18 s at contact.
3. **The serve is silent:** there's no `Serve` entry in `Feedback.Kinds`.
4. **Feedback arrives at the wrong moment:**
   - receive and set contact poses land about 7 frames after the ball leaves;
   - the spike's sound and camera kick fire about 80 ms before the drawn hand reaches the ball;
   - buffered touches are drawn one frame late.
5. **An early press gets no feedback.** Inside the buffer window nothing happens until the ball arrives. That gets worse with T-179's 0.5 s window.
6. **Failures are invisible in matches:** whiffs, rejections and low-stamina refusals show nothing, and the T-165 timing grade reaches the client but is never shown.
7. **Receives swerve:** below full charge, the server's random direction error isn't predicted, so the ball bends to a new path over 0.1 s.
8. **Missing entirely:** no haptics, no sound variation, no screen shake beyond our own spike's small kick, no trails, no ball squash.
9. **An aim risk:** with shift lock off, the aim ray goes through the kicked camera, so any bigger shake would bend aim. That must be fixed first.

## Order of work
| Task | What | Lane |
|---|---|---|
| T-187 | **Quick wins:** the serve sound; the puff moved behind the ball; aim taken from the unshaken camera; press acknowledgement (the pose plus a soft tick on the press frame, the spike holds cocked until the ball arrives); spike one-shot offset to contact; redraw after a fire; show the T-165 grade and explain failures in matches; shorter blend-ins; instant stamina drop | A (C may take the non-Studio parts while A is down) |
| T-188 | **Impact recipe system:** `FeedbackMath.impactTier` (spike > block > serve > set > receive; perfect > good > late; remote smaller); burst flipbook and spark streaks; ball squash (mesh ball); speed-gated trail; hit-stop by tier, including dive and a 1-frame set / receive hold; own-character flash; camera kick on a stuff block and a perfect receive; the `ImpactEffects` setting | A |
| T-189 | **Camera, audio and haptics:** a trauma-based Perlin shake; a capped FOV punch; sound tiers by power and grade with random pitch; layered sounds, whooshes and crowd (assets need the human's ear); `HapticController` (Roblox HapticEffect, phones and gamepads); a Settings tab with shake slider, flash toggle, haptics toggle and ReducedMotion | A (the pure math may go to C) |

**Never:** global slow motion on contact (desyncs multiplayer); broadcasting the grade to others (leaks a skill signal).
**The human's calls:** freezing the drawn ball on the hitter's own screen for 1–2 frames (G1); predicting the receive error with a shared seed (gameplay and netcode); anime impact flash frames (photosensitivity: off by default, behind the Flash toggle).
