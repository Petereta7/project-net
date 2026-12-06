# Arms-together poses on our wide-shouldered character

Researched for the human, Dec 5 2026, 8:05–9:00 PM PST, through master-prompt (research 3 of 4). His words: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus". The prompt is in `rig-shoulders/PROMPT.md`; the full report is [`rig-shoulders/report.md`](rig-shoulders/report.md) (what Roblox allows, the techniques, each option computed on our rig, graded sources).

Rig numbers come from an offline port of our code and are `[I]` until a lune row confirms them. Nothing was seen in Studio.

## The key finding

**Narrower shoulders do not buy sideways reach, by any route.** Every option leaves the platform's maximum sideways reach at 3.18–3.33 studs. Straight arms with joined hands can only meet on the plane midway between the shoulders, whatever their width; a human-proportioned rig gains only 0.11. A platform goes sideways when the shoulder line tilts or turns, or when the body moves.

What the width does cost:
- The receive stance's platform spends 30° of the 40° shoulder-adduction limit with the hands 1.14 apart. A clasp at 0.6 apart sits on the limit.
- **The Block hold's hands are 3.38 apart**: the gap between them is wider than the ball.
- **The SetReady hold's hands are 3.80 apart.**

## Options

| # | Option | What changes visually | Platform reach / far-arm jam | Avatars and hitboxes | Cost | Risk |
|---|---|---|---|---|---|---|
| N7 | Re-fit the Block and SetReady holds to hand spacing | Block hands 3.38 → 2.1–2.4; set 3.80 → 2.0–2.7 | none | none | small | undoes part of an older angle sheet (T-046) |
| N2 | Shoulder protraction + shrug by `Transform` offsets (forward 0.35, in 0.13, up 0.08) | The real "shoulders shrugged forward and pushed out" | adduction margin 10° → 15° | none | small | the shoulder may look dislocated on some avatar meshes |
| N1 | Platform-first solve: hands joined, elbows straight, stop at the reachable edge | The arms stay a platform; no split arms | removes the jam by rule; the intact edge is ≈ 1.6 studs | none | medium | more visible misses on wide balls unless the body travels |
| N3 | Asymmetric shoulder-line tilt / turn by offsets | The shoulder line follows the ball; the chest stays square | with N1: the intact edge 1.6 → 2.1–2.2 | none | small on top of N1 + N2 | does it still read as "chest square"? |
| N4 | Stylised inward slide of the shoulder joints (0.30) | Hands can clasp; arms sink into the chest | unchanged | none | small | not real technique |
| R1 | Width scale 0.70–0.85 for every avatar (one value) | Everyone 15–30 % narrower | unchanged | look kept, shape changed; hitboxes unchanged | re-fit of every pose | a slimmer look for all players |
| R2 / R4 | Rthro proportions / our own character | — | — | gameplay change / players lose their avatars | very large | rejected |

## Recommendation

1. **N7 first** (it is the same fix as audit faults 2 and 3: T-209).
2. **N2 + N1 + N3 inside T-208** (the rigid platform solve).
3. Leave avatars alone. If the build still looks too wide afterwards, try R1 at 0.85 in Studio before re-fitting anything.

## Picks for the human

1. Reshape every avatar narrower (15–30 %), or leave avatars as they are? **Recommended: leave.**
2. Hands touching side by side (about 1.0–1.1 apart) or overlapped in a clasp (0.6)? **Recommended: touching**; the clasp sits on a joint limit.

## Also found (code, worth a task)

- `ArmReach.T062` is one blocky-avatar dump used for every avatar (BodyAnimator.luau:1339): legs are read per character, arms are not.
- `ArmReach.shoulderPos` ignores a pose's shoulder offset while the hand solve includes it (ArmReach.luau:109–111 vs 250); `PoseMath.mirror` does not flip a limb offset's X; `clampJoint` does not clamp offsets. These must be fixed before N2 / N3 can work (R-209).
