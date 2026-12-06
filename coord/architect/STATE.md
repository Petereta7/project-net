# Architect state (memory between scheduled runs)

- **Last reviewed commit:** 4cbc1ba1 (scheduled 2:10 AM Dec 6: T-214 ACCEPTED; R-209 1 + 4 FIXED; T-208 item 1 in code; part 2c Studio session → A-204; A-205 / A-206; R-211 / R-212 / R-213) — earlier: 91e95171 (1:05 AM Dec 6) — older chain in `archive/STATE-notes-dec4-to-dec5.md` (end).
- **Scope:** PROTOTYPE (ROADMAP top, 2:25 PM Nov 28).
- **Current milestone (old):** M2 built — Stillpoint technique (T-067 → T-068) now; animations paused. Tier 2 serve queued behind it (T-011 rules, T-048 floater, T-049 jump serve).
- **Next task ID:** T-219
- **Next review ID:** R-214
- **Next answer ID:** A-207
- **Next run-request ID:** X-012
- **Project status:** IN_PROGRESS


## Standing reminders (keep this file ≤ 15 KB: archive older notes to `archive/STATE-notes-*.md`)
- **Human asleep from 11:50 PM PST Dec 5 ("ok im going to sleep keep things going").** Overnight: keep the check-in chain and the uptime rule; push-notify only for something he must act on; no reminders about PC items.
- **Human (9:20 PM Dec 5): maximum uptime.** Every check-in: project each lane's remaining hours; if one will be dry within ~2 h while another has > 4 h, move or split work (pure → C / B; Studio + BodyAnimator wiring stay A) and say so. Keep the SHARED POOL in TASKS stocked with ready pure items.
- **Human (8:40 + 9:00 PM Dec 5): joint limits are a suggestion.** Every animation may pass §8 for impact / game feel (T-214 widens the clamp; impact pass in every animation task); never wrong-way elbows / knees, limbs through the body, backwards arms, or > 12° a frame.
- **Human (7:35 PM Dec 5): "always prioritize real technique."** Animations copy real volleyball technique; where an older pose pick differs, follow technique and flag it. The receive platform is rigid, hands joined; legs and trunk move it. **Real ball never changes (3:15 PM).**
- Re-read STATE right after every pull before writing an ID; in any edit script, re-read each file before editing it, and assert STATE starts with `# Architect state`.
- **`docs/art/vfx/pass2/recipe.json` is read by `tests/FxMath.spec`** (T-194): editing it alone turns CI red. Change it only together with a task that has A update `Config.Anim.Fx`.
- **SFX placeholders DONE (9:30 AM Dec 5):** `docs/art/sfx/` (README wiring table, `manifest.json`, `make_sfx_set.sh` + `build_manifest.py` regenerate it; reel in HUMAN.md). If the human asks for a change by ear, remake that one group with the game-sfx skill, re-run `check_sfx`, the manifest and the reel.
- **R-196 is fixed (5d5558c):** the hooks are anchored to the project dir, so a `cd` into a subfolder no longer blocks Bash. Subshells are still the tidy habit.
- **Human (9:35 AM Dec 5): "coder b is fine don't ask about it".** Never push or ask him about Coder B's silence or liveness. B runs long sweeps. Only report B's actual results.
- **Human away from his PC (9:40 AM Dec 5): "I'll do it later."** Don't push or remind him about PC-only items (duplicate FxMath, listening reels, aim check, the key) until he says he's back. They're in HUMAN.md. Coders work around them.
- A check-in with nothing new makes no commit (U4). The tooling and usage plan is in `docs/plans/TOOLING_AND_USAGE_PLAN.md`.
- **Human (8:50 AM Dec 5): "NEVER use brief or shortened of anything, always use maximum resources."** Never call a plan a "brief". Never abridge a deliverable, a prompt I show him, or research. Default to the maximum: parallel agents for research, every facet covered, full text shown when he asks to see something.
- **Human (8:20 PM Dec 4): "when I ask you to do research do complete research".** Cover every facet of the topic, not just the part asked about: principles, measurement against our build, how it applies to every relevant pose or system, sources, and concrete changes. Scope it first, then run parallel agents and synthesize.
- Older notes: `archive/STATE-notes-dec4-to-dec5.md`, `archive/STATE-notes-nov29-to-dec4.md`, `archive/STATE-notes-to-nov29.md`.

## Notes to future self
- 2:10 AM PST Dec 6 scheduled run (10:09Z): range 91e95171..4cbc1ba1 (A bc38f200 part 2c Studio session, 2853351f R-209 1 + 4, 55935796 + d5f84a53 T-208 item 1, claim ec1c4546 items 3 + 4; C dd55f6f9 T-214, claim 8209a641 R-209 2 + 3; B 5abcea5e mode 2 plan-time half, claim 4cbc1ba1 R-210). Clone: detached on an old shallow origin/main with a stale local main ("diverged 50 / 50" = shallow graft) → `checkout -B main origin/main` + `fetch --deepen=300`; no add_repo tool.
  - **T-214 ACCEPTED** (archived). Knees −145 (not −155) accepted. ArmReach stays on ClinicalLimits until T-208; **PoseGuard 0 fails on the receive layer is now a T-208 row** (28 / 72 grid balls fold arms into the chest / head today).
  - **A-204** (Q-153): pre-start pop → T-202 part 2d (0.067 s time-based blend-in) + R-212; touch hips pop → T-208 part A rows; bots / replay per-arm row in T-208's re-shoot (> 1.5 → own item). T-202 ACCEPTED only after those + the 2-client strip. **A-205** (Q-154): 12° fails pops (code boundaries), authored whips are FAST info; serve 110° snap → T-211 with / without for the human; §8 doc line updated. **A-206** (Q-155): shape rows (spacing, elbows ≥ 170 from tc − 0.15, V carried whole, flat / symmetric platform).
  - **R-211** (A): rigid step needs both pivots on torso X → item 2 tilt through the Waist + skew guard. **R-212** (A): pre-started Receive has no exit if the touch never comes (BodyAnimator spot-check, classes C / D; os.clock there is only the replay warm-up CPU budget, OK). **R-213** (C): stale comment.
  - **B 5abcea5e OK**; A-202 addendum: keep the plan-time half in mode 2; one mode-2 diver per team per ball across plan + runtime.
  - CI: dd55f6f9 green; **5abcea5e CI was in progress: check it next run.** Lanes A ≫ 4 h, B ≈ 6 h, C ≫ 4 h: no rebalance. Captures line appended to HUMAN.md (no push: human asleep, nothing for him to act on).
  - **Next spot-check: TouchService**, then ServeService. **Watch:** A's T-208 items 3 + 4 pure, part 2d + R-212; C's R-209 2 + 3 (+ R-213); B's R-210 → runtime trigger.
