# The prompt master-prompt produced (human, 8:05 PM PST Dec 5 2026) — research 4 of 4

The human's words, verbatim: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus"
The item he approved (my 7:55 PM list, #4): "Overhead and high balls."

---

**Goal.** Find out how real players take a first ball that arrives chest-high or above (overhead pass with the hands, overhead dig, tomahawk, high forearm pass with a drop step), when they choose each, and design what our receive shows for high balls. Why: live pictures show our high receives are the worst zone, and coaches say the forearm platform is the wrong tool up there (Dunning: get behind it and pass overhand, `side-receive/technique.md` §3).

**Context, observed in the repo:**
- Standing rules that bound every design: "always prioritize real technique" (7:35 PM Dec 5); "make sure it doesn't affect how the ball moves" (3:15 PM: the real ball, hitbox, touch timing and root never change; only the drawn pose may); the receive platform is rigid with the hands joined.
- The side-receive research is the model for depth and format: `docs/research/library/SIDE_RECEIVE.md` + `side-receive/` (technique, biomechanics, our build).
- Our receive is one gameplay action with a forearm platform at every height; the high zone today is a "sit up" key (`Config.Anim.ReceiveContact.ZoneKeys.High*`), and T-208 adds a drop step for high side balls.
- The set is a separate gameplay action with its own hands pose (`Anim.Poses.Set*`). Whether a high receive may borrow a hands-overhead look while staying a receive on the server is part of the question.
- Earlier research to build on: `receive-contact/volleyball_mechanics.md` (overhead dig, tomahawk), `ANIM_BALL_CONTROL.md` (the set).

**Scope.**
- In: the rules (first-contact double hits, finger action on serve receive, indoor vs beach); the techniques with sources (overhead serve receive, overhead dig, tomahawk, beach "prayer" or knuckle digs, the high forearm pass); the height and speed thresholds coaches give for switching from forearms to hands; body sequence and timing for each; how the ball leaves (so the pose matches our outgoing path); a design for our high zone by height × side × incoming speed, on our rig.
- Out: changing which gameplay action fires, the pass's real path, the hitbox or timing.

**Done when:**
- Every claim cites a URL; sources are graded; inferences are tagged `[I]`; gaps are named.
- A decision table: ball height × speed × side → the technique real players use, with the threshold in body-height units and in studs on our rig.
- A design for the high zone with key values, including the hand shape for each variant and how it stays readable from the gameplay camera.
- Any conflict with "hands together" flagged (an overhead pass has the hands apart around the ball).
- Tasks with rows and Studio checks.

**Format.** `docs/research/library/OVERHEAD_HIGH.md`, plus the full report in `docs/research/library/overhead-high/`. In chat: the decision table, the design and the pick.

**Method.** One research agent (rules + technique + our high zone on the rig), then a synthesis.

Assumptions (delete any that are wrong):
- Cosmetic only: a high receive that shows hands overhead is still the receive action, with the same ball path.
- "Hands together" was said about the forearm platform; an overhead pass with the hands around the ball is a different technique, shown to the human as a pick.

Questions: none blocking.
