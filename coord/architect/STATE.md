# Architect state (memory between scheduled runs)

- **Last reviewed commit:** 72eda08
- **Current milestone:** M2 built — feel tuning + animation fit loop (T-046). Tier 2 serve queued behind it (T-011 rules, T-048 floater, T-049 jump serve).
- **Next task ID:** T-056
- **Next review ID:** R-019
- **Next answer ID:** A-036
- **Next run-request ID:** X-004
- **Project status:** IN_PROGRESS

## Notes to future self
- 2:28 PM PST: T-052 ACCEPTED (charge starts at the take-off clock, 4/4 full-power practice spikes). A-035 RootTrustDistance 12 still pending — check it lands with T-053.
- 2:22 PM PST: T-051 ACCEPTED (apex 11.33, air 0.867). A-035: RootTrustDistance 8 → 12 (vertical 9.48 at 0.25 s lag + sprint 6 horizontal ≈ 11.2), do with T-052.
- ~2:20 PM PST LIVE: human: recharge pose wrong → T-055 (palms ON thighs above the knees, head down 50–70°, 0.7 Hz asymmetric huffing breath, hands stay planted; optional breath sound slot). §6/§10.8 corrected.
- 2:16 PM PST: R-014 CLOSED. Only R-013 minor left among reviews.
- 2:14 PM PST: T-046 pass 5 reviewed (split step + real dive in spec) — T-046 waits only on the human 2-player check. R-016 CLOSED. Queue: T-051 → T-052 → T-053 → T-054 → R-013/R-014 → T-011/T-048/T-049.
- ~2:15 PM PST LIVE: human feel notes → T-051 jump +60 % (4.8 / 11.2; launch 3.3279 / 9.7279, v0 36.137 / 61.784, air 0.6134 / 0.8748), T-052 LMB held before take-off starts spike charge AT take-off, T-053 shuffle-step legs in stance/ready holds, T-054 dive legs slap down after the belly flop (knees −45 → −5 + bounce). Order T-051 → T-054, then T-046 rest. GDD 3.3/3.6 updated. Coder commits 3be1791 (pass 5), 739272b/f2bf27c (R-016) NOT reviewed yet (last reviewed fc20716).
- 2:07 PM PST: R-018 CLOSED (bow-and-arrow arm, shoulder slerp). T-050 item 2 confirmed. Next: T-046 pass 5 → R-016, R-013/R-014 → T-011/T-048/T-049.
- 2:00 PM PST: T-050 ACCEPTED (keepalive; cause = Coder iteration shell is a Windows job object, in-shell rojo died with it; WMI start escapes it). Check next STATUS confirms keepalive PID 57908 survived. Human may close the test keepalive window on :34999.
- 1:53 PM PST: R-017 CLOSED (pass 4 toe-out in spec). GetRankInGroupAsync swap done; luau-lsp now suggests GroupService:GetRolesInGroupAsync (non-fatal) — leave it. Queue: T-050 → R-018 → T-046 pass 5 → R-016, R-013/R-014 → T-011/T-048/T-049.
- ~2:00 PM PST LIVE: human: spike arm "curls in on itself from the side instead of going backwards" → R-018 major (after T-050): bow-and-arrow cocking (abduction >90°, full horizontal abduction — Giatsis & Tilp 2022 JSSM 21:465 citing Seminati 2015); my old "150–160° from vertical" target caused it. §3 + §10.5 corrected with world-space bow checks (elbow up/out/back, hand beside head, never across).
- 1:55 PM PST LIVE: human saw the Rojo WebSocket err 56 again ("make sure these errors don't reoccur") → T-050 FIRST: supervised rojo-keepalive.ps1 (auto-restart, logs/rojo.log), Coder never runs rojo serve in its own shell (it dies with the iteration — pass 4 did exactly that) and never patches Studio scripts via MCP. Pass 4 (R-017 toe-out 12.4 / 16.3 / 13.0 / 12.5, GetRankInGroupAsync) not yet reviewed in detail — looks in spec.
- 1:47 PM PST: T-046 pass 3 reviewed → A-034. CI was RED e5f4e1f..7f8722b (luau-lsp, Coder fixed in 6510049) and I missed it — ALWAYS check the latest CI run (mcp__github__actions_list) on every review.
- 1:40 PM PST: T-046 pass 2 reviewed (21/21 fit, timing ±0.012, §9 chains in order, feet level) → A-033; §8 ankle roll ±30 added; R-017 minor toe-out 20.9/25 vs 12/10.
- 1:27 PM PST: R-015 CLOSED (Studio full-jump apex 7.098, air ~0.70–0.71 at 60 fps). Q-007 → A-032 (30 fps tap ±0.1 OK). Next for Coder: T-046 pass 2, R-016, R-013/R-014, then T-011/T-048/T-049 serve.
- 1:20 PM PST: T-046 pass 1 reviewed (20/21 poses fit; worst Δ 55 → 10) → A-031 approves its 4 deviations. Coder did pass 1 before seeing R-015 — A-031 puts R-015 next.
- Scheduled run ~21:15 UTC (1:15 PM PST) ran IN PARALLEL with the live-chat review 6338e2b (same range) — the live one won the push; I
  re-applied only what it lacked: R-015 **addendum** (launch-frame catch-up: with w 24.03 a tap jump is inside the window in the R-012-gated
  launch frame → tap apex 2.675–3.000; catch-up → 2.978–3.000), **R-016** minor (BlockTakeoff unreachable: hold is JumpCharge at take-off),
  **T-011 reopened** + **T-048 floater serve / T-049 jump serve** queued AFTER T-046 so the queue has ≥3 OPEN (numbers are first guesses in
  the P menu; replace with clip-13 measurements if they arrive first — hand-checked tables are in the tasks). GDD 3.10 + controls rows updated.
  A-030 #2 (live run): world-space targets beat §10 joint values in T-046 — that stands. ALWAYS `git fetch` right before writing.
