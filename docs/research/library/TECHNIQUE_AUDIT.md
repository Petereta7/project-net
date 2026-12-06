# Real-technique audit of every animation except the receive

Researched for the human, Dec 5 2026, 8:05–9:00 PM PST, through master-prompt (research 1 of 4). His words: "ive enabled fable do all 4 with masterprompt and complete the reserach then tell me when fable should be switched back to opus". The prompt is in `technique-audit/PROMPT.md`.

All "ours" numbers come from offline forward kinematics on the pose keys (each report validates its port against numbers already on record). Nothing here was seen in Studio, and no proposed key has been run through a spec. Treat every fix as `[I]` until lane A's rows and captures confirm it.

## Reports

| Report | Covers |
|---|---|
| [`technique-audit/attack_serve.md`](technique-audit/attack_serve.md) | Spike (approach, plant, cock, swing, contact, landing), feint, float serve, jump serve |
| [`technique-audit/set_block.md`](technique-audit/set_block.md) | Overhand set, back set, jump set, block ready / take-off / press / landing |
| [`technique-audit/stance_movement.md`](technique-audit/stance_movement.md) | Ready stance, split step, shuffle, sprint, jump take-off, landings |

Each has per-move tables (phase × real technique with source × ours with file:line × verdict × fix with key numbers), gaps and a graded sources table.

## The top faults, ranked by how visible they are

| # | Fault | Real technique | Fix (starting keys in the report) | Report |
|---|---|---|---|---|
| 1 | **The forward sprint plays while moving backward or sideways.** The trunk leans 44–48° forward while the body travels the other way. | Back up low and slowly; side-step; cross-step past three steps (FIVB). | A direction-aware "Move" hold when travel is more than ~50° off facing. | stance_movement |
| 2 | **The set never makes a window.** `SetReady` hands are 3.80 studs apart, 0.68 below and 0.52 behind the head centre. | Ball-shaped hands in front of the face; elbow ~121° before contact, 140° at contact, 160° at release (Ridgway, ISBS). | New `SetReady` / `SetExtend` / `SetFollow` / `BackSetExtend` keys: hands 2.2–2.4 apart, above and ahead of the forehead. | set_block |
| 3 | **A ball fits between the blocker's hands.** They are 3.38 apart, a 2.38 clear gap against a 1.875 ball. | Hands closer than a ball's width, pressed over the net. | `Block` shoulder roll 8 → −10 (gap 1.38); arm line 21° → 35° forward ("over, not up"). | set_block |
| 4 | **No approach steps on the spike.** The body skates up to 12 studs in a frozen crouch during the jump charge. | Long, low, heel-first right step, then a short quick left step (step-close). | `JumpCharge` into the shuffle holds now; a timed step-close as its own task. | attack_serve |
| 5 | **The spike contact has no reach.** The hand is 0.04 below the top of the head; shoulders level. | Contact high and in front, hitting shoulder up, arm ~130° to the trunk. | `SpikeAction` keys: hand +0.39 above the head, a 1.2-stud shoulder see-saw. | attack_serve |
| 6 | **Contact poses arrive after the ball has gone** (set +0.12 s, block press +0.06 s). | The set's legs are 80 % extended at first touch; the block is pressed before contact and held. | Drive to the contact pose before the touch; recoil and hold after (the receive's part 2c pattern). | set_block |
| 7 | **Dropped elbow in the spike's arm cock** (0.20 below the hitting shoulder). | Elbow at or above the shoulder. | `RightShoulder` roll 140, Waist roll −4. | attack_serve |
| 8 | **Ready stance is nearly upright**, hands at chest height and 3.63 apart. | Low, knees ~130°, hands above the knees. | New Ready keys (Root −0.26, knees −50, hands 2.97 apart). | stance_movement |
| 9 | **The split step fires on our own key press.** | It is timed to the opponent's contact. | Fire it on the opponent's spike or serve broadcast (cosmetic). | stance_movement |
| 10 | **A jump set is a seated crouch in the air**; `BlockReady` hands are 3.26 apart. | — | New `SetReadyAir`; `BlockReady` hands 2.21. | set_block |
| 11 | Landings narrow (1.62 vs shoulders 2.0) and quick (low point at 0.11–0.13 s vs a measured ~0.2 s); take-off legs straighten 0.10–0.15 s after launch. | Feet shoulder-width; legs straight at toe-off. | Hip roll 24; leg keys end 0.04–0.06 after take-off. | stance_movement |
| 12 | Float serve: the finish folds to the chest, and the hitting hand goes back after the toss. Jump-serve toss is a standing two-hand chest push. Feint is a locked straight arm, 0.1 s late. | Hand stays high, palm to target; hand back before the toss; step into the jump-serve toss. | `ServeStop`, `ServeToss`, `JumpTossUp`, `Feint` keys. | attack_serve |

## Conflicts with the human's earlier picks (nothing overridden)

Real technique differs from these picks. They stay as he chose unless he says otherwise:
- **SPIKED-style spike tuck** (knees to chest, T-078) and **arm whip ×2.5**; `[pick:spike-landing]` slow sink (~0.4 s vs a measured ~0.2 s).
- **The exaggerated sprint lean** (`run-lean`, `run-on`, `run-on-2`): real sprinting is nearly upright. Two cases fall outside the pick's wording and need his answer: the sprint playing for backward and sideways travel (fault 1), and at walk speed.
- **Idle breathing** rate and style.
- **The 25° instant block lean** and the block box facing the camera.

## Corrections to tasks already queued

- **T-184 (attack):** cocked Waist roll −12 lowers the hitting shoulder further (use −4); the off-arm roll 25 moves the arm away (real pulls it in); "jump serve uses ServePunch" would turn a topspin serve into a float.
- **T-183 / T-186 (block):** `Block` roll 18 widens the hole to 2.89; `BlockReady` (85, roll 14) widens the hands to 3.43. Both are replaced by the hand-spacing keys.
- **T-185 (set):** its set rows and the deeper `SetReady` legs are superseded (measured knees are 135–141°).

## Tasks

- **T-209** (lane A): the set makes a window; the block closes the hole and goes over; contact poses on time for both.
- **T-210** (lane A): spike approach steps, contact reach and elbow; serve and feint keys.
- **T-211** (lane A; pure parts lane C): direction-aware movement, the Ready stance, split-step timing, landings and take-off.
- T-181 / T-184 / T-185 / T-186 keep their other items, with the corrections above.

## Gaps

- No capture exists of any serve pose, the moving approach, the feint, or anything from across the net.
- Several papers were abstracts only (Wagner 2009 / 2014, Coleman 1993, Seminati 2015); FIVB manual figures are unreadable.
- No published numbers for lateral trunk tilt at spike contact, shuffle cadence, or jump-set and block-arm joint angles.
