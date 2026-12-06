# The prompt master-prompt produced (human, 7:05 PM PST Dec 5 2026)

The human's words, verbatim: "do research on how people receive balls to the side of them in volleyball and copy that and implement it"

---

**Goal.** Find out exactly how real volleyball players receive a ball that arrives to their side (serve receive, free ball, dig), and rebuild our receive lunge for side balls to copy it: the footwork, the hips and legs, the trunk, the shoulders and the platform, in order and with timing. Why: the side receive is where our build is weakest. Live Studio pictures (7da928e) still show visible gaps on side and high balls, and T-206's real-contact measurement puts 45 % of bot receives within 0.5 stud of the forearms; a quarter of real contacts (34 / 140, mostly serve receives) sit outside the whole sideways budget.

**Context, observed in the repo:**
- Earlier research to cite and not repeat: `docs/research/library/RECEIVE_CONTACT.md` and `receive-contact/volleyball_mechanics.md` (drop the inside shoulder, shuffle vs crossover, FIVB "move 30–45° diagonally", Reynaud's wide base, J-stroke, one-arm dig); `ANIM_DEFENSE_ATHLETIC.md`; `MOTION_WEIGHT_BALANCE.md`; `MOTION_ROOT_FEET_SPACING.md`; `ANIMATION_AND_FEEL.md` §8 joint limits.
- The build today (T-202 part 2b + T-205, fa59bf8):
  - `src/shared/ReceiveContact.luau` `body` + `Config.Anim.ReceiveContact.ZoneKeys`;
  - the chest stays square to the root; the near foot steps straight sideways to the far foot's depth; the far foot stays planted with a ≤ 0.4 slide;
  - the hips shift ≤ ~1.06 studs, capped by the legs' 50° abduction;
  - the platform is aimed by `ArmReach.solvePlatform`.
- The human's standing picks that bound the design:
  - 3:15 PM: "make sure it doesn't affect how the ball moves": the real ball, the hitbox, the touch timing and the root never change; only the drawn pose (and the ≤ 0.5-stud draw-only nudge) may.
  - 4:15 PM (T-205): "prioritize keeping the body looking where the players camera is and have the legs be the ones that move and shift instead … a deep lean with both the feet in the same x axis".
  - 10:40 AM: "lean to make up the distance, kind of like a lunge"; the foot slide is allowed.

**Scope.**
- In:
  1. **Real technique for side balls**, with sources (USA Volleyball, AVCA, FIVB coaching manuals, coaching literature, biomechanics papers, slow-motion analyses of elite passers and liberos): the footwork by distance (no step, one step, shuffle, crossover, lunge, sprawl); which foot moves first; feet level or staggered, and how wide; the hips (behind the ball or not; how far they travel); the trunk (square to the target or turned); the shoulders and the platform angle (drop the inside shoulder); the arms (swing or still); the timing relative to contact; the recovery. Numbers wherever a source gives them (step length, hip travel, knee angle, trunk tilt), in body-height units so they translate to our rig.
  2. **What changes with distance and height:** a ball half a body-width out vs a full lunge vs out of reach; waist high vs low vs shoulder high.
  3. **Translation to our rig:** studs, our joint limits, and our layers (zone keys, hips, feet, spine, platform IK), including what a two-step or shuffle look would need if the feet move while the root stays put.
- Out: changing gameplay (the hitbox, reach, timing, the ball's real path, the root). No assets or animation data copied from any game.

**Done when:**
- Every claim cites a URL. Sources are graded, my own inferences are tagged `[I]`, and gaps are named rather than filled.
- A step-by-step side-receive sequence with timing and numbers.
- Every conflict with the human's picks is flagged plainly, especially "both feet on the same x axis" and "the body faces the camera", if real players do something else. Each comes with the trade-off and a recommendation for him to pick.
- A design for our build per zone (side × height × distance), with concrete key values and limits.
- A task for lane A with rows and Studio checks:
  - the same 10 balls plus T-206's real contacts re-measured;
  - no pop over 12° a frame; feet pinned or within the allowed slide; Balance OK;
  - measured hash a1ba1027;
  - a with / without grid for the human.

**Format.** `docs/research/library/SIDE_RECEIVE.md`, plus the full reports in `docs/research/library/side-receive/`. In chat: the findings, the conflicts and the recommended design.

**Method.** Three parallel research agents (coaching technique; biomechanics and elite slow-motion with numbers; translation to our rig and layers from the code), then a synthesis.

Assumptions (delete any that are wrong):
- Cosmetic only, as the 3:15 PM rule says.
- If real technique disagrees with the 4:15 PM picks, the research reports it and the human chooses; the build doesn't override his picks on its own.
- The build is queued for lane A after part 2c's box-entry fix (A's current item), unless the human says first.

Questions: none blocking.