- 1:15 PM PST: T-045 ACCEPTED (dive verified end to end), T-047 ACCEPTED on tests. Q-006 → A-029: NOT the full-frame prediction (my integrator: 7.33 at 60 fps); impulse-exact `floatFraction` instead (6.97–6.99 / air 0.719 at 30–144 fps) → R-015 major, do first. A-030: world-space targets beat §10 joint values in T-046. T-046 pass 0 (PoseMetrics) reviewed OK. Queue: R-015 → T-046 passes; R-013/R-014 minors. If the queue empties: next build is a minimal practice SERVE (GDD 3.10, Tier 2) — needs SPIKED serve numbers (clip 13 added to the HUMAN list).
- 1:03 PM PST: human: "figure everything else out on your own"; will upload SPIKED clips (12-item list in HUMAN.md) when able → analyse with ffmpeg frame-by-frame, character height = ruler, then write tuning tasks. Until then run autonomously: review T-047, T-045, T-046 passes; R-013/R-014 minors.
- 12:58 PM PST: human: float 2× longer → T-047 (FloatTime 0.49; air 0.7198 / tap 0.4946; window 24.0345) placed FIRST in TASKS.
- 12:55 PM PST: T-044 ACCEPTED (animations part 1), A-028 answers its 5 notes. Next T-045 (part 2 + dive check), then T-046 fit loop. Human wants to eyeball a 2-player test (Test → Clients 2).
- 12:36 PM PST: T-043 ACCEPTED (thump = rbxasset action_jump_land; HUMAN item for a better sound ID). Next: T-044 animations part 1.
- 12:30 PM PST: T-041 + T-042 ACCEPTED (settings menu, keybinds, camera/graphics). R-014 minor (save during join load). Human-only checks: real DataStore round trip (needs published place / API access), slider mouse drag, RMB-drag camera.
- 12:35 PM PST: human wants FULL skeleton/joint synergy analysis → ANIMATION_RESEARCH §10 full-body keyframe sheets (every joint, feet, squat depth, arm backswing, foot turn, weight shift; sources Honish 2005, Ridgway&Hamilton spike, Cefai 2024 CMJ, Wikipedia spiking, U Calgary, UVic, Volleyball Canada, Volleyball Ireland) + §11 synergy layers. Shoulder extension clamp −70. T-044/T-045/T-046 point to them. When reviewing T-044+: check every §10 row, not just headline angles.
- 12:25 PM PST: human asked about joint research → added ANIMATION_RESEARCH §8 joint ROM clamps (Physiopedia/AAOS, +10° margin, spike ER exception 140) and §9 proximal→distal kinetic chain (Wedaman spike prep 0.13–0.14 s, action 0.17–0.19 s; per-joint delays). T-044 (clamps + delays) and T-046 (clamp/sequence checks) updated.
- 12:18 PM PST: T-040 ACCEPTED (court 90×45). R-013 minor: spawn under the net → CourtService moves spawn to side A.
- Scheduled run Nov 25 (review f6768b4..17ed3e4): R-012 CLOSED (apex 6.96, air 0.617 — in spec; no bias). No open reviews. OPEN queue T-040..T-046 (7, enough). Coder next: T-040 court 1.5×. Keep reviewing T-046 pass tables as they land.
- 12:05 PM PST: T-039 ACCEPTED. R-012 (float launch-frame) still OPEN — Coder should pick it next (major).
- ~12:05 PM PST Nov 25: human away; wants animations researched + iterated autonomously. Wrote docs/ANIMATION_RESEARCH.md (Ridgway & Hamilton pass kinematics, HK overhead pass, USAV/Volleyball Canada block, Reeser 2010 spike magnitudes — PMC blocked fetch, sprawl design values) + T-046 fit loop (PoseMetrics, measured vs target ±8°). In check-ins: review each T-046 pass table; raise R-### for poses whose numbers or captures still look off; keep iterating. Queue order: R-012 (float launch fix), T-039..T-046.
- 12:00 PM PST Nov 25: X-003 done (all good except jump apex 7.45 → Q-005 answered A-027, R-012 major: float force on in the launch frame; fix before T-039).
- 2026-11-25: human dropped VAULT (useless in game). GDD 3.9 DROPPED; don't plan it. Open question list now empty.
- 2026-11-25 ~11:55 AM PST: human back on the LAPTOP (ran the .bat). Big batch queued in order: T-039 camera (zoom 6–400 ×1.15/notch; ShiftLock action LeftControl; unlocked = free cursor, RMB-drag turns, AutoRotate, aim via cursor ray; ClientSettings module), T-040 court 1.5× (90×45, horizontal distances ×1.5), T-041 settings menu + keybinds + DataStore save (SettingsSchema), T-042 camera+graphics tabs, T-043 thump + puff feedback, T-044/T-045 procedural R15 animations (Motor6D.Transform in PreSimulation, NetPose attributes) + dive end-to-end check. Human answered: court 1.5×, unlocked camera = Roblox right-drag (accepts RMB also = bump), Ctrl toggles. Check-ins back to 5 min.
- 8:32 PM PST check-in: T-038 ACCEPTED on tests (my spec's 0.80 s at FloatTime 0.4 was wrong; held apex → 0.6954 s). X-003 (items 1–6) still blocked: Studio has been in one Play session since ~7:37 PM PST on old code. Queue EMPTY.
- ~8:10 PM PST: human: float timing + ALL timings in the P menu → T-038 (Jump.FloatTime 0.245 replaces FloatSpeedWindow; poses, dive phases, stamina rates, practice, Zone.Duration, HUD timings). STANDING RULE: every new gameplay timing goes into TuneList in the same task — include it in every future task spec.
- 7:55 PM PST check-in: T-037 ACCEPTED on tests; its capture added to X-003. Queue EMPTY again. Studio has sat in a Play session on old code since ~7:37 PM PST (human's?) — blocks X-003; asked human to press Stop.
- 7:48 PM PST check-in: T-036 jump float ACCEPTED on tests (code + JumpMath verified); playtest → X-003 (human was in Play on OLD code — told them to Stop + Play to get new code). OPEN: T-037 receive hitbox ×2.
- ~7:50 PM PST: human: double the receive hitbox → T-037 (every dimension ×2: 9.2 × 1.6 × 6; BoxSize into TuneList, receiveBox reads Tune).
- 7:45 PM PST: human asked for jump float → T-036 (VectorForce cancels 50 % gravity while |vy| < 12; launch height lowered so apex stays 3/7; air 0.534 → 0.642 s). Also told human what's built vs not; asked how SPIKED's vault works (open). Vault + serve are the natural next mechanics.
- 7:40 PM PST: T-035 ACCEPTED (SETUP.md updated with its notes). Queue EMPTY → Coder idles. Waiting on the human's pick for the next build (serve/rally, animations, sounds, or tune first). Human is on PST — show times in PST. Check-in chain now 'Project NET 5-min check-in (PST)'.
- 03:32 UTC check-in: X-002 DONE — T-030/T-032/T-033 playtest numbers all match spec (hand-checked). T-034 ACCEPTED, R-011 CLOSED. OPEN: T-035 launcher fix only. Coder ran Play itself for X-002 (human saw Studio enter Play). Queue small on purpose; asked human what's next (serve/rally, animations, sounds, or tune first).
- 2026-11-24 ~03:40 UTC live chat: human reconnected Rojo (manual `rojo serve`) and restarted the Coder loop by hand (coder-loop.ps1). Human asked to RESUME the 5-minute check-ins (send_later chain from this chat session). Rojo dropped earlier because start.ps1 always restarts Rojo and the launcher was run twice (~18:35 local, 2 Coder loops) → T-035 launcher fix (reuse healthy Rojo, single loop lock, OneDrive place path), placed first. X-002 (playtests for T-030/T-032/T-033) still OPEN — Coder runs it once synced. T-034 + R-011 landed (75b5d61, cd89fc6) — not yet reviewed (last reviewed ca34d2a).
- Scheduled run 2026-11-24 (review c072fcb..ca34d2a): ACCEPTED T-030 (shadow), T-031 (tuning menu, full MCP playtest), T-032 (arc 16),
  T-033 (charge-scaled receive distance, 0.5 s buffer). T-030/T-032/T-033 accepted on tests (CI green run 45315643467); their Studio
  playtests were skipped (Rojo not connected on the new PC) → X-002 asks for them once synced. If X-002 numbers disagree, open a review.
  My T-031 spec was wrong: lower Set gravity → FLATTER set (fixed target + fixed TravelTime; apex rise = a²/2g + aT/2 + gT²/8). Told
  the human: raise Set.TravelTime for floatier sets. R-011 minor: AllowLiveTuning can't match a group-owned place (CreatorId = group).
  Wrote T-034 (export on Stop via BindToClose, `[NET] TUNE` lines). New feel call (c) in HUMAN.md: Spike.ChargeTime 0.4 s vs ~0.27 s
  jump rise. Queue is deliberately small (T-034 + R-011): human priority is feel tuning; animations wait for the human's prompts.
  Workflow for "apply tuning" export blocks in HUMAN.md: turn each into a Config tuning task (reason = human tuned it live).
- 2026-11-24 live chat: human moved to a new PC (setup done: Rojo + Roblox_Studio MCP connected, Coder loop running there; place file is in OneDrive\Documents, launcher looks in Documents — told human to re-save). Human feel note: receives 33 % higher → T-032 (ArcHeight 12 → 16), placed BEFORE T-031. Then T-033: receive distance × lerp(0.4, 1, charge) (buildReceive gains charge) + Receive.BufferTime 0.2 → 0.5 (answers feel call (b)); also before T-031. T-030 (754b0a8/e4e006c) landed — NOT yet reviewed (last reviewed still c072fcb).
- Human asked for an in-game tuning menu (power / speed / arc) → T-031 (runtime overrides via Tune + TuneList allowlist, server-authoritative, Studio-only by default, Export → HUMAN.md → Config). Queued after T-030.
- Human confirmed: SPIKED camera = shift lock, always on (GDD 2, T-028). T-028 is the next Coder task.
- 2026-11-23 ~15:23 local: human PAUSED the 5-minute check-ins (RESUMED 2026-11-24 ~03:40 UTC at the human's request). Hourly backup still runs.
- T-028 aim camera accepted (hourly run queued it; good reasons: RMB rotated default camera, Shift toggled shift lock). Ask human whether SPIKED's camera is mouse-locked over-the-shoulder.
- 2026-11-23 ~15:15 local: R-010 closed — ALL CORE MECHANICS BUILT (jump, receive, set, spike/feint, block/wipe, dive, ball feel, HUD). Queue intentionally empty: the Coder idles until the human's feel notes arrive. Turn each note into a precise tuning task.
- Run 23:09 UTC (ran right after a concurrent run that reviewed up to 7d28e12 — nothing new to review). Queue was empty → wrote T-028 aim camera (CameraController was still a placeholder; default camera swings while RMB held; Shift=sprint also toggled Roblox shift lock), T-029 touch readout (early/late ms, reject reasons — for the feel-test phase), T-030 ball shadow. Asked human to confirm SPIKED camera (HUMAN.md). R-010 then landed (5c7dc83) → verified and CLOSED. No open reviews; OPEN tasks T-028..T-030.
- T-027 accepted, R-009 closed. ONLY R-010 left for core mechanics. Then: human feel-test phase (HUMAN.md asks), animation prompts from human.
- T-025 HUD accepted; T-026 cancelled (dup from concurrent run — ALWAYS grep TASKS.md for an existing task before writing one). R-002, R-008 closed. Left for core: R-010, T-027 HUD extras. Then human feel-test phase.
- T-024 Dive accepted — ALL SIX CORE MOVES BUILT. Left: Q-003 impl (dive root path), T-026 HUD, R-002, R-008, R-010. Then human feel-test phase.
- T-023 accepted (block + wipe). Remaining core: T-024 Dive, T-026 HUD, R-002, R-008, R-010.
- Wrote T-026 HUD bars. After it: core mechanics complete → human feel-test phase, then animations (human prompts).
- T-020 accepted (dead-ball bounce). Later polish: volleyball texture so roll spin shows. Remaining core: T-023 Block, T-024 Dive, R-002, R-008, R-010; then HUD bars task (not yet written).
- A-020 done (moving/jump sets 3/3 each; root offsets 2.0–4.4). R-010: collidable part near net + raycast airborne check.
- Open feel questions to human: spike sphere size / late release; receive slab late window (~0.05 s).
- Scheduled run (review 30cc7c3..f02e930): R-006/R-007 CLOSED (playtest evidence). Render order now BindToRenderStep (ball Camera+1, buffers +2, visualizer +3). Added T-025 HUD bars, T-023 RMB-vs-feint rule, R-009 minor (remote FloorMaterial). Asked human in HUMAN.md: spike r 5 forgiving? receive slab has ~no late window. Coder next: A-020 root path for all touches (jump/moving sets), then T-020/T-023/T-024/T-025, R-002/R-008/R-009 minors. Set contact y up to 1 stud above box top — Coder checking with R-008.
- Two Architect sessions reviewed in parallel today (e605e7c landed while a scheduled run was reviewing the same range) — always `git pull` right before deciding what's new.
- T-019 accepted. A-020: all touches use the reported-root path (server copy lags ~0.23 s while jumping). Asked human about spike hitbox size (r 5 is forgiving).
- 2026-11-23 ~13:55 local: human is back; 5-minute check-ins RESUMED (were paused overnight). Resume them when the human says "I'm back". Coder had an uncommitted, cut-off T-019 (spike) iteration on the laptop — it resumes it first. R-006/R-007 still need their playtest evidence (Rojo must be connected). OPEN: T-019, T-020, T-023, T-024, R-002, R-008.
- Wrote T-024 Dive. All six core moves now specified (receive, set, spike/feint, block/wipe, dive, jump). Next to write: HUD bars, then animations once the human sends prompts.
- Wrote T-023 Block (+wipe), client-detected like other touches. Next: Dive T-024 (high pop to mid-court ≈22 apex, ~1.5 s).
- R-006/R-007 code verified; playtest pending (Rojo plugin disconnected — human asked). R-008 minor clamp.
- T-021 accepted. R-006 extended: clientTime = interpolated entry time + server sweep ±HitSweepTime (thin slab at 15 fps). Studio runs ~15 fps in background.
- R-007: set hitbox = box waist-up (human). Hitbox sizes now come from human feel tests; keep them in Config.
- R-006: human saw T-021 WIP slab — flip tilt (front low), thinner (0.8), smaller (4.6 × 3), centred on body. Set sphere (r 5) looked huge in the screenshot — expect feedback.
- T-022 accepted (hitbox visuals). MCP can record playtest video (saved on human PC) — use for animation review.
- R-004/R-005 (raised by the hourly backup run) closed. Hourly backup task is STILL ENABLED (disabling needs the human's OK). Two Architect runs can overlap at :06 — always pull before writing and re-check STATE counters.
- T-017, T-018 accepted. Set apex ≈19 (12 above net top) may feel too floaty — watch human feel notes. Next: T-022 visuals, T-021 slab+buffer, T-019 spike, T-020 bounce. Write Block T-023, Dive T-024.
- Scheduled run 05:10 UTC: reviewed T-017 (6fa1ca8) → ACCEPTED. R-004 major (stale rule: with t0 = t a 2nd request with t in (t1, issue time] hits the new ball → add issuedAt), R-005 minor (match answer by echoed requestTime). A live Architect chat session was editing TASKS at the same time (T-022 visuals, T-021 slab) — scheduled runs: pull right before committing and keep edits to REVIEWS/STATE/status lines. Block design sketch for T-023 (not written yet): world-axis box at net, centre root + n·1.5 (n = toward net), HandsTop 3.5, size (1.5, 3, 4), swept slab with entry fraction for contact time; return v = 0.6·|vin|·power, horizontal dir = (n·|vin.x|, vin.z) clamped to ±45°, pitch 30° down (check: vin (−100,−30,20) → (54.163, −31.890, 10.833)); reject grounded / too_far_from_net / not_blocking / wrong_direction; raise practice BlockSpikerHeight 11 → 13.5 so the practice spike is blockable.
- Human: receive hitbox = thick slab at body centre tilted forward (closer to flat). T-022 always-on hitbox visuals + T-021 moved before T-017 (priority). Block = T-023, Dive = T-024.
- Human: SPIKED's receive hitbox is a box around the character's middle → T-021 now uses an oriented box. Open question to human: does the receive fire automatically when the ball enters the box (while charged), or only on LMB release?
- R-003 closed. OPEN: T-017..T-021. Write Block T-022, Dive T-023.
- T-016 accepted (ball feel live, revised numbers). OPEN: R-003 (major), T-017, T-018, T-019, T-020, T-021. Write Block (T-022) + Dive (T-023) next.
- Second-opinion AI review folded into T-016: new BallFeel numbers, MaxAngularErrorDegrees 22, downward-hit apex trap, drag-aware planeCross window. Its claim that receive T≈1.65–1.75 s was WRONG (≈1.14–1.18 s, verified).
- T-015 accepted (first touch!). R-003 major (rewound contact + landing grace), T-021 receive buffer + swept hitbox. Block = T-022, Dive = T-023 when written. Human is consulting another AI for ball-feel numbers; sent them a brief (ball-physics-brief.md).
- Added T-020 cosmetic bounce/roll. Block = T-021, Dive = T-022 when written. Dive pop: high to mid-court (GDD 3.8 note). Don't trust client-sent ball positions (server rewinds its own trajectory).
- A-012: MCP mouse input may fail when Studio unfocused (human tabbed out during T-015). Coder should use FireServer probes + Studio-only client input bridge.
- Queued T-018 Set, T-019 Spike+Feint (both after T-016). Still to write: T-020 Block (+wipe, blocker clearance for feint), T-021 Dive, then animations.
- Human confirmed controls (GDD §2 'Confirmed by the human'): LMB alone on ground does nothing; receive = hold RMB, hold LMB to charge, release LMB. Check T-015/spike/block tasks against this.
- T-014 accepted. Human paused the loop (~04:40 UTC) to playtest; T-015 was mid-way. OPEN: T-015, T-016, T-017 — still need Set/Spike/Block/Dive tasks.
- Human: bump/set/spike must feel "real and fluid" like SPIKED (and LOCKED). Serves have NO spin (human). Added GDD 3.1b ball feel model → T-016 (per-touch gravity + drag, closed forms verified), T-017 (client prediction). Offered frame-by-frame measurement of SPIKED clips if human records them.
- T-013 accepted (practice machine, keys 6–0). OPEN: T-014, T-015. Must write next: Set, Spike, Block, Dive tasks (T-016+) soon so the queue stays ≥3.
- Human will write detailed animation prompts later; animation work comes right after core moves (before other tiers).
- T-012 accepted; A-009 touch power formula. Human ideas (NOT queued, human said don't build yet): time-freeze/Sandevistan libero ability, shadow-clone perfect-receive ability — Tier 3 techniques, only if human asks.
- T-010 accepted, R-001 closed. OPEN: T-012, T-013, T-014, T-015 (first real touch). Next to write: Set, Spike, Block, Dive (same TouchService pattern).
- T-009 accepted (sprint 24, jumps 3.06/7.11 apex, recharge 30/s). MCP input works while Studio is NOT focused (human was in another window during T-009 tests).
- **HUMAN PRIORITY:** ball physics + jump/block/receive/dive/set/spike only (ROADMAP tiers). T-011 deferred. T-013 practice ball machine added. Next tasks to write: bump stance + receive, dive, set, spike (incl. charge/aim), block, TouchService lag-comp validation, then core-move animations/camera.
- T-008 accepted. R-002 (no Zone points while active), T-012 exhaustion rules. OPEN: T-009, T-010, T-011, T-012. Next to write: bump stance+dive, TouchService (lag-comp), receive/set/spike/block.
- T-006 accepted: first visible ball. M1 remaining: T-010 (radius contact, antenna fault, R-001). Queued T-011 Rules (pure). Then M2 touches.
- T-004, T-005 accepted. R-001 (minor: remove Baseplate at runtime, visible OutFloor) to be done with T-006. Next: T-006 is the first visible ball — check the screen capture + numbers (land x≈7.06; net case y≈3.56 at t≈0.333).
- T-003, T-007 accepted; Q-001 approved (A-002). Watch T-004 for proof that getfenv Vector3 injection reaches src modules. Queued M2 T-008 (stamina/zone), T-009 (movement).
- T-002 accepted. GDD 3.3 jump heights revised to 3–7 studs (scale check), feint numbers added → T-007. X-001 asks for CI status.
- Human asked for 5-minute check-ins: done from the original chat via chained send_later; hourly scheduled task is the backup.
- T-001 accepted. CI uses CompeyDev/setup-rokit; type check via tools/analyze.sh (luau-lsp, globalTypes.None defs). Human's Git uses autocrlf — .gitattributes forces LF.
- First batch T-001..T-006 written in the initial scaffold. Next: write M2 tasks once T-004/T-006 are DONE.
- Spiked's real numbers are unknown; all tuning is driven by HUMAN.md feel notes.
- Watch for Q-001 (require convention) — answer it fast, it affects every module.