- 1:05 AM PST Dec 6 scheduled run (09:09Z): range 6000cdc..91e95171 (A d7b05d50 T-215, acb2a1a9 part 2c replay path, claim 50019fd2 Studio session; C 002e2715 T-209, claim 91e95171 T-214). Fetch said main "forced update" vs the clone's stale local ref; 6000cdc is an ancestor of the new main, so no history was lost (only the sandbox's ref was odd). `checkout -B main origin/main`; hooksPath set.
  - **T-215 ACCEPTED, T-209 ACCEPTED** (both archived). T-209: one wall-stopped geometry (BotDriver.airRoot / Court.clampOwnSide, an instantaneous clamp, matched by offsetAt's clamp) in exactRoot, the map and GetFreezeDefenders; payload vel still pushes into the wall, harmless (offsetAt clamps). Sag-kink survivor kept (proof in A-203). Low Studio look owed in A's session.
  - **Q-152 → A-203 → T-218 (B):** glideView reads the take-off release as `{ at = hold, target = 0 }` through the same loop; before B's CommitMatch 2 re-run; hash measured.
  - **Part 2c replay path OK, no R.** Part 2c code complete; A claimed the Studio session (needs the human's Studio; human asleep: if A marks it skipped, that's expected, don't push-notify).
  - **Spot-check ActionController** (A–L skim): GameClock only (no os.clock / GetServerTimeNow / tick), DropAll on CharacterAdded + Spectator clears every buffer / latch / dive / practice ball, freeze reset via GameClock.Changed + untilT. Clean. **Next spot-check: BodyAnimator** (the replay-path / throttled delta first), then TouchService.
  - **Rebalance (uptime):** A's whole line waited on C's pure parts → R-209 items 1 + 4 and T-208 part C back to A (after the Studio session); R-209 items 2 + 3 folded into C's T-214 (PoseMath). Lanes after: A ≫ 4 h, B ≈ 6–7 h, C ≫ 4 h.
  - CI: 002e2715 full green; acb2a1a9's run cancelled by the newer push (covered). HUMAN.md / picks: nothing new. No push notification (nothing for the human to act on).
  - **Watch:** A's Studio session result (NetAnimContactKeyErr, replay strip, T-209 look); C's T-214 (+ R-209 2/3); B's R-210 → mode 2 → T-218 → CommitMatch 2 re-run + flip (hash change expected).
- 12:15 AM PST Dec 6 scheduled run (08:09Z): range 6ff3715..6000cdc (B 93e18b5 R-069 fix 2 part 1; C claim 6000cdc). Clone was detached on origin/main; `checkout -B main origin/main` worked (`reset --hard` was refused); unshallowed for the look-back; hooksPath set.
  - **B 93e18b5:** reflex press BUILT at `Bot.Reflex` 0, hash 5afd20dc unchanged, CI green; flag 1 inert (0 / 12 sets). **A-202** (Q-151): keep BUILT; mode 2 = A-062 backup dive (bot owners only); one decision on mode 2's one-team arm (FLIP 2 or KILL all). **R-210** (minor, K / L): yieldToHuman then reflex on the same frame can hand the human's ball back to the bot (claim test at b.pos, yielded bot still free). Q-151's "stale plan after a human touch" premise is wrong: the game replans on every new trajectory.
  - **C re-claimed T-209** (00:10: fix done locally, push follows): T-209 back in C's line; B told not to start it. **Watch: C's T-209 push (default_hash), then B's CommitMatch 2 arm + flip.**
  - **Spot-check CharacterController** (A–L): clean (onCharacter resets dive / charge / float; DropAll on death / mode change; localNow stands still while frozen; FaceRequest type-checked). **Next spot-check: ActionController**, then BodyAnimator.
  - **Weekly look-back done** (`docs/analysis/weekly-lookback.md`): 120 R, class D top (25 / 69 tagged), 51 untagged, 10 red-main stretches (median 19.5 min), claim → delivery median 0.43 h. Queued T-216 (exit-path lint) + T-217 (class tag lint + `tools/weekly_lookback.py`) in the SHARED POOL; lesson L15. **Next look-back: first run after Sun Dec 13 00:00 PST** (use T-217's script if it has landed).
  - Lanes: A ≫ 4 h, B ≈ 6 h, C ≫ 4 h: no rebalance. HUMAN.md / picks: nothing new. Human asleep: no push notification.
