# R-250 staged Block take (C 60a14546, the staged Block clears the net), Coder A, 2026-12-09 ~10:45 local

Same session as `../r253/`. FxStage `touch` Block `stuff` / `soft`, camera `top`, MCP `video_capture`, plus a
RenderStepped log of the drawn `Ball` (x = across the net; the blocker stands at x < 0, the hitter's side is x > 0).
Net top 10.4 + ball radius 0.94 = 11.34.

| clip | strip | verdict |
|---|---|---|
| `block_stuff_top.mp4` | `block_stuff_top_strip.jpg` | **PASS.** Contact (-0.50, 12.00). Incoming crosses x 0 at y **12.08** (>= 11.34); the stuff goes back over at y **11.49** (0.15 margin, per-frame sample), drops on the hitter's side and lands at **x 6.45** at +0.40 s, then bounces on away from the net (x 15.9 at +1.13 s). No bounce off the net (pass before R-250: off the net every take). Landing marker flips to the hitter's side on f4, block burst f5-f6. |
| `block_soft_top.mp4` | `block_soft_top_strip.jpg` | **PASS (net).** Contact (-0.50, 11.40). Incoming crosses x 0 at y **11.46** (>= 11.34; the review's 9.85 through the tape is gone). The soft grade is staged as buildBlock's wipe: since B's R-252 (e0c41454) it carries on over our court at ~100 studs/s and lands **out at x -64.1** (baseline -61), then stops at x -90.56 (x frozen, y falling: the arena edge). |

Console: no `[NET] FxStage ... hits the net` line, 0 errors.
