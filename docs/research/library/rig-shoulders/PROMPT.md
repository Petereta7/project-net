# The prompt master-prompt produced (human, 7:35 PM PST Dec 5 2026) — research 3 of 4

The human's words, verbatim: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus"
The item he approved (my 7:30 PM list, #3): "Our character's wide shoulders."

---

**Goal.** Find out how to make arms-together poses (the forearm platform, the block, the set) look right on our Roblox character, whose shoulder joints are 1.7–1.9 times wider apart than a person's, and recommend what to change. Why: the wide shoulders are part of why the far arm jams against the chest and the arms can't form a platform on side balls (`side-receive/our_build.md` §1, §2.4).

**Context, observed in the repo:**
- Standing rules that bound every design: "always prioritize real technique" (7:35 PM Dec 5); "make sure it doesn't affect how the ball moves" (3:15 PM: the real ball, hitbox, touch timing and root never change; only the drawn pose may); the receive platform is rigid with the hands joined.
- The side-receive research is the model for depth and format: `docs/research/library/SIDE_RECEIVE.md` + `side-receive/` (technique, biomechanics, our build).
- Our rig: an R15-style character posed by our own Motor6D writes (`BodyAnimator`, `PoseMath`, `ArmReach`), shoulder joints 2.0 studs apart on a 5.09-stud body, straight arm 1.69, the §8 joint limits in `docs/ANIMATION_RESEARCH.md`.
- Rule: no assets, meshes or animation data copied from any game; mechanics and techniques only.

**Scope.**
- In:
  1. What Roblox allows: Humanoid scale values (body type, proportion, width, depth), `HumanoidDescription`, custom rigs and avatar types (blocky R15 vs Rthro vs a custom mesh rig), Motor6D `C0` / `C1` offsets, and what each does to shoulder width, hitboxes and other players' avatars.
  2. Animation techniques that fake narrower shoulders without changing the rig: clavicle or shoulder protraction (the real "shoulders shrugged forward and pushed out"), moving the shoulder joint with `Transform` offsets, upper-torso squash, arm scaling.
  3. How other sports and action games on Roblox and elsewhere handle hand-to-hand poses on wide or stylised rigs (mechanics only).
  4. The effect of each option on our platform reach and joint limits, computed on our rig numbers.
- Out: changing gameplay hitboxes, or forcing a different avatar on players without the human's say.

**Done when:**
- Every claim cites a URL (Roblox documentation first); sources are graded; inferences are tagged `[I]`; gaps are named.
- An options table: option × what changes visually × effect on platform reach and the far-arm jam × effect on player avatars and hitboxes × cost × risk.
- A recommendation, with what the human must pick (for example, whether player avatars may be reshaped).
- Tasks with rows and Studio checks.

**Format.** `docs/research/library/RIG_SHOULDERS.md`, plus the full report in `docs/research/library/rig-shoulders/`. In chat: the options and the pick.

**Method.** One research agent (Roblox docs + techniques + offline geometry on our rig), then a synthesis.

Assumptions (delete any that are wrong):
- Cosmetic only; the gameplay hitboxes are our own boxes and don't follow the limbs.
- Players keep their own avatars unless the human decides otherwise.

Questions: none blocking.
