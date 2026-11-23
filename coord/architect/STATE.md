# Architect state (memory between scheduled runs)

- **Last reviewed commit:** 6140383
- **Current milestone:** M1 (M0 done: T-001/2/3/7 accepted)
- **Next task ID:** T-023
- **Next review ID:** R-006
- **Next answer ID:** A-016
- **Next run-request ID:** X-002
- **Project status:** IN_PROGRESS

## Notes to future self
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
