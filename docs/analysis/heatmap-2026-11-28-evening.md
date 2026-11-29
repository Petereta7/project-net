# Heat map after T-098 + T-090 parts 9 / 9b / 9c (Architect, 2026-11-28 7:40 PM PST)

**Setup:** 20 × set, seeds 8500–8519, 60 fps, difficulty 1, default Tune (Stillpoint on), code @ c3d6e23. The sweep's report hash is
**bdb71fe9**, the same as Coder B's, re-run independently on the Architect VM (determinism confirmed). The morning baseline was
`heatmap-2026-11-28.md` (Stillpoint off, so compare shapes, not exact counts).

| | morning (a7f0a8a) | now (c3d6e23) |
|---|---|---|
| points (both teams, gridded) | 929 | 889 (+42 blockouts off grid) |
| side-out / kill / dig | — | 61.3 % / 64.8 % / 29.5 % |
| attacks with **no** blocker up | 84 / 1132 | **5 / 1131** (9c fallback) |
| short pin-line cells (depth 10–20 at either sideline), team A + B | 389 of 817 kills (48 %) | **331 of ~810 kills (~41 %)** |
| deep kills (row 50) | 93 | ~88 |

**The single pattern left, measured per cell:** the four hottest cells on each side are all **depth 10–20 studs at the pins**: A 107 / 62 /
50 / 38, B 87 / 75 / 42 / 31. For the top two cells on each side:
- **The shot is the line**, 56–84 %, by the outside / opposite hitter.
- **Flight 0.20 s at 140 studs/s** with **1 blocker up**.
- The **nearest defender at contact is 12.7–13.4 studs away**, and only **3–8 %** are reachable. At sprint 24.4 studs/s a defender needs
  ~0.5 s to cover 13 studs, so once the ball is hit these points can't be dug.
- The read sits **39–51 studs away** from where the ball lands, and the ball lands in the read cell only 3–23 % of the time.

**What that means:** this isn't a reaction or ordering problem any more (parts 9 / 9b proved that). Either the block or a defender has to be
**in the line lane before contact**. Real volleyball does exactly that: the pin blocker **seals the line** (the outside hand on the ball's
line, the line shot taken away), and the back-row defence covers the cross, plus a line-tip cover where the block can't reach. Our blocker
stands on the predicted crossing of the *read* shot, so the line runs past its outside hand 56–84 % of the time.

**Next lever → T-090 part 9d (lane B, after T-104 part 1): seal the line.**
- The pin blocker sets its box so the line lane from the hitter's contact window lies inside the box (outside-hand rule).
- The defence plan treats the line as blocked and shifts the line-side back defender toward the cross / short cross.
- Measure it the same way (4 phases, the tip-at-contact counter, kills in the 10–20 pin cells). Target: the pin-line cells −50 % without
  deep kills rising by more than 25 %.
