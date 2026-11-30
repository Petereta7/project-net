# Task queue

> Owner: **Architect**. Coder: read-only. Report completion in `coord/coder/STATUS.md`.
> Work top to bottom; respect `Depends on`.
> **Standing rules (every task):** (1) every new gameplay timing goes into TuneList in the same task; (2) **animation regression check
> (human, 2026-11-25):** if a task changes input, timing, jump, charge or any state an animation reacts to, re-run the pose / one-shot harnesses
> for every affected move **and the transition at the changed moment** (the pose must start within one frame of its gameplay event; no one-shot may
> delay a pose the player asked for) and put the before/after timeline in STATUS. See ANIMATION_RESEARCH §7.
> (4) **no frozen body (human, 2026-11-25 ~9:10 PM):** no phase of any move may hold a static pose — airborne, grounded holds, after a one-shot ends;
> every joint keeps moving (> 5°/s, no joint still 2+ frames) and blends continuously into the next phase (T-066 / T-076 metric).
> (5) **network / edge Pass (human, 2026-11-25 ~10:40 PM: "add to your mandatory checks"):** every task that adds or changes something networked
> must, in its Pass: run once at `IncomingReplicationLag 0.1` (restore 0) and report the correction / snap; run 2 players (Clients and Servers)
> if another player sees or is affected by it; list every state it enters and show the exit on reject / timeout / respawn / leave / practice
> change; type-check + clamp + rate-limit every new remote with a malformed-payload test row. Gameplay time only via `GameClock`. The
> classes and their reasons are in RUN.md step 4 ("Mandatory bug-class sweep") — read them once.
> (3) **input-timing edge cases (human, 2026-11-25, after R-029):** every task that touches input or state transitions must put the
> press / release / event decision in a pure helper and table-test it at −3 … +3 frames around each transition it depends on (no input
> silently dropped or double-counted; the pose starts within one frame). T-072 adds a harness for the existing inputs.
> (6) **SPEED WITHOUT LOSING DEPTH (human 12:47 PM: "speed this up"; then 12:55 PM: "we should not be sacrificing quality or depth of work
>     for speed"). Quality wins every conflict.** Cut only waste. Never cut verification.
> (a) While editing, run the specs you touched (`lune run tests/run <name>`). Before **every** commit and push, run the full checks as
>     CLAUDE.md says. After every rebase, run them again: a clean rebase can still break behaviour.
> (b) Never run a long background sim (20-match record, 1500-rally report) at the same time as the test suite. They slow each other down
>     and make timing rows fail, which is waste, not depth.
> (c) Studio: collect the owed Studio rows and run them in **one** Play session per iteration, instead of starting and stopping Play for
>     each row (about a minute each). Every row keeps the rally count and depth its task asks for.
> (d) Metrics: keep the before / after tables the tasks ask for. Don't run the same 20-match table twice when the code under it didn't
>     change.
> (e) T-093 (Coder B) makes the same full suite faster: a fast tier for the edit loop, and CI running all tests in parallel jobs. No test
>     is dropped or weakened.
> (7) **TESTING BEFORE COSMETICS (human 1:03 PM PST: "always prioritize testing tasks in front of cosmetic or animation ones").** In every
>     lane, owed Passes / Studio rows / sim-vs-game checks / test infrastructure come before visual, animation or cosmetic work (bot
>     smoothing, one-shots, HUD polish, T-078), unless the human asks for a specific cosmetic item first.
> (8) **THE HUMAN'S INPUT NEVER REACHES A TEST (human 7:12 PM PST Nov 28: "if my player is being used for tests make sure none of my inputs can
>     interfere"; T-107):** whenever a Studio session drives or uses the human's character, Coder A first turns on the client **input lock**
>     (T-107). With it on, real keyboard / mouse / gamepad / touch input changes nothing: no actions, no movement, no camera turn. The harness
>     drives the character only through InputInject / server debug bridges, which bypass the lock. A banner shows "TEST RUNNING — your input is
>     paused". Turn the lock off at the end of the session, even when the session stops on an error. Until T-107 lands, A must not use the human's
>     character in a session; use spectate or bots-only rows. A row that truly needs real key events (user_keyboard_input) is the one exception:
>     say so in STATUS, keep it to that row, and lock again right after.
> (9) **ONE PRE-COMMIT COMMAND (T-113, accepted 1:20 AM PST Nov 29):** `lune run tools/check_all` *is* the CLAUDE.md check list (stylua, selene,
>     analyze, test_all, rojo build). Run it before every code commit and after every rebase that brings in code; STATUS quotes its result lines.
>     A refused commit means "run check_all again", never "work around the hook". (CLAUDE.md's block still lists the separate commands; same thing.)
> **⚠⚠ SCOPE (human 2:25 PM PST Nov 28, docs/ROADMAP.md "PROTOTYPE SCOPE"):** bot intelligence first; lane C in parallel; then **animation only** for presentation. **Out of scope:** techniques (M5, Stillpoint frozen as built), M7, anti-exploit / trust items (R-045, R-058, R-068 deferred), VFX / SFX / UI polish. Hardening = mechanics work in real play (no errors, fps, 2 clients, lag). Coders: skip any queued item in those categories, and say so in STATUS.
> **🔴 ALL THREE CODERS NOW (8:35 PM PST Nov 29, human: "put every agent on this now i want this done asap"): T-118 owner menu + spectators + chat-safe keys (GDD §2b).** **The human is restarting all three windows now to start T-118 immediately.** On restart, if your clone has uncommitted work from the item you were on, run `git stash push -u -m "<item> WIP (T-118 interrupt)"` first (never mix it into T-118), release that claim in CLAIMS.md, and note the stash name in STATUS; `git stash pop` it when you resume that item. Then claim your T-118 part: **C → part C (OwnerGate + server gating + ChatGate, FIRST: the others build on it), B → part B (Spectator role on the server), A → part A (the Owner menu + key removal + chat-safe input + spectator camera).** The contract below lets all three start at once. Resume R-108 (C), R-109 (B) and T-117 part 2's autopilot (A) after T-118 is accepted. T-117 part 2's **parked mode is replaced by T-118's Spectator role** (B builds it). This overrides the 9:44 PM Nov 28 "no menus" rule for this one menu only.
> **Coder A, on your next start (9:45 PM PST Nov 29):** the human may have closed your window and run `git stash push -m "R-114 WIP (publish)"` + `git pull` in your clone to get T-118 into Studio. If `git stash list` shows that entry, `git stash pop` it first (resolve any conflict in favour of main's T-118 code plus your R-114 change), then continue R-114.
> **🔴 NEXT FOR A AND C (10:40 AM PST Nov 30, human-confirmed): T-122** — C does part 1 (owner = Peter3ta only, small) right after its current Q-065 measurement unit; A does part 2 (tabbed owner window) as its next item after the review fix in hand.
> **MOVING B AND C TO THE HUMAN'S PC (9:08 PM PST Nov 29):** the human is setting up his desktop PC (on 24/7) to run Coders B and C, so the laptop keeps only A + Studio. **B and C: as soon as your T-118 part is committed, before anything else,** turn your interrupted stash into a patch file so either machine can resume it: `git stash show -p --include-untracked "stash^{/T-118 interrupt}" > coord/coder/wip/<lane>-<item>.patch` (e.g. `b-R-109.patch`, `c-R-113.patch`), commit it (`wip: <item> patch for the move (Coder <lane>)`), push, then `git stash drop` that entry. To resume an item: `git apply --3way coord/coder/wip/<file>`, then delete the patch file in your first commit of that item. Never run the same lane on both machines at once (the human closes the laptop window first).
> **🔴 NEW FIRST (11:35 PM PST Nov 29, human-confirmed): R-117 (B) twitching bot from the live game, then T-120 (C server + tools, A button) live-match recording + frame-by-frame analysis.** B: R-117 right after the R-109 unit you're in. **C: T-121 (move a lane between computers, small, the human needs it tomorrow) FIRST, then T-120 part C, then T-097 part 2 (wire the intent board into BotBrain / BotTeam; moved from B at 12:00 AM Nov 30 — C built part 1; C may edit the BotBrain / BotTeam allocators this part names: call / readDefence / commitDefence / assignBlock → TeamIntent; B stays out of those four until it's accepted; phase standard vs 32f2b2e4), then T-119.** A: T-120 part A (small) before R-114's re-run; finish R-114 first if it's nearly done.
> **MOVE (11:45 PM): all three coders now run on the human's desktop PC. The laptop is closed and its uncommitted WIP stays there (no wip/*-laptop branches).** Start fresh on the PC: **A** redoes R-114 from main (its laptop WIP is unreachable); **B** resumes R-109 from `coord/coder/wip/b-R-109.patch` (as of 9:39 PM), then R-117; **C** starts T-121, then T-120 part C (its R-113 patch is `coord/coder/wip/c-R-112.patch`). If `origin/wip/<lane>-laptop` ever appears, apply it only if your item isn't done yet. **Manual handover until T-121 lands:** the human may push your WIP to `wip/<lane>-pc` or `wip/<lane>-laptop`; on start, if such a branch from the other computer exists and your clone is clean, apply it (`git diff main...origin/<branch> | git apply --3way`) and say so in STATUS. If the laptop clone has stale uncommitted WIP from before 11:45 PM Nov 29, stash it as `old laptop WIP` and don't apply it if main already has that item.
> **12:10 AM PST Nov 30 (scheduled review):** **C: finish the T-120 part C slice you're in, then R-118 (major) + R-119 in one commit** (T-121's hand-over hole; the human uses it today), then back to T-120 part C → T-097 part 2 → T-119; R-121 (minor, Stillpoint activation pre-checks) with C's minors. **A:** R-114 (claimed 23:57) → R-120 (minor). **B:** unchanged (R-109 → R-117). T-120 part A accepted in code.
> **1:10 AM PST Nov 30 (scheduled review):** **C: R-123 (major, live-recording byte cap: the recordings share the experience's DataStore storage with player settings) + R-124 (index counts dropped chunks) in one commit, BEFORE T-120 part C slice 3** (slice 3's live_fetch lists keys instead of trusting `chunks`, see R-124); then T-097 part 2 → T-119; R-121 with C's minors. **A:** R-116 (claimed 00:41) → **R-122** (minor, ServeService foot-fault drop under lag; Studio row with the next session). **B:** R-117 (claimed 00:48). Done in code since 12:10: R-114, R-118 + R-119, R-120, R-109; T-120 part C slices 1 + 2 reviewed (A–L: R-123 / R-124 only).
> **2:20 AM PST Nov 30 (scheduled review):** **B:** R-110 (claimed 02:06) → **R-125 (major, small: StuckDetect misses a pinned bot with a small jitter, the live form of R-117; measured table in REVIEWS)**. B stays out of `planTeam` / `commitTeam` until T-097 part 2 is accepted (A-100). **C:** T-097 part 2 slice 2 **with A-100** (C makes the BotDriver hook behind `Bot.IntentBoard`; freeze the lane-odds snapshot once per attack) → A-099 goals (+ `goalAt`, through the fixed StuckDetect, R-125 item 5) → T-119; R-121 is A's now (claimed 02:15). **A:** R-121 → **R-126** (minor: stop the autopilot when the player loses its slot) **before** T-117 part 2's 20-rally Studio session. Reviewed since 1:10: R-117 (accepted in code at 2:13), T-117 part 2 slices 1 + 2, and T-097 part 2 slice 1 (A–L: R-125, R-126, A-100 only).
> **3:10 AM PST Nov 30 (scheduled review):** **C:** finish the T-097 part 2 slice you're in, then **R-127 (major: a press within one round trip of the serve toss sends a second toss; on a jump serve it kills the held LMB; A-042.2 was never built)**, then back to T-097 part 2 → A-099 goals → T-119. **R-128 / R-129 / R-130** (minor, ActionController: rejected diving set, freeze-timeout hitter reset, previous-frame sweep on release) go with C's minors. **A:** R-125 (claimed 02:52) → T-117 part 2's 20-rally Studio session (R-126 closed in code). **B:** R-110 when it's back (R-125 is A's now). Reviewed since 2:20: R-121 (cf312b6) and R-126 (d6e2b8d), both CLOSED in code after a full A–L review. Spot-check ActionController → R-127..R-130.
> **4:20 AM PST Nov 30 (scheduled review):** **C:** finish the T-097 part 2 slice you're in (2b = blocks on the board; **A-101: flip `Bot.IntentBoard` to 1 in 2b's commit if the post-R-110 phase standard passes**), then **R-133 (major, small: a forced Jump release — menu, alt-tab, Spectator, input lock — launches a real charged jump; CharacterController ignores R-115's "forced" tag)**, then T-097 part 2 slice 3 → A-099 goals → T-119. **R-132** (R-127 follow-up: a press between the echo and the drawn toss) and **R-134** (CharacterController stamina mirror / Spectator mid-dive) go with C's minors. **B:** finish the A-096 cross-dig re-measure, then **R-131 (major: a standing attack reached at run speed keeps the input held all flight and carries the hitter into the net; seed 8510 phase 1 reproduced on b6ce7c1)**. **A:** R-130 is done, R-113 claimed (4:1x); after it, T-117 part 2's 20-rally Studio session when Studio is up, else the next unclaimed lane C minor (R-132 / R-134, not R-133: C does it after its slice). Reviewed: R-127 (f05b154) and R-130 (0f3ace8) CLOSED in code; R-125 / R-128 / R-129 / R-110 had already been accepted by the live check-ins and get a light re-check here; T-097 part 2 slice 2a (05a1525, metrics only) is clean. CharacterController spot-check → R-133 / R-134.
> **5:10 AM PST Nov 30 (scheduled review):** **A:** R-134 (claimed 04:54) → **R-135 (major, small: a mouse click on a GUI reaches the actions. The gear / Owner button / chat-bar click tosses a held serve, a chat-bar click swings in a rally, and the Roblox Esc menu doesn't gate presses. Pure InputGate rule + rows, then its Studio row)** → R-136 (minor: a same-server rejoin while the old settings write is in flight) → T-117 part 2's Studio session when Studio is up. **C:** unchanged. Slice 2b (A-101 flip) → R-133 → slice 3 → A-099 goals → T-119. **B:** R-131 (claimed 04:52) → **A-102** (Q-063: measure the deep hitter-side seam on board 0 **and** 1, measurement only; the fix goes to C inside T-097 part 2 only if board 1 still leaks). Reviewed 1b2f938..4b8ac00: R-113 (8a48fbd) and R-132 (0340ef1) re-checked A–L, both stay accepted. The A-096 tool (abca40f) is clean. InputController spot-check → R-135. A-102 answers Q-063.
> **6:15 AM PST Nov 30 (scheduled review):** **C:** R-133 (claimed 06:02) → **A-103** (Q-064): slice 2c = A-100's intentTick re-auction on the real spike → `Bot.BlockStopShare` (measured as P(block touch | real path inside a claimed box span), not the 27 % all-attack rate) → re-run A-101's gate on a tree with R-131 (report seed 8520 phase 0 board 1) → A-099 goals → T-119. `Bot.IntentBoard` stays 0. **B:** A-102 (claimed 06:05) → **R-137** (minor: steerAir keeps the release entry ahead of a take-off glide, so a running block leans one frame late; board 1 only). **A:** R-135 (claimed 05:55) → R-136 → **R-138** (minor, BodyAnimator animates on a stalled localNow for one one-way latency after a freeze) → **R-139** (minor, a refused serve toss plays the full toss pose; with R-035) → T-117 part 2's Studio session when Studio is up. Reviewed 4b8ac00..d216f77: **R-131 CLOSED** (40b8289), R-134 stays accepted (SprintLock 9 re-run), slice 2b (2445b29) clean A–L (BlockBoard 9 re-run). Spot-check BodyAnimator → R-138, R-139.
> **7:20 AM PST Nov 30 (scheduled review):** **A:** R-139 (claimed 07:06) → **R-140 (major: a Block / receive pressed on the frame the ball enters the box is refused `not_blocking` / `not_in_stance`; the TouchRequest leaves on RenderStep before the Heartbeat ActionState. Client flag flush before every TouchRequest)** → R-141 + R-142 (minor, TouchService: feint clearance reads the blocker's flag at arrival; Stillpoint `own_touch` after your own block and in 1v1) → T-117 part 2's Studio session when Studio is up. C may take R-140 if A hasn't claimed it when slice 2c lands. **C:** slice 2c → A-103 (b) BlockStopShare → **A-104** seam slice (gravity depth `dg` replaces the straight-line `d`) → A-101's gate, which now also has the short-cross [12, 18) condition → A-099 goals → T-119. `Bot.IntentBoard` stays 0. **B:** R-137 (claimed 07:15) → the lane B order; re-run the A-102 table on C's seam tree. Reviewed d216f77..6eea4e5: **R-138 CLOSED** (35d6974), R-133 / R-135 / R-136 stay accepted (JumpForcedRelease 9, GuiClickGate 4, SettingsWriter 12 re-run), A-102 probe + tool (05a8e84, 8fc4344) clean. TouchService spot-check → R-140..R-142.
> **11:20 AM PST Nov 30 (scheduled review):** **B:** T-096 part 3 slice 2 (claimed 11:00) in **A-109's order: R-147 (a bot's jump charge survives the loss of its task: the slice-1 invariant) → R-148 (plan the tempo set at the setter's real touch power) → TempoHigh 1.05 → pin slide ≤ 8 studs (`Bot.PinSlideMax`, not 6) → a capped player-style fall-back instead of the uncapped legacy set → re-measure.** `Bot.SetByTempo` stays 0 until A-108's rule passes. **C:** T-122 part 1 (owner = Peter3ta) → A-107's IntentKeep slice with R-144 → **R-149** (minor, small: a refused dive restores a lastSpendAt older than a server spend; any coder with an empty lane may take it). **A:** T-122 part 2 is accepted in code; the owed Studio session (when MCP is connected) now lists R-143 bot palm ball, R-146 net knock at lag 0.1, R-140, R-060's HUD bar after a receive, R-032 optional dive-end set, T-117 part 2's 20 rallies and T-122's window captures. Reviewed ed0764b..bea486b: **R-143 (in code), R-146, R-060, R-032 CLOSED**; T-096 part 3 slice 1 accepted in code behind flag 0 (flag-0 hashes bit-identical). CharacterController spot-check → R-149.
> **12:15 PM PST Nov 30 (scheduled review):** **A:** T-119 (claimed 12:05) → **R-038 (major) per A-110** (Q-067 answered: hold the ball, not the clock; the freeze ends FreezeTime after the press; clients draw contactPos while frozen; hitter prediction with the hand-off and exit rows) → the owed Studio session when MCP is connected (now also R-035's lag-0.1 toss rows and T-122 part 1's owner rows). **B:** R-148 (claimed 11:55) **+ R-147 item 2** (a charging bot keeps its jump task / carries its charge; no cancel a player doesn't have) → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure. **C:** T-097 part 2: the real-spike re-auction → BlockStopShare → A-104 seam → the gate (cross [12, 18) cause report first). `Bot.IntentBoard` stays 0. Reviewed bea486b..fe45eb3: **R-035 (in code), R-144, R-149 CLOSED**; T-122 part 1, T-097 slice 2c, T-096 part 3 slice 2a accepted in code. BodyAnimator spot-check: the own-block BlockPress dedupe is safe (stepBlock's `isOwnBlock` guard stops the late local press); no new R.
> **2:10 PM PST Nov 30 (scheduled review):** **A (offline, Studio MCP still not connected):** **R-150** (minor: the hitter's held velocity reads a report that hasn't arrived, ~0.5× online; `HistoryStamp.velocityAt` backward from t) + **R-151** (minor: FreezeBodies glides a parked spectator; gate the blend on a freeze seen) in one commit → **R-038 slice 5 per A-112** (Q-069: the timeout / left drop waits in the hold and is drawn from its start) → the owed Studio session when MCP is connected (R-038 Pass at lag 0.1 + 2 clients, R-035, T-122, T-117). **B:** T-096 part 3 slice 2c (claimed 13:58) — **do the human's `Set.MaxSpeed` 51 → 56 first** (binding note at the top of T-096), then re-measure whether TempoHigh 1.05 and the pin slide are still needed before building them; don't pin rows to 51 ("needs 50.1 of 51"). Flag `Bot.SetByTempo` stays 0 until A-108's rule passes. **C:** T-097 part 2 per **A-113**: the BlockStopShare discount (0.42) → A-104 seam `dg` → the gate, all on `Bot.IntentKeep` 0; `Bot.IntentBoard` stays 0. Reviewed c59797f..b6b442c: **R-147 CLOSED** (7ea0d43), **R-013 CLOSED** (superseded by R-082); R-038 slices 3 + 4 verified in code; A-107 IntentKeep slice accepted in code. ServeService spot-check: no new R.
> **CURRENT ORDER (overrides file order, updated 2026-11-25 10:00 PM PST — human: "leave the animations for later, next I want you to work on the ability"):**
> **T-077 DONE + ACCEPTED (10:10 PM).** **Both coders, Stillpoint:** **T-067 ✅ ACCEPTED → T-068 Stillpoint map + click (incl. dummies)** — Coder A builds both (Coder B
> isn't running); if Coder B starts, B takes T-068's pure parts (`TouchMath.buildSpikeTo`, `StillpointMath` coverage grid + tests) while A does
> T-067. **R-024 CLOSED @ 87c12b1; Coder A claimed T-067 (10:08 PM).**
> **T-068 follow-up DONE @ a16f2e2 (reviewed 11:27 PM: R-039 / R-041 / A-043 fixed, freeze rows in, real-input freeze + click verified). T-068 still needs R-042 + the human's 2-player run (HUMAN.md).**
> **T-068 ACCEPTED 12:03 AM (R-042 fixed; 2-player run owed by the human). T-080 ACCEPTED 12:17 AM. R-043 + A-045.1 + R-033 Fix 2 FIXED 12:36 AM. Next (re-ordered 12:48 AM — Coder A rightly noted T-082 needs T-081's BotBrain, and Coder B isn't running): **X-009 ✅ DONE 1:02 AM → T-081 ✅ ACCEPTED 1:43 AM → T-082 bot players in Studio (+ R-044) — code in 389d02b / 1f973f4, CI RED → **R-047 BLOCKER first (BotService type errors)** → R-046 → ✅ R-048 → ✅ T-082 bots use Stillpoint + Pass (b, c, a, R-044 contests) → **T-083 IN-GAME ✅ wiring ACCEPTED 5:12 AM @ 75a67ed (6v6 bots-vs-bots 17 rallies 0 rejections, rotation / formation / you+5 / R-052 label OK; owed: real-input bump-stance hand-off row, lag 0.1 run) → NOW: **R-055 (steps 1–2 done; main cause = latency → T-089; next: BotService block-jump timing vs MatchSim)** → T-088 ✅ 12:15 → T-089 Studio Pass PARTIAL 12:58 + R-061 ✅ in code → owed rows batch 2:24 PM ✅ (R-059, R-040, R-053, R-061 after fix 7559294; T-089 row 2 + R-033 touchdown → after R-064) → **NOW for A (2:28 PM): R-056 + R-057 (second human in Bots mode + human view): functional and not waiting on B. Then the Studio rows as B lands part 8 / R-064 / T-094.** (**3:22 PM: R-055 ✅ CLOSED (c349878). Fold A-056's lag 0.1 row (a human who jumps after a bot's commit can block it) into the R-064 Studio Pass's lag 0.1 run: same session.** 3:12 PM order for A: R-055 re-run ✅ → the R-064 Studio Pass (B's 5 rows: T-089 row 2 at lag 0 / 0.1, the R-033 touchdown rows, the apex row, bandwidth + no fall-back lines, lag 0.1; + R-067's check once B lands it) → (8:30 AM Nov 28: after the R-070 + R-074 Studio rows, **T-104 part 0: measure the player's running-jump profile**) → (9:25 AM Nov 28) **R-075 Studio row, light, in the R-076 Studio session: Bots6 spectate 20 sets, blockers still go up on most attacks, 0 new rejections (the new read reaches BotService through `assign`)** → **T-094 Studio miss table ✅ 8:55 PM (6.0 % vs sim 6.7 %, no Studio-only reason)** → (fold R-067's Studio check (~60 reports / s on the unreliable remote) into the R-072 session) → **T-094 Studio miss table (B's step 2 landed 8:13: Bots6 spectate 30 rallies with the recorder; the `[NET] Missed reachable ball` lines + the table vs the sim; a reason only in Studio = a BotService wiring bug)** → **R-072 measure the delayed-looking ball on a spectating client (human 8:00 PM)** → R-056 + R-057 (with the `humanView` addendum) → **T-107 test input lock (human 7:12 PM; first, before any session that uses the human's character)** → **T-106 part 2 pancake dive Studio capture vs the reference (after C's part 1; human asked for it)** → **T-099 part 2 client: team-private heat-map view (after lane C's server part)**.** Rule 7: the test rows come before the features.) (**2:56 PM: the human accidentally stopped the Studio playtest during your R-055 re-run.** Nothing in `src/` is affected. Start Play again and redo the run from a fresh Bots6 start; don't merge partial rallies from the stopped session into the ±10 numbers.) (2:34 PM: A claimed the T-090 Studio look at 2:25, before this order: fine, finish it now (shift / pre-dive / cover / no new rejections; part 8 only moves the hitter's aim). Then R-056 + R-057. The R-055 Bots6-vs-sim re-run still waits for part 8.) → **(rule 7: testing first, one batched Studio session) was: owed test rows — T-089 row 2 (forced-aim human blocks, 10 at lag 0 + 10 at lag 0.1) + R-061 row (force a server-resolved block on the local player), R-059 key-4 hold row, R-040 dive-stamina lag row, R-053 no already_blocked lines, R-033 Studio rows** → **T-090 Studio look + R-055 Bots6-vs-sim re-run (after B's T-090 part 7)** → **T-092 map check (after B)** → **T-096 part 2 set charge input + feel Pass (after B's part 1)** → then features: R-056 + R-057 (2nd human) → T-087 replay client → then cosmetics: **R-062** (server-resolved block visuals) → **T-091** (smooth bot movement) → **T-087 replays part 2 (menu, rigs, free camera; after T-086)** → R-056 second human in Bots mode (+ R-057 human view / queued-touch hand-off, same file) → R-033 Studio rows → R-035 → R-038 → T-078. (old:) **NEXT after the R-046 rows (claimed 4:02): T-083 IN-GAME — wire BotService to BotTeam (6v6 formations / rotation / ball calling / set choice / block / attack in Studio) + A-047 fair teams (human gets bot teammates) + Bot.PracticeDifficulty 0.6 + practice label fix; then the 6v6 and you+5 vs 6 Studio runs** → R-037 Zone-end lag row → (old note: T-082 owed Studio Pass + bot polish, incl. BOTS USE STILLPOINT IN GAME (human 2:33 AM) (you-vs-bots InputInject rally, Stillpoint vs jumping blocker, bot reset mid-freeze, lag run, R-044 contests; fix what the rallies show) → T-083 Studio part once Coder B's brain lands relative-motion hitbox sweeps (found by the bot sim) → R-035 toss prediction** (at lag 0.1 a normally-timed serve press whiffs). X-009 includes the serve hand trace + jump-toss hit check owed from R-043.**
> **PERFECT BOTS (human 9:03 AM PST Nov 29: "dont tune down the bots for the sake of realism we are going for perfect ai bots"):** add **no** new handicap, deliberate error, noise or delay to make bots more human-like, and never lower a bot setting to match a 'realistic' number. The T-108 realism guard (A-087 / A-090) only checks that a **drill** measures the same situation a match has. It changes the drill, never the bots. Whether the existing floors at max difficulty go away: **answered 10:12 AM → T-116** (the limits switch off but stay on file; practice opponents at 100 % too; the player side is untouched).
> **REBALANCE (9:00 PM PST Nov 28, human: "sure whichever gets it done faster without sacrificing quality"). This overrides the lane B / C lines below where they differ.** Bot intelligence is the critical path and lane B has 9 items. The T-108 tuning tools aren't needed until T-085, the last item. So **Coder C takes the bot work that can live in its own module**, and B keeps everything in the planner core.
> - **Lane C, new order:** finish T-108 part 2 (claimed 8:50) → **T-109 part 1 block lean (pure box + server; B's T-104 part 2 needs it)** → **A-066 tools/test_all** (parallel checks; faster for all three coders) → **R-087 lean in the rewound history (server-resolved blocks + feint)** → **A-066 follow-up: time-balanced slow shards** (greedy by the `--times` table, so the wall time drops from ~323 s to ~230 s; small; rows: every test lands in exactly one shard, and the split is deterministic) → **T-102 serve with intent [C]** → (T-111 part 1a, claimed 10:31) → ~~T-112~~ ✅ ACCEPTED IN CODE 12:25 AM Nov 29 (live Pass waits on a human permission) → ~~T-102 part 2~~ ✅ ACCEPTED IN CODE 1:20 AM Nov 29 (default off) → ~~T-113~~ ✅ ACCEPTED 1:20 AM Nov 29 → ~~T-114 part 1~~ ✅ IN CODE 2:20 AM Nov 29 (the live probe got HTTP 403 → HUMAN.md; re-run the probe when the human says the key is fixed, then scenarios (a)–(e)) → ~~T-102 part 3 steps 2 + 2b~~ ✅ ACCEPTED 3:20 AM Nov 29 (A-084: no aim change; **parked** until R-063 fix 1 + R-093 are accepted, then one 60 × set measurement) → ~~R-092~~ ✅ / ~~R-091~~ ✅ CLOSED (Coder A did both) → ~~T-111 part 1b: the shape switch~~ ✅ ACCEPTED 4:20 AM Nov 29 (~~HitboxEdit + tune_apply~~ ✅ ACCEPTED 3:20 AM, done by A) → ~~T-097 part 1~~ ✅ ACCEPTED 4:20 AM → ~~rewindTime NaN guard~~ ✅ → ~~R-086~~ ✅ CLOSED → ~~T-110~~ ✅ ACCEPTED 5:15 AM Nov 29 (A did part A) → ~~A-074 refit~~ CLOSED on its fallback (A-086) → ~~R-099~~ ✅ / ~~R-098~~ ✅ CLOSED (A did both) → ~~T-108 part 3a~~ ✅ ACCEPTED 5:15 AM → ~~T-108 part 3b~~ ✅ ACCEPTED 6:15 AM Nov 29 → ~~R-100~~ ✅ CLOSED (A did it) → ~~T-108 part 4a~~ ✅ IN CODE 6:15 AM → **(6:15 AM, A-087 item 4) R-102 tuner champion on a fixed validation set → the Q-052 VisibleStateGuard move → T-108 part 3c class-forced drills + CI realism guard → part 4b → part 5 → part 6 pilot** → T-105 live check. X-010 (offline, light) whenever C is between items.
> - **Lane B NOW (10:12 AM PST Nov 29):** **R-109 (run / stand read) → R-110 (committed_elsewhere) → A-085 step 2 (incl. A-091's off-target-pass outside kills)** (A-095, 6:38 PM). **C does R-108 (cover the block rebound) by exception.** Then the order below. (**T-116 was claimed by Coder A at 5:12 PM; A does it, then R-107.**)
- **Lane B, new order:** T-090 part 9d (claimed 8:47) → ~~T-104 part 2 glide + lean~~ ✅ ACCEPTED IN CODE 12:25 AM Nov 29 (R-089 closed; `Bot.BlockGlide 1`) → ~~T-111 part 1c~~ ✅ ACCEPTED IN CODE 1:20 AM Nov 29 (bot reads through Tune; the shape switch follows C's part 1b) → ~~A-077 item 2~~ ✅ CLOSED 2:20 AM Nov 29 (A-080: met by item 1, 3.2 %; wipe band stays upright) → ~~A-077 item 1~~ ✅ IN CODE 2:20 AM Nov 29 (b91d744b; closes with R-093) → **R-063 + R-069** (step 1 ✅ IN CODE e288e75 / d741bdb0; **now fix 1 box-aware intercept, with R-094 near-net balls inside it** → ~~fix 1~~ ✅ IN CODE 4:20 AM Nov 29 (6ff86ff, hash 82a4e09a) + ~~R-094~~ ✅ CLOSED (33da1d3) → ~~R-093~~ ✅ CLOSED 5:15 AM Nov 29 → ~~R-097~~ ✅ IN CODE 5:15 AM (closes with A's Studio row) → **A-085 first-ball kill diagnosis (claimed 05:03; side-out 61 → 49 %; measure, then fix at the cause; A-087 item 5 adds set option share by rotation to the table)** → **R-101 receivers take the ball in front of the body (`Bot.ReceiveFrontBias`; after A-085 step 1's table)** → `Bot.BodyReaction` (A-083) → fix 3 dives → reflex → commitDefence → rest) → **R-095 glided Block `stale` in Studio (small)** → R-090 (with the part 1c shape follow-up) → **T-104 part 2c: running / swing blocks along the net + a charging bot may move (A-067) + running attacks timed for a full charge (A-082)** → **T-097 part 2: wire the board into BotBrain / BotTeam** → T-096 part 3 → T-100 → T-101 → T-085. T-102 is no longer in lane B.
> - **Territory for C (PROTOCOL "Third Coder", exception):** C owns two **new** modules, `src/shared/BotServe.luau` and `src/shared/TeamIntent.luau`, with their specs. In BotBrain, C may change only the bodies of `serveTask` / `jumpServePlan` so they call BotServe. C touches nothing else in BotBrain / BotTeam / BotDriver / MatchSim. B stays out of those two functions until T-102 is accepted. If C needs anything more in B's files, it leaves a hook and a note (STATUS + QUESTIONS).
> - **Lane A NOW (7:16 PM PST Nov 29): T-117 FIRST** (test free camera + no frozen human teammate, human-confirmed), then R-111, then T-116's practice Studio row.
> - **Lane A FIRST (5:05 PM PST Nov 29): the human's `.claude/settings.json` edit.** The human adds `"Bash(gh workflow:*)",` and `"Bash(lune run tools/sim_sweep --gha:*)",` to the allow list in **A's** clone (T-112 approval, 10:12 AM). When `git status` shows that change, commit it **exactly as he wrote it** (`human: allow gh workflow + sim_sweep --gha (T-112)`), with the usual checks, and push. B and C get it on their next pull. Touch nothing else in that file. If his JSON doesn't parse, don't fix it: say so in STATUS + HUMAN.md.
> - **Lane A NOW (9:52 AM PST Nov 29; A's lane is empty, and C is busy with A-090 / T-108 part 6):** **T-114 part 2: engine scenarios (a) live parity vs MatchSim (bots-only rally, same seed, touch kinds / blocks / point winner within tolerance) and (b) the server-resolved leaned block at injected lag (R-087).** Build them in `tests/engine/**` with offline rows (verdict parse, scenario registry). Physics does NOT step in a Luau Execution session (probe, run 46290058966), so the scenarios must drive everything by code, the way BotService already does. You can't start the workflow yourself (the `gh workflow` permission is still owed), so push the scenarios and say so in STATUS. **The Architect triggers `engine-test.yml` from the check-ins** and posts the run id + verdicts in RUN_RESULTS-style notes in STATE / REVIEWS. Claim it as `T-114 part 2 (A)`.
> - **Lane A addition:** T-109 part 2 (client lean input + whole-body roll pose + Studio rows) right after T-096 part 2 → ~~T-109 part 3~~ ✅ ACCEPTED 11:10 PM → ~~R-088~~ ✅ CLOSED 12:25 AM Nov 29 → ~~owed Studio rows for T-104 parts 1 + 2 and A-077 item 1~~ ✅ 2:20 AM Nov 29 (1 glided `stale` → R-095; near-net balls → R-094) → ~~HitboxEdit + tune_apply~~ ✅ ACCEPTED 3:20 AM Nov 29 → owed light rows, batch into any open session: R-063 step 1 late-stance look (receivers sprint in, drop into the stance late, 0 new rejections); later R-094's near-net batch and R-095's ≥ 20-glide row once B lands them → ~~T-111 part 2a~~ ✅ ACCEPTED 1:20 AM Nov 29 (J key, A-079) → ~~T-111 part 2b handles / pose / apex~~ ✅ IN CODE 3:20 AM Nov 29 (4bb6b21) → ~~R-096 + the part 2b shape toggle + gameplay rows~~ ✅ **T-111 ACCEPTED 4:20 AM Nov 29** → ~~R-063 step 1 late-stance row~~ ✅ → (A took **T-110 part A** CoM balance at 4:01 from lane C, fine: offline, C has part B) → **owed light rows, one session:** R-086 double-tap (input lock ON) + R-098 once C lands it; R-063 fix 1 look (Bots6 20 serves: receivers take the ball at the box side / front, passes reach the setter); R-097 near-net batch again once B lands it (x 0.5 / 0.8, z −12…12); R-095 ≥ 20 glides once B lands it. → (5:15 AM Nov 29) ~~R-086 double-tap~~ ✅, ~~R-063 fix 1 look~~ ✅ (→ R-101), ~~R-098 row~~ ✅; ~~R-097 near-net batch~~ ✅ (R-097 CLOSED 6:15 AM), ~~R-100 forced reject~~ ✅ (R-100 CLOSED); **now: R-095 (A claimed 06:01, a lane B item B hadn't claimed: fine)**; later R-101 20 serves (B). **T-115 balance pose fixes stay parked with the animation work** unless the human replies "fix balance now" in HUMAN.md (then it is A's next item).
> - **ABILITIES OUT EXCEPT STILLPOINT (human 9:42 / 9:46 PM: "i dont care about zone or any other abilities…"; "no stillpoint u can continue that i meant anything else like zone and other abilities"):** **Stillpoint is in scope**: bug fixes, the bots using it well, and tuning are all fine. The Zone and every other technique / ability are frozen as built. Nobody works on them; if a core change breaks one of their rows, use the smallest fix that keeps the old behaviour, or ask. T-108's BotParams **keeps** the `Bot.Stillpoint*` params and excludes `Zone*`.
> - **NO MENUS / UI / CURRENCY / SHOP (human 9:44 PM: "no menu no UI no yen no shop none of that"):** build no menus, currency, shop, inventory or codes. **Core-function HUD is in scope** (human 9:48 PM: "the set and stamina bars u can work on those, anything that has to do with the core functions of the game u can continue to work on"). T-096 part 2 gives the set charge a proper bar: either the existing charge bar labelled "Set", or its own if that reads better. Stamina-bar improvements are fine too. Existing debug / test tools stay. **Coder C:** BotParams keeps `Bot.StillpointThink*`; just make sure no `Zone*` param is tunable (a row).
> - **Quality bar unchanged:** same rows, mutation checks and sweeps as if B did them. Every bot change reports the 60 × set sweep vs the current default hash.
> **Lane B — Coder B (overnight order, updated 4:58 AM):** T-083 sim ✅ → R-049 / R-050 ✅ → **T-084 sim part ✅ ACCEPTED 4:58 AM** → R-051 ✅ 5:04 → R-053 ✅ 5:32 → **R-054 defence digs 1.1 % / serve never matters (step 1 diagnose first)** → **T-086 replays part 1 (human 7:20 AM: record + ReplayTrack + ReplayService)** → R-059 ✅ 10:47 → R-040 ✅ 11:08 → T-089 ✅ in code 11:34 → T-090 parts 1–6 ✅ 12:22 → T-090 part 7 ✅ 1:53 (window block + exact hitter view; robustness gap 0.5 pts) → **T-090 part 8 ✅ ACCEPTED 2:45 PM (e4ccc42; AimCommit 0.15)** → **R-064 ✅ FIXED in code 3:12 PM (c4c6a1e)** → **T-094 missed-ball detector (+ `match_record stillpoint=0` switch for Studio parity (A's R-055 note) + ~~R-065~~ (8:32 PM: do it inside R-074, the backup rework; no separate commit) + R-067 unreliable RootReport + R-066 one-frame phase swings digs / side-out) (human 1:24: bots that could dig but don't)** → R-071 ✅ 8:03 PM (CI green) → **R-070 ✅ 10:14 PM (fix 1; misses 94 → 58)** → **R-074 ✅ 8:15 AM (backup only when worth it; 941 → 0 attackers stolen)**; (was R-070's two miss bugs: a replan drops live dig tasks; no assignment after a block deflection (78 of 94 reachable misses; 7:40 PM, before T-095)** → T-103 ✅ 8:27 AM → **R-075 ✅ 9:12 AM (no oracle; the phase swing collapsed)** → T-099 part 1 ✅ 9:43 AM → R-073 ✅ in code 10:02 AM → **(3:45 PM re-order after the independent reviews) T-095 parallel sim runner (+ bootstrap CIs by match in the merged report; 60 matches / arm becomes the standard)** → **R-078 (sim_sweep stops a VM it started on every exit; was misnumbered R-077) + R-073 fix 4 (A-064: RootReportFresh = MaxRewind; no stale-root resolve)** → **T-098 one shared BotDriver (sim = game) + R-066 fix (actions at the planned instant, phase randomisation)** (step 1 ✅ 1:00 PM) → (R-080 → lane C) **(9:15 AM Nov 28 re-order, heat map: 48 % of kills are short pin-corner shots only a block can stop)** **T-090 part 9 block re-reads until take-off (A-056) + 9b min-max-arrival spot match (A-057, Q-022; also commitDefence) + 9c partial / late blocks still go up (human 8:05) — target: short pin-corner kills −50 %** → **T-104 running jumps for bot spikes + blocks (same physics as players; human 8:30 AM Nov 28)** → **T-090 part 9d seal the line (A-070; after T-104 part 1)** → **R-063 + R-069 one movement model, reflex press, commitDefence matching (+ pass quality)** → (R-068 → lane C) **T-097 team intent board: bots communicate, coverage decided together, no fixed slots (human 1:58)** → **T-096 part 3 bots use tempo / jump sets / double blocks (after lane C's part 1)** → **T-100 defensive instinct (settle at the hit, read the hitter's body, hedge between threats) + R-077 items 1, 2, 4 (read-error table, tap-jump read, readers over the window)** → **T-101 attacking smarts (shot variety, smarter setting, passes for the next touch)** → **T-102 serve with intent** (human 8:45 PM; ideas 8–11 team play / learning were NOT approved) → (T-093 → lane C) (T-095 moved up) → (T-092 dropped: techniques out of scope) **T-085 stage 1 self-play tuning + BotReward (uses T-094 misses + T-095 runner)** → ~~A-048~~ (withdrawn 1:07, A-052) → (R-040 / R-045 / R-058 → lane C) A-042 + R-033 Fix 1 → R-032. Studio Pass items stay with Coder A.
> **(✅ T-105 part 1 landed 1:37; the human starts Coder C.)** **HUMAN 1:35 PM PST Nov 28: "prioritize the development of coder c".** Coder A: T-105 part 1 (claimed 1:27) is your only item until it lands. Commit it as soon as the launcher works, with the Pass's `-SetupOnly` run, and add the HUMAN.md "double-click `Start ProjectNET C.bat` once" line. Nothing else goes before it. Polish can follow in a second commit.
> **Lane A now (6:10 PM PST Nov 28):** R-083 ✅ CLOSED (CI green, run 698) → **R-082 part 2 (claimed 6:05–6:07 PM; taken from lane C, OK: A does parts 2.1–2.4 including the Studio rows; lane C skips it)** → **R-084 refused queued dive (CharacterController, small)** → T-106 part 2 once C lands part 1 → T-099 part 2 client once C lands the server part.
> **Lane C — Coder C (new 1:20 PM PST Nov 28, human: "sure lets try it out"; rules in PROTOCOL.md "Third Coder"):** **T-105 part 1 (the launcher) is done by Coder A or Coder B: whichever finishes its current unit first claims it. It's small, and it jumps that coder's queue.** Then Coder C's own queue: **(8:12 PM human correction) T-096 part 1b set = camera look × charge speed, remove the apex / pitch tables (FIRST after R-085)** → **T-108 self-learning infrastructure: drills + CMA-ES tuner + fair comparisons + league (human 8:30 PM)** → **T-105 part 2 shared-VM safety (C's first task; until then C doesn't use `--host`)** → **R-081 lease rule + the T-105 live check (after B's clone is past cb7c530)** → **T-093 fast test tier (helps every coder's checks)** → **T-106 part 1 the official pancake dive (human's clip, §10.7c; offline poses + rows; human asked for it, so it jumps the queue)** → (R-082 part 2 → taken by Coder A at 6:05) **A-068 dive kick-hip exception (small, T-106 follow-up)** → **T-099 part 2 server part (team-private heat map; A builds the client after it)** → **R-080 late Block from the credited blocker = already_blocked** → (R-068 deferred: prototype scope) **T-096 part 1 set charge + pitch tempo (pure + server; B's part 3 bots-use-tempo waits for it, A's part 2 client after it)** (C claimed it at 7:42 ahead of A-066 / the T-105 live check. OK, but **do A-066 tools/test_all right after it**: every coder's pre-commit run is ~7 min serial) → the rewindTime NaN guard from R-045 (functional; the rest of R-045 / R-058 is deferred: prototype scope) → **(8:15 PM) R-086 own re-touch guard (a double F press 1–3 frames after a set is accepted and faults DoubleTouch; server `own_touch` + client drop; small)**. Studio rows stay with Coder A.
> **Then R-038 Stillpoint freeze starts at the press (part of the ability, before T-078).**
> **Then T-079 bug-class guards (30/60/144 fps rows, clock + float32 lint, malformed payloads) — lane B; Coder A if B isn't running.**
> **Then T-078 spike SPIKED-style (human 10:25 PM: "make those changes once you finish the ability" — arm ×2.5 no wait, building wind-up, tuck on).**
> **Then (gameplay fixes, not animation):** A-042 serve-toss double press → R-033 → R-035 toss prediction → R-037 Zone edge → R-040 dive stamina edge → R-045 toss trust radius → R-032 set at dive end → R-013 spawn.
> **Animations PAUSED until the human says otherwise:** (T-076 ACCEPTED 10:10 PM — nothing left on it), T-059 idle FINAL SPEC,
> R-023, R-036 (dive-end root pop), T-075, and the animation Studio evidence (T-058, T-063, T-065). Don't start them; don't revert anything already built.

---

### T-001 — Toolchain bootstrap
- **Status:** ACCEPTED (reviewed @ 0453ad1 — CI green, analyze step verified, LF fix good)
- **Milestone:** M0
- **Depends on:** —
- **Spec:**
  - `rokit install` installs every tool in `rokit.toml`. If a pinned version doesn't exist, pick the nearest
    released version and report it in STATUS.md (the Architect will update docs).
  - `rojo serve` syncs the project into an open Studio place (the human installs the Rojo Studio plugin; see docs/SETUP.md).
  - Make `.github/workflows/ci.yml` pass on GitHub. If the Rokit install step is wrong, fix it (you own CI config).
  - Add `luau-lsp analyze` to CI with Roblox type definitions and a Rojo sourcemap
    (`rojo sourcemap default.project.json -o sourcemap.json`). If you can't get definitions working, report why in STATUS.md.
- **Acceptance:**
  - [ ] All tools install; versions listed in STATUS.md
  - [ ] CI run green on GitHub (paste run URL or `gh run list` output in STATUS.md)
  - [ ] luau-lsp analyze step present (or reason reported)

---

### T-002 — Service/Controller bootstrap, Config, Net, Actions
- **Status:** ACCEPTED (reviewed @ fbfd97b — clean; playtest evidence good)
- **Milestone:** M0
- **Depends on:** T-001
- **Spec:** (see ARCHITECTURE.md §2, §5)
  - `src/server/init.server.luau`: requires every ModuleScript in `Services/`, calls `:Init()` on all, then `:Start()` on all,
    then prints `[NET] Server ready`.
  - `src/client/init.client.luau`: same for `Controllers/`, prints `[NET] Client ready`.
  - Empty placeholder modules for each Service/Controller named in ARCHITECTURE.md §2 (each with `Init`/`Start` no-ops).
  - `src/shared/Config.luau`: a frozen (`table.freeze`, deep) table containing **every** `TUNE` value in GDD.md, grouped
    (`Config.Ball`, `Config.Movement`, `Config.Stamina`, `Config.Jump`, `Config.Receive`, `Config.Set`, `Config.Spike`,
    `Config.Block`, `Config.Dive`, `Config.Serve`, `Config.Zone`, `Config.Rules`, `Config.Net`, `Config.Court`).
    Add `Config.Court = { Length = 60, Width = 30, NetHeight = 7.5, NetThickness = 0.3, OutMargin = 15 }` (studs, `TUNE`).
    Each value has a trailing comment citing the GDD section, e.g. `Gravity = 80, -- GDD 3.1`.
  - `src/shared/Net.luau`: one list of remote names (`BallTrajectory`, `TouchRequest`, `TouchRejected`, `MatchState`,
    `PlayerState`). Server side creates RemoteEvents in `ReplicatedStorage.Remotes`; client side waits for them.
    Export a typed getter per remote. Payload types documented in `Types.luau`.
  - `src/shared/Actions.luau`: action enum (Move, Sprint, Jump, BumpStance, PrimaryHit, SetForward, SetBackward, Dive,
    Recharge, Zone, Technique1, Technique2, Menu) + default KB/M bindings from GDD §2.
- **Acceptance:**
  - [ ] `--!strict` everywhere, selene + stylua clean, CI green
  - [ ] Studio playtest console shows both ready lines and zero errors/warnings from our scripts
  - [ ] Every GDD `TUNE` value present in Config exactly once
- **Playtest:** `start_stop_play` → `get_console_output` → confirm ready lines → stop.

---

### T-003 — Lune unit test runner
- **Status:** ACCEPTED (reviewed @ 68b9b62 — runner, red-CI proof, Q-001 verified in both runtimes)
- **Milestone:** M0
- **Depends on:** T-001
- **Spec:**
  - `tests/run.luau`: discovers every `tests/*.spec.luau`, runs them, prints pass/fail per test, exits non-zero on any failure.
  - Tiny assertion helper `tests/expect.luau`: `equal`, `near(a, b, eps)`, `vecNear(a, b, eps)`, `truthy`, `throws`.
  - Shared modules use `Vector3`. Investigate whether `@lune/roblox` exposes Roblox datatypes (Vector3) in Lune 0.11.
    If yes, inject them as globals in the runner before requiring modules. If not, write `tests/shim/Vector3.luau`
    (add/sub/mul/div/Magnitude/Unit/Dot/Cross, X/Y/Z) and inject it. Report which approach you used.
  - Shared modules must be requirable from Lune by path (Rojo-style `script.Parent` requires won't work in Lune).
    Decide on a require convention that works in both (e.g. string requires relative to file, which Roblox now
    supports, or a small resolver). **Write your decision as Q-001 in QUESTIONS.md before going far** — this affects every module.
  - `tests/Config.spec.luau`: all numbers finite, all durations > 0, all multipliers in sane ranges.
- **Acceptance:**
  - [ ] `lune run tests/run` passes locally and in CI; a deliberately failing test makes CI red (verify once, then remove)
  - [ ] Q-001 written

---

### T-007 — Config corrections (quick)
- **Status:** ACCEPTED (reviewed @ 7a90765)
- **Milestone:** M0
- **Depends on:** T-002
- **Spec:** GDD.md was revised (3.3 jump, 3.6 feint) after review of T-002:
  - `Config.Jump.MinHeight = 3`, `Config.Jump.MaxHeight = 7` (GDD 3.3, revised).
  - `Config.Stamina.JumpChargeCost = 4` — extra stamina × charge (GDD 3.3). Remove the "(charge surcharge TBD)" comment.
  - `Config.Feint = { Speed = 22, BlockerClearance = 1.5, NetClearance = 3, MaxLandingDistanceFromNet = 6 }` (GDD 3.6).
- **Acceptance:**
  - [ ] Values present, cited, CI green. Tiny task — do it right after T-003.

---

### T-004 — Trajectory module (pure, unit-tested)
- **Status:** ACCEPTED (reviewed @ 620981b — math re-derived, all cases match; Vector3 injection proven by the spec)
- **Milestone:** M1
- **Depends on:** T-003
- **Spec:** `src/shared/Trajectory.luau`. Gravity magnitude `g = Config.Ball.Gravity` pulls along −Y.
  ```
  type Curve = { amplitude: Vector3, frequency: number, phase: number }  -- lateral sinusoid offsets, may be a list
  type Trajectory = { p0: Vector3, v0: Vector3, t0: number, curves: {Curve}? }
  Trajectory.new(p0, v0, t0, curves?) -> Trajectory
  Trajectory.positionAt(traj, t) -> Vector3     -- p0 + v0*dt + 0.5*(-g)*dt^2 on Y, + Σ amp*sin(2π f dt + phase) - amp*sin(phase)
  Trajectory.velocityAt(traj, t) -> Vector3
  Trajectory.apexTime(traj) -> number           -- absolute time; t0 if v0.Y <= 0
  Trajectory.timeAtHeight(traj, y) -> number?   -- LATER (descending) root, absolute time; nil if never reached
  Trajectory.landing(traj, floorY) -> (number, Vector3)  -- time + position at floorY (descending root)
  Trajectory.planeCrossTime(traj, axis: "X"|"Z", value) -> number?  -- first t > t0 where position.axis == value
  ```
  Curve offset must be 0 at `t0` (hence the `- amp*sin(phase)` term). With curves, `planeCrossTime` / `landing` may
  use numeric root finding (bisection, tolerance 1e-4 s) — document it.
- **Required test cases** (g = 80 injected via a test Config override, not the real Config):
  - p0=(0,10,0), v0=(10,20,0), t0=0 → apexTime 0.25, positionAt(0.25)=(2.5,12.5,0)
  - landing(floorY=0) → t ≈ 0.809017 (= (2+√20)/8), position ≈ (8.09017, 0, 0)
  - timeAtHeight(13) → nil (apex is 12.5)
  - planeCrossTime("X", 5) → 0.5
  - t0 = 100 shifts every absolute time by +100
  - curve with amplitude (0,0,2), f=1, phase=0.3: offset at t0 is exactly 0; at dt=0.25 Z = 2*(sin(π/2+0.3) - sin(0.3))
- **Acceptance:**
  - [ ] all cases pass in CI
  - [ ] no Instance/`game` access in the module
  - [ ] proves the runner's `getfenv()` Vector3 injection reaches a required src module (Trajectory itself uses Vector3 — if it fails, switch the runner to another mechanism and report)
  - [ ] Config dependency injectable for tests (e.g. `Trajectory.withGravity(g)` or optional param)

---

### T-005 — Court builder + in/out rules
- **Status:** ACCEPTED (reviewed @ 23075c9 — see R-001 minor)
- **Milestone:** M1
- **Depends on:** T-002
- **Spec:**
  - `src/shared/Court.luau` (pure): court centered at origin, net along the Z axis at X=0 (teams on −X / +X).
    `Court.isIn(pos: Vector3): boolean` (lines count as in), `Court.sideOf(pos): "A" | "B"` (A = −X),
    `Court.netTopY()`. Dimensions from `Config.Court`.
  - Server builds the court at startup from code (`src/server/Services/CourtService.luau`): floor, boundary lines
    (thin parts), net (CanCollide false for players, visual mesh), net-top band part, two antennas, invisible out-zone floor.
    All parts in `Workspace.Court`, anchored. Material/colours are placeholders.
  - `tests/Court.spec.luau`: corners, line edges, just-outside points, sides.
- **Acceptance:**
  - [ ] Court appears in playtest; `screen_capture` attached to STATUS.md (describe what you see if images can't be committed)
  - [ ] spec passes; no hard-coded dimensions outside Config

---

### T-006 — Ball service + renderer (first end-to-end ball)
- **Status:** ACCEPTED (reviewed @ deef1ea — numbers match, 2 events only, debug bridge good; follow-ups in T-010)
- **Milestone:** M1
- **Depends on:** T-004, T-005
- **Spec:** (ARCHITECTURE.md §3)
  - `BallService` holds the current Trajectory, fires `BallTrajectory` to all clients on change, and on Heartbeat checks:
    floor contact (`Trajectory.landing`), net plane crossing below net top (= net hit: reflect X velocity × `Config.Ball.NetDamping` `TUNE 0.3`),
    out of `Config.Court.OutMargin` bounds. On floor contact: print `[NET] Ball landed IN side A` / `OUT` etc. and fire a server BindableEvent `BallLanded(pos, isIn, side)`.
  - Debug API (server only, for MCP `execute_luau`): `BallService:DebugLaunch(p0, v0)`.
  - `BallRenderer` (client): one ball part (Anchored, CanCollide false), position set from `Trajectory.positionAt(traj, workspace:GetServerTimeNow())`
    every `RenderStepped`. Hidden when no trajectory. Late joiners get the current trajectory on join.
  - Landing marker on the floor (client) showing the predicted landing point — `Config.Ball.ShowLandingMarker` (default true, for testing; may be disabled later).
- **Acceptance:**
  - [ ] Via `execute_luau` on Server: launch from (−20,10,0) with v0=(30,25,0) → crosses net at y≈8.89 (above 7.5),
        console reports landing IN on side B at x≈7.06 (t≈0.902 s after launch, g=80); ball visibly flies (screen_capture mid-flight)
  - [ ] Launch from (−10,6,0) with v0=(30,6,0) → reaches net plane at t≈0.333 s with y≈3.56 (below net top) → bounces back, lands side A
  - [ ] No per-frame RemoteEvent traffic (only on trajectory change)
- **Playtest:** start play (Server+Client), run the two launches via `execute_luau` (datamodel Server), read console, capture screen, stop.

---

### T-008 — Stamina & Zone (pure modules + PlayerStateService)
- **Status:** ACCEPTED (reviewed @ ea6749d — all required cases, 10 Hz changed-only verified; R-002 minor)
- **Milestone:** M2
- **Depends on:** T-003
- **Spec:**
  - `src/shared/Stamina.luau` (pure). State `{ value: number, lastSpendTime: number }`.
    `Stamina.new(now) ` → full (`Config.Stamina.Max`). `Stamina.spend(s, amount, now): boolean` — false and no change if
    `value < amount`; otherwise subtract, set `lastSpendTime = now`. `Stamina.drain(s, perSecond, dt, now)` — continuous cost
    (sprint), clamps at 0, sets lastSpendTime. `Stamina.tick(s, dt, now, recharging: boolean)` — if recharging: +`RechargePerSecond`·dt
    immediately (ignores delay); else +`RegenPerSecond`·dt only for the part of dt after `lastSpendTime + RegenDelay`. Clamp to Max.
    `Stamina.powerMultiplier(s)` → `ExhaustedPowerMultiplier` when value is 0 else 1. `Stamina.jumpCost(charge)` → `JumpCost + JumpChargeCost·charge`.
  - `src/shared/Zone.luau` (pure). State `{ points, activeUntil? }`. `addTouch`, `canActivate` (points ≥ Max and not active),
    `activate(now)` (points → 0, activeUntil = now + Duration), `isActive(now)`. Multipliers exposed via `Zone.multipliers(z, now)`.
  - Both modules take an optional config table for tests (same pattern as Trajectory).
  - `PlayerStateService` (server): one Stamina + Zone per player, ticked on Heartbeat; sends `PlayerState` payload to the owning
    client at 10 Hz **only when changed** (round stamina to 0.1).
- **Required tests** (g irrelevant; use real Config values): spend 10 at t=0 → 90; tick to t=0.5 (not recharging) → 90;
  tick from 0.5 to 2.0 → 90 + 10×(2.0−1.0) = 100 (capped); recharging from 50 for 1 s → 80 regardless of delay;
  spend 20 when value 15 → false, value stays 15; drain 12/s for 10 s from 100 → 0, never negative;
  jumpCost(0)=8, jumpCost(1)=12; Zone: 100 touches → canActivate; activate at t=5 → active at 24.9, inactive at 25.0, points 0.
- **Acceptance:** [ ] all tests pass in CI  [ ] PlayerState payloads observed in a playtest (`execute_luau` on Client printing received payloads)

---

### T-009 — Movement: sprint, charged jump, recharge (client + server authority)
- **Status:** ACCEPTED (reviewed @ c1db1c7 — all four measurements on target; server-forced sprint stop verified)
- **Milestone:** M2
- **Depends on:** T-002, T-008
- **Spec:**
  - `InputController`: maps raw input → `Actions` via `Actions.DefaultBindings`; exposes `InputController.Changed:Connect(action, isDown)`
    (a small Signal implementation in `src/shared/Signal.luau`, pure, tested). No other controller reads `UserInputService` directly.
  - Add remote `ActionState` (client → server): `{ sprinting: boolean, recharging: boolean }`, sent only on change. Server
    validates types; PlayerStateService drains/regens accordingly. Server is authoritative: if stamina hits 0, server forces
    sprinting false and tells the client via PlayerState.
  - `CharacterController`: WalkSpeed = Walk/Sprint/BumpStance speeds from Config; sprint only while stamina > 0.
    Charged jump: hold Space charges 0→1 over `Config.Jump.ChargeTime`; on release set `Humanoid.UseJumpPower = false`,
    `Humanoid.JumpHeight = lerp(MinHeight, MaxHeight, charge)`, then jump. Disable the default instant jump (character must
    not jump on press). Recharge (V held): rooted (WalkSpeed 0, no jump).
  - Jump stamina: client sends nothing extra — server deducts `Stamina.jumpCost(charge)` when it sees the Humanoid enter
    `Jumping`/`Freefall` state from `Running`; charge reported in a new `ActionState` field `jumpCharge: number?` sent on release (clamped 0..1).
- **Acceptance:**
  - [ ] Playtest via MCP: `user_keyboard_input` hold Shift+W 3 s → speed ≈24 (read HumanoidRootPart velocity via `execute_luau` Client) and stamina drops ≈36
  - [ ] Tap Space vs hold Space 0.6 s → measured apex height ≈3 vs ≈7 studs above standing (±0.5)
  - [ ] Hold V 2 s from low stamina → +≈60, character doesn't move
  - [ ] Signal spec passes

---

### T-010 — Ball: contact at radius, antenna & crossing-space faults (+ R-001)
- **Status:** ACCEPTED (reviewed @ 8516a22 — 0.886 s / x 6.58 and antenna fault at 0.667 s match)
- **Milestone:** M1
- **Depends on:** T-006
- **Spec:** (answers to T-006 questions, see A-005)
  - Floor contact uses the ball's bottom: landing height = `Config.Ball.Diameter / 2` (not 0). In/out is judged at the
    landing position's X/Z (the point under the ball centre), lines count as in. The renderer no longer pops up on landing.
  - Crossing space (GDD 3.1 / 3.13, real volleyball rule): when the ball crosses the net plane X=0 before landing,
    - `|z| > Court.halfWidth() − ballRadius` (touches an antenna or passes outside it) → **antenna fault**: rally ends at the
      crossing time, `BallService.Landed(pos, false, side)` with a new 4th arg `reason: "Antenna"`; ball stops at the crossing point and drops.
    - else if `y < netTop` → net hit (current behaviour, bounce).
    - else clean crossing.
    Extend `BallSim.Plan` with `faultTime?`, `faultPos?`, `faultReason: ("Antenna")?`. `Landed` reasons: `"In" | "Out" | "Antenna"`.
  - Also do **R-001** in this task.
- **Required tests** (g = 80, radius 0.75): launch p0=(−20,10,0) v0=(30,25,0) → lands where y = 0.75: t = (25+√(625+4·40·9.25))/80 ≈ 0.8860 s,
  x ≈ 6.580 → IN side B. Launch p0=(−20,10,14.5) v0=(30,25,0) → crossing at |z|=14.5 > 15−0.75 → Antenna fault at t≈0.6667.
  Launch p0=(−20,10,13) v0=(30,25,0) → clean crossing, lands IN.
- **Acceptance:** [ ] tests pass [ ] playtest: antenna launch logs `Antenna` fault; normal launch lands IN with no pop-up (screen_capture right after landing)

---

### T-011 — Rules module: touches, faults, scoring (pure)
- **Status:** ACCEPTED (reviewed @ a1deb9c, CI green run 250: Rules.luau pure, 13 tests cover every required case + serve / antenna / 1v1 / 25–0 / best-of-1; fault leaves state unchanged, faultWinner helper. Follow-up A-037: a serving-team touch before the receiving team plays the ball = fault `ServeTouch` — add it when wiring T-048)
- **Milestone:** M3 (pure part pulled forward)
- **Depends on:** T-046 (ordering only — human priority is the animation fit loop)
- **Note (2026-11-25):** a serve's first trajectory carries `serve = true` (T-048/T-049); a jump serve is a Spike with that flag. The caller
  maps `serve = true` → `applyTouch(..., kind = "Serve")` for both.
- **Spec:** `src/shared/Rules.luau`, pure, unit-tested. Players identified by an opaque id (number) + team (`"A"|"B"`).
  - Rally state `{ possession: TeamId?, touches: number, lastToucher: number?, lastWasBlock: boolean, servingTeam: TeamId }`.
  - `Rules.newRally(servingTeam)`; `Rules.applyTouch(state, playerId, team, kind: TouchKind, isOneVsOne: boolean) → (ok: boolean, fault: string?)`:
    - Touch by the other team (or first touch after serve crossing): possession switches, touches = (kind == "Block" ? 0 : 1).
    - Block never counts toward the 3; a player who blocked may touch next (that touch is #1).
    - Same team: touches += 1 unless Block; > `Config.Rules.MaxTouches` → fault `"FourTouches"`.
    - Same player twice in a row (not after own block, not in 1v1) → fault `"DoubleTouch"`.
    - Serve: `kind == "Serve"` sets possession = servingTeam, touches = 0 (serve isn't a team touch).
  - `Rules.pointWinner(state, landedSide: TeamId, landedIn: boolean, reason) → TeamId`: In → the team on the *other* side
    of where it landed wins; Out/Antenna → the team that did NOT touch last (`possession` team loses).
    Fault from applyTouch → the faulting team loses.
  - Score: `Rules.newScore()`, `Rules.addPoint(score, team) → setWinner: TeamId?` (`PointsToWinSet`, `WinBy`), `matchWinner(sets, bestOf)`.
- **Required tests:** 3 touches OK / 4th faults; block + 3 touches OK; same player twice faults, but OK after own block and OK in 1v1;
  landed IN on side B → A wins; landed OUT after B touched last → A wins; 24–24 → 25–24 no winner → 26–24 winner;
  best of 3: 2 sets wins.
- **Acceptance:** [ ] all tests in CI

---

### T-012 — Exhaustion rules (GDD 3.2 clarification)
- **Status:** ACCEPTED (reviewed @ b15ffbe — all required cases; client/server jump charge capped consistently)
- **Milestone:** M2
- **Depends on:** T-008, T-009
- **Spec:** GDD 3.2 says that at 0 stamina you can't sprint / charge jumps / dive, but **ball touches are still allowed at reduced power**.
  `Stamina.spend` returning false would wrongly block a spike when stamina is 5 and the cost is 10. Add:
  - `Stamina.spendForTouch(s, amount, now) → powerMultiplier`: spends `min(value, amount)`; returns 1 if it paid in full,
    else `ExhaustedPowerMultiplier` (the touch happens, weaker). PlayerStateService gets `SpendForTouch(player, base) → number`
    (Zone cost reduction applied first). Receive/set/spike/block/serve will use this (M2 touch tasks).
  - Jump: if stamina < `jumpCost(charge)`, the charge is reduced to the largest affordable value (min 0); if even
    `JumpCost` isn't affordable, the jump still happens at charge 0 and stamina goes to 0.
  - Dive: blocked (`Spend` false) when stamina < `DiveCost`. Sprint: blocked at 0 (already so).
- **Required tests:** spendForTouch(10) with 100 → 90, returns 1; with 5 → 0, returns 0.7; with 0 → 0, returns 0.7.
  Affordable charge: value 10 → charge 0.5 (8 + 4·0.5 = 10); value 6 → charge 0, value → 0.
- **Acceptance:** [ ] tests in CI

---

### T-013 — Practice mode: ball machine
- **Status:** ACCEPTED (reviewed @ ebfd7c9 — all four modes verified, >1000-case sweep, malformed payloads ignored)
- **Milestone:** M2 (Tier 1 — lets the human test every mechanic solo)
- **Depends on:** T-010
- **Spec:**
  - `PracticeService` (server): when enabled (`Config.Practice.Enabled`, default true for now), a ball machine on side B
    launches a ball toward the player (who is on side A) every `Config.Practice.Interval` (`TUNE 4s`) after the previous ball lands.
  - Modes, chosen by the player with chat-free keys (client → new remote `PracticeCommand { mode }`, validated):
    `"Receive"` (served-like ball: from (24, 9, rand z) aimed to land within 4 studs of the player), `"Set"` (soft high ball
    dropping ~2 studs in front of the player at the net-side), `"Spike"` (a set-like ball whose apex is 3 studs above
    `NetTopY + Jump.MaxHeight·0.6` and 3 studs from the net on side A, above the player's X/Z lane), `"Block"` (a spike from
    side B at y≈11 aimed down across the net at the player), `"Off"`. Keys: 6/7/8/9/0 (Practice only; add to Actions as
    `PracticeReceive`, … with a comment that they're dev bindings).
  - Launch velocities are solved from target point + flight time (pure helper `BallSim.solveLaunch(p0, target, flightTime, g)` → v0,
    unit-tested: launched ball passes through target at exactly flightTime).
  - Small on-screen text (TextLabel) showing current practice mode.
- **Required tests:** `solveLaunch((24,9,0),(−6,0.75,3),1.2,80)` → positionAt(t0+1.2) ≈ target (1e-4).
- **Acceptance:** [ ] spec passes [ ] playtest: each mode launches correctly (log launches; screen_capture one per mode)

---

### T-014 — Net tape (ball grazing the top of the net)
- **Status:** ACCEPTED (reviewed @ 6befd2d — hand-checked 0.753 s / x 6.93)
- **Milestone:** M1 (Tier 1 ball physics)
- **Depends on:** T-010
- **Spec:** Today a crossing with centre y ≥ net top is clean even if the ball's bottom clips the tape. Add a third case in
  `BallSim.plan` at the first X=0 crossing (after the antenna check): `netTop ≤ y < netTop + radius` → **tape**: the ball
  continues over (no bounce back) with horizontal velocity × `Config.Ball.TapeDamping` (`TUNE 0.55`) and vertical velocity
  set to `max(vy, 0) × TapeDamping` (pops up slightly / dies over the net). New `Plan.tapeTime?/tapePos?`;
  `BallSim.tapeDeflect(traj, t)` like `netBounce` (p0.X snapped to 0). Server re-plans after it; client predicts it like the net bounce.
  y < netTop stays a net hit (bounce back).
- **Required tests:** p0=(−10,6,0), choose v0 so the centre crosses X=0 at y = netTop + 0.3 → tape; the new trajectory starts at x=0
  with |vx| = 0.55·|vx_before| in the **same** direction and lands on side B. Centre at netTop + radius + 0.01 → clean crossing.
- **Acceptance:** [ ] tests [ ] playtest log shows `tape` for a grazing launch

---

### T-015 — TouchService core + bump stance + Receive (first real touch)
- **Status:** ACCEPTED (reviewed @ d9d0517 — 26.00 studs measured, 16 malformed payloads handled; spec follow-ups in R-003, T-021)
- **Milestone:** M2 (Tier 1)
- **Depends on:** T-012, T-013
- **Spec:**
  - **Config** additions (cite GDD 3.4 / ARCHITECTURE 3): `Receive.ShortDistance = 8`, `Receive.LongDistance = 26`, `Receive.ArcHeight = 12`
    (apex above contact), `Receive.HitboxForward = 2` (hitbox centre = HRP + facing·2), `Net.HitTolerance = 1.0` (extra studs
    the server allows for latency), `Net.HistorySeconds = 1`.
  - **Pure `src/shared/TouchMath.luau`:** `receiveVelocity(contact: Vector3, yawDir: Vector3 (unit, horizontal), pitchDeg: number,
    charge: number, errorDeg: number, g: number) → Vector3`. Distance = lerp(Short, Long, 1 − |pitch|/90) (pitch clamped ±90).
    Yaw rotated by `errorDeg` (caller passes a random value in ±MaxAngularErrorDegrees·(1−charge)). Apex = contact.y + ArcHeight;
    vy = √(2g·ArcHeight); flight time to y = floorContactY: t = (vy + √(vy² + 2g(contact.y − floorY)))/g; horizontal speed = distance / t.
  - **Client:** RMB on ground → bump stance (ActionState gains `bumpStance: boolean`); LMB held in stance charges 0→1 over
    `Receive.ChargeTime`; on release, if the client sees the ball inside the receive hitbox, fire `TouchRequest { kind="Receive",
    aim=camera LookVector, charge, clientTime=GetServerTimeNow() }` and play a placeholder bump pose immediately (arms forward).
  - **Server `TouchService`:** keeps a ring buffer of each player's HRP CFrame (Heartbeat, `Net.HistorySeconds`). On TouchRequest:
    type-check every field (Vector3/number/finite/known kind), clamp charge 0..1, normalise aim; `t = clamp(clientTime, now − MaxRewind, now)`;
    reject if the current trajectory started after `t`. Player must be grounded and in bump stance. Ball position at `t` must be within
    `HitboxRadius × zone hitbox mult + HitTolerance` of the rewound hitbox centre. Then `PlayerStateService:SpendForTouch` (power mult
    scales distance), `AddTouch`, build the trajectory from the **ball's current position** with `TouchMath.receiveVelocity`
    (yaw = player facing at t, pitch from aim), `BallService:SetTrajectory(traj, "Receive", userId)`. First valid request wins
    within one ball trajectory (ignore later ones for that trajectory). Failures → `TouchRejected { kind, clientTime, reason }`.
- **Required tests (TouchMath):** contact (0,3,0), yaw (1,0,0), pitch 0, charge 1, error 0, g 80 → the resulting trajectory's apex
  y = 15 and it lands (y = 0.75) at x ≈ 26; pitch 90 → lands at x ≈ 8; error 10° → landing direction rotated 10°.
- **Acceptance:**
  - [ ] TouchMath spec in CI; malformed TouchRequest payloads (wrong types, NaN, huge numbers) are rejected without errors (server probe)
  - [ ] Playtest with the practice machine in Receive mode: move to the marker (`character_navigation`), enter stance, charge, release
        in time → `[NET] Receive by <name> charge 1.00` and the ball lands ≈26 studs away with level camera; a late release → TouchRejected
        `out_of_range`. Report measured distances.

---

### T-016 — Ball feel model: per-touch gravity + air drag (closed form)
- **Status:** ACCEPTED (reviewed @ 70ff7b3 — RK4-checked, k→0 exact, spike landings re-derived 16.28/0.414 & 15.34/0.419; revised numbers applied)
- **Milestone:** M1 (Tier 1 — human priority: bump/set/spike feel)
- **Depends on:** T-015
- **Spec:** (GDD 3.1b)
  - `Trajectory.new(p0, v0, t0, curves?, gravity?, drag?)` stores `drag` (k ≥ 0). If `k < 1e-6` use the existing parabola code
    path unchanged. Otherwise `positionAt`/`velocityAt` use the GDD 3.1b closed form. `planeCrossTime` (no curves): closed form
    `dt = −ln(1 − k·(value − p)/v)/k`, nil if the log argument ≤ 0 or dt ≤ 0. `timeAtHeight`/`landing`/`apexTime` with drag:
    apex is closed form (`vy = 0` → `dt = ln(1 + k·v0y/g)/k`, **only when v0y > 0** — else apex dt = 0, since the log goes negative for downward hits); the descending
    height root uses bisection between `lo = max(0, apexDt)` and a bracket found by doubling (tolerance 1e-5 s). If p0.Y < y and v0y ≤ 0 → nil. Curves + drag: curves are added on top as today, but the `planeCrossTime` scan window must be drag-aware: the linear part stalls at
    `p + v/k`, so use `dt = −ln(1 − k·d/|v|)/k` for the window (d = |value − p| + reach) and `DEFAULT_HORIZON` when `k·d ≥ |v|`.
  - `BallSim.solveLaunch(p0, target, T, g?, k?)` with drag: `e = (1 − e^(−kT))/k`, `v0x = Δx/e`, `v0z = Δz/e`,
    `v0y = vty + (Δy − vty·T)/e` with `vty = −g/k`.
  - `Config.BallFeel = { Default = {GravityScale=1.00, Drag=0}, Serve = {GravityScale=1.05, Drag=0.20}, Receive = {GravityScale=0.95, Drag=0.22},
    Set = {GravityScale=0.82, Drag=0.12}, Spike = {GravityScale=1.45, Drag=0.65}, Feint = {GravityScale=1.15, Drag=0.30},
    Block = {GravityScale=1.35, Drag=0.35}, Dive = {GravityScale=0.90, Drag=0.20} }` (all TUNE; revised 2026-11-22 from a
    second-opinion review, spike numbers checked: 140 studs/s from y=13 near the net needs ≈ −15° pitch to land in).
  - Also set `Receive.MaxAngularErrorDegrees = 22` (was 35: a 0-charge dig at 26 studs strayed ≈15 studs sideways — out of the court). `BallService:SetTrajectory` /
    the touch builders create trajectories with `Config.Ball.Gravity × GravityScale` and `Drag` for the kind.
  - `BallSim.netBounce`, `tapeDeflect` and `dropAt` must carry the incoming trajectory's gravity **and** drag (A-011).
  - `BallTrajectoryPayload` gains `gravity: number, drag: number` (A-003 anticipated this); the client rebuilds with them.
  - Re-express `TouchMath.receiveVelocity` and `PracticeMath` launches via `solveLaunch` with the kind's g/k (receive: target at
    the GDD distance, flight time chosen so the apex is ≈ ArcHeight above contact — solve T numerically or keep T as a Config value
    `Receive.FlightTime` `TUNE 1.15`, your choice; report it). **Keep ArcHeight as the driver** (T-015's apex-based receive): it gives T ≈ 1.14 s without drag and
    ≈ 1.18 s with Receive feel (g 76, k 0.22) — verified numerically.
- **Required tests:** drag k=0.35, g=80, p0=(0,10,0), v0=(40,10,0): `positionAt(0.5)` ≈ (18.3478, 5.1456, 0) (1e-3, verified by
  numeric integration). `solveLaunch((24,9,0),(−6,0.75,3),1.2,80,0.2)` → `positionAt(t0+1.2)` = target (1e-4). k = 1e-9 behaves
  exactly like k = 0. Landing/planeCross with drag agree with a brute-force 1 ms sampling within 1e-3 s.
- **Acceptance:** [ ] tests [ ] practice modes still pass their T-013 checks (re-run) [ ] screen_capture of a Spike-kind launch
  (use `BallDebugLaunch` with kind) showing a visibly steeper dive than the old parabola (two captures side by side)

---

### T-022 — Always-on hitbox visuals (debug) — **PRIORITY: do next**
- **Status:** ACCEPTED (reviewed @ fa2f56c — shared geometry, dim/lit/green verified)
- **Milestone:** M2 (Tier 1 — human wants to see hitboxes while playing)
- **Depends on:** T-015
- **Spec:**
  - `Config.Debug = { ShowHitboxes = true }` (human request: on all the time for now).
  - Client `HitboxVisualizer` controller: for **every** character in the game, draw each touch hitbox that exists in code (receive now;
    set/spike/block/dive as those tasks land) as local-only parts: Anchored, CanCollide/CanTouch/CanQuery false, CastShadow false,
    ~0.8 transparency, Neon material, updated every RenderStepped from the **same shared geometry functions** the touch code uses
    (e.g. `TouchMath.receiveBox(rootCFrame, mult)`), so the drawing can never disagree with the real check. Colour per hitbox kind
    (receive blue, set yellow, spike red, block purple, dive orange); brighten/turn green while the ball is inside it.
  - Only show a hitbox while it is "live" for the local player's state? **No** — show them always (human wants to see them), but dim
    (0.92 transparency) when the move isn't currently possible (e.g. receive box while not in bump stance).
  - Also draw the ball's own collision sphere (radius 0.75 wireframe/SelectionSphere) and keep the landing marker.
  - Performance: reuse parts, no per-frame Instance creation.
- **Acceptance:** [ ] screen_capture with the receive hitbox visible around the character, dim and lit states [ ] green while the ball is inside
  (capture during a practice Receive ball) [ ] no new remotes

---

### T-021 — Receive box hitbox + input buffer (forgiving timing)
- **Status:** ACCEPTED (reviewed @ 3c0394e — buffer 0.12/0.20 received, 0.22 whiffed; shape changes in R-006/R-007)
- **Milestone:** M2 (Tier 1 — feel)
- **Depends on:** T-015
- **Spec:** T-015 showed a fast ball is inside the receive hitbox for only ≈0.1 s. Add input buffering (standard in action games):
  releasing LMB (fully or partly charged) while the ball is **not yet** in the hitbox **arms** the receive for `Receive.BufferTime`
  (`TUNE 0.2 s`; human confirmed SPIKED's hitbox stays active a little after release). The visualizer (T-022) shows the armed
  window (receive box pulses while armed). While armed, the client checks every frame and fires the request the moment the ball enters the hitbox, with the
  charge it had at release. Releasing after the ball has passed still whiffs. Same idea, `TUNE 0.1 s`, will apply to sets/spikes
  (add `Set.BufferTime`, `Spike.BufferTime` to Config now, used by T-018/T-019).
  **Hitbox shape (human, from SPIKED): a thick slab at the centre of the body, tilted forward so it is closer to flat than upright.**
  Oriented box in the character's frame (follows HRP yaw only): centre = HRP + facing·`Receive.BoxForward` (`TUNE 1`) + up·`Receive.BoxUp`
  (`TUNE 0`); size `Receive.BoxSize = (Width 4.6 sideways, Thickness 0.8, Length 3)` (`TUNE`, revised by R-006). The Length axis lies in the forward/up plane,
  tilted `Receive.BoxTiltFromFlat` (`TUNE 30°`) from horizontal with the **front edge lower, back edge higher** (human, R-006); Thickness is perpendicular to it. Build it as
  `CFrame.new(centre, centre + facing) * CFrame.Angles(math.rad(tilt), 0, 0)` with local size (Width, Thickness, Length) — and make the
  sign of the tilt a single Config value so the human can flip it after seeing it (T-022 visuals). Zone hitbox multiplier scales the
  size; server adds `Net.HitTolerance` to each half-extent. Remove `Receive.HitboxRadius`/`HitboxForward` once unused.
  Hit test uses the **swept** ball path between the previous and current frame (segment vs box, slab method, ball radius added to
  the half-extents) so a fast ball can't skip through between frames (client and server — server checks the segment over [t − 1/60, t]).
- **Required tests (pure)** (write the box as a CFrame + size and test through one shared `TouchMath.receiveBox(rootCFrame, mult)`):
  - Tilt 0, facing +X, HRP (0,3,0): box spans x ∈ [−2.5, 4.5], y ∈ [1.5, 4.5], z ∈ [−3.5, 3.5]; (4,3,3) in, (4,4.6,0) out (bare box).
  - Tilt 30°: the point HRP + facing·(1 + 3·cos30°) + up·(3·sin30°) (on the length axis, 3 studs from centre) → in; the same point
    moved 1.6 along the box's thickness normal → out (1.6 > 1.5).
  - Swept with ball radius 0.75: segment (−10,3,0)→(10,3,0) → hit at tilt 0 and 30°; segment (−10,6,0)→(10,6,0) at tilt 0 → miss (6 > 4.5 + 0.75).
- **Acceptance:** [ ] tests [ ] playtest: release 0.12 s early → receive still happens (log shows `buffered`); release 0.2 s early → whiff

---

### T-017 — Fluid touches: client-side prediction + smooth reconciliation
- **Status:** ACCEPTED (reviewed @ 6fa1ca8 — pose + contact on the same frame, 0.000-stud correction at 150 ms lag; R-005 minor)
- **Milestone:** M2 (Tier 1)
- **Depends on:** T-015, T-016
- **Spec:**
  - When the local player sends a TouchRequest, the client immediately builds the **same** trajectory the server will build
    (shared pure builder in `TouchMath`, same inputs; random receive error → server sends the seed back, so until then the
    client predicts with error 0) and renders it at once.
  - When the server's `BallTrajectory` for that touch arrives, `BallRenderer` blends from the predicted position to the
    authoritative one over `Config.Ball.ReconcileTime` (`TUNE 0.1 s`, smoothstep). If the server **rejects** the touch, blend back
    to the old trajectory the same way.
  - Other players' touches are rendered as today (no prediction).
- **Acceptance:** [ ] with 150 ms simulated latency (Studio: File → Studio Settings → Network → Incoming Replication Lag 0.15) the
  ball leaves the player's arms on the same frame as the bump pose (screen_capture sequence / logged frame times), and the
  correction after the server reply is < 0.5 stud for an error-free receive.

---

### T-018 — Set (F forward / R backward)
- **Status:** ACCEPTED (reviewed @ 3d73efc — 18.00/14.00 studs, target y 11.5, apex 19.16 re-derived)
- **Milestone:** M2 (Tier 1)
- **Depends on:** T-016
- **Spec:** (GDD 3.5, controls in GDD §2 "Confirmed by the human")
  - Keys F / R, on the ground **or** in the air (jump set). Request `TouchRequest { kind="Set", aim=camera LookVector, charge=1,
    clientTime }` with a new optional field `setBack: boolean` (R). No charge for sets.
  - Hitbox: sphere `Set.HitboxRadius` centred `Set.HitboxUp` (`TUNE 3`) above the HRP (above the head). Same lag-compensated check as T-015.
  - Direction: horizontal part of the camera look (F) or its opposite (R); if the horizontal part is ~0, use character facing.
    Distance from camera pitch like the receive: `lerp(Set.ShortDistance TUNE 6, Set.LongDistance TUNE 18, 1 − |pitch|/90)`.
  - Target = contact + dir·distance at height `NetTopY + Set.TargetAboveNet` (`TUNE 4`) — i.e. a hittable point, not the floor.
    v0 = `solveLaunch(ballPos, target, Set.TravelTime, g·BallFeel.Set.GravityScale, BallFeel.Set.Drag)`.
  - Power from A-009 scales the distance (exhausted sets fall short). Cost `Stamina.SetCost`. Placeholder pose: both hands above head.
  - Client prediction per T-017 (sets have no random error).
- **Required tests (pure, in TouchMath):** contact (−8, 9, 0), F with camera yaw +X and pitch 0 → trajectory passes through
  (10, 11.5, 0) at t0 + 1.1 (1e-4); R with the same camera → passes through (−26, 11.5, 0); pitch 60° → distance 10.
- **Acceptance:** [ ] tests [ ] playtest with practice mode **Set** (key 7): set forward and back, log measured targets; capture one set apex

---

### T-019 — Spike + Feint
- **Status:** ACCEPTED (reviewed @ b4c3494 — speed 99.7 at charge 0.5 consistent with drag; feint lands 6.00; whiffs; Q-002 answered A-020)
- **Milestone:** M2 (Tier 1)
- **Depends on:** T-016
- **Spec:** (GDD 3.6)
  - In the air only. Hold LMB charges 0→1 over `Spike.ChargeTime`; release = spike request `{ kind="Spike", aim=camera LookVector, charge, clientTime }`.
    LMB on the ground alone does nothing (GDD §2).
  - Hitbox: sphere `Spike.HitboxRadius` centred at the raised hitting hand: HRP + up·`Spike.HandUp` (`TUNE 3`) + facing·`Spike.HandForward` (`TUNE 1`).
    Released outside the hitbox → whiff (TouchRejected `out_of_range`, client plays a swing with no ball contact). Server requires the
    player airborne (Humanoid state Jumping/Freefall at rewound time — keep a grounded flag in the T-015 history).
  - Velocity = aim (full 3D, normalised) × `lerp(MinSpeed, MaxSpeed, charge)` × power (A-009). Trajectory uses `BallFeel.Spike`
    gravity scale + drag. Aiming into the net is allowed (net physics handles it).
  - **Feint:** pressing RMB while LMB is charging converts the request to `kind="Feint"`: speed `Feint.Speed`; land on the opponent side
    at `min(Feint.MaxLandingDistanceFromNet, …)` from the net along the camera yaw; choose the flight so the ball clears
    `NetTopY + Feint.NetClearance` at the net plane (blocker clearance comes with the Block/wipe tasks). Solve with `solveLaunch` and the smallest
    flight time that clears; fall back to a 1.0 s flight if none.
  - Placeholder poses: arm cocked while charging, swing on release.
  - Client prediction per T-017.
- **Required tests (pure):** charge 1, aim (1,−0.3,0) normalised, contact (−3, 14.7, 0), power 1 → v0 magnitude 140 along aim;
  feint from (−3, 14.7, 0) aim yaw +X → crosses x = 0 at y ≥ 10.5 and lands at x ∈ (0, 6].
- **Acceptance:** [ ] tests [ ] playtest with practice mode **Spike** (key 8): jump, charge, spike — log ball speed and landing; one
  feint; one whiff (late release). Screen captures of a spike mid-flight.

---

### T-020 — Cosmetic dead-ball bounce & roll (client only)
- **Status:** ACCEPTED (reviewed @ 7c8f3ff — fixed-substep sim, bounce peaks 6.3→2.4→1.3→0.9, no remote traffic)
- **Milestone:** M1 (Tier 1 — ball feel)
- **Depends on:** T-016
- **Spec:** The rally is decided at first floor contact (server unchanged). After that, each client animates a lively dead ball
  locally — **no network traffic**, not deterministic, purely visual:
  - Start from the trajectory's velocity at `landTime` (with drag). Each floor contact: `vy = −vy × Ball.BounceRestitution` (`TUNE 0.55`),
    horizontal × `Ball.BounceFriction` (`TUNE 0.82`). When the rebound `vy < Ball.BounceStopSpeed` (`TUNE 2`), switch to rolling:
    horizontal speed decreases by `Ball.RollDeceleration` (`TUNE 12` studs/s²) until 0. Integrate per frame (it's cosmetic).
  - Dead ball crossing the net plane below the net top → `vx = −vx × NetDamping`. Stays on the floor area (OutFloor bounds); stop at the edge.
  - Spin the ball visually around the axis perpendicular to its motion while rolling (angular speed = speed / radius).
  - A new `BallTrajectory` (next touch / practice launch) instantly cancels the dead-ball animation. The landing marker is hidden as today.
- **Acceptance:** [ ] screen_capture sequence (≥4 frames) of a landing showing 2+ visible bounces then a roll [ ] no new remote traffic
  (count `BallTrajectory` events as in T-006) [ ] server landing logs unchanged

---


### T-023 — Block (+ wipe)
- **Status:** ACCEPTED (reviewed @ cba2db4 — 4 blocks IN side B at 0.6× / 30° down, 4 wipes into the blocker's backcourt, negatives correct)
- **Milestone:** M2 (Tier 1)
- **Depends on:** T-019, R-006 (entry-time pattern)
- **Spec:** (GDD 3.7, controls GDD §2: **RMB held in the air = block**)
  - **Block box** (oriented, yaw only, same pattern as the receive/set boxes — one shared `TouchMath.blockBox(rootCFrame, mult)` used by
    client, server and HitboxVisualizer, purple): centre = HRP + up·`Block.BoxUp` (`TUNE 3.2`, hands raised above the head) +
    facing·`Block.BoxForward` (`TUNE 0.6`); size `(Width 4.6, Height Block.Height 3, Depth 1.2)` (`TUNE`). Active only while RMB is held,
    airborne, and the HRP is within `Block.MaxNetDistance` of the net plane. Lit when active, dim otherwise.
  - **RMB vs Feint (GDD §2):** an RMB press **while a spike charge is in progress** is a feint, never a block. The block is active only
    if RMB went down while no spike charge was running (e.g. jump → hold RMB). An RMB press that turned a charge into a feint does not
    start a block when the charge is released; RMB must be released and pressed again. Reported root per A-020.
  - **Detection is client-side, like the other touches** (a blocker's screen is the truth for "the ball hit my hands"): while the block is
    active the client sweeps the drawn ball (prev → current frame) against the block box; on contact it automatically sends
    `TouchRequest { kind="Block", aim=facing, charge=1, clientTime=entryTime }`. Server validates as the others (rewind, sweep ±HitSweepTime,
    airborne, within net distance, block-held flag from ActionState — add `blocking: boolean`), cost `Stamina.BlockCost`.
  - **Normal block:** out direction = normalise(facingHorizontal·cos(a) − up·sin(a)), `a = Block.DownAngle` (`TUNE 30°`); if facing points
    back into the blocker's own court (X sign wrong), mirror the incoming horizontal velocity instead. Speed = |v_in at contact| ×
    `ReflectSpeedMultiplier` (0.6) × power. Trajectory with `BallFeel.Block`.
  - **Wipe:** if the contact point (ball centre at entry) is within the **top `Spike.WipeBandHeight`** (1 stud) of the block box and the
    incoming ball was a Spike → the ball deflects off the hands and carries on: horizontal = incoming horizontal × `Block.WipeCarry`
    (`TUNE 0.8`), vy = +|v_in| × `Block.WipeLift` (`TUNE 0.25`). (Lands in the blocker's backcourt / out — point to the attacker once rules
    exist.) Log `[NET] Wipe off <blocker>`.
  - Block does **not** count as a team touch (Rules come later) but does count for Zone points.
  - Feint clearance now uses blockers: in `buildFeint`, if any opponent's block box is active, clear its top by `Feint.BlockerClearance`.
  - Placeholder pose: both arms straight up.
- **Required tests (pure):** blocker on side A facing +X, incoming v = (−100, −30, 0) at contact, power 1 → v_out ≈ (54.2, −31.3, 0)
  (speed 62.6). Same contact in the top band of an incoming Spike → wipe v_out ≈ (−80, 26.1, 0). Facing −X (wrong way) → mirrored
  incoming horizontal. Block box inactive beyond 4 studs from the net.
- **Acceptance:** [ ] tests [ ] playtest with practice mode **Block** (key 9): jump at the net, hold RMB → `[NET] Block by …` and the ball
  goes back to side B; one wipe (aim the practice spike at the top of the hands via a debug launch) → `[NET] Wipe off …`;
  capture of the purple block box at the net.

---

### T-024 — Dive (Q)
- **Status:** ACCEPTED (reviewed @ 661075e — lunge 13.85/14.05 studs, dive pop apex 22.00 lands (−10, 0.75, 0) in 1.498 s ≈ spec 1.53 for its contact, blocked < 15 stamina)
- **Milestone:** M2 (Tier 1 — last core move)
- **Depends on:** T-021, R-006 (entry-time pattern)
- **Spec:** (GDD 3.8 incl. the 2026-11-22 design note)
  - **Input:** Q on the ground (or within 0.1 s of landing). Direction = current move direction, else facing. Blocked (nothing happens) if
    the client's last known stamina < `Stamina.DiveCost`; server spends it (`Spend`, refuses if short — then it tells the client via PlayerState).
    ActionState gains `diveAt: number?` (server time of the dive start, sent once).
  - **Movement (client-owned character):** lunge `Dive.Distance` (14) over `Dive.Duration` (0.35 s) with an ease-out speed profile
    (pure `DiveMath.lungeOffset(t)` → distance along dir; offset(0)=0, offset(Duration)=Distance, monotonic), drive it with a
    LinearVelocity/AlignPosition on the HRP; character low to the floor (placeholder: HipHeight reduced + body pitched forward).
    Then `Dive.Recovery` (0.8 s) on the floor: no movement, no jump, no touches except the dive itself. Server keeps a `diving` window
    for validation (HRP history from T-015 already covers position).
  - **Dive hitbox** (orange, shared `TouchMath.diveBox(rootCFrame, mult)`): oriented box hugging the floor along the dive direction —
    centre = HRP + facing·`Dive.BoxForward` (`TUNE 1.5`) + up·`Dive.BoxUp` (`TUNE −1.5`), size `(Width 3.5, Height 2, Length 5)` (`TUNE`).
    Active during the lunge and the first `Dive.HitWindowAfter` (`TUNE 0.2 s`) of recovery. **Auto-receive:** client sweeps the drawn ball
    against it (entry-time pattern), sends `TouchRequest { kind="Dive", aim=dir, charge=1, clientTime=entryTime }`; server validates
    (rewind, sweep, in dive window, box with HitTolerance, `Wide Guard`-style multipliers later). Cost already paid at dive start.
  - **Dive pop (GDD 3.8 note): high toward mid-court to buy recovery time.** Target = own side mid-court point
    `(sideSign·Dive.PopTargetX, 0.75, contact.Z·0.5)` with `Dive.PopTargetX` `TUNE 10`; apex at absolute Y = `Dive.PopApexY` (`TUNE 22`).
    Vertical speed from `BallSim.apexLaunchSpeed(PopApexY − contact.y, g_dive, k_dive)`, flight time = its descending time to 0.75,
    horizontal via `solveLaunch` to the target in that time. `BallFeel.Dive`. Power scales nothing here (a dive is a save).
  - Placeholder pose: arms extended forward along the floor.
- **Required tests (pure):** lungeOffset monotonic, endpoints 0 and 14; dive pop from contact (−20, 1.2, 6) on side A → apex y = 22 (1e-3),
  lands at (−10, 0.75, 3) (1e-3), flight time between 1.4 and 1.9 s (report it).
- **Acceptance:** [ ] tests [ ] playtest with practice mode **Receive** (key 6): stand 8 studs from the landing marker, dive toward it →
  `[NET] Dive by …`, ball pops to ≈22 high toward mid-court; a dive with < 15 stamina does nothing; capture of the orange box mid-dive.

---

### T-025 — HUD: stamina, charge and Zone bars
- **Status:** ACCEPTED (reviewed @ 2e44701 — bars, ghost fix, charge priority, red threshold verified)
- **Milestone:** M2 (Tier 1 — ROADMAP M2 exit: "HUD charge/stamina bars")
- **Depends on:** T-019 (spike charge exists)
- **Spec:** (GDD 3.2, 3.11; our own plain look — no SPIKED UI art)
  - `HUDController` builds one `ScreenGui` "NetHUD" in PlayerGui (`ResetOnSpawn = false`, `IgnoreGuiInset = false`), created once.
    Layout numbers (sizes, offsets, colours, smoothing) go in a new `Config.HUD` table (`TUNE`).
  - **Stamina bar** (bottom centre, `Config.HUD.StaminaSize` e.g. 320×14 px, 24 px above the bottom): fill = stamina / `Stamina.Max` from the
    last `Net.PlayerState`. Displayed value eases toward the target: `shown += (target − shown)·(1 − e^(−HUD.Smoothing·dt))`
    (`TUNE Smoothing 12`/s). Colour: normal green-ish; **red when stamina < `Stamina.SpikeCost`** (can't afford a full-power spike —
    power drops to `ExhaustedPowerMultiplier`); a thin white "ghost" segment shows the amount just spent for `HUD.GhostTime` (`TUNE 0.4 s`).
    Numeric label `"73"` (rounded) at the right end.
  - **Charge bar** (just above stamina, narrower): visible only while a charge is running; fill = 0..1 of whichever is active, label
    = `Jump` / `Receive` / `Spike` / `Feint`. Sources: `CharacterController:GetJumpCharge(): number?` (the capped `currentCharge()` while
    the jump key is held, else nil) and `ActionController:GetCharge(): (string?, number)` (receive or spike/feint charge; `"Feint"`
    once RMB converted it). Priority if two report at once: Spike/Feint > Receive > Jump. Hidden 0.15 s after the charge ends
    (`HUD.ChargeLinger`) so a tap is still visible.
  - **Zone bar** (left of stamina, small): fill = zonePoints / `Zone.MaxPoints`. While `zoneActive`, it shows the remaining time
    instead: the client notes the local clock when `zoneActive` flips true and drains the bar over `Zone.Duration`; snaps to the server
    value when it flips false.
  - Pure module `src/shared/HUDMath.luau` (tested): `fill(value, max) -> 0..1` (clamped, max ≤ 0 → 0); `ease(shown, target, dt, rate)`;
    `pickCharge(jump: number?, actionKind: string?, actionCharge: number) -> (label: string?, fraction: number)` with the priority above;
    `staminaColourState(stamina) -> "normal" | "low"`; `zoneFill(points, active, activeElapsed) -> 0..1`.
  - No new remotes; no per-frame Instance creation (update `Size`/`Text`/`BackgroundColor3` only when changed).
- **Required tests (pure):** fill(73, 100) = 0.73, fill(150, 100) = 1, fill(5, 0) = 0; ease(0, 1, 1/60, 12) = 1 − e^(−0.2) ≈ 0.18127;
  pickCharge(0.5, "Spike", 0.25) → ("Spike", 0.25); pickCharge(0.5, nil, 0) → ("Jump", 0.5); pickCharge(nil, "Feint", 0.8) → ("Feint", 0.8);
  pickCharge(nil, nil, 0) → (nil, 0); staminaColourState(9.9) = "low", (10) = "normal"; zoneFill(40, false, 0) = 0.4,
  zoneFill(100, true, 5) = 0.75 (Duration 20), zoneFill(100, true, 25) = 0.
- **Acceptance:** [ ] tests [ ] captures: idle (full stamina), sprinting (bar dropping, ghost visible), holding jump (charge "Jump"
  filling), mid-air spike charge then RMB (label flips to "Feint") [ ] stamina turns red below 10 [ ] no errors; no new remote traffic.

---

### T-026 — HUD: stamina, charge, Zone bars
- **Status:** CANCELLED (duplicate of T-025, written by a concurrent Architect run — see Q-004; extras moved to T-027)
- **Milestone:** M2 (Tier 1 — last core item)
- **Depends on:** T-019
- **Spec:** `HUDController` (client), one ScreenGui, simple placeholder styling (flat colours, no images), scaled for 1080p and 720p:
  - **Stamina bar** (bottom-centre): fill = stamina/Max from PlayerState; colour shifts green → yellow → red below 30%; flashes red
    when a touch was weakened by exhaustion (power < 1); shows "RECHARGING" while V is held.
  - **Charge meter** (just above the character's screen position, or under the crosshair): visible only while charging a receive, jump
    or spike; fill = current charge; turns white/bright at full charge (a full receive matters — GDD 3.4); hides on release.
  - **Zone meter** (bottom-left): points/100; glows and shows "T — ZONE READY" when activatable; while active shows remaining seconds.
  - **Practice mode label** (exists) moves top-centre.
  - All driven by existing state (PlayerState payloads, ActionController charge values via a small read API) — no new remotes.
- **Acceptance:** [ ] screen_capture with all three bars visible mid-charge [ ] stamina bar drops while sprinting and recovers
  [ ] charge meter reaches full and brightens [ ] no per-frame Instance creation

---

### T-027 — HUD extras (small, on top of T-025)
- **Status:** ACCEPTED (reviewed @ 9fde5e0 — 4 of 5 extras verified live; weak-touch flash covered by tests + human check in HUMAN.md)
- **Milestone:** M2 (Tier 1)
- **Depends on:** T-025
- **Spec:** client-only, existing state, no new remotes. Keep T-025's stamina colour rule.
  - Stamina bar flashes red (0.3 s) when a touch was weakened by exhaustion (local prediction power < 1, or reconcile shows it).
  - "RECHARGING" label on the stamina bar while V is held.
  - Charge bar brightens (white outline / brighter fill) at full charge — a full receive matters (GDD 3.4).
  - Zone bar shows "T — ZONE READY" when activatable; countdown seconds while active.
  - Practice mode label moves to top-centre.
- **Acceptance:** [ ] one capture per extra (or a logged property trace where a capture can't be timed)

---

### T-028 — Aim camera: mouse-locked over-the-shoulder camera + crosshair — **do next**
- **Status:** ACCEPTED (reviewed @ bdea506 — locked over-the-shoulder camera, crosshair, LeftShift no longer toggles shift lock; behind Config switches pending the human's answer on SPIKED's camera)
- **Milestone:** M2 / Tier 1 polish (camera for the core moves)
- **Depends on:** —
- **Why:** `CameraController` is still the T-002 placeholder, so we run Roblox's default camera. Three problems: (1) the default camera
  **rotates while RMB is held**, and RMB is bump stance / block / feint, so the view swings whenever you get ready to receive; (2) spikes,
  sets and pass distance all aim with the camera (GDD 2, 3.4–3.6) but there is no crosshair and no way to aim without holding RMB;
  (3) `StarterPlayer.EnableMouseLockOption` defaults to true, so **LeftShift (= Sprint) also toggles Roblox's shift lock**.
  **Confirmed by the human (2026-11-23): SPIKED uses shift lock, always on (no toggle)** — GDD 2. Keep the Config switches for testing.
- **Spec:**
  - `default.project.json`: `StarterPlayer` gets `"$properties": { "EnableMouseLockOption": false }`.
  - **New `Config.Camera`** (all `TUNE`): `Distance 12`, `MinZoom 6`, `MaxZoom 20`, `ZoomStep 2` (mouse wheel), `FocusHeight 2` (focus =
    root position + (0, FocusHeight, 0)), `ShoulderRight 1.5`, `MaxPitch 80` (deg), `YawDegreesPerPixel 0.36`, `PitchDegreesPerPixel 0.27`
    (Roblox's default camera rate, 0.002π / 0.0015π rad per pixel), `MinDistance 1`, `CollisionPadding 0.5`, `LockMouse true`,
    `FaceCamera true` (character yaw follows the camera, like shift lock).
  - **New pure `src/shared/CameraMath.luau`** (angles in degrees at the API, radians inside):
    - `applyDelta(yaw, pitch, dx, dy, yawRate, pitchRate, maxPitch) -> (yaw, pitch)`: `yaw − dx·yawRate`, `clamp(pitch − dy·pitchRate, ±maxPitch)`.
      (Mouse right → turn right → yaw decreases; mouse down → look down.)
    - `rotation(yaw, pitch): CFrame` = `CFrame.fromOrientation(rad(pitch), rad(yaw), 0)` (YXZ order: yaw about Y, then pitch about X).
    - `lookVector(yaw, pitch) = (−sin y·cos p, sin p, −cos y·cos p)`.
    - `desiredPosition(focus, yaw, pitch, distance, shoulderRight) = focus + rotation(yaw, pitch) * (shoulderRight, 0, distance)` (vector part).
    - `pullIn(focus, desired, hitDistance: number?, padding, minDistance) -> Vector3`: nil hit → `desired`; otherwise the point on the
      ray focus→desired at `max(minDistance, hitDistance − padding)` from focus.
    - `yawFromLook(look: Vector3) -> number` (deg) for initial yaw from the character facing: `deg(atan2(−look.X, −look.Z))`.
  - **CameraController** (client): on Start and on every CharacterAdded: `camera.CameraType = Scriptable`, yaw = `yawFromLook(root facing)`,
    pitch 0. `RunService:BindToRenderStep("NetCamera", Enum.RenderPriority.Camera.Value, step)`:
    - Mouse lock is **active** when `LockMouse` and not (`FreeMouse` held, a TextBox focused, or `GuiService.MenuIsOpen`). While active, set
      `UserInputService.MouseBehavior = LockCenter` and `MouseIconEnabled = false` **every frame** (the default camera/control scripts may
      reset them), read `UserInputService:GetMouseDelta()` and feed it to `applyDelta`. While not active: `MouseBehavior = Default`,
      icon on, angles unchanged. Wheel (`InputChanged`, `MouseWheel`, `Position.Z`) zooms between MinZoom/MaxZoom by ZoomStep.
    - Position = `desiredPosition(...)`, then `pullIn` using `Workspace:Raycast(focus, desired − focus, params)` (Exclude: all player
      characters, the ball, the landing marker, hitbox visuals). `camera.CFrame = CFrame.new(pos) * rotation(yaw, pitch)`.
    - Read API: `CameraController:GetYaw(): number`, `:GetLook(): Vector3`.
    - Sensitivity check (playtest): log the raw `GetMouseDelta` for one MCP mouse move with Roblox's Camera Sensitivity at 1 and at 2.
      If the delta doubles, the user setting is already applied (expected); if not, multiply by
      `UserSettings():GetService("UserGameSettings").MouseSensitivity`. Report which.
  - **New action `FreeMouse`** (`Actions`, default `LeftAlt`, hold): unlocks the cursor (for Studio clicks / menus).
  - **Character facing** stays owned by `CharacterController` (it already owns AutoRotate for the dive): when `FaceCamera` and not diving,
    `AutoRotate = false` and each frame (its own RenderStep at `Enum.RenderPriority.Camera.Value + 1`, after NetCamera) set `root.CFrame = CFrame.lookAt(pos, pos + flat(CameraController:GetLook()))` (skip if the flat look is ~0).
    The dive end restores `AutoRotate = not Config.Camera.FaceCamera` instead of `true`. With `FaceCamera false` nothing changes from today.
  - **Crosshair:** ScreenGui `NetCrosshair` (`IgnoreGuiInset = true` so its centre is the viewport centre = the camera's LookVector ray,
    `ResetOnSpawn false`), one 6×6 px white Frame, AnchorPoint (0.5, 0.5), Position (0.5, 0.5), 1 px dark `UIStroke`. Visible while mouse
    lock is active. Layout numbers in `Config.Camera` (Crosshair size / colours).
  - No change to what touches send: `aim` is still `Workspace.CurrentCamera.CFrame.LookVector`, which is now this camera.
  - Debug bridge (Studio only, like `InputInject`): `NetDebugClient.CameraLook` BindableEvent `(yaw, pitch)` sets the angles, because MCP can't
    produce `GetMouseDelta` reliably.
- **Required tests (`tests/CameraMath.spec.luau`):**
  - `desiredPosition((0,5,0), 0, 0, 12, 1.5) = (1.5, 5, 12)`; `lookVector(0, 0) = (0, 0, −1)`.
  - `desiredPosition((0,5,0), 90, 0, 12, 1.5) = (12, 5, −1.5)`; `lookVector(90, 0) = (−1, 0, 0)`.
  - `desiredPosition((0,5,0), 0, 30, 12, 0) = (0, −1, 10.3923)` (looking up puts the camera below the focus).
  - `lookVector(30, −20) = (−0.4698, −0.3420, −0.8138)` (eps 1e-4) and equals `rotation(30, −20).LookVector`.
  - `applyDelta(0, 0, 100, 50, 0.2, 0.2, 80) = (−20, −10)`; `applyDelta(0, 75, 0, −100, 0.2, 0.2, 80) = (0, 80)` (clamped).
  - `pullIn((0,5,0), (0,5,12), nil, 0.5, 1) = (0,5,12)`; hit 8 → `(0,5,7.5)`; hit 0.6 → `(0,5,1)`.
  - `yawFromLook((−1,0,0)) = 90`, `yawFromLook((0,0,−1)) = 0`; round trip `lookVector(yawFromLook(v), 0) ≈ v` for v = (0.6, 0, 0.8).
- **Playtest (MCP):**
  1. Spawn; log camera CFrame and root. `CameraLook(90, 0)` → camera position = focus + (12, 0, −1.5) within 0.05, root LookVector ≈ (−1, 0, 0)
     within 0.02 one frame later.
  2. Hold RMB (InputInject BumpStance) and move the mouse (MCP) → camera angles unchanged except by mouse delta; stance works.
  3. Press LeftShift for 1 s → sprint drains stamina, **shift lock does not toggle** (`Players.LocalPlayer.DevEnableMouseLock == false`).
  4. Place a temporary wall 5 studs behind the character (Server execute_luau, delete afterwards) → camera distance to focus ≤ 4.5.
  5. Practice Spike (key 8) with `CameraLook(yaw toward the net, −20)`: the spike's `v0` pitch (from BallTrajectory) ≈ −20° (± drag/aim tolerance,
     report the number). Receive with pitch 0 vs −60 → pass distances ≈ long vs short (report both).
  6. Hold LeftAlt → cursor visible, MouseBehavior Default; release → locked again. Captures: normal view with crosshair; wall pull-in.
  7. Dive (Q) still pitches the character and recovers; facing follows the camera again after recovery.
- **Acceptance:** [ ] tests [ ] playtest 1–7 numbers/captures [ ] no RMB camera swing [ ] Shift no longer toggles shift lock
  [ ] `FaceCamera false` / `LockMouse false` restore today's behaviour (quick check, report)

---

### T-029 — Touch readout (feel-test aid, practice/debug only)
- **Status:** ACCEPTED (reviewed @ e99dd21 — readout lines for accepted / whiff (late by) / rejected / no answer)
- **Milestone:** M2 / Tier 1 (supports the human feel-test phase)
- **Depends on:** — (independent of T-028)
- **Why:** the human is about to compare our touches with SPIKED. Open feel questions (HUMAN.md: late receives, spike sphere size) need
  numbers on screen: was I early or late, and by how much? Which reason rejected my touch?
- **Spec:**
  - `Config.Debug.ShowTouchReadout = true` (shown only while it is true **and** `Config.Practice.Enabled`), `Config.Debug.ReadoutLines = 5`,
    `Config.Debug.ReadoutLateWindow = 0.5` (s).
  - **New pure `src/shared/TouchReadout.luau`** (string formatting only):
    - `timingText(timing: number?)`: nil → `"in box"` (released while the ball was inside); `t ≥ 0` → `"early %d ms"` with
      `math.round(t·1000)` (ball entered after the release, inside the buffer).
    - `formatAccepted(r: { kind, charge, power, timing: number?, speed, distance })` →
      `string.format("%s  c%.2f  p%.2f  %s  v%.1f  d%.1f", kind, charge, power, timingText(timing), speed, distance)`.
    - `formatWhiff(kind, late: number?)`: `late` = seconds since the ball last **left** the hitbox before the release (only if within
      `ReadoutLateWindow`) → `"%s  WHIFF  late %d ms"`; nil → `"%s  WHIFF  no ball"`.
    - `formatRejected(kind, reason)` → `"%s  REJECTED  %s"`; `formatNoAnswer(kind)` → `"%s  (no server answer)"`.
  - **Client (ActionController + a small `TouchReadoutController` that owns the UI):**
    - ActionController records, per fired request: kind, charge, local prediction power (1 if none), and timing = `entryTime − releaseTime`
      when the ball entered the hitbox during the buffer after the release, or nil when it was already inside at the release.
      For whiffs it records the last time the ball's swept centre was inside that hitbox (the existing per-frame inside checks) and
      emits a whiff line. Expose this as a Signal (`ActionController.TouchReport`), no UI code in ActionController.
    - Accepted: the `BallTrajectory` whose `toucher` is the local UserId and `requestTime` matches → speed = `|v0|`, distance = horizontal
      distance from `p0` to `BallSim.plan(traj).landPos`. Rejected: `TouchRejected` with matching `clientTime` → reason. Neither within
      `Ball.PredictionTimeout` → no-answer line.
    - UI: ScreenGui `NetTouchReadout`, top-right, monospace (`Enum.Font.Code`), newest line on top, last `ReadoutLines` lines; accepted
      white, whiff yellow, rejected red. Lines are TextLabels created once and reused (no per-touch Instance creation).
  - No server changes, no new remotes.
- **Required tests (`tests/TouchReadout.spec.luau`):**
  - `formatAccepted({ kind = "Receive", charge = 1, power = 1, timing = 0.08, speed = 41.234, distance = 24.56 })`
    = `"Receive  c1.00  p1.00  early 80 ms  v41.2  d24.6"`.
  - `formatAccepted({ kind = "Spike", charge = 0.5, power = 0.6, timing = nil, speed = 99.7, distance = 16.28 })`
    = `"Spike  c0.50  p0.60  in box  v99.7  d16.3"`.
  - `formatWhiff("Receive", 0.04) = "Receive  WHIFF  late 40 ms"`; `formatWhiff("Spike", nil) = "Spike  WHIFF  no ball"`.
  - `formatRejected("Set", "out_of_range") = "Set  REJECTED  out_of_range"`; `timingText(0) = "early 0 ms"`.
- **Playtest (MCP):** practice Receive (key 6): (a) release ~0.1 s before the ball reaches the slab → an "early ~100 ms" line; (b) release
  while inside → "in box"; (c) release ~0.1 s after it passed → "WHIFF late ~100 ms" (report the measured value); (d) a forced rejection
  (e.g. Set while far away via InputInject) → red REJECTED line. One capture with ≥ 3 lines.
- **Acceptance:** [ ] tests [ ] playtest (a)–(d) [ ] off when `ShowTouchReadout = false` [ ] no new remotes, no per-frame Instance creation

---

### T-030 — Ball ground shadow (depth cue)
- **Status:** ACCEPTED (reviewed @ 754b0a8 — `BallSim.shadow` tests match the spec values, one part made in Init, no per-frame Instances; the two captures are pending Studio → X-002 / human eye-check in HUMAN.md)
- **Milestone:** M2 / Tier 1 polish (ball readability)
- **Depends on:** —
- **Why:** the landing marker shows *where* the ball comes down, not *how high* it is right now; judging spike/receive timing needs a
  height cue. A shadow directly under the ball is our own simple version (plain dark disc, no SPIKED art).
- **Spec:**
  - `Config.Ball.ShowShadow = true`, `ShadowScaleLow 1.2`, `ShadowScaleHigh 0.6`, `ShadowTransparencyLow 0.35`,
    `ShadowTransparencyHigh 0.8`, `ShadowFadeHeight 30` (all `TUNE`).
  - **Pure** `BallSim.shadow(height: number): (diameter, transparency)` with `a = clamp(height / ShadowFadeHeight, 0, 1)`:
    `diameter = Ball.Diameter · lerp(ScaleLow, ScaleHigh, a)`, `transparency = lerp(TransparencyLow, TransparencyHigh, a)`;
    `height` = ball centre Y − `BallSim.floorContactY()`.
  - BallRenderer: one more flat cylinder part (`BallShadow`, black, Anchored, CanCollide/CanTouch/CanQuery false, CastShadow false),
    created with the marker, positioned each render at `(ball.X, Court floor + 0.03, ball.Z)` (just under the marker's height so they don't
    z-fight) while a ball exists; hidden (Transparency 1) when there is no ball. No per-frame Instance creation.
- **Required tests (BallSim.spec):** `shadow(0) = (1.8, 0.35)`; `shadow(15) = (1.35, 0.575)`; `shadow(60) = (0.9, 0.8)`; `shadow(−1) = (1.8, 0.35)`
  (eps 1e-6; Diameter 1.5).
- **Playtest:** practice Set (key 7): capture with the ball near its apex (shadow small, faint) and near the floor (shadow large, dark),
  marker and shadow both visible and not flickering.
- **Acceptance:** [ ] tests [ ] two captures [ ] no errors

---

### T-032 — Receive arc 33 % higher (human feel note)
- **Status:** ACCEPTED (reviewed @ 3ab9567 — ArcHeight 16, apex 19 / launch vy 51.689 / flight 1.345 s tests match the hand-checked table; in-Studio playtest pending Rojo → X-002)
- **Milestone:** M2 / feel tuning
- **Depends on:** —
- **Why:** human, 2026-11-24: "make the ball go 33 percent higher when doing receives — my max power receive should be going higher."
  Today every receive peaks `Receive.ArcHeight = 12` studs above the contact (charge only changes accuracy, power only distance).
- **Spec:**
  - `Config.Receive.ArcHeight` **12 → 16** (comment: `-- GDD 3.4 / T-032 human feel note: +33 % (was 12)`). Nothing else changes:
    landing distance (8–26 × power) is unchanged, so the ball goes higher and hangs longer but lands in the same spot.
  - If T-031's TuneList is already written, its ArcHeight range follows the new default automatically (`× 0.25 … × 3`).
- **Expected numbers** (Receive feel: g = 80 × 0.95 = 76, drag k = 0.22; contact y 3, floor contact y 0.75), hand-checked:

  | | ArcHeight 12 (old) | ArcHeight 16 (new) |
  |---|---|---|
  | launch vy (`BallSim.apexLaunchSpeed(h, 76, 0.22)`) | 44.486 | **51.689** |
  | apex y | 15.0 | **19.0** |
  | time to apex | 0.551 s | **0.634 s** |
  | flight time to y 0.75 | 1.177 s | **1.345 s** |
- **Required tests:**
  - Update the existing `TouchMath.spec` receive cases: apex y 15 → **19** (no-drag and drag cases; fix the "ArcHeight 12" messages);
    landing points unchanged (26 / 0.75 etc.).
  - Add: `BallSim.apexLaunchSpeed(16, 76, 0.22)` ≈ 51.689 (eps 0.01); drag receive from contact y 3, level camera: landing time − t0 ≈ 1.345 s
    (eps 0.01), landing still (26, 0.75, 0) (eps 1e-3).
  - Grep `tests/` and `src/` for anything else assuming 12 (e.g. practice machine heights, hitbox visual ranges) and report it.
- **Playtest (MCP):** practice Receive (key 6), level camera, full charge, 3 receives: report the touch readout line (`v…  d…`) and the
  measured apex y of the received ball (≈ contact y + 16) and its landing distance (≈ 26). Console clean.
- **Acceptance:** [ ] Config 16 [ ] tests updated + new [ ] playtest apex ≈ contact + 16, distance unchanged

---

### T-033 — Receive distance scales with charge + 0.5 s receive buffer (human feel notes)
- **Status:** ACCEPTED (reviewed @ de40beb — charge threaded through buildReceive on server + prediction, factor and all 5 table rows tested with drag; BufferTime 0.5; in-Studio playtest (a)–(e) pending Rojo → X-002)
- **Milestone:** M2 / feel tuning
- **Depends on:** T-032 (same Config block / tests; do them in order)
- **Why:** human, 2026-11-24: (1) "the distance the ball moves should scale with the power of the receive" — today charge only changes
  accuracy (`buildReceive` passes charge 1 to `receiveVelocity`, `_charge` unused). (2) "make the receive hitbox last for a half second,
  it's too short right now" — this is the post-release window `Receive.BufferTime` (0.2 s). It also answers HUMAN.md feel call (b).
- **Spec:**
  - **Config:** `Receive.BufferTime` **0.2 → 0.5** (`-- GDD 3.4 / T-033 human: hitbox stays live 0.5 s after release (was 0.2)`).
    New `Receive.DistanceAtZeroCharge = 0.4` (`-- GDD 3.4 / T-033 TUNE, fraction of the pass distance at charge 0 (1 at full charge)`).
  - **TouchMath:** new pure `TouchMath.receiveChargeFactor(charge: number): number` =
    `lerp(DistanceAtZeroCharge, 1, math.clamp(charge, 0, 1))`. `receiveVelocity` uses its `charge` argument (rename `_charge` → `charge`):
    `distance = receiveDistance(pitch) × receiveChargeFactor(charge) × (power or 1)`. Height is **not** charge-scaled (apex stays
    `ArcHeight` = 16 after T-032).
  - **`TouchMath.buildReceive` gains a `charge: number` parameter** (after `aim`) and passes it on. Update both callers:
    TouchService (the server's clamped `request.charge`) and ActionController's prediction (the armed / released charge it already
    sends in the payload), so the prediction and the server build the same path. Update the header comments that say "charge only
    changes the error".
  - Charge is the client-reported value clamped to 0..1 — same trust level as the spike's charge today; no new remote, no new field.
  - If T-031's TuneList already exists, add `Receive.DistanceAtZeroCharge` (0–1, step 0.05); `BufferTime`'s range follows its new default.
  - Check the T-029 readout's `ReadoutLateWindow` (0.5) and anything else sized around a 0.2 s buffer; report what you found.
- **Expected numbers** (contact (0, 3, 0), facing +X, error 0, level camera unless noted; landing y 0.75):

  | charge | power | pitch | factor | lands at x |
  |---|---|---|---|---|
  | 1 | 1 | 0 | 1.0 | **26.0** (unchanged) |
  | 0.5 | 1 | 0 | 0.7 | **18.2** |
  | 0 | 1 | 0 | 0.4 | **10.4** |
  | 0.5 | 0.6 | 0 | 0.7 | **10.92** |
  | 0 | 1 | 90 | 0.4 | **3.2** |
- **Required tests (TouchMath.spec):** `receiveChargeFactor(1) = 1`, `(0) = 0.4`, `(0.5) = 0.7`, `(-1) = 0.4`, `(2) = 1` (eps 1e-9);
  every row of the table above via `buildReceive` **with Receive drag** (landing eps 1e-3, apex still contact + 16 eps 1e-3);
  existing full-charge receive tests unchanged.
- **Playtest (MCP):** practice Receive (key 6), level camera: (a) full charge → `d` ≈ 26 in the touch readout; (b) ~half charge
  (release after ~0.17 s) → `d` ≈ 18 (report charge + d); (c) tap (charge ≈ 0) → `d` ≈ 10; (d) release LMB **~0.4 s before** the ball
  reaches the slab → received ("early ~400 ms" line); (e) release ~0.6 s before → whiff. Client prediction lands where the server's ball
  lands (no visible snap). Console clean.
- **Acceptance:** [ ] Config [ ] charge threaded server + client [ ] tests [ ] playtest (a)–(e) numbers

---

### T-031 — Live tuning menu (human request: adjust power / speed / arc while playing)
- **Status:** ACCEPTED (reviewed @ f05ee8b — allowlist + pure Tune, server-authoritative with type checks / clamp / 20 req/s, listed values read through Tune.get, playtest: MaxSpeed 140→100 gives v140→v100, malformed requests ignored, 50/frame → 20 applied, Export/Reset all work. The spec's "lower Set GravityScale → higher apex" expectation was wrong (Coder note 1, checked: with a fixed target and TravelTime T the apex rise is a²/2g + aT/2 + gT²/8, a = Δy/T, which grows with g whenever gT/2 > a — so lower g = flatter set; raise Set.TravelTime for a floatier set). Minor R-011)
- **Milestone:** M2 / Tier 1 (feel tuning — human request 2026-11-23)
- **Depends on:** T-028 (mouse lock must release while the menu is open)
- **Why:** the human wants to fine-tune power, velocity and arc of every touch from inside the game while playing, instead of a
  HUMAN.md note → Architect task → Coder edit → resync round trip per number. Config stays the single source of defaults
  (GDD 0); the menu sets **runtime overrides** that last until the server stops, and exports the changed values so they can be
  written back into Config.
- **Spec:**
  - **New shared `src/shared/TuneList.luau`** — the allowlist. Each entry `{ path: string, min: number, max: number, step: number,
    group: string, label: string }`; `path` is the Config path (`"Spike.MaxSpeed"`). Starting list (add others only if trivial):
    - **Arc (BallFeel)** — `BallFeel.<Kind>.GravityScale` (0.3–3, step 0.05) and `.Drag` (0–2, step 0.01) for Serve, Receive, Set,
      Spike, Feint, Block, Dive.
    - **Receive** — LongDistance, ShortDistance, ArcHeight, ChargeTime, MaxAngularErrorDegrees, BufferTime.
    - **Set** — TravelTime, LongDistance, ShortDistance, TargetAboveNet, BufferTime.
    - **Spike** — MinSpeed, MaxSpeed, ChargeTime, HitboxRadius, BufferTime.
    - **Feint** — Speed, MaxLandingDistanceFromNet.  **Block** — ReflectSpeedMultiplier, DownAngle.
    - **Dive** — Distance, PopApexY, PopTargetX.  **Jump** — MinHeight, MaxHeight, ChargeTime.  **Movement** — WalkSpeed, SprintSpeed.
    - Ranges, unless listed above: `[default × 0.25, default × 3]`, step = a round number near default / 20 (e.g. MaxSpeed 140 → 5).
      Every path must exist in Config and be a number (TuneList.spec checks this). Keep `Tune.get(a) ≤ Tune.get(b)` pairs sane:
      MinSpeed ≤ MaxSpeed, ShortDistance ≤ LongDistance, MinHeight ≤ MaxHeight — setting one past the other clamps it to the other.
  - **New shared `src/shared/Tune.luau`** (pure, stateful, no Instances): `get(path): number` (override or Config default),
    `set(path, value): (boolean, number?)` (rejects unknown paths and non-finite / non-number values; clamps to the entry range and
    the pair rules; returns the stored value), `reset(path)`, `resetAll()`, `snapshot(): {[string]: number}` (overrides only),
    `applySnapshot(t)` (resetAll, then `set` each entry — same validation), `exportLines(): {string}` sorted by path, each
    `string.format("%s = %s -- was %s", path, fmt(v), fmt(default))` with `fmt = %.4g`, and a `Changed` Signal.
    `canEdit(isStudio, allowFlag, userId, creatorId): boolean` = `isStudio or (allowFlag and userId == creatorId)`.
  - **Readers:** every listed value is read **at use time** through `Tune.get(...)` (server touch builders, TouchMath / BallSim feel,
    client prediction, hitbox visuals, CharacterController). No require-time caching of listed values. Values applied to Instances
    (WalkSpeed, jump power) are re-applied on `Tune.Changed`. Unlisted Config values keep reading Config directly.
  - **Networking:** two new remotes in `Net.Names`: `TuneRequest` (client → server: `{ path, value }` or `{ reset = path | "all" }`)
    and `TuneState` (server → all: the full snapshot). Server: drop the request unless `Tune.canEdit(RunService:IsStudio(),
    Config.Debug.AllowLiveTuning, player.UserId, game.CreatorId)`; type-check every field; max 20 requests/s per player (drop the
    rest); apply with `Tune.set`; broadcast the snapshot; send it to each player on join. Clients only `applySnapshot` what the
    server sends (never set locally), so client prediction and the server always use the same numbers.
  - `Config.Debug.AllowLiveTuning = false` (Studio always allowed; true would also allow the place creator in a live server).
  - **UI (`TuneMenuController`, client):** new action `TuneMenu` (default **P**) toggles a panel on the right (ScreenGui `NetTune`,
    built once). Collapsible group headers in the order above; each row: label, current value TextBox (Enter applies), −/+ buttons
    (one step), reset button; changed values highlighted with their default shown. Footer: **Reset all**, **Export** (shows
    `exportLines()` in a selectable multi-line TextBox and prints them to the Output). While open: mouse lock released (same path as
    FreeMouse) and touch / jump / dive actions ignored; movement still works. P or Esc closes.
  - GDD 0 gets a one-line note (Architect does it): live overrides exist for testing; Config is still the source of defaults.
- **Required tests:**
  - `Tune.spec`: `get("Spike.MaxSpeed") = 140` with no overrides; `set("Spike.MaxSpeed", 120)` → `(true, 120)`, get = 120;
    `set("Spike.MaxSpeed", 1000)` → stored = the entry max; `set("Spike.MinSpeed", 130)` with MaxSpeed 120 → MinSpeed 120;
    `set` with NaN, `math.huge`, `"5"`, nil, an unknown path `"Spike.Nope"` and an unlisted path `"Stamina.Max"` → false, unchanged;
    `reset` / `resetAll` restore defaults; `snapshot` → `applySnapshot` round trip; after `set("Spike.MaxSpeed", 120)` and
    `set("BallFeel.Spike.Drag", 0.5)`: `exportLines() = { "BallFeel.Spike.Drag = 0.5 -- was 0.65", "Spike.MaxSpeed = 120 -- was 140" }`;
    `canEdit(true, false, 1, 2) = true`, `canEdit(false, false, 1, 1) = false`, `canEdit(false, true, 1, 1) = true`,
    `canEdit(false, true, 1, 2) = false`. Each test starts with `resetAll()`.
  - `TuneList.spec`: every path exists in Config as a number, default inside [min, max], step > 0, no duplicate paths.
  - One builder test: with `Spike.MaxSpeed` overridden to 100, the charge-1 spike launch speed (before drag) is 100.
- **Playtest (MCP):** open with P (capture: panel, cursor free); `Spike.MaxSpeed` 140 → 100 → practice spike at full charge shows
  a lower `v` in the touch readout (report both numbers); `BallFeel.Set.GravityScale` 0.82 → 0.6 → practice set apex higher
  (report both apexes); Reset all → defaults back; Export prints the changed lines; malformed `TuneRequest`s (wrong types, NaN,
  unknown path, 50 in one frame) change nothing / are rate-limited; console clean.
- **Acceptance:** [ ] tests [ ] playtest numbers + captures [ ] overrides replicate to the client (client `Tune.get` matches server)
  [ ] no listed value cached at require time (grep report) [ ] menu off-limits outside Studio unless `AllowLiveTuning`

---

### T-035 — Launcher: never cut Studio off from Rojo; one Coder loop only; find the OneDrive place
- **Status:** ACCEPTED (reviewed @ db39764 — /api/rojo probe on 127.0.0.1 keeps a live Rojo, PID lock refuses a 2nd loop (start.ps1 + coder-loop), OneDrive place found, coder-prompt rule; run-twice output reported)
- **Milestone:** tooling (human pain point, 2026-11-24)
- **Depends on:** —
- **Why:** on the new PC Studio lost its Rojo connection and the Coder skipped every playtest for T-032..T-034. Most likely cause:
  `tools/start.ps1` **always kills and restarts** any running `rojo` — so running the launcher a second time (it was run twice around
  18:35 local, which also started a **second Coder loop**) drops Studio's connection, and the plugin never reconnects by itself
  (Studio showed `WebSocket error: 400 … connection was forcibly closed by the remote host`). Also the human's place is in
  `OneDrive\Documents`, but the launcher only looks in `%USERPROFILE%\Documents`.
- **Spec (`tools/start.ps1`, `tools/coder-loop.ps1`; `.sh` equivalents where they apply):**
  - **Reuse a healthy Rojo.** Before starting Rojo, probe `http://localhost:34872/api/rojo` (`Invoke-RestMethod -TimeoutSec 2`). If it
    answers, print `Rojo already running - keeping it (Studio stays connected).` and don't touch it. Only if it does **not** answer: stop
    any leftover `rojo` processes (stale), then start a new one as today. (Check the endpoint against Rojo 7.7.1's source/docs; if
    `/api/rojo` isn't it, use whatever 7.7.1's plugin calls first and say which.)
  - **One Coder loop.** `coder-loop.ps1` takes a lock at start: write `coord/coder/loop.lock` (gitignored) with its PID; if the file exists
    and that PID is a live `powershell`/`pwsh` process, print `Another Coder loop is already running (PID n) - not starting a second one.`
    and exit 0. Remove the lock on normal exit (`try/finally`). The launcher skips steps 3–5 in that case but still reports Rojo status.
  - **Place file:** look in `[Environment]::GetFolderPath('MyDocuments')` first (that is `OneDrive\Documents` when OneDrive backs up
    Documents), then `%USERPROFILE%\Documents`; open the first `ProjectNET.rbxl` found; the "not found" message lists both paths.
  - **Window titles:** the Coder window title stays `Project NET - Coder loop (leave open)` (set it again inside the loop each iteration —
    `claude` renames it today).
  - **Coder rule (add to `tools/coder-prompt.md`):** never stop a `rojo serve` you didn't start in the same iteration. If you start one to
    test, stop only that PID.
  - Update `docs/SETUP.md`? No — Architect-owned; tell me what to change in the status report and I'll do it.
- **Tests:** none (PowerShell). **Check (manual, report output):** run `start.ps1` twice in a row → second run prints the "keeping it" and
  "already running" lines, the first Rojo PID is unchanged, and (if Studio MCP is up) Studio is still connected (`execute_luau`
  `require(ReplicatedStorage.Shared.Config).Receive.ArcHeight == 16` before and after).
- **Acceptance:** [ ] healthy Rojo reused [ ] second loop refused [ ] OneDrive place found [ ] coder-prompt rule [ ] check output reported

---

### T-036 — Jump float: a little hang time at the top (human feel note)
- **Status:** ACCEPTED (Studio @ fb613b4: air times in spec; apex +0.35 → R-012, CLOSED @ 1bcf038: apex 6.96, air 0.617) (reviewed @ 6cc8415 — JumpMath matches the hand numbers incl. numerical integration; VectorForce only while our jump is airborne and |vy| < window; disarmed on land/dive/death/respawn). Studio playtest pending → X-003
- **Milestone:** M2 / feel tuning
- **Depends on:** —
- **Why:** human, 2026-11-24 7:45 PM PST: "add a little bit of float when you jump". Today the jump is plain Roblox gravity
  (workspace.Gravity 196.2): a full jump reaches its 7-stud apex in 0.267 s and is back down in 0.534 s.
- **Design:** near the apex (while `|vertical speed| < Jump.FloatSpeedWindow`) part of gravity is cancelled, so the character hangs a
  moment. **Apex heights stay exactly Jump.MinHeight / MaxHeight** (spike reach and block heights are tuned around them): the
  launch height is lowered by the extra rise the float adds.
- **Spec:**
  - **Config.Jump:** `FloatSpeedWindow = 12` (`-- T-036 TUNE, studs/s: float while |vy| is below this`), `FloatGravityCut = 0.5`
    (`-- T-036 TUNE, fraction of gravity cancelled in the float window; 0 = no float`). Add both to TuneList (Jump group:
    window 0–30 step 1, cut 0–0.9 step 0.05).
  - **New pure `src/shared/JumpMath.luau`** (g = gravity, w = window, c = cut, all ≥ 0, c < 1):
    - `floatExtraHeight(g, w, c)` = `w² / (2g) · c / (1 − c)` (extra rise the float adds when the launch speed exceeds w).
    - `launchHeight(target, g, w, c)`: if `target · (1 − c) ≤ w²/(2g) · ... ` — precisely: let `hw = w²/(2g)` (rise from speed w at full
      gravity). If `target > hw / (1 − c)` → `target − floatExtraHeight(g, w, c)`; else (the whole jump is inside the window) →
      `target · (1 − c)`. c = 0 or w = 0 → `target`.
    - `airTime(target, g, w, c)`: up time = `(v0 − w)/g + w/(g(1 − c))` with `v0 = √(2g · launchHeight)` when v0 > w, else
      `v0/(g(1 − c))`; air time = 2 × up time (flat ground).
  - **CharacterController:** on `releaseJump`, `JumpHeight = JumpMath.launchHeight(lerp(Min, Max, charge), workspace.Gravity,
    Tune.get("Jump.FloatSpeedWindow"), Tune.get("Jump.FloatGravityCut"))` (values read at use time). One `VectorForce` on the
    HumanoidRootPart (own Attachment, `RelativeTo = World`, `ApplyAtCenterOfMass = true`), created once per character. Each
    `RunService.PreSimulation` step: enabled only while **airborne from our charged jump** (from releaseJump until Landed / Running /
    a dive / death) **and** `|root.AssemblyLinearVelocity.Y| < window`; force = `(0, root.AssemblyMass · workspace.Gravity · cut, 0)`
    (AssemblyMass covers the whole character). Never on for falls you didn't jump into, or during a dive.
  - Server untouched (character physics are client-owned; the server's airborne checks use the reported root and only get longer
    airtime). Check `Net.AirborneHeightMargin` / spike & block airborne checks still pass at the float apex and report.
- **Expected numbers** (g 196.2, w 12, c 0.5; hand-checked):

  | | launch h | v0 | apex | time to apex | air time |
  |---|---|---|---|---|---|
  | full jump, old | 7 | 52.41 | 7 | 0.267 s | 0.534 s |
  | full jump, **new** | **6.633** | **51.018** | **7** | **0.321 s** | **0.642 s** |
  | tap jump, old | 3 | 34.31 | 3 | 0.175 s | 0.350 s |
  | tap jump, **new** | **2.633** | **32.143** | **3** | **0.225 s** | **0.450 s** |

  `floatExtraHeight(196.2, 12, 0.5)` = 0.36697.
- **Required tests (`tests/JumpMath.spec.luau`):** `floatExtraHeight(196.2, 12, 0.5)` ≈ 0.36697 (1e-4); `launchHeight(7, …)` ≈ 6.6330,
  `launchHeight(3, …)` ≈ 2.6330; `airTime(7, …)` ≈ 0.6424, `airTime(3, …)` ≈ 0.4500 (1e-3); c = 0 → `launchHeight(7) = 7`, `airTime(7)`
  ≈ 0.5342; whole-jump-in-window case `launchHeight(0.2, 196.2, 12, 0.5)` = 0.1; a numerical check: integrate vy with g·(1 − c) inside
  the window (dt 1e-4) from `v0 = √(2g·launchHeight(7))` → apex 7 ± 0.01.
- **Playtest (MCP):** full jump and tap jump in practice: sample the root Y each frame (client) → apex − standing root Y ≈ 7 / 3
  (± 0.2) and air time ≈ 0.64 / 0.45 s (± 0.05). One practice spike at a full jump still hits (touch readout line). Console clean.
- **Acceptance:** [ ] apex heights unchanged [ ] air time numbers [ ] float only on our jumps (not falls / dives) [ ] TuneList entries [ ] tests

---

### T-037 — Receive hitbox twice as big (human feel note)
- **Status:** ACCEPTED on tests (reviewed @ 220a7db — 9.2 × 1.6 × 6, Zone 10.58 × 1.84 × 6.9, AABB 4.386 / 5.996, side pass 4.0 hits / 5.5 misses, BoxSize live via Tune.get). Studio capture pending → X-003 item 5
- **Milestone:** M2 / feel tuning
- **Depends on:** — (independent of T-036; do either first)
- **Why:** human, 2026-11-24 ~7:50 PM PST: "double the size of the receive hitbox". Read as **every dimension × 2** (the slab keeps its
  shape, centre and 30° tilt; it gets twice as wide, thick and long).
- **Spec:**
  - `Config.Receive.BoxSize`: Width **4.6 → 9.2**, Thickness **0.8 → 1.6**, Length **3 → 6** (comments: `-- T-037 human: ×2 (was …)`).
    BoxForward / BoxUp / tilt unchanged. The Zone multiplier still applies on top.
  - Add `Receive.BoxSize.Width` / `.Thickness` / `.Length` to TuneList (Receive group; range default × 0.25 … × 3, steps 0.2 / 0.1 / 0.2) and
    make `TouchMath.receiveBox` read them through `Tune.get` at use time (the visualizer already goes through receiveBox), so the human can
    resize it live with P.
  - Update the spec header comments that say "barely larger than the character".
- **Expected geometry** (mult 1, tilt −30°): local size (9.2, 1.6, 6); Zone 1.15 → (10.58, 1.84, 6.9). World vertical extent
  `6·sin30° + 1.6·cos30°` = **4.386** studs (was 2.193); world depth along the facing `6·cos30° + 1.6·sin30°` = **5.996** (was 2.998).
- **Required tests:** update every `receiveBox` size assertion in TouchMath.spec to the new numbers (keep the geometry checks — centre,
  axes, tilt — unchanged); add: AABB of the tilt −30° box at mult 1 has Y extent 4.386 ± 1e-3 and depth 5.996 ± 1e-3; a ball path that
  passes 4.0 studs to the side of the root at chest height now hits (|x| < 4.6 + ball radius), one at 5.5 studs still misses.
  Tune test: with `Receive.BoxSize.Width` overridden to 4.6, `receiveBox` width = 4.6.
- **Playtest (MCP):** `screen_capture` of the drawn receive box around the character (it should look about twice the old size); practice
  Receive (key 6) ×3 received. Console clean.
- **Acceptance:** [ ] Config ×2 [ ] TuneList + Tune.get in receiveBox [ ] tests [ ] capture + 3 receives

---

### T-038 — Every gameplay timing in the P menu; float set by time (human request)
- **Status:** ACCEPTED on tests (reviewed @ 1d1c442 — windowFromTime 12.01725, air 0.6425/0.4501; 21 new TuneList paths read via Tune.get (DiveMath/Zone/Stamina.tunedConfig on the server too); exclusions + standing rule in the TuneList header. My ≈0.80 s at Float time 0.4 was wrong: apex is held, so launch drops → 0.6954 s, re-derived). Studio playtest → X-003 item 6
- **Milestone:** M2 / feel tuning
- **Depends on:** T-031, T-036
- **Why:** human, 2026-11-24 ~8:10 PM PST: "add the float timing to the menu — anything that involves timing should be in there". The float
  is in the menu today only as a *speed* window (`Jump.FloatSpeedWindow`, studs/s), which doesn't read as a time; and many timings
  (poses, dive phases, stamina regen, practice balls, HUD) aren't listed at all.
- **Spec:**
  - **Float by time.** Replace `Jump.FloatSpeedWindow` with **`Jump.FloatTime = 0.245`** (`-- T-038 TUNE, s: how long the float lasts at the
    top of a jump (window = FloatTime · g · (1 − cut) / 2)`). New pure `JumpMath.windowFromTime(T, g, c)` = `T · g · (1 − clamp(c)) / 2`;
    CharacterController computes the window from it at release and in `stepFloat` (read at use time). Keep `FloatGravityCut`.
    TuneList labels: **"Float time (s)"** (0–0.6, step 0.01) and **"Float strength"** (cut, 0–0.9, step 0.05).
    Check (g 196.2, c 0.5): `windowFromTime(0.245, …)` = 12.01725; full / tap air time ≈ 0.6425 / 0.4501 s, apex still 7 / 3.
  - **Add to TuneList** (each read through `Tune.get` at use time — no require-time caching; server-side readers too, Tune replicates):
    - **Receive / Set / Spike:** `PoseDuration` (step 0.05; ActionController's `showPose` calls).
    - **Dive:** `Duration`, `Recovery`, `LandBuffer`, `HitWindowAfter` (step 0.05 / 0.05 / 0.01 / 0.01) — DiveMath, CharacterController,
      TouchService and PlayerStateService all read the tuned values (pass them in or have DiveMath call `Tune.get`).
    - **Stamina** (new group): `RegenDelay` (0.05), `RegenPerSecond` (1), `RechargePerSecond` (1), `SprintCostPerSecond` (1). The Stamina
      module keeps taking a config table; PlayerStateService builds it from `Tune.get` each tick. (`Stamina.Max` stays unlisted — the
      Tune.spec "unlisted path" case relies on it.)
    - **Practice balls** (new group): `Practice.Interval` (0.25), `StartDelay` (0.1), `ReceiveFlightTime` (0.05), `SetFlightTime` (0.05).
    - **Zone** (new group): `Zone.Duration` (1).
    - **HUD** (new group): `HUD.GhostTime` (0.05), `HUD.ChargeLinger` (0.01), `HUD.WeakFlashTime` (0.05).
    - Ranges: the default rule (`× 0.25 … × 3`) unless noted; the pair rules still apply where they exist.
  - **Deliberately NOT listed** (say so in a TuneList comment): `Net.*` (lag-compensation / anti-cheat limits — MaxRewind, LandingGrace,
    HitSweepTime), `Ball.ReconcileTime` / `PredictionTimeout` (netcode), `Feint.MaxFlightTime` / `FallbackFlightTime` (solver limits),
    `Dive.VaultWindow`, `Serve.*`, `Match.*`, `Techniques.*` (not built yet), `Debug.*`.
  - **Standing rule from now on** (put it in the TuneList header comment): every new gameplay timing (seconds, or per-second rate) a task
    adds goes into TuneList in the same task.
- **Required tests:** JumpMath: `windowFromTime(0.245, 196.2, 0.5)` ≈ 12.01725 (1e-5), air times 0.6425 / 0.4501 (1e-3) via the time path;
  TuneList.spec: every new path present, `Jump.FloatSpeedWindow` gone; reader tests: (a) `Dive.Duration` overridden to 0.5 →
  `DiveMath.inHitWindow(diveAt, diveAt + 0.6, …)` true (0.5 + 0.2), false at 0.75; (b) `Stamina.RegenDelay` overridden to 2 → no regen
  1.5 s after a spend, regen at 2.5 s (through the table PlayerStateService builds, or a small helper you test).
- **Playtest (MCP):** open P → capture the Jump group (Float time / Float strength) and the new groups; set Float time 0.245 → 0.4 → one full
  jump's air time grows (report both, expect ≈ 0.64 → ≈ 0.80 s; compute the exact expected value with JumpMath and report it);
  Reset all. Console clean.
- **Acceptance:** [ ] float set by time [ ] all listed timings in the menu, read at use time [ ] exclusions commented [ ] tests [ ] playtest

---

### T-047 — Jump float 2× longer (human feel note)
- **Status:** ACCEPTED on tests (reviewed @ a6d8c20 — FloatTime 0.49, TuneList max 1.0, JumpMath window 24.0345 / launch 5.5279 / air 0.7198 tests
  match the hand numbers; Studio air 0.682–0.685 in spec, apex 6.68–6.77 low → Q-006 answered A-029, fix tracked as **R-015**)
- **Milestone:** M2 / feel tuning
- **Depends on:** —
- **Why:** human, 2026-11-25 ~12:58 PM PST: "make the float 2 times longer".
- **Spec:** `Config.Jump.FloatTime` **0.245 → 0.49** (`-- T-047 human: float 2x longer (was 0.245)`). Cut stays 0.5; apex heights stay 3 / 7
  (launch lowered automatically by JumpMath). TuneList range 0–0.6 already covers it (raise the max to 1.0 so the human can go further).
- **Expected (g 196.2, cut 0.5), hand-checked:** window **24.0345**; extra rise **1.4721**; full jump launch **5.5279**, v0 **46.574**, air
  **0.7198 s** (was 0.6425); tap jump launch **1.5279**, v0 **24.486**, air **0.4946 s** (was 0.4501). Note the tap jump is just above the
  "whole jump inside the window" threshold (hw/(1−c) = 2.944 < 3) — both branches must stay continuous (existing continuity test).
- **Tests:** update JumpMath expectations that use the Config default; add the four numbers above (1e-3); numerical integration still lands
  apex 7 / 3 ± 0.01.
- **Playtest (MCP):** two full jumps: apex 7 ± 0.2, air ≈ 0.72 ± 0.05; one tap: apex ≈ 3, air ≈ 0.49. A practice spike at a full jump still
  connects (if drivable). Console clean.
- **Acceptance:** [ ] Config 0.49 [ ] TuneList max 1.0 [ ] tests [ ] playtest numbers

---

### T-039 — Camera: zoom out freely + shift lock toggle (Left Ctrl) with an unlocked mode
- **Status:** ACCEPTED (reviewed @ af4d9d5 — zoom tests incl. min-step edge cases, 30 notches → 400.00; Ctrl toggle, unlocked AutoRotate + RMB LockCurrentPosition; GetAim = cursor ray 0.0000° (GetMouseLocation verified as viewport coords); RMB-drag yaw needs a human hand check)
- **Milestone:** M2 / Tier 1 polish (camera)
- **Depends on:** —
- **Why:** human: "allow me to zoom out as much as I want" and "shift shouldn't be locked but an option — I should be able to un-shift-lock
  if I choose"; "Left Ctrl should toggle the shift lock". Human picked **Roblox-style right-drag** to turn the camera while unlocked
  (accepted that RMB also enters bump stance / block while turning).
- **Spec:**
  - **Zoom:** `Camera.MaxZoom` 20 → **400**; replace the fixed `ZoomStep` with `Camera.ZoomFactor = 1.15` — each wheel notch multiplies
    (out) / divides (in) the distance by it, clamped to [MinZoom 6, MaxZoom 400], at least 1 stud per notch. Pure
    `CameraMath.zoom(distance, notches): number`. Obstacle pull-in unchanged.
  - **New action `ShiftLock`** (Actions.List + DefaultBindings `{ Enum.KeyCode.LeftControl }`), press = toggle. Ignored while a TextBox has
    focus or a menu is open. Label "Shift lock" for the settings menu (T-041).
  - **New client module `src/client/ClientSettings.luau`** (in-memory for now; T-041 adds saving + UI): `get(key)`, `set(key, value)`,
    `Changed` Signal, defaults from new `Config.Settings.Defaults` (start with `ShiftLock = true`). CameraController / CharacterController /
    ActionController read `ClientSettings.get("ShiftLock")` at use time.
  - **Shift lock ON** = today's behaviour (LockCenter, crosshair, character faces the camera, LeftAlt FreeMouse).
  - **Shift lock OFF:** `MouseBehavior.Default`, cursor visible, crosshair hidden; **while RMB is held** the camera turns like Roblox's default:
    `MouseBehavior.LockCurrentPosition` + `GetMouseDelta()` at the same yaw/pitch rates. RMB still reaches InputController as BumpStance
    (human accepted). Character does **not** face the camera: `Humanoid.AutoRotate = true` (faces the move direction).
  - **Aim while unlocked:** touches aim through the cursor, not the screen centre — new `CameraController:GetAim(): Vector3` =
    `Camera:ViewportPointToRay(UIS:GetMouseLocation().X, .Y).Direction.Unit` when unlocked, camera LookVector when locked.
    ActionController uses `GetAim()` everywhere it now uses `camera.CFrame.LookVector` (receive / set / spike / feint / block payload + prediction).
    (Check on create.roblox.com that GetMouseLocation is in viewport coordinates — no GUI-inset correction — and say so.)
  - Toggle feedback: a small centred toast "Shift lock on" / "Shift lock off" for 1.2 s (our own plain style; reuse it later in T-041).
- **Required tests:** `CameraMath.zoom(12, 1)` = 13.8; `(12, -1)` ≈ 10.4348; `(390, 1)` = 400; `(6.5, -1)` = 6; `(6, 3)` ≈ 9.1253 (eps 1e-4);
  ClientSettings get/set/Changed/defaults; Actions has ShiftLock bound to LeftControl.
- **Playtest (MCP):** zoom out to the max (report distance 400 and a capture showing the whole court); Ctrl → unlocked: cursor visible, no
  crosshair, character turns with WASD (report yaw follows move direction), RMB-drag turns the camera (debug bridge ok); a practice spike while
  unlocked aims at the cursor (report aim vs the cursor ray); Ctrl again → locked as before. Console clean.
- **Acceptance:** [ ] zoom 6–400 multiplicative [ ] Ctrl toggles; default on [ ] unlocked = free cursor + RMB-drag + AutoRotate [ ] aim via cursor
  when unlocked [ ] tests [ ] playtest

---

### T-040 — Court 1.5× bigger (90 × 45), distances scaled to match
- **Status:** ACCEPTED (reviewed @ b86bec9 — Config ×1.5 as specced; re-derived 39/27.3/15.6/16.38/4.8, set 27/9/15; court 90×45 in/out at 44.9/45.1, 22.4/22.6; practice modes clean in Studio; SetMinNetDistance 2 → 3 deviation approved (machine set hit the net at 2))
- **Milestone:** M1/M2 tuning
- **Depends on:** —
- **Why:** human, 2026-11-25: "make the court size bigger" → picked **1.5×**. Net height and everything vertical stay; horizontal gameplay
  distances that were tuned to the old court scale by 1.5.
- **Spec (Config, each comment `-- T-040 human: court 1.5x (was …)`):**
  - `Court.Length` 60 → **90**, `Court.Width` 30 → **45**, `Court.OutMargin` 15 → **22.5**. NetHeight / antennas / line width unchanged.
  - `Receive.LongDistance` 26 → **39**, `Receive.ShortDistance` 8 → **12**; `Set.LongDistance` 18 → **27**, `Set.ShortDistance` 6 → **9**;
    `Feint.MaxLandingDistanceFromNet` 6 → **9**; `Dive.PopTargetX` 10 → **15**.
  - Practice: `MachineNetDistance` 24 → **36**, `MachineZRange` 10 → **15**, `ReceiveMinNetDistance` 6 → **9**, `SpikeSetterNetDistance` 8 → **12**,
    `BlockMinNetDistance` 8 → **12**. Others unchanged (flight times stay; balls just travel faster — tunable in P).
  - **Not** scaled (body mechanics): movement speeds, jump heights, Dive.Distance, hitbox sizes, spike speeds, Block.MaxNetDistance.
  - Grep `src/` for any other hard-coded court-relative number (spawn points, camera, practice positions, OutFloor size, arena walls) and
    derive it from `Court` / Config instead; report what you found. Everything that builds the court reads Config (CourtService, Court.luau).
- **Required tests:** update every spec value that depends on these (e.g. receive level-camera full charge now lands at **x 39**; charge 0.5 → 39·0.7 =
  **27.3**; charge 0 → **15.6**; set long → **27**); Court half length **45**, half width **22.5**; in/out checks at the new lines
  (x 44.9 in / 45.1 out, z 22.4 in / 22.6 out, ball radius rules as before).
- **Playtest (MCP):** capture of the full court from the zoomed-out camera; practice receive full charge lands ≈ 39 (readout `d`); practice set /
  spike / block modes still launch sensible balls (report one line each). Console clean.
- **Acceptance:** [ ] Config scaled [ ] no stray hard-coded court numbers [ ] tests [ ] playtest

---

### T-041 — Settings menu (stylish) + keybind remapping + saved settings
- **Status:** ACCEPTED (reviewed @ 499d5ed — sanitize pcall-encodes, 4 KB cap, allowlist incl. no WASD/Slash, merge-not-replace (good catch), 4 req/s + 1 write/6 s, StandardRead/Write budgets, BindToClose; live rebind/swap verified with real keys; DataStore round trip pending a published place. R-014 minor: save during the initial load)
- **Milestone:** M6 (pulled forward by the human)
- **Depends on:** T-039 (ClientSettings, ShiftLock action)
- **Why:** human: "make the keybinds and a fashionable UI for players to change graphic settings along with keybinds". This task = the menu
  shell, the Controls tab and saving; T-042 fills Camera + Graphics tabs.
- **Spec:**
  - **Open / close:** action `Menu` (M) toggles; also a small round gear button top-right (below the Roblox top bar inset); a close (×) button.
    While open: `InputController:SetMenuOpen(true)` (cursor free, touches/jump/dive ignored). Esc belongs to Roblox (can't capture) — fine.
  - **Look (our own style, no SPIKED art; all numbers/colours in `Config.UI.Settings`):** centred panel ~680 × 460 at 1080p, scaled with a UIScale =
    clamp(viewportHeight / 1080, 0.7, 1.3); dark glass background RGB(16,18,24) transparency 0.08, UICorner 14, UIStroke 1 px white at
    transparency 0.88; accent RGB(62,224,197); text RGB(235,238,245), secondary RGB(150,156,170); fonts Gotham (body) / GothamBold (headings).
    Left sidebar tabs **Controls / Camera / Graphics** (selected tab: accent bar + brighter text). Open/close: TweenService 0.18 s Quad Out,
    fade + UIScale 0.96 → 1. Rows brighten on hover (tween). Controls: pill toggles (40 × 22, knob slides), sliders (track + accent fill + knob,
    click or drag, value label), keycap-style keybind buttons. Built once, no per-frame Instance creation.
  - **Controls tab:** one row per player action with a friendly label: Sprint, Jump, Bump / Block, Hit, Set forward, Set back, Dive, Recharge,
    Zone, Technique 1, Technique 2, Settings menu, Free mouse, Shift lock. Move shows a disabled row "Move — W A S D (fixed for now)" (Roblox's
    PlayerModule drives movement). Dev bindings (TuneMenu, Practice 6–0) are not listed. Click a keycap → "Press a key…" (pulsing); the next
    key or mouse button (MB1/MB2/MB3) becomes the binding; Esc cancels; refuse Unknown / Escape / Windows keys. **Conflict:** if another action
    (listed or dev) uses that input, swap them and show a toast "Swapped with Dive". "Reset tab" restores defaults.
  - **InputController:** bindings come from ClientSettings (`Bindings` = { [action] = { inputName } }), applied at runtime (`SetBindings`),
    defaults = Actions.DefaultBindings.
  - **Saving (server):** new `SettingsService` (or fill the DataService placeholder): DataStore `PlayerSettings_v1`, key `u_<UserId>`. On join
    `GetAsync` in pcall (2 retries) → remote `SettingsState` to that client. Client edits → remote `SettingsSave(table)`, debounced 2 s on the client.
    Server validates with pure **`shared/SettingsSchema.luau`**: table only; JSON-encoded ≤ 4 KB; known keys only; bindings must be valid
    `Enum.KeyCode` / `Enum.UserInputType` names from an allowlist; numbers clamped to their ranges; booleans typed; unknown → dropped.
    Max 1 DataStore write per player per 6 s (keep the latest, write later); write on PlayerRemoving and in BindToClose (pcall, no yield storms).
    If DataStores are unavailable (unpublished place / Studio API access off): log once `[NET] Settings: DataStore unavailable - session only`
    and keep working in memory. (Coder: confirm GetAsync / SetAsync / UpdateAsync and the budget API on create.roblox.com.)
- **Required tests (`SettingsSchema.spec`):** defaults round-trip; unknown key dropped; bad binding name dropped; `"LeftControl"` accepted for
  ShiftLock; oversize payload rejected; numbers clamped; swap logic: binding Dive to F (used by SetForward) → SetForward gets Q.
- **Playtest (MCP):** open with M (capture of the Controls tab); rebind Jump to E → E jumps, Space no longer does; conflict swap toast; reset tab;
  malformed `SettingsSave` payloads (wrong types, 10 KB, unknown keys, bad enum names) change nothing; Studio without DataStores logs the
  session-only line once. Console clean otherwise.
- **Acceptance:** [ ] menu look as specced (capture) [ ] rebinding works live [ ] swap on conflict [ ] validation + rate limit [ ] tests [ ] playtest

---

### T-042 — Settings: Camera + Graphics tabs
- **Status:** ACCEPTED (reviewed @ 25d17c1 — all options live + saved, ranges/snap tested, sensitivity/invert math tested. SavedQualityLevel: leave the player's own Roblox setting alone even if writable — decision stands)
- **Milestone:** M6 (pulled forward)
- **Depends on:** T-041
- **Spec (every option is a ClientSettings key, saved by T-041's path, applied live):**
  - **Camera tab:** Shift lock (toggle, mirrors Ctrl), Mouse sensitivity (0.2–3, step 0.05, default 1; multiplies yaw/pitch rates), Invert Y
    (toggle), Field of view (50–110, default 70 → `Camera.FieldOfView`), Start zoom (6–60, default 12).
  - **Graphics tab:** Shadows (`Lighting.GlobalShadows`, client-local), Post effects (a subtle Bloom + ColorCorrection the client creates in Lighting;
    values in `Config.UI.Graphics`; off = disabled), Ball shadow, Landing marker, Hitbox visuals (default = `Config.Debug.ShowHitboxes`),
    Touch readout (practice), FPS counter (small top-left label, 2 updates/s). Note line at the bottom: "Roblox's own Graphics Quality is in the
    Roblox menu (Esc → Settings)". Don't try to set `UserGameSettings.SavedQualityLevel` (Coder: confirm on create.roblox.com that game scripts
    can't write it and say so in the report).
  - Readers (CameraController, BallRenderer, HitboxVisualizer, TouchReadoutController, HUD) read ClientSettings at use time; Config keeps the defaults.
- **Required tests:** schema ranges/defaults for every new key; sensitivity 2 → yaw delta doubles (CameraMath helper); invert Y flips pitch sign.
- **Playtest (MCP):** captures of both tabs; FOV 90 visibly wider; shadows off; FPS label visible; settings survive a Stop/Play when DataStores
  are on (or report session-only). Console clean.
- **Acceptance:** [ ] all options live [ ] saved [ ] tests [ ] captures

---

### T-043 — Contact feedback: thump sound + small air-puff on every touch
- **Status:** ACCEPTED (reviewed @ cb47de9 — pools only, no per-contact Instances (puff animated on RenderStepped), dedupe by toucher+requestTime tested, bounce curve 4→0/20→0.7 verified live, remote-player spike → one puff 1.04→3.89 gone at 0.198 s + one thump; sound = built-in action_jump_land.mp3 (only thump-like built-in) — human may supply a better ID; feedback values cosmetic, not in TuneList — fine)
- **Milestone:** M6 (pulled forward: human request)
- **Depends on:** — (adds its toggles to the Graphics tab if T-042 is in; otherwise ClientSettings keys only)
- **Why:** human: "add a thump sound effect for everything we have, as well as a slight indicator that isn't distracting showing that we've made
  contact with the ball, like a small white transparent puff of air that's minimalistic".
- **Spec:**
  - **When:** every accepted touch (Receive, Set, Spike, Feint, Block/Wipe, Dive) **for all players**, at the contact point `p0` of the
    `BallTrajectory` (toucher + kind). The hitter plays it immediately at the predicted contact; when the server's trajectory with its
    `requestTime` arrives it is not played a second time. Also: ball floor bounce (BallRenderer's dead-ball bounces) and net/tape hits.
  - **Puff (minimal):** a pooled sphere Part (pool of 6; Anchored, CanCollide/CanQuery/CanTouch false, CastShadow false, white, Material
    SmoothPlastic) at the contact: size 0.8 → 3.0 and Transparency 0.7 → 1 over 0.18 s (TweenService Quad Out), plus optionally 4–6 soft
    particles from the built-in `rbxasset://textures/particles/smoke_main.dds` (white, transparency 0.6 → 1, size 0.4 → 1.6, lifetime 0.25 s,
    speed 2–4, spread 180, `Emit(n)` once). Spike: size ×1.3. Floor bounces: no puff (sound only). All values in `Config.Feedback`.
  - **Thump:** one 3D Sound per contact from a small pool (Attachment at the contact point, RollOffMaxDistance 150). Asset: use a **built-in
    client sound** — check what `rbxasset://sounds/…` files exist (e.g. `action_jump_land.mp3`; list the folder in the Roblox install on the PC:
    `%LOCALAPPDATA%\Roblox\Versions\<ver>\content\sounds`) and pick the most thump-like; verify it loads (`IsLoaded`, no asset errors). If nothing
    fits, keep it configurable and add a HUMAN.md item asking for an uploaded/Creator-Store sound ID. Per kind: Receive vol 0.6 pitch 1.0, Set 0.5
    pitch 1.15, Spike 0.9 pitch 0.85, Feint 0.4 pitch 1.2, Block 0.8 pitch 0.9, Dive 0.6 pitch 1.0; floor bounce volume ∝ impact speed (cap 0.7),
    skip below 4 studs/s. All in `Config.Feedback`.
  - **Settings:** ClientSettings `ContactEffect` (on) and `SoundVolume` (0–1, default 0.8; multiplies all of these); shown in the Graphics tab if it exists.
  - No new remotes (everything rides on BallTrajectory / client bounce sim). No per-contact Instance creation (pools).
- **Required tests:** pure `FeedbackMath` (or similar): volume/pitch per kind, bounce volume curve (4 → 0, 20 → 0.7 cap), dedupe rule (predicted
  requestTime suppresses the server echo; another player's touch plays).
- **Playtest (MCP):** practice receive/set/spike: capture mid-puff (small, faint, gone in ~0.2 s); console shows no asset-load errors; report the
  chosen sound file; one remote-player touch (second client in Studio "2 players" test if possible) plays once. Console clean.
- **Acceptance:** [ ] puff on every touch, minimal [ ] thump per kind + bounces [ ] no double play for the hitter [ ] settings [ ] tests [ ] playtest

---

### T-044 — Body animations, part 1: framework + bump stance, receive, set, jump, landing (procedural, R15)
- **Status:** ACCEPTED (reviewed @ 4d18152 — PoseMath clamps/stagger/foot-plant/look-at tested, BodyAnimator on all characters in PreSimulation (AnimationConstraint + Motor6D), NetPose validated server-side, live JumpCharge/Stance replication verified, placeholders removed. Notes answered in A-028; remaining angle gaps → T-046)
- **Milestone:** M6 / Tier 1 polish ("animations for the core moves")
- **Depends on:** —
- **Why:** human: "add animations — do research on body movement for Roblox characters regarding the actions we perform". The current poses are
  single shoulder rotations. Uploading KeyframeSequence animations needs the human to publish assets, so build them **procedurally in code**
  (Motor6D.Transform), which also makes every pose tunable from Config.
- **How (framework):**
  - **Joints (`docs/ANIMATION_RESEARCH.md` §8–9):** PoseMath clamps every joint to the §8 range-of-motion table (knees and elbows bend one way
    only, no hyperextension) and one-shots use per-joint delays so motion runs proximal → distal (§9). Tests: a knee value of +10 clamps to 0,
    an elbow of −5 → 0, a shoulder pitch of 200 → 180; a staggered one-shot evaluates trunk before elbow.
  - Pure **`shared/PoseMath.luau`**: poses = tables of joint → { pitch, yaw, roll (degrees), offset Vector3? }, `lerpPose(a, b, t)`, easing
    (QuadOut / BackOut), `blend(base, pose, weight)`. R15 joint (Motor6D) names: Root (LowerTorso), Waist (UpperTorso), Neck, LeftShoulder,
    RightShoulder, LeftElbow, RightElbow, LeftWrist, RightWrist, LeftHip, RightHip, LeftKnee, RightKnee, LeftAnkle, RightAnkle.
  - Client **`BodyAnimator`**: every `RunService.PreSimulation` (fires after the Animator writes Transform — confirm on create.roblox.com, and that
    it's the documented place to override animation) set `motor.Transform = motor.Transform * poseCFrame` (blends over Roblox's walk/run) or
    replace for full-body poses. Animates **all** characters, not only the local one, so everyone sees the moves.
  - **Replication:** the local client knows its own state instantly. For others: the client sends `{ pose, charge }` with its existing state
    send (≤ 10 Hz, only on change); the server validates (pose ∈ allowlist, charge clamped 0..1) and sets character attributes
    `NetPose` / `NetPoseCharge`; other clients read them. One-shot contact swings come from `BallTrajectory` (toucher + kind) for everyone.
  - Replace ActionController's `showPose` placeholders with BodyAnimator calls. Poses and timings in `Config.Anim` (timings in TuneList — standing rule).
  - **Sign convention (derived for R15 identity joint frames — verify each joint with a capture):** shoulder +pitch = arm swings forward/up;
    hip +pitch = thigh forward; knee −pitch = knee bends (shin back); Waist −pitch = torso leans forward; Root offset −Y = body lowers.
- **Full-body sheets — `docs/ANIMATION_RESEARCH.md` §10 (every joint incl. feet, squat depth, arm backswing, foot turn, weight shift) and the
  §11 synergy layers (foot-plant rule, knees over toes, triple flexion, arm–leg coupling, head look-at, counter-balance, weight shift) are
  the spec.** Implement §11 as layers in PoseMath/BodyAnimator. Part 1 covers §10.1–10.4 (ready, pass, set, jump incl. approach variant + landing).
- **Poses — `docs/ANIMATION_RESEARCH.md` is authoritative** (real-life biomechanics, world-space targets + derived R15 values). Where it differs
  from the quick sketch below, the research doc wins. Build `PoseMetrics` (T-046) early so you can check yourself while authoring.
  - **Bump stance (RMB on ground):** Root down 0.6 & −12° pitch; Waist −20°; hips +35°; knees −55°; ankles +15°; shoulders +55° with yaw
    inward ~12° (hands meet), elbows 0° (straight platform). Blend in 0.12 s, out 0.15 s. While LMB charges: arms drop 10° × charge (wind-up).
  - **Receive contact:** from stance, shoulders +20° and knees −55° → −35° (legs push) over 0.12 s (QuadOut), hold 0.05, back to stance 0.2 s.
  - **Set (F/R):** shoulders +160°, elbows −70° (hands above the forehead, "window"), wrists back 20°; on contact elbows → −10° in 0.1 s
    (push up), knees −20° → −5°. **Back set:** Waist +15° (arch back), shoulders +170°.
  - **Jump charge (Space held):** knees −15° → −60° and hips +40° × charge, Waist −15°, shoulders −40° (arms swing back) × charge. **Takeoff:**
    shoulders swing to +150° in 0.15 s (arm swing), legs straight. **Landing:** knees −35° dip for 0.12 s, then back.
- **Required tests (PoseMath.spec):** lerp endpoints/midpoint; easing f(0)=0, f(1)=1; blend weight 0 → base, 1 → pose; every Config.Anim pose
  only names valid R15 joints.
- **Playtest (MCP):** a capture of each pose (stance, receive contact, set, back set, jump crouch, arm swing, landing) from a side camera; a 2-player
  Studio test showing the other player's stance replicates (attribute + visual). Console clean.
- **Acceptance:** [ ] framework + replication [ ] all part-1 poses (captures) [ ] placeholders removed [ ] tests

---

### T-045 — Body animations, part 2: spike, feint, block, dive (+ make sure the dive works end to end), recharge
- **Status:** ACCEPTED (reviewed @ f597df1 — dive works end to end in Studio: lunge 14.92 (spec 14), busy 1.157 s (1.15), LandBuffer, refused
  < 15 stamina, dived ball pops to apex 22.00 and lands x −15.00, no actions during recovery; spike/feint/block/dive/recharge/sprint poses in,
  every dive/block pose inside §8, 270 tests. Deviations answered in A-030; angle gaps (SpikeCocked/SpikeAction arm, Block 146, dive dip) → T-046)
- **Milestone:** M6 / Tier 1 polish
- **Depends on:** T-044
- **Why:** human: "make sure the dive works and all the other animations".
- **Full-body sheets §10.5–10.8 + §11 layers are the spec** (spike cocking/action/follow-through with per-joint delays, feint, block incl. ready
  at the net and tucked landing, dive lunge/flight/hands-land/slide/recovery with reach-arm side, recharge, sprint).
- **Poses — `docs/ANIMATION_RESEARCH.md` §3–6 is authoritative** (spike cocking/acceleration/follow-through, feint, block penetration,
  sprawl dive, jump counter-movement, recharge). The list below is the earlier sketch; the research doc wins where they differ.
  - **Spike charge (in air, LMB held):** "bow-and-arrow": hitting (right) shoulder +150° with yaw −25° (elbow back), right elbow −95° (hand behind the
    head), left arm up/forward +140° (aiming), Waist +15° arch and yaw +20° away from the hit, × charge. **Release:** right shoulder 150° → 30° and
    elbow → 0° in 0.12 s (whip), Waist pitch → −20° and yaw → −10° (snap), left arm pulls down to +20°; return 0.25 s.
  - **Feint:** like the release but slow and soft: right arm extends straight up (+165°, elbow 0°), wrist flick −30° at contact, no torso snap.
  - **Block (RMB in air):** both shoulders +170° and pitch slightly forward (+160° on contact = "penetrate over the net"), elbows 0°, small outward
    yaw 8° (wide hands), legs straight, Waist 0°. Wipe contact: brief +10° push.
  - **Dive (Q):** lunge — Root pitch −75° over 0.15 s (body almost horizontal), shoulders +170° (arms extended ahead, platform), legs straight back
    (hips −10°); during `Dive.Recovery` lie on the chest (Root −85°, offset down to floor), last 0.3 s push-up recovery back to standing.
  - **Recharge (V held):** hands on knees — Waist −30°, shoulders +35°, elbows −25°, knees −20°, small breathing bob (Waist ±3° at 0.5 Hz).
  - **Sprint:** Waist lean −8° blended over the run.
- **Dive end-to-end check (human asked):** in Studio, run: Q on the ground (lunge distance ≈ Dive.Distance 14, report measured), Q just before
  landing (LandBuffer), Q with < 15 stamina (refused + log), practice receive ball dived (DiveRecv pop apex ≈ 22, lands at mid-court x ≈ 15 after
  T-040), and that the character can't act during recovery and stands up after. Fix anything broken; list what you changed.
- **Required tests:** PoseMath additions; the dive timing helpers still pass with T-038's tuned values.
- **Playtest (MCP):** captures of spike charge, spike release, feint, block, dive lunge, dive on the floor, recharge; the dive checks above with numbers.
- **Acceptance:** [ ] all part-2 poses (captures) [ ] dive verified end to end (numbers) [ ] other players see them [ ] tests

---

### T-046 — Animation fit loop: measure every pose against the research and iterate until it fits (autonomous)
- **Status:** OPEN — only the 2-player replication check left (human, HUMAN.md). Pass 5 @ 3be1791 reviewed: split step peak +0.150 @ 0.043 /
  dip −0.100 @ 0.083 / back at 0.120 s (sheet 0.04 / 0.08 / 0.12); real key-input dive lunge 14.64, trunk 90° at +0.30 s, busy 1.15–1.17 s, no pop
  at the hand-off. Split step "on opponent hit" trigger waits for the rally work (T-011/T-048). New feel tasks T-051…T-054 come first.
- **Milestone:** M6 / Tier 1 polish
- **Depends on:** T-044, T-045
- **Why:** human, 2026-11-25 (leaving for a while): "do research on movement and body mechanics in real life and apply it to the animations…
  rework and make as many changes as possible until they fit, do it autonomously". Research + targets: **`docs/ANIMATION_RESEARCH.md`**.
- **Spec:**
  - **Pure `shared/PoseMetrics.luau`:** from part CFrames (UpperTorso, LowerTorso, UpperLeg, LowerLeg, UpperArm, LowerArm, Head for each side) compute
    the doc's world-space measures: trunk from vertical (+ forward, in the character's facing plane), thigh from vertical, knee included, upper arm
    from vertical (0 down … 180 up), upper-arm abduction, elbow included, trunk yaw vs the hips, head pitch. Unit-tested on hand-built CFrames.
  - **Studio harness (execute_luau, no repo changes needed):** for each pose/moment in the doc's tables, freeze the pose (debug bridge: force pose +
    time), read PoseMetrics on the local character, and print a table **measured vs target vs Δ**. Also one side-view capture per pose.
  - **Measure every joint, not just the headline angles:** for each §10 row report all listed joints (both sides, feet included: ankle pitch,
    toe-out = hip yaw, stance width = foot spacing in studs, Root drop) measured vs sheet, plus the §11 checks (grounded feet level ±5°, knees
    over toes: knee X within the foot's width, head facing the ball ±15°).
  - **Joint checks (§8–9):** also report any joint that hit its range-of-motion clamp, and for each one-shot the order in which the segments
    reach peak angular speed (must be trunk → upper arm → forearm → hand for spike/set; legs → arms for receive/jump/block).
  - **Iterate:** change `Config.Anim` values (and the PoseMath blending if needed) and re-measure until every row is within the doc's §7 tolerance
    (±8°, ±12° for brief in-air moments; one-shot timings ±0.03 s) and the capture shows no ugly intersections. **Make as many passes as it takes** —
    commit a working slice after each pass (`T-046: pass N — <poses> fit`) so progress survives a cut-off iteration. Keep a running table in
    STATUS.md (pose → worst Δ per pass).
  - Where a target can't be reached with the R15 rig (joint limits, intersections) or looks wrong at game distance, pick the closest good-looking
    value, note it in STATUS ("deviation: …, reason"), and continue — don't block.
  - Readability check at game distance: one capture per pose from the default gameplay camera (zoom 12) — the move must read clearly.
- **Required tests:** PoseMetrics on known CFrames (straight standing body → trunk 0, knee 180, upper arm 0; a 90° raised arm → 90; a 45° forward
  lean → 45; a bent knee built at 135° → 135).
- **Acceptance:** [ ] PoseMetrics + tests [ ] measured-vs-target table for every pose in the doc, all within tolerance or with a noted deviation
  [ ] captures (side + game camera) [ ] other players see the same poses

---

### T-034 — Keep live-tuned values: export on stop (feel-test aid)
- **Status:** ACCEPTED (reviewed @ 75b5d61 — Tune.exportReport header + `[NET] TUNE` lines tested; BindToClose prints without yielding; Export button prints the same report; live Stop print left to the human check in HUMAN.md)
- **Milestone:** M2 / feel tuning (Tier 1)
- **Depends on:** T-031
- **Why:** T-031 overrides last only until the server stops. In Studio, pressing Stop throws away a whole tuning session unless the
  human remembered to press Export first. The export must land somewhere the human (and the Coder through MCP `get_console_output`)
  can still read after Stop, in a form the Architect can turn straight into a Config tuning task.
- **Spec:**
  - **TuneService:** `game:BindToClose(fn)` — if `Tune.exportLines()` is non-empty, print one header line
    `[NET] Tune export (session end): N override(s) — paste under "Feel-test notes" in coord/HUMAN.md to keep them` and then **one
    print per line**, each prefixed `[NET] TUNE ` (e.g. `[NET] TUNE Spike.MaxSpeed = 120 -- was 140`), so they are easy to grep in
    the Output / console. Nothing printed when there are no overrides. The callback must not yield (no waits; BindToClose has a time
    limit and Studio Stop runs it).
  - **Export button** (TuneMenuController): also prefix each printed line with `[NET] TUNE ` (same format as above) so the two
    paths read the same; the TextBox keeps the plain `path = value -- was default` lines.
  - **Pure helper** `Tune.exportReport(): { string }` = header + prefixed lines (empty table when there are no overrides); both the
    server and the menu use it, so the format is tested once.
  - **Coder workflow (write it into the TuneService header comment):** when the human writes "apply tuning" in HUMAN.md with a
    pasted export block, the Architect turns it into a tuning task; the Coder never copies overrides into Config on its own.
- **Required tests (Tune.spec):** no overrides → `exportReport()` is `{}`; after `set("Spike.MaxSpeed", 120)` and
  `set("BallFeel.Spike.Drag", 0.5)` → 3 lines: the header with `2 override(s)`, then
  `[NET] TUNE BallFeel.Spike.Drag = 0.5 -- was 0.65`, `[NET] TUNE Spike.MaxSpeed = 120 -- was 140` (sorted). Each test starts with
  `resetAll()`.
- **Playtest (MCP, if Studio + Rojo are connected):** Play, tune `Spike.MaxSpeed` to 120 through `TuneRequest` (or the menu),
  Stop, then `get_console_output`: the header + 1 `[NET] TUNE` line are there. A second Play/Stop with no overrides prints nothing.
  If Studio isn't connected: mark skipped and add a HUMAN.md line asking the human to check it once.
- **Acceptance:** [ ] tests [ ] BindToClose print (or human check) [ ] Export button uses the same report [ ] no yields in the callback

---

### T-048 — Serve, part 1: practice Serve mode + floater serve (toss, hit, foot fault)
- **Status:** ACCEPTED on tests (reviewed @ ac5e6a3 + A-037 @ 7b37d52, CI green: buildServe table rows to 1e-3, toss vy 25.298 / apex 0.3162, hit window 0.093–0.540, foot-fault helper, ServeToss handler type-checks payload, holding, 2/s rate limit, server-side grounded; Serve validation in TouchService. Decisions 1–5 approved (foot fault on either sample, drop the toss on a fault, only the toucher's Serve on a Toss until T-049, ball at once on entering, permissive grounded). Decision 6 → serve body animation added to T-049. Playtest → X-007. T-060's taller net will re-check the floater's net clearance)
- **Milestone:** M3 subset (Tier 2: the human can feel-test receiving a real serve)
- **Numbers are first guesses** (all in the P menu). If the human's SPIKED serve clip (HUMAN.md item 13) arrives before the Coder starts
  this, the Architect replaces them with measured values first.
- **Depends on:** T-011 (ordering only)
- **Why:** GDD 3.10. ROADMAP Tier 2 "minimal serve + rally". Human (2026-11-25): "figure everything else out on your own". Serves have
  **no spin / no curve** (human, GDD 3.1b).
- **Config (`Config.Serve`, all new except Clock; delete `FloaterCurveCountMin/Max` — GDD 3.10 says no curve):**
  `BaselineGap = 3` (serve spot this far behind the baseline), `HoldUp = 1.5`, `HoldForward = 1` (held ball / toss start = root + up × HoldUp
  + facing × HoldForward), `FloaterTossHeight = 4` (toss apex above the start), `HandUp = 5`, `HandForward = 1`, `HitRadius = 1.5` (the
  floater hit sphere around root + up × HandUp + facing × HandForward, × the Zone hitbox multiplier), `BufferTime = 0.1`,
  `ShortDepth = 6`, `LongDepth = 39` (target distance past the net, by camera pitch like `receiveDistance`), `MaxYawDegrees = 30`,
  `NetClearance = 2` (studs above the net top at the net plane), `FloaterFlightTime = 1.0`, `MaxFlightTime = 3`.
  `BallFeel.Toss = { GravityScale = 1, Drag = 0 }` and `"Toss"` added to `Types.TouchKind` (trajectory kind only — never a touch request).
  **TuneList (standing rule):** FloaterTossHeight, HitRadius, BufferTime, ShortDepth, LongDepth, MaxYawDegrees, NetClearance,
  FloaterFlightTime, BallFeel.Toss.* — group "Serve".
- **Practice mode "Serve"** (key **5**, `PracticeServe` in Actions, label "Serve"): the machine is idle. On entering the mode and
  `Practice.Interval` after each serve lands (or after a fault), the server moves the player to `(−(Court.halfLength() + BaselineGap), standing,
  0)` facing +X and gives them the ball: character attribute `NetServeHold = true`, `BallService:Clear()`. The held ball is cosmetic: every
  client draws it at the holder's hold point (BallRenderer) while the attribute is true. The player may walk freely while holding.
- **Toss (LMB while holding, grounded):** client fires `Net.ServeToss { kind = "Floater" }`. Server checks: practice mode Serve, this player
  holds, grounded, rate limit (2/s). Then `NetServeHold = false` and `BallService:SetTrajectory` with kind `"Toss"`, toucher = the server
  player, `p0` = hold point from the server's copy of the root, `v0 = (0, √(2 g h), 0)` with g = feel `Toss` gravity, h = FloaterTossHeight
  (80 / 4 → vy **25.298**, apex at **0.3162 s**). Others can't touch a Toss: TouchService rejects every request on a `Toss` trajectory except
  from its toucher, kinds `Serve` (floater) or `Spike` (T-049).
- **Hit (LMB pressed again while the toss is live):** client arms like the other touches (`Serve.BufferTime` buffer; ball inside the hit sphere
  → request). With h 4 and the sphere 1.5 around root + 5, the ball is hittable from **0.093 s to 0.540 s** after the toss (start 1.5 → apex
  5.5 above the root). Request kind `"Serve"` through TouchService (same payload as the others: clientTime, root, aim, look).
  **Server validation:** live trajectory kind Toss from this player; rewound ball inside HitRadius × mult + the usual server slack of the hand
  point of the resolved root; grounded (airborne → reject `airborne`); **foot fault:** root on its own side and `|root.X| ≥ Court.halfLength()`
  — else reject `foot_fault` and log `[NET] Serve fault: foot_fault (x = …)`. Stamina: no cost (GDD has none for serves).
- **Pure `TouchMath.buildServe(old, t, look, aim, side, power) → Trajectory`** (`side` = −1 for a server on side A, +1 on side B; shared by
  server + predicting client):
  - direction = flat aim (fallback look), yaw clamped to ±MaxYawDegrees around the toward-the-opponent axis (−side × X̂).
  - depth = (ShortDepth + (LongDepth − ShortDepth) × (1 − |pitch| / 90)) × power; target = the point on that direction line at
    X = −side × depth (past the net), Y = `BallSim.floorContactY()`.
  - `TouchMath.serveFlightTime(contact, target, g, k)`: T = max(FloaterFlightTime, Tclear), Tclear = smallest T in [0.3, MaxFlightTime]
    with the solved ball at least `Court.netTopY() + NetClearance` high where it crosses X = 0 (bisection, 40 iterations; the crossing height
    grows with T). If even MaxFlightTime can't clear, use MaxFlightTime.
  - v0 = `BallSim.solveLaunch(contact, target, T, g, k)` with the **Serve** feel (g 84, k 0.2); `Trajectory.new(contact, v0, t, nil, g, k)`.
  - Broadcast kind `"Serve"` with a new optional payload flag `serve = true` (Types.BallTrajectoryPayload; also set by T-049).
- **Required tests (hand-checked, g 84, k 0.2, contact (−48, 8.5, 0), side −1, power 1, 1e-3 unless noted):**
  | aim | target | Tclear | T | v0 | net crossing (t, y) |
  |---|---|---|---|---|---|
  | level +X | (39, 0.75, 0) | 0.7112 | 1.0 | (95.990, 34.848, 0) | 0.5269, 14.666 |
  | pitch −90 (straight down) | (6, 0.75, 0) | 1.3323 | 1.3323 | (46.171, 51.812, 0) | 1.1655, 9.500 |
  | pitch +45 | (22.5, 0.75, 0) | 0.8215 | 1.0 | (77.785, 34.848, 0) | 0.6586, 12.560 |
  | level, yaw 20° toward +Z | (39, 0.75, 31.665) — out (sideline 22.5) | 0.7112 | 1.0 | (95.990, 34.848, 34.937) | |
  | level, power 0.5 | (19.5, 0.75, 0) | 0.8586 | 1.0 | (74.475, 34.848, 0) | |
  Plus: yaw 60° is clamped to 30°; aim pointing backward (−X) uses +X; the toss v0 25.298 / apex 0.3162 s; bisection monotone (net height at
  T 0.4 < 0.8 < 1.5); `foot_fault` boundary helper (`Court.behindBaseline(x, side)`: −45.01 true, −44.99 false, +46 on side A false).
- **Playtest (MCP):** mode 5 → player at x −48 holding; LMB, LMB ~0.3 s later: `[NET] Serve by … ` with v0 and target; landing logged IN on side
  B near the predicted target (±0.5). Pitch-down serve lands short (≈ x 6). Walk to x −44 and serve → `foot_fault`, ball dropped, reset after
  Interval. Toss and don't hit → ball lands, counted as a fault (log), reset. A second player's receive on the toss → rejected. Console clean.
- **Acceptance:** [ ] Config + TuneList [ ] practice Serve mode + held ball [ ] toss + floater hit + validation [ ] buildServe tests
  [ ] playtest numbers

---

### T-049 — Serve, part 2: jump serve (high toss, approach, spike it)
- **Status:** ACCEPTED (reviewed @ 741d61e: RMB jump toss → JumpToss kind (separate kind approved), jumpToss vy 46.217 / vh 13.848 / apex 18 @ 8 ahead checked in Studio, own Spike / Feint only, foot fault from the rewound sample's carried groundedX (better than a single lastGroundedX — approved), missed toss, forced full-power jump serve lands IN at 23.08. Serve animations → **T-070** (A-040); JumpTossForward 8 kept (A-040))
- **Added 2026-11-25 (T-048 decision 6):** also give **both serves a body animation** (PoseEvent + one-shots): floater — ball held in the
  left hand at chest height, toss with the left arm, right arm draws back (§3-style bow, smaller) and punches through with a firm wrist, no wrist
  snap; jump serve — reuse the T-058 spike (hip rotation, split legs) after a two-handed / right-hand high toss. Standing animation rule applies.
- **Milestone:** M3 subset
- **Depends on:** T-048
- **Why:** GDD 3.10 jump serve: "toss high in front; player must run, charge-jump, and spike it (uses Spike rules). Missing the toss = fault."
- **Config:** `Serve.JumpTossApexY = 18` (world Y of the toss apex), `Serve.JumpTossForward = 8` (studs ahead along the facing at the apex).
  TuneList: both, group "Serve".
- **Toss (RMB while holding, grounded):** `Net.ServeToss { kind = "Jump" }`; same server checks as the floater toss. v0 = facing × vh +
  (0, vy, 0): vy = √(2 g (JumpTossApexY − p0.Y)), vh = JumpTossForward / (vy / g), g = Toss gravity. Pure `PracticeMath`/`TouchMath`
  helper `jumpToss(p0, facing) → v0`. **Test:** p0 (−48, 4.65, 0) facing +X → vy **46.217**, apex at **0.5777 s**, vh **13.848**; the ball
  comes back down through y 13.15 at **0.926 s** and lands (y 0.75) at **1.2344 s**, **17.094** ahead. (A full charged jump is 0.5 s charge +
  ~0.36 s rise ≈ 0.86 s, so a player who tosses and starts charging at once meets the ball near its spike height.)
- **Hit:** the normal Spike / Feint (LMB in the air) on the Toss trajectory, allowed only for its toucher. The result is built by
  `buildSpike` / `buildFeint` unchanged (Spike feel), broadcast with `serve = true`.
  **Foot fault:** TouchService remembers each player's root X at the last grounded sample (`lastGroundedX`, updated in `record()` with the
  same grounded test the airborne check uses). A serve spike/feint whose `lastGroundedX` is not behind the baseline (`Court.behindBaseline`)
  → reject `foot_fault`. Landing inside the court after a legal take-off is fine (real rule).
- **Missed toss:** the Toss trajectory lands without a touch → `[NET] Serve fault: missed_toss`; practice resets after Interval (T-048 path).
- **Expected feel (hand-checked, Spike feel g 116, k 0.65, hit at (−46, 13.2) level-ish):** full charge (140) needs ~3–12° up: 0° hits the net
  (5.86 at X = 0), 6° crosses at 10.62 and lands x ≈ 25.7, 12° crosses 15.29 lands ≈ 38.2. Speed 100 needs ≥ 6–9°. No new test for these
  (they're the existing spike math); the playtest just reports them.
- **Required tests:** jumpToss numbers above; `lastGroundedX` foot-fault rule as a pure helper (grounded X −45.5 then airborne → legal;
  −44.5 → foot_fault); Toss trajectories reject other players and other kinds.
- **Playtest (MCP):** mode 5, RMB, sprint + charge jump + LMB (drive what you can; if the jump + LMB timing can't be driven, force the
  contact with the debug bridge at the toss's 0.9 s point and report the spike numbers). Report: toss apex 18.0 ± 0.1 at 0.58 s, the serve
  trajectory, landing. Take off from x −44 → `foot_fault`. Let a toss drop → `missed_toss`. Console clean.
- **Acceptance:** [ ] toss numbers [ ] spike on the toss + `serve = true` [ ] foot fault on take-off [ ] missed toss [ ] playtest

---

_Next batch (Tier 2): minimal rally loop in practice (Rules from T-011 on live touches: serve → touches → landing → point + small score
label), then 2-player match flow (M3). Human feel notes and SPIKED clip measurements jump the queue when they arrive._

---

### T-050 — Rojo must never die under Studio (human: "make sure these errors don't reoccur")
- **Status:** ACCEPTED (reviewed @ 557806b — keepalive loop + logs/rojo.log + lock, watches an existing Rojo without restarting it, never kills;
  kill → answers again in 4.70 s (spare port 34999); launcher re-run keeps Rojo + single keepalive; coder-prompt rule replaced. Cause found:
  pass 4's in-shell `rojo serve` died with the iteration — the iteration shell is in a Windows **job object**, so the WMI `Win32_Process.Create`
  start (outside the job) is the right deviation. **Remaining:** next iteration confirms keepalive PID 57908 survived and /api/rojo answers —
  report it in the R-018 STATUS entry) — **item 2 confirmed @ b53f048** (lock 57908, quiet log, port answers, Studio synced through it)
- **Milestone:** M0 / tooling
- **Depends on:** —
- **Why:** human, 2026-11-25 ~1:50 PM PST, after Studio printed
  `WebSocket error: 400 - Failed ws recv - err: 56 … "An existing connection was forcibly closed by the remote host."`. That error is the Rojo plugin
  saying the **rojo serve process went away**. Likely chain today: the launcher's Rojo was gone by pass 4; the Coder started `rojo serve` **from its
  own iteration shell** (STATUS pass 4 "Sync note"); a process started there belongs to that `claude -p` run and dies when the iteration ends → the
  plugin (connected to it) drops. `coder-prompt.md` even allows "start one to test, stop only that PID". Every past disconnect was also a Rojo
  restart/kill (T-035). Rojo's output isn't logged anywhere, so we can't see *why* the launcher's Rojo stopped.
- **Spec:**
  1. **Supervised Rojo:** new `tools/rojo-keepalive.ps1`, the only way Rojo is started. It runs `rojo serve` (port 34872) in a loop: when it exits,
     append time, exit code and the last 40 output lines to `logs/rojo.log` (add `logs/` to `.gitignore`), wait 2 s, start again on the same port.
     Single instance: a PID lock like `coord/coder/loop.lock` (`logs/rojo-keepalive.lock`); a second copy exits at once. All Rojo output is also teed
     to `logs/rojo.log` (rotate at 1 MB → `rojo.log.1`).
  2. **start.ps1** launches the keepalive **detached in its own window** (`Start-Process powershell -ArgumentList '-NoExit','-File','tools\rojo-keepalive.ps1'
     -WindowStyle Minimized`), still keeping a Rojo that already answers on `http://127.0.0.1:34872/api/rojo` (never restarts a healthy one).
  3. **Coder rule (coder-prompt.md + CLAUDE.md "Tools" note is mine to keep; you edit coder-prompt.md):** replace "If you start one to test, stop
     only that PID" with: *Never run `rojo serve` in your own shell and never stop any Rojo process. If Rojo doesn't answer, start the keepalive
     detached exactly as start.ps1 does, then add a HUMAN.md line asking for one Rojo → Connect click.* For build checks use `rojo build` only.
  4. **No script edits through MCP** (CLAUDE.md): pass 4 patched Studio's `Shared.Config` source by hand. Don't — if Rojo isn't synced, mark the
     Studio measurement `pending (Rojo not connected)` and do repo-only work.
  5. **Find today's cause:** check whether a `rojo` process from the launcher window still exists, and anything in its window / Windows event log.
     Report what you find in STATUS (or "unknown — logging added").
- **Required tests / checks:** keepalive script parses (`powershell -NoProfile -Command "[ScriptBlock]::Create((Get-Content tools\rojo-keepalive.ps1 -Raw))"`).
- **Acceptance (report each in STATUS):**
  [ ] kill the `rojo` child process (NOT the keepalive) once → a new Rojo answers on /api/rojo within 5 s and `logs/rojo.log` has the exit entry
      (do this only when the human's plugin isn't connected, or say in HUMAN.md that one Connect click is needed afterwards)
  [ ] start the keepalive from an iteration, end the iteration, and in the **next** iteration confirm the same keepalive PID is alive and Rojo answers
  [ ] running `Start ProjectNET.bat` again keeps the existing Rojo (no restart) and doesn't start a second keepalive
  [ ] coder-prompt.md rule replaced

---

### T-051 — Jump height +60 % (human feel note)
- **Status:** ACCEPTED (reviewed @ 3dbd05a — MinHeight 4.8 / MaxHeight 11.2, JumpMath + R-015 integrator re-derived (9.7279 / 61.784 / 0.8748, tap
  3.3279 / 36.137 / 0.6134); Studio: 4 full jumps apex 11.329, air 0.866–0.868 (in spec); block practice 15.2 crosses the net at y 14.22 and meets
  the box for rises 5.2–9.7 — real block accepted, real spike charge 0.96 at y 16.38; height audit clean. Q-008 → A-035: RootTrustDistance 12.
  Camera framing at the apex → human look)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~2:10 PM PST: "i would increase the jump height by 60 percent".
- **Spec:** `Config.Jump.MinHeight` 3 → **4.8**, `MaxHeight` 7 → **11.2** (`-- T-051 human: +60 % (was 3 / 7)`). Float unchanged (FloatTime 0.49, cut 0.5).
  TuneList ranges come from the default (×0.25 … ×3) — fine.
- **Expected (g 196.2, cut 0.5, w 24.0345, float extra rise 1.4721), hand-checked:**
  | | apex | launch (JumpHeight) | v0 | apex at | air |
  |---|---|---|---|---|---|
  | tap | 4.8 | **3.3279** | **36.137** | 0.31 s | **0.6134** |
  | full | 11.2 | **9.7279** | **61.784** | 0.437 s | **0.8748** |
  (air = 2·(v0 − w)/g + 2w/(g(1 − c)).) Humanoid.JumpHeight has no documented max (only JumpPower is clamped 0–1000) — 9.73 is fine.
- **Height audit (report each):** anything tuned to the old 7-stud jump: `Practice.BlockSpikerHeight` 11 (machine attack height — raise by the
  same +4.2 to **15.2** unless the block-practice ball then misses the block box; report where it crosses the net), Practice spike apex (auto via
  Jump.MaxHeight: 7.5 + 11.2 × 0.6 + 3 = **17.22**), any set / spike / block height or reach constant, `Net.RootTrustDistance` 8 and the
  lag-comp history with vy up to ±62 studs/s (a 0.25 s rewind spans more height now — check a full-jump spike and block at the apex are still
  accepted server-side), camera framing at the apex. Spike.ChargeTime 0.4 < apex time 0.437 → full-power spikes now reachable on the way up
  (answers HUMAN feel call (c)).
- **Tests:** JumpMath table above (launch, v0, air within 1e-3); integrator at 30 / 60 / 144 fps: full apex 11.2 ± 0.05, tap 4.8 ± 0.1.
- **Playtest:** 4 full jumps: apex 11.2 ± 0.15, air 0.875 ± 0.05; a practice spike (key 8) and block (key 9 or the block mode) still connect.

### T-052 — Spike: LMB held before take-off starts the charge exactly at take-off (human)
- **Status:** ACCEPTED (reviewed @ 72eda08 — held-from-ground flag (consumed by stance/receive, cleared on release/dive/respawn), charge starts at
  the releaseJump clock exactly (Jumping state fires +16 ms later), TakeoffGrace 0.15 in Config + TuneList, 2 pure tests (start + landing-cancel
  cases); Studio: LMB alone does nothing, release-before/consumed → nothing, RMB → feint, 4/4 practice spikes at charge 1.00 / 140 studs/s.
  **A-035 (RootTrustDistance 8 → 12) is not in it — do it first in T-053's commit**)
- **Milestone:** M2 / feel
- **Why:** human, 2026-11-25: "if I'm holding left click while I'm charging my jump, as soon as I jump my spike should be charging. A spike
  shouldn't charge before I officially jump, but I should be able to hold the button so it's frame perfect."
- **Today:** "LMB on the ground does nothing" (ActionController T-019), so a held LMB is ignored and the player must re-press in the air.
- **Spec:**
  - Track `spikeHeldFromGround`: LMB went down on the ground **not consumed by a ground action** (not in bump stance / no receive charge started) and is
    still held. While grounded nothing charges and nothing shows (no cocking pose, no charge bar).
  - **Take-off moment = the frame our charged jump is released** (the same place `releaseJump` sets the jump / float arming). If
    `spikeHeldFromGround` then → `startSpike()` with `spikeChargeStart = that frame's os.clock()`. The landing-cancel in `stepSpike` must not fire
    before the character has actually left the ground: only cancel once it has been airborne at least once since this take-off (or after
    `Spike.TakeoffGrace` = 0.15 s, TuneList "Take-off grace (s)") — otherwise the launch frame (still grounded) cancels it.
  - A walk-off / fall (no jump of ours) with LMB held does **not** start a spike (only our own jump counts). LMB released before take-off → nothing.
  - RMB during the held-from-ground charge = feint, as in the air. Block (RMB in the air with no charge) unchanged.
  - Pressing LMB in the air works exactly as today.
- **Tests (pure helper, e.g. `TouchMath.spikeStartFromGround(heldSinceGround, consumed, ourJump)`):** held + our jump → start at take-off; held but
  consumed by receive → no; released before take-off → no; held + fall without a jump → no; charge at take-off + 0.2 s = 0.5 (ChargeTime 0.4).
- **Playtest:** hold Space + LMB together, release Space: the charge bar/cocking starts at take-off (log the take-off clock and the charge start; equal
  within one frame) and a release at the apex hits the practice spike ball. Hold LMB on the ground alone: nothing happens.

### T-053 — Moving legs in the receive stance (and every grounded hold): shuffle-step locomotion (human)
- **Status:** ACCEPTED with a follow-up (reviewed @ 420b7cc — shuffle layer on Stance/Ready/BlockReady/SetReady, all 7 values in TuneList, 4 pure tests;
  Studio: cadence 4.02 cycles/s at 16 (scales to 4.8 steps/s at 9.6), feet level 0.0°, platform 0.00°, spacing ≥ 2.25, lift 0.38. Stance-foot slide
  0.38–0.40 (spec ≤ 0.15) → **R-020** foot locking)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25: "when receiving my legs are frozen, make sure to add a walking animation while receiving". BodyAnimator's grounded holds
  (Stance, Ready, BlockReady, SetReady) overwrite the legs' Transform, so Roblox's walk never shows while those holds are on.
- **Research (§10.1 / §10.2 cues):** passers move with **shuffle steps** — stay low, feet don't cross, the lead foot steps toward the move and the trail foot
  closes; platform and trunk stay still (the upper body hold is untouched). Forward/back moves are short low steps.
- **Spec — a locomotion layer on the legs (hips / knees / ankles + a small Root bob) on top of the hold, all values in `Config.Anim.Shuffle` + TuneList:**
  - Phase advances with distance: `phase += speed · dt / CycleLength` (`CycleLength` **4 studs** per left+right step pair → ≈ 2.4 cycles/s at stance speed 9.6).
  - Direction in the character's frame: forward/back component → hip pitch swing **±18°** (swing leg) with knee extra bend **20°** at mid-swing
    (foot lift ≈ 0.3 stud); sideways component → hip roll **+10°** on the lead leg stepping out, the trail leg closing to the stance width
    (never crossing: foot spacing ≥ 0.8 × stance width at all times); blend the two by the move direction.
  - Root bob **0.06 stud** down at each foot strike (2× cycle frequency). Weight = `clamp(speed / FadeSpeed, 0, 1)` with `FadeSpeed` 3 studs/s; on stop
    the legs settle to the hold within **0.15 s** (`SettleTime`, TuneList) — no pop.
  - Stance foot planted (§11 rule 1: level, no sliding beyond 0.15 stud while in stance phase); knees over toes (rule 2).
  - Applies to Stance (receive), Ready, BlockReady, SetReady. Same code for remote players (from their root velocity).
- **Tests:** phase/amplitude pure helper (phase 0.25 → lead hip at +18 forward when moving forward; sideways → roll on the lead leg only; speed 0 →
  zero offsets; foot spacing never below 0.8 × width over a sampled cycle).
- **Playtest / captures:** walk forward, back, left, right in bump stance (RMB held) and in Ready: side + front captures mid-cycle; feet level ±5°,
  no crossing; platform (forearms) moves < 3° during the shuffle. Report cadence (steps/s) at stance speed.

### T-054 — Dive: legs come down to the floor after the belly flop (no frozen raised shins) (human)
- **Status:** ACCEPTED with a follow-up (reviewed @ 944137c — legs-only track: ease-in drop 0.07 s, knee rebound 10° at +0.4·0.12, flat slide
  legs (knees −5, ankles −30, also in HandsUnder), values in TuneList; Studio key-input dive: knees −44.9 @ 0.333 → −8.3 @ 0.416 (on the floor) →
  −14.9 @ 0.449 → −5.0 from 0.533. Positive-bounce deviation fine. Legs hover +0.18 in the slide and sink −0.40 / −0.39 at the lunge push and the
  push-up → **R-021**. Optional slap thump skipped — fine)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25: "at the end of the dive my back legs are also frozen when pointing up… have them clash back into the ground after the
  belly flop to mimic a real dive". Today DiveLand / DiveSlide / DiveHandsUnder hold **Knees −45** while prone → shins stick up behind.
- **Real dive (§5 / §10.7, Ireland LTPD):** chest/stomach lands, the trailing legs follow and **slap down onto the floor**, body slides flat (legs
  extended, toes pointed), then hands push back and knees come under the hips for recovery.
- **Spec:**
  - Leg drop after chest contact: hips → **0** (thighs on the floor), knees **−45 → −5** (shins flat), ankles **−40 → −30** (toes pointed back),
    starting at DivePhases.Land and landing **0.07 s** later with an **ease-in (accelerating, like falling)** curve, then **one small rebound**:
    knees bounce up to **−15** and settle back to −5 over **0.12 s** (ease-out). Values in `Config.Anim` (`DiveLegDrop`, `DiveLegBounce`,
    `DiveLegBounceTime`) and the times in TuneList.
  - DiveSlide holds the flat legs (knees −5) until the recovery; the push then brings the knees under the hips as today.
  - Floor check: lowest leg part ≥ floor − 0.05 through the whole dive (the drop must not sink the feet; adjust Root Y if needed).
  - Optional (cheap): a quiet thump at the leg slap from the existing contact-feedback pool, local + remote, half the ball-contact volume.
- **Tests:** dive timeline keys include the drop + bounce (times sorted, inside the dive); knees at slide = −5; §8 clamps hold.
- **Playtest / captures:** a real key-input dive: side capture at land + 0.03 (legs falling), + 0.07 (legs on the floor), + 0.12 (bounce), slide.

### T-055 — Recharge pose: hands ON the knees, head down, out-of-breath huffing (human)
- **Status:** ACCEPTED (reviewed @ 5337a88, CI green — PoseMetrics.handOnThigh / rechargeFails (strict front-face check, 7 cases), breathCurve
  (inhale 40 % eased, quad "huff" exhale) + breathPose with arm compensation, 8 values in TuneList, optional breath sound slot (HUMAN item);
  refit via offline FK with real R15 offsets; Studio with real V: all checks pass on every frame of 2 breaths (palms 0.11–0.27 above the knee,
  on the thigh front, face 54–60° down, trunk 45.5–50, elbows 156–169), breath 0.698 Hz. Deviations OK: shoulder roll −31 / hip roll 15 to land
  each palm on its own thigh; palms slide ≈ 0.15 up the thigh at the inhale peak but stay on it)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~2:20 PM PST: "the charging animation for the stamina is inaccurate — the hands should be on the knees while looking down
  and huffing like I'm out of breath". Today (T-046 pass 1 capture) the hands stop **in front of** the knees, Neck +25 keeps the head **up**, and the
  breathing is a slow ±3° Waist bob at 0.5 Hz.
- **Target:** ANIMATION_RESEARCH §6 "Recharge" (corrected) + §10.8 row.
- **Spec:**
  1. **PoseMetrics checks (new, pure, tested):** per hand, palm centre (hand part centre offset toward the palm, or the grip attachment) vs the same-side
     knee joint and thigh: **hand 0.1–0.5 stud above the knee joint, on the front of the thigh, gap to the thigh surface ≤ 0.1, no penetration
     > 0.05**; **face direction 50–70° below horizontal** (head look vector); trunk from vertical 45–55°; elbow included 155–175; knee included 145–160.
  2. **Refit `Recharge`** (Root / Waist / Neck / Shoulders / Elbows / Hips / Knees) until every check passes on both sides; a `T-055:` comment per changed value.
  3. **Breathing (replaces the Waist sine):** `Anim.Breath` → rate **0.7 Hz**, asymmetric cycle (inhale 40 %, eased; exhale 60 %, quicker start = a "huff"),
     Waist pitch **+4.5** (lift) on the inhale, rounding back on the exhale, Neck following **+2**, shoulders shrug **0.08 stud** up on the inhale (via the
     shoulder joints' offset or roll — whatever reads), small Root Y bob 0.03. **Hands stay planted:** the arm joints compensate (2-bone solve, or keyed
     elbow offsets per breath phase) so the palm-to-thigh checks pass at every sampled point of a cycle. Rate, split and amplitudes in Config + TuneList.
  4. **Optional sound slot:** `Config.Feedback.RechargeBreathSoundId = ""` — if set, play it once per breath (local + remote, quiet, pooled like the
     T-043 thump). No built-in sound fits; leave it empty and add a HUMAN.md line asking for a breathing sound ID (like the thump item).
  5. Entering / leaving Recharge blends as today (no pop); remote players identical.
- **Tests:** the new PoseMetrics checks on hand-built CFrames (hand on thigh → pass, hand 0.3 in front → fail); breath curve: period 1/0.7, inhale
  fraction 0.4, peak at 0.4 of the cycle, continuous at the cycle wrap.
- **Playtest / captures (hitbox visuals off):** hold V: side + front captures at inhale peak and exhale bottom; print the checks at 12 points of one
  breath cycle (all pass); measured breath rate.

### T-056 — Jumping: legs apart in the air, not glued together (human)
- **Status:** ACCEPTED on tests (reviewed @ 5537d8c, CI green: every airborne pose 1.57–1.72 apart, worst path frame 1.44 (approach take-off), toe-out ≤ 12.8, LegSpread.spec 5 tests, `PoseMath.dipPose` keeps the spread at every dip depth). Deviations approved: dip roll 12 / yaw −10 (1.69, not the hold's 24 — toe-out would follow the roll 1:1), take-off roll 9 (1.57) for the approach path, SetReady widened to 1.61. Studio captures + T-046 harness re-run + take-off / landing timing → **X-005** (human was in Play)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~5:20 PM PST: "add a gap between the legs when jumping — in real life when people jump they don't keep the feet glued
  together". Cause: every airborne pose has hip roll 0 (Takeoff, BlockTakeoff, Airborne, SpikeCocked, Block, the spike / feint / set-jump keys), so the
  feet sit at the hip joints (foot centres 1.0 apart = the two 1-stud R15 legs touching). The grounded holds stand at roll 24 (≈ 1.6+ apart) and
  Landing at roll 12, so today the legs **snap together at take-off and spread again on landing**. Real two-foot take-offs plant about
  hip-to-shoulder width and the legs stay apart (a little wider at the feet than the hips) through the flight.
- **Target (ANIMATION_RESEARCH §10.4 / 10.5 / 10.6, updated):** foot-centre spacing across the body (`PoseMath.footSpacing`, default R15:
  hip half-width 0.5, thigh 0.863, shin 0.9725), with a hip **yaw** counter so the roll doesn't turn the toes out past the T-046 toe-out row (≤ 12):

  | pose | footSpacing target (±0.1) | first-guess hip roll (= asin((s − 1) / 2d), d = hip→ankle) |
  |---|---|---|
  | jump dip (JumpCharge, any charge) | ≥ the hold it came from, never below 1.5 | keep the hold's roll |
  | Takeoff / BlockTakeoff | **1.5** | ≈ 8 (d 1.834) |
  | Airborne (neutral) | **1.6** | ≈ 10 (d 1.808) |
  | SpikeCocked (knees −90) and the spike action / follow-through keys, Feint, set-jump keys | **1.7** | ≈ 16 cocked (d 1.30), ≈ 11 on straighter-knee keys |
  | Block (peak / hold, contact press) | **1.7** | ≈ 11 (d 1.834) |
  | Landing / BlockLanding | ≥ 1.6 (check today's roll 12; raise if below) | — |

  The roll goes on the `Hips` group (both sides mirrored), applied before the knee bend (§11 layer 2). Approach variant (left foot ahead) keeps its
  pitch split; add the same roll. Don't change pitch / knee / ankle values that the T-046 rows already fit.
- **Spec:**
  1. Add the hip roll (+ yaw counter) to every pose / one-shot key that is used while airborne (list them in STATUS with the final roll / yaw and the
     measured footSpacing). A `T-056:` comment on each changed value.
  2. **Continuity:** from the jump dip through take-off, flight, spike / block / feint / set and landing, the spacing never drops below **1.4** on any
     frame (no snap together at take-off, no snap apart at landing).
  3. No leg intersection: inner leg surfaces stay ≥ 0.3 apart (spacing − 1 ≥ 0.3 at the feet; at the knees ≥ 0.2).
  4. Remote players identical (poses only; nothing new to replicate).
  5. Standing rule: re-run the T-046 harness rows for every touched pose (§10 knee / hip / trunk / toe-out stay within ±8°, chain order intact) and the
     take-off / landing transitions (pose starts within one frame of its gameplay event) — before / after timeline in STATUS.
- **Tests (pure):** `footSpacing` of each airborne pose in Config within its target ±0.1; a sampled jump timeline (dip c = 1 → Takeoff one-shot → Airborne
  → Landing one-shot, blended at the configured times, 60 fps) never below 1.4; hip roll / yaw inside §8.
- **Playtest / captures (hitbox visuals off, front view):** full jump at the apex; spike cocked at the apex; block at the peak; take-off frame; landing
  frame. Print the measured foot spacing on each capture frame.

### T-057 — Jump heights copied from SPIKED: tap 13.000000000000039, full 14.8 (human, exact)
- **Status:** ACCEPTED (reviewed @ d625b13: exactly as spec'd — literal, JumpMath 11.52789 / 67.2573 / 0.93060 and 13.32789 / 72.3178 / 0.98218, RootTrustDistance 14, BlockSpikerHeight 18.8, audit clean). **My spec misread the human → corrected by T-061** (13.0 is the standing FULL jump, 14.8 the running full jump). Studio playtest still owed
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~5:40 PM PST, playing SPIKED with F9 open: SPIKED prints `Jump Height` per jump; it depends on the player's height
  setting (5–7 ft) and on running. The human **does not want height-based jumping or movement** — everyone gets one jump, copied **exactly** from
  SPIKED's **7 ft, not running** numbers: **13.000000000000039** (repeated on every jump of the second screenshot) and **14.8** (the cap: printed as
  14.7999997…–14.8000004). "copy them exactly, even the 0000000000039". Running bonus: no data yet → none for now (see below).
- **Spec:**
  1. `Config.Jump.MinHeight` 4.8 → **13.000000000000039**, `MaxHeight` 11.2 → **14.8**
     (`-- T-057 human: SPIKED 7 ft, not running, exact (was 4.8 / 11.2)`). Write the literal `13.000000000000039` in Config (a Luau double holds
     it: 13 + 3.9e-14 is representable to ~1.8e-15). These stay apex heights (GDD 3.3); float unchanged (FloatTime 0.49, cut 0.5).
     TuneList: make sure the Jump group's range allows 13–14.8 (default ×0.25 … ×3 of the new values is fine).
  2. **No player-height scaling** anywhere (there is none today — keep it that way; note it in a Config comment). Movement speeds unchanged.
  3. **Running bonus: none.** Don't add one until the human sends SPIKED's running numbers.
- **Expected (g 196.2, cut 0.5, w 24.0345), hand-checked with the T-051 formulas (they reproduce T-051's 9.7279 / 61.784 / 0.8748):**
  | | apex | launch (Humanoid.JumpHeight) | v0 | apex at | air |
  |---|---|---|---|---|---|
  | tap | 13.000000000000039 | **11.5279** | **67.257** | 0.465 s | **0.9306** |
  | full | 14.8 | **13.3279** | **72.318** | 0.491 s | **0.9822** |
- **Height audit (report each, same as T-051):**
  - `Net.RootTrustDistance` 12 → **14**: vertical rise with a 0.25 s trail ≈ 72.318·0.25 − 98.1·0.0625 = 11.95 (+ a little float), plus 6
    horizontal at sprint → √(11.95² + 6²) ≈ 13.4. Update the A-035 TouchMath test (claim 12.1 up + 6 across passes at 14, fails at 12) and the
    Dive spec bound test. Comment `-- T-057: 14 for the SPIKED jump (was 12)`.
  - `Practice.BlockSpikerHeight` 15.2 → **18.8** (+3.6, same as the max-height change) unless the block-practice ball then misses the block box —
    report where it crosses the net and the rise range that meets the box. Practice spike apex is automatic: 7.5 + 14.8 × 0.6 + 3 = **19.38**.
  - Any other constant tuned to the 11.2 jump (set / spike / block reach, camera framing at the apex) — list them.
  - Spike.ChargeTime 0.4 < apex time 0.491 — full-power spikes still reachable on the rise; note it.
  - Animation standing rule: the jump dip / take-off / landing one-shots and T-056 spacing paths unchanged by a height change — confirm the
    take-off pose still starts within one frame of Humanoid Jumping and the landing within one frame of Landed (before / after frames).
- **Tests:** JumpMath table above (launch, v0, air within 1e-3); integrator at 30 / 60 / 144 fps: full apex 14.8 ± 0.05, tap 13.0 ± 0.1;
  `Config.Jump.MinHeight == 13.000000000000039` exactly.
- **Playtest (only when the human isn't in Play):** 4 full jumps + 4 taps: apex 14.8 ± 0.15 / 13.0 ± 0.15, air 0.982 / 0.931 ± 0.05; one practice
  spike (key 8) and one block (key 9) still connect.

### T-058 — Spike: hip rotation and split legs (left side leads, right side back), then rotate through (human)
- **Status:** ACCEPTED on tests (reviewed @ 890b46d, CI green: cocked pelvis −29.9 / shoulders −53.8 / separation 23.9, knee lead 1.50, heel back 1.13 / up 1.30, head 6° off the ball; contact pelvis +15 / shoulders +24.6; chain pelvis → trunk → shoulder at 600 fps; new ApproachTakeoff + spikeChargePose keep Root yaw ≤ −20 (no snap through 0); feet ≥ 1.41 on every frame; bow unchanged. Deviations approved (hip roll 35 / yaw −10 cocked, roll 12 action, follow L 35 / R 30). Trunk turn scaling with charge: keep — a half charge is a half wind-up. Studio T-046 rows / R-019 frame-1 timeline / captures owed (Rojo))
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~5:50 PM PST: "when spiking the left side of the body should be the one leading forward while the right is leading back
  because of the way the jump works; right now both legs go back at the same rate and the body stays facing forward — incorporate the hip rotation
  of the human body". Today SpikeCocked turns the pelvis only 10° (Root yaw −10) and both legs are identical (Hips −10, Knees −90: both heels kick
  straight back); the action / follow-through keys are leg-symmetric too.
- **Target (right-handed hitter; ANIMATION_RESEARCH §10.5 note, updated):** a real spike loads like a throw — the approach's last step leaves the
  **left foot ahead**, the **pelvis turns away** (right hip back) and the **shoulders turn further** than the pelvis (hip-shoulder separation), the
  **left leg is forward / up, the right leg back** with the heel kicked up. At the swing the **pelvis turns through first**, then the trunk, then
  the arm (§9 proximal → distal); the right leg swings forward past the left (scissor) as the pelvis turns, and both legs come level for the
  two-foot landing. Design values below (no SPIKED clip yet) — fit world-space checks, not just joint numbers.
- **Keys (first guesses; Root yaw − = right side back; Root yaw rotates the pelvis and everything below the Waist):**
  | key | Root yaw | Waist yaw | LeftHip pitch / LeftKnee | RightHip pitch / RightKnee | notes |
  |---|---|---|---|---|---|
  | SpikeCocked (×c, as today) | −10 → **−30** | −25 (keep) → shoulders **−55** | −10 / −90 → **+30 / −55** (thigh forward, knee up) | −10 / −90 → **−20 / −105** (thigh back, heel up behind) | Neck yaw raised so the eyes stay on the ball |
  | SpikeAction (contact ≈ 0.10) | +10 → **+15** | +10 (keep) → shoulders +25 | +45 / −20 → **+20 / −25** (left leg pulls back down) | +45 / −20 → **+45 / −40** (right leg swings through) | jack-knife stays on the right leg |
  | SpikeFollow (0.30) | +10 → **+15** | +20 (keep) | +30 / −20 → **+25 / −20** | +30 / −20 → **+35 / −25** | legs nearly level for the landing |
  Keep each key's T-056 hip roll / yaw spread (feet ≥ 1.4 apart on every frame, no leg crossing). Ankles unchanged.
- **Spec:**
  1. Refit SpikeCocked / SpikeAction / SpikeFollow with the table as the start; a `T-058:` comment on each changed value.
  2. **Arms after the pelvis turn:** Root yaw −30 moves both arms in the world — refit RightShoulder / LeftShoulder so the R-018 §3 bow checks
     (elbow up / out / back, hand beside the head, never across) and "left arm points at the ball" still pass at the cocked pose.
  3. **Kinetic chain at the swing:** the pelvis (Root yaw) starts turning forward at release and reaches its peak yaw speed **≥ 0.02 s before** the
     trunk (Waist yaw), which peaks before the right shoulder (§9: Root/Waist 0–0.10, R shoulder 0.03–0.12). Use the existing Delays / Ends so
     contact stays at ≈ 0.10.
  4. The approach take-off (Approach Root yaw −20, left foot ahead) flows into the cocked pose without a snap: Root yaw goes −20 → −30, never back
     through 0, when LMB is held from the ground (T-052 path) and when LMB is pressed in the air.
  5. Feint stays square (no whip) but blends from the new cocked pose without a pop; Block / Set / plain Airborne unchanged.
  6. Remote players identical (poses only).
- **World-space checks (PoseMetrics, new, pure, tested):**
  - cocked (c = 1): pelvis yaw (line between the hip joints vs the facing) **25–35°** right hip back; shoulder line **50–60°**; separation **15–30°**;
    left knee ahead of the right knee by **≥ 0.8 stud** along the facing; right heel behind the left heel by **≥ 0.8** and above it; head facing within
    **15°** of the ball direction (§10.5 "eyes on the ball").
  - contact: pelvis yaw **+10…+20** (rotated through); shoulder line **+20…+30**; right knee level with or ahead of the left knee.
  - landing frame: knees within 0.3 stud of each other along the facing (two-foot landing), feet ≥ 1.6 apart (T-056).
  - §8 limits on every joint, every frame.
- **Standing rule:** re-run the T-046 rows for the three spike keys, the T-052 / R-019 "wind-up starts on frame 1" timeline (LMB held from the ground
  and pressed in the air) and the spike → landing hand-off; before / after timeline in STATUS.
- **Tests (pure):** the checks above pass for the new keys (c = 1 and c = 0.5) and fail for today's symmetric legs; the chain order (pelvis peak
  before trunk peak before shoulder peak) on a sampled 60 fps swing; feet ≥ 1.4 on every frame of the approach spike path.
- **Playtest / captures (hitbox visuals off; only when the human isn't in Play):** approach spike with LMB held: top-down + side captures at the
  cocked apex and at contact; print the pelvis / shoulder yaw and knee offsets on each.

### T-059 — Idle breathing (human)
- **Status:** IN PROGRESS — chest-only revision built and verified @ 35d8825 (Idle hold, idleBreathLayer, legs identical on/off, live 0.25 Hz / Root 0 / knees 0); the **9:25 PM FINAL SPEC** (Waist offset rise 0.12, arms trailing 0.24 s, 0.75 / 1.1 Hz, legs-apart Idle base pose) is still to build — **after T-076**
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~5:55 PM PST: "also include an idle breathing animation". Standing still with no hold, BodyAnimator writes nothing
  (hold "None", w 0), so the default Roblox idle shows and nothing reads as breathing.
- **FINAL SPEC 2026-11-25 ~9:25 PM PST (human: "for the idle animation copy this" + a SPIKED idle clip from behind, and "the legs should never be
  locked together — spread them apart like how a normal person would stand"; overrides both entries below). Still AFTER T-076 (human: spike first).**
  Measured (30 fps, 5.2 s, character 224 px tall as the ruler; feet fixed at the same pixel row every frame):
  - **Rate 0.75 Hz** (head-up peaks 0.83 / 2.17 / 3.50 / 4.83 s → period 1.33 s).
  - **Head and shoulders rise together by ~4 % of the height ≈ 0.2 stud** per cycle with the **feet planted and the legs straight-looking**
    (leg gap constant within 1 %) → do it in the **upper body, not the knees**: Waist offset Y up to **+0.12**, Waist pitch **+2°** (chest puff),
    shoulders up **0.06**, Neck −1° to keep the head level. Knees / hips untouched by the breath (test: leg joints identical with the layer on / off).
  - **Arms flare out and back:** hand-to-hand span changes by ~13 % of the height (≈ 0.65 stud → **±9° shoulder roll**), peaking **0.24 s after**
    the upper-body rise peak (the arms trail the chest).
  - **Legs apart, never locked together:** inner gap between the legs ≈ 12 % of the height ≈ **0.6 stud** (foot-centre spacing ≈ **1.6** on the
    T062 rig, like T-056's airborne spread). Apply to the **Idle** hold and every standing pose that today has the feet together: hip roll ≈ 7–9°
    (fit to spacing 1.6 ± 0.1), toe-out ≤ 10° (hip yaw counter), soles level 0.00 ± 0.03 (legIK / footPlant). Ready / Stance are already wider —
    leave them.
  - Stamina lerp: 0.75 Hz at full → **1.1 Hz** at zero stamina (same amplitudes). Phase offset per character as before.
- **REVISED 2026-11-25 ~9:15 PM PST (human, overrides the 7:30 PM SPIKED-clip values below):** "the idle breathing should be light — I can already
  see the knees bend way too much; when people are breathing they don't bend their knees, their chest puffs up a little and that's it."
  → **No knee / hip bend, no Root dip (`RootDip` 0), no arm flare (`ArmFlare` 0).** Only the chest: Waist pitch **+1.5°** (chest lifts / puffs on
  the inhale), shoulders rise **0.02 stud**, Neck **−0.7°** to keep the head level. Rate **0.25 Hz** at full stamina → **0.5 Hz** at zero (stamina
  lerp kept), inhale 0.4. The grounded holds get the same chest-only layer at half amplitude. Feet / knees / hips must be unchanged by the layer
  (test: leg joints identical with the breath layer on and off).
- **UPDATE 2026-11-25 ~7:30 PM PST — measured from the human's SPIKED idle clip ("me standing still", 6.4 s, 30 fps; head / body / arm
  silhouette tracked per frame, character height 307 px as the ruler). This replaces the subtle 0.25 Hz values below:**
  - **Rate ≈ 0.73 Hz** (period 1.38 s from 4 height peaks, 1.33 s from 4 arm-span peaks) — a visible "ready" breathing bob, not a calm breath.
  - **Body dips 5.5 % of its height ≈ 0.28 stud** each cycle (head top to feet: 298 ↔ 315 px) — a knee / hip bend with the **feet planted**
    (Root Y −0.28 at the bottom, legs solved so the soles stay on the floor — reuse R-020's legIK).
  - **Arms flare out and back:** hand-to-hand span 0.69 ↔ 0.82 of the height (≈ 0.33 stud per side ≈ **±9° shoulder roll**), peaking
    **~0.25 s before** the bottom of the dip (arms lead, body follows).
  - Head and shoulders ride the body (shoulder line moves ~half as much as the head); keep a small chest lift (Waist ±2°).
  - So set `Anim.IdleBreath`: `Rate` **0.73**, `RootDip` **0.28** (new, with leg IK), `ArmFlare` **9°** (new, shoulder roll), `ArmLead` **0.25 s**
    (new), `WaistLift` 2, `NeckLift` −1, `Shrug` 0.04; `TiredRate` **1.0** Hz at zero stamina (keep the stamina lerp). Ready / Stance etc. keep
    the half-amplitude layer. Everything else in this task stands.
- **Spec:**
  1. **New `Idle` hold:** grounded, speed < `Anim.IdleMaxSpeed` (TUNE **0.5** studs/s), no other hold / one-shot active → the neutral standing pose
     (all joints 0; feet planted level) **plus a breath layer**, w = 1 (so our breathing replaces the default idle). Fades in / out with the usual
     hold blend (no pop); walking / running keep today's behaviour. The other grounded holds (Ready, Stance, BlockReady, SetReady) also get the
     breath layer at **half** amplitude, added on top (moving or not), so a player never looks frozen. Recharge keeps its own T-055 breath.
  2. **Reuse `PoseMath.breathCurve` / `breathPose`** (T-055) with a new `Config.Anim.IdleBreath` group (all TUNE, all in TuneList "Animation"):
     `Rate` **0.25** Hz at full stamina (15 breaths/min, normal resting rate), `TiredRate` **0.5** Hz at zero stamina — rate =
     lerp(TiredRate, Rate, stamina fraction), so a player who just sprinted breathes faster and settles as stamina refills (phase-continuous:
     advance the phase by rate·dt, never recompute it from time); `Inhale` **0.4**; `WaistLift` **1.5°** (chest rises); `NeckLift` **−0.7°** (head stays
     level); `Shrug` **0.03** stud; `RootBob` **0.01**; arms hang free (no hand planting, so ShoulderComp / ElbowComp 0) — shoulder roll **+1°** outward
     at the inhale peak so the arms ride the chest.
  3. **Phase offset per character** (from the UserId or the character's name hash), so players standing together don't breathe in sync.
  4. Remote players identical (poses only; stamina fraction from the replicated stamina attribute if there is one — otherwise full-stamina rate for remotes).
- **Tests (pure):** breath curve at the idle params: period 4 s at full stamina, 2 s at zero, inhale peak at 0.4 of the cycle, continuous across a
  rate change (no phase jump when stamina changes mid-breath); idle pose feet level (soles 0.00 ± 0.03); half-amplitude layer on Ready = 0.5 × the
  idle layer.
- **Playtest / captures (only when the human isn't in Play):** stand still 8 s: side captures at inhale peak and exhale bottom; measured rate
  0.25 ± 0.02 Hz; sprint until stamina < 30 %, stop: rate ≈ 0.4–0.5 Hz settling toward 0.25 as stamina refills.

### T-060 — Net height from SPIKED: net top ≈ 2.0 × the character's height, net mesh ≈ 1.0 × (human screenshots)
- **Status:** ACCEPTED (reviewed @ 88605ec, CI green: NetHeight 10.4 / NetDepth 5.1 / CharacterHeight 5.089 (Studio 2.042 ×, mesh bottom 5.30 at head height); tools/net_audit — practice Set fixed with SetMinNetDistance 3 → 5 (+2.73), every machine / touch path clears in Studio, serve clears by construction; deep receives no longer reach the net (fine — passes go to teammates); antenna 2.5 kept. A-039: under-net = net fault, keep)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~6:00 PM PST, SPIKED at the 7 ft setting: a screenshot standing beside the net looking along it. Measured (pixel
  fits, `/root` workspace): net-top band, net-bottom band and the floor centre line under the net all converge on one vanishing point
  (324.5, 242.5) → horizon y 242.5. On a vertical through the floor line: net top **1.572**, net bottom **0.776** camera heights above the floor
  (same at two depths). Character (head top 277, feet 393, horizon 242.5): **0.771**. So **net top ≈ 2.04 × character height, net bottom ≈ 1.01 ×**
  (the mesh hangs from head height to twice it). An earlier front screenshot agrees (≈ 1.9–2.0 once its bottom band is read as the net's
  bottom, not the floor). Ours today: NetHeight 7.5 with an R15 ~5-stud character ≈ 1.45, NetDepth 3.
  The human also confirmed: running max-charge jump = 14.8 as well (no running bonus at full charge — T-057 stands).
- **Spec:**
  1. Measure our standing character height `h` (default R15 as spawned, head top − floor, accessories excluded — X-006 asks the same; one
     measurement answers both). Report it.
  2. `Config.Court.NetHeight` 7.5 → **round(2.04 × h, 0.1)** and `NetDepth` 3 → **round(1.01 × h, 0.1)** (mesh bottom ≈ head height), with
     `-- T-060 human: SPIKED net ≈ 2.04 × / mesh ≈ 1.01 × the character height (was 7.5 / 3)`. Antenna: keep `AntennaHeight` 2.5 unless it looks
     stubby next to the taller net — then scale with the net (×NetHeight / 7.5) and say so.
  3. **Net-height audit (report each):** everything that reads `Court.NetHeight` follows automatically (list them); find every constant tuned to the
     7.5 net and re-check it: practice machine heights (`Practice.*` — spike apex is net top + Jump.MaxHeight × 0.6 + 3; BlockSpikerHeight 18.8
     after T-057 must stay above the new net top + 2), Receive.ArcHeight 16 (a full receive from the back line must still clear the net top + 1 —
     report the margin), set apex, Feint NetClearance / MaxLandingDistanceFromNet, block box / `blockInNetRange` height bounds, net collision /
     NetDamping, serve flight (T-048 `buildServe` net clearance — re-run its tests; the floater must still clear the higher net from behind the
     baseline at the default power, or raise its launch and report the new numbers), camera framing. Fix the ones that break; list the rest.
  4. GDD §1 / §3.3 text: I'll update the numbers when you report `h` and the new NetHeight.
- **Tests:** a Config test: NetHeight / h within 2.04 ± 0.05 using the default R15 height constant you measured (store `h` in Config as
  `Court.CharacterHeight` with a comment, or in the test); every existing net-clearance test passes against the new height (serve, receive, feint).
- **Playtest (only when the human isn't in Play):** side capture standing at the net (compare with the SPIKED screenshot: net top ≈ 2× the
  character, mesh bottom ≈ head height); one practice receive, set, spike, block and floater serve still work over the new net.

### T-061 — Jump heights, corrected: standing full 13.000000000000039, running full 14.8 (human)
- **Status:** ACCEPTED (reviewed @ 27f8440, CI green run 263: Config literals exact, JumpMath isRunning / targetHeight / chargedLaunchHeight (name clash with launchHeight — fine), decided at release from root speed; launches 11.5279 / 13.3279 and first-step vy 65.62 / 70.68 = v0 − g/120 for both; air 0.932 / 0.983 in spec; walking 16 stays standing. Running apex 15.25 (+0.45) → **R-025** (air time says the flight is right — likely the reference height). Taps still provisional)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~5:55 PM PST: "no — the full jump running is 14.8 max charge but the full jump not running is 13". T-057 put 13.0 on
  the **tap** and 14.8 on the standing full jump; both were my misread. SPIKED (7 ft): full charge standing **13.000000000000039**, full charge
  running **14.8**. Tap values: not given yet (asked) — provisional below.
- **Spec:**
  1. Config.Jump: `MaxHeight` = **13.000000000000039** (full charge, not running — the literal), new `RunMaxHeight` = **14.8** (full charge,
     running). `MinHeight` / new `RunMinHeight` (tap) **provisional** until the human sends SPIKED's tap numbers: keep T-051's tap / full ratio
     4.8 / 11.2 → `MinHeight` **5.571** (13 × 0.42857), `RunMinHeight` **6.343** (14.8 × 0.42857), commented `-- T-061 PROVISIONAL (ratio of the
     T-051 tap), replace with SPIKED tap numbers`. All four in TuneList (Jump group).
  2. **Running = sprinting at take-off:** horizontal root speed at the moment of take-off ≥ `Jump.RunSpeedThreshold` (TUNE **20** = halfway
     between WalkSpeed 16 and SprintSpeed 24). Binary like SPIKED's (running heights vs standing heights; charge lerps Min → Max within each).
     Decide at take-off (release), not at charge start. Remove T-057's "no running bonus" comment; keep "no player-height scaling".
  3. `JumpMath` / CharacterController: `launchHeight(charge, running)`; stamina costs unchanged. Expected (g 196.2, cut 0.5, w 24.0345):
     standing full 13.0 → launch **11.5279**, v0 **67.257**, air **0.9306**; running full 14.8 → **13.3279**, **72.318**, **0.9822** (the T-057 rows).
     Provisional taps: standing 5.571 → launch **4.0989**, running 6.343 → **4.8709** (apex − 1.47211); recompute v0 / air in the test.
  4. Anything modelling an **approach** spike or block keeps using the running max (14.8): Practice spike apex (`Jump.MaxHeight × 0.6` → use
     `RunMaxHeight`, stays **19.38**), BlockSpikerHeight 18.8, RootTrustDistance 14 (sized for 14.8). List anything else that reads MaxHeight
     and say which one it should use.
  5. Animation standing rule: the approach flag (BodyAnimator `st.approach`, ≥ 12 studs/s at charge start) is separate from the running jump
     flag — leave it, but report both flags for the playtest jumps.
- **Tests:** JumpMath rows above (1e-3); `launchHeight(1, false)` → 11.5279, `(1, true)` → 13.3279, `(0, false)` → 4.0989, `(0, true)` → 4.8709;
  running decision at 19.9 → standing, 20.0 → running; `Config.Jump.MaxHeight == 13.000000000000039` exactly; integrator at 30 / 60 / 144 fps:
  standing full apex 13.0 ± 0.05, running full 14.8 ± 0.05.
- **Playtest (only when the human isn't in Play):** 2 standing full jumps (apex 13.0 ± 0.15, air 0.931 ± 0.05), 2 sprinting full jumps
  (14.8 ± 0.15, 0.982 ± 0.05), 1 tap each; take-off / landing pose within one frame of Jumping / Landed.

### T-062 — Every player the same body size (avatar scales normalized on spawn) (human)
- **Status:** ACCEPTED (reviewed @ 56fc53f, CI green: AvatarService normalizes after HasAppearanceLoaded via ApplyDescriptionAsync (ApplyDescription is deprecated — good catch), NetAvatarReady, BodyAnimator re-reads the rig; Studio: scales 1/1/1/1/0/0 in 1.23 s, **h = 5.089**, HipHeight 2.0, rig thigh 0.8219 / shin 0.9262 used from attachments. No touch gate needed. 2-player check → human). T-060 → NetHeight 10.4, NetDepth 5.1; T-063 → Width 61, Length 122; T-065 → SprintSpeed 24.4
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~6:00 PM PST: nothing should depend on height ("I don't want height based jumping or movement"); X-006 found the
  human's avatar at BodyHeightScale 1.05 / HeadScale 0.95 (5.176 studs tall). Asked: "same size for all" → **yes**.
- **Spec:**
  1. Server, on every character spawn (before the character is used for touches): normalize the avatar's **scales** to the Roblox defaults —
     `HumanoidDescription.HeightScale = 1`, `WidthScale = 1`, `DepthScale = 1`, `HeadScale = 1`, `ProportionScale = 0`, `BodyTypeScale = 0` —
     via `Humanoid:GetAppliedDescription()` → set the six → `Humanoid:ApplyDescription(desc)` (server-only; it yields — run it in its own
     task and mark the character ready after it returns). Clothing / colours / accessories / faces stay the player's own. Values in
     `Config.Avatar` (`-- T-062 human: same body size for everyone`), not magic numbers.
  2. R15 only (the game already assumes R15); if a character isn't R15, log it.
  3. BodyAnimator caches leg lengths per character at `getState` (R-020 thigh / shin from attachments): re-read them after the scale change (or
     create the state only after the character is marked ready), so legIK uses the normalized lengths (default 0.863 / 0.9725).
  4. Fact-check while doing it (create.roblox.com/docs, HumanoidDescription / Humanoid:ApplyDescription) and note anything that differs from
     this spec in STATUS.
- **Report:** the normalized standing height `h` (head top − floor, accessories excluded) — T-060 uses it (net = round(2.04 h, 0.1)).
- **Tests:** a pure helper that builds the six scale values from Config (trivial) — the real check is the playtest.
- **Playtest (only when the human isn't in Play; a read-only server probe during Play is fine for the height):** the human's character after
  spawn: the six scale values, HipHeight, head-top height; a second player (Test → Clients 2) gets the same numbers.

### T-063 — Court size from SPIKED: court width ≈ 12 × the character's height, halves square (human screenshots)
- **Status:** ACCEPTED (reviewed @ 0ebce50, CI green: Width 61 (11.99 h) / Length 122, all court-tied distances ×61/45 to 0.1, no hard-coded court numbers left; serve rows re-derived (level v0 x 130.19 = 118 studs / 1.0 s × the drag factor 1.103 seen at the old court, vy unchanged); floor 122 × 61 in Studio. Court capture vs SPIKED not obtained (screen_capture ignores camera overrides) → human look)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~6:05 PM PST, three SPIKED screenshots of the court with their 7 ft character (top-down at the attack line, from
  behind the baseline standing on it, wide oblique). Measured (pixel fits + a pinhole camera fit in my workspace):
  - Behind-the-baseline view: sidelines meet at (413, −73); baseline 395, attack line 229.5, centre line 185.5, far baseline 105.5 fit the
    "attack line at 1/3 of the half" proportions to < 1 px. Character on the baseline 55 px tall. Camera fit (unknowns f, pitch, centre,
    distances): **court width W = 11.4–12.3 × character height** for every focal length tried (the only stable quantity), and the fit also
    reproduces the net-bottom band at 1.01 h (153.48 vs 153.5 px) and net top 2.04 h → consistent with T-060.
  - Top-down view: court width = 15.2 character shoulder-widths (36 px vs 547 px at the attack line) → with ~4-stud R15 shoulders, ≈ 12–13 h.
  - Half-court length ≈ the width (square, like real volleyball 9 × 9): the attack line sits at 0.31 of the half in the top-down view.
  → **W = 12.0 h, each half square (Length = 2W)**. Ours: 45 / ~4.93 ≈ 9.1 h → SPIKED's court is ~1.3× bigger relative to the player.
- **Spec:**
  1. With T-062's normalized `h`: `Court.Width` = **round(12.0 × h)**, `Court.Length` = **2 × Width**; scale factor `s = Width / 45`
     (≈ 1.31 for h ≈ 4.93). Comment each: `-- T-063 human: SPIKED court ≈ 12 × the character height (was …)`.
  2. Scale every horizontal court-tied distance by `s` — the same list as T-040 (OutMargin; Receive Long/Short; Set Long/Short;
     Feint.MaxLandingDistanceFromNet; Dive.PopTargetX; Practice MachineNetDistance / MachineZRange / ReceiveMinNetDistance /
     SpikeSetterNetDistance / BlockMinNetDistance) **plus** what came after T-040: Serve (BaselineGap, ShortDepth / LongDepth, the serve spot),
     Spawn (R-013's SpawnFraction is a fraction — check it), camera max zoom if the whole court no longer fits, arena / OutFloor sizes.
     **Not** scaled (body mechanics): movement speeds, jump heights, Dive.Distance, hitbox sizes, spike / serve speeds, Block.MaxNetDistance.
  3. Grep for any remaining hard-coded court number and derive it from Config; report the full list with old → new values.
  4. Note for the feel: balls keep their flight times, so passes / serves travel ~1.3× faster horizontally — say so in STATUS; the human retunes in P.
- **Tests:** update every distance-dependent spec (receive full charge lands at the new LongDistance, in / out at the new lines, serve table rows
  via buildServe with the new depths, practice positions); Config test: Width / h within 12.0 ± 0.3, Length == 2 × Width.
- **Playtest (only when the human isn't in Play):** zoomed-out capture of the full court with a character on the baseline (compare with the
  human's SPIKED screenshot from behind the baseline); one practice receive / set / spike / block / serve each still sensible.

### T-064 — Tap jump heights from SPIKED: standing 7, sprinting 9 (human)
- **Status:** ACCEPTED (reviewed @ 35349ed, CI green: Config 7 / 9, launches 5.5279 / 7.5279, v0 46.574 / 54.350, air 0.7198 / 0.7990, integrator taps ± 0.05. Studio apex check rides on R-025 / A-038)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~6:02 PM PST: "a 1 frame tap jump is 7 studs and a 1 frame sprint jump is 9 studs" (SPIKED, 7 ft).
- **Spec:** `Config.Jump.MinHeight` 5.571 → **7**, `RunMinHeight` 6.343 → **9** (`-- T-064 human: SPIKED 1-frame tap, standing 7 / sprinting 9`;
  drop the PROVISIONAL comments). Full heights unchanged (13.000000000000039 / 14.8).
- **Expected (g 196.2, cut 0.5, w 24.0345, float extra 1.47211):** standing tap 7 → launch **5.5279**, v0 **46.574**, apex at 0.360 s, air **0.7198**;
  sprinting tap 9 → launch **7.5279**, v0 **54.350**, apex at 0.400 s, air **0.7990**.
- **Tests:** `chargedLaunchHeight(0, false)` 5.5279, `(0, true)` 7.5279 (1e-3); v0 / air as above; integrator taps 7.0 / 9.0 ± 0.05 (± 0.1 at 30 fps).
- **Playtest:** fold into R-025's re-measure (one standing and one sprinting 1-frame tap, measured from the standing root Y).

### T-065 — Sprint speed from SPIKED: baseline to baseline in 5 s (human)
- **Status:** ACCEPTED (with T-063 @ 0ebce50: SprintSpeed 24.4 = 122 / 5, RunSpeedThreshold 20 still between walk and sprint)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~6:10 PM PST: sprinting from one baseline to the other in SPIKED takes **5 s** (confirmed: sprint, end to end).
  With T-063's court (Length = 2 × 12 h = 24 h) that is **4.8 h studs/s** ≈ 23.7 for h ≈ 4.93 — our SprintSpeed 24 is already within ~2 %.
- **Spec:** after T-063, `Config.Movement.SprintSpeed` = **round(Court.Length / 5, 0.1)** (`-- T-065 human: SPIKED baseline to baseline
  in 5 s sprinting`). Report the value. Walk speed and stance multiplier unchanged for now (no SPIKED number yet). Check what reads SprintSpeed
  (T-061's `RunSpeedThreshold` 20 must stay between Walk 16 and the new Sprint; shuffle cadence / approach flags) and list it.
- **Tests:** Config: Length / SprintSpeed within 5.0 ± 0.05 s; Walk < RunSpeedThreshold ≤ SprintSpeed.
- **Playtest (only when the human isn't in Play):** sprint baseline to baseline: time 5.0 ± 0.1 s (stamina permitting — report if stamina runs
  out first, that's a separate SPIKED number to get).

### T-066 — Dive: fluid upper body (chest wave, arched back, chin up) and a two-handed platform with the hands together (human + research)
- **Status:** ACCEPTED (pass 2 @ e944e35: found the real live gap — RigFK was the pre-T-062 1.05 rig and pass-1 live reads were a frame early; new T062 rig in RigFK; live = offline: hands 0.05 apart through contact (both Ready and idle starts), lowest hand −0.034, slide legs −0.015…+0.033, chest +0.024; captures of contact / first touch / mid-wave / slide. Wave spacing stays 0.017 s (re-posing would be needed; accepted). First-frame step foot −0.17 = the accepted R-021 residual. Other fits on the old rig → T-075)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~6:15 PM PST: "I like how animated my legs are but my chest and upper body are very rigid … no parts of my body should
  be stagnant, all parts should be moving very fluidly from my arms to my chest; the hands are supposed to meet together in the middle; research the
  technique". Today: DiveLand and DiveSlide have **identical** Root / Waist / Neck (the trunk is frozen from 0.32 s through the slide), Waist only
  ever pitches (0 → 6 → 4 → 4 → 10 → 0, no roll / yaw), and the arms are a one-arm reach (R shoulder 165 / L 155, no adduction) so the hands stay
  shoulder-width apart.
- **Target:** ANIMATION_RESEARCH **§10.7b** (new — sources: Volleyball Canada Basic Diving, FIVB two-armed forward dive poster, SportsEdTV
  "chin up", USSC, VolleyballXL). Key points: **two-armed platform, hands together in front** from the lunge through contact, then the hands
  separate and reach the floor **first**; **chin up throughout**; landing **wave chest → stomach → hips → thighs**; **back arched** in the slide;
  **hands push back** to slide; legs as today (the human likes them — don't change the leg keys except where the wave needs the hips / thighs timing).
- **Spec:**
  1. **Arms:** replace the one-arm reach with a symmetric two-arm platform (both Shoulders, Elbows, Wrists; shoulder roll inward so the hands meet
     on the midline). Drop the ball-side mirroring of the arms (keep mirroring for the trunk lean / step leg if it exists). Hands-together check:
     distance between the two hand parts' palm points **≤ 0.3 stud** from 0.05 s to the contact key (0.25 s); then they part to ~shoulder width
     before touching the floor.
  2. **Fluid trunk:** new / refit keys per §10.7b so **Root, Waist (pitch, roll, yaw) and Neck change between every pair of consecutive keys**; add
     a chest-to-thigh **landing wave** (Root pitch / Waist pitch / hip pitch staggered with per-joint delays so the chest, stomach, hips and thighs
     reach the floor in that order, 0.03–0.06 s apart), an **arched back** in the slide (Waist −15 … −22) that slowly relaxes, small roll sway, and
     the chin up (head facing forward / slightly up the whole dive).
  3. **Continuity:** sample the dive with **smooth interpolation through the keys** (Catmull-Rom or cubic Hermite per joint, or overlapping eased
     segments) instead of hold-then-move, so velocities don't stop at each key. Use the existing Delays / Ends machinery for proximal → distal
     overlap on every segment (chest leads, arms follow, hands last), not just the lunge.
  4. Keep everything already fixed: legs on the floor (R-021: slide legs 0.00–0.05, never below −0.05), no hands below −0.05 (R-024 Fix 2), the
     R-024 hand-off (no identity frame), T-054 leg slap, §8 limits, timeline keys (contact ≈ 0.25, Push at 0.18 of the recovery).
- **Metrics (PoseMetrics / dive harness, pure where possible):**
  - **No stagnant joint:** for every upper-body joint (Root rot, Waist, Neck, both Shoulders / Elbows / Wrists), angular speed **> 5°/s on every
    frame** from 0.0 to (Duration + Recovery − 0.05) — i.e. no segment longer than one frame where a joint stands still; and no velocity jump
    larger than **600°/s between two frames** (smoothness).
  - Hands together ≤ 0.3 (0.05–0.25 s); first floor contact = a hand / forearm; then chest, stomach (LowerTorso front), hips, thighs touch in that
    order (report the times); face pitch ≥ −10° (chin up) on every frame; Waist pitch ≤ −15 at some point in the slide (arch).
- **Tests:** the metrics above on the sampled dive (60 fps, both ball sides); hands-together check fails on today's keys; R-021 / R-024 floor checks
  still pass offline (`tools/dive_floor` / `dive_handoff` model).
- **Playtest / captures (only when the human isn't in Play; hitbox visuals off):** key-input dive: side + front captures at contact (hands
  together), first floor touch, mid-wave, slide (arched back); per-frame lowest hand / leg point and the stagnant-joint report.

### T-077 — Spike: the hitting arm travels 1.5× faster (same start times) (human)
- **Status:** ACCEPTED (reviewed @ 1ab9921 / fe99110, CI green run 361: jointTimeFast re-derived — swing ends 0.09 / 0.10 / 0.1233, post-contact clock maps [end', contact + (last − contact)/speed] so SpikeFollow ≈ 0.365 at 1.5 (0.504 at 1), speed 1 falls through to jointTime exactly; contact = keys[2] so it composes with the R-034 fit; FastJoints arm only; 7 tests assert every spec'd case; live shoulder trace start 0.03 both, peak 44.8 → 62.7°/frame, contact 0.12 → 0.10)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~10:02 PM PST: "make the arm when spiking 50 percent faster — the timing is fine but the reason it looks a little
  slow is the travel time of the spiking arm". So: **when** the arm starts stays; **how long it takes to get there** shrinks to 1 / 1.5.
- **Spec (`Config.Anim.OneShots.Spike`, `PoseMath`):**
  1. New `Anim.SpikeArmSpeed = 1.5` (TUNE, TuneList → Animation, range 1–2.5, step 0.1; comment "T-077 human: hitting-arm travel ×1/speed,
     start times unchanged; 1 = the T-076 timing"). Applies to the hitting-arm chain only: **RightShoulder, RightElbow, RightWrist**. The left
     arm, trunk, pelvis and legs are unchanged.
  2. **Swing (release → contact):** each arm joint keeps its Delay and its window shrinks: `end' = delay + (end − delay) / speed`. At 1.5:
     RightShoulder 0.03 → **0.09** (was 0.12), RightElbow 0.06 → **0.10** (was 0.12), RightWrist 0.09 → **0.1233** (was 0.14). The
     proximal → distal order of the ends is kept (shoulder < elbow < wrist). Compute it from the dial; don't hard-code the new numbers.
  3. **After contact:** the arm's own clock runs ×speed from its contact time, so it reaches each later key (SpikeFollow, then the @hold
     hand-over) at `contact + (key − contact) / speed`. At dial 0 / no fit that's SpikeFollow at ≈ 0.37 instead of 0.50 (arm ends at 0.09,
     the 0.41 s to 0.50 becomes 0.27 s). Then the arm holds the live flight pose (T-076 flight blend + drift), so it keeps moving.
     **R-034 fit:** apply the speed on top of `fitKeysToAir`'s scale (the arm still lands before touchdown, just sooner).
  4. Today's `jointTime` stretches the rest of the shot over [end, last key] once a joint's first window ends, so a shorter End alone would make
     the follow-through *slower*. Implement 2 + 3 together, e.g. a pure `PoseMath.jointTimeFast(keys, t, delay, finish, contactT, speed)`, and use
     it only for the joints listed in a new `Spike.FastJoints = { RightShoulder = "Anim.SpikeArmSpeed", ... }` entry.
     Speed 1 must reproduce today's samples exactly.
- **Tests:**
  - speed 1 → identical samples to today at every 60 fps frame;
  - speed 1.5 → the right shoulder's peak angular speed in the swing is ×1.5 ± 5% and its move starts on the same frame (delay unchanged);
  - the shoulder, elbow and wrist reach SpikeAction at 0.09 / 0.10 / 0.1233 (±1 frame);
  - SpikeFollow arm pose reached at ≈ 0.37 at dial 0 with no fit;
  - no §8 clamp, and the R-018 slerp is still used (the elbow never drops below the shoulder mid-whip);
  - the T-076 §9 metric still passes (no still joint 2+ frames over a spike flight);
  - with the fit: the arm reaches SpikeFollow before touchdown for a tap spike.
- **Playtest (only when Studio is idle):** live RightShoulder transform trace through a practice spike at speed 1 and 1.5: start frame
  equal, contact pose ~2 frames earlier at 1.5. Console clean. No captures needed.

### T-080 — Hitbox accuracy: the floater serve hit sphere sits above where the hand can reach; draw the serve sphere; a hitbox-vs-body test for every touch (human)
- **Status:** **ACCEPTED 12:17 AM PST** (A-044 @ 1cc8fd1: punch on time, falling-ball-only on client / visualizer / server; contact-height refinement → A-045.1 with R-043). Was: BUILT @ 5831a02 (reviewed 11:36 PM PST) — ACCEPTED after A-044 (ServePunch key 0.033 + falling-ball-only hits; small, do it with R-042). Was: OPEN — lane A (human 11:05 PM PST: "verify the hitbox accuracy again and make sure it's working
  properly"). X-009 (Studio boundary check) goes with it.
- **Milestone:** M2 / quality
- **Why — Architect offline check (11:05 PM, `tests/RigFK` T062 rig, poses from Config, hitboxes from TouchMath, root at (0, 3, 0)), all relative
  to the root:**

  | touch | hitbox | posed body at contact | verdict |
  |---|---|---|---|
  | Receive (Stance / ReceiveContact) | tilted slab 9.2 × 1.6 × 6 at the root | forearms and hands inside (≥ 0.3 from the faces) | ✅ |
  | Set (SetReady / SetExtend) | box 4.6 × 3.2 × 3, root → +3.2 | hands and head inside | ✅ |
  | Dive (DiveFlight) | box 3.5 × 2 × 5 at (0, −1.5, −1.5) | hands, forearms, head and chest inside | ✅ |
  | Block (Block) | box 4.6 × 3 × 1.2, +1.7 → +4.7 | hands inside at +2.21 (head 0.13 below) | ✅ — top is ~2.3 above the hand tips (lenient) |
  | Spike / Feint (SpikeAction) | sphere r 5 at (0, +3, −1) | R hand at (+1.63, +2.12, −1.05): 1.86 from the centre, inside | ✅ registers — centre is on the midline, not the hand |
  | **Floater serve (ServePunch)** | **sphere r 1.5 at (0, +5, −1)** | **R hand at (+1.69, +1.98, −1.27): 3.47 from the centre** | ❌ |

  The highest any R15 hand can reach on this rig is ≈ +2.35 above the root centre (shoulder joint +0.75, joint → hand centre ≈ 1.6). The serve
  sphere spans +3.5 … +6.5, so **the ball is always hit 1–4 studs above the hand**: the punch never meets the ball. (T-048 placed the sphere
  under the toss apex, Hold +1.5 + toss 4, on the classic rig, before the T-062 rig and the T-070 poses.)
- **Spec:**
  1. **Serve sphere on the hand.**
     - New `Serve.HandRight` (studs, + = the hitting side). Set `HandUp` / `HandForward` / `HandRight` so `TouchMath.serveHand` is within
       **0.3** of the `ServePunch` right-hand centre on the T062 rig (expected ≈ +2.0 up / +1.3 forward / +1.7 right; fit it, don't copy these).
     - `HitRadius` 1.5 and `FloaterTossHeight` 4 are unchanged. The toss still peaks at +5.5, then falls ≈ 3.5 studs into the hand (≈ 0.18 s later),
       which is the real floater (hit on the way down, at full reach).
     - `serveSweep*`, ActionController's serve press and `buildServe` all use the new contact. Check the T-048 / T-070 serve tests and the
       net-crossing solve still pass. A lower contact may need a steeper launch: report the serve's net clearance before and after.
     - Add `Serve.HandUp` / `HandForward` / `HandRight` to TuneList → Serve.
  2. **Draw the serve sphere** in HitboxVisualizer (kind "Serve": a Ball part at `serveHand`, lit while the own toss is live), so it can be seen.
  3. **`tests/HitboxBody.spec.luau` (new, guards it from now on).** For each touch, at its contact pose on the T062 rig:
     - Receive (ReceiveContact): forearms inside the receive box.
     - Set (SetExtend): hands inside the set box.
     - Block (Block): hands inside the block box.
     - Dive (DiveFlight): hands inside the dive box.
     - Spike (SpikeAction) and Feint: right hand inside the spike sphere.
     - Serve (ServePunch): right hand within 0.3 of the serve sphere centre.
     - Any later pose / hitbox change that breaks one of these fails CI.
  4. **Not changed without the human (asked 11:05 PM):**
     - the spike sphere centre (midline +3 / +1 forward vs the hand at +1.6 right / +2.1 up);
     - the block box height (top ~2.3 above the hand tips).
     Both still register correctly; they are just lenient. Leave them as they are unless an answer comes in.
- **Tests:** the HitboxBody spec above; serve tests re-run; ServeSweep rows at the new centre ± (HitRadius ± 0.05).
- **Playtest:** see X-009, plus a floater serve with the hitbox visualizer on: a capture at the hit frame with the ball touching the hand (≤ 0.5
  stud gap). Console clean.

### T-079 — Harness and lint guards for the bug classes: 30 / 60 / 144 fps rows, clock-discipline lint, float32-time lint (human)
- **Status:** **ACCEPTED 2:30 AM PST** (Coder B, a837cfc): matrix identical at 30/60/144 (0 gaps), §9 flights pass at 30/144, ClockLint with per-file max counts (extra allow entries CameraController ×4 / StillpointController ×8 / TuneService ×1 confirmed: all real-time during the freeze or rate windows), float32 lint 0 hits, payload tables green; +0.8 s. Follow-ups: the inline remote validators → a later `Payloads.luau` task; `TouchMath.rewindTime(NaN)` guard folded into R-045 (Coder B).
- **Milestone:** M2 / quality
- **Why:** human, 2026-11-25 ~10:40 PM PST: "find any more bugs you think could arise, add to your mandatory checks". RUN.md step 4 now has a
  mandatory bug-class sweep (A–L). Three of the classes can be checked by machine on every commit:
- **Spec:**
  1. **Frame rate (class F):**
     - `tests/InputWindows`, `tests/AnimEdgeSim` and `tests/FlightSim` take `fps` as a parameter.
     - `InputWindows.spec` runs the whole matrix at **30, 60 and 144 fps**. Offsets stay −3…+3 frames at each rate.
     - Every cell must give the same decision as at 60 fps, or differ only where the window is defined in seconds and the frame falls outside it.
       List those cells in the test, with the reason.
     - Flight §9: no joint still for 2+ frames at 30 fps; at 144 fps, no joint still for 0.033 s or longer (the per-frame 5°/s threshold scales).
     - Report any new gap as an R-### candidate in STATUS. Don't silently loosen a row.
  2. **Clock lint (class E):** `tests/ClockLint.spec.luau` reads every `src/**/*.luau` and fails if `GetServerTimeNow`, `os.clock(`, `tick(` or
     `time(` appears outside an allow-list kept in the test, with a reason per entry. The allow-list starts with:
     - `GameClock.luau`;
     - the latency timers in `BallRenderer` (sentAt / blend start);
     - SettingsService / AvatarService / TuneService waits;
     - the ContactFeedback puff and the HitboxVisualizer pulse (cosmetic; note: they keep moving during a freeze — fine, cosmetic).
     Comments don't count.
  3. **Float32 time lint (class J):** the same test fails on `SetAttribute(` calls whose value is a `Vector3.new` / `CFrame` / `Color3`
     built from a variable named `*time*`, `*Time*`, `*until*`, `*At`, `t0`, `start`. It's a heuristic, so keep it simple and list what it
     catches.
  4. **Malformed payloads (class I):** a table test per remote handler that has a pure validator (TouchRequest, TechniqueRequest, ServeToss,
     PlayerState input, StillpointPick when it exists), with rows for: nil, a wrong type, NaN, ±inf, a huge number, a time in the future,
     a time older than MaxRewind, and an extra field. Each row expects a reject or a clamp, never an error. Remotes without a pure validator
     go on a list in STATUS for later.
- **Tests:** the above are the tests. Run time < 2 s added to `lune run tests/run`.
- **Acceptance:** all green, or every red cell turned into an R-### candidate in STATUS (with the fps and offset) instead of being loosened.

### T-078 — Spike, SPIKED-style feel: arm whip ×2.5 with no start wait, a wind-up that builds through the whole charge, tuck back on (human)
- **Status:** OPEN — **lane A, right after T-068** (human 10:25 PM PST: "make those changes once you finish the ability"). Animation pause is lifted
  for this task only.
- **Milestone:** M6 / animation
- **Why:** human SPIKED clip (2026-11-25 ~10:05 PM PST, 30 fps, back view, two spikes measured frame by frame, see §10.5 note):
  - the arm goes cocked → straight up in **≈ 1 frame (≤ 0.033 s)** and is down / forward 1–2 frames later; it starts **on the release frame**;
  - from take-off to release (≈ 0.5 s) the body **keeps leaning / twisting further** every frame — the wind-up builds with the charge, it never
    settles into a held pose;
  - **≈ 2 frames after contact the body is tucked** (knees up, chest over), stays compact ≈ 0.2 s, then the legs open and reach down for the landing.
  The human approved all three changes (arm 2.5 + no wait, building wind-up, tuck on).
- **Spec:**
  1. **Arm whip:** `Anim.SpikeArmSpeed` default 1.5 → **2.5**. TuneList range 1–2.5 → **1–3.5**. New `Spike.FastJointsScaleDelays = true`: the arm
     chain's **delays also divide by the speed**. Today they are kept, per T-077's "same start". Shoulder / elbow / wrist delays 0.03 / 0.06 / 0.09
     become 0.012 / 0.024 / 0.036 and the ends 0.048 / 0.048 / 0.056; keep shoulder ≤ elbow ≤ wrist (if two ends tie, the distal one waits for the
     next frame). Contact pose at ≈ 0.05 s, SpikeFollow arm at ≈ contact + 0.4 / 2.5. Comment: "T-078 human: SPIKED whip, delays scale too (T-077
     kept them)". Speed 1 with the flag off must still reproduce the pre-T-077 samples exactly.
  2. **Building wind-up (the SpikeCharge cocking blend):** the cocked pose no longer arrives in `SpikeCockBlend` 0.13 and holds.
     - By 0.13 it reaches **65 %** of the way from `@from` to `SpikeCocked` (`Anim.SpikeWindupFirst = 0.65`, TUNE).
     - It then keeps going **linearly** to 100 % at `Anim.SpikeWindupTime = 0.5` s after the charge started (TUNE). Linear means every
       joint moves at a constant speed with no stall, which satisfies standing rule 4.
     - **Extra depth at 100 %:** `SpikeCocked` gains a little more lean so the build reads.
       - Waist roll −8 toward the non-hitting side, Waist pitch +6 more arch.
       - Pelvis yaw −8 more (−30 → −38), shoulders yaw −8 more (−55 → −63).
       - Fit with `tools/spike_fit` so the T-076 cocked checks still pass at 65 % and at 100 %: heels ≥ 0.6 behind the hips, left arm within 6°
         of vertical, feet ≥ 1.4 apart, no §8 clamp.
     - **Release before 0.5 s:** the swing starts from wherever the build is (`@from` already does this).
     - **Charge still held after 0.5 s:** the flight drift alone keeps it moving.
     - Animation only: the charge power and timing are unchanged.
  3. **Tuck on:** `Anim.SpikeScrunch` default 0 → **1** (the T-071 tuck keys come back). Clip timing for the keys (they are not the T-071 ones):
     - SpikeScrunch reached at **contact + 0.07** (0.25 → 0.17);
     - held to **contact + 0.27** (0.35 → 0.37);
     - SpikeFollow (legs opening down) at 0.50;
     - @hold at 0.60;
     - R-034's `fitKeysToAir` still compresses them to the air left, so a tap spike lands with the legs open.
     - The hitting arm keeps its own fast clock (item 1) through the tuck.
     - Comment: "T-078 human: SPIKED tuck back on (T-076 had set 0)". The tuck pose itself (T-071 fit, hips 128 / knees −145) is unchanged.
- **Tests:**
  - arm: shoulder / elbow / wrist reach SpikeAction at 0.048 / 0.048(+1 frame) / 0.056 (±1 frame), and the shoulder moves on frame 1 after the
    release; the flag off at speed 1 reproduces the old samples exactly;
  - wind-up: 65 % at 0.13 ± 1 frame, 100 % at 0.5 ± 1 frame, no joint still for 2+ frames from the charge start to 0.6 s, and the cocked checks
    pass at 65 % and at 100 %;
  - tuck: the scrunch key time is contact + 0.07; there is no frame of feet below the floor; a tap spike (fit) has the knees ≥ 150° at touchdown;
  - the T-076 flight metric (§9) passes over a spike flight at charge 0 / 0.5 / 1.
- **Playtest (only when Studio is idle):**
  - a practice spike at a full charge and at a tap: live traces of RightShoulder, Waist and the knees;
  - a back-view capture of 6 frames (charge start, +0.25, release, contact, tuck, landing) placed beside the human's clip frames;
  - console clean.

### T-081 — Headless bot matches: thousands of simulated rallies per run, with invariant checks every frame (human)
- **Status:** **ACCEPTED 1:43 AM PST** (701a515 / a8ddc0d).
  - It runs on real shared modules with no copied Service logic.
  - 300 CI rallies (200 at 60 fps, 50 at 30, 50 at 144) take 7.7 s.
  - Every invariant has a broken-state test.
  - The 10k report ran: 210 matches, 275 s.
  - The one violation class it found is now **R-046**.
  - Numbers to look at in T-083:
    - wipes are 76 % of blocks: check the brain's block charge vs the 1-stud WipeBandHeight;
    - ace rate 21 %: check the receive reaction model;
    - dives are 62 % of receives;
    - red picks score 100 % by construction: a sanity check, not balance.
  - Was: OPEN. Lane B (no Studio); Coder A takes it after T-082 if Coder B still isn't running.
- **Milestone:** M2 / quality
- **Why:** human, 2026-11-25 11:50 PM PST, "would it help to have bots play against each other" → "yep queue it". Bots catch the bug classes in
  RUN.md step 4: stuck states (D), same-frame / re-entrancy (L), timing edges (A, F). They also produce real game data, e.g. how often a red
  Stillpoint cell scores.
- **Spec:**
  1. **`tests/MatchSim.luau` (a test / tool helper, not shipped).** A fixed-step (`fps` parameter: 30 / 60 / 144) headless match between two
     teams of N bots (N = 1…6).
     - It runs the real shared modules: `BallSim` (plan, net bounce / tape / antenna), `Trajectory`, `TouchMath` (every hitbox, builder,
       serve / spike / set / receive / block / dive velocity), `Rules` (applyTouch, pointWinner, faults, score), `Stamina`, `Zone`, `JumpMath`
       (launch / float, `timeToLand`), `DiveMath`, `FreezeClock` / `TechniqueMath` / `StillpointMath` (Stillpoint).
     - Server-side checks are re-implemented only as thin calls into those modules; any logic copied out of a Service is a smell, so move it
       into a shared pure helper first and call that.
     - Bot body = a point root with the T062 rig's root height and simple kinematics: run ≤ sprint speed 24.4, jump via JumpMath (tap /
       full, standing / running), dive via DiveMath.
  2. **Bot brain (pure, `tests/BotBrain.luau`; it can move to `src/shared/BotBrain.luau` later for T-082).**
     - Read the live trajectory's `BallSim.plan` landing point and the time it gets there. The nearest bot on the receiving side runs to
       intercept: the receive box must meet the ball on its path.
     - Touch 1 = receive toward the setter spot.
     - Touch 2 = set toward the attacker. The attacker times the jump with `JumpMath` so the spike sphere meets the ball near the apex.
     - Touch 3 = spike: aim at a random in-court point with `buildSpikeTo` where possible, otherwise along the facing.
     - Blockers jump at the net when the opposing attacker's set is in the air.
     - Dive when the intercept can't be reached on foot.
     - Serve: random floater or jump serve.
     - **Stillpoint:** 20 % of spikes, when the cooldown allows, use the map: pick a random red cell 70 % of the time and a random blue cell
       30 %.
     - **Noise:** every decision gets a seeded random timing error (−3…+3 frames) and an aim error, so edge timings get exercised.
       Everything is seeded and reproducible: print the seed on a failure.
  3. **Invariants, checked every frame; a violation fails with the seed, frame, rally log and state dump.**
     - The ball never passes through the net / antenna without a bounce.
     - At most 3 team touches; no double touch except a block; Rules agree with an independent recount.
     - Score only changes on a landing / fault; it always matches `Rules.pointWinner`.
     - No bot is stuck: charging, diving, serve-hold, freeze or buffer states last no longer than their Config maximum + 1 frame.
     - A freeze always ends within FreezeTime + 1 frame and the ball doesn't move during it.
     - Stamina stays in [0, Max] and Zone points in [0, MaxPoints].
     - The game clock never goes backwards (except the documented freeze step in R-038).
     - Every Stillpoint pick lands within 0.1 of its cell centre. Every red pick is untouched by defenders that don't move after the
       unfreeze. Every blue (block) pick vs a stationary blocker is blocked. This is the map-vs-reality check (R-042) done in bulk.
  4. **`tests/MatchSim.spec.luau`:** CI runs 200 rallies at 60 fps plus 50 each at 30 and 144 fps (fixed seeds, < 10 s total). Zero invariant
     violations.
  5. **`tools/match_report.luau`** (local only, not CI): 10 000 rallies with random seeds. It prints rally length, touches per rally, point
     reasons, side-out %, serve ace / fault %, spike kill %, block %, and Stillpoint pick → point % for red vs blue. Paste the report in
     STATUS. If any number looks off, flag it.
- **Tests:** the above. Each invariant gets one deliberately broken seed / state test to prove it fires.
- **Acceptance:** CI green with 0 violations; every violation found while building it becomes an R-### candidate in STATUS (with its seed),
  not a loosened invariant.

### T-082 — Bot players in Studio: server-driven characters that receive / set / spike / block, replacing the frozen dummies (human)
- **Status:** **ACCEPTED 4:10 AM PST 2026-11-26** (code 389d02b / 1f973f4 / f1207bf; Pass in four parts @ 1f973f4, d9d5127, d5eeb1f, 939aa3e).
  - (a) you vs 3 bots, real input (InputInject + CameraLook autopilot, 225 s, 24 rallies): 11 / 11 receives accepted, 0 rejections, console clean.
  - (b) Stillpoint vs a rising bot blocker: R-048's 10 / 10 edge picks (also at lag 0.1). Bots use Stillpoint: 3 bot freezes landed on the picked cell.
  - (c) bot despawn mid-freeze + human reset mid-bot-freeze: held, no drift, clean exits; lag 0.1 bot freeze OK. R-044: 10 / 10 human-first contests.
  - **Carried over, not blocking:** the 0–24 balance → A-047 (fair teams + `Bot.PracticeDifficulty`, in T-083 in-game); the practice label →
    A-047's last bullet, exact fix in **R-052**; bot set / spike / block animation captures (only a bump-stance capture so far) → T-083's Studio
    runs; R-046's X-009 jumping-blocker rows (Coder A claimed 4:02 AM).
- **Was:** OPEN — lane A, right after R-042 + A-044 (before X-009). Includes R-044 (bots go through a virtual-latency queue — no zero-latency advantage on contested balls).
- **Milestone:** M5 / techniques + practice
- **Why:** human, 2026-11-25 11:50 PM PST, approved. Three uses:
  - Stillpoint can be tested against blockers that **really jump** (R-042's moving-defender case, which anchored dummies can't show).
  - Coder A can test "another player is affected" cases (standing rule 5 / class H) without the human running 2 players. This covers the
    server and how other characters look on your screen. A real 2-client run is still needed now and then.
  - It's a practice opponent the game needs anyway.
- **Spec:**
  1. **`BotService` (server).**
     - Spawns R15 characters with the normalized Avatar body (T-062) on side B (count from a practice option: 1 / 3 / 6). Server-owned
       physics.
     - The Humanoid moves via `MoveTo` / velocity and jumps via the same JumpMath launch as players.
     - Bots appear in TouchService / Rules **as players do**. A small `Actor` interface (root, team, airborne, blocking, diving, stamina,
       Zone) is implemented by both players and bots. TouchService's checks take an Actor, so a bot's touch goes through the **same**
       hitbox, rules and builders, with no special path. Remove DummyService's private block sweep: the blocker bot blocks through the real
       TouchService block path.
     - Bots' poses use BodyAnimator via the same replicated attributes players use (NetPose / NetAnimShot / NetBlocking …), so they animate
       like players.
  2. **Brain:** the T-081 `BotBrain` moved to `src/shared/BotBrain.luau` (pure, shared by both), driven by the server's GameClock. Bots
     freeze with everyone during Stillpoint (anchored + held like players, R-039 paths).
  3. **Practice menu:**
     - key 4 cycles Dummies (static, as today) → Bots 1 → Bots 3 → Bots 6 → Off;
     - the label shows the mode;
     - in Bots mode the practice ball machine stops and the bots rally with you: they serve and play every ball that comes to their side.
  4. **Debug bridge:** `NetDebug.BotDebug(op, args)` for Coder A's Studio runs (force a blocker jump at time t, place a bot, set its
     velocity).
- **Added 2:33 AM PST (human: "the bots can use the ability as well"): in-game bots use Stillpoint.**
  - The same path as a player: a `TechniqueRequest` (slot 1, at the bot's decision time, through the R-044 virtual-latency queue) while
    spiking with the ball in reach. The server's checks are unchanged: cooldown, airborne, in range, not frozen.
  - On the freeze, the bot builds the **same** `StillpointMath.coverage` map the client draws (same defenders, same Zone multipliers) and
    sends a `StillpointPick` through the queue.
  - At max difficulty it picks the red cell with the largest defender margin. At lower difficulty, a random red cell, and sometimes a
    blue one (T-081's 70 / 30).
  - The pick goes out after a "think" delay of 0.4–1.2 s (TUNE `Bot.StillpointThink`), so the human sees the frozen world and the gray
    screen for a moment, not a 1-frame freeze.
  - Use rule (T-083 refines it): when off cooldown and the best non-Stillpoint attack's margin is small, or 20 % of attacks until T-083
    lands.
  - **Bots always use the real cooldown (90 s), even in practice.** The 3 s practice cooldown is for the human testing, so bots don't
    spam freezes.
  - A human hit by a bot's Stillpoint sees the gray freeze but no map (only the hitter sees it). That's correct per GDD 3.12b.
  - Tests: the bot pick = the max-margin red cell on a hand-built map; the pick is sent through BotLatency; the cooldown rule (practice
    on → bots still 90 s).
  - Studio Pass: in Bots3, a bot freezes on its own; you see the gray screen; the ball lands on the bot's chosen cell; the log shows the
    pick and the cell margin.
- **Tests:** BotBrain tables (intercept point, jump timing vs JumpMath apex, block timing), Actor interface tests (a bot's receive /
  block decided by the same functions as a player's — table with identical inputs → identical results).
- **Playtest (Studio, lane A; standing rule 5 lag run included):**
  - **(a) Rally:** you vs 3 bots for 2 minutes. Report rallies played, touches, errors, and console lines.
  - **(b) Stillpoint vs a jumping blocker bot:** freeze when the blocker is rising (debug bridge timing). Pick 5 cells the map shows blue
    because of the predicted (moved) block box and 5 red ones next to them. Every blue one is blocked and every red one lands. This is
    R-042's Pass with real motion.
  - **(c) Other characters:** a bot resets mid-freeze → it stays held (R-039). Bots' animations on your screen during receive / set / spike
    / block (captures).
  - Console clean.

### T-083 — 6v6 team AI at max difficulty: positions, rotation, roles, ball calling, block / dig choice (human)
- **Status:** **SIM SIDE ACCEPTED 3:40 AM PST** (Coder B, 16adc5b); R-049 / R-050 / intercept-time botPick done 4:15 (088244d). **IN-GAME WIRING ACCEPTED 5:12 AM PST @ 75a67ed (Coder A)** — owed: real-input bump-stance hand-off row, lag 0.1 run; follow-ups R-055 (block parity), R-056 (2nd human), R-053 / R-054 (B). A-048 held until R-054 step 1.
  - It adds BotTeam: rotation, a 5-passer W, ball calling with costs, set choice, block read + timing, the attack by intercept margin, the
    seam serve, and the Difficulty knob.
  - 6v6 at max difficulty: 100 rallies in CI, 2000 in the report, 0 violations.
  - The numbers are now sane:
    - wipes went from 84 % of blocks to 8 %;
    - outs from 21 % to 3 %;
    - side-out is 57 %, kills 37 %, blocked 30 %.
  - It also fixed a FreezeClock 1-ulp backwards-step bug.
  - **Still owed:**
    - **R-049** (live jump tuning; not mentioned in STATUS), Coder B next;
    - the Stillpoint `botPick` scored by intercept time like the attack cells (the 3:28 note), Coder B;
    - **R-050** map safety margin, Coder B;
    - the Studio part (6v6 bots in Studio, formations captured), Coder A.
- **Milestone:** M7 / AI
- **Why:** human, 2026-11-26 12:30 AM PST: "do max difficulty and for testing purposes let's use the 6v6 and record the outcome and actions of
  the game … with all that info we will make a bot capable of being a godlike player". Long-term goal: an AI that you, or you and a friend,
  can play against or alongside.
- **Hard rule (no cheating, ever):** bots go through exactly the same Actor / TouchService / Rules / Stamina / Zone / cooldown checks as a
  human (T-082). "Max difficulty" means **no added error**: reaction 0 extra frames, aim error 0, perfect timing *within* the rules. It
  never means bigger hitboxes or extra speed.
  - The bot reads only what a player could see: the drawn trajectory, the other characters' roots / poses / replicated attributes.
  - It never reads another team's hidden intent, e.g. a spike charge not yet released.
- **Spec (`src/shared/BotBrain.luau`, extends T-081 / T-082):**
  1. **Team model:**
     - 6 slots with court positions 1–6 and rotation after each side-out (Rules).
     - Roles: setter, opposite, 2 outside, 2 middle; the libero is optional, off for now.
     - Base positions per phase: serve receive (W formation), defence (perimeter), transition, cover the attacker.
     - All numbers live in `Config.Bot.Formations` (studs, side-relative).
  2. **Ball calling:** for every incoming ball compute each bot's earliest legal intercept time (run / jump / dive kinematics, the same as
     T-081). The fastest takes it. Ties go to role priority (setter never takes the first ball if another can). One owner per ball, stable
     (no switching after the owner is set unless the owner can't make it). Others move to their next-phase positions.
  3. **Decisions:**
     - Receive → the setter's target.
     - Set: pick the hitter with the weakest predicted block (count blockers who can reach the net in time); quick / high / back set.
     - Attack:
       - Choose the Spike target with `StillpointMath`-style coverage. Score every in-court cell by "can a defender reach it in time" using the
         same intercept model (a coverage map without the freeze).
       - Hit the best open cell at max power, or tip (feint) when the block is closed and the court is deep.
       - Use **Stillpoint** when the cooldown allows and the best open cell's margin is small.
     - Block: commit-block on the predicted hitter, timed so the box peaks at the ball's net crossing (JumpMath). Read-block when unsure.
     - Dig: move to the predicted landing; dive if it can't be reached on foot.
     - Serve: jump serve aimed at the weakest receiver's seam (the cell farthest from every receiver's intercept).
     - Stamina / Zone: sprint only when needed; activate Zone at full points before the team's attack.
  4. **Difficulty knob (for later play):** `Bot.Difficulty` 0–1 scales the added reaction delay and the aim / timing noise down to 0 at 1.
     The default for tests is **1 (max)**. Lower values reuse T-081's noise so humans get beatable bots later.
- **Adopted from an outside review the human brought in (12:45 AM PST); the Architect checked each point against our code:**
  - **Ball calling cost:** use time to reach a *legal contact* (the real receive / set / dive hitbox reaching the ball's path, via
    TouchMath), not distance to the landing spot. A dive adds +0.25 s and a sprint that empties stamina adds +0.1 s, so a clean standing
    pass wins.
  - **Touch-1 priority:** outside / opposite / middle before the setter.
  - **Touch-2 priority:** the setter gets absolute priority unless its intercept is later than the ball's arrival at set height. In that
    case it's "out of system": the nearest non-setter takes touch 2 with a high set.
  - **Owner override:** the owner may hand off once, only if its time-to-reach > the ball's remaining time + 0.05 s.
  - **Set choice by expected value:** for each hitter (outside pin, opposite pin, middle quick, back-row pipe):
    - readiness: in its approach zone with ≥ 0.6 s to a full-charge jump;
    - blocker travel time: the opposing middle's intercept to that hitter's net point; pins sit at Z = ±(Court.halfWidth − 2), *not* ±12
      as the review assumed;
    - pass quality: a pass landing > 6 studs from the setter target forbids the middle quick and favours a high outside set.
  - **Block timing:** hands peak when the ball crosses the net plane. `t_jump = t_contact_pred + d_net / spikeSpeed − t_rise`, where:
    - `t_contact_pred` is predicted from what a player can see: the hitter's jump start + JumpMath time to apex (never the hidden spike
      charge);
    - `t_rise` comes from JumpMath for the blocker's charge.
    - At difficulty 1, the middle reads: it moves laterally only once the set's trajectory is visible (the frame after the setter
      touches).
- **Added 3:28 AM PST (from T-082's bot-Stillpoint run):** `StillpointMath.botPick` scores cells by **flat distance** to the nearest
  covered cell / defender, so max difficulty always picks a far corner when the court is open (predictable).
  - In T-083, score Stillpoint cells (and normal attack cells) by the **defenders' intercept time** minus the ball's flight time to the
    cell: the same time-to-intercept model as ball calling.
  - At max difficulty, choose the best cell. If several are within 0.05 s of it, choose among them by seed, so the pick isn't always the
    same corner.
  - Keep `botPick`'s signature, so BotService doesn't change.
- **Tests:**
  - formation positions for each rotation;
  - ball calling (2 bots equidistant → role priority; owner never switches while it can still make it);
  - set choice vs a block count;
  - block timing peak = net crossing ± 1 frame;
  - attack target = the max-margin cell on a hand-built defence;
  - a 6v6 headless match at max difficulty runs 100 rallies with 0 invariant violations (T-081 invariants).
- **Studio Pass (after T-082):** 6 bots vs 6 bots for 3 minutes (you spectating), and you + 5 bots vs 6 bots. Report rally length, errors
  and console lines, plus a capture of the serve-receive formation.

### T-084 — Match recording: every 6v6 game saved as a replayable log of actions and outcomes (human)
- **Status:** **SIM PART ACCEPTED 4:58 AM PST @ fdfdecc (Coder B)** — MatchLog v1 (deterministic JSONL, exact decode, Config hash), recording in MatchSim, replay stops at the first diverging event, CI 6v6 record + replay 2.8 s / 0 mismatches, 30 / 60 / 144 fps 0 mismatches, 20 max-difficulty set matches replay clean, CI uploads failing logs; match_stats report in STATUS (flags → R-053 / R-054). Recorded decisions are *checked*, not injected (they come from the seeded brain) — fine for bots; human `input` injection comes with the Studio recorder. **Spec 3 DONE @ 869a198 (Coder A, reviewed 9:54 AM):** RecorderService + `NetDebug.RecorderDump()`; first Studio log (33 rallies) read by match_stats. **T-084 now fully done.** Contested-touch stat → R-053.
- **Milestone:** M7 / AI + testing
- **Why:** human 12:30 AM: "record the outcome and actions of the game for the purpose of testing". It has two uses:
  - **testing:** any bug a match hits can be replayed exactly, frame for frame;
  - **data:** the material for the self-play / learning step (T-085).
- **Spec:**
  1. **Format: `MatchLog` v1, JSON Lines, one event per line.**
     - **Header:** version, git sha, Config hash, seed, fps, teams / roles / difficulty, rig.
     - **Events:** `frame`, `t` (game time), and one of:
       - `decision {bot, action, params}`: move target, jump charge, press / release, aim, Stillpoint pick;
       - `input {player, action, down}` for humans;
       - `touch {who, kind, contact, v0, power, accepted / reason}`;
       - `freeze` / `unfreeze`;
       - `land {pos, in / out / antenna}`;
       - `point {team, reason}`;
       - `rotation`;
       - `invariant_fail {name, dump}`.
     - Per-frame positions are **not** stored; they come back from the replay. Optionally, every 30 frames a `snap` of roots + ball, used to
       check the replay.
  2. **Headless (`tests/MatchSim`):** `--record <path>` writes the log. **`tools/match_replay.luau <log>`** re-runs it from the header +
     inputs / decisions and asserts that every `touch` / `land` / `point` / `snap` matches (determinism check). A failing CI match
     auto-writes its log to `.cache/matchlogs/` (gitignored); CI uploads it as an artifact.
  3. **Studio (`RecorderService`, server):** while practice Bots mode or a match runs, it records the same events (server-side truth:
     accepted touches, rejections, freezes, points, bot decisions, human touch requests).
     - `NetDebug.RecorderDump()` returns the log, so Coder A can save it to `.cache/matchlogs/studio-<time>.jsonl` via MCP.
     - No DataStore and no network traffic; Studio / practice only (`Config.Debug.RecordMatches`).
  4. **`tools/match_stats.luau <logs…>`:** the summary the human reads. Per match and in total:
     - rally length, points by reason, side-out %, serve ace / error %, attack kill / error / blocked %;
     - Stillpoint uses → point %; dig %; block touch %;
     - **every rejected touch with its reason** (a testing signal: rejections at max difficulty point at timing gaps or hitbox issues).
- **Tests:** the log round-trips (write → parse → equal); a 50-rally recorded sim replays with 0 mismatches at 30 / 60 / 144 fps; a deliberately
  altered log (one touch power changed) is caught by the replay.
- **Acceptance:** CI records + replays one 6v6 match per run (< 5 s). STATUS shows `match_stats` for 20 max-difficulty 6v6 matches, with
  anything odd flagged as R-### candidates.

### T-085 — Self-play improvement toward a "godlike" bot: tune by playing itself, then (optionally) a learned policy (human)
- **(8:30 PM Nov 28) The machinery moves to T-108 (lane C, now):** drills, CMA-ES, CRN, league. T-085 keeps the tuning run and adoption, after the bot list.
- **3:45 PM preconditions + guardrails (independent sim / AI reviews; binding):**
  - **Preconditions:** R-066, T-098 (one driver), R-063 + R-069 (structural planning fixes). Tuning can't make an infeasible plan feasible; it would paper over it by inflating other parameters.
  - **Common random numbers:** split `sim.rng` into one stream per purpose (serve, aim draw, read noise, timing noise…), reseeded per rally. Then a candidate and the champion play the same rallies, and comparisons are paired.
  - **Score over randomised conditions:** clock phase, dt jitter, frame rate (30 / 60 / 144) and latency on. Disqualify a parameter set whose metrics move across phases by more than the bar.
  - **Re-test the champion on held-out seeds** before adopting it (best-of-16 inflates its score).
  - **Use point-level outcomes with a sequential test.** Unpaired, a 2-point win-rate gap needs ~225 matches per arm.
  - **Prefer CMA-ES over a few parameters** to a GA (fewer evaluations), if B agrees after a pilot.
  - **Before adoption:** a Studio decision-parity check (T-098 step 5), and compare exploit indicators vs the baseline: margin histograms, pre-dive dig %, contact-time spread.
- **Status:** OPEN — **stage 1 lane B, queued after T-094 + T-095 + T-092** (human 1:24 PM: "how are we going to improve this reward system… try more things"). Stage 2 needs the human's go-ahead (compute / time).
- **Updates (1:28 PM PST):**
  - **Evaluation runs on T-095's parallel runner.** Each generation plays its round-robin across all cores (or the cloud workflow if the
    human allows it), so 16 param sets × several matches is practical.
  - **New hard penalty in BotReward: a T-094 missed reachable ball, −0.3 to the team.** It sits next to the faults: a reachable ball
    that hits the floor is the "should have dug that" the human sees. The `miss` reasons go in the champion report.
  - **The params now include T-090's numbers:** ReadTemperature, AimTemperature, PreDiveMinP, CommitMinP, Backup* and Read.* depths.
  - **Guard:** a champion must not raise missed-reachable or rejected touches vs the hand-tuned brain. If it does, it is disqualified,
    the same as invariant failures.
- **Milestone:** M7 / AI
- **Why:** human 12:30 AM: "with all that info we will make a bot capable of being a godlike player".
- **Stage 1: self-play tuning (no machine learning):**
  - Every brain number goes into a `BotParams` table: formation offsets, call priorities, the set-choice weights, the attack cell-scoring
    weights, the Stillpoint use threshold, serve-target weights, block commit / read thresholds, and when to sprint / Zone.
  - **`tools/bot_evolve.luau`:** a population of 16 param sets plays round-robin headless 6v6 at max difficulty (recorded, T-084). Keep the
    top 4, mutate, repeat for N generations (seeded, resumable from `.cache/evolve/`).
  - Fitness = point differential with a sanity floor: a set that produces invariant failures or rejected touches is disqualified, because
    "good" must never mean "exploits a bug". Each such case becomes an R-### candidate.
  - Output: `Config.Bot.Params.Max` = the champion, plus a report:
    - win rate of the champion vs the T-083 hand-tuned brain over 200 matches;
    - its stats (T-084);
    - 3 recorded "highlight" rallies.
  - Acceptance: the champion beats the hand-tuned brain ≥ 70 % over 200 matches, with 0 invariant failures.
- **Reward system (human 12:40 AM: "if you think a reward system would help the AI make decisions, do that") — `src/shared/BotReward.luau`
  (pure), used by stage 1's fitness, stage 2's training, and the T-084 logs:**
  - **Primary:** point won **+1**, point lost **−1**. The match result decides everything in the end, and the shaped terms below only speed
    up learning.
  - **Shaped (small; the sum over a rally is capped at ±0.5 so it can never outweigh a point). (3:45 PM correction: these are event bonuses, **not** potential-based, so they *can* change the best play. Keep them small and capped, and check that the champion's point win rate rises, not just its shaped score.):**
    - pass quality: the receive lands within 3 studs of the setter target (+0.1), scaled by distance;
    - set quality: the hitter can reach the ball at the apex of a full jump (+0.1);
    - attack: the target cell's predicted defender margin (the T-083 cell score), +0.15 max;
    - kill / ace (+0.2), block touch (+0.1), dig of a spike (+0.15);
    - Stillpoint used and scored (+0.1).
  - **Penalties:**
    - faults: four touches / double / net / foot fault / out (−0.3);
    - wasted Zone or Stillpoint (−0.05);
    - sprinting at zero stamina (−0.02).
  - **Hard penalties ("good must never mean exploiting a bug"):**
    - any rejected touch (−0.5), invariant failure (−10, the match stops), a touch that only the server's latency tolerance accepted (−0.5).
    - Each such event is also written to an R-### candidate list.
  - **Logged:** T-084 writes a `reward {team, bot, term, value}` event for every term, so `match_stats` can show which decisions win points
    (per-action reward averages by role).
  - **Watch for reward hacking:** if a champion's shaped total goes up while its point differential doesn't, flag it in STATUS. That
    means it found a way to farm the shaping. Cut that term.
  - **Tests:** table per term; the rally cap; potential-based check (a "do nothing" rally sums to 0 shaped); a hand-built farming case
    (repeated safe passes with no attack) can't beat a rally won.
- **FINAL reward table (12:50 AM, supersedes the values above; mirrored in the human's bot-plan doc):** team-shared, once per possession — point ±1; pass within 4 studs of the setter target +0.08; set followed by a teammate's spike in 0.8–1.3 s +0.08; attack to an unblocked angle or forcing a dive +0.12; block touch +0.05; dig of a spike that stays playable +0.08; gameplay fault −0.3; wasted Zone / Stillpoint −0.05; no kill / ace bonus; shaped cap ±0.5 per rally, potential-based; engine-bug events (rejected / tolerance-only touch, invariant failure) = discard the episode + log a bug (stage 1: disqualify).
- **Reward changes adopted from the outside review (12:45 AM):**
  - **Team-shared rewards:** every bot on a team gets the same reward (the point ±1 plus shared possession bonuses). Individual touch
    rewards would teach ball-hogging.
  - **Bonuses count once per possession:**
    - pass +0.08 only if it lands within 4 studs of the setter target;
    - set +0.08 only if a teammate's spike follows within 0.8–1.3 s;
    - attack +0.12 for an unblocked angle or forcing a dive.
    - The kill bonus is dropped (the point already pays for it).
  - **Engine-bug events are not part of the learning signal:** a rejected touch, a tolerance-only touch or an invariant failure
    **ends and discards the episode** and is logged as a bug. A bot learns nothing from an engine bug, so it can't learn to dodge physics
    edge cases we want exposed. −0.3 stays only for real gameplay faults. Stage 1 keeps disqualification.
- **Stage 2 design notes adopted (12:45 AM), to be written into the stage-2 plan before starting:**
  - **Observations:** ego-centric, with X mirrored so the own court is always −X. Per bot, about 75 floats:
    - self: position, velocity, stamina, pose state;
    - ball: position, velocity, and BallSim.plan landing / net crossing with time-to-arrive;
    - rally: team touch count, last toucher, role, ball-call owner flag;
    - 11 other players: relative position, velocity, pose state.
    - Only player-visible information goes in (see the fairness rules).
  - **Actions:** multi-discrete, mapped onto the same InputLogic inputs a human produces. Move dir 9 × trigger 5 (none / jump-spike /
    receive / set / dive) × aim bin 5–7 × charge 3. This way bots and humans share the same input timing rules.
  - **Training:** MAPPO with centralized training and decentralized execution (the critic sees the global state, the actor only its
    observation). First a behaviour-cloning warm start on 50 000 stage-1 champion rallies. Then a league: 50% current self-play, 30% past
    checkpoints, 20% stage-1 champion + rule bots at difficulty 0.3–1.0.
  - **Architect's correction on the inference budget:** a 75→128→64→~20 MLP is about 19k multiply-adds per bot, about 230k per frame
    for 12 bots at 60 Hz. That's several ms in Luau, too slow. Run the policy at **10–15 Hz** (actions held between decisions, reflexes
    such as the touch press still per frame through InputLogic) and/or a 64→32 network. **Target: ≤ 0.5 ms per server frame on average
    for 12 bots.** Measure it in Studio before training anything big.
- **Stage 2: learned policy (later, ask the human first):** imitation from the champion's recorded matches, then reinforcement learning by
  self-play.
  - This means training in Python outside Roblox on a port of the headless sim; the sim must match the Luau one, checked by replaying
    T-084 logs in both.
  - The result is a small network (≤ a few thousand weights) exported as a Luau table and run on the server for each bot.
  - It's still bound by the same rules: same observations, same Actor checks.
  - Write the stage-2 plan and the compute estimate for the human before starting.

### T-086 — Replays, part 1: record every round frame by frame on the server; ReplayTrack format; send it to a client (human)
- **Status:** **STEP 1 (spec 1 + 2 + Config) ACCEPTED 10:21 AM PST @ 1d00902 (Coder B)** — ReplayTrack (bounds-checked read, fuzzed malformed buffers, split / join in any order), ReplayClock (freezes at real time), sim-fidelity rows at 30 / 60 / 144 fps (roots within quantisation, ball within 1e-4), 0.09 ms/frame avg / p99 ≤ 0.23 ms, 12.3 KB/s at 60 fps. **STEP 2 (spec 3 + 4) ACCEPTED IN CODE 10:35 AM PST @ 55c9f46 (Coder B)** — ReplayStore (caps, pinned-while-sending, paced chunks, token bucket, validators), ReplayRecorder, ReplayService glue (rounds share roundId with MatchLog, sampled after BotService moves, NetInReplay rejects touches / tosses, holds the serve only when every player is in a replay, exits on respawn / leave / mode change), malformed-payload rows; os.clock allow-listed for the budget only. **Nit FIXED @ 29f5b5b (verified 10:53):** the player rig template is built after a yield (`CreateHumanoidModelFromDescription` in task.spawn); if the player left / the last round using it was evicted meanwhile, it is parented anyway and never freed → after the yield re-check `liveUses(key) or store refcount > 0` before parenting, else Destroy. **Owed:** the Studio Pass (lane A, with T-087). T-087 (lane A) builds on it.
- **Milestone:** M7 / AI + testing (also a player feature)
- **Why:** human 2026-11-26 ~7:20 AM PST: "when recording a game I can replay it in a replay menu and the bots will re-enact that exact round frame perfectly".
  Human answers: **kept for this session only**, **free camera**, **only the viewer sees it**. GDD §3.14.
- **Design decision (binding): play back recorded state, don't re-simulate.** T-084's MatchLog replays exactly only *headless*, because the sim is
  deterministic. In Studio the humans move with Humanoid physics, and network arrival times vary, so a re-simulation drifts within a few frames.
  So the server records what it *saw* on every Heartbeat, and the replay shows exactly that, one recorded frame per replay frame. "Bots re-enact"
  means kinematic stand-in rigs built like BotService's bodies (anchored root, Motor6D joints). The human players get rigs too, wearing their
  look. MatchLog stays the testing log; the replay track is a separate per-frame visual record. Both share the same `roundId`.
- **Spec:**
  1. **`src/shared/ReplayTrack.luau` (pure, `--!strict`): the format, one `buffer` per round.**
     - **Header:** version, roundId, mode, score before / after, winner, ending (kill / ace / error / block / out / net / … from the point
       reason), real duration, frame count, and the actor table (`actorIndex → {key, name, team, isBot, rigTemplate}`).
     - **Per frame k (one per server Heartbeat while the round records):**
       - `realT` and `gameT`, both f64. Game time stands still during a Stillpoint freeze while real time keeps going; the timeline uses
         real time, everything that animates uses game time.
       - For every actor: root position as 3 × i16 at 1/200 stud, relative to the court centre (±163 studs). A position out of range is clamped,
         sets a flag and is counted in the header. Root rotation as a quaternion, 4 × i16 normalised. Flags u8: present, airborne, dive, out-of-range.
       - The server's ball position, 3 × i16, used only as the check track.
     - **Events, each stamped with a frame index:**
       - every change of a `Net*` attribute on each actor's attribute holder **and** character (`Actor` helpers; type-tagged nil / bool /
         number / string / Vector3);
       - every `BallTrajectory` payload exactly as fired (MatchLog's deterministic encoder);
       - `Freeze` / unfreeze payloads, the Stillpoint pick cell, touches (who / kind / contact point, for the timeline markers), score changes;
       - actor present / despawn (an actor who leaves mid-round disappears at that frame).
     - API: `ReplayTrack.writer(header)` → `:frame(...)`, `:event(...)`, `:finish() → buffer`; `ReplayTrack.read(buffer) → Track` with
       `track:sample(actorIndex, k)`, `track:eventsIn(k0, k1)`, `track:frameAtReal(t)`; `ReplayTrack.split(buffer, chunkBytes)` /
       `ReplayTrack.join(chunks)`, which errors on a missing or duplicated chunk and accepts chunks in any order.
     - Caps: `Config.Replay.MaxRoundSeconds 120`. A longer round is cut off there and flagged `truncated`.
  2. **`src/shared/ReplayClock.luau` (pure): the playback clock.**
     - state `{k, frac, speed, playing}`; `advance(dt)`; `step(±1)`; `scrubToReal(t)`; `toNextTouch` / `toPrevTouch`.
     - It returns the frame pair + blend used to interpolate between frames: lerp positions, slerp rotations, lerp gameT.
     - Rules: when paused or stepping, `frac = 0`, so a stepped frame shows the recorded sample exactly. It clamps at both ends and plays freezes at
       real time. Speeds are `Config.Replay.Speeds {0.25, 0.5, 1, 2}`.
  3. **`ReplayService` (server):**
     - **What and when:** record in practice / Bots modes when `Config.Replay.Enabled` is true. A round starts at the serve (giveServe /
       rally start, the same boundary RecorderService / MatchLog use, same `roundId`) and ends at the point + `Config.Replay.TailSeconds 1.5`.
       Sample on `RunService.Heartbeat` **after** BotService moves its bodies (connect order / priority stated in a comment).
     - **Rig templates:** the first time an actor appears, build a template in `ReplicatedStorage.ReplayRigs/<actorKey>` (bots: a clone of the
       bot rig; humans: `Players:CreateHumanoidModelFromDescription` with the player's normalised T-062 description on the **server**, because
       description APIs can't build a rig on the client). Every part has CanCollide / CanQuery / CanTouch false, and there are no scripts. Templates
       are destroyed when no stored round uses them.
     - **Store:** keep the last `Config.Replay.MaxRounds 50` rounds in server memory, total ≤ `Config.Replay.MaxBytes 16 MB`, evicting the oldest
       first. A round that is being sent is not evicted until its transfer ends.
     - **Remotes (Net.luau):**
       - `ReplayList` (C→S request, S→C list of headers);
       - `ReplayFetch` (C→S `{roundId}`; S→C chunks `{roundId, index, count, data: buffer}`, paced at
         `Config.Replay.SendBytesPerSecond 48000` in `Config.Replay.ChunkBytes 16384` chunks; one fetch in flight per player; chunks go out in frame
         order, so T-087 can start playing when 2 s are buffered);
       - `ReplayState` (C→S `{open: boolean}` → sets `NetInReplay` on the Player).
       - Every handler type-checks (roundId an integer that exists, open a boolean), rate-limits (`Config.Replay.RequestsPerSecond 2`) and
         ignores everything else.
     - **While `NetInReplay` is set:**
       - TouchService rejects the player's touches with reason `in_replay` (and ServeService their tosses);
       - in Bots mode, BotService holds the next serve while every human in the mode is in a replay; the current rally plays out;
       - exits clear the flag: respawn, leave, practice mode change.
  4. **Budget:** sampling + encoding ≤ 0.3 ms per server frame with 12 actors (measure with `os.clock` around the sampler in a sim run; put the
     number in STATUS). Size: 12 actors × 60 Hz × ~15 B ≈ 11 KB/s plus events, so a 30 s round is about 330 KB. Report real sizes.
  5. **Tune / Config:** every `Config.Replay.*` above goes in Config, and the interactive ones (speeds aside) in TuneList.
- **Tests (lune):**
  - **ReplayTrack:** write → read round trip with quantisation ≤ 0.0025 stud and rotation ≤ 0.05°. Also: out-of-range clamp + flag, every
    attribute value type, split / join with shuffled chunks plus missing and duplicate chunk errors, truncation at MaxRoundSeconds, a malformed
    buffer → error and not a crash.
  - **ReplayClock:** a table of advance / step / scrub across a 2 s freeze (gameT flat, realT moving), both ends, every speed, next / previous touch.
  - **Sim fidelity:** record a MatchSim 6v6 round into a ReplayTrack at 30 / 60 / 144 fps. At every frame, the sampled roots match the sim within
    quantisation, and the ball rebuilt from the recorded trajectories (`Trajectory`, at gameT) matches the sim ball within 1e-4. This is the
    "frame perfect" proof for the format.
  - **ReplayService handlers:** malformed-payload rows (wrong types, NaN, unknown roundId, flood), plus eviction, both alone and while a transfer
    is in flight.
- **Acceptance:** all tests are in CI. STATUS has the sampler time and round sizes, plus one Studio-free run of the service against fake actors
  (lune with stubs) showing a round recorded, listed, fetched and joined byte-equal.

### T-087 — Replays, part 2: replay menu, stand-in rigs, free camera, exact playback in Studio (human)
- **Status:** **2 s BUFFERED START ACCEPTED 2:25 PM PST Nov 28** (A, d13508c; CI run 46196437061 was running at review, 956 local passes). This was T-087's last spec item. ReplayTrack v2 puts events before frames, and a stream reader grows `frames` in place. The growing ball cache, checkpoints and markers each equal the complete-track result. The clock holds at the partial end. Out-of-order chunks wait, and a stall or a corrupt chunk mid-play takes the existing exits. Studio: starts **0.45–0.79 s** after the click (the full download took 2.97 s). Poses with 187 of 678 frames in are identical to the complete track (0 diff over 585 joints). A freeze past the first buffer matches the server. **Row 6 solo part ✅ 6:02 PM** (A, c54207d): in_replay 10/10 at lag 0 and 0.1, no gameplay key reaches the server, the serve is held 30 s while the only player watches and resumes about 2 s after close. **Still owed:** the 2nd-client part (now a HUMAN.md item), the leaver rig, and the side-by-side spike capture. Was: - **Status:** **OWED ROWS ACCEPTED 12:50 PM PST Nov 28** (A, f263151 + e658f1f): row 2 found a real bug, now fixed. A trajectory tagged k was used on frame k, but it was fired after frame k's sample, so the replay ball was 3.6–7.9 studs off on every touch frame. It now takes effect from k + 1, and the spec row is mutation-checked. After the fix: roots max 0.0035; ball p99 0.009, max 0.0122 on one frame (the first frame of a 140 studs/s path, not a finding); markers exact. One-shot harness A/B: identical verdicts and chain order on both builds. Row 5 (free camera) ✅. Rows 5/7 partial. The eviction-while-loading → back-to-list deviation is accepted (better UX than a full close). The Studio-only `tap` is accepted: gated by IsStudio and capped at 6000. **Still owed:** row 6 (2nd client, in_replay rejections, lag 0.1), the leaver rig, the side-by-side spike capture, and **the 2 s buffered start (code: a partial ReplayTrack reader)**. Was: **Step 3 ACCEPTED 11:08 AM PST Nov 28** (A, 11daa1e): animation checkpoints. A seek is exact for any order (max joint diff 0 vs 0.157 before), seek cost avg 5–6 ms (was 76). Warm-up within a 4 ms / frame budget: the `os.clock` deviation is accepted (class E allows real-time budgets; `GetServerTimeNow` doesn't advance within a frame). The snapshot lint is mutation-checked. The 5 pose-harness targets were retargeted to T-076 / T-066 pass 2 (the right sources, not my guess). **Also owed (11:10 scheduled run):** the one-shot harness A/B, row 2's ball / touch-marker frame check, rows 5–7 and the 2 s buffered start (A-063 listed them; STATUS says still owed), plus the replay fps after the warm-up next to the step 2 baseline 57.4 in the same session (this session read 53.4). The 9 AnimCheckpoint Lune rows were re-run by the Architect: 9 / 9 pass. The retargets are recorded in docs/ANIMATION_RESEARCH.md §7 as accepted overrides. Steps 1–2 ACCEPTED. Remaining T-087 owed rows (free camera with real input, 2nd client / lag, eviction during a download) go into a later Studio session. Was: **Step 2 ACCEPTED 8:41 AM PST Nov 28** (A, d17a8ec + Pass ee6ba81). **Step 3 (A-063): keyframe snapshots of rig animation state for seeks**, plus the owed rows, after A's testing items (R-070 + R-074 Studio rows, T-104 part 0). Step 1 ACCEPTED 10:20 PM. Was: **Step 1 ACCEPTED 10:20 PM PST** (A, 0c11168: menu H, paced download, playback, timeline, free camera, exits; frame check ≤ 0.003 stud). Step 2 (AnimSource: recorded poses) next; the R-070 + R-074 Studio rows jump ahead of it once B lands R-074. Was: OPEN — **lane [A]**, after T-086 (and after R-055, which is in progress). It needs Studio.
- **Milestone:** M7
- **Spec:**
  1. **AnimSource refactor (BodyAnimator, BallRenderer, ContactFeedback).** Each animated rig reads its inputs through one typed interface:
     `getAttribute`, root CFrame, airborne, the `now()` game clock, and trajectory events. There are two implementations: `LiveSource` (what runs
     today, behaviour unchanged, checked by the pose / one-shot harnesses) and `ReplaySource` (reads a ReplayTrack at the ReplayClock's gameT).
     A replay rig is animated through the **remote-character path** (the same code that animates other players), so it looks the way a
     spectator saw that player. A type-level rule: BodyAnimator may not read an input that `ReplaySource` can't supply. Add a test that lists
     the inputs.
  2. **ReplayController (client).**
     - **Menu:** `Config.Replay.MenuKey` H (free today). It lists this session's rounds newest first: round #, score after, winner colour,
       length, touches, ending. Click one → it downloads (progress bar) and starts at frame 0 once 2 s are buffered.
     - **Entering a replay:**
       - fire `ReplayState {open = true}`;
       - hide the live world locally: `LocalTransparencyModifier` on live characters / bots, hide the live ball, marker and shadow, mute live
         ContactFeedback;
       - InputController ignores gameplay actions while the replay is open;
       - clone the rig templates into a client-only `Workspace.ReplayStage` folder.
     - **Frame rendering:** set each rig's root from the clock's interpolated sample; for the ball, `Trajectory` at gameT from the recorded
       payloads. Replay the touch puffs / sounds, the freeze gray screen and the Stillpoint pick marker from the events. The HUD shows the
       recorded score.
     - **Playback HUD:**
       - timeline with markers (touch white, freeze purple, point gold), scrubbing by click / drag, and `frame k / N` plus the time;
       - Space play / pause, `,` / `.` one frame (hold to repeat at 10 Hz), `[` / `]` speed, ← / → previous / next touch, Home restart;
       - Esc back to the list, Esc again (or H) closes.
     - **Free camera:**
       - `Camera.CameraType = Scriptable`; WASD along look / right, E / Q up / down, mouse look with the cursor locked;
       - LeftAlt frees the cursor for the HUD, the same as FreeMouse;
       - Shift × 3, Ctrl × 0.25, the scroll wheel sets the base speed (`Config.Replay.FreeCamSpeed 40` studs/s);
       - bounds are the court + `Config.Replay.FreeCamMargin 40`, height 1–80;
       - it starts behind the serving team's baseline at height 25, looking at the net;
       - the camera moves on real dt (allow-list it in the clock lint as cosmetic).
     - **Close:** restore the shift-lock CameraController, unhide everything, destroy `ReplayStage`, fire `ReplayState {open = false}`.
       Close runs on every exit: respawn, a practice mode change, the server's round being evicted mid-download (toast "replay expired").
- **Pass (Studio, Coder A), following standing rule 5:**
  1. **Recording:** play 3 Bots6 rounds (one with a Stillpoint, one with a dive, one long rally). H lists all 3 with the right score and ending.
  2. **Frame-perfect check:**
     - during recording, a Server `execute_luau` probe logs 3 actors' root positions + the ball at 20 frame indices;
     - in the replay, step to those frames and log the Client rig roots + ball: they must match within ≤ 0.005 stud (roots) and ≤ 0.01 stud (ball);
     - the touch marker sits on the same frame index as the server's touch event;
     - at the spike contact frame, take a side-by-side capture of the live contact (recorded by a 2nd client during the round) and the replay.
  3. **Pose determinism:** the same frame range played twice gives identical Motor6D `Transform`s at 10 frames.
  4. **Freeze round:** the timeline shows the 2 s freeze; the ball and bodies hold and the gray screen plays; the pick marker is on the cell.
  5. **Free camera:** speeds, bounds, LeftAlt, exit restores the camera and the live view.
  6. **Live game:** a 2nd client keeps playing while client 1 watches and sees nothing of the replay. Client 1's touches during the replay
     → `in_replay`. In Bots mode, the next serve waits until client 1 leaves the replay. Run once at `IncomingReplicationLag 0.1`.
  7. **Exit paths:** reset while watching, a practice mode change, an actor who left mid-round (their rig vanishes at that frame), eviction
     during a download.
  8. **Performance:** 12 replay rigs at ≥ 60 fps on the client. Report the download time of a 30 s round and the server sampler ms.
- **Acceptance:** the Pass rows pass with numbers in STATUS, and the pose / one-shot harnesses are unchanged for LiveSource.

### T-117 — Test sessions: a free camera for the human while locked, and no frozen human teammate (human 7:12 PM PST Nov 29, confirmed 7:15)
- **Status:** **Part 1 (items 1–3: free camera, harness look, exits) ACCEPTED 8:17 PM PST Nov 29 @ 3657927** (4 rows incl. the 8-case mode table, the yaw × pitch sweep = 1 distinct output, real keys moved the root 0.000; CI 46351767362 green). Owed: the human's own RMB-look check (HUMAN.md line; MCP can't fake a mouse drag). **Part 2 OPEN** (item 4: parked / autopilot + the 20-rally Studio session), lane [A], then R-111. **Slices 1 + 2 IN CODE, reviewed 2:20 AM PST Nov 30** (A, 9433fda pure Autopilot + f56bdb5 wiring: human-timing schedule, `switch`, `LAND_TIMEOUT`, Studio-only debug remote with a checked `decode`, rows at 30 / 60 / 144). Parked mode = T-118's Spectator park, as A says. **R-126 minor** (stop the autopilot when the slot goes away) before the Studio session. Owed: the session (Bots6 + autopilot 20 rallies, one parked, a free-camera capture). The human watches these sessions.
- **Human:** "during these test runs when my input controls are locked … i want to be in freecam mode so i can spectate without interrupting the
  game and … when the ball is set to me i dont jump or spike i just stand still". Restated and confirmed (describe-it-back):
  1. **Free camera while locked.** While the T-107 input lock is on, the human's WASD / Q / E + mouse move **only his camera**: the replay /
     hitbox-editor free camera (shared `ReplayCam`, `CameraController:SetExternal`). Nothing he presses reaches the game (no action, no
     movement, no character facing). The lock's banner says so ("TEST RUNNING — free camera: WASD / Q / E + mouse").
  2. **The character's aim is decoupled from the viewport camera.** Sets aim with the camera look (GDD 3.5), so while locked, every aim / look the
     game reads for his character (set direction, spike aim, facing, the RootReport look) comes from a **harness look vector** that only
     InputInject / the debug bridges set (default: the character's facing). The viewport camera never feeds gameplay while locked. A row proves
     a free-camera spin changes no set / spike / facing output.
  3. **Lock off → everything back:** the camera returns to the normal shift-lock camera, the cursor state is restored, the aim source goes back to the
     camera. That includes every exit: end of session, error, respawn, Play stopped (T-107's exit rows).
  4. **No frozen teammate:**
     - A session that **doesn't need** his character parks it off court by the antenna (R-082) **and takes it off the team**, so the bots fill
       6v6 and nobody sets to him (BotService treats him as absent, not as a human slot).
     - A session that **needs** his character drives it **fully**: a new harness `autopilot` (BotDebug op) runs the bot brain for his
       character and sends its decisions through **InputInject at human timing**: the same request path and windows as real input, no
       frame-perfect shortcuts. So a ball set to him gets jumped / spiked like a bot would. The STATUS line for such a session says which mode it ran.
  5. **Not changed:** normal play (bots keep setting to human players), and his real input still never reaches a test.
- **Rows:** lock on → injected real keys / mouse move only the camera, and gameplay requests = 0; a free-camera sweep of ±180° yaw / ±80° pitch → set
  direction / spike aim / facing unchanged (mutation: the aim reads the viewport camera → fails); every exit restores the camera and the aim source;
  the parked mode → BotService has 12 bots and no human slot; autopilot → over 20 rallies, every set to him is played (jump + spike or a
  legal alternative), 0 rejections, requests go through InputInject with human windows.
- **Studio (A):** one Bots6 + human session, autopilot mode, 20 rallies; one parked session; a capture of the free camera during the test.
  HUMAN.md line: "During tests, use WASD / Q / E + mouse to fly the camera; your character is either parked off court or plays on autopilot."

### T-116 — Perfect bots: switch off the built-in human-like limits, keep them on file (human 10:12 AM PST Nov 29)
- **Status:** **ACCEPTED 7:27 PM PST Nov 29**: the owed practice Studio row is done (A, 5e42cdf; input lock ON). Opponents returned every serve from the human's character at 1.0 (limits off) and 0.6 (`HumanLimits 1`), team A scored at both, and the character's touches were accepted. The 2 rejections were the harness standing in a bot's attack lane (the contest path worked). Earlier: **ACCEPTED IN CODE 6:24 PM PST Nov 29** (A, 1f622fb; BotLimits spec 12 / 12 re-run here). One reader (`BotLimits`), `HumanLimits 1` = c9894cf1 bit for bit, **new default hash ed3b5f37** (side-out phase mean 63.2 → 73.1, dig 28.6 → 19.7, block touch 10 → 18 %), player-side keys pinned, a source lint, mutations, Studio Bots6 22 rallies with 0 rejections. Kept as A chose: `StillpointMath.READ_DELAY` 0.12 (the map models defenders who may be human). **Owed (A):** the practice Studio row (input lock ON). **Finding → R-106 addendum:** `committed_elsewhere` misses 13 → 499. Was: OPEN — **lane [B]**, right after A-091 items 1–3 (before R-106, so R-106 measures on the new baseline).
- **Human:** "remove the limits for now but keep them in memory and dont let the limit removal stop the testing for actual players because players
  cant make frame perfect inputs so dont negatively affect testing". Restated to him as the rules below (describe-it-back). He may still correct
  them; until he does, build exactly this.
- **Rules:**
  1. One switch `Config.Bot.HumanLimits` (TUNE 0 / 1, TuneList `Bots`, **default 0 = off**). The old values stay on file in Config as
     `Bot.HumanLimitValues = { Reaction = 0.12, VirtualLatency = 0.06, ServeAimErrorMin = 0.5, GlideNoise = 0.5, PracticeDifficulty = 0.6 }`, and `HumanLimits 1`
     restores today's behaviour **bit for bit** (row: the 60 × set hash with `HumanLimits 1` = c9894cf1, today's default).
  2. With the switch off: `BotBrain.REACTION` (today a constant 0.12) becomes a function reading `Bot.Reaction` → **0**;
     `Bot.VirtualLatency` → **0**; `Bot.ServeAimErrorMin` → **0**; `Bot.GlideNoise` at difficulty 1 → **0**. Each lives in **one** reader
     (`BotParams` / a `BotBrain.limit(name)` helper), so nothing else hard-codes them. Bots still decide only on the next frame they see
     (a reaction of 0 means "the first frame after the event", not before it). Bots still go through **the same server touch validation** as
     players: 0 rejected touches is a pass condition, and lag compensation for bots stays honest (with VirtualLatency 0, bot requests arrive
     with no rewind).
  3. **Practice opponents at 100 % too** (human 10:14 AM: "practice opponents are also at 100 percent"): `Bot.PracticeDifficulty` default **0.6 → 1.0**. It stays a live TUNE, and the old 0.6 goes into `HumanLimitValues.PracticeDifficulty`, so `HumanLimits 1` restores it. Every mode then runs at difficulty 1 with the limits off.
  4. **Nothing on the player side changes:** input buffers, the −3…+3-frame windows, the 30 / 60 / 144 fps harness rows (T-079), RootReport
     tolerances, `Net.*` rewind / lag rows and every InputInject / human-input test keep their human timing. No test may start assuming
     frame-perfect human input. A row lists the player-side Config / TuneList keys and asserts that T-116 left them unchanged.
  5. The VisibleStateGuard (both scenes) must still pass: "perfect" means the best play from what's visible, not peeking.
- **Rows:** the switch-on hash = c9894cf1; a switch-off row for each of the 4 limits (reaction 0 → the bot starts moving on the next frame; latency
  0 → the request time equals the decision time; serve yaw / pitch error 0 at difficulty 1; glide read error 0 at difficulty 1); the
  practice-difficulty row (opponents 0.6 in practice even with the limits off); the player-keys-unchanged row; VisibleStateGuard. Mutation: a
  limit read straight from the old constant fails its row.
- **Report:** the new default hash; the phase standard (`sim_sweep --phases 4 --against` the `HumanLimits 1` arm) for side-out / dig / kill / pass
  / reachable misses, with paired CIs; 0 invariant failures, 0 rejected touches. Studio (lane A, owed): one Bots6 spectate session (20 rallies,
  0 rejections) and one practice session with the human's character driven by InputInject at human timing, input lock ON (opponents at 0.6
  still return serves and can be scored on).

### T-115 — Balance pose fixes from T-110's CoM check (A-086; parked with the animation work)
- **Status:** OPEN — **lane [A], PARKED** behind the animation pause and the bot work. Starts only when the human lifts the pause or replies
  "fix balance now" in HUMAN.md (5:15 AM Nov 29 question).
- **Part 1, Set / BackSet:** `FootPlant = true` on both one-shots (flat feet; no root move, so the hands' set point is unchanged).
  Row: Balance.spec passes on Set and BackSet with margin ≥ +0.2; remove both KNOWN lines. Re-run the Set one-shot harness + the transition
  rows (standing rules 2 and 4: the pose still starts within one frame, no joint still 2+ frames).
- **Part 2, Receive:** level the left leg in ReceiveContact / ReceiveEnd (LeftHip / LeftKnee pitch only; the arm / platform values unchanged)
  so the two soles sit within 0.05 of each other on every frame of the receive; then pick `FootPlant` by the rows. A small fit tool under
  `tools/` is fine. Row: Receive passes (margin ≥ +0.1 on the worst frame, both sides); remove its KNOWN line.
- **Part 3, harness:** FlightSim blends a new hold from the on-screen output as BodyAnimator's R-019 does (Q-050). Then look at the block
  flight's "Waist still 3 frames at 0.1" in Studio: if the game shows it too, fix it per standing rule 4; if not, find why the harness differs.
- **Dive stand-up (−0.051, 2 frames):** stays on KNOWN with its reason (A-086); no exemption.
- **Studio (one session, input lock ON):** a set, a back set and 5 receives at the machine, screen capture at the contact frame: feet flat,
  no floating sole.
- **Acceptance:** the three KNOWN lines removed, Balance / Flight / one-shot rows green, before / after margins in STATUS, CI green.

### T-112 — Simulation sweeps on GitHub's free runners (`sim_sweep --gha`) (human 10:45 PM PST Nov 28: "yes start it")
- **Status:** **ACCEPTED IN CODE 12:25 AM PST Nov 29** (C, bdc086d; CI 729 green). Shard split / exact merge (C's real 6-set run: e2d14fc3 both ways), override validation, the scratch-branch + dispatch argv and `branches-ignore` are as specced; SimSweep 26/26 re-run here. **Owed: the live Pass** (one 60 × set, 20-shard dispatch vs a local run's hash). Claude Code's auto mode on the laptop refused `--gha` and the `.claude/settings.json` edit, so it waits on the human (HUMAN.md). Nit, no action: a run killed mid-watch leaves its `sweep/...` branch behind (harmless; the next n skips it). Was: OPEN, lane [C], right after T-102.
- **Why:** a 60-set 6v6 sweep takes ~10 min on the laptop's 10 cores, and every bot task runs several. The repo is public, so
  GitHub-hosted standard Linux runners are free, with no minute limit, and up to 20 jobs run at once. Split across 20 runners, a sweep
  should take ~1–2 min, and it frees the laptop.
- **Spec:**
  1. **`.github/workflows/sim-sweep.yml`**, `workflow_dispatch` only, never on push. Inputs:
     - the sweep options sim_sweep already takes (seed0, matches, fps, phase, set count);
     - an `overrides` JSON of Tune paths for an arm, validated by TuneList like T-108's BotParams;
     - `shards` (≤ 20) and a `label`.
     Steps:
     - Matrix over the shards. Each job sets up rokit / Lune (the same cached setup as CI) and runs
       `lune run tools/sim_sweep --local --shard k/N …` into `out/`. It uploads the match logs + its report as an artifact.
     - A final `merge` job downloads them all, builds the same report / hash as a local run, and uploads `sweep-<label>`. It adds a
       one-line summary to the job summary.
     - Timeout 30 min. Concurrency group per label.
  2. **`sim_sweep --shard k/N`** (local mode too): a deterministic split of the seed list. The merge of N shards gives **exactly** the
     report and hash of the unsharded run (row).
  3. **`sim_sweep --gha[=<label>]`** (the coder's entry):
     - Push the working tree to a scratch branch `sweep/<lane>/<short-sha>-<n>`. That's a plain push, never force; it is the only
       non-main branch coders push.
     - `gh workflow run sim-sweep.yml --ref <branch> -f …`, then `gh run watch`, then `gh run download` into the usual `.cache/sweeps/...` dir.
     - Print the report exactly like a local run, then delete the scratch branch.
     - If `gh` isn't installed or authenticated, it fails with one clear line: "run `gh auth login` (HUMAN.md)". It never falls back
       to something else silently.
  4. **CI:** ignore `sweep/**` branches in ci.yml's `push` trigger, so scratch pushes don't start the full CI.
  5. **Permissions:** add `Bash(gh workflow:*)` to `.claude/settings.json` (already: `gh run`). Add a HUMAN.md line if `gh auth login`
     is needed on the laptop.
- **Rows:** shard split covers every seed exactly once (N = 1…20); merged shards = the unsharded report + hash (6 sets, both modes);
  overrides validated (an unknown / out-of-range path is refused); the branch name and dispatch args are built by a pure function (row).
- **Pass:** one real dispatch from the laptop, 60 × set, 20 shards. Report the wall time vs the local ~10 min, and that the hash equals a
  local run of the same seeds on the same commit. The default arm should reproduce today's default hash.
- **After acceptance:** PROTOCOL: B uses `--gha` for every sweep ≥ 20 sets. Local runs are for quick checks.

### T-114 — Engine tests on Roblox's servers (private test place + Open Cloud Luau Execution), so B and C run live server checks without Studio (human 10:58 PM PST Nov 28: "yes let's get that server compatibility set up if it'll help with test multitasking")
- **PART 2 (A, 7db93d1) LIVE RUN 46333440559 (5:12 PM PST Nov 29, Architect-triggered):** probe **PASS**; **leanblock PASS 27 / 27** (lag 0 / 0.1 / 0.2: leaned blocks blocked, upright and wrong-side controls not blocked; R-087's server-resolved lean confirmed on Roblox's servers, wall 105 s); parity: the first run timed out (R-107, fixed: 4 × 60 s tasks + the frozen-Config bug). **Re-run 46344588420 (7:05 PM): parity PASS on parts 2–4** (15 live vs 180 sim rallies, all |z| ≤ 1.52); part 1 was refused by Roblox's 5-creates-per-minute limit → R-111 minor. **T-114 part 2 ACCEPTED.** The `.claude/settings.json` allow lines landed (cf8dcf2). - **Status:** **LIVE PROBE PASS 9:33 AM PST Nov 29** (run 46290058966, Architect-triggered after the human added the key's missing operations): Saved version 3 uploaded, server true, Heartbeat 60 / s, **physics false**: Roblox physics doesn't step in a Luau Execution session. So engine scenarios may only test code-driven paths (trajectory math, BotService rigs, TouchService, Rules, BallService), never Humanoid / assembly physics; those stay with Studio (lane A). A bots-only rally ran and scored. **Next (lane C, after its current queue): scenarios (a) live parity vs MatchSim and (b) the leaned server block, then the PROTOCOL 'owed rows' rule.** Earlier: **PART 1 ACCEPTED IN CODE 2:20 AM PST Nov 29** (C, 53c5b48): separate project (tree row), runner gated on `NetEngineTest`, pure builders / backoff / verdict / key-never-printed rows (EngineCloud 10/10 re-run here), `workflow_dispatch`-only workflow with the key in `env:` only, `ci.yml` ignores `engine/**`. **Live probe BLOCKED:** run 46246537595 got HTTP 403 "Scope not authorized." on the Saved upload → HUMAN.md (key permissions + universe id check). C re-runs the probe when the human says it's fixed; the Pass (probe + (a) + (b), 3 in parallel) is still owed. Was: OPEN — **lane [C]**, after T-113. **UNBLOCKED 11:50 PM PST Nov 28:** the human made the private place "NET Engine Tests" (his own account, Team Create off) and the key (`luau-execution-sessions` read + write, `universe-places` write, both restricted to that experience; no IP restriction; no publish permission). He stored secret `ROBLOX_API_KEY` and variables `ROBLOX_UNIVERSE_ID` / `ROBLOX_PLACE_ID`. The workflow must read the IDs from `vars.*` and the key from `secrets.*`. The probe (spec 0) is the first live call. If it gets 401 / 403, write it in HUMAN.md with the HTTP code (never the key). Was: blocked on the human's setup.
- **Why:** B's and C's live server rows are "owed (lane A)" and wait for the one Studio session. Roblox can run server-side Luau against a
  saved version of a private place, up to 10 tasks at once, with no laptop. That's parallel live checks for bots, rules and sim-vs-engine
  parity. Limits ([Luau Execution docs](https://create.roblox.com/docs/cloud/reference/features/luau-execution.md)): ≤ 5 min per task,
  10 incomplete tasks per place, 5 new tasks / min per key owner, logs ≤ 450 KB, return ≤ 4 MB. No price is listed.
- **Hard rules:**
  - Upload **Saved** versions only, never Published. Only to the private test place. Never the real game.
  - The API key lives **only** in GitHub Actions secrets: never on the laptop, in the repo or in logs. The workflow is
    `workflow_dispatch` only, so a fork's PR can't use it.
  - The test-only scripts are in a separate Rojo project (`engine-test.project.json`) that the real build never includes.
- **Spec:**
  0. **Probe first:** one task that reports `RunService:IsServer()`, whether Heartbeat fires and game time advances over 10 s, the Players
     count (expected 0), and whether BotService can start a bots-only rally. If physics or heartbeat don't run in a session task, stop and
     write a Q with what does work.
  1. **`engine-test.project.json`** = the game + `tests/engine/**` (a small runner + scenarios), copied to ServerScriptService under a
     folder that's ignored unless an attribute `NetEngineTest` is set by the task script.
  2. **Scenarios v1:**
     - (a) bots-only rally, seed N, 60–120 s: rally events vs `MatchSim` on the same seed (touch kinds, blocks, point winner) within a
       tolerance. This is a live parity check.
     - (b) server-resolved leaned block at injected lag (R-087);
     - (c) serve intent on / off counts (T-102);
     - (d) touch validation (a malformed payload is refused);
     - (e) running / gliding blockers stay off the net plane.
     - Each returns a JSON verdict ≤ 4 MB and prints a summary.
  3. **`.github/workflows/engine-test.yml`** (`workflow_dispatch`: ref, scenarios, seeds):
     - `rojo build engine-test.project.json`;
     - upload a **Saved** place version through the Open Cloud place-versions endpoint (secrets `ROBLOX_API_KEY`, vars
       `ROBLOX_UNIVERSE_ID` / `ROBLOX_PLACE_ID`);
     - a matrix of ≤ 10 scenario tasks against that version: create the task, poll with backoff on 429 / retry-after, fetch the logs +
       result;
     - a summary job; artifacts.
  4. **`tools/engine_test.luau --gha <scenarios>`**, the coders' entry. It reuses T-112's scratch-branch + `gh workflow run` / `watch` /
     `download` path, and prints PASS / FAIL per scenario.
  5. **PROTOCOL after acceptance:** a server-only live row may be closed by an engine test (quote its run id + verdict) instead of
     "owed (lane A)". Visual, input, camera and animation rows stay with A.
- **Rows (offline):** the request builders (upload, create task, poll URL) from pure functions; 429 / retry-after backoff; a verdict
  parse with a missing / oversized result refused; the scenario registry; the key never appears in any printed line (a row greps the
  workflow + tool output templates).
- **Pass:** probe + scenarios (a) and (b) run green from the laptop through `--gha`, 3 tasks in parallel. Report the wall time and the
  parity numbers.

### T-113 — Commit guard: coders can't commit code edited after its last passing check (human 10:45 PM PST Nov 28)
- **Status:** **ACCEPTED 1:20 AM PST Nov 29** (C, 7ee45b5; CI 734 green). check_all runs the five checks and writes the pass fingerprint only if the tree didn't change during the run; the PreToolUse hook (Bash | PowerShell) refuses an unchecked `git commit` with the spec's message; live refusal shown in a real Claude Code session and in PowerShell; 13 rows + 2 mutations. **The deviation is accepted:** the fingerprint hashes the guarded working-tree files (path + bytes), not `git diff HEAD`, so the STATUS commit after a code commit doesn't need a second 4-minute check and a rebase that brings in code does. A's 2a STATUS already quotes check_all's PASS line. Follow-up **R-092** (a writer inside the `check_all && … && commit` chain; guard `*.project.json`). Standing rule 9 names check_all as the pre-commit run. Branch protection is the human's optional step (HUMAN.md). Was: OPEN, lane [C], right after T-112.
- **Why:** CI went red twice (R-083, R-085; ~7 red runs) because a coder edited after running the checks. Make it impossible, not a rule
  to remember.
- **Spec (Claude Code hooks, committed in `.claude/settings.json`, so all three coders get them):**
  1. **`tools/check_all.luau`** runs every check from CLAUDE.md in order: stylua --check, selene, analyze, `tools/test_all`, rojo build.
     On a full pass it writes `.cache/checks/pass` = the **tree fingerprint** (the hash of `git diff HEAD` + the untracked files under
     src / tests / tools / .github / config files). It prints each tool's result line, so STATUS can quote them.
  2. **PreToolUse hook on `Bash`** for commands matching `git commit`: `lune run tools/hook_commit_guard`.
     - It **allows** the commit when the staged + working changes touch only `coord/**` / `docs/**` / `*.md`, or when the current
       fingerprint equals `.cache/checks/pass`.
     - Otherwise it **denies** with: "code changed since the last full check: run `lune run tools/check_all`".
     - It never blocks `git pull` / `push` / `rebase`.
     - After a rebase that brings in others' code, the fingerprint changes, so the checks run again: that's the existing rule.
  3. The hook script is pure where possible (`tests/CommitGuard.spec`: coord-only allowed; an edit after a pass denied; a pass then no
     edit allowed; a whitespace-only change still needs a re-check). It must work in Windows PowerShell and bash.
- **Pass:** on the laptop, edit a src file after a pass → `git commit` refused; run check_all → allowed. Each coder's next STATUS quotes
  check_all's lines.
- **Branch protection (the human, 2 min, HUMAN.md):** in GitHub → Settings → Branches (or Rules → Rulesets) → protect `main`:
  - require a pull request + passing CI before merging;
  - **keep "allow administrators / the owner to bypass" ON**, so the coders, who push as your account, keep working;
  - outside collaborators then need a PR you approve.

### T-111 — Hitbox editor: a dev mode to resize and move every hitbox by dragging XYZ handles (human 10:10 PM PST Nov 28)
- **Status:** **ACCEPTED 4:20 AM PST Nov 29** (all parts). Part 1b (C, 527a701; CI 747 green; HitShape 6/6 re-run here; defaults bit-identical, hash 312512b8 both ways), the part 2b shape toggle + R-096 (A, 19dbc4f; Studio: Block ↔ Sphere ↔ Box centre moved 0.0000, Spike Sphere → Box) and the part 2b gameplay rows (A, 9a9be76: Receive Box edge 6.80 hits / 6.90 whiffs, Receive Sphere 4.70 / 4.80, the server tests the sphere (5.99 → `out_of_range` inside the box), Bots6 blocks with Width 9.2: 3 / 12 contacts past the old edge). The non-creator row is covered offline (`Tune.canEdit`, `HitboxEditorModel.decide`; `AllowLiveTuning` is false in live servers), accepted that way. **Left elsewhere:** the bot planner still plans with the Box form (C's part 1b list) → R-090 / lane B; the editor warning stays until then. Earlier: **PART 1 ITEMS 2 + 3 ACCEPTED 3:20 AM PST Nov 29** (A, a351bd3; CI 744 green; HitboxEdit / TuneApply specs re-run here, a negative-offset export applied and re-applied by hand): `HitboxEdit` face / move drags (0.1 face grid so the centre stays on 0.05, clamps by shortening, tilted Receive split checked by hand: Top 1 stud → +0.515 along up, 0.008 off-axis = the Studio row) and `tools/tune_apply` (numbers only, whole-file refusal, 3 non-plain paths refused). **PART 2b ACCEPTED IN CODE 3:20 AM** (A, 4bb6b21; CI 746 green): handles on TouchMath's own box (Studio dPos / dRot / dSize 0), drag sessions from the MouseButton1Down box, ≤ 15 req / s, per-move pose, Block / Spike apex, Dive root drop, clean exit. Follow-up **R-096 minor** (last step lost on a quick re-grab). **Still owed in part 2b:** the Box / Sphere toggle (after C's part 1b) and the gameplay rows (edge hit / just-outside miss, Bots6 block with a changed size, non-creator refusal). Earlier: **PART 1c ACCEPTED IN CODE 1:20 AM PST Nov 29** (B, f707546; CI 732 green): every bot box read goes through Tune, `BotTeam.diveY()` replaces the require-time constant, `BotBrain.blockRoot` turns box-centre spots into roots (sign checked by hand: right = facing × up, as `TouchMath.blockBox`), defaults bit-identical (3a514066 both ways), lint row + 5 mutations. Follow-up **R-090** (the block *reads* still use the root). **PART 2a ACCEPTED 1:20 AM PST Nov 29** (A, 1d2d1c6; CI 735 green): J enter / exit, anchored root + controls off + free cam, per-box panel through `Net.TuneRequest`, Reset box, Hitboxes-only Export, visualizer focus; Studio rows with input lock ON, exits on Esc / death / respawn clean. **Still OPEN:** part 1b (shape, C), HitboxEdit + tune_apply (C), part 2b (A: handles, pose, apex preview, shape toggle; its Studio rows). Earlier: **PART 1a ACCEPTED 11:10 PM PST Nov 28** (C, 7871f75; CI 727 / 728 green; Hitboxes.spec 6 / 6 re-run here). The "Hitboxes" TuneList group holds every size + offset (step 0.05, sizes [0.05, 40], offsets ±10, receive tilt [0, 90]); the receive sizes and the spike radius moved in, not duplicated. Every box function, `BlockResolve.reach` and AttackProbe's reach read Tune; the new `BoxSide` / `Spike.HandSide` follow the facing's right (the rolled right under a lean). Defaults are bit-identical (12 CFrame components, 3 roots × Zone × lean), and the sim hash is unchanged at 4286fcb5. Checked by hand: adding `right × 0` keeps every sum bit-identical, and no non-bot file still reads a box number from Config. **Still OPEN:** part 1b (shape), part 1c (B: bot reads, list in C's STATUS; `BotTeam.DIVE_Y` is cached at require time, so it must become a function), the HitboxEdit / tune_apply pieces, and part 2 (A). Was: OPEN — **part 1 lane [C]** right after T-102. **Part 2 lane [A]** right after T-109 part 2.
- **Human:** "a hitbox customization mode that basically puts my character just standing there and i enter a free cam mode and i can drag
  the size of my hitbox, there will be a menu on the side of my screen where i can click which hitbox i want to manipulate and by using the
  xyz point i can manipulate the size and location of my hitbox". **Decision (10:12 PM): a dev tool for the human only.** What he sets becomes
  the game's hitbox for everyone, players **and bots**, and can be saved permanently. It's not a player feature.
- **Access:** the same rule as the live tune menu, `Tune.canEdit(IsStudio, Config.Debug.AllowLiveTuning, isCreator)`, checked on the client and
  by the server on every request. Nobody else can open it or change a value.
- **Part 1 (C, pure + server; no UI):**
  1. **Every hitbox's size and position are tunable** in a new TuneList group **"Hitboxes"**, with ranges (min > 0 for sizes, offsets within
     ±10 studs) and steps of 0.05:
     - Receive: `BoxSize.Width / Thickness / Length`, `BoxForward`, `BoxUp`, + a new `BoxSide` (0), `BoxTiltFromFlat`;
     - Set: `BoxSize.Width / Height / Depth`, `BoxForward`, `BoxUp`, + `BoxSide`;
     - Block: `Width / Height / Depth`, `BoxForward`, `BoxUp`, + `BoxSide`;
     - Dive: `BoxSize.Width / Height / Length`, `BoxForward`, `BoxDown`, + `BoxSide`;
     - Spike: `HitboxRadius` + the hand offset `spikeHand` uses, if it's a Config number.
     - The receive keys already in TuneList move into the group, not duplicated.
     - Every box function (`receiveBox` / `setBox` / `blockBox` / `diveBox` / `spikeHand`) reads `Tune.get` for each of these, including the new
       side offset along the facing's right vector.
     - Defaults = today's Config, so every box is bit-identical, the sim hash is unchanged, and the bots read the same numbers through Tune.
  1b. **Shape per hitbox: Box or Sphere** (human 10:14 PM: "also add whether to choose sphere or square (i can reshape into rectangle)").
     - `Hitboxes.<Name>.Shape` is a discrete TUNE (0 = Box, 1 = Sphere) for Receive, Set, Block, Dive and Spike. Defaults are today's
       shapes: Spike = Sphere, the others Box.
     - **A Box** has independent width / height / depth, so a square stretches into any rectangle. **A Sphere** has one `Radius` key (new
       for the boxes; Spike keeps `HitboxRadius`). The centre offsets (forward / up / side) apply to both shapes. Lean / tilt rotate a
       Box; a Sphere has no orientation.
     - **One shape-aware hit test:** `TouchMath.hitShape(kind, root, mult, lean?) -> Shape` and `TouchMath.segmentHitsShape(from, to,
       shape, tol)`. The segment-vs-sphere test is exact: the closest point on the segment, within radius + tol. Every server / client
       sweep (receive / set / block / dive / spike, BlockResolve, the R-046 relative sweeps) goes through it, so the hit test and the
       drawn shape can't disagree.
     - Rows: box ↔ sphere switch (a ball inside the sphere but outside the box hits, and the reverse); sphere tangent edges ± tol; a
       sweep that crosses a sphere between frames; the default shapes are bit-identical (hash unchanged); mutation: a centre-only point
       test fails the crossing row.
     - **Bots:** the bot planner reads box sizes in its reach code. That's B's territory, so C adds the shape-aware helpers and lists the
       BotBrain / BotTeam / BotDriver call sites that read box dimensions in STATUS. **B switches them in a small follow-up after T-104
       part 2 (T-111 part 1c).** Until that lands, the editor warns "bots still plan with the box" when a bot-used hitbox is a Sphere.
  2. **`HitboxEdit` (pure):**
     - `faceDrag(box, axis, sign, delta)`: drag one face; the opposite face stays put, so the size changes by delta and the centre moves by delta/2.
     - `moveDrag(box, axis, delta)`: move the centre.
     - Both snap to the step, clamp to the TuneList range, and map a box-local axis back to the Config key it changes.
     - Rows for every hitbox, both signs, clamping, the snap, and a round trip (key → box → drag → key).
  3. **Save permanently:** `tools/tune_apply.luau <export file>` rewrites the matching numbers in `src/shared/Config.luau` from a
     `Tune.exportLines` dump. It changes only the numbers, keeps comments, refuses unknown paths or out-of-range values, and prints a diff.
     The human pastes the export, a coder runs the tool, then commits with the usual checks. Rows: the rewrite is exact, and a non-number or
     unknown key is refused.
  4. Bots: there's nothing to do beyond Tune. A sweep with the defaults has the unchanged hash (row).
- **Part 2 (A, client + Studio):**
  1. **Enter** with a key (**J**, A-079; H is Replay's; Settings-free) or a button in the tune panel. Your character stands still in the normal stance, anchored, with
     its normal input off (the same mechanism as the input lock, but driven by the editor). The free camera is the replay's (WASD / E / Q /
     mouse look, T-087). **Exit** with J or Esc: the character, camera and controls come back exactly. Nothing persists if you leave mid-edit.
  2. **Side panel** (right edge): one row per hitbox (Receive, Set, Block, Dive, Spike). Clicking one selects it, shows that box, and poses
     the character in the move that uses it (bump stance for Receive, set hands for Set, arms up for Block, the dive Contact key for Dive,
     the cocked arm for Spike), so you see the box against the body. Block / Spike can toggle "preview at jump apex" (root raised to the
     max-jump apex).
  2b. **Shape toggle** in the panel row: **Box / Sphere**. A Box shows six resize handles (any rectangle). A Sphere shows radius handles (all
     six drag the one radius) and the drawn ball. Switching keeps the centre, and the size carries over (sphere radius = half the box's
     largest side, box = a cube of the sphere's diameter).
  3. **Handles:** Roblox `Handles` (Resize style) on the six faces for size and (Movement style) for location along X / Y / Z, plus number
     boxes for each value. A drag sends `Net.TuneRequest` per snapped step through the existing tune path, so the server stays the
     authority and every client and bot sees the change live. The drawn box is `TouchMath`'s own box (the HitboxVisualizer), so it can't
     disagree with the hit test.
  4. **Per box:** Reset to default. **Footer:** Export (`Tune.exportLines`, filtered to the Hitboxes group), the text to give a coder for
     `tools/tune_apply`.
  5. **Studio rows** (input lock ON for the harness, T-107):
     - enter / exit restore everything;
     - a 1-stud face drag changes that size by 1 and moves the centre 0.5;
     - a move drag shifts the centre only;
     - the drawn box = `TouchMath` box within 1e-3;
     - after a change, a real receive / set / block at the new edge hits and just outside misses;
     - a bot's block uses the new size (Bots6);
     - a non-creator's request is refused by the server;
     - a capture of the panel + handles.
     - HUMAN.md line: "press J, resize a box, try it in Practice, then Export".

### T-110 — Animation checks: centre-of-mass balance on grounded poses + angular-velocity spike detector (human 9:20 PM PST Nov 28)
- **Status:** **ACCEPTED 5:15 AM PST Nov 29** (part A: A, ef97569; part B: C, a7cbcc7; CI 754–755 green; Balance 12/12 and AngleSpikes 8/8 fast re-run here). Part A: de Leva table sums to 1, hull + signed margin, explicit exemptions with reasons, the three spec mutations; 8 poses pass with real margin, 4 fail and are pinned in KNOWN with fixes proposed (Q-049 → **A-086 → T-115**, parked with the animation work). Part B: unwrap + spike / out-and-back / swap / low-vis / measured cap; the prototype's 7 swaps reproduced; swap-corrected keys within ±5° (row 1's alignment sensitivity → §10.7c note); game timelines show the QuadOut hold-then-move design, no one-key pop. Was: OPEN — **lane [C]**, after R-086 in the REBALANCE order (offline; no Studio).
- **Human:** "add that Center of Mass balance test for Coder C—make sure it checks that the weighted R15 CoM projects inside the foot support polygon on grounded poses (ready, receive, landing settle) without failing intentional momentum frames like dive launches. Also, let's build an automated check for unnatural angular velocity spikes between frames so noisy video measurements get caught early."
- **Part A — CoM balance (`tests/Balance.spec`, pure helpers in `tests/RigBalance.luau`):**
  1. **Segment masses (de Leva 1996, J Biomech 29:1223, adjusted Zatsiorsky values, male), as fractions of body mass:**
     - Head 0.0694; UpperTorso 0.3229 (de Leva upper + middle trunk); LowerTorso 0.1117;
     - each UpperArm 0.0271, LowerArm 0.0162, Hand 0.0061;
     - each UpperLeg 0.1416, LowerLeg 0.0433, Foot 0.0137.
     - Total = 1.000; add a row for it.
     - Segment CoM = the part's geometric centre from the T062 rig's FK (RigFK). That's a stated simplification; R15 parts are close to segment-length boxes.
  2. **Support polygon:** the convex hull, in the floor plane, of the bottom-face corners of every Foot part within `CONTACT_EPS` 0.05 studs of the floor. With one foot down it is that foot's footprint; with no foot down the frame is airborne, and the test skips it with that reason.
  3. **Check:** project the weighted CoM vertically. It must be **inside** the polygon. Report the signed margin (distance to the nearest edge; + = inside) per frame. Fail when the margin < −0.02 studs (numeric tolerance).
  4. **Poses checked**, every frame at 60 fps of each pose / phase, both mirror sides where they exist:
     - Ready / defensive stance, bump stance (hold), receive charge + contact + follow-through, the ground set, serve hold;
     - recharge;
     - **landing settle**: from touchdown + the landing's reverse-chain end (§10.4: recover by 0.35 s) to the end of recovery;
     - the dive's floor-recovery end pose once both feet are planted.
  5. **Intentional momentum frames are exempt by an explicit list, never a blanket skip.** Each exemption = pose / phase + time window + reason, for example:
     - dive Lunge → KickPeak + drift ("launch and slide: the CoM is meant to be ahead of the base");
     - jump take-off push;
     - the landing impact before settle;
     - the sprint cycle;
     - running take-off.
     - A row fails if any exemption has no reason, or if an exempt window covers a grounded static pose listed in 4.
     - Optional, report only: for exempt frames, print the extrapolated CoM (Hof 2005, x + v/ω₀, ω₀ = √(g/ℓ)) so we can see that the momentum is pointed where the motion goes.
  6. Rows + mutations:
     - today's poses pass, or each failure is listed with its margin in STATUS, and fixes are proposed rather than silently retuned;
     - shift Ready's root 1 stud forward over the toes → fails;
     - a mass table with the head at 0.5 → fails;
     - dropping the exemption list → the dive launch fails, which proves the exemptions are what lets it through.
- **Part B — angular-velocity spike detector (`tests/AngleSpikes.luau` pure + `tools/angle_spikes.luau <file.json>`):**
  1. **Input:** per-frame joint-angle series `{ fps, segments: { name: [ { t, <joint>: deg, ... } ] } }`, the format of `docs/analysis/dive-pancake-angles-2026-11-28.json` (committed now: derived numbers from the human's clip, not the clip). Also a pose timeline sampled from PoseMath / RigFK at 30 / 60 / 144 fps.
  2. **Unwrap** angles across ±180° first.
  3. **Flags** per joint, frame i, ω_i = Δθ · fps:
     - **spike:** |ω_i| > max(`FLOOR` 300 °/s, `K` 6 × the median |ω| of the ±5 surrounding frames, excluding i);
     - **out-and-back:** |ω_i| and |ω_i+1| > FLOOR with opposite signs, and |θ_i+1 − θ_i−1| < 0.3 · |θ_i − θ_i−1|;
     - **L / R swap** per limb pair (legs = hip + knee, arms = shoulder + elbow): the frame-to-frame change with the labels swapped is < 0.5 × the unswapped change, and the unswapped change > 40°;
     - **low confidence:** landmark visibility < 0.5, if the input has it.
     - **Measured input only:** an absolute physiological cap per joint as a sanity ceiling (TUNE constants in the tool, documented with sources in the STATUS). Game timelines are deliberately faster than life (the dive is 1.54 s → 0.32 s), so they get only the relative / out-and-back / swap checks.
  4. **Output:** a list of `{ segment, t, joint, ω, reason }` + a summary. Exit 1 if any flag is raised in a key-pose window.
  5. **First real run:** the Architect's prototype flags single-frame **leg L / R swaps inside 3 of the 8 §10.7c key windows** (t = 10.37, 10.70, 11.73 in step5; also 4.83, 4.87, 5.77 legs and 6.03 arms in step4). §10.7c took 5-frame medians with the step / kick leg picked by pose, not by label, so the keys should be robust. **Verify that:** re-derive the 8 keys with swap-corrected series (relabel the flagged frames) and report each column's change. Within ±5° → note it; more → a Q with the new values. The dive targets don't change without the Architect.
  6. **Game timelines:** run on every one-shot / phase sequence in Config.Animation at 30 / 60 / 144 fps (the "popping between keys" check T-106 part 2 does by eye). Report the flags; a real pop is a minor fix in the same task if it's a one-key change, otherwise listed for lane A.
  7. Rows + mutations:
     - a clean sine passes;
     - an injected one-frame +40° spike is flagged;
     - an out-and-back is flagged;
     - a fast but smooth swing (the spike arm at game speed) is not flagged;
     - a ±180° wrap is not flagged;
     - an injected L / R swap is flagged;
     - a low-visibility frame is flagged.
     - Mutations: no unwrapping fails the wrap row; K = 1000 fails the spike row.
- **Acceptance:** both specs green and mutation-checked; STATUS lists the balance margins per pose and the spike-flag summary for the reference + game timelines; CI green.

### T-109 — Block lean: holding A / D while blocking rolls the whole character 25° toward that side (human 9:10 PM PST Nov 28)
- **Status:** **PART 3 ACCEPTED 11:10 PM PST Nov 28** (A, a724e54; CI 728 green; BlockLeanRemote.spec 4 / 4 re-run here). The server writes `NetBlockLean` (−1 / 1, nil upright) from each accepted RootReport and, for bots, through BotService's single `setBlockLean`. BodyAnimator's remote path, the visualizer and replays (AnimSource attribute) roll the body by it. Studio: press to the others' view took ~65 ms; the bot rig rolled exactly ±25.00° in one frame, and junk values drew upright. **R-088 (minor, lane A):** gate the remote draw on NetPose = Block + airborne, and clear the attribute on a dropped report or the fall-back. **Owed:** the 2-player view (HUMAN.md R-056 2-client test). **T-109 is done** except R-088 and that owed row. Earlier: **PART 2 ACCEPTED 10:28 PM PST Nov 28** (A, f1a1c8a; CI 724 green). A / D (and the arrows) held while blocking in the air → lean side, through the T-107 gates. The press frame counts from the sweep start, so the server judges the same side. The Block request and RootReport carry it. The **whole body** rolls about the root (arms unchanged). Found in Studio: the normalized avatar uses AnimationConstraints, not Motor6Ds; both are handled, and there's a row for each. **Part 3 (A, small, next after the current R-087 / R-080 rows):** other players' and bots' lean drawn for everyone: a `NetBlockLean` attribute set by the server from the RootReport side / `bot.blockLean`, an AnimSource AttrName, the replay field, and the visualizer's remote boxes rolled. Needed before B turns `Bot.BlockGlide` on in game, and for 2-player play. Earlier: **PART 1 ACCEPTED 9:40 PM PST Nov 28** (C, 4fd1792; CI 717 green). The box rolls about the facing axis through the root; right = facing × up was checked by hand. Upright = the old box bit for bit. The lean is instant (`blockLeanAt`: on at the press frame, off at the release). The payload is validated −1 / 0 / 1 with a finite `leanAt`. The server uses the side only if it was held at the rewound contact. The deflection is untouched. **R-087 (minor):** server-resolved blocks and the feint still use the upright box. Part 2 (A) after T-096 part 2. Was: OPEN — **part 1 lane [C]** right after T-108 part 2. B's T-104 part 2 uses its box. **Part 2 lane [A]** right after T-096 part 2.
- **Human:** "holding a or d to glide also tilts your block in that direction by 25 degrees"; "imagine ur character just rotates against an axis that way your arms arent moving your whole character moves and the ball is still deflected the same way". Spec: GDD 3.7 "Block glide + lean".
- **Part 1 (C, pure + server):**
  1. Config `Block.LeanAngle = 25` (TUNE, degrees) with a TuneList entry and range. **No lean time: the lean is instant** (human 9:15 PM: "the rotate is instantaneous it has no travel time").
  2. `TouchMath.blockBox(root, hitboxMult, lean?)`, where `lean` is −1 / 0 / 1 (the held side: −1 = left, +1 = right, 0 / nil = upright, bit-identical to today). It rolls the box about the root's facing axis through the root position by `lean × LeanAngle`, and the box rotates with it. `blockTopY` and the visualizer use the same function.
  3. **The deflection is unchanged:** the block's outgoing direction / speed code ignores the lean. Add a row for that.
  4. Lean state = the held side, instantly: A only → −1, D only → +1, neither, both or grounded → 0. The client sends the held side (−1 / 0 / 1) in the block touch request. The server validates it (integer −1..1, otherwise refused; only while airborne in a block). It uses the side held **at the rewound contact time**, from the reported press / release times.
  5. Rows:
     - upright = today's box exactly;
     - ±25° box corners;
     - a ball at the top-side reach that only the leaned box touches, and one at the far low edge that only the upright box touches;
     - deflection identical with and without the lean;
     - the lean switches on the press frame and off on the release frame, at 30 / 60 / 144 fps (no in-between angles);
     - payload fuzz (NaN, 2, "x" refused).
     - Mutations: a lean that also turns the deflection fails; a box that rolls about the wrong axis fails.
- **Part 2 (A, client + Studio):** InputController maps A / D held during a block to the lean side, with no new key. The air-control glide already comes from movement input, so verify it isn't cancelled while blocking. BodyAnimator / RigFK roll the **whole character** about the root's facing axis by the lean fraction, with the arms unchanged relative to the torso. The hit-box visualizer shows the rolled box. Studio rows, **input lock ON (T-107)** if the human's character is used:
  - hold D while blocking: root roll 25 ± 1°, box corners match part 1, glide speed matches the air control;
  - release: upright on the next frame (no travel);
  - a ball at the leaned top edge is blocked, and its deflection matches the upright block's;
  - a side-view capture.
  - HUMAN.md feel line: "block and hold A / D: does the instant 25° lean feel right?"
- **Bots:** T-104 part 2 chooses square / lean left / lean right per block (situational) using this box.

### T-108 — Self-learning infrastructure, built now: drills, CMA-ES tuner, fair comparisons, a league of past champions (human 8:30 PM PST Nov 28: "build all that except the google cloud thing")
- **A-090 item 2 ACCEPTED 5:00 PM PST Nov 29** (C, 9626a93): the guarded pin drills start from a real serve (serve code factored out of `rally`, hash-neutral, checked on 3 matches). 60-match guard: **pinLine PASS** (dug gap 15.4 → 4.3), **pinCross PASS**, 0 / 200 void, defenders-to-base medians within 1 stud. The defence medians stay report-only (no gate needed). **Part 6 pilot unblocked** (C claimed 4:58 PM). - **A-090 items 1 + 3 ACCEPTED 9:40 AM PST Nov 29** (C, fae63f1): the guard compares the drill's own situation (first ball, pass ≥ 0.85, pin rotations), cache v2. At 60 matches: **pinCross PASS** (filtered n 408), **pinLine still REFUSE** (the drill's defence digs 15.4 % vs 0.0 % in matches) → A-090 item 2 (serve-started drills) next. deepCorner unguarded (n 5). - **Status:** **PART 5 ACCEPTED 9:19 AM PST Nov 29** (C, 17e37a6; BotTune fast re-run here, passes): a league of past champions (`.cache/tune/league/`, snapshotted into the state). A champion that passes the vs-defaults check plays the current champion + a seeded sample, paired against the defaults vs the same opponents. The gate: the disqualify rules on league matches + a ban when the pooled gain's CI lies entirely below 0 (the 'trick' row: +0.3 vs the defaults, −0.6 vs real opponents → banned). Held-out league table in the report. **Next: part 6 pilot after A-090** (C claimed A-090 at 9:14). Earlier: **PART 3c ACCEPTED 8:59 AM PST Nov 29** (C, 6a25a6f): class-forced drills (the hitter's own targets, classDenied plays on), `*Cell` variants + tip unguarded, the Newcombe realism guard with a fingerprint-keyed cache and the bot_tune gate. **Both pin drills REFUSE** at 20 matches (the drill's defence digs ~15 points more) → **A-090**: filter the match side to the drill's situation; if it still refuses, start the drill from a real serve; up to 60 local matches. Part 6's pilot waits for a guarded "pass" drill. **A-089 item 1 ACCEPTED** (cc8bdc1: second guard scene, vacuous-champion adoption rule). Earlier: **PART 4b ACCEPTED IN CODE 6:50 AM PST Nov 29** (C, 089060a): a full-match check every K generations. The champion plays paired 6v6 matches against the defaults, with the same seed / fps / clock phase / latency and its team alternating A / B. Per-team side-out / kill / dig come from MatchRecord.summarise's rules. It's a gate, not a fitness term: a failing champion is banned and the run reverts to the last one that passed. Resume and the hash cover it, and held-out matches are in the report. 7 rows + 2 mutations; C's check_all PASS 1353. **R-103 (minor):** the zero miss tolerance bans an equal champion ~40 % of the time → a sign test; do it with R-102 before part 6. C's pilot note is adopted: rallies ≥ 25, matches ≥ 8, and the paired point share is the stable number. Earlier: **PART 4a ACCEPTED IN CODE 6:15 AM PST Nov 29** (C, 9e2ebe9; CI 763 green): run-file validation (Zone / fairness / physics refused), per-generation CRN instances cycling 30 / 60 / 144 × 2 clock phases with the defaults in the same batch, paired gain on both-valid instances, disqualify (invariant / rejects / reachable misses), exact resume (`%.17g`), worker slicing = serial; BotTune 7 fast + Drills slow re-run here. **But the champion is the max single-batch training score → R-102** (a pilot of 56 candidates would crown ≈ +0.36 from noise): fix before part 6. Visible-state guard → **A-087 item 3** (C moves the R-075 row into `tests/VisibleStateGuard.luau`). **PART 3b ACCEPTED** (C, 554351c): `MatchSim.drill` + `resetRally` (moved code, hashes bit-identical), the forced-attack hook (bot's own aim still drawn; `buildSpikeTo` at `speedPower` = the same speed `buildSpike` uses, checked), library v1, classifiers, `fromHeatmap`, tools/drill. The realism guard didn't hold (Q-051) → **A-087 items 1–2: force the class from the bot's own targets, a denied class plays on, the guard is a CI test (part 3c)**. Next for C: R-102 → the Q-052 move → part 3c → 4b → 5 → 6. Earlier: **PART 3a ACCEPTED 5:15 AM PST Nov 29** (C, a509258; CI 759 green): the A-073 `scope(team, fn)` hook on Plan / Check / Reaim adapters (moved code only; read the three loops: the possession gates stay outside the scope, `st.key` resets unchanged), MatchSim `teamParams` validated by BotParams, the isolation spy row (every call for A sees 0.5, for B 0) and both mutations; no-params hash unchanged. TeamParams fast row re-run here. Owed: refresh `tests/ShardTimes` for the 3 new slow rows in part 3b's commit. **Next: part 3b drills (claimed 04:57).** Earlier: **PART 2 ACCEPTED 9:20 PM PST Nov 28** (C, cc03de2; CI 715 green): opt-in CRN streams by purpose × team, reseeded per rally (CRN off = every existing seed bit-identical) and a paired sequential test. Same params → same hash. The isolation row is mutation-checked: a shared rng fails. The per-team hook is Q-035 → A-073 (C adds it when it returns to parts 3–6). Earlier: **PART 1 ACCEPTED 8:55 PM PST Nov 28** (C, 7a53962; CI 714 green). `Tune.withOverrides` is scoped: it is validated, not clamped, nests, pops on error and never fires Changed. BotParams covers the "Bots" group with range refusal and the unit-box encoding. A pure seeded CMA-ES resumes exactly. **C's exclusions are right; keep them out of the tuner:** VirtualLatency (fairness), Difficulty / PracticeDifficulty (the level knob), AirAccel / AirInputDelay (measured player physics: bots must keep the player's physics), ServeDelay (pace). **Next: part 2 (drills + CRN), claimed by C at 8:50.** Was: OPEN — **lane [C]**, right after T-096 part 1b. This builds T-085 stage 1's machinery now, so tuning can start the moment
  the bot features land. **The tuning run itself stays in T-085, after the bot list.** T-085's 3:45 PM guardrails are binding here.
- **Why:** a 6v6 set costs ~1–2 VM-minutes per 100 matches, so "millions of matches" is out of reach. Make each simulated second count instead:
  targeted drills, a sample-efficient optimiser, and noise-free comparisons. No new cloud resources (human: stay within the current quota).
- **Touches bot files only through hooks, so stay narrow:**
  - MatchSim gets a scenario entry point and per-team param overrides.
  - BotBrain / BotTeam / BotDriver keep reading `Tune.get`. Add a scoped per-team override (e.g. `Tune.withOverrides(map, fn)` used by
    MatchSim around each team's planner / driver calls) **without changing their logic**.
  - Tell B in STATUS which lines you touched. If it needs a planner change, ask in QUESTIONS.
- **1. `BotParams` (pure):** the list of tunable bot numbers = TuneList's "Bots" group (+ the T-090 / T-085 lists), each with its TuneList
  range. A param set is a map name → value, validated against those ranges (out of range → refused). Defaults = today's Config.
- **2. Drills (`tests/Drills.luau`, `tools/drill.luau`):** short seeded scenarios started from a constructed state, not a whole match.
  - Each drill = a start state (12 bodies, roles, the ball's trajectory or the touch about to happen) + an end rule (the point ends, or N touches) + a
    score.
  - **Library v1:**
    - (a) a pin line attack vs 1 blocker (the heat map's top cells);
    - (b) a pin cross attack;
    - (c) a tip over the block;
    - (d) serve receive, float + jump, by zone;
    - (e) a set → attack choice from an out-of-system pass;
    - (f) a deep corner spike.
  - **Generated drills:** `drill.luau --from-heatmap <dir>` builds attack drills from a heat map's top N cells (hitter spot, contact window,
    shot to the cell). The weaknesses we measure become the training set.
  - **Realism guard:** for each library drill, its outcome rates (dug / blocked / kill) must match the same situations pulled from full
    recorded matches (MatchLog) within ±5 points. Add a row per drill type. Drills that don't match are refused.
- **3. Fair comparisons (common random numbers):** split `sim.rng` into one stream per purpose (serve, aim, read noise, timing noise…),
  reseeded per rally / drill. A candidate and the champion meet the **identical** situations.
  - Rows: two runs of the same params give the same hash. Changing one param leaves every unrelated stream identical.
  - Paired evaluation: the score difference per drill seed, with a sequential test (stop when the ±95 % CI excludes 0, or at the cap).
- **4. Optimiser (`tools/bot_tune.luau`):** CMA-ES over a chosen param subset (≤ ~12), with bounds from TuneList.
  - Population and generations are set by flags. Resumable from `.cache/tune/<run>`. Seeded. Parallel through sim_sweep's workers (local;
    `--host` only after T-105's live check).
  - Fitness = drill score mix (weights in a run file) + a full-match check every K generations. Score over randomised conditions (frame
    rate 30 / 60 / 144, clock phase, latency on), per T-085.
  - **Disqualify** a candidate with invariant failures, rejected touches, more missed-reachable balls, or a visible-state guard failure
    (the anti-oracle rows must still pass with its params).
  - Output: a champion param file + a report (per-drill gains with CIs, full-match side-out / kill / dig vs the hand-tuned defaults,
    held-out seeds). **It never edits Config.** Adoption is an Architect / human decision.
- **5. League:** an archive of champions (`.cache/tune/league/`). A candidate's full-match check plays the current champion **and** a sample
  of past ones, so it can't learn a trick that only beats itself. The report shows the win rate vs each archived champion.
- **6. Pass:**
  - A pilot: tune 3 params (e.g. block commit, line-defender shift, read temperature) on drills (a) + (b) for 8 generations, local workers.
  - Report: fitness by generation, the champion vs the defaults on **held-out** drill seeds with CIs, a full-match sanity check, and the run
    hash (re-run = same hash).
  - Wall time per generation on the laptop.
  - No Config change. Studio: none (offline).
- **Tests:** BotParams range refusal; the drill builder is deterministic; the realism-guard rows; CRN stream isolation; the CMA-ES step on a
  known convex test function reaching its optimum; the disqualify rules; resume equals uninterrupted.
  - Mutation checks: a shared rng (CRN off) fails the isolation row; no range check fails the refusal row.

### T-107 — Test input lock: the human's real input can't reach a test that uses their character (human 7:12 PM PST Nov 28)
- **Status:** **ACCEPTED 7:55 PM PST Nov 28** (A, 4a18742). Pure `InputGate`: while locked, every real event is dropped, pressed or released, gameProcessed or not; injected events pass. Controls go through a high-priority CAS sink. Good catch: `PlayerModule` isn't under PlayerScripts in this Studio, so `GetControls():Disable()` was a silent no-op (real W walked 24.8 studs on the first try). That also fixes the replay's controls disable. The camera ignores real mouse turns and the wheel. Stillpoint click, replay keys and free cam, tune Esc and settings drag are all gated. The banner shows. 6 rows, including a mutation. Studio: real keys and mouse moved the root 0.0000 and the camera 0.000°; the server got only RootReport; an injected Jump rose 11.68; unlock restores W. **Standing rule 8 is now in force.**
- **Why:** during A's T-099 part 2 session the human's character was serving for team A. The human tabbed into Studio and may have pressed
  keys, and that real input reached the test. Human: "make sure none of my inputs can interfere".
- **Spec (client, Studio-only debug bridge, like InputInject):**
  1. `NetDebugClient.InputLock` (BindableFunction, Studio only): `true` / `false`, returns the state.
  2. While locked:
     - **InputController** ignores every real UserInputService / ContextActionService event (keys, mouse buttons, gamepad, touch), whether
       or not gameProcessed. InputInject actions still work.
     - **CharacterController** movement comes only from injected / harness values: `PlayerModule:GetControls():Disable()`, re-enabled on
       unlock.
     - **The camera ignores real mouse / gamepad turns.** The harness sets the camera itself (FaceRequest / SetFlatLook), so a stray mouse
       move can't change the block facing (R-079).
     - Show a banner: "TEST RUNNING — your input is paused".
  3. Unlock restores everything exactly: controls enabled, camera input back, banner gone. Use pcall-safe teardown. If the session stops
     (Stop / error), the client resets to unlocked on the next Play, because the lock never persists.
  4. Rows:
     - an InputLogic / InputSim row: real-source events while locked produce 0 actions / 0 sends, and injected events still do;
     - unlock restores real input;
     - mutation: a lock that only drops non-gameProcessed input fails.
  5. Studio row: with the lock on, `user_keyboard_input` (W, Space, Q, F) and `user_mouse_input` (a click, a drag) move nothing. The
     character doesn't move, the camera yaw is unchanged, and no TouchRequest / ActionState is sent. An injected Jump still jumps.
     Unlock: W walks again.
- **Harness rule:** standing rule 8 in CURRENT ORDER. Every STATUS for a session that used the human's character states "input lock ON
  (T-107)".

### T-106 — The official dive: the pancake from the human's clip (human 2:35 PM PST Nov 28: "this file … will be the official diving animation copy it as closely as you can")
- **Status:** **PART 2 ACCEPTED 9:20 PM PST Nov 28** (A, 537529b + 99a41d3; CI 716 green). Studio, **input lock ON**, InputInject only. Live real-key dives (straight / right / left) and bots match offline as-played within 2° at all 7 keys. Every §10.7c column is within ±12, except the trunk at Land: on the limit in 2 runs, 1° over in 1 → Q-036 → A-074 refit, folded into T-110. A found and fixed a harness-only kick-hip clamp. The dive-start pop measured 0.67 stud / 1 frame (R-036). The comparison sheet is built; the HUMAN.md feel line is added. **T-106 done except the human's feel check.** Earlier: **A-068 follow-up DONE 7:06 PM** (C, fb8d4e7). KickPeak's kick hip now measures −79.0 vs −79, and Slide −65.7 vs −66, so **every §10.7c column is within ±12**. The exception covers the kick hip only, from KickRise to the recovery start. Mesh row: the kick leg goes at most +0.009 into the torso beyond the standing overlap. Mutation-checked, and the window edges don't pop. **T-106 part 2 (A, Studio) is fully unblocked.** **PART 1 ACCEPTED 6:25 PM PST Nov 28** (C, 425f2ed): 7 measured keys (Lunge to KickPeak plus the drift), reach arm and kick leg on the ball side, the leg slap removed. New tests/DiveAngles measures the same way the reference did, as played, both sides. Every column is within ±12 except KickPeak's kick hip, which A-068 fixes with a dive-only §8 exception (lane C, small follow-up). The floor rules hold (reach hand ≤ 0.142). Mutation-checked: the old platform pose fails, swapped legs fail. `reference/` is gitignored. **Part 2 (A, Studio) is now unblocked.** Was: OPEN. **Part 1 lane [C]** (offline, no Studio), right after T-093. **Part 2 lane [A]** (Studio), right after part 1. The human asked
  for this cosmetic item specifically, so it goes ahead of the queue (rule 7's exception).
- **Spec:** docs/ANIMATION_RESEARCH.md **§10.7c** (the measured key poses, the game timing map, the R15 targets, the tolerances) and
  `docs/analysis/dive-pancake-reference-2026-11-28.png`. **Gameplay is unchanged:** Dive.Duration / Recovery / hit box / pop stay as they are.
- **Part 1 (C):**
  1. Replace the dive keys in `Config.Animation.Poses` / `DivePhases` with §10.7c's: Lunge 0.10, PushOff 0.17, KickRise 0.21, Contact 0.25,
     Land 0.32, Slide 0.39, KickPeak 0.45, then the slow drift and the existing recovery. Drop the hands-together platform and the leg slap
     (DiveLegDrop / DiveLegBounce and their keys in `PoseMath.diveLegKeys`).
  2. Sides: the reach arm = the ball's side (default right); kick leg = same side; step leg = the other. Update `PoseMath.diveReachLeft` /
     the mirror use to that rule, with a row each way.
  3. Re-fit the Root Y offsets with `tools/dive_fit` (nothing through the floor; the reach hand ≤ 0.15 above the floor from Contact on).
  4. New offline rows (RigFK, T062 rig): at every key, each §10.7c column is within ±12° measured on world segments, the same way the
     reference was measured (trunk vs horizontal, hip / shoulder vs the trunk line, knee / elbow flexion). Mutation-check: the old platform
     pose fails, a swapped kick leg fails.
  5. `.gitignore`: add `reference/` (the human's local clips; the clip must never be committed, the repo is public).
  6. No bot / BotBrain change: bots dive with the same animation.
- **Part 2 (A, Studio):**
  1. Practice mode, a dive straight ahead and one to each side. Capture a side view at each of the 7 keys: step the replay, or record and
     scrub. Put the captures in one image next to the reference figure.
  2. Measure the same angles from the live rig (the pose harness) and report a table vs §10.7c.
  3. Watch for: hand through the ball / floor, the kick foot through the body, popping between keys, and the bots' dives looking the same.
  4. If the human has put the clip at `reference/pancake.mp4`, also put the clip and the capture side by side at the same phases.
  5. Then add a HUMAN.md feel line: "dive the pancake in Practice and compare to the clip".
- **Pass:** part 1 rows green and mutation-checked; part 2 table within tolerance; the human's feel check.

### T-105 — Third Coder loop (Coder C) in its own clone + a VM that two sweeps can share (human 1:20 PM PST Nov 28: "sure lets try it out")
- **Status:** **PART 1 ACCEPTED 1:42 PM PST Nov 28** (A, c72cc45 + b36c63b): `start-b.ps1 -Lane B|C`, `Start ProjectNET C.bat`, coder-loop lane C with its own lock / log / title and a header carrying the lane C rules, prompt lanes A / B / C, `loop-c.*` gitignored, `.simhost` copied from B, a `-SetupOnly` clone made, and it never starts Rojo / Studio. The human starts it. **PART 2 ACCEPTED IN CODE 2:20 PM** (C, cb7c530, CI ✅ run 46195592888): per-run worktree, VM-wide flock taken before the fetch, leases plus a marker, a pure `stopDecision`, an R-078 fallback when the release can't be read, `--no-stop` keeps the marker. The stubbed rows cover every stop case, including the A/B overlap. **R-081 (minor):** a dead PID must not count as live for 3 h. **Owed (C):** R-081, then the overlapping live check. Run it only once B's clone is past cb7c530: B claimed step 5 at 2:02, before part 2 landed, so B's sweeps this iteration still use the old checkout-moving script. Check B's STATUS / claim first. Not exercised on the real VM yet: `stat -c %Y`, `kill -0`, `git worktree`. Until the live check passes, the PROTOCOL rule stands: only B uses `--host`.
- **Milestone:** tooling
- **Why:** the Architect's estimate is ~25–35 % faster overall. Lane B's queue is the long pole, and much of it is one serial chain through the
  bot-brain files. Lane C takes the work outside those files (see PROTOCOL.md "Third Coder").
- **Part 1 — launcher (like T-074):**
  1. `tools/start-b.ps1` gains `-Lane B|C` (default B). The clone is `..\project-net-<lane lower>`, and the window title, identity, rokit install and
     `-SetupOnly` work as for B. It never starts Rojo, the keepalive or Studio. If `.simhost` exists in B's clone and not in C's, copy it
     (it's gitignored, and `allow_start` comes with it). New `Start ProjectNET C.bat` → `start-b.ps1 -Lane C`.
  2. `tools/coder-loop.ps1`: `ValidateSet("A","B","C")`. C gets its own `coord\coder\loop-c.lock`, `loop-c.log` and title "Project NET - Coder C (leave open)".
     Its lane header is B's text with "Coder C / lane C", plus "stay out of BotBrain / BotTeam / BotDriver / MatchSim unless the task says so".
     `tools/coder-loop.sh`: the same, if it has lanes.
  3. `tools/coder-prompt.md`: lanes A / B / C. Coder C follows every Coder B rule (no Studio, no Rojo, Studio rows owed to lane A). It uses the claim
     letter C, and the empty-lane rule is PROTOCOL.md's.
  4. `.gitignore`: `coord/coder/loop-c.*`.
  5. HUMAN.md (the coder writes it): "double-click `Start ProjectNET C.bat` once". Note that `.claude/settings.json` applies to it as well.
- **Part 2 — the shared sim VM (Coder C):** today two `--host` runs would break each other:
  - both use the one checkout at `SimSweep.REMOTE_DIR`, and each `git checkout --detach <sha>` (plus the EXIT trap's `checkout main`) moves
    it under the other;
  - a run that started the VM stops it on exit even while another run is still using it.
  - **Fix:**
    - (a) every remote run works in its own `git worktree` under `/home/sim/runs/<run id>`, which it removes on exit. The main checkout is
      never moved.
    - (b) runs take a VM-wide `flock` around the sweep, so two sweeps queue instead of each getting half the cores. Print "waiting for
      another sweep" while queued.
    - (c) each run holds a lease file in `/home/sim/leases/` from start to exit. **Stop the VM only when no other live lease exists.** A
      lease older than 3 h with no live PID is stale. The last run out stops the VM if any sweep started it (a marker file on the VM). A VM
      the human started is never stopped.
  - **Rows:** the generated remote script uses a worktree and never checks out in REMOTE_DIR. Stop logic with a stubbed runner: my lease only
    → stop. Another live lease → no stop. Only a stale lease → stop. Human-started VM → no stop. Mutation-check the lease test.
  - **Live check:** two `--host` sweeps of 10 matches each, from B's and C's clones, overlapping. Both reports must equal the same seeds run
    alone (determinism hash), and the VM must be stopped once, at the end.
- **Pass:** part 1: run `start-b.ps1 -Lane C -SetupOnly` (or ask the human to). The clone exists, and C's first iteration claims a lane C item
  (or reports IDLE) while A and B keep running. Report the three loops' log lines. Part 2: the rows and the live check above.

### T-104 — Bots use running jumps for spikes and blocks, with the same jump physics as players (human 8:30 AM Nov 28)
- **Status:** **Owed Studio rows DONE 2:20 AM PST Nov 29** (A, e0d35e0 + 1437892): glide along the net (X drift 0.00 on 25 jumps), lean toward the crossing, 0 net faults, running hitters slide 0.00 ✅; 1 glided Block `stale` → **R-095**. Pre-dive toward the net: 7 dives, 0 rejections; the 0.3 pin can't be provoked from outside the brain, so `BotDriver.spec`'s pin row covers it (accepted); balls < 1 stud from the net are never played → **R-094**. **Part 2c also gets A-082:** running attacks pick their take-off delay for a full-charge contact (target ≥ 40 % running where a run-up fits; first report which gate refuses today's retry). Earlier: **PART 2 (glide + lean) ACCEPTED IN CODE 12:25 AM PST Nov 29** (B, a49838f + 84d7b56 + 3d85cf2; CI 730 green): `Bot.BlockGlide 1` by the 60 × set sweep (stuff 2.9 → 8.1 %, block touch 7.1 → 14.1 %, side-out 57.1 → 56.9 %, 0 invariant fails, hash bb7a0293; `BlockGlide 0` = a78451de exactly). Reachable misses doubled (222 → 409) → A-077 item 2. Owed (lane A): the Bots6 spectate glide row. **Part 2c OPEN (lane B, after R-063 + R-069):** the running / swing block below (sprint along the net, take off running, scored vs standing by lanes removed) and A-067's charging-bot movement, neither in 3d85cf2. **PART 1 ACCEPTED IN CODE 8:55 PM PST Nov 28** (B, 2de6cac + ef5045c; CI runs 713 / 714 green). Running attacks use the measured carry (0.186 s / 2.47 studs). Take-off and landing stay ≥ 0.6 from the net. The run-up costs stamina. The new sim net-plane invariant caught a real pre-dive net crossing, now pinned and mutation-checked. Measured at 60 × set: 0 invariant fails and 0 rejected touches in every arm. Kill % holds (64.3 → 64.4); side-out drops 61.8 → 57.1. The new default hash is a78451de; `RunAttack 0` / `ReadRun 0` reproduces e9455906. Owed (lane A): the Bots6 spectate row. Q-034 → A-072. Before: (**8:10 PM PST Nov 28: part 1 code reviewed (B, 2de6cac): looks right.** The Architect re-checked the carry math by hand:
  released at take-off at 24.4 → stops in 0.186 s after 2.47 studs (measured 0.17–0.20 s, 2.4). The take-off and landing net-plane checks,
  the run-up stamina, the choice and the running read are all there. RunAttack 6/6 and BotDriver 35/35 re-run here. **Not ACCEPTED yet:**
  B's STATUS hasn't been posted, and neither has the metrics block: running share, median contact height, kill / block / dig %, net /
  centre-line violations = 0, stamina empties per set, the R-077 read-error table re-run with running on, and the new default hash. CI
  hasn't run the tests either (R-085).) (A-067, 5:50 PM Nov 28: **part 2 also lets a charging bot move the way a player may while holding the jump charge**. Today a bot's standing charge roots its feet, a body rule players don't have. Add a parity row, then re-measure T-090 part 9 ON.) **Part 0 ACCEPTED 9:20 AM PST Nov 28** (A, 5f0f8fc). Parts 1–2 (lane B) OPEN, with T-090 part 9 (now first in lane B).
  - **The measured model is binding for parts 1–2:**
    - running apex 14.66 full / 9.09 tap, standing 12.87 / 6.91;
    - air time 0.98 / 0.80 s;
    - air control `v ← v + clamp(target − v, 144 studs/s² × dt)`, target = WalkSpeed (24.4 with Sprint, else 16) × input direction;
    - input takes effect 1 frame after release; the feet leave ~3 frames after release;
    - releasing W at take-off stops the carry in 0.17–0.20 s (2.4 studs) and **keeps the running apex**.
  - So the bot's net-crossing guarantee is simple: drop the input ≥ 0.2 s before the root would reach the no-cross margin.
  - A Z-only block drift is a choice. Players can steer, so bots may use the same air control, never past the net plane.
  - **In-air block glide + lean (human 9:05 / 9:10 PM Nov 28: "just holding a or d when your blocking to follow the attacker or ball"; "it's just dependent on the situation", and holding A / D "tilts your block in that direction by 25 degrees", the whole character rotating, with the deflection unchanged; GDD 3.7). It is a situational choice, not always on.** Each block plan considers three options: stay square, glide + lean left, glide + lean right. It picks the one whose box (T-109's `TouchMath.blockBox(root, mult, lean)`) best covers the predicted contact. Glide only when the hitter / ball moves along the net, or when the lean is needed to reach. The bot uses the player's own air control (part 0's measured `v ← v + clamp(target − v, 144·dt)`), never past the net plane.
    - Re-read in the air at the bot's normal read rate, with reaction delay and read noise, visible state only, so it can't track the contact perfectly.
    - Rows: a hitter drifting 3 studs along the net after the bot's take-off. The gliding block meets it, and a block locked at take-off misses. The glide target is never past NET_MARGIN, and the speed never goes above the player's air speed.
    - Mutation: no air steering fails the drift row.
    - Sweep vs the current default: block touch %, stuff %, line-shot kills (the heat map's hot cells), net faults = 0.
    - Studio (A): spectate 20 blocks; the blockers visibly slide with the hitter.
- **Milestone:** M7 / AI
- **Human:** "do the bots even try to do a running jump for blocks and spikes? If not they should."
- **Verified in the code:** they don't.
  - `planAttack` is called with `running = false` for every attack (BotBrain ~1068, ~1632). Only the jump serve uses `true` (~2066).
  - `blockTask` hard-codes `running = false` (~1109).
  - Per GDD 3.3, a running take-off (sprinting ≥ 20 studs/s) jumps higher:
    - full charge 14.8 vs 13.0 standing;
    - tap 9 vs 7.

    So bots spike and block lower than a human can, and their blocks can't travel along the net.
- **Part 0 — measure the player's running jump first (A, Studio, InputInject):**
  - The bots must use **the same physics as players**, so we need the human controller's real profile:
    - horizontal speed through the flight when W is **held** vs **released** at take-off;
    - apex vs GDD (14.8 / 9);
    - how far forward a full running jump carries the root;
    - air control: how fast a player can stop or steer in the air.
  - 5 jumps each way, a table in STATUS. That becomes the bot's kinematic model (no guesses).
- **Part 1 — running attacks (B):**
  - `planAttack` also plans a running take-off: a straight run-up (≥ `BotBrain.RUNUP` of sprint, stamina permitting).
  - The flight uses the **measured** horizontal profile from part 0: momentum carried, then the air-control slowdown a player gets by
    releasing W.
  - The take-off spot is chosen so the body never crosses the net plane or the centre line (GDD faults: net touch, crossing space)
    before or after contact. That's a hard constraint, with a test row.
  - The planner scores standing vs running by the plan's value (contact height → open cells / speed from `attackAim`), feasibility and
    stamina. A running approach is the default when there's room and time, as a human hitter would do.
  - The approach angle can be along the net (for pins), which also makes the hitter's visible approach readable (T-100's cue).
  - **R-077 item 3 (with this part):** the defence's read (`BotBrain.readContact`) assumes a *standing* jump. Once hitters run, the read
    must also model a running take-off from the visible approach (sprinting toward the set → the measured running apex 14.66 / 9.09 and the
    carry), or the read goes late on every running attack. Rerun the R-077 read-error table with running attacks on.
- **Part 2 — running blocks (B):**
  - A blocker may sprint **along the net** (Z only, never toward it) and take off running. This is a swing / run block: higher
    (14.8 full) and still drifting along the net in the air, so it can close a gap late (part 9c's "late block" gets better).
  - It uses the same measured air profile, and Z drift only. Rows: no net-plane crossing; the drift along Z matches the profile.
  - The block-spot search (part 9c) scores standing vs running options by the lanes removed.
- **Tests:**
  - running vs standing apex = GDD 14.8 / 13 and 9 / 7;
  - the run-up stamina cost;
  - the net-plane / centre-line constraint at contact ± the flight;
  - the planner picks running when there's room and standing when there isn't (no run-up room, low stamina);
  - the block drift is along Z only.
- **Metrics (60 matches / arm on T-095):**
  - the share of running attacks / blocks;
  - contact height (median);
  - kill % / block touch % / dig %;
  - net / centre-line violations = 0;
  - stamina empties per set (shouldn't explode).
- **Studio (A):** Bots6 spectate, 20 attacks. Hitters visibly approach and take off running; blockers shuffle-run along the net and
  jump; a capture; no net faults.

### T-103 — CI minutes diet: don't run the full CI for coord / docs-only commits; cancel superseded runs; cache tools (human billing stop 10:38 PM)
- **Status:** **ACCEPTED in code 8:27 AM PST Nov 28** (B, 9ef8bbd): `paths-ignore` coord / docs / md on push + PR, `concurrency` cancel-in-progress per ref, setup-rokit `cache: true`; every check kept. The Pass rows wait for the human to restore billing.
- **Milestone:** tooling
- **Why:**
  - At 10:37 PM PST (Nov 27), GitHub refused to start the CI job: "recent account payments have failed or your spending limit needs to be
    increased". The private repo's Actions minutes ran out.
  - Every push runs the whole ~2.5–3.5 min pipeline, including each coder's claim / STATUS commits and every Architect commit, which touch only
    `coord/**` or `docs/**`. Those are more than half of all runs.
- **Spec (`.github/workflows/ci.yml`):**
  1. `on.push.paths-ignore` and `on.pull_request.paths-ignore`: `coord/**`, `docs/**`, `**/*.md`. A commit touching only those runs nothing.
  2. `concurrency: { group: ci-${{ github.ref }}, cancel-in-progress: true }`, so a burst of pushes runs only the newest.
  3. Cache the rokit tool binaries (`actions/cache` on the rokit dir, keyed by `rokit.toml`), so the install step stops re-downloading.
  4. Keep every check that runs today; nothing is skipped for code commits.
- **Process (until CI is back, and after):** the local checks before every commit (CLAUDE.md, plus `tools/analyze.sh`) are the gate. CI is
  the backstop. Report "CI: not run (billing)" in STATUS while it's down.
- **Pass:**
  - a coord-only commit starts no run;
  - a `src/` commit runs the full job;
  - two quick pushes → the first is cancelled;
  - the cache hits on the second run.
  - Once the human restores billing.

### T-100 — Defensive instinct: settle at the hit, read the hitter's body, stand between two threats (human 8:45 PM)
- **HUMAN ANSWER (10:45 PM PST Nov 28): "Defenders can dig spikes yes if they pre dive often in games reacting to a full powered spike is impossible unless you predict".** The spike speed stays: it's the real game. **Digs come from prediction:** reading the hitter (approach, body, arm, where they look) and committing early, with a pre-dive / early move. Getting faked out sometimes is part of it. That makes this task the main lever on defence, ahead of more blocking work. Measure the dig % of pre-dived vs reacted balls, the read-commit time before contact, and the fake-out rate. Keep the visible-state-only rule (R-075 anti-oracle).
- **Status:** (A-067: a known gap to solve here: readContact's feasibility is measured from `now`, so as time passes the read contact drifts later, by p90 0.08 s. A hitter-approach read, using run-up velocity, fixes that without a fudge.) OPEN — **lane [B]**, after T-097 (it scores positions on the same board). Studio look by **lane [A]**.
- **Milestone:** M7 / AI
- **Human 8:45 PM PST** approved ideas 1–3 of the Architect's list ("everything except team play and learning").
- **Spec:**
  1. **Settle (split step) at the hit:**
     - A defender that has stopped moving ("settled", flat speed ≤ `Bot.SettleSpeed`, TUNE) at the hitter's contact reacts
       `Bot.SettledReactionGain` faster (TUNE, e.g. × 0.8) than one still running. A moving one pays the full reaction plus a
       `Bot.MovingReactionPenalty`.
     - Put it in R-069's shared movement model, so the planner and the body agree.
     - Defenders time their read moves to **arrive and settle** by `contact − Bot.SettleLead` (TUNE ~0.1 s), unless a later read is
       worth more (T-097 value).
     - A human's settle state is visible and read the same way (no special-casing).
     - Rows: a settled vs moving defender at the same spot → reach differs by the gain; the arrival plan ends with ≥ SettleLead of
       stillness.
  2. **Read the hitter's body (visible cues only):**
     - The lane read (`laneOdds`) also takes the hitter's visible approach angle (run-up direction), shoulder / facing yaw at take-off,
       and arm-swing timing (early / late vs the set).
     - The read accuracy is scaled by difficulty: cue noise ∝ (1 − d).
     - It never reads `task.aimCommit` or any hidden plan. Cues are the same fields a human sees on the rig.
     - Rows: a hitter whose committed yaw points line → the line lane's odds rise; with cue noise at d = 0 the read is no better than
       geometry alone.
     - Note: the hitter commits its yaw at AimCommit (part 8), so the cue is honest and readable 0.15 s before contact.
  3. **Stand between two threats when the read is split:**
     - Score a defender's spot by the **expected and worst-case** coverage over the likely lanes. Mix them as
       `(1 − Bot.HedgeWeight) × expected + HedgeWeight × min over lanes with p ≥ Bot.HedgeMinP` (TUNE).
     - So with a 50 / 50 line / cross read the defender stands where it can reach both, not on one guess.
     - Rows: 50 / 50 two-lane read → a spot within reach of both; 90 / 10 → the spot of the likely lane.
- **Metrics (T-095 runner, 60 matches per arm, phase-averaged, the T-099 heat map before / after):**
  - dig %, kill %;
  - "unreachable" share of kills (the 92 % from the 8:40 analysis should fall);
  - settled-at-contact % of defenders;
  - kills in "read-split" attacks.
- **Studio (A):** Bots6 spectate, 20 attacks. Defenders visibly stop and settle as the hitter swings; a capture.

### T-101 — Attacking smarts: shot variety, smarter setting, passes that set up the next touch (human 8:45 PM)
- **(8:24 PM human, GDD 3.5 "Total freedom"):** shot variety includes attacks from anywhere (pipe, slide, back-row) by any player, and second-ball attacks / dumps by whoever sets. No designated positions.
- **Status:** OPEN — **lane [B]**, after T-096 parts 1 + 3 (tempo exists first). Studio look by **lane [A]**.
- **Added 3:20 AM PST Nov 29 (A-084, from C's Q-046):** the receivers' first attack after a serve is close to fixed per serve. Report `tools/serve_split`'s `repeats` (first attacks in their serve's most common 6-stud cell; 39 % off at 808893e) before / after on the 60 × set; it must not rise, and shot variety should lower it.
- **Milestone:** M7 / AI
- **Human 8:45 PM PST** approved ideas 4–6. **Spike speed stays as it is (A-052):** the bot only chooses *when* to use full power;
  the mechanics don't change.
- **Spec:**
  1. **Shot variety.** The hitter's choice (at the AimCommit read) adds these options, scored by expected point value against what it
     sees:
     - **Tip / feint** (GDD 3.6 Feint, RMB while charging) into the open short area behind the block, when the defence is deep.
     - **Deep shot** to the baseline when the defence is shallow.
     - **Roll / off-speed** (a lower charge) when the defenders are settled for power.
     - **Tool the block:** aim off a blocker's outside hand so the ball deflects out (scored with BlockResolve's deflection; 33
       accidental block-outs already happen in 20 matches).

     Mixing:
     - a softmax over options with `Bot.ShotTemperature` (TUNE);
     - an anti-pattern term: the same shot from the same spot gets less likely as it repeats (keeps the defence honest; it's not
       hard-wired);
     - lower difficulty = a narrower repertoire.
     - Rows: deep defence → a tip is likely; a shallow defence → a deep shot; repeated the same shot → its odds fall; tooling: a ball off
       the outside hand lands out.
  2. **Smarter setting:**
     - The setter scores each available hitter / tempo by the block it will face: the number of blockers who can close in time (from
       their visible positions and speeds), a late middle, a one-on-one. Fold it into the existing `SetValue − BlockerCost × blockers`.
     - **Setter dump:** on the second touch, if the blockers are off the net or the near zone is open, the setter tips it over (a
       second-touch Feint by the setter, legal under GDD rules: it's an attack on touch 2).
     - Rows: a hitter facing 0 blockers vs 2 → chosen; blockers back off the net → the dump is likely.
  3. **The pass sets up the next touch:**
     - The receiver aims the pass at a spot and height that lets the setter run the planned tempo (T-096), not just "near the setter".
     - Value = the set options it enables.
     - Rows: a perfect-pass spot enables a quick set; an off-target pass removes it.
- **Metrics (60 matches / arm):**
  - shot mix (power / tip / deep / roll / tool) and kill % per type;
  - block-out kills;
  - one-on-one / zero-blocker attack %;
  - setter dump %;
  - pass → quick-set %.
  - The heat map should spread out (no single cell > 10 % of kills).
  - **Rally variety (A's 8:55 PM note: the same rally repeated almost exactly 3 times in Studio; difficulty-1 bots are near-deterministic
    given the same server and rotation):** the share of rallies whose touch sequence (kinds + toucher roles + landing cell) repeats an earlier one
    in the match should fall well below today's. T-101's and T-102's anti-pattern terms are the fix; measure it.
- **Studio (A):** 30 rallies spectate; at least one of each shot type seen; a capture of a tip and a block-tool.

### T-102 — Serve with intent: target seams, weak passers and the hitter; choose float vs jump (human 8:45 PM)
- **Status:** **PART 3 STEPS 2 + 2b ACCEPTED 3:20 AM PST Nov 29** (C, 36e339e `tools/serve_split` diagnosis; 808893e bit 8 control arm, off hash 7683bcbc unchanged). On today's tree the floater-aim gap is gone (off 60.8 / intent floater 59.8 / control 62.4 %); step 1's +17 came from a few repeated first-ball exchanges. **A-084:** no BotServe aim change; Q-043 item 3 and A-078 step 2 dropped. **PARKED** until R-063 fix 1 + R-093 are accepted, then one 60 × set measurement (off / 7 / 1 / 4 / 8, bootstrap CIs by match, `--gha` if permitted). `Bot.ServeIntent` stays 0. Earlier: **PART 3 STEP 1 ACCEPTED 2:20 AM PST Nov 29** (C, c20de2f): `Bot.ServeIntentParts` bit mask (1 style, 2 floater aim, 4 jump aim; default 7 = part 2), off hash unchanged. 20 × set: off 52.0 · all 61.6 · style 56.9 · **floater aim 69.3** · jump aim 51.2 % side-out → the floater aim is the culprit. **Next (A-081):** floater-aim diagnosis, then the path-margin / flight-time fix; jump aim kept. `Bot.ServeIntent` stays 0. Earlier: **PART 2 ACCEPTED IN CODE 1:20 AM PST Nov 29** (C, 172771e; CI 733 green): receiver ids / hitter flags (order matches `BotBrain.defenders`, checked), the serve → pass tracker, the jump-serve aim in MatchSim and BotService behind `Bot.ServeIntent`; off-hash unchanged (dd954561 both ways). The 60 × set (local) says **keep it off**: side-out 54.9 → 62.6 %. **Part 3 OPEN (C, A-078):** split the arms (floater aim / jump aim / style mix), fix the culprit, real serve errors ≤ 10 %, flip only if side-out drops below the off arm. Studio look (A) only once it's on. Earlier: **PART 1 ACCEPTED IN CODE 10:50 PM PST Nov 28** (C, 90ded2b). Pure `BotServe`: slack = reach − flight, seams, the weakest passer from a caller memory, the hitter, deep corners, honest line risk from the aim error, style by back-line depth, softmax mix with an anti-repeat. `serveTask` calls it only when `Bot.ServeIntent` ≠ 0; the default 0 is the old code. 20-set local: within noise, 0 aces (receivers reach every floater). **Part 2 (C, A-076):** wire the jump-serve aim + pass memory, then a 60 × set sweep on `--gha`. Earlier: OPEN — **lane [C]** (REBALANCE 9:00 PM; was lane B). It comes after A-066 in C's order. **Build it as a new pure module `BotServe.luau`**: target scoring, style choice, risk and mixing. `BotBrain.serveTask` / `jumpServePlan` only call it. The receivers' visible positions and the per-team pass-quality memory come in through a small view argument, not by reading BotTeam internals. Rows as in the spec, plus: with `Bot.ServeIntent 0` (new switch), the sim hash equals the current default. Sweep: 60 × set, ace % / serve error % / pass quality / side-out vs the default hash. Studio look by **lane [A]**.
- **Milestone:** M7 / AI
- **Why:** 0 aces in 802 simulated points (8:40 analysis). The serve never matters, so receiving is never tested.
- **Spec:**
  - The server scores serve targets on the receiving team's visible positions:
    - **seams** between two receivers (where both need > `Bot.SeamTime` to reach);
    - the **weakest passer** (the lowest pass quality so far this match: what the serving team has seen, kept per team);
    - the **hitter about to attack** (serving at them disrupts the approach);
    - **deep corners** vs short.
  - The style (float / jump serve, GDD 3.4) is chosen by the receivers' depth: a jump serve at a shallow line, a float to the seams.
  - The serve risk is honest: aim margin vs the lines scaled by difficulty, so a few serve errors exist (today there are 0).
  - Mixing: softmax over targets with an anti-pattern term, like T-101.
  - Rows: a seam target between two receivers; the weakest passer target; the error rate rises as the margin shrinks.
- **Metrics:** ace %, serve error %, pass quality (distance from the setter target), side-out %, receiving team's quick-set % (it
  should fall on good serves).
- **Studio (A):** 20 serves spectate; serves land in seams; at least one ace and one serve error in a long run.

### T-099 — Per-team "where we get scored on" heat map: tool, in-game team-private view, and bots that learn from it (human)
- **Status:** **PART 2 CLIENT ACCEPTED 7:26 PM PST Nov 28** (A, 90543f0). Panel on G: off → this match → session. It requests on open, sanitises the payload field by field (13 malformed payloads refused), shows a one-hue grid with counts, a hover breakdown and the top 5. The 'between rallies' auto-open is off by default. Studio: team A only, the map matched the server's point lines one to one, the spoofed `team = B` request got A's map, the rate limit held, and malformed requests answered safely. **The stray human input was reported correctly:** the human's keys and one serve were logged, and those rallies were dropped from the bot reading. The map rows are unaffected. **Owed (A, after T-107's lock):** the spectate-owner row and lag 0.1. Part 3 (bots learn from it) goes with T-097. (**7:08 PM human note for A's T-099 part 2 Studio session:** the human's character ended up serving, and the human then tabbed into Studio and may have pressed keys by accident. Serving is expected for a Bots6 + 1 human row, since the human is on team A and gets their rotation's serve. In STATUS, say whether the human's real input reached the session (any touch / serve request not from your MCP inputs around 7:05–7:08 PM PST), and drop those rallies from the counts. For rows that need a human on team A, prefer `ServeService`'s auto-serve, or serve for the human through MCP input, so a missed serve can't stall the row.) **PART 2 SERVER ACCEPTED 6:36 PM PST Nov 28** (C, 9164a41). A pure HeatMapFeed is shared with tools/heatmap (parity row). It keeps a match book and a session book per team, and sends FireClient to the conceding team only, with only its own map. Requests are rate-limited and answered with the requester's team. RecorderService taps are pcall'd, and the only BotService change is `Wants()`. 7 rows, mutation-checked. Miss fields are left out of the live map for now: fine for part 2, and part 3 decides. **Part 2 client (A) is unblocked:** request the map when the view opens, and run the Bots6 + 1 human Studio row that STATUS lists. Was: **Part 1 ACCEPTED 9:43 AM PST Nov 28** (B, c4fa9ab): `tools/heatmap` (JSON / SVG / ASCII, top-5 breakdown, read-but-uncovered), the pure `HeatMap` module for parts 2–3, `attack.defenders`, pre-dive fates in both drivers; 11 rows, mutation-checked. Its baseline matches the Architect's 9:15 re-run (short pin corners A 135 / B 108). Part 2 (B server + A client) and part 3 (with T-097) are OPEN.
- **Milestone:** M7 / AI + feature
- **Human 8:35 PM PST:** "add a heat map that each team can see individually, separate from each other, so they can analyze where they
  are most being scored on and learn from it. I also want you to analyze the heat map so we can find out why they are being scored on
  in these places."
- **The first analysis is done:** `docs/analysis/heatmap-2026-11-27.md` + `.png` (20 matches). Read it first.
  - 93 % of points are spike kills, 92 % of them unreachable.
  - Short line kills at the pins happen past an inside block.
  - B's middle scored on A's deep back-left corner 97 times; A's defence *read* it and still left it empty.
- **8:55 AM Nov 28 (A's note):** also emit a `decision` for commit-time pre-dives in `commitCheck` (both drivers), plus kept / retimed / replaced at the spike replan, so the log shows the pre-dive share. Do it in part 1.
- **Part 1 — the tool (sim, pure):**
  - `tools/heatmap.luau <log dir> [cell=10]` reads MatchLogs. For each point it records: the team that conceded, the landing (in
    that team's own frame: depth from the net, lateral from its defenders' view), how it was scored (spike / tip / block / ace / error /
    block-out), the hitter (role, pin, contact), the shot (line / cross / tip, flight time, speed), blockers up, the defence's read cell
    and its distance to the landing, the T-094 miss reason / studs short, and the nearest defender at contact (`snap` interpolation is
    too coarse: add a `defenders` field to the `attack` event with the 6 roots at contact).
  - **Output:**
    - a per-team grid JSON;
    - an **SVG** heat map per team (plain text, so Lune can write it): a single-hue light→dark blue ramp, counts in cells, net marked;
    - an ASCII grid;
    - the top 5 cells, each with its breakdown (top hitter role / pin, shot type, read distance, reachable %).
  - **Rows:** a synthetic log → the exact grid; mirroring (team B's frame); the breakdown fields.
  - **Acceptance check added (from the analysis):** "read-but-uncovered": the share of kills whose landing cell was the defence's
    read cell. That is the coverage-chain bug metric (expect it to fall after R-069 / part 9b).
- **Part 2 — in game, team-private:**
  - **Server (B):** keep each team's conceded points (this match + the session) and send each team's map **only to that team's
    players** (`FireClient` per player on the team; never `FireAllClients`; a spectator with no team gets nothing).
    - A pure `HeatMap` module (add a point, grid, decay, breakdown) shared with the tool.
    - A malformed / spoofed request can't read the other team's map: the server decides the team, not the client.
  - **Client (A):** a team heat-map view (a key A picks from the free ones + a Settings entry) that colours the team's own court half on
    the floor, or as a 2D panel:
    - cells and counts, with hover for the breakdown;
    - a "this match / session" toggle;
    - shown between rallies and on demand, never forced on screen.
    - Pass: two players on opposite teams each see only their own map (two-client Studio test).
- **Part 3 — bots learn from their own map (in-match adaptation):**
  - Each bot team's read (`laneOdds`, and later T-097's coverage value) gets a prior from **its own** conceded map, keyed by the hitter's
    role / pin:
    - `p(cell) ∝ base(cell) × (1 + Bot.LearnGain × recent conceded share)`;
    - with decay (half-life `Bot.LearnHalfLife` attacks);
    - capped at `Bot.LearnMax`;
    - scaled by difficulty (all TUNE).
  - It uses only what the team saw (where it was scored on, by whom). It never reads the opponent's plans.
  - **Metrics:**
    - the repeat-pattern rate (the same hitter → the same cell kills): first vs second half of each set, learn off vs on, on the T-095
      runner with 60 matches per arm;
    - kill %;
    - no new rejects or invariant failures.
  - The human's own team can see the same map (part 2) and learn from it the human way.

### T-098 — One bot driver for the sim and the game (shared BotDriver), so sim = game (independent review 3:45 PM)
- **Status:** **STEP 5 ACCEPTED 2:45 PM PST Nov 28** (B, 7005401; R-066 step 3). Take-off / dive / press / charge / run-up now happen at the planned instant inside the frame, in BotDriver, so the sim and the game both get it. **The frame-rate spread on the headline numbers collapsed:** side-out 8.3 → 0.6 points, kill 5.0 → 2.5, dig 6.5 → 2.9. Every row runs on 7 frame grids, with 10 mutation checks. The R-070 regression row was re-pinned the way the earlier coders did it (seed 8507). New baselines at 60 fps: **650f17c8** (kill 64.4 %, dig 30.6 %, block touch 9.5 %). **Decision on B's question:** go to **T-090 part 9 now** and measure at 60 fps, which is the game server's rate (A measured Heartbeat 60.0). The leftover frame-rate effect is in the per-frame decisions (pre-dive count, block touch % at 144 fps). It goes to **R-066 steps 4–5 + a fixed-rate decision clock after T-090 part 9**. Part 9's own rows must still pass at 30 / 60 / 144. **T-098 is complete in code.** **Light Bots6 row ✅ 2:50 PM** (A, a7ec88f): 21 rallies, 0 rejections, 0 refusals, 0 `not_diving` / `too_early`; blockers up on 23/23 attacks; take-offs ≤ 1 frame after the plan; spike contact heights match earlier runs. **Spec 5 decision parity ✅ 3:15 PM** (A, f21f3c7): 143 Studio planner decisions replayed under Lune, 0 differ. **T-098 is DONE.** Was: **STEP 4 ACCEPTED 2:05 PM PST Nov 28** (B, 597ed23, **CI ✅** run 46194454721, the first green CI on new code since billing): shared `BotDriver.replan` behind PlanAdapters, so no body / commit / replan code is left in MatchSim or BotService. Hashes are unchanged. Per-team world level and the passive guard are unified. The net-pinned `vel` is fixed. +6 rows on real 6v6 snapshots, 12 mutation checks. Splitting R-066 step 3 into step 5 (behaviour change, new hashes) was the right call. **Step 5 claimed 2:02.** Lane A owes one light Bots6 row covering steps 1–4. Was: - **Status:** **STEP 3 ACCEPTED 1:34 PM PST Nov 28** (B, ea761a8): shared `BotDriver.commitCheck`. Hashes are unchanged. The game rules are now in both drivers: per-team delay level, a commit needs a defending body, a passive body is never retasked. The step 1 nit is FIXED (`DiveMath.canAfford` plus the `IsZoneActive` accessor). +5 rows on a real take-off snapshot, 7 mutation checks. Step 4 (replan + R-066 step 3) claimed 1:30. Was: - **Status:** **STEP 2 ACCEPTED 1:24 PM PST Nov 28** (B, 4c91b32): shared `BotDriver.commitAim` behind a per-body AimAdapter. Hashes are unchanged at 60 / 144 fps. The contact window is now the driver's frame in both drivers (the game used a fixed 1/60). The re-seeded `rng` is read per commit, which was a good catch. +5 rows, mutation-checked. **The step 1 nit is still open** (game `diveAllowed` → `DiveMath.canAfford`): do it in step 3. Step 3 (commitCheck) claimed 1:12. Was: **STEP 1 ACCEPTED 1:00 PM PST Nov 28** (B, aa94af3): shared `BotDriver.stepBody` with per-driver adapters. Old-rules switch reproduced the old hash `7acfe4f8`, so the move itself is exact. Unified rules (Tune everywhere, a walking jump goes straight up, vel = hvel in the air / 0 in a dive, a dive needs stamina, no air dive) leave the 60 / 144 fps hashes unchanged on seeds 8500–8519. Speed ≈ 100 %. 6-script parity trace + rule rows, mutation-checked. **Nit (fold into step 2):** the game adapter's `diveAllowed` re-derives the cost inline. Use `DiveMath.canAfford(staminaOf(b), zone active)` so both drivers call one rule. **Net-clamp `vel`** (reports the asked speed while pinned): yes, fix it in the replan step (vel = actual Δpos / dt there). **Lane A, owed, light:** Bots6 spectate ~10 rallies after step 2 lands: bots still move / jump / block / dive / serve / press, 0 new rejections, no bot `Dive refused (stamina …)` lines. Step 2 (commitAims) claimed 12:54. Was: OPEN — **lane [B]**, after T-094 + T-095. The Studio decision-parity check is lane [A].
- **Milestone:** M7 / AI
- **Why:**
  - MatchSim and BotService each have their own copy of `stepBody`, the commit pass and the replan (MatchSim.luau:1824–2006 vs BotService.luau:1044–1175). They have already drifted apart:
    - sprint / walk speed: Config in the sim, Tune in the game, so Tune overrides only reach the game;
    - dive stamina: the sim checks `canAfford`, the game doesn't;
    - the contact window: the sim uses `sim.dt`, the game a fixed 1/60;
    - timing noise: the sim scales by `w.dt`, the game by `FRAME`;
    - touch latency: the sim judges every request at once, the game queues it 0.06 s (that's why R-065 is invisible in the sim).
  - Every tuning number we take from the sim is only as good as this parity.
  - The human was offered this at 1:00 PM; the review evidence makes it necessary, so it is queued.
- **Spec:**
  1. **A pure shared module `src/shared/BotDriver.luau`:** `stepBody`, `commitAims`, `commitCheck` and the replan entry. It talks only to a small adapter interface:
     - the clock (game time + frame dt);
     - the ball (live trajectory);
     - touch sending (through BotLatency in **both** drivers);
     - stamina (canAfford / spend);
     - tunables (Tune.get in both);
     - the recorder.
  2. **Move it in steps.** `stepBody` first, then `commitAims`, then `commitCheck`, then replan. Each step is its own commit, with the full checks.
  3. **R-066 fix inside it:** actions start at the planned instant (R-066 step 3).
  4. **Parity trace test (Lune):** scripted inputs through both adapters (the MatchSim one and a BotService-shaped test adapter) → identical per-frame traces.
  5. **Decision-level parity (Coder A, Studio):** log ~40 decision states in Studio (planner inputs + chosen action), replay them through the sim's brain, diff the decisions. Paired and near-deterministic, so it needs far fewer rallies than outcome parity.
- **Done when:** no `stepBody` / commit / replan code is left in MatchSim or BotService, only adapters. The parity trace is identical. The sim runs at ≥ 90 % of its old speed. MatchLog replays still pass.

### T-097 — Bots talk to their teammates: a shared intent board, coverage decided together, no fixed defence slots (human)
- **A-069 (6:50 PM Nov 28):** the block-cover / tip spot is a marginal-coverage **claim, not a seat**. Acceptance metric: the tip-at-contact counter (baseline 1.4 %) must go up without dig % going down.
- **3:45 PM design addendum (independent game-AI review; binding):**
  - **Negotiation = one ordered auction per team tick (10–15 Hz):**
    - bots bid in arrival order;
    - each bot reads the claims already posted ahead of it in the same pass, then posts its own.
  - That is still bots talking: each claim is a message the next ones fill around. It also avoids the simultaneous-best-response failures: two bots both claiming the cut or both dropping it, yield deadlocks, oscillation. Coverage is submodular, so greedy in this order is near-optimal.
  - **CallDelay** applies to how fast a bot reacts to a teammate's *change* of plan, not to every round of negotiation. A conflict must never cost 2 × CallDelay.
  - **Freeze the lane-odds snapshot once per attack.** `laneOdds` scores cells against our own defenders' positions (BotBrain ~1755, BotTeam ~583), so moving defenders would otherwise change the odds they are chasing.
  - **Claims lock at the hitter's visible commit moment.** Re-auction only on a new trajectory (a touch or a block).
  - **One board for everything:** ball calling, block slots (T-096 part 3: 1–3 blockers), cut / tip cover, defence cells, the backup helper. Today four separate greedy allocators (call, readDefence, commitDefence, assignBlock) fight each other.
  - **Reachability is a hard gate** (see the reachability test row).
- **Status:** OPEN — **PART 2 A-107 `Bot.IntentKeep` slice ACCEPTED IN CODE 2:10 PM PST Nov 30** (C, 34c8585: keep 0 = a fresh read on a fresh board per plan / commit call, no ticks, R-144 for both values; board 0 hashes unchanged; keep 0 dig 29.2 vs keep 1 30.0 vs board 0 39.5; retasks ≤ 2 without a freeze). **BlockStopShare measured** (9371b9e tools/block_share: board 1 41.7 %, board 0 22.7 %) → `Bot.BlockStopShare` 0.42 (A-113). **A-113:** the real-spike re-auction is met by the spike replan (no third read point); remaining slices on keep 0: the discount → A-104 seam `dg` → the gate. **PART 2 slice 2c (A-106) + R-144 ACCEPTED IN CODE 12:15 PM PST Nov 30** (C, 956536e): the take-off commit reads the defenders where they stand under a new read id and locks; an unpicked member goes back to its planner task. Board 0 hashes unchanged; board 1 dig 30.0 % (best arm so far; board 0 39.5), first-ball cross [12, 18) still 58.8 % vs 2.7 → A-104's gate fails, `Bot.IntentBoard` stays 0. C's `IntentKeep` proposal withdrawn (A-106 answers Q-065). **Next for C:** the real-spike re-auction (A-103 a) → BlockStopShare (A-103 b) → A-104 seam `dg` → the gate, with the cross [12, 18) cause report first. **PART 2 slice 2a IN CODE 4:20 AM PST Nov 30** (C, 05a1525: `BotBrain.defenceCoverage` + the commit audit + tools/intent_table; recording only, the default hash unchanged; 8 / 8 IntentDefence re-run here. Board 1 vs 0, pre-R-110: dig +4.7 pts [3.8, 5.5], reachable misses 15–16 % → 6–7 %, coverage 0.101 → 0.129. **A-101: flip the default in slice 2b's commit if the post-R-110 table passes.**) **PART 2 slice 1 IN CODE 2:13 AM PST Nov 30** (C, 93b2afc: defence from the TeamIntent board behind `Bot.IntentBoard`, default 0 = hash unchanged; next slices switch it on with the phase standard). **Reviewed 2:20 AM (scheduled, A–L):** the options, area, reach gate (run by `tR − 0.1` or the rng-free `diveStart`), humans first, and the wiring into `readSpots` / `commitDefence` match the spec; IntentDefence 6 / 6 re-run here. **A-100:** C makes the BotDriver tick, and the lane-odds snapshot freezes once per attack in slice 2. PART 2 MOVED TO LANE C (12:00 AM PST Nov 30, human OK'd). **PART 1 ACCEPTED 4:20 AM PST Nov 29** (C, 5bff8e7; CI 749 green; TeamIntent 12/12 re-run here incl. the 1000-board row; 8 mutations): pure board, ordered auction by marginal reachable mass, injected `canCover`, CallDelay on plan changes only (A-085 item 3 confirms the reading), hysteresis `Bot.IntentSwitchGain` 0.05, lock at `lockAt`, re-auction per trajectory, humans first as facts, cross-team guard. Nit **R-099** (tie hash overflow) before part 2 is measured. **Part 2 (lane B, wiring) unchanged in the order.** **split (REBALANCE 9:00 PM):** **part 1 lane [C]** = spec step 1 + the 3:45 PM addendum's auction as a **pure `TeamIntent.luau`** module: the board, ordered-auction bidding, CallDelay on plan changes, claims locked at the hitter's commit, re-auction only on a new trajectory, and one board for all kinds. Reach comes in as an injected function `canCover(bot, cell, t) -> bool`, so it doesn't wait for R-063. Rows: the reachability gate, no double claim of the cut, no deadlock / oscillation over 1000 random boards, CallDelay never costs 2×, and visible state only. **Part 2 lane [B]**: wire it into BotBrain / BotTeam with R-063's real reach and replace the four greedy allocators. Was: lane [B], after R-063 (it needs R-063's true reach to know what each bot can cover). Studio look and counts by
  **lane [A]**.
- **Milestone:** M7 / AI
- **Human 1:58 PM PST:**
  - "If two blockers cover the straight and the cross, the other bots can go to the cut to cover."
  - "But I don't want you to hard-wire this behaviour. I want the bots on either team to communicate with each other about their actions
    and not act independently."
- **Today (T-090 @ 5661904):**
  - Defence is a **fixed recipe**: `readDefence` hands out line / cross / deep / tip / mid in that order.
  - Each bot's commit / pre-dive picks "the most likely cell **of its own area**", without knowing what its teammates have taken.
  - The block is planned separately from the defence. Only ball calling (one owner + a backup) is a real negotiation.
- **Spec — coordination by communication, not by script:**
  1. **`TeamIntent` (pure, shared module): a board per team.**
     - Each member posts what it is about to do:
       `{ id, kind = block | cover | receive | dive | backup | set | attack | base, area, from, untilT, confidence }`.
     - `area` is what it will cover, as the set of attack cells (the T-090 lane grid) whose path its plan stops: a block's shadow, or the
       cells a defender can reach in time using R-063's receive / dive reach.
     - A posted intent reaches teammates after `Bot.CallDelay` (new TUNE, 0.1 s: a voice call is not instant). It never reaches the other
       team.
     - Intents update when a plan changes; stale ones expire at `untilT`.
  2. **Decide together:**
     - Each bot, on its own think tick, reads its teammates' posted intents. It picks the action with the largest **marginal** gain in
       covered probability: the T-090 `laneOdds` mass of cells it would cover that **no teammate already covers**, minus its cost (time,
       stamina, out of position for the next touch).
     - The block counts the same way: whether to join the block, and which hand / lane to take, is the coverage gain of its shadow versus
       staying back. That's how "two blockers take line + cross, the rest go to the cut" can happen **without** being written anywhere.
     - **Conflicts:** two bots claiming the same area → the one with the earlier arrival keeps it, and the other gets a `yield` and
       re-picks. This generalises today's ball calling (owner + backup).
     - Hysteresis (`Bot.IntentSwitchGain`, TUNE): don't swap plans for a tiny gain, so bots don't dither.
  3. **Remove the fixed slots:** `readDefence`'s line / cross / deep / tip / mid order goes. Keep formations only where the rules need
     them (rotation / serve order / serve-receive legality) and the setter's job. Keep the existing pure helpers if the coverage code uses
     them.
  4. **Humans on the team:**
     - A human teammate's position, stance, airborne block and dive are read as **their** intent: their coverage, computed the same way
       from visible state. Bots fill around a human instead of stacking on them.
     - Optional and cosmetic, later per rule 7: show bot calls to the human as short call-outs ("Mine", "Line", "Cross", "Cut").
  5. **No cheating across the net:** intents and their cells come only from the `VisibleAttack` cues (T-090 guard). Extend the guard
     test: no field of the other team's board is reachable from a bot's decision.
- **Tests (pure):**
  - Two blockers posted on line + cross → the remaining defenders' best picks are the uncovered cells (cut / tip / deep), with no defender
    on cells the block already covers. Then the same scene with the blockers swapped → the defenders swap too. That shows nothing is
    hard-wired.
  - A human standing on the cross lane → no bot takes the cross; the next uncovered mass goes to a bot.
  - The conflict / yield row: two equal claims → one keeps, one re-picks; the result is deterministic per seed.
  - The CallDelay row: an intent posted at t is not seen before t + CallDelay.
  - The hysteresis row: a gain below IntentSwitchGain → no switch.
  - The cross-team guard row.
  - **Reachability row (A-057 / Q-022):** a covered cell counts only if that bot's arrival (`BotBrain.arrival`, with R-063's stance model) is
    ≤ the hitter's contact. For the standard left-pin and right-pin sets, the block-cover (cut / tip) player reaches its spot before
    contact. No bot is given a spot it can't reach, if a reachable one is open.
- **Metrics (20 matches, before / after):**
  - **coverage**: the mean share of laneOdds mass covered at the hitter's contact;
  - **overlap**: the share of covered mass covered by two or more bots;
  - dig %, kill %, block %;
  - blockers per attack (0 / 1 / 2 / 3);
  - T-094 missed-reachable by reason, with a new reason `stacked` (a teammate covered the same area and the ball went to an empty one).
  - Expected: coverage up, overlap down, digs up.
- **Studio (Coder A):**
  - Bots6 spectate, 30 rallies, with the recorder `intent` events on.
  - Report coverage / overlap and blockers per attack.
  - A short capture where the two blockers take line + cross and a defender moves to the cut.
  - With a human on the team: bots don't stack on the human.

### T-096 — Set charge + camera-pitch tempo (quick / medium / high), and bots that use it: tempo per play, jump sets, double blocks (human)
- **HUMAN 2:05 PM PST Nov 30 (decision, Q-066 (c)): raise `Set.MaxSpeed` 51 → 56** so a player's full-charge set (and the bots' tempo sets)
  reaches the far (outside) pin at hitting height. Lane B, next slice of part 3: change Config, re-fit / re-pin every row that pins the old set
  feel (part 1b's "45° full charge lands at LongDistance 36.6" becomes ~44; say the new number), keep A-108 (a)/(b) only where still needed
  (re-measure: the outside pin should now be reachable at a tempo, so the pin slide should rarely fire), then the phase standard vs 325026de
  (flag 0 and flag 1). Report the new default hash. HUMAN.md line: "full sets now travel ~44 studs".
- **HUMAN 1:25 PM PST Nov 30 (binding for part 3):** "the setter communicates with their team what sets they're going to do and the team adjusts."
  So the set call (option + tempo) is made **before the setter's touch** and shared with the setter's own team (BotTeam plan / intent board):
  the called hitter starts its approach timed to the called tempo and the rest of the team covers for that play (cover / base shifts) **before
  the ball is set**. The other team learns nothing early: it reads the set only from the ball after the touch (VisibleStateGuard). If the call
  changes (bad pass), it changes for the whole team at once and the hitter re-times. Rows: the hitter's run starts before the set contact at
  every tempo; a re-call after a bad pass re-times the hitter within one plan step; the other team's read doesn't change before the touch
  (source + sim rows). R-148 (the setter's own touch power) stays as is: it makes the set the setter can actually produce match the call.
- **⚠ HUMAN CORRECTION 8:12 PM PST Nov 28 (supersedes part 1's apex / pitch-breakpoint design, GDD 3.5 rewritten).** "the camera level doesnt
  affect what kind of set it is it only affects direction; power combined with camera angle will create a set, there is no hard coded angles."
  **→ Part 1b (lane C, next, before part 2):**
  - `buildSet`: launch velocity = **unit camera look (pitch included; R mirrors the horizontal part, keeps the elevation) × lerp(`Set.MinSpeed`,
    `Set.MaxSpeed`, charge) × power**. The Set ball physics does the rest.
  - **Remove** `setApex`, `Set.ApexQuick/Medium/High`, `Set.PitchQuick/Medium/High` and their TuneList entries, rows and pairs. No angle
    breakpoints or tempo categories anywhere.
  - Keep `setCharge` (A-071) and the legacy nil-charge path for bots until part 3.
  - Row: **the "1"**: look (0, 1, 0) + charge 0 → apex 2–4 studs above the contact, landing within 1.5 studs of the setter
    horizontally. Look straight up + full charge → a very high ball over the setter.
  - **Tempo = timing (human 8:20 PM):** "sets are based on tempo not distance or speed; if the ball is farther from a player and the call
    is medium you dont set the ball short you set it at the same tempo and adjust speed and angle of the set to reach the position."
    Add a pure solver for part 3 and the tests: `TouchMath.setLaunchFor(contact, target, flightTime) -> (look, charge)?`. It solves the
    direction and speed so that the Set ball (gravity + drag) passes `target` at `flightTime`, then expresses it as the same look × charge a
    player would input, or returns nil if the speed it needs is above `Set.MaxSpeed` (that tempo can't reach that spot).
    - Rows:
      - round trip: `buildSet` with the solved look / charge passes the target at the flight time within 0.05 studs, over a grid of
        distances × tempos;
      - the same tempo to a far spot gives a flatter / faster launch, not a shorter set;
      - out of range → nil.
    - TUNEs `Set.TempoQuick` / `TempoMedium` / `TempoHigh` (0.45 / 0.8 / 1.3 s, set release → contact). Only the bots and the tests use
      them; a player's set is never snapped to a tempo.
  - **Sets in every state (human 8:24 PM, GDD 3.5 "Total freedom"):** check, and make sure, that a Set request is accepted standing,
    running, airborne and **diving**. A diving set = a Set press whose contact falls in the dive's hit window; it replaces the dive's automatic
    pop with the player's own look × charge set. If TouchService / the client rejects or routes any of these today, fix it here (server +
    pure) with a row per state. Leave the client input wiring for a diving set to part 2 (A) if it's client-only. No setter-only rule
    anywhere: any player's Set is the same function.
  - **No target snapping** (human 8:14 PM: "you can aim anywhere on the court with your set its all judged by camera angle and set power").
    A charged set must never be redirected toward a set target, a hitter or `Set.TargetAboveNet`. Add a row: two looks 10° apart give two
    different landing points, with no snapping.
  - Defaults (TUNE, picked by these two worked examples, never by angle bins in code):
    - **The human's "1" (8:16 PM):** "if i want to hit a v1 (the ball is tapped right above the setter) i look up and tap F for a low
      powered set that goes up slightly". So a **tap** (charge ≈ 0) looking **straight up** must rise only ~2–4 studs above the setter's
      hands and come down at the setter. That makes `Set.MinSpeed` small, about √(2·g·3) with the Set ball's g; fit it with drag.
    - **A long set:** full charge at a typical up-and-forward look reaches the far pin (`Set.LongDistance`), which sets `Set.MaxSpeed`.
    - Log both fits. A tap must map to charge 0, not to a minimum charge.
  - Rows:
    - velocity = look × speed exactly (any look, incl. straight up / down / below horizontal);
    - R mirrors the horizontal part only;
    - speed monotone in charge;
    - client = server to 1e-6;
    - jump set = same velocity from the higher contact;
    - malformed setCharge;
    - mutation: a clamped / binned pitch fails.
  - **Part 2 / part 3 follow the same rule.** Bots solve direction + charge to put the ball where they want; no tempo tables. Part 2's feel
    pass still checks a standing quick is hittable (A-071), now as: which look + charge give a hittable quick.
- **Status:** **PART 3 SLICE 2a ACCEPTED IN CODE 12:15 PM PST Nov 30** (B, 6baf6b5: `BotDriver.chargeStale`; the 8538 flag-1 invariant gone, flag-0 hashes unchanged). It fixes R-147 items 1 + 3; **R-147 item 2 stays open** (a charging bot must not drop its charge for a non-jump task or a later retime: keep the jump task / carry the charge — see R-147's status). Slice 2b next: R-148 (claimed 11:55) + R-147 item 2 → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure. **PART 3 SLICE 1 ACCEPTED IN CODE 11:20 AM PST Nov 30** (B, 5e12058; CI green on 65eb585): bots set by tempo behind `Bot.SetByTempo` (default 0; flag-0 phase hashes bit-identical to R-137's). `BotTeam.tempoOrder`, `BotBrain.tempoLaunch` (setLaunchFor), `setContact` (plan from the set-box entry: the 1.37-stud miss is gone), (hitter, tempo) options scored on each tempo's flight, the player's charged set through the same TouchService path. Q-066 → **A-108 + A-109**. **Slice 2 (B, claimed 11:00):** R-147 → R-148 → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure; then multi-blockers (through C's board), jump sets, no-locked-roles, misreads. Earlier: **PART 2 ACCEPTED 10:05 PM PST Nov 28** (A, b7f3a9f; CI 720 green): hold F / R to charge, release to set, buffered release (`Set.BufferTime` 0.1; the human's feel check decides whether it should be 0.5 like the receive), the HUD charge bar ("Set" between Receive and Jump), and diving sets (a press in the open dive window charges; the auto pop is held back; the recovery cancels). 13 SetInput rows at 30 / 60 / 144 plus mutations; Studio feel Pass; HUMAN.md feel line. **Next: part 3 (B: bots set by tempo with setLaunchFor).** Earlier: **PART 1b ACCEPTED 8:40 PM PST Nov 28** (C, 52bdb6d; CI run 712 green): set = camera look (pitch included) × lerp(`Set.MinSpeed` 20, `Set.MaxSpeed` 51, charge) × power, with no clamping, binning or snapping. The apex / pitch TUNEs are gone. `setLaunchFor` returns nil outside MinSpeed..MaxSpeed × power. A diving set is accepted on the lunge path, and that dive's pop is marked used. The "1" tap rises 2.98 studs and lands back on the hands. The pitch-binning mutation fails 6 rows. The legacy nil-charge path stays only until the bots move over in part 3. **Next: A's part 2 (client) after T-106 part 2; B's part 3 (bots solve the tempo with setLaunchFor).** Earlier: **PART 1 ACCEPTED 8:10 PM PST Nov 28** (C, 3783a8b): `buildSet` with charge → distance and pitch → apex, travel solved with drag; the legacy set is kept for nil charge; an optional `setCharge` field is parsed and clamped. Rows: an 11 × 5 table, client = server to 1e-6, jump set = shifted path, mutation. Q-033 → A-071 (keep the contact-height end; part 2 must check a standing quick is **hittable**). **Part 2 (A client + feel) is unblocked; part 3 (B) waits for T-104 / 9d.** OPEN.
  - **Part 1 (pure + server): lane [B]**, after R-063.
  - **Part 2 (client input + feel Pass): lane [A]**, after its owed test rows.
  - **Part 3 (bots use it): lane [B]**, after part 1.
- **Milestone:** M3 gameplay + M7 AI
- **Why (human 1:30–1:36 PM PST):**
  - "I never see double blocking or jump sets or medium sets, super quicks, a high ball."
  - "The set button can be charged; the direction of the ball is indicated by your camera position — look up the ball goes up, look down
    the ball goes down."
  - Today every set travels a fixed 1.1 s (`Set.TravelTime`) for everyone.
  - Bots never jump-set, though GDD 3.5 allows it.
  - `Bot.MaxBlockers = 2` exists, but nobody has counted double blocks in game.
  - GDD 3.5 is updated with the design.
- **Part 1 — mechanics (shared TouchMath, server-validated):**
  - Rewrite `TouchMath.buildSet(old, t, look, aim, back, power, charge)`:
    - distance = lerp(`Set.ShortDistance`, `Set.LongDistance`, charge) × power;
    - apex above the contact = `Set.ApexByPitch` curve over the camera pitch (−90…+90): quick ~3, medium ~8, high ~16 studs, all TUNE;
    - solve the launch from apex + distance (BallSim has `apexLaunchSpeed`; drag included);
    - `Set.TravelTime` stays only as the fallback for an old payload, or is removed, with every caller updated.
  - `Types.TouchRequestPayload` for a Set carries `charge` (number, clamped 0–1, NaN → reject). TouchService validates it like the spike's
    charge. The client predicts with the same function.
  - New TUNEs in Config + TuneList: `Set.ChargeTime`, `Set.ApexQuick` / `ApexMedium` / `ApexHigh`, and the pitch breakpoints.
  - **Lightning Tempo is not built.** Just keep the GDD note.
  - **Tests:**
    - The apex / travel-time table over pitch × charge: monotone in both; the extremes give the stated apex ±0.1.
    - A malformed-charge table.
    - Client prediction = server, to 1e-6.
    - A jump set: an airborne set with the same inputs gives the same trajectory from the higher contact.
- **Part 2 — client + feel (lane A):**
  - ActionController: hold F / R to charge, release to set. A release outside the box arms the set for `Receive.BufferTime`, the same buffer
    rule as the receive.
  - A charge bar like the spike's. BodyAnimator's set holds are unchanged (cosmetic polish later, rule 7).
  - InputWindows rows: press / release × ball entry −3…+3 frames at 30 / 60 / 144.
  - Studio feel Pass: three sets each at pitch down / level / up × charge 0 / 0.5 / 1 → apex and travel time logged; a jump set at the net.
    Lag 0.1: prediction = server.
- **Part 3 — bots use it (lane B):**
  - **(8:24 PM human) No locked roles:** any bot may set (the second-touch setter is whoever is best placed by synergy, not slot 1), and any bot
    may attack from anywhere on the court (pipes, slides, back-row swings), at any tempo, from a ground, jump or diving set. Today's slot-1 setter
    and pin / middle hitting spots become **preferences with a cost**, not rules. BotTeam's set choice scores (setter, hitter, contact
    point, tempo) together. Metric: the share of sets **not** made by slot 1, and of attacks from non-designated spots (both > 0 in 20 matches).
  - **(8:20 PM human) A bot sets by tempo:** pick the tempo (`Set.Tempo*`) and the hitter's contact point, then `setLaunchFor` →
    look + charge through the same `buildSet` as players. A tempo that can't reach → the next slower tempo or another hitter. Never "set it short".
  - **Tempo per play:** BotTeam's set choice picks option **and** tempo:
    - middle → quick (the middle attacker starts its approach before the set, from the visible pass);
    - outside / opposite → high or medium by pass quality and the blockers;
    - pipe → medium.
    - Value = the existing SetValue minus a blocker cost by how much time the tempo gives the block.
    - The difficulty knob adds tempo misreads at < 1.
  - **Jump sets:** when the pass peaks above the setter's standing set box but within its jump reach, the setter jumps and sets in the air.
    This uses the existing jump model.
  - **Multi-player blocks (human 1:55 PM PST: "by double blocking I mean more than one player blocking"):** two **and three** blockers.
    - Raise `Bot.MaxBlockers` to 3 (TUNE).
    - The front row reads the set from the visible pass and the setter:
      - the blocker in front of the hitter sets the block;
      - the middle **closes** to it (moves along the net and jumps beside it, the boxes side by side with no gap wider than the ball);
      - on a high ball to a pin the third (off-side) blocker joins too, if it can get there in time.
      - Each one only commits if it can arrive and take off on the shared timing (the A-050 window). Late = stays down and digs.
    - A human front-row player counts in the team's block plan: bots close next to the human's block instead of on top of it.
    - Report blockers-per-attack (0 / 1 / 2 / 3), and block % by the number of blockers, in `match_stats` for the sim **and** the Studio
      recorder. If Studio shows only singles while the sim shows doubles / triples, that's a BotService wiring bug → fix it here.
    - **Rules check:** two or three blockers touching the same ball in one block is **one** block for the team, as in volleyball. The touch
      count doesn't increase. A table row in the Rules tests.
  - **Metrics (20 matches, rule 6d):** tempo mix, jump sets, blockers per attack, kills / blocks / digs by tempo.
- **Pass (Studio, Coder A, after part 3):**
  - Bots6 spectate, 30 rallies: quicks, mediums and highs all appear; at least one jump set; double **and** triple blocks appear.
  - Report the counts.

### T-094 — Missed-ball detector: every ball a bot could have dug or received but didn't, with the reason (human)
- **Status:** OPEN — **lane [B] right after T-090 part 7** (rule 7: testing first). Studio part by **lane [A]** in its next batched session
  after B lands it.
- **Milestone:** M7 / AI testing
- **Human 1:24 PM PST:** "on my visual I see a lot of instances where after a spike the bot could dive or receive the ball but doesn't…
  we should run more tests and try more things."
  - Today nothing measures that, neither in the sim nor in the game.
  - T-090's BotService wiring (commitCheck / keepTask / backup / stance) has never been watched in Studio. So the game may have misses
    the sim doesn't.
- **Spec:**
  1. **Pure `BotTeam.missAudit(traj, landing, defenders, tasks, events) → { reachable: boolean, bot?, reason }`**, for every attack that
     lands (or dies) on a team's side with **no touch by that team**:
     - `reachable` = some defender could have played it. Test from where it stood **at the hitter's contact**, with the normal reaction
       time: a run to the receive box, or a dive (DiveMath timing + box), using the same reach model as `digReach`.
     - If reachable, `reason` = the first that applies:
       - `not_assigned` (no bot owned it, no commit / backup task);
       - `committed_elsewhere` (its commit / pre-dive went to another lane);
       - `late_start` (assigned, but started moving after the reaction time);
       - `wrong_press` (Receive / Dive pressed outside the box window: too early, too late, or the wrong kind);
       - `rejected` (the touch was sent and refused, with the server reason);
       - `blocked_path` (a teammate or the net was in the way);
       - `other`.
     - Also flag `unreachable`, with how many studs or seconds it missed by, so the human's "could have" and the model can be compared.
  2. **Events:** a `miss` event in **both** MatchSim and the Studio RecorderService: frame, game time, the bot, reason, landing point,
     and the slack (how late, in seconds). In Studio, also print one line, `[NET] Missed reachable ball: <bot> <reason> slack <s>`.
  3. **`match_stats`:**
     - a "missed reachable" table, by reason and by role;
     - missed-reachable as a % of attacks;
     - the 10 worst cases with seed / frame, so each one replays exactly (T-084 replay, `tools/match_replay … --stop <frame>`).
- **Tests (pure):** table rows for each reason, plus an unreachable ball → never counted as missed. The same 20-match set (seeds 8500–8519)
  gives the first numbers. **Expected: missed-reachable should be near 0 at difficulty 1.** Every non-zero reason is a bot bug to fix next
  (you may fix the obvious ones in the same task; list them).
- **Studio (Coder A):** Bots6 spectate, 30 rallies, difficulty 1, with the missed-ball lines on. Report the same table for the game.
  Compare it with the sim: a reason that shows in Studio but not in the sim is a BotService wiring bug → R-###.

### T-095 — Run many more simulated matches at once: parallel sim runner (+ optional cloud runs) (human)
- **Status:** **ACCEPTED 11:52 AM PST Nov 28** (B, e325c10 + 97d613f + R-078 00af11f).
  - Merged = sum of singles (0 differences).
  - Report hash identical at laptop N = 1 / 2 / 4 / 8 / 10 and on the VM at N = 1 / 8.
  - 100 matches: laptop N = 10 takes 221.7 s, the VM (8 vCPU) 112.3 s, and the VM is 2.3× faster per core.
  - The VM ends TERMINATED (verified).
  - The explicit `--host` (no silent billed start) is accepted.
  - **Standing rule: use `--host` for sweeps of ≥ ~50 matches, the laptop (N = 10) for smaller ones.**
  - Owed (lane A, light): Studio fps during a 30-match local sweep.
  - Not done, per spec: the Actions workflow.
- **Milestone:** tooling / AI
- **Human 1:24 PM PST:** "how do I increase the amount of tests that can happen at once."
  - Today `tools/match_record` runs one match at a time, in one Lune process, on one CPU core.
  - The sim is deterministic per seed, so matches are independent and can run side by side.
- **Spec:**
  1. **`tools/sim_sweep.luau`:**
     - Split a seed range over **N worker processes** (`--workers N`, **default 10: the human has 14 logical processors and chose 10, 1:48 PM PST**; never more than the machine's cores − 1; `--workers` overrides). Each worker is a separate
       `lune run tools/match_record …` with its own seed slice and output folder.
     - Wait for all of them. Merge the logs into one `match_stats` report (the per-match stats are additive) plus the T-094 miss table.
     - A failed worker reports its seed, and the merged report says which seeds are missing.
     - Same seeds → the same merged report, whatever N is. That's a determinism check across worker counts.
     - Options: `--matches`, `--seed0`, `--fps`, `--difficulty`, `--team`, `--latency`, and `--params <file>` (for T-085).
  2. **Measure:** wall time for 100 set-length matches at N = 1, 2, 4, 8 and 10 on this PC, in STATUS. While a sweep runs at 10, Studio and both
     coder windows must stay responsive: report Studio's fps during the sweep.
  3. **Optional cloud runs. The human didn't answer the OK question (1:36), so the default is: build the workflow, but it is only ever started by the
     human by hand. Coders never trigger it.** a `workflow_dispatch` workflow
     `.github/workflows/sim-sweep.yml`.
     - Its matrix runs K jobs in parallel (input `jobs`, default 8), each a seed slice.
     - It uploads the logs plus the merged report as an artifact.
     - It is never triggered automatically, only by hand from the Actions tab. Write the steps for the human in HUMAN.md.
  4. Don't run sweeps while the test suite runs (rule 6b). The runner warns if `tests/run` is running.
  5. **Remote host mode (human 7:15 PM PST Nov 27: "I have a Google Cloud instance with free credits; use that instead of my laptop's cores"). This is now the default for big sweeps:**
     - `--host <name>` runs the same workers on the cloud VM: `gcloud compute ssh <name> --zone <zone> --command "…"`.
     - The steps: `git fetch` + checkout of the **exact local commit** (refuse if it isn't pushed) → `rokit install` → the sweep with
       `--workers` = all the VM's vCPUs (the VM does nothing else; the human's quota allows `t2d-standard-8` = 8 real cores, 7:30 PM) → copy the merged report and logs back (`gcloud compute scp`) into `.cache/sweeps/<sha>/`.
     - Read `SIM_HOST` / `SIM_ZONE` from a git-ignored `.simhost` file (never commit it).
     - **VM layout (7:50 PM, set up by the human's GCE startup script):** user `sim`, repo at `/home/sim/project-net`, tools from
       `~/.rokit/bin`. On every boot the script pulls the repo and runs `rokit install`. Run remote commands as
       `sudo -iu sim bash -lc '…'` (the gcloud ssh login user has passwordless sudo).
     - Same seeds → the same merged report locally and remote (a determinism row in the Pass).
     - **No push credentials on the VM:** read-only clone (a public repo, or a read-only deploy key the human adds). Results come back
       over scp only.
     - (7:40 PM: the human chose a **Standard** VM, not Spot, so pre-emption shouldn't happen. Keep this handling anyway for a stopped / crashed VM.) A Spot VM can be pre-empted, and **it does not restart by itself**. The runner detects the dropped ssh and checks the instance status
       (`gcloud compute instances describe`). If it is TERMINATED and `allow_start=true`, the runner starts it again (retrying with backoff for up
       to 10 min; Spot capacity can be short), then `--resume`s only the missing seeds. If it can't restart, it finishes the missing seeds on
       the laptop and says so in the report.
     - The coder may **start / stop the VM** (`gcloud compute instances start|stop`) only if `.simhost` says `allow_start=true`. It always
       stops it after a sweep when it started it, so credits aren't burned idle.
     - **Benchmark both (7:25 PM, human asked if 8 cloud vCPUs beat 10 laptop workers):** wall time for the same 100 matches on the laptop
       at N = 1 / 10 (with Studio open, as it really runs) and on the VM at N = 1 / all vCPUs. Put it in STATUS; the faster one is the default host.
     - The laptop default stays `--workers 10` for small runs. The GitHub Actions workflow (item 3) is no longer needed; skip it unless the
       human asks.
- **Pass:**
  - 100 matches merged report = the sum of the 100 single runs.
  - Same report at N = 1 and N = all cores.
  - The time table.
  - If the human OKs it: one cloud run of 400 matches.

### T-093 — Faster checks: a fast default test tier and a slow tier, timed (human: "speed this up")
- **Status:** **ACCEPTED 3:08 PM PST Nov 28** (C, 2ade9de): fast / slow tiers, `--shard`, `--times`, an all-slow-file guard, CI split into a fast job plus 3 slow shards. The fast tier ran **23.5 s** under 3-coder load (target ≤ 30 s), and 939 + 24 = all 963 tests. No test was weakened except the MatchLog timing guard (12 → 30 ms per event, now a catastrophe guard: wall clock only, under load; accepted). The broken-module check was done: one flipped sign made `--fast` fail 25 tests. Q-028 → A-066 (tools/test_all, parallel full check). **CI ✅ run 46199784860: 1 min 36 s wall time (was ~3.5 min).** Was: OPEN — **lane [B], right after T-090 part 7** (B had claimed part 7 at 12:48, a minute before this task was written).
- **Milestone:** tooling
- **Why:**
  - The full `lune run tests/run` is now 62 specs / 737 tests and takes ~2.5 min locally. It takes far longer when run next to a
    background sim.
  - Both coders run it at least twice per iteration (before the commit, and again after a rebase).
  - The heavy part is a few sim rows: MatchSim multi-rally rows, Replay sim fidelity at 30 / 60 / 144, MatchLog record + replay,
    BlockResolve / TeamDefence sim rows, InputWindows fps sweeps.
- **Spec:**
  1. **Measure first:** time every spec file, plus the 10 slowest single tests, and put the table in STATUS.
  2. **Tiers:**
     - Mark the slow tests: a `slow = true` option on `test(name, fn, opts)`, or a `*.slow.spec.luau` file name. Your pick.
     - `lune run tests/run --fast` runs the **fast tier**, for the edit loop. Target ≤ 30 s on your machine; report the real time.
     - `lune run tests/run` (the default, what CLAUDE.md runs before every commit) still runs **everything**. The substring filter
       keeps working with both. **No test is removed, skipped or weakened by this task** (human 12:55: quality over speed).
     - Every spec file keeps at least one fast smoke test, so a break in any module still shows in the fast tier.
  3. **CI** (`.github/workflows/ci.yml`) runs everything, with the fast tier and the slow tier as **two parallel jobs**. stylua / selene /
     rojo / analyze stay in the fast job. Wall time should drop below today's ~2.5 min. Report it.
  3b. **The MatchLog CI timing row fails under load.** Both coders hit it: 8–10.8 s vs a 5–12 s guard while Studio or another run loads
      the PC. Move it to the slow tier. Replace the wall-clock bound with one that doesn't depend on load (CPU time via `os.clock`, or a
      generous CI-only bound). Keep the 0-mismatch assertion strict.
  4. **Optional, cheap only:** if a slow test repeats a setup (e.g. building the same 6v6 sim per row), cache it once per file.
  5. CLAUDE.md's check list stays as is: the full `lune run tests/run` before every commit. CI runs the same full set, split into parallel jobs.
- **Pass:**
  - Fast tier time and CI wall time, before and after.
  - The slow / fast split listed.
  - A deliberately broken shared module (one line, reverted) fails the fast tier.

### T-092 — Stillpoint map models a defender who is mid-dive (A-051 / Q-018)
- **Status:** OPEN — **lane [B]** (pure StillpointMath + payload fill), after T-090 part 7. Map check in Studio by **lane [A]**.
- **Milestone:** M6 / Stillpoint accuracy
- **Why:**
  - T-090 pre-dives mean a defender can be mid-lunge when a freeze starts. Humans diving at a freeze were already a case.
  - `StillpointMath.defendersFromPayload` knows only receive and block boxes.
  - T-090's stop-gap drops a diver's receive box. So in the game a diver can still dig a pick the map drew red.
- **Spec:**
  1. **Payload:** `Types.FreezeDefender` gets an optional `dive = { at: number, dir: Vector3, start: Vector3 }`. `at` = the dive's
     game-time start, `dir` = the flat dive direction, `start` = the root at the dive start.
     - Fill it in `TechniqueService.freezeDefenders` for players (from `NetDiveAt` and the server's dive state).
     - Fill it in `BotService:GetFreezeDefenders` for bots (the body's dive).
     - Fill it in MatchSim `mapDefenders`.
     - Clients validate it like the other fields: finite numbers, unit dir; drop it otherwise.
  2. **Pure model:** in `StillpointMath`, a third box kind. While `DiveMath.inHitWindow(t, at)` holds at the ball's time, the box is
     `TouchMath.diveBox(DiveMath.predictedRoot(start, dir, t − at), 1)`; it is blue-reason `"dive"`, covered like a receive.
     - Outside the hit window: no box.
     - A diver has no receive box and no block box.
     - Game time stands still in the freeze; the map's `t` is the pick flight's own game time from the unfreeze, as for everything
       else.
  3. **Remove the stop-gap's special cases:** the sim's "passive diver's dive box left out of the pick flight" and the plain "no receive
     box". The real dive box now decides both the map and the touch.
- **Tests:**
  - A coverage table with a diver mid-lunge at the freeze: cells inside the predicted dive box during its hit window are blue `"dive"`;
    cells reached after the window closes are red; a diver whose window already passed covers nothing.
  - A payload validation table.
  - MatchSim pre-dive rows: 20 matches, the map-vs-reality invariant has 0 failures **without** the stop-gap special cases.
- **Pass (Studio, Coder A):**
  - Freeze while a bot is mid-pre-dive. Pick a blue `"dive"` cell → the diver plays it. Pick a red cell next to it → no touch.
  - The same with the local player diving at a freeze (InputInject dive, then key 1 on a spike).
  - 0 console errors.

### T-091 — Smooth bot movement on clients (interpolate the 30 Hz bot roots) (T-088 follow-up)
- **Status:** **ACCEPTED 8:08 AM PST Nov 28** (A, e0a0d5c / 442a4f5): client render interpolation of the replicated bot roots (`BotInterp`, `Anim.BotRenderDelay` 1/30), client-local, so hit tests use server roots. Running frames: zero-move 49.5 % → 1.4 %; 2-frame steps 48.9 % → 2.4 %; 0.014 ms for 12 bots. Foot slide is barely changed (median 3.56 → 3.29, player 2.1): the cause is the stride vs root speed, not the root (foot IK / stride matching is out of scope; queued as a low-priority cosmetic note after the bot-AI work). Was: OPEN — **lane [A], small**. Queue it after the T-089 Studio Pass + R-061, before the T-090 Studio look.
- **Follow-up (scheduled run, same morning): R-076 minor (lane A).** Most of the leftover 1.4 % zero frames is the start-from-rest catch-up step. Also: KEEP 4 vs the 0.2 Tune max, and pose vs drawn-root timing.
- **Milestone:** M7 / AI polish
- **Why (T-088 Studio Pass @ ccf5414):**
  - BotService sets each anchored bot root's CFrame every server Heartbeat. A 60 fps client receives those as **30 Hz steps**
    (873 × 2-frame gaps in a 5 s sample).
  - An anchored part's replicated CFrame is **not interpolated** by Roblox; only simulated physics is. So the body jumps every other
    frame while the run track cycles smoothly.
  - That stepping is most of the remaining "glide" look, and it makes bots' feet slide more than a player's: median 3.5 vs 2.1 studs per
    stance.
- **Spec:**
  1. **Client render interpolation for `Workspace.NetBots` roots:** draw each bot about one replication interval behind (new TUNE
     `Anim.BotRenderDelay`, default 1/30 s). Lerp the position and slerp the rotation between the last two received root CFrames, by
     their receive times. Rules:
     - Snap, with no blend, on a jump of more than `Net.MaxRootStep` (a teleport).
     - Stop at the latest sample if updates stop: no extrapolation beyond one interval.
     - Freeze: hold.
  2. **How:** your choice; say which in STATUS. Either:
     - set the rig root's CFrame locally every render frame from the buffer, telling your own writes apart from replicated ones; or
     - drive a client-only visual clone and hide the server rig on this client.
     Whichever it is:
     - **gameplay is unchanged**: bot touches, blocks and the Stillpoint map stay server-side and read the server's positions;
     - the hitbox visualizer draws bot boxes from the same root the server uses (or label the two if you show both).
  3. `BotLocomotion.velocity` / `PoseMath.observedVelocity` read the **interpolated** root, so the speed is smooth.
- **Tests (pure):** a `BotInterp.sample(buffer, renderT)` table:
  - 30 Hz samples rendered at 60 / 144 fps give monotone positions with no 2-frame steps;
  - a teleport snaps;
  - a stalled stream holds;
  - rotation takes the shortest arc.
- **Pass (Studio):**
  - Bots6 spectate: bot root per-frame steps at 60 fps have no zero-move frames while running. Report the per-frame step histogram,
    before and after.
  - Foot slide per stance for bots ≤ the local player's (median ~2.1) or report the number.
  - Cost ≤ +0.2 ms for 12 bots; 0 new console errors.
  - Captures.
- **Not in scope:** foot IK on the run for everyone (a ≤ 0.3-stud plant). That's a design and animation call for later.

### T-090 — Team defence that helps: read the attack, shift across zones, pre-dive, cover the cut and the block (human)
- **Status:** **Part 9c ACCEPTED 7:40 PM** (B, c3d6e23): the fallback mode is the default (attacks with nobody up 84 → 5; hash bdb71fe9, Architect re-run matches). A-070. **NEW part 9d — seal the line (after T-104 part 1):**
  - The pin blocker places its box so the hitter's line lane (contact window ± spread → the sideline lanes) is inside the box's Z span.
    That's the outside-hand rule.
  - The defence plan treats the line as blocked and shifts the line-side back defender toward the cross / short cross.
  - Same 4-phase sweep, plus the tip-at-contact counter and the kills in the depth 10–20 pin cells (heat-map rows).
  - Target: pin-line kills −50 % (today A 107 + 62, B 87 + 75 of ~810 kills) without deep kills rising more than 25 %. If it loses, ship
    it off with numbers.
  - Evidence: docs/analysis/heatmap-2026-11-28-evening.md.
**Part 9 + 9b MEASURED, ship OFF (6:50 PM PST Nov 28)** (B, 2172e49 / cc760c6). The re-aim and the min-max match each lost 8–12 side-out points across 4 phases. The real limit is the distance to the tip spot (1.4 % of tip bots reach it by contact). A-067 / A-069. New default hash aaec02b1 (counter line only). 9c (late / partial blocks still go up) is next, same claim. **Part 8 ACCEPTED 2:45 PM @ e4ccc42 (AimCommit 0.15; A-056). Part 9 (block re-reads until take-off) + 9b (spots by min-max arrival, A-057) OPEN, lane B after T-094 (A-056). Studio look ACCEPTED 2:52 PM (A, fce6651 / dbc599c): shift ✅ pre-dive ✅ own cover ✅ no new rejects ✅, block cover ❌ → 9b. Part 7 ACCEPTED 1:53 PM.** **PARTS 1–6 ACCEPTED 12:22 PM PST @ 5342888 (Coder B)** — read spots, lane odds + commit / pre-dive at take-off, backup helper, block cover (merged with tip; deviation accepted), aim draw (softmax over AimTop 8), difficulty noise; VisibleAttack guard test. 20 max matches: **final @ 167e8e4 (perf pass: AimTop 12 draw by rejection, 8-stud read grid; reviewed 12:53): digs 1.4 % → 19.6 %**, kills 60 → 55 %, block touch 41 → 28 %, side-out 60 → 48 %, 834 pre-dives (24 % dug); MatchLog CI guard 8 → 12 s accepted (moves to the slow tier with T-093), 0 invariant failures / rejections, replays clean. Deviations accepted: no in-air hand-off re-bid; cover = nearest non-blocker. **Owed: part 7 (A-050, next for B), the Studio look (lane A), the Stillpoint diver model → T-092.** Was: OPEN — **lane [B]** (pure BotTeam / BotBrain + MatchSim metrics), **right after T-089**. Studio look by Coder A after T-088.
- **Part 9c (human 8:05 PM PST, lane B, with part 9 / 9b): a block that can't be perfect still goes up.**
  - **Human:** "sometimes a blocker doesn't even try to block, but if they did it could cut off options… or if a hitter hits into them it
    could be a touch, which would benefit the team."
  - **Verified in `BotBrain.assignBlock`:** blocking is all-or-nothing.
    - A front-row bot is assigned only if it can reach the **one** planned spot by the planned take-off (`reachW`).
    - If no window plan exists (`blockPlanWindow` nil), or it is too late to charge, it falls back to a tap block under the set's top, or
      nothing at all.
    - The second blocker is a hard-coded spot. Nothing values a block that covers only part of the lanes.
  - **Fix:**
    - Score candidate block spots along the net (the ideal spot, plus spots the bot **can** reach by take-off, every 0.5 studs, uncharged
      or charged) by the **lane-odds mass their box takes away** from the hitter's window.
    - The front-row bot goes up at the best reachable one if it removes ≥ `Bot.MinBlockValue` (TUNE, start 0.1 of the mass) and the bot
      has no better job. Same for a late blocker: an uncharged jump that is still rising at contact (the hitter projects it at a full
      jump, so it still takes lanes).
    - A block touch is a free touch (GDD: it doesn't count toward the 3). Its value comes through R-070: the deflection must get a
      caller.
    - This becomes a "block" task with that value on T-097's board, competing with dig cover by marginal coverage, not hard-wired.
  - **Metrics (same seeds, before / after):**
    - attacks with 0 / 1 / 2+ blockers;
    - block touch %, and soft-block (touch, not stuff) → dig / transition %;
    - kill % on attacks with no blocker vs with one;
    - the hitter's open-cell count at commit, with / without the partial block;
    - "no-try" rate: attacks where a front-row bot could have taken lanes but stayed down (target < 5 %).

  This **replaces R-054 steps 2–3** (same goal, wider).
- **Milestone:** M7 / AI
- **Human 11:12 AM PST, watching the bots:** "a lot of the bots kind of stay in their zone, but in a practical game of Roblox volleyball the
  other bots assist even on the side they're not on, by pre-diving to where they think the ball is going to go, or covering a cut slam on a
  blocker among other things… it must be something with the decision making."
- **Why it happens (from the code @ 0b6abe2):**
  - Defence is **static**: each non-owner goes to `BotTeam.defenceSpot(position)`, a fixed perimeter spot for its court position. That
    spot never moves for where the attack is coming from, or for where the team's own block stands.
  - **Ball calling starts only after contact.** One owner per ball (BotTeam bids); everyone else holds its spot. There is no backup
    helper and no commitment before the spike.
  - R-054 step 1 showed why that loses: a spike flies 0.25 s. Only a defender already on the right line, or one that **commits before
    contact**, can get there.
  - There is no cover of the cut shot past the block's inside edge, and no one under our own block for the wipe / tool (25 of 371
    blocks landed in the blocker's own court).
  - Cover of our own hitter exists (`BotTeam.coverSpots`) and stays.
- **Rule that doesn't change:** defenders use **only what a player could see**:
  - the set's trajectory once it is in the air;
  - the hitter's position, approach direction, take-off time and facing;
  - the blockers' positions;
  - the score.
  - Never the hitter's chosen aim or target. Put the inputs in one `VisibleAttack` struct and test that the defence function gets nothing
    else (a table test that feeds a struct with no aim field).
- **Spec:**
  1. **Read-based base (perimeter → read defence), pure `BotTeam.readDefence(visible, team) → { [id]: spot }`:** once the set is in the air,
     the hitter is the opponent closest to the set's predicted contact point, approaching. Place the non-blockers:
     - **line** defender on the hitter's line, in the block's shadow edge;
     - **cross** defender on the sharp diagonal past the block's inside hand. This is the "cut" lane.
     - **tip / short** coverage 6–10 studs behind the block;
     - **deep** defender on the most open deep lane.
     Bots on the far side of the court shift over: every non-blocker gets a spot from this scheme, whatever its zone. Assignment is by
     nearest arrival time, the same way as `receiveSpots`.
  2. **Open-lane read and commit, pure `BotTeam.laneOdds(visible, blockers) → { {cell, p} }`:**
     - From the hitter's predicted contact point and the block as it will be at contact (the same projection the hitter uses), score
       every spike cell by how open it is past the block. Turn the scores into probabilities with a softmax (temperature = new TUNE
       `Bot.ReadTemperature`).
     - **At the hitter's take-off** (visible), each assigned defender commits toward the most likely cell in its own area. It starts
       moving then, not at contact.
     - If the best cell is out of running reach but inside dive reach at the predicted arrival, it **pre-dives**: dive pressed so that
       the dive's contact window opens when the ball would arrive (reuse DiveMath; stamina cost as today).
     - A wrong guess is allowed and expected. That's the risk a real pre-dive takes.
  3. **Backup helper:** for every ball, the second-fastest teammate (not the owner) moves toward the owner's contact point. It takes the
     ball if the owner's touch is refused, or if its cost drops below the owner's by `Bot.HandOff` (existing). This is "assisting on the
     side they're not on".
  4. **Block cover:** when our block is up, one back-row player stands 4–6 studs behind the blockers. It plays the tool / wipe that lands
     in our court.
  5. **The attacker stops being predictable, or reads solve it:** today `BotBrain.attackAim` at difficulty 1 always takes the single most
     open cell. A defender running the same lane analysis would read it perfectly. At difficulty 1 the attacker instead picks among the top
     open cells with probability ∝ `exp(margin / Bot.AimTemperature)` (new TUNE, seeded rng, as now). Set the two temperatures so that
     neither side can fully read the other. Report both values with the stats.
  7. **(A-050) The block covers the hitter's reachable contact window, not one predicted spike:**
     - The blocker's take-off and position are chosen to maximise the share of the hitter's reachable contacts that its box seals.
       "Reachable contacts" = the planAttack window of contact times × the open-cell aims.
     - It must hold up against a contact one 1/30 s grid step earlier or later.
     - **Test:** a MatchSim run with the `planAttack` tc grid phase shifted by 1/60 s → block touch % within ±5 points of the unshifted run
       (20 matches).
     - Report the real-margin histogram of blocked spikes: most should be < −0.3 studs, not knife-edge.
  6. **Difficulty knob:** read noise and commit delay scale with `(1 − difficulty)`. At 1 there is no added error, but the lane read is
     still only a probability.
- **Metrics (MatchSim, 20 max-difficulty 6v6 set matches, seeds 8500–8519, with T-089 in):** before / after for:
  - dig %, kill %, block touch %, side-out %, touches per rally;
  - pre-dives (count, and how many guessed right);
  - backup saves;
  - cover saves off our own block;
  - the R-054 `digreach` histogram at contact.
  - Expected: digs from ~1 % up to a real share. Report it, don't tune to a target.
  - 0 invariant failures, replays 0 mismatches.
- **Tests (pure):**
  - `readDefence` places line / cross / tip / deep correctly for hitters at the left pin, middle and right pin, with 1–3 blockers.
  - `laneOdds` sums to 1, the most open cell has the highest p, and it is temperature-monotone.
  - A pre-dive is pressed only when the dive window covers the predicted arrival.
  - The `VisibleAttack` struct test (no aim field reaches the defence).
  - Aim sampling at temperature → 0 equals today's argmax.
- **Studio (Coder A, after T-088):** Bots6 spectate, 10 rallies:
  - defenders visibly shift toward the attack side;
  - at least one pre-dive;
  - a cover player is behind the block;
  - no new rejected touches.
  - Short screen capture.

### T-089 — Server-resolved blocks on the hitter's rewound path (A-049; blocking works online)
- **Status:** **ACCEPTED IN CODE 11:34 AM PST @ 7aceb6d (Coder B)** — BlockResolve (17 table rows), history blockHeld, TouchService hook (spike never broadcast, one Block broadcast with serverResolved; already_blocked dedupe; Stillpoint window from the freeze instant), windowEnd clamped at the net, MatchSim hitter latency: 1500 rallies at latency 0.06 → 29.4 % of spikes blocked, 113 of 659 blocks server-resolved, same total as latency 0. Deviation accepted: the TouchService-level row drives the pure hooks (no service stub under Lune) → wiring proved by lane A's Studio Pass. Follow-up R-061 (blocker's own BlockPress). **Owed: Studio Pass (Coder A, after T-088).** Was: OPEN — **lane [B]** (pure resolver + history flag + TouchService hook + MatchSim latency model + tests), right after R-040.
  Studio Pass **lane [A]** after T-088.
- **Milestone:** M7 / netcode (fixes R-055's main cause)
- **Why (Q-017, R-055 step 2 @ 4263711):**
  - A spike accepted with rewind r (~0.066 s for bots, more for humans online) starts a path whose first 0.04–0.08 s are already in the past.
    That is exactly when it crosses the block.
  - Clients (ActionController, BotService.detect) sweep only from when the path arrived (entry clamped to the drawn start). So the block is
    never requested.
  - Studio: 0 blocks in 34 rallies; 2 spikes went straight through a held, active box.
- **Spec:**
  1. **History carries the block intent:**
     - Each player history sample (TouchService Sample / the history buffer) also stores `blockHeld`: the server's latest
       `Net.ActionState.blocking` for that player at sample time.
     - Bots: their body's held block (BotService state, the same thing `blockActive` uses for them), exposed through the Actor history the
       touch checks already use.
     - `airborne` and the root are already there.
  2. **Pure `src/shared/BlockResolve.luau`:**
     ```
     BlockResolve.resolve(traj, t0, t1, blockers, step) → { id, t, fraction }?
     ```
     - Each blocker is `{ id, side, rootAt(t) → CFrame?, heldAt(t) → boolean, airborneAt(t) → boolean, hitboxMult(t) → number }`.
     - Walk [t0, t1] in steps ≤ `step` (Config.Net.HitSweepTime). Per step, use the body-relative segment (TouchMath.bodySegment with
       the blocker's roots at both ends: R-046 / R-051 guards).
     - Test `TouchMath.blockSweepFraction(..., tolerance 0)` (no HitTolerance: there is no client claim to forgive). The block must be
       active at the entry time (`TouchMath.blockActive(held, airborne, rootPos)`), and `TouchMath.blockIncoming(velocityAt(entry), root)`.
     - Result: the earliest entry over all blockers. A tie goes to the lower |id| (deterministic). nil if none.
  3. **TouchService hook:** when a Spike or Feint is accepted (not serves, unless the GDD says serves are blockable — check §3.10 and keep
     today's rule):
     - Run `resolve(spikeTraj, contactT, now, opposingBlockers)`.
     - If it hits, apply that blocker's Block at the entry time through the same internals as `block()`: the root is the history root at
       entry, plus stamina, Rules, wipe band, and the Zone multiplier at entry.
     - **Broadcast only the blocked trajectory.** Not the spike then the block: one BallTrajectory, `kind = "Block"`, toucher = the
       blocker, plus a `serverResolved = true` field for logs and the recorder.
     - The hitter's client prediction gets corrected by that broadcast, as today. Keep the correction on the existing path; no new
       client code is needed beyond the payload field.
     - Freeze: if a Stillpoint freeze starts at that contact, the resolve runs on game time after the unfreeze (`now` = game time).
       Nothing in the frozen interval counts.
  4. **Future part:** unchanged. Clients keep requesting Blocks for entries after the path arrived. A request for a ball the server already
     blocked → `already_blocked` (existing reason), one log line per blocker per ball.
  5. **MatchSim = game:**
     - The sim's spike path becomes visible to the blockers only `Bot.VirtualLatency` after contact. Blockers' own detection starts from
       then, like BotService.
     - The sim runs the same `BlockResolve` at acceptance.
     - Remove nothing else. The probe (AttackProbe) and match_stats lines stay.
- **Tests:**
  - **BlockResolve table rows:**
    - a held, airborne box crossed at +0.04 s with t1 = +0.066 → block at the entry;
    - not held → nil;
    - landed before the entry → nil;
    - ball moving away (outgoing) → nil;
    - two blockers → the earlier one;
    - equal times → the lower |id|;
    - Zone × 1.15 widens the hit;
    - a teleport frame in the history → world segment (R-051), no false hit;
    - t1 ≤ t0 → nil.
  - **TouchService-level (Lune harness, like the existing touch specs):** an accepted spike plus a rewound held blocker → one Block
    broadcast, stamina spent, Rules count one block touch; a later client Block request → `already_blocked`.
  - **MatchSim:** 6v6 at difficulty 1, latency on → block touch % reported. CI rows unchanged otherwise; replays 0 mismatches.
- **Pass (Studio, Coder A, after T-088):**
  - Bots6 spectate, ≥ 30 rallies: block touch % in Studio vs sim on the same settings within ±10 points (closes R-055 together with the
    jump-timing fix). Report `serverResolved` count vs client-requested blocks.
  - Human blocker (InputInject held block + jump at the net) vs bot spikes, 10 tries at lag 0 and at lag 0.1: blocks happen. Report the
    entry time and the correction on the hitter's side.
  - No double hit: the hitter's client never shows the spike flying past and then a block.
  - 0 new rejects except one `already_blocked` per late request.

### T-088 — Bots move with the same animations as players (no more gliding) (human)
- **Status:** **ACCEPTED 12:15 PM PST @ ccf5414 (Coder A)** — observed velocity (frame-rate independent smoothing; deviation accepted: 2.35 % at 0.3 s with τ 0.08 is fine), BotLocomotion plays the local player's own Animate tracks (verified ids), freeze pauses bot tracks (0 advance), cleanup, 0.071 ms for 12 bots, captures. Foot-slide ≤ 0.3 not met **and not met by players either** (Roblox run track: median 2.1) → target dropped; the bot-specific extra slide is the 30 Hz un-interpolated root → **T-091**. Was: OPEN — **lane [A], right after R-055** (needs Studio to look at it). Human 9:47 AM PST: "the bots just glide around… I want
  the bots to have the same animation as the player". This is an exception to the animation pause, asked for by the human.
- **Milestone:** M7 / AI + testing
- **Why they glide (from the code @ 42174c2):**
  1. **No velocity:**
     - BotService moves each bot by setting the CFrame of an **anchored** root (`makeRig`: `hrp.Anchored = true`).
     - An anchored part moved by CFrame reports `AssemblyLinearVelocity = 0`.
     - BodyAnimator reads exactly that (`stepCharacter` line ~810; also lines 338, 1186). So for a bot it sees speed 0 every frame.
     - Every speed-driven layer stays off: the shuffle / step legs, the run blend, the approach flag (`ANIM.ApproachSpeed`) and the
       flight amplitude. Only the holds and one-shots driven by attributes / broadcasts play.
  2. **No locomotion tracks:**
     - A player's legs cycle because Roblox's default `Animate` LocalScript plays the idle / walk / run / jump / fall tracks from the
       Humanoid's state.
     - A bot rig is not a player's character, so no Animate script runs for it.
     - Its Humanoid never enters Running with a speed either, because the root is anchored. So no walk or run track ever plays.
- **Spec:**
  1. **Velocity for bots, on the client, no new network traffic:**
     - Pure `PoseMath.observedVelocity(prevPos, pos, dt, prevVel, tau) → Vector3`: the finite difference of the replicated root position,
       exponentially smoothed (`tau` = new TUNE `Anim.BotVelocitySmooth`, default 0.08 s).
     - Return `prevVel` unchanged when `dt ≤ 0`.
     - Return zero after a jump of more than `Net.MaxRootStep` in one frame (a teleport or respawn).
     - BodyAnimator uses it wherever it reads `AssemblyLinearVelocity`, for characters under `Workspace.NetBots` only. Players keep the
       real velocity.
     - Vertical velocity for bots: the same difference, used for the flight / landing logic that reads `velocity.Y`.
  2. **The same locomotion tracks as the player:**
     - New client `BotLocomotion` (or a section of BodyAnimator), one per bot rig.
     - Load the **same animation assets the local player's Animate script uses**: read the ids from that script's `idle` / `walk` / `run` /
       `jump` / `fall` StringValue → Animation children, so it is literally the same set. Fall back to Roblox's default R15 ids only if they
       can't be read. Load them on the bot Humanoid's `Animator`.
     - Drive them the way Animate does, from the observed speed and `NetBotAir`:
       - idle below 0.75 studs/s;
       - walk / run blended by speed, with `AdjustSpeed(speed / 16)` like Animate's `onRunning`;
       - jump while rising, fall while descending.
     - Pure `LocomotionMath.state(speed, airborne, vy) → ("Idle" | "Walk" | "Run" | "Jump" | "Fall", playbackSpeed)` with the Animate
       thresholds.
     - BodyAnimator keeps layering on top exactly as it does for remote players: `base` = the Animator's value this frame.
  3. **Freeze:** FreezeController's `pauseTracks` only walks `Players:GetPlayers()`. Include the bot rigs under `Workspace.NetBots`, so bot
     tracks stop during Stillpoint too. `resumeTracks` already restores by track.
  4. **Cleanup:** stop and destroy a rig's tracks when it leaves `NetBots` (BodyAnimator already prunes its state there).
- **Tests (pure):**
  - `observedVelocity`: constant motion 24.4 studs/s at 30 / 60 / 144 fps → within 2 % after 0.3 s; teleport frame → 0; `dt = 0` →
    unchanged.
  - `LocomotionMath.state`: a table of speed / airborne / vy rows matching the Animate thresholds.
  - InputWindows / BodyAnimator rows: a bot path recorded at 60 fps gives a shuffle weight > 0.5 while moving.
- **Pass (Studio, Coder A):**
  - Bots6 spectate (BotDebug `mode … spectate=true`) and record 10 s of a bot running to its receive spot. Then do the same next to the
    local player sprinting the same path (or a remote player in a 2-player Local Server).
  - Walk / run cycle visible on the bot; foot slide ≤ 0.3 studs per step (lowest foot's world XZ drift while it is the stance foot).
  - Jump / fall tracks on a bot's spike approach.
  - Tracks pause during a Stillpoint freeze and resume after.
  - Screen captures before / after in STATUS.
  - 0 new console errors; frame time with 12 bots ≤ +0.5 ms.

### T-067 — Stillpoint, part 1: world freeze (everyone + the ball stop for 2 s, gray screen) (human)
- **Status:** ACCEPTED (reviewed 10:36 PM PST @ 57a3837 / status 0e7a413; CI green). The GameClock design (game time = real time minus frozen
  intervals, string attribute after the float32 catch) is better than shifting every timer — accepted as the deviation. Studio: freeze
  2.000 s, ball / character moved 0.0000, velocities restored, drop after timeout, every reject reason seen, console clean.
  **Owed, moved into T-068's Pass:** (a) the InputWindows rows at the freeze edges (standing rule 3: Technique1 × charge start / × LMB release /
  × landing; touch press × freeze start / × unfreeze; pick × timeout) — required, not optional; (b) one freeze from **real input** (InputInject
  Jump → hold PrimaryHit → Technique1 with the practice ball in range), not the debug bridge; (c) why `not_airborne` fired 0.12 s after take-off
  (history flag or the bridge's root?) — one line in STATUS. Late freeze start on the client → **R-038**. Respawn / practice change mid-freeze → **R-039** (fold into T-068).
- **Added 10:00 PM PST:** practice testing needs repeat presses — while any practice mode is on, the cooldown is
  `Techniques.Stillpoint.PracticeCooldown` (TUNE, 3 s, TuneList) instead of 90. Readout line on every activation / reject:
  `[NET] Stillpoint <accepted|rejected reason> (cooldown left x.x s)`.
- **Milestone:** M5 / techniques (pulled forward by the human)
- **Why:** human, 2026-11-25 ~6:25 PM PST, with a drawing: the first technique. GDD **§3.12b** (new) is the design; human answers: trigger = the
  Technique key while spiking (cooldown); timeout = the spike is lost; coverage = blocked by a block where the blocker is now / receivable by a
  receiver standing still (blue) vs needs a move / dive / unblockable (red). Assumption (unanswered, told the human): **only the hitter sees the map**.
  Name: **Stillpoint** (working; "Freeze Frame" is already the set technique — don't reuse it, and no SPIKED names).
- **Spec (server-authoritative):**
  1. `Config.Techniques.Stillpoint = { Cooldown = 90, FreezeTime = 2, ... }` (+ `Cooldowns.Stillpoint = 90` in the table), all TUNE + TuneList
     group "Techniques". For now bind it to **Technique slot 1** (key 1) for everyone (no loadout yet), behind a Studio / practice flag
     `Techniques.StillpointEnabled = true`.
  2. **Activation remote** `Net.TechniqueRequest { slot = 1 }` (or a dedicated remote): type-check, rate limit, then server checks — cooldown ready,
     no freeze already running, the player is airborne (rewound sample, same rule as the spike), the live ball is within the player's spike
     hitbox × mult + HitTolerance at the server's time (the same check TouchService does for a Spike; reuse it), ball not already touched by this
     player this flight. Reject with a reason in the touch readout.
  3. **Freeze:** server stores `{ hitter, contactPos = ball position now, t0 = now, untilT = now + FreezeTime }`, broadcasts `Net.Freeze { hitterId,
     contactPos, untilT }` and sets a replicated `NetFrozen` attribute. **Ball:** BallService pauses the live trajectory (on unfreeze every live
     trajectory's t0 shifts by the frozen duration; the renderer holds the ball at contactPos). **Players:** server anchors every character root
     for the freeze; each client also anchors its own (client-owned physics) and ignores movement / action input; BodyAnimator holds its last
     output (no pose time advances), jump float / charge timers pause. **Timers:** stamina, Zone, cooldowns, rally timers and the lag-comp history
     timestamps skip the frozen interval (shift by the frozen duration) so nothing jumps after the unfreeze.
  4. **Gray screen:** every client adds a ColorCorrection (Saturation −1, slight darken) for the freeze, removed on unfreeze. Studio console line
     `[NET] Stillpoint freeze by … at (x, y, z)`.
  5. **Unfreeze:** on the hitter's valid pick (part 2) or at `untilT` (timeout → **spike lost**: the ball drops from contactPos with `BallSim.dropAt`,
     no touch counted; cooldown is spent). Unanchor, restore physics state (velocities preserved: store each root's AssemblyLinearVelocity at
     freeze and restore it, so a player mid-jump continues the same jump).
  6. Disconnect / respawn during a freeze → unfreeze cleanly (timeout path).
- **Added 2026-11-25 8:55 PM PST (TouchService spot-check — freeze boundaries, timing-gap rule 3):**
  - **Touch requests in flight across the freeze:** a request with `clientTime` before the freeze start that arrives after the unfreeze must be
    judged at its own time on the pre-freeze trajectory (map server time through the FreezeClock: real time minus the frozen interval), not
    clamped by `rewindTime` to `now − MaxRewind` (which would land inside / after the freeze). Requests whose clientTime falls **inside** the
    freeze → reject `frozen`. Requests arriving **during** the freeze → reject `frozen` (except the hitter's pick remote).
  - **Inputs at the freeze edges (InputWindows rows, −3…+3 frames):** Technique1 press × spike-charge start / × LMB release (the spike itself) /
    × landing; any touch press × freeze start and × unfreeze (no double touch, no dropped press after the unfreeze — a press during the freeze
    is dropped by design, say so in the matrix); Stillpoint pick click × timeout (exactly one of: spike to the pick, or spike lost).
- **Tests (pure where possible):** a FreezeClock helper (`shift(t)` maps times across freezes; nested / back-to-back freezes rejected); trajectory
  pause → same positions before and after shifted by the freeze; activation validation table (cooldown, not airborne, ball out of range, already frozen).
- **Playtest (only when the human isn't in Play):** practice Spike (key 8): jump, press 1 with the ball in range → freeze 2.0 ± 0.05 s, gray screen,
  ball hangs in place, character stays mid-air, then (no click) the ball drops and the jump continues; press 1 out of range → rejected; cooldown
  respected. Console clean.

### T-068 — Stillpoint, part 2: coverage map (blue / red), click to spike at full power, practice dummies (human)
- **Status:** **ACCEPTED 12:03 AM PST** (follow-up a16f2e2 + R-042 9a6f6ef). Owed (explicit, standing rule 5 / class H): the human's 2-player run in HUMAN.md (freeze seen by the other player, reset mid-freeze, rising-blocker map check). Earlier review: BUILT (reviewed 10:58 PM PST @ 619eddb / b50dcad). The core is right:
  - buildSpikeTo lands 0.00 studs from the clicked cell at full speed;
  - the map matches the drawing;
  - the dummy blocker really blocks;
  - pick validation passes in Studio;
  - the compute is spread over 5 frames (worst frame 9.7 ms; 30 ms total at 1 stud is accepted, keep CellSize 1);
  - the new solver (not a generalised T-019) is accepted as a deviation.

  **Still owed before ACCEPTED (these were required for this task):**
  1. T-067's InputWindows freeze-edge rows (standing rule 3);
  2. one freeze + pick from **real input** (InputInject Jump → hold PrimaryHit → Technique1 → mouse click), not the debug bridge;
  3. a run at `IncomingReplicationLag 0.1` (standing rule 5);
  4. a 2-player run (Clients and Servers: the other player sees the freeze and the spike; reset their character mid-freeze → R-039);
  5. **R-039** (folded in);
  5b. **R-042** map accuracy (chord refine, moving defenders, server snaps the pick) — human 11:20 PM, required;
  6. **R-041** (below);
  7. A-043 (receive boxes for grounded players only).

  These can ship as one follow-up commit.
- **Milestone:** M5 / techniques
- **Spec:**
  1. **Targeted full-power spike (pure, TouchMath):** `buildSpikeTo(contact, target, power = 1, side)` → the spike trajectory from the contact point
     that lands at `target` (floor + ball radius) at full spike speed with the spike's ball feel (gravity / drag); nil when no legal path exists
     (net + clearance, antennas, out). Reuse the T-019 spike solver (it already lands along the camera yaw at a distance) — generalise it to a point.
  2. **Coverage grid (client of the hitter, computed once at the freeze, pure function in a new `StillpointMath`):** cells `CellSize` TUNE **1 stud**
     over the opponent's half, in bounds. For each cell centre: path = buildSpikeTo(...); no path → not drawn. **Blue** if the swept path intersects
     (a) any opponent's **block box** at their frozen pose, only for players whose block box is active (Block action / airborne at the net — use the
     same box TouchService checks), or (b) any opponent's **receive box at their frozen root and facing** (the box as drawn, whether or not they hold
     the stance — "if they were standing still"), before the ball lands. Otherwise **red**. Use the same swept-box tests TouchService uses (no new
     geometry). Budget: ≤ 30 ms for the full grid on the client (report the time); coarser cells if needed.
  3. **Map display (hitter only):** camera tweens to a high view over the opponent's half (like the human's drawing: top-down, net at the side),
     cursor unlocked; cells drawn as flat translucent tiles on the floor (blue / red, 0.6 opacity) plus a highlight under the cursor; the gray
     ColorCorrection stays but the tiles keep their colour (draw them in a layer the correction doesn't gray, e.g. a SurfaceGui / highlight, or
     use saturation −0.85 so colour still reads — pick what looks right and send captures). A 2 s countdown ring.
  4. **Click:** raycast the cursor to the floor → cell → `Net.StillpointPick { target = Vector3 }`. Server validates: the sender is the frozen hitter,
     before untilT, target finite and inside the opponent's court, `buildSpikeTo` from the stored contact gives a path → the ball leaves as a **Spike
     touch at power 1** (Zone multiplier as usual, AddTouch, Rules), then unfreeze (T-067 step 5). Invalid → ignored (the timer keeps running).
     Camera returns to the player on unfreeze.
  5. **Practice:** a Stillpoint practice setup: key in the P menu or practice mode that spawns **dummy defenders** (R15 rigs, anchored, server-owned)
     on side B like the human's drawing — 1 blocker at the net mid (block box active), 5 receivers spread over the half — so the map can be tested
     solo. Dummies use the same block / receive box functions.
- **Tests:** buildSpikeTo lands on target (3 targets, 1e-2) and returns nil for a spot behind the net-shadow / out; coverage on a hand-built scene:
  a cell straight behind the blocker (path through the block box) → blue; a cell at a receiver's feet → blue; an empty corner → red; a cell out of
  bounds → not drawn; pick validation table (wrong player, late, out of court, no path).
- **Playtest (only when the human isn't in Play):** practice with dummies: freeze → top-down capture of the map (compare with the human's drawing:
  a blue band behind the blocker, blue blobs around receivers, red elsewhere); click a red cell → ball lands within 1 stud of it at full power; click
  a cell behind the blocker → the dummy blocks it; timeout → spike lost. Map compute time.

### T-069 — Stamina from SPIKED: sprint drains in 8.16 s, refills in 16.4 s after a 0.3 s pause (human video)
- **Status:** ACCEPTED on tests (reviewed @ 211803a: 12.3 / 6.1 / 0.3, TuneList steps 0.5, 60 Hz sim full at 0.3 + 16.39 s. Studio timing owed — Rojo wasn't syncing; human asked to reconnect)
- **Milestone:** M2 / feel tuning
- **Why:** human, 2026-11-25 ~6:37 PM PST: a 21 s SPIKED recording, "the yellow bar at the bottom right is my sprint duration". Measured per
  frame (30 fps, bar fill from the yellow / dark boundary inside the bar, workspace script): full until 2.93 s, **linear drain to empty at 11.10 s**
  (fit slope −0.1226 / s → **8.16 s full → empty**), empty for ~0.3 s, then a **linear refill** (slope +0.0610 / s → **16.4 s empty → full**;
  refill line crosses 0 at ≈ 11.4 s → **≈ 0.3 s delay**). The refill kept going while the Roblox menu was open (player idle).
- **Spec:** `Config.Stamina.SprintCostPerSecond` 12 → **12.3** (100 / 8.16), `RegenPerSecond` 10 → **6.1** (100 / 16.4), `RegenDelay` 1 → **0.3**,
  each `-- T-069 human: SPIKED video, sprint drains 100 in 8.16 s / refills in 16.4 s after ~0.3 s (was …)`. Recharge (V, 30 / s) and the
  per-action costs unchanged (no SPIKED numbers yet). TuneList already has them — check.
- **Tests:** Config: 100 / SprintCostPerSecond within 8.16 ± 0.05 s, 100 / RegenPerSecond within 16.4 ± 0.1 s; any stamina-sim test re-based.
- **Playtest (only when the human isn't in Play):** sprint from full until empty: 8.1–8.2 s; stand still: regen starts 0.3 s after the last
  spend, full after ≈ 16.4 s more. Report both.
- **Note for later:** whether SPIKED's bar is one shared stamina (jumps / dives also drain it) or a sprint-only meter — ask the human with the
  next clip; today our design shares it (GDD 3.2).

### T-070 — Serve body animations: floater toss + punch, jump-serve toss into the T-058 spike (Q-011)
- **Status:** ACCEPTED on tests (reviewed @ 82e94aa: ServeHold with the ball on the left palm (ballOnHand reading approved), floater toss release under the toss start (0.32 / 0.10), punch with pelvis → shoulders → arm chain at 480 fps, flat wrist, hand stops in front of the chest; two-handed jump toss then the T-058 spike; remote serves from the toss broadcast; soles ±0.02; 11 tests. Left arm reaching to the centre line instead of moving the toss start: approved. Studio captures owed (Rojo))
- **Milestone:** M6 / animation
- **Why:** T-048 decision 6 / T-049 note / Q-011: both serves play no serve-specific body motion (the floater has none, the jump serve plays the
  plain spike one-shots).
- **Spec (PoseEvents + one-shots, standing animation rule applies):**
  - **Holding (NetServeHold):** ball in the **left** hand at chest height, left arm forward / bent ~90°, right arm relaxed at the side, feet
    staggered (left foot ahead), slight forward lean. The held ball (BallRenderer hold point) moves to the left palm.
  - **Floater toss (PoseEvent "ServeToss", kind Floater):** left arm lifts straight up and releases at about head height (the ball's p0 should
    match the left hand at release — move `Serve.HoldUp / HoldForward` if needed and report); right arm draws back into a smaller §3 bow
    (elbow high, hand beside the head); weight shifts onto the back foot.
  - **Floater hit (PoseEvent "Serve"):** step onto the left foot, trunk rotates through (pelvis first, then shoulders — T-058's chain, smaller
    amplitude: pelvis −15 → +10, shoulders −30 → +15), right arm **punches** through with a firm, flat wrist (no wrist snap — §10.5 notes the
    floater has no follow-through whip), short follow-through that stops in front of the chest.
  - **Jump-serve toss (kind Jump):** two-handed or right-hand high toss (arms up ~150° then release), then the normal approach / take-off
    poses; the spike is the T-058 spike (no new keys).
  - Remote players identical; every new timing in TuneList.
- **Metrics / tests:** the left palm within 0.3 of the held ball's hold point; at the toss release frame the hand within 0.5 of the toss p0; the
  §9 chain order on the punch (pelvis peak before shoulder peak before the right shoulder); §8 limits; the transitions start within one frame of
  their events (hold → toss → hit → hold-free).
- **Playtest / captures (only when the human isn't in Play):** floater: hold, toss release, contact, follow-through (side captures); jump serve:
  toss and contact. Before / after timeline in STATUS.

### T-071 — Spike release exaggerated like SPIKED: legs fling forward and the body scrunches into a tuck after contact (human + clip)
- **Status:** ACCEPTED (reviewed @ c8161ad: SpikeScrunch key 0.25 held to 0.35, unfold 0.50, Duration 0.6; fitted tuck hips 128 / knees −145 (§8), thigh-trunk 17°, foot − hip −0.48; peak hip speed 1360°/s; Exaggerate dial in TuneList; no clamp / overlap on any frame; offline = live. **T-076 sets the dial default to 0** after the human's real-spike reference — the tuck stays available)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~7:20 PM PST: "exaggerate the spike animation so that when I let go my legs fling forward and I scrunch my body" +
  a SPIKED clip (13.7 s, 30 fps). Measured frame by frame (crops around the character, 20 fps sampling, t from the clip start; one spike):
  - **contact ≈ 3.40 s:** hitting arm straight up overhead, trunk tall.
  - **3.45 – 3.50 s (+0.05 … +0.10 after contact):** knees already pulling up and forward, arms coming down.
  - **3.55 – 3.70 s (+0.15 … +0.30):** a tight **tuck / ball** — thighs pulled up to the chest, knees bent hard, trunk curled forward over them,
    arms wrapped in / down. It reads as a sudden crunch, much bigger than a real spike's jack-knife.
  - **3.70 – 3.85 s (+0.30 … +0.45):** unfolds — legs extend down, trunk straightens, ready for the two-foot landing.
  Today (T-058) SpikeAction → SpikeFollow has hips +20…45 / knees −20…−40 and Waist −10 / +20 — a mild jack-knife, no tuck.
- **Spec:**
  1. New key **`SpikeScrunch`** between SpikeAction (contact 0.10) and SpikeFollow, plus a re-timed follow-through, in the Spike one-shot:
     contact 0.10 → **scrunch peak at 0.25** (held / slightly drifting to 0.35) → **unfold by 0.50** → @hold (the airborne hold, then the normal
     Landing one-shot). Extend the Spike Duration to ~0.6 if needed; the Landing one-shot must still start within one frame of Landed (if the
     player lands before the unfold finishes, the landing wins — no legs through the floor).
  2. **Scrunch pose (first guess, fit by eye + metrics):** both Hips **+105** (thighs to the chest; keep T-058's pelvis yaw and the T-056 roll so the
     knees don't collide), both Knees **−120**, Ankles −30 (toes pointed), Waist **−40** (trunk curled forward; negative = flexion here), Root
     pitch **−15** (whole body tips forward over the ball), Neck +25 (eyes still forward / down at the ball), hitting arm whips down across the body
     to the opposite hip (RightShoulder ~+20, roll −20, elbow +60), left arm tucked to the chest (shoulder +40, elbow +110).
  3. **"Fling"** = the legs move fast: hips go from the contact value to +105 in ≤ 0.12 s (peak hip angular speed ≥ 700°/s) — use an ease-out
     (fast start) on the legs for that segment and a small per-joint delay so the knees lead the shins (whip).
  4. **Exaggeration dial:** `Anim.SpikeScrunch` (TUNE weight **1.0**, range 0 … 1.5, P menu → Animation) scales the scrunch key's offset from
     SpikeAction, so the human can turn it up / down live.
  5. Keep T-058 (pelvis rotation, split legs at the cocked pose, eyes on the ball), the R-019 / T-052 wind-up-on-frame-1 rule, §8 limits (hip
     flexion max 130, knee −145), no leg intersection (thigh / shin parts don't overlap — check with the RigFK boxes), remote players identical.
     Feint keeps its own soft follow-through (no scrunch).
- **Metrics / tests:** at the scrunch peak: thigh angle to the trunk ≤ 45° (knees at the chest), knee included ≤ 70°, trunk flexion ≥ 35°,
  feet above the hips' height − 0.5 (legs pulled up, not hanging); peak hip speed ≥ 700°/s between 0.10 and 0.22; unfolded by 0.50 (hips ≤ +30,
  knees ≥ −40); no §8 clamp; no leg overlap; landing one-shot timing unchanged.
- **Playtest / captures (only when the human isn't in Play):** side capture series at contact, +0.08, scrunch peak, +0.35, landing (compare with
  the SPIKED frames above); report the metric numbers and the timeline.

### T-072 — Input-timing audit: frame-window harness for every input around every state transition (human, after R-029)
- **Status:** ACCEPTED (reviewed @ 20436a4, CI green: InputLogic extracted (pure State + effects), InputSim 60 fps in Roblox order, 20 input × transition rows at −3…+3 in CI (0 gaps); 6 real gaps fixed (a–f: LMB before RMB, RMB-held take-off, LMB held into landing, keys held through dive end, Space held in air / dive / recharge / take-off frames, dive in take-off frames); Studio checks 1–3 within 1 frame. Q-014 → A-042)
- **Milestone:** M2 / robustness
- **Why:** human, 2026-11-25 ~7:50 PM PST: "make sure to include bugs like these as part of your routine inspections". R-029 was a 1–3 frame
  window where an LMB press was silently dropped. Find the rest before the human does.
- **Spec:**
  1. **Offline harness (`tools/input_windows.luau` + a spec):** drive the pure decision helpers (extract them from ActionController /
     CharacterController where they're still inline) through scripted timelines at 60 fps: for each **input** (PrimaryHit press / release,
     BumpStance press / release, Jump press / release, SetForward / SetBackward, Dive, Recharge, Sprint, Technique1) × each **transition**
     (Space release / OnTakeoff, Humanoid Jumping, FloorMaterial → Air, Landed, stance enter / exit, serve hold / toss / hit window, set / spike /
     receive buffer arm / expiry, dive start / end), place the input at −3 … +3 frames from the transition and record the outcome (what started,
     what was sent, what pose). Flag: dropped input, double action, wrong action, pose late > 1 frame.
  2. Report the full matrix in STATUS (✓ / ✗ per cell) and fix every ✗ in this task if it's small (< ~20 lines each); bigger ones become a
     `Q-###` with the proposed fix.
  3. Keep the harness in CI (lune test) so a future change that reopens a gap fails.
- **Playtest (Studio, only when the human isn't in Play):** spot-check the three worst cells from the matrix with InputInject at the exact frame
  offsets; before / after timeline.

### T-073 — Coder loop: shorter idle / error waits (human asked to speed things up)
- **Status:** ACCEPTED (reviewed @ f4f3c17: idle 120 s with early wake on a new Architect commit (fetch every 20 s), error backoff 120→240→480→900 logged, STOP ends waits; dry-run log shows the sequence)
- **Why:** human, 2026-11-25 ~8:05 PM PST: "is there any way to make this process faster". `tools/coder-loop.ps1` waits **600 s** after an IDLE
  iteration and **1800 s** after an error. The Architect reviews every ~5 min and often queues new work minutes after an IDLE, so the loop sits for
  up to 10 min with work waiting; one transient error (rate limit, network) costs 30 min.
- **Spec:** `$IdleSleep` 600 → **120**; `$ErrorSleep` 1800 → **exponential backoff 120 → 240 → 480 → 900 s max**, reset after a WORKED / IDLE
  iteration; log each wait in `coord\coder\loop.log`. `$WorkSleep` 20 stays. Also: at the start of an iteration, if `git log` shows the last
  Architect commit is newer than the loop's last iteration, skip any remaining idle wait (no-op if already running).
- **Pass:** the loop log shows the new waits; one forced error (e.g. a bad prompt path in a dry run) backs off 120 → 240.

### T-074 — Second Coder loop (Coder B) in its own clone, lanes + claims (human: "sure, do it")
- **Status:** ACCEPTED (reviewed @ 158b39e: Start ProjectNET B.bat → start-b.ps1 clones project-net-b, identity, rokit, -Lane B loop with own lock / log / title, no Rojo / Studio; lane headers in the prompt; claim step + conflict rule; CLAIMS.md; setup verified in the B clone (checks pass, dry run IDLE). Live B iteration → human double-click)
- **Milestone:** tooling
- **Why:** human, 2026-11-25 ~8:10 PM PST, after the speed discussion: run a second Coder in parallel ("I have some resets anyway"). Rules are in
  **PROTOCOL.md → "Two Coders"** (lanes, claims, push / rebase, B never uses Studio or Rojo).
- **Spec:**
  1. `Start ProjectNET B.bat` (repo root) → `tools/start-b.ps1`: if `..\project-net-b` doesn't exist, `git clone` the GitHub repo there
     (same remote, branch `main`), set the same repo-local git identity, `rokit install` in it; then start `tools/coder-loop.ps1 -Lane B` **in
     that clone** with its own window title ("Project NET - Coder B (leave open)"), its own lock (`coord\coder\loop-b.lock`), its own log
     (`coord\coder\loop-b.log`). It must **not** start Rojo, the keepalive or Studio.
  2. `tools/coder-loop.ps1` gains `-Lane A|B` (default A). The prompt it passes gets a lane header: for B, "You are Coder B: lane B only; never
     call any `mcp__Roblox_Studio` tool; never run rojo serve / rojo-ensure / the keepalive; leave Studio checks as owed (lane A)". For A, "You
     are Coder A: lane A, plus every owed Studio check and X-### request".
  3. `tools/coder-prompt.md`: add the claim step (PROTOCOL.md) at the start of an iteration and the lane rule; STATUS entries carry the lane.
  4. Create `coord/coder/CLAIMS.md` (header + format line). Add `coord/coder/loop-b.*` to .gitignore like the A files.
  5. `Start ProjectNET.bat` (A) unchanged except the lane flag. Both loops must coexist: separate locks, separate logs, separate windows.
  6. The `.claude/settings.json` permissions apply to both clones (same file in git) — note in HUMAN.md that B needs no extra permissions, and
     that the human double-clicks `Start ProjectNET B.bat` once.
- **Pass:** run `tools/start-b.ps1` once (or ask the human to) → clone exists, B's window runs one iteration that claims a `[B]` item (or reports
  IDLE if none), pushes the claim line, and A keeps running; report both loops' log lines.

### T-075 — Move every offline fit / spec to the normalized T062 rig and re-check (T-066 finding)
- **Status:** OPEN (lane B)
- **Milestone:** M6 / animation tooling
- **Why:** T-066 pass 2 found `tests/RigFK` modelled the human's pre-T-062 avatar (HeightScale 1.05); every player now spawns on the normalized
  rig (heights ×0.952, HipHeight 2.0). `serve_fit`, `spike_fit`, `recharge_fit`, `spacing_fit`, `ServeAnim` / `SpikeTwist` / `LegSpread` specs
  and `pose_harness` still use the classic rig, so their floor / contact numbers are ~0.1 off.
- **Spec:** switch them to `RigFK.fk(..., "T062")` (make T062 the default and keep `"Classic"` only if something still needs it), re-run every
  fit and spec, and list each metric that moved (before → after). Anything now out of its gate (soles off the floor > 0.03, palm-on-thigh,
  ball-on-palm, feet spacing, toe-out) → fix the pose value in Config in this task if it's a small refit (≤ ~5° / 0.05 stud), else a Q-###.
- **Tests:** all existing specs green on T062; a RigFK test that the T062 standing height is 5.089 ± 0.01 and HipHeight 2.0.

### T-076 — Spike rebuilt from a real slow-motion spike (human clip): legs fold back in the wind-up, swing down straight through contact
- **Status:** ACCEPTED (scheduled run 10:10 PM PST: pass 2b @ 26babf0 = R-034 CLOSED, CI green; items 1–9 + R-034 all reviewed — history below) — **pass 1 reviewed @ 0537dc0 (9:35 PM PST): items 1–6 OK.** Cocked L 5 / −95 (deviation from L 15 / −100 accepted: heel
  0.61 behind the hip, gate 0.6), arm up within 4° of vertical; legs straight by 0.06 s before the pelvis; contact feet 1.84 / 1.86 below the hips,
  knees 170; dial 0 drops the scrunch keys; live knee trace = offline; CI green. **Pass 2 owes:** items 7–9 (flight blend `PoseMath.flightPose`,
  secondary drift, every-joint > 5°/s metric take-off → Landed) **and R-034** (`JumpMath.timeToLand`; scale / fit the post-contact keys so a tap
  spike's follow-through finishes before touchdown — SpikeFollow at 0.50 is still after the 0.36 s tap touchdown).
  **Pass 2a reviewed @ 1bb1ff2 (9:53 PM PST): items 7–9 OK.** flightPose linear in vy (FullVy 73 ≥ 72.3 launch, no clamp), drift circles on
  axes the blend leaves alone + hinge flex, drift removed from st.output, TuneList ✅; §9 offline over 6 flights and live (tap 40 / full 53 air
  frames: 0 frames < 5°/s on all 13 joints) ✅; SetFollow knee change accepted. "Arms trailing vertical acceleration" → the vy blend is an
  accepted substitute. **Answer to the Coder's question: the 600°/s speed-change rule is for hand-overs only** (hold ↔ hold, shot → hold,
  shot → shot, take-off / touchdown edges) — **not** inside a one-shot's own keys; the QuadOut whips (take-off, spike start) stay as they are.
  **Still owed: pass 2b = R-034** (then T-076 is DONE).
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~9:00 PM PST: "I'm not really liking the spiking animation" + two real-match clips; the second (VNL, Japan, side-view
  slow motion, "the spike starts at 5.5 s") is clean enough to measure. Assumption (human didn't answer the style question; told them):
  **base the whole spike on this real clip and set the T-071 scrunch dial to 0 by default** — the tuck stays available in P → Animation.
- **What the clip shows (phases; slow motion, so use the order and the shapes, not the clip's seconds):**
  1. **Wind-up (held while charging, ×c):** left arm **straight up**, reaching toward the ball (shoulder flexion ~165–170, elbow ~0, hand open);
     right arm in the **bow** (elbow above the shoulder, hand behind the head — R-018 checks); trunk upright to slightly arched back; **both knees
     bent ~100–110° with the heels kicked up behind** (shins near horizontal, pointing back), thighs ~10–20° forward of the trunk line, a small
     stagger (one knee ~0.2–0.3 stud ahead). At the deepest point the whole body is a bow: chest forward/up, back arched, feet behind.
  2. **Uncoil (release → contact):** the **legs swing down and straighten first** (knees open to ~−10, hips ~0, toes pointed down), the trunk goes
     from arched to straight, the left arm pulls down to the side, then the right arm whips up to **full extension above and slightly in front of
     the head** at contact. Legs and arm move in opposition (feet go down / forward while the hand goes up / forward).
  3. **Follow-through:** the hitting arm continues forward and down (past ~45° below horizontal toward the opposite hip), the trunk flexes forward
     ~10–20° (a mild pike: hips ~+25 with the legs **straight**), then the legs prepare for the two-foot landing.
- **Spec:**
  1. **SpikeCocked:** legs → both heels back: LeftHip pitch ≈ +15 / LeftKnee ≈ −100, RightHip ≈ +5 / RightKnee ≈ −110 (replaces T-058's split
     L +30/−55, R −20/−105); keep T-058's pelvis yaw −30 / shoulders −55 / separation and the T-056 roll (feet ≥ 1.4); Waist arch as now (+15);
     LeftShoulder to straight-up-toward-the-ball (world: upper arm within 20° of vertical, tilted toward the ball), elbow ≤ 10.
  2. **SpikeAction (contact):** legs straight under the body — hips ≈ +5, knees ≈ −10, ankles −30 (pointed); trunk straight (Waist ≈ 0 … −5);
     right arm fully extended above / slightly in front of the head (elbow ≤ 15 at contact); left arm down by the side / chest. Keep T-058's
     pelvis-first chain (pelvis peak before trunk before shoulder) and add **legs before pelvis**: the knees start opening at release and reach
     ≥ 80% of their travel by 0.06 s (contact 0.10).
  3. **SpikeFollow:** arm forward-down (shoulder ≈ +40, roll −15, toward the opposite hip), Waist ≈ −15 (pike), hips ≈ +25 / knees ≈ −10 (legs
     straight), then Landing as today.
  4. **`Anim.SpikeScrunch` default 1.0 → 0** (comment: "T-076 human reference is a real spike; raise for the SPIKED-style tuck"). At 0 the
     scrunch key equals SpikeAction → follow, so the timeline must stay smooth (no hold at the old 0.25–0.35 window: when the dial is 0, sample
     straight from SpikeAction to SpikeFollow).
  5. Re-run T-058's SpikeTwist checks with the new legs (pelvis / shoulder yaw, separation still pass; replace "left knee ahead ≥ 0.8" / "right heel
     behind ≥ 0.8" with: **both heels ≥ 0.6 behind the hips and above the knees at the cocked pose**; at contact **both feet below the hips by
     ≥ 1.5** and knee included ≥ 160°). Feet ≥ 1.4 apart on every frame (T-056), §8 everywhere, no leg overlap.
  6. Standing animation rule: the T-052 / R-029 wind-up still starts within one frame; landing unchanged.
- **Added 2026-11-25 ~9:10 PM PST — whole-flight motion (human: "it looked too stiff in the air — after the animation was done the body just
  froze; this clip shows how the body moves at all stages of the jump"; human confirmed the real-clip direction):**
  7. **No frozen body anywhere in the air.** Today, when the Spike / Feint / Set / Block one-shot ends, the character sits in the static
     `Airborne` hold until Landed. Replace the static airborne hold with a **velocity-driven flight blend** (pure helper, e.g.
     `PoseMath.flightPose(vy, apexVy window, timeSinceTakeoff)`): **Rise** (vy > window: body long, legs extended down, arms finishing the
     take-off swing) → **Apex hang** (|vy| ≤ window, the T-036 float: legs relax slightly bent, arms drift) → **Fall** (vy < −window: legs
     reach down and the knees start to bend to absorb, arms come forward / out for balance, trunk returns upright, chin level). Blend
     continuously by vy (no steps), and let every one-shot end **into this flight blend** (not a static pose).
  8. Small secondary motion on top (breath-like ±1–2° trunk / shoulder drift, arms trailing the body's vertical acceleration) so the body never
     holds still.
  9. **Metric (same as the T-066 dive rule):** from take-off to Landed, for a plain jump, a spike, a feint, a set in the air and a block: every
     upper-body joint **and** hips / knees move > 5°/s on every frame (no joint still for 2+ frames) and no frame jump > 600°/s; the landing
     one-shot still starts within one frame of Landed. Put it in a test over the sampled flight (InputSim / AnimEdgeSim time base).
- **Captures (Studio, side view like the clip):** cocked (charge 1), +0.05 (legs uncoiling), contact, follow — side by side with the clip frames
  in STATUS (describe the match per phase).

### T-118 — Owner menu, players / spectators, and keys that never fire while typing (human 8:30 PM PST Nov 29, confirmed 8:35)
- **Status:** **Part A ACCEPTED IN CODE 9:03 PM PST Nov 29 @ 2b1ad42** (menu + key removal + ChatFocus chat-safe input incl. M + spectator camera; 9 rows incl. a chat-safe source lint with 3 caught mutations; check_all 474 s; CI 46356332157 green). A's Studio 2-client session is owed after B + C land; when C's ChatGate lands, `ChatFocus.combine` becomes `ChatGate.typing` (one line, either coder). **Part B ACCEPTED IN CODE 9:30 PM @ 6ee2e7e** (RoleService + RoleRules, OwnerCommand owner-first then strict parse, rally-start hand-off, all-spectating bots-vs-bots, parking, `spectator` refusals in Touch / ActionState / Serve / Technique / Pick, machine never aims at a spectator; Roles.spec 22 rows + 200×40 random sequences + 30/60/144 fps + 6 mutations; sim hash unchanged on the same tree, 32f2b2e4 = HEAD baseline; CI 46359327291 green; Q-060 → A-097 all three readings accepted). **Part C ACCEPTED IN CODE 9:36 PM @ b126ec4** (OwnerGate pure + OwnerService sets NetOwnerUserId; owner_only first in PracticeCommand / PracticeDummies / TuneRequest / HeatMap / ReplayList / ReplayFetch / OwnerCommand; ChatGate + ChatFocus swap; OwnerLint server + client rules with 8 mutations; check_all PASS on the merged A+B+C tree, 1521 tests). **T-118 DONE IN CODE; the human publishes now. The Studio session is deferred (item 5).** A-098: StillpointController's MB1 pick is exempt from the chat lint (a mouse click, it unfocuses chat) — C moves it to the exemption table with that reason. Spec: **GDD §2b**.
- **Human:** "i want it so that i can choose when i want to be a player or not in a menu and with all these keybinds … only me the owner should do
  it, making it a key bind normally makes it pop up while im typing, there should be a little menu that can let me choose between people who are
  players and not cuz i want to spectate while my friend plays". Restated and confirmed (describe-it-back). Friends keep only the Settings menu (M),
  and "when they are typing it doesnt affect the setting menu". Replay (H) is owner-only. Friends can't switch themselves; only the owner can.
- **Contract (fixed now so A, B and C work in parallel; change it only through QUESTIONS.md):**
  - Workspace attribute **`NetOwnerUserId`** (number), set by the server at boot and whenever the Studio owner changes.
  - Player attribute **`NetRole`** = `"Player"` | `"Spectator"`, server-set only, default `"Player"`, kept across respawns.
  - New RemoteEvent **`OwnerCommand`** (client → server), payload `{ kind = "role", userId = number, role = "Player" | "Spectator" }`. Anything
    else is rejected and logged. Bots and drills keep their remotes (`PracticeDummies`, `PracticeCommand`), but the menu sends an **explicit**
    mode (no "next in the cycle").
  - Reject reasons: **`owner_only`** (any owner remote from a non-owner), **`spectator`** (any touch / action / serve from a spectator). Log
    `[NET] <reason> <remote> from <name>`.
- **Part C [lane C] — FIRST (small; A and B call it):**
  1. `src/shared/OwnerGate.luau` (pure): `isOwner(userId, creatorType, creatorId, groupRank, isStudio, studioOwnerUserId)`, as GDD §2b.
     Rows: user game, group game (rank 255 yes, 254 no), Studio first-player, Studio override, unpublished (CreatorId 0) outside Studio = nobody.
  2. Server `OwnerService`: `IsOwner(player)`, sets `NetOwnerUserId`. In Studio the owner is the first player to join; when they leave, the next
     earliest. Add the NetDebug bridge `SetOwner(userId)` (DebugGate only).
  3. **Gate every owner remote on the server** with it: `PracticeCommand`, `PracticeDummies`, `TuneRequest` (fold into `Tune.canEdit`), the heat
     map request, `ReplayList` / `ReplayFetch`, and B's `OwnerCommand`. A non-owner gets nothing and the `owner_only` log.
  4. `src/shared/ChatGate.luau` (pure): `typing(focusedTextBox: boolean, chatBarFocused: boolean): boolean`. `chatBarFocused` =
     `TextChatService.ChatInputBarConfiguration.IsFocused` (the chat bar is a CoreGui box that `GetFocusedTextBox` can't see, which is why keys fire
     while typing in the live game today). `InputGate.passes` takes `typing` in place of `textBoxFocused`.
  5. **Lint row (like ClockLint):** every `InputBegan` / `ContextActionService` bind under `src/client` goes through InputGate / ChatGate, and every
     server handler of an owner remote calls `OwnerService:IsOwner`. A new handler that skips either fails the row. Mutations: drop the gate in one
     handler of each kind.
- **Part B [lane B] — the Spectator role (server):**
  1. Add the `OwnerCommand` remote (NetNames) and its handler: owner-gated (C's `IsOwner`; until C lands, call a local `isOwner` that C swaps),
     validates the payload, sets `NetRole`.
  2. BotService / PracticeService: a Player-role human on side A joins team A at the next rally start (R-056 rules). A Spectator leaves at the next
     rally start, and a bot (Mate) fills the slot. Every human spectating keeps the bots playing (6v6 bots-vs-bots, Bots never turns itself off
     for that). The R-056 "press 4 to join" path goes away; joining is the role.
  3. Park the spectator's character beside the court (outside the free zone, by the antenna, facing the court), with the actions off. TouchService
     / PlayerStateService / ServeService / TechniqueService reject a spectator (`spectator`). The ball machine never targets a spectator.
  4. **Exit table (rows):** role set mid-rally / between rallies / during a freeze / during a replay; spectator respawns; spectator leaves the game;
     owner leaves; Bots turned off and on; all humans spectating; switch back to Player. Plus 30 / 60 / 144 fps rows for the rally-start hand-off.
     **Speed (8:58 PM): no phase-standard sweep for T-118.** One `MatchSim` default-hash run is enough: **ed3b5f37 must not change** (no bot logic change).
- **Part A [lane A] — the menu and the client:**
  1. **Owner button + menu** (one ScreenGui, small, top-left, under the Roblox buttons). It shows only while `LocalPlayer.UserId ==
     NetOwnerUserId`. Three sections: **People** (every player, a Player / Spectator switch → `OwnerCommand`; refreshes on `NetRole` / join /
     leave), **Bots and drills** (the 5 opponent choices + 6 drills, highlighting the server's current values from the Workspace attributes),
     **Tools** (open Tuning, Hitbox editor, Heat map, Replay: their existing panels).
  2. **Remove the keys** P, J, G, H, 4, 5–9, 0 from `Actions` (and from the Settings rebind list). The menu is the only way in.
  3. **Chat-safe input:** every controller with its own key listener (Settings M, Replay, Hitbox, Camera, Stillpoint, TuneMenu, HeatMap,
     Practice, Input) asks ChatGate. Typing in chat moves nothing and opens nothing, **M included**.
  4. **Spectator camera:** while `NetRole == "Spectator"`, the T-117 free camera (add a `spectate` input to `CameraMath.cameraMode`) and a small
     banner "SPECTATING — WASD / Q / E, hold right mouse to look". Switching back eases to the aim camera (the T-117 unlock path).
  5. **(DEFERRED 9:31 PM, human: "no need to test it i can just run it for now im on a time crunch we can test later") — NOT blocking T-118; the human publishes as soon as part C lands and plays it himself. Run this session later, after R-114, and fix what it finds.** **Studio session (2 clients, Rojo synced):** Player1 (owner) sees the button; Player2 doesn't, and Player2 firing `OwnerCommand` /
     `PracticeDummies` / `TuneRequest` by script logs `owner_only` and changes nothing. Owner sets Bots6, then sets himself Spectator: a bot takes
     his slot at the next rally, he flies the camera, Player2 plays 10 rallies with 0 `spectator` rejects for Player2. Typing
     `jghp4567890m wasd` in chat on both clients opens nothing and moves nothing. Owner switches back: joins at the next rally. Captures of the menu
     and of spectating.
- **SPEED (8:58 PM, the human is waiting): commit in slices, each with its checks, as soon as it passes.** C: slice 1 = `ChatGate` + `InputGate`
  change + `OwnerGate` pure + rows (A needs these first), slice 2 = `OwnerService` + server gating, slice 3 = the lint row. B: slice 1 = the
  `OwnerCommand` remote + `NetRole`, slice 2 = lineup / parking / rejects, slice 3 = the exit table. A: slice 1 = key removal + chat-safe input
  (that alone fixes the typing bug), slice 2 = the menu, slice 3 = the spectator camera, then the Studio session. Rows and mutation checks stay
  (quality bar unchanged); only the sweeps are skipped. If two of you need the same file, the later one rebases; don't wait for each other.
- **Order inside T-118:** C's part goes first (rows in ~1 iteration). B and A build against the contract at once; A's Studio session runs after B
  and C land. The Architect re-runs the rows and the lint at review.

### T-119 — Run the slow pre-commit check on the cloud VM (`check_all --host`) (Architect 9:02 PM PST Nov 29, after the human asked about his cloud server)
- **Status:** **ACCEPTED IN CODE 12:46 PM PST Nov 30 @ f1f5b21** (A: exact guarded tree tar over a merge-base worktree, fingerprint before/after on the VM, shared VM lock, local fallback). Live run owed (needs gcloud + `.simhost` on the PC — HUMAN.md). A-111: `--host` goes into CLAUDE.md after the live run.
- **Why:** check_all took 4.5–12 min per commit tonight (743 s for A), with three coders, Studio and a live Roblox session on one laptop. Step 4
  (`tools/test_all`, the whole Lune suite) is most of it, and the VM has many more cores. The VM sits idle unless a sweep runs.
- **What:** `lune run tools/check_all --host` runs steps 1–3 and 5 locally, as now, and step 4 on the VM in .simhost: push the exact tree
  (a temp ref or `git bundle` of HEAD + the uncommitted guarded files as a patch), run `tools/test_all` in its own worktree under the T-105
  VM-wide lock (sweeps and checks queue fairly; a check jumps ahead of a queued sweep), and bring back the result lines. The pass file is written
  only if the remote run tested **the same fingerprint** the local steps saw (compute it on both sides; mismatch = fail, nothing written).
  The last user out stops a VM it started (T-105 rule). If the VM is unreachable or busy for > 60 s, fall back to the local step 4 and say so.
- **Rows:** fingerprint mismatch writes no pass; a remote failure fails check_all with the failing test names; the fallback path; two coders'
  checks at once give both correct results (worktrees); the guard still refuses a commit after an edit made during the remote run. Mutation:
  skip the fingerprint compare → the mismatch row fails.
- **Live check:** one `--host` run on the current tree; report local vs remote wall time and the plain count. Then add `--host` to the
  CLAUDE.md check line via a QUESTIONS.md proposal (CLAUDE.md is the Coders' file; the Architect approves).

### T-120 — Record every live match and analyze it frame by frame (human 11:30 PM PST Nov 29, confirmed 11:35)
- **Status:** OPEN — **Part C ACCEPTED IN CODE 1:55 AM (slices 1–3 + R-123 / R-124 byte cap)** — live use waits on the human's HUMAN.md API-key steps + a re-publish; owed: the first real live report (Architect dispatches live-report.yml once the variable exists). Was: **Part C slices 1–3 IN CODE 1:22 AM** (slice 3 edf45b1: LiveCloud + tools/live_fetch over Open Cloud data stores v2, LiveReport + tools/live_report — Bug! marks first, twitch, rejects, misses, match_stats — and live-report.yml every 6 h); **R-123 major (byte cap / shared storage) + R-124 open before it counts as done**; A-099: goals in the track after R-117. (C: d558018 LiveRecording core; 6a8c7b2 LiveWriter + RecorderService DataStore glue, budget-gated, BindToClose ≤ 25 s, retention sweep; 10 rows); **Reviewed 1:10 AM (scheduled, A–L):** codec / chunk keys (≤ 50 chars, hyphen-less JobId) / JSON-size guard / queue / sweep / BindToClose are right; Roblox API names type-check against luau-lsp's Roblox definitions (CI `checks` green @ 5e90285). **R-123 major** (no byte cap: ~5.9 MB per played hour, and the experience's DataStore storage is shared with settings saves) + **R-124 minor** (index counts dropped chunks) come **before slice 3**. Slice 3's live_fetch lists keys and reports missing chunks as gaps. Slices 3+ (live_fetch / live_report / workflow) follow. **PART A ACCEPTED IN CODE 12:10 AM PST Nov 30** (A, b89c90b: Bug! button + note ≤ 80 chars, `{ kind = "mark", note? }` in RoleRules.parseCommand with exact keys per kind, owner gate before parse, 1 / 2 s, RecorderService:Mark + `Marked` signal for part C, honest "Not marked" toast while nothing records; 5 rows, 9 mutations, check_all PASS 1526). Owed: the light Studio row (HUMAN.md; A's Claude Code on the PC has no Studio MCP yet). Minor **R-120** (silent drop at the cooldown edge) after R-114. **Part C** claimed by C 00:05 (slice 1 = pure codec). B's R-117 adds the twitch detector.
- **Human:** "make sure u record all games that are played outside the studio test aswell and analyze them frame by frame". Restated + confirmed:
  every match on the published game is saved (events + everyone's position several times a second) to the game's DataStore, last 7 days,
  nothing else in the game changes; a tool pulls them and checks them frame by frame (stuck / twitching bots, reachable misses, rejected
  touches) and problems become tasks; an owner-only **Bug!** button in the Owner menu marks the moment.
- **Part C [lane C] — server + tools:**
  1. **Live recording:** RecorderService records in live servers too (today Studio / engine only): the MatchLog v1 events **plus a position
     track** (every player + bot root position, facing, state, at `Config.Recording.TrackHz` 10 Hz, quantised: cm ints, delta-coded) and the
     ball. Write in **chunks** (≤ 1 MB after JSON + compression `HttpService:JSONEncode` + a simple RLE/delta; check the 4 MB DataStore value
     limit with a 2× margin) to DataStore `NetMatchRecordings` v1: key `<yyyymmdd>/<jobId>/<matchN>/<chunk>`; an index key per day
     `<yyyymmdd>/index` (UpdateAsync append: jobId, match, chunks, start / end time, players count, bug marks). Flush every 60 s and on
     match end + `game:BindToClose` (≤ 25 s budget). **Retention 7 days:** set the DataStore entry `expiration`/TTL if available, else a
     server-start sweep that removes day keys older than 7 days (one per server start, budget-safe).
  2. **Budgets / safety:** never exceed the DataStore request budget (`DataStoreService:GetRequestBudgetForRequestType` before each write; queue
     and retry with backoff; drop the oldest chunk with a `[NET] recording dropped` log rather than block gameplay). Recording never yields the
     game loop (task.spawn / a writer coroutine). Studio keeps today's NetDebug dump unchanged. `Config.Recording.Live` true.
  3. **`tools/live_fetch.luau`** (Open Cloud DataStore API: list keys by day prefix, get entries; key from env `ROBLOX_API_KEY`, universe from env
     **`ROBLOX_LIVE_UNIVERSE_ID`**) → `.cache/live/<day>/<jobId>-<match>.jsonl` (MatchLog v1 + `track` lines). **`tools/live_report.luau`**: runs
     `tools/match_stats` + the T-094 missed-reachable detector + R-117's stuck / twitch detector + every rejected touch, per match, with the
     **Bug! marks listed first** (±10 s around each mark, frame by frame: every actor's position / state / task). Output markdown +
     JSON.
  4. **Workflow `live-report.yml`** (workflow_dispatch + a schedule every 6 h): fetch the last 24 h, run the report, upload it as an artifact
     and write the summary. The Architect reads it and turns findings into R-### items.
  5. **Rows:** chunking round-trip (track encode/decode exact to the cm), the 1 MB / 4 MB guards, budget queue (writes wait, never block,
     oldest dropped with the log), BindToClose flush, retention sweep picks only > 7-day keys, the Open Cloud request builders (no network in
     rows), the report on a recorded Studio match + a synthetic twitch. Mutations as usual.
- **Part A [lane A] — the Bug! button:** in the Owner menu (owner only), one press → `OwnerCommand { kind = "mark", note = <optional ≤ 80
  chars> }` (extend `RoleRules.parseCommand` / OwnerService gate: owner only, rate limit 1 / 2 s) → RecorderService writes a `mark` event
  {by, t, frame, note} and flags the index. A toast "Marked — the next report starts here". Rows + the payload table.
- **Human action (HUMAN.md):** add DataStore read permission for the **test spike** universe to the existing API key, and add the repo
  variable `ROBLOX_LIVE_UNIVERSE_ID`.

### T-121 — Switch a coder between the PC and the laptop remotely (human 11:38 PM PST Nov 29)
- **Status:** OPEN — **DONE IN CODE @ 435782e (C); the 12:12 AM live check-in's "ACCEPTED IN CODE" is withdrawn by the scheduled review: R-118 major** (a failed hand-over push leaves the clone on the wip branch; the next launcher then pushes the WIP commit to main or skips the host write, and a conflicted pull reports "pushed") + R-119 minor (secret files in `git add -A`). Rules / rows / sandbox run reviewed: the normal path is sound (watcher every 60 s, kill via the job's PID tree, reset only after the WIP push, never-twice apply). Live PC ↔ laptop check owed (human's machines). Was: lane [C], FIRST for C.
- **Human:** "when im only on my computer i want to run all three but when i leave and take my laptop ill only run b and c then use my laptop
  for A when im at my location we need to find a way to remote cancel the A bot so i can run it on my laptop too". The PC stays on 24/7.
- **Rule (PROTOCOL, file `coord/hosts/<lane>`):** one line, the `COMPUTERNAME` that runs that lane (+ a time). Missing file = any computer.
- **What:**
  1. **Launchers** (`tools/start.ps1` for A, `tools/start-b.ps1` / C): on start, write `coord/hosts/<lane>` = this `$env:COMPUTERNAME`, commit
     `human: Coder <lane> now runs on <name>` and push (pull --rebase + retry; commit-guard exempt: coord only). Then, if
     `origin/wip/<lane>-*` from another computer exists and the clone is clean, apply it (`git diff main...origin/wip/<lane>-<other> | git
     apply --3way`), print what it applied, and leave the branch for the human to delete. Then start the loop as today.
  2. **Loop** (`tools/coder-loop.ps1`): a watcher every 60 s (also at each iteration start) runs `git fetch` and reads
     `origin/main:coord/hosts/<lane>`. If it names **another** computer: stop the running claude process, commit everything uncommitted
     (code + coord) to branch `wip/<lane>-<this computer>` (force-free: a new branch each time, `-<yyyymmdd-hhmm>` suffix if one exists),
     push it, switch back to a clean main, release the lane's claim in CLAIMS.md with a line "(moved to <other>; WIP on wip/…)", push, print
     "Coder <lane> moved to <other>. This window can be closed." and exit. Rojo / Studio are left alone.
  3. **Remote switch without a launcher:** the human can tell the Architect in chat ("move A to the laptop") and the Architect writes the host
     file; or from a phone, edit `coord/hosts/A` on github.com. Both work because the loop reads origin, not the local file.
  4. **Rows (Lune, pure parts):** host parse (missing / same / other / garbage → treated as "any"), the wip branch name picker, the claim-release
     line, the apply-only-when-clean rule. **Live check (on the human's machines, owed):** start A on the PC, then on the laptop: the PC's A
     exits within 2 min with its WIP on a branch, the laptop's A applies it. Report in STATUS + HUMAN.md how to use it.

### T-122 — Owner is always Peter3ta; a cleaner, tabbed owner window in the style of admin / mod panels (human 10:33 AM PST Nov 30, confirmed 10:36)
- **Status:** **Part 1 ACCEPTED IN CODE 12:15 PM PST Nov 30 @ de0ea00** (C: `Config.Owner` Peter3ta / 4668090481, `OwnerGate.isOwner` / `ownerOf` by UserId only, creator / group / first-player rules and `GetRankInGroupAsync` gone, `NetOwnerUserId` 0 while he is away, SetOwner stand-in DebugGate-only; 6 rows + the first-player mutation). Studio rows owed (A): Play Solo as Peter3ta → Owner button; 2 test clients → no owner, `owner_only`; `SetOwner(-1)` → Player1 owns. Live tuning still also needs `PlaceOwner.isCreator`, but `AllowLiveTuning` is false, so nothing changes today; revisit only if the human turns live tuning on for a group-owned place. **The human can re-publish now (both parts in code).** **Part 2 ACCEPTED IN CODE 11:10 AM PST Nov 30 @ f5f2605** (A: tabbed draggable window, sidebar / narrow tab row, search, segmented rows, tiles, Report, every click toasts; Studio captures owed). Part 1 [lane C] OPEN. Spec: GDD §2b (owner rule rewritten).
- **Human:** "make the owner menu a lot neater and cleaner and separate its functions so it's easier to navigate also the owner shouldn't be
  whoever joins first it should always be me Peter3ta" + "take inspiration from mod menus or admin menus online". Restated (tabs People / Match /
  Tools / Report, title bar with ✕, reopens on the last tab, Esc closes, Peter3ta always the owner) and confirmed.
- **Part 1 [C] — owner identity:**
  1. `Config.Owner = { Username = "Peter3ta", UserId = <number> }`. Resolve the UserId once from the PC (e.g. `curl -s -X POST
     https://users.roblox.com/v1/usernames/users -H "Content-Type: application/json" -d '{"usernames":["Peter3ta"]}'`, or
     `Players:GetUserIdFromNameAsync` in Studio) and write the number in Config with a comment. Not a secret.
  2. `OwnerGate.isOwner(userId, …)` = `userId == Config.Owner.UserId`, in Studio and live. Remove the creator / group-rank / first-player rules.
     `NetOwnerUserId` = Config.Owner.UserId while that player is in the server, else 0. The DebugGate-only `SetOwner` bridge stays for multi-client
     Studio harnesses (never live; a row proves DebugGate off → the bridge doesn't exist).
  3. Rows: Peter3ta in Studio = owner; another account in Studio (first to join) = not owner; live: CreatorId ≠ owner unless it's Peter3ta's id;
     owner leaves → 0; owner rejoins → owner again; mutation (first-player fallback back) caught. OwnerLint unchanged.
- **Part 2 [A] — the owner window (inspiration: common Roblox admin / mod panels; mechanics and layout only, no copied art, icons, names or text):**
  1. **Window:** one draggable panel (title bar "Owner", ✕ close, drag by the title; clamped on screen), dark translucent background, one accent
     colour, rounded corners, consistent 8 px grid spacing, scales with screen size (UIScale by viewport), a short open / close tween. Opens from
     the Owner button only (no key); Esc closes (not while typing, ChatFocus); remembers the last tab and position for the session.
  2. **Navigation:** a left sidebar (or top tab row if narrow) with 4 tabs: **People**, **Match**, **Tools**, **Report**; one tab's content at a
     time; the active tab highlighted; hover states on every button; simple glyph icons drawn from text / basic shapes (no imported assets).
  3. **People:** a search box filtering by name; one row per player (display name + @username, owner marked), a two-state segmented toggle
     Player / Spectator; a count line ("3 players · 1 spectating"); updates live on join / leave / NetRole.
  4. **Match:** two labelled groups — **Bots** (Off / Dummies / 1 / 3 / 6) and **Drills** (Serve / Receive / Set / Spike / Block / Off) as segmented
     button rows; the server's current values highlighted; a one-line status ("6 bots · no drill").
  5. **Tools:** four large tiles (Tuning, Hitbox editor, Heat map, Replay) with one-line descriptions; tools that take the camera close the window.
  6. **Report:** the note box + Bug! button (T-120 part A behaviour unchanged) + the last mark's toast text shown inline.
  7. **Feedback:** every action answers with a small toast (sent / done / refused + reason) — no silent clicks.
  8. **Rows:** the model (tab state, last tab, search filter, segmented state from attributes, status lines), layout rules (no overlap at 3
     viewport sizes, every control ≥ 32 px tall), Esc / ChatFocus, the existing T-118 / T-120 rows still pass. **Studio captures** of each tab at
     1080p and a small window when A has Studio (owed if Studio MCP isn't connected on that computer).

