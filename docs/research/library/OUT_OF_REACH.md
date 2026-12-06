# Balls beyond the lunge: what real players do, and what our body should do

Researched for the human, Dec 5 2026, 8:05–9:00 PM PST, through master-prompt (research 2 of 4). His words: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus". The prompt is in `out-of-reach/PROMPT.md`; the full report is [`out-of-reach/report.md`](out-of-reach/report.md) (reach ladder, each technique step by step, our Dive audited, the design, graded sources).

Rig numbers come from an offline port of our code and are `[I]` until a lune row confirms them.

## What the research found

1. **Real players have no "stand still, hands together" answer** for a ball a full body height to the side at chest height. What they do depends on time:
   - **With time (a serve, about a second):** they move their feet 1–2 m (step-shuffle or run-through) and still pass with two arms.
   - **With no time (a spike or a deflection):** they lunge, then go one-arm.
   - **Sprawl, dive and pancake** reach furthest (1.1–1.65 body heights) but only for balls between the floor and the shin.
2. **Our out-of-reach balls are high, slow and made by our own bots.**
   - T-206 / T-207: 33 of the 34 "outside" contacts sit 5.11–5.5 studs to the side; 30 are serve receives; none is low.
   - `BotBrain.receiveRoot` stops moving a bot sideways as soon as the ball will clip the receive box with 0.4 to spare, which is 5.14 studs to its side (BotBrain.luau:1146–1182; Config.luau:818). That edge is 1.09 body heights out; a real planted reach is about 0.7.
3. **With the hands truly joined, our two-arm reach is small.** The platform's sideways reach is the hips' travel plus about half a stud at waist height (+0.14 with the shoulders level or ball-side up). The 3.2 studs measured earlier was the "grabbing" reach, with the arms split.
   - So a rigid platform covers about 1.5 studs with today's lunge, and 3.0–3.6 with T-208's 1.5-stud shuffle.
   - A travel cap of **3.0 studs** puts the whole band within 0.45 stud at every height (with the ≤ 0.5 draw-only nudge).
4. **Lean and tilt pull apart on our rig.** Leaning the trunk toward the ball lowers the ball-side shoulder and buys reach; the real tilt (ball-side shoulder up) buys none, because the roll pivots at the waist. Real players get the reach from their feet and hips and use the tilt only to aim. The design follows that.
5. **Our Dive** is audited phase by phase in the report (§4); `Config.Dive.Distance` is 21 studs, not 14.

## The reach ladder (real technique; reach in body heights, ×5.09 = studs on our character)

| Technique | Arms | Ball height | Reach | Time needed |
|---|---|---|---|---|
| Platform only, feet still | 2 | knee–shoulder | 0.13–0.18 (0.7–0.9 studs) | inside reaction time |
| Hip shift, feet planted | 2 | knee–chest | 0.3–0.5 (1.5–2.5) | ~0.2–0.3 s `[I]` |
| One lateral lunge step | 2 | floor–waist | 0.5–0.65 (2.5–3.3) | ~0.5–0.6 s `[I]` |
| Step-shuffle, 1–3 steps | 2 | knee–shoulder | 0.55–1.1 (2.8–5.6) | 0.3 s + 0.5–1.0 s |
| Run-through | 2 (or 1) | knee–shoulder | to ~1.9 (9.7) | the ball's flight |
| One-arm reach, on the feet | 1 | floor–overhead | the footwork under it + 0.25–0.35 (+1.3–1.8) | as the footwork |
| Sprawl / extension | 2 if possible | floor–shin | 1.1–1.5 (5.6–7.6) | ~0.6–0.9 s `[I]` |
| Dive | 2 if possible, else 1 | floor–knee | ~1.65 (8.4) | ~1.2 s |

Everything past the first two rows is geometry `[I]`; no source measures reach.

## The pick for the human

| Option | What you see | Real technique? | Cost |
|---|---|---|---|
| **A. Hands together, the body goes to the ball** (recommended when there is ≥ 0.6 s) | Two quick steps, the pass made on the move, steps back | Yes, for 30 of the 34 measured balls | For about a second the drawn body is up to 3 studs from its hitbox and ring; it must catch up if you run off right after |
| **B. Hands together up to a 1.5-stud shuffle, then one arm** | A one-arm reach on the widest balls | Only on hard-driven balls (4 of the 34) | Breaks "hands together"; still up to a stud short at head height |
| **C. Hands together always; the gap shows** | The ball turns 1.1–1.6 studs from the arms on about a quarter of bot receives | The pose is real, the contact isn't | None |

A separate question, which is gameplay: bots could step closer to the ball before receiving (a side bias like their existing front bias). That removes most of these balls at the source but changes play, so it needs its own measured flag.

## Design (folded into T-208)

- The platform is rigid; **the hips go where the platform needs them**, sideways and back, up to the travel cap (pick A: 3.0; otherwise 1.5).
- Time decides the footwork: ≥ 0.6 s to contact → step-shuffle; less → the lunge alone, and the gap shows (or one arm, pick B).
- The body steps back after the hold; if the player moves off, it catches up over ≤ 0.35 s with stepped feet.
