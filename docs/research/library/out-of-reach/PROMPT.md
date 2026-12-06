# The prompt master-prompt produced (human, 8:05 PM PST Dec 5 2026) — research 2 of 4

The human's words, verbatim: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus"
The item he approved (my 7:55 PM list, #2): "What to do when the ball is truly out of reach."

---

**Goal.** Find out what real players do when a ball is beyond a lunge or shuffle (sprawl, extension, dive, pancake, roll, run-through, one-arm digs), how far each reaches, and when they can still keep a two-arm platform. Then design what our body does for those balls. Why: T-206 measured that about a quarter of real receives (34 of 140) arrive wider than our whole sideways budget, and the human wants the hands together, so we need to know what real two-arm technique covers before accepting a visible gap.

**Context, observed in the repo:**
- Standing rules that bound every design: "always prioritize real technique" (7:35 PM Dec 5); "make sure it doesn't affect how the ball moves" (3:15 PM: the real ball, hitbox, touch timing and root never change; only the drawn pose may); the receive platform is rigid with the hands joined.
- The side-receive research is the model for depth and format: `docs/research/library/SIDE_RECEIVE.md` + `side-receive/` (technique, biomechanics, our build).
- The numbers so far: the platform reaches about 3.0–3.2 studs sideways at waist height; the receive box's side skin is 5.54 studs out; a 1.5-stud step-shuffle lifts real-contact coverage to about 58 % `[I]` (`side-receive/our_build.md`).
- Our dive exists as its own move (the Dive pose and one-shot, a 14-stud lunge, `Config.Dive`, `Anim.Poses.Dive*`), and is a separate gameplay action from the receive. Whether a receive may cosmetically borrow a sprawl or dive look is part of the question.
- Earlier research to build on: `ANIM_DEFENSE_ATHLETIC.md` (digs, dives), `side-receive/technique.md` §1 ("beyond the lunge": double push, sprawl, shin dig, side slide, dive, one-arm).

**Scope.**
- In: each emergency technique with sources: when it is used (distance, height, time available), the body sequence, whether the contact is two-arm or one-arm, reach in body-height units, and the recovery; elite usage data if any; our dive's poses audited against real technique; a design for the receive's out-of-reach band on our rig (studs, joint limits, the root fixed).
- Out: changing which gameplay action fires, the hitbox or reach. A receive stays a receive on the server.

**Done when:**
- Every claim cites a URL; sources are graded; inferences are tagged `[I]`; gaps are named.
- A reach ladder: technique × reach × one or two arms × time needed.
- A plain answer to "how much of the out-of-reach quarter can real two-arm technique cover?"
- A design per band (distance × height) with numbers, and the trade-off for the human where real technique would use one arm.
- Tasks with rows and Studio checks.

**Format.** `docs/research/library/OUT_OF_REACH.md`, plus the full report in `docs/research/library/out-of-reach/`. In chat: the ladder, the answer and the pick for the human.

**Method.** One research agent (technique + our dive audit + rig feasibility), then a synthesis.

Assumptions (delete any that are wrong):
- Cosmetic only. If a sprawl look is used, the drawn body may leave the root for a moment, as T-208's shuffle does.
- "Hands together" stays the default; one-arm is offered only as a pick with pictures.

Questions: none blocking.
