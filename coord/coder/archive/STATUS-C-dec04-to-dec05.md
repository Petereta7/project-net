# Coder C status reports — archive (entries 2026-12-04 → 2026-12-05 5:30 PM PST)

> Moved verbatim from `coord/coder/STATUS-C.md` (handbook 04 standby, archive pass 4, 2026-12-05). Every entry here is accepted in code or
> closed: T-122 part 1 (seed; T-122 archived), the accepted STANDBY mutation-row / archive items, T-190, R-194 part 2, T-191, T-179, T-193,
> T-175, T-176, R-195, R-196, R-197 (+ part 2), T-197, R-204, R-199, R-202. Owed Studio rows stay listed in REVIEWS.md's header.
> Grep it by ID; never read it whole.

### T-122 part 1 — DONE @ de0ea00 (d0629ed before the rebase onto A's R-035; check_all re-run after it: PASS all 5 checks (247 s), 1890 passed = the plain count) (owner identity: always Peter3ta by UserId) (Coder C)
- **What (GDD §2b, T-122 part 1 items 1–3):**
  1. `Config.Owner = { Username = "Peter3ta", UserId = 4668090481 }`. The id was resolved from the PC with the spec's
     `POST https://users.roblox.com/v1/usernames/users` (`{"requestedUsername":"Peter3ta","id":4668090481,"name":"Peter3ta"}`); comment in Config
     says where it came from. Not in TuneList (identity, not gameplay). `tests/Config.spec` "every leaf is a number" now allows the one string
     `Owner.Username` (like the `SoundId` exception).
  2. `OwnerGate` rewritten, pure: `isOwner(userId, ownerUserId, override?)` = userId == (the override if set, else ownerUserId), 0 never owns;
     `ownerOf(present, ownerUserId, override?)` = the override if set, else ownerUserId while it's in the server, else 0. The creator,
     group-rank-255, `studioOwner` (first / next-earliest player), `creatorTypeOf` and `GROUP_OWNER_RANK` are gone. `OwnerService` now keeps
     only the present id list + the override; `IsOwner` / `NetOwnerUserId` read `Config.Owner.UserId`; no `CreatorId`, `GetRankInGroupAsync`
     or `IsStudio` left (same rule in Studio and live). The `SetOwner` bridge is unchanged and still built only inside `if DebugGate.on()`;
     nil / 0 clears the stand-in back to Peter3ta (was: back to the first player). Comments in RoleService / Tune updated.
  3. Rows (`tests/OwnerGate.spec`, 6 new T-122 rows replacing the 4 old creator / group / Studio-first-player rows): Config id; Peter3ta owner with
     another account joined first, first-to-join not owner, a server of only another account → 0; live creator id / group id / friend never
     owner, Peter3ta is; owner leaves → 0 (no hand-over), rejoins → owner again, empty → 0; 0 never owns, the stand-in wins and 0 clears it;
     OwnerService source row (comments stripped): none of CreatorId / CreatorType / GetRankInGroupAsync / IsStudio / joinOrder / studioOwner,
     both calls read `Config.Owner.UserId`, the override's only writer sits inside the `SetOwner` bridge inside `if DebugGate.on()`, and
     `DebugGate.allowed(false, nil) == false` (live → no bridge). OwnerLint 4 / OwnerMenu 11 / OwnerWindow 13 unchanged and passing.
- **Mutation:** `ownerOf` falls back to `present[1]` (the first-player rule back) → 3 rows FAIL (first-to-join, creator, leave → 0); restored → 9/9.
- **Checks:** `lune run tools/check_all` → `PASS: all 5 checks (222 s)`; test_all `PASS 1880 passed = the plain count` (fast 1827 + slow 16/18/19).
- **Notes for A / the Architect:**
  - Studio **Clients and Servers** test clients (Player1 = -1, Player2 = -2) are no longer owners by joining first: a multi-client harness
    that needs an owner calls `ServerStorage.NetDebug.SetOwner(-1)` first. Play Solo on the Peter3ta account is the owner directly.
    No engine-test scenario / tool uses an owner remote (grep `tests/engine`, `tools`), so nothing else changes.
  - Live tuning (`Tune.canEdit` with `AllowLiveTuning`) still also requires `PlaceOwner.isCreator` on top of the owner bit (unchanged, outside
    part 1's list). If the place is ever published under another account / a group, Peter3ta would be the owner but couldn't live-tune.
    Leaving it as is unless the Architect wants the creator bit dropped there too.
- **Studio rows owed (lane A, MCP not used by C):** Play Solo as Peter3ta → Owner button + `[NET] Owner = 4668090481`; 2 test clients →
  `NetOwnerUserId 0`, no Owner button on either, an OwnerCommand from Player1 → `owner_only`; `SetOwner(-1)` → Player1 gets the button.

### STANDBY: SeamAudit local rename + STATUS-C archive pass 3 — DONE (Coder C)
- **Baseline:** origin/main b8d77e41; default hash 177f502c; predicted: no play change (test-local rename + coord files only). Lane C has
  nothing claimable: T-173 part 2 is done, part 1 is B's (claimed 8e8341f), no open C review, no unanswered X-###.
- **Changed:** (1) the Architect's 12:07 AM Dec 4 nit: `tests/SeamAudit.spec` "pure-scene" row's local counter `runs` shadowed the file's
  `runs(board)` function → renamed `runReach` (3 lines, same counts / messages). (2) Handbook 04 standby: 9 closed entries moved **verbatim**
  to the end of `coord/coder/archive/STATUS-C-to-2026-12-03.md`: T-171.1 (T-171 CLOSED 3:38 AM), T-158 steps 1 / 2 / 2b + 3 (T-158 CLOSED
  3:03 AM), archive pass 2, and the SeamAudit / tools-selene / determinism-lint / Rules STANDBY items (accepted 12:07 AM and 1:07 AM). Kept
  here: the seed entries, T-165 part 1 (T-165 still OPEN), R-193 (Studio row owed), T-173 part 2. STATUS-C 820 → ~550 lines; both headers updated.
- **Hash:** no src change; 177f502c.
- **Checks:** `[check_all] PASS: all 6 checks (287 s; step 4 local; cache + affected 22 of 269 specs); fingerprint 1d4ec7dc5d9a`; test_all
  216 passed + 2548 cached = 2764. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY until a lane-C item is queued (or B's next unclaimed no-Studio item).

### STANDBY: Zone mutation rows — DONE (Coder C)
- **Baseline:** origin/main 018c9e8f (my claim on 6842e6f5); default hash 177f502c; predicted: tests only, no hash change. Lane C has
  nothing claimable: STANDBY until B's T-173 part 1 (`Bot.AimTurn`, claimed 8e8341f) lands, then the aim_cue readout. Handbook 04
  standby: "add a missing mutation row". `tests/Zone.spec` had no mutation notes.
- **Sweep:** 27 hand-written mutants of `src/shared/Zone.luau` (flipped `<` / `>=` edges, dropped nil / `> 0` / active / gate checks,
  dropped writes, cap and step changes, Duration source, `tuned` flag, multiplier swaps / constants in `multipliers` and
  `multipliersAt`), each run against Zone.spec + InputWindows.spec (`--fast`; the fast specs that require Zone). The file was written
  and restored byte for byte; `git status` clean on src. **18 killed, 9 survived.** 8 hide behind real Config values that coincide:
  PointsPerTouch 1, Power == Hitbox 1.15, Tune's Zone.Duration default == Config's 20.
- **Changed (tests only):** 2 rows at the end of `tests/Zone.spec.luau` (+ a `Tune` require):
  - an injected config (step 4, cap 10, Duration 3, power 1.5 / hitbox 2 / cost 0.5): points, cap, activeUntil and both multiplier
    paths read the injected values. It kills `+ PointsPerTouch` → `+ 1`, "activate always Tune.get", `tuned = cfg == nil` → true, and
    the 3 power / hitbox swaps;
  - the default Zone, built outside a `Tune.withOverrides({ Zone.Duration = 7 })` and activated inside it, ends at 5 + 7. It kills
    "activate always `z.config.Duration`" and `tuned` → false.
  A re-run of the sweep against Zone.spec alone: all 8 now fail. The 9th survivor is **equivalent** (comment in the spec): isActive's
  `untilTime ~= nil and now < untilTime` → `now < (untilTime or 0)` differs only at now < 0, and GameClock time is never negative.
- **Hash:** tests only; 177f502c (check_all: "sim inputs unchanged").
- **Checks:** `[check_all] PASS: all 6 checks (167 s; step 4 local; cache + affected 21 of 269 specs); fingerprint cd8dd2329b17`; test_all
  219 passed + 2547 cached = 2766. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY until B's T-173 part 1 lands, then the aim_cue readout at `Bot.AimTurn` 1.

### STANDBY: Stamina mutation rows — DONE (Coder C)
- **Baseline:** origin/main 33c7950d (my claim e9b9b84b); default hash 177f502c; predicted: tests only, no hash change. Lane C has
  nothing claimable: STANDBY until B's T-173 part 1 (`Bot.AimTurn`, claimed 8e8341f) lands. Handbook 04 standby: "add a missing
  mutation row". `tests/Stamina.spec` had no mutation notes.
- **Sweep:** 61 hand-written mutants of `src/shared/Stamina.luau` (every function: flipped `<` / `<=` / `>=` edges, dropped clamps /
  floors / caps, dropped `lastSpendTime` writes, cfg ignored for Config, Tune reads replaced by Config, multiplier dropped, swapped
  rates, sticky lock / held / sprintingThere dropped, NaN / inf checks dropped), each run against Stamina.spec + DiveStamina.spec +
  SprintLock.spec + JumpForcedRelease.spec + BlockResolve.spec (every spec that requires Stamina; all `--fast`, ~0.1 s each). The file
  was written and restored byte for byte; `git status` clean on src. **45 killed, 16 survived.**
- **Changed (tests only):** 5 rows at the end of `tests/Stamina.spec.luau`:
  - an injected config (JumpCost 5, JumpChargeCost 10, Max 200): jumpCost(1) 15, affordableJumpCharge(7) 0.2, spendForJump picks and
    prices with the state's config (kills 4: jumpCost / affordable ignore cfg, spendForJump's two calls without `s.config`; the old
    rows used jumpCost(0.5) / affordable(10), where Config and their configs agree);
  - JumpChargeCost 0: exactly the base cost affords charge 1, 0.1 below affords 0 (kills 3: branch removed, `<= 0` → `< 0`, `>=` → `>`);
  - spendForJump with multiplier 0.5 spends 6 not 12; charge −0.5 returns 0 (kills 2);
  - new / spend / spendWithAllowance stamp their own time, spendForTouch with exactly enough pays in full, a −5 allowance counts as 0
    (kills 5: earlier rows always spent at the state's creation time, so the stamps were invisible);
  - `Tune.withOverrides({ Stamina.RechargePerSecond = 45 })` reaches `tunedConfig` (kills 1: Tune's default equals Config's 30).
  The re-run of the whole sweep: 60 killed. The 61st is **equivalent** (comment in the spec): `rebaseLastSpend` without its NaN check
  returns `math.max(localAt, NaN)`, and Luau's `math.max(5, NaN)` is 5 (checked in lune), the same `localAt` the check returns.
- **Hash:** tests only; 177f502c.
- **Checks:** `[check_all] PASS: all 6 checks (203 s; step 4 local; cache + affected 22 of 269 specs); fingerprint d9cefcaf619b`;
  test_all 203 passed + 2568 cached = 2771. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY until B's T-173 part 1 lands, then the aim_cue readout at `Bot.AimTurn` 1.

### STANDBY: DeadBall mutation rows — DONE (Coder C)
- **Baseline:** origin/main a04d4721 (my claim 9d1bf5c3); default hash 177f502c; predicted: tests only, no hash change. Lane C queue
  empty and B's items are claimed or wait on A's Studio rows, so handbook 04 standby: "add a missing mutation row". `tests/DeadBall.spec`
  had no mutation notes.
- **Sweep:** 58 hand-written mutants of `src/shared/DeadBall.luau` (edge formulas, spin axis / rate, roll decel / clamp / stop, gravity
  and BounceStopSpeed time-scale factors, floor-contact test, impacts / lastImpactSpeed, restitution / friction, net crossing (guard,
  fraction, top, Z span, damping, 0 nudge, vz), run-off edge per axis, stopped early return, advanceTo eps / snap / last sub-step,
  STEP), each run against DeadBall.spec + BallSize.spec + FeedbackMath.spec + HeldBallsNetThump.spec + TimeScale.spec (every spec
  that requires DeadBall; all `--fast`, ≤ 0.5 s), with a 60 s timeout (mutants that freeze time hang `advanceTo`). The file was
  written and restored byte for byte. **24 killed, 34 survived.**
- **Changed (tests only):** `tests/DeadBall.spec.luau`: the first row also pins `impacts` 1 and `lastImpactSpeed` = the speed at
  contact (after the step's gravity), and 16 `mutation:` rows. Most survivors hid because the old rows run at TimeScale 1 (s and s²
  vanish), check only signs at the net and the edge, or never stop between sub-steps. The new rows pin: edgeX / edgeZ formulas; exact
  airborne kinematics at s 0.5; a rising ball below the floor is not a contact; a slow landing rolls with vy 0; BounceStopSpeed × s
  (a 1.5 rebound bounces at s 0.5); RollDeceleration × s²; one long roll step clamps at 0 and pins Y to the floor; a net hit's exact
  x / vel (NetDamping, vz kept); the net test at the crossing point (starts under the top, crosses over it); the 0 nudge (−1 + 2 × 0.5
  lands exactly on the plane); a ball starting on the plane leaves freely; the net Z span includes its edge (31.5 is float32-exact);
  each run-off edge clamps only its own axis; a roll the edge zeroes stops that step; a stopped ball's step only moves the clock;
  advanceTo ends exactly at `now` (short last sub-step, stop snap). Rows that use a time scale set it with `Tune.withOverrides`.
  Re-run of the whole sweep: **52 killed, 6 equivalent** (in the spec comment): the roll's own stop (the later zero-vel check stops it
  in the same step), `stopped → Vector3.zero` (vel is already zero), advanceTo's 1e-9 eps, and three `<` / `<=` swaps at float ties
  no reachable state hits (pos.Y == floorY, rebound == BounceStopSpeed × s, crossing exactly at the net top).
- **Hash:** tests only; 177f502c.
- **Checks:** on origin/main 7882aa68 (B's rest re-face landed during my run; rebased, re-checked): `[check_all] PASS: all 6 checks (187 s; step 4 local; cache + affected 22 of 271 specs); fingerprint d206051bc7e1`;
  test_all 210 passed + 2585 cached = 2795; default hash 177f502c -> 177f502c. CI: `gh` not installed here. Studio: none needed.
- **Next (C):** STANDBY (lane C queue empty).

### T-190 — DONE: coder-loop watchdog (Coder C)
- **Baseline:** origin/main 15e935bb (my claim f193e4c6); default hash 177f502c; predicted: tools + tests only, no hash change.
- **Built:**
  - `tests/Watchdog.luau` (pure, injected clock): heartbeat parse, failure signature (error / login line, digits -> `#`, BOM
    stripped), `alertable` (usage / rate limits, overloaded and max-turns never alert: the loop's backoff handles them), `decide`
    per lane per tick, `remember` (restart times pruned to the hour, alert times, the killed call), the HUMAN.md line + insert.
    Rules: no heartbeat / `coord/STOP` / lane moved (`coord/hosts`, via `LaneHost.decide`) / clean exit -> nothing; alive + fresh
    -> nothing; one claude call over 60 min -> kill its job tree once; process gone or heartbeat > 20 min old outside a declared
    wait -> restart (a hung-but-alive loop is killed first, a leftover claude job too); 3 restarts in the hour -> one `cap` alert,
    no restart; the same alertable failure 5 in a row -> one alert per cause per 6 h and no restart while it holds.
  - `tools/coder_watchdog.luau` (`run` / `once [--dry]` / `sig <file>`): the IO side. Watches this clone and its siblings
    (`project-net`, `-b`, `-c`), only lanes with a heartbeat there; `tasklist` / `taskkill /T` (or `kill`), restart = a new window
    running `<clone>\tools\coder-loop.ps1 -Lane X` (`nohup coder-loop.sh` elsewhere); alert = log + toast (BurntToast, else
    `msg.exe`, else a MessageBox; `NET_WATCHDOG_NO_TOAST=1` logs instead) + the HUMAN.md line, committed and pushed **only** from a
    clean clone on main with nothing unpushed and no live claude in it (3 tries; a failed push undoes only its own commit with
    `reset --keep`). Memory survives a watchdog restart (`.cache/coder-watchdog.json`); one per clone (`.cache/coder-watchdog.lock`
    = last tick time). Log `logs/coder-watchdog.log`. Dry-run knobs: `--tick`, `--stale`, `--stuck`, `--loop-args`.
  - `tools/coder-watchdog.ps1` (`-Detach` = WMI `Win32_Process.Create`, minimized, outside the caller's job object like
    rojo-ensure; also keeps the PC awake for loops it restarts) and `tools/coder-watchdog.sh` (`--detach` = nohup).
  - `tools/coder-loop.ps1` / `.sh`: heartbeat `.cache/heartbeat-<lane>` (start / run with `claudeStart` + `jobPid` / sleep with
    `until` / exit in `finally` or the EXIT trap), touched every 30 s while claude runs or the loop waits; failure signature + run
    count on error iterations, reset by WORKED / IDLE / turn limit. The `.sh` loop now runs claude in the background so it can
    beat. `-Beat` / `-FakeClaude <s>` for dry runs. `tools/start.ps1` + `start-b.ps1` start the watchdog (`-Detach`) before the loop.
- **Rows:** `tests/Watchdog.spec.luau`, 14 tests: parse edges, signature (same cause = same sig, BOM, cap), alertable, the decision
  table (no beat / STOP / moved / clean exit / exit-but-alive / gone / stale edge at exactly 20 min / declared sleep / stuck at
  exactly 60 min, killed once, next call killable / rate cap 3 then alert, frees at exactly the hour / 5 same failures alert,
  dedupe, hold, repeat after 6 h, another cause / usage limits never alert), memory, the HUMAN.md insert, source rows (loops beat,
  launchers start it detached). Mutation: 11 hand mutants (listed in the spec header), **all 11 killed**.
- **Dry run on this PC** (an isolated copy under the git-ignored `tmp/`, so no real lane was touched; toasts suppressed):
  1. *Hung call:* fake loop (`-DryRun -FakeClaude 600`), watchdog `--tick 10 --stuck 30`: killed at the first tick past 30 s
     (`killing the stuck claude call (job PID 15560)`), the loop logged `error #1, backoff`, then ended by MaxIter -> `exit` beat ->
     `loop exited by itself`, no restart.
  2. *Closed window + cap:* a script closed every new loop window (`taskkill /T`) ~3 s after it started; the watchdog restarted it
     within one tick each time (`restart 1 / 2 / 3 this hour`), and the 4th death gave `held: restart cap` + one ALERT, no restart.
  3. *Same failure x5:* a nested throwaway git repo with a local bare origin, dead lane B beat with `failRun=5` login failure:
     ALERT, the line landed under "## Needs human action", committed and pushed to that origin.
  Found and fixed during the dry run: PS 5.1 `-Encoding UTF8` writes a BOM, which became the "signature" (now stripped + written
  without BOM; row added); the toast's `}}` (Luau has no brace escape that way) and double quotes in the nested `-Command`
  (both command strings now parse with 0 errors in the PowerShell parser).
- **Owed (the human, once):** restart the three launchers to pick it up (HUMAN.md line added). The real-window version of the dry
  run (close a lane window -> back within 2 min) happens on the first close after that; the restart path itself ran here
  through the same `Start-Process` call.
- **Hash:** tools + tests + coord only; 177f502c.
- **Checks:** `[check_all] PASS: all 6 checks (124 s; step 4 local; cache + affected 23 of 272 specs); fingerprint 91c5d38ddff9`;
  test_all 257 passed + 2559 cached = 2816 (first run). CI: `gh` not installed here. Studio: none needed.
- **Next (C):** T-179 (press window 0.5 s), then T-174 part 1.

### R-194 part 2 — FIXED (Coder C)
- **Key (2a):** `TestCache.key(id, deps, hashOf, hash, platform)`. The new `platform` (`TestCache.platform(process)` = `process.os .. "/" .. process.arch`)
  goes in after VERSION. `VERSION` is now `"testcache-3"`, so every old entry misses once. `tests/run --cache` computes it once (`CacheState.platform`) and passes it to both key calls.
- **Rows (2b, `tests/TestCache.spec`):** new row "key (R-194)": windows/x86_64 ≠ linux/x86_64, windows/aarch64 ≠ windows/x86_64, the same platform gives the same key,
  `platform()` format, VERSION is testcache-3, and a testcache-2 dep list is no entry. The old key row passes a fixed `P`. The two rows that hard-coded
  `testcache-2` are now version-agnostic. **Mutation:** drop `platform` from the key's parts → the new row FAILS (14 / 15); restored → 15 / 15.
- **Cause (2c): it isn't the platform, the cache dir or a missing dep. It's in-process row order inside SetterCall.spec.** Measured on this PC (Windows):
  - The `ok/` entry is a **genuine pass on this PC**. `.cache/test_all/slow-1-3.log` (my 00:44 check_all) shows `PASS assign (flag 1): at the set touch…`.
    Its dep list was written 00:41 to `%LOCALAPPDATA%/ProjectNET/testcache` (no `PNET_TESTCACHE`; no tool shares the dir with the VM).
  - `lune run tests/run SetterCall` and `--slow` both **fail** that row (`:497 expected 0, got 1`). The same row alone (`--select`) **passes**,
    with any set of other specs loaded first (bisected down to the empty set). Running row 1 ("assign (flag 1): the call is made at the pass…") and then
    the failing row in one process makes the failing row **fail**. This is deterministic on every repeat.
  - **Mechanism:** `capture()` memoises **one** recorded match (seed 8402) for the whole spec in the file-level `captured`. Row 1 is **not** in the
    spec's `BallTime1` pin list, so it records at the default `Ball.TimeScale` 0.85. The failing row **is** pinned, so it records at 1. The first row to call `capture()`
    sets the physics for both. With instrumentation, the floater toss's gravity was 57.8 (= 80 × 0.85²) after row 1 and 80 when the row was alone.
    The match diverges from the first serve press (`pressAt` 1.8707 vs 1.7646), and the scale-0.85 match has a set landing 0.03 studs from the net (`landX` 0.0315)
    that the scale-1 row's assertion wasn't built for.
  - **Why it's green elsewhere:** `tests/run --shard` is time-balanced per test. In test_all (the PC) and in CI (Linux), the two slow rows land in **different shard processes**, so the pinned row records
    its own scale-1 match and passes. Only a run that puts both rows in one process fails, and that is platform-independent (B saw it on Windows because B ran the spec solo).
    So the cache key was right (the same files gave the same pass). No key can see in-process order. The platform key is still worth having (libm / float differences between
    OSes are real), but it doesn't explain this one. B's first-bad 3eaae2f (T-155) fits: that's when the scale-0.85 match started producing the near-net set.
  - **Verified fix for part 1 (B's file, not committed by me):** memoise per scale, `capturedAt[Tune.get("Ball.TimeScale")]`. With it, `lune run tests/run SetterCall` passes 8 / 8 on Windows.
    → **Q-133** (part 1's ulp-boundary steps a–c don't apply).
- **Hash:** tests + coord only (no src, no Config); 177f502c unchanged.
- **Checks:** `[check_all] PASS: all 6 checks (563 s; step 4 local; cache + affected full); fingerprint 1ec4280d026e`. test_all: 2836 passed + 0 cached
  (every entry missed once, as testcache-3 should), SetterCall green in its shards. check_all also warns `default hash: 177f502c -> ?` for Config / TuneList changed since
  a418e61a: that's A's 6a0156a3 (T-192, `Anim.*` client pose items, stated hash-neutral), not this commit. Left for A / the Architect to record. CI: `gh` isn't installed here.
- **Next (C):** T-191 → T-179 → T-193 → T-174 part 1.

### T-191 — DONE (Coder C)
- **Copies:** `docs/skills/vfx-flipbook/` and `docs/skills/game-sfx/` copied verbatim to `.claude/skills/<name>/` (23 files), plus
  `.claude/skills/.gitignore` (`__pycache__/`, `*.pyc`, same as `docs/skills/.gitignore`, so running the scripts from the copy adds nothing to git).
- **Sync check:** pure `tests/SkillSync` (walk through injected fs deps, byte compare, Python caches skipped) + `tools/skill_sync` (exit 1 on any
  difference; `--fix` replaces each copy with its source, deleting files only in the copy). It is a **check_all step** (after analyze; check_all now has 7 steps)
  and a **CI step** in `checks` ("Skill copies match docs/skills"). Note: CI's `paths-ignore` skips docs-only pushes, so an Architect edit to `docs/skills`
  is caught by the next coder's check_all (or the next code push's CI); the fix is `lune run tools/skill_sync --fix` in that coder's commit.
- **Rows (`tests/SkillSync.spec`, 3):** exact copy passes and the walk skips `__pycache__/` + `*.pyc`; a same-size one-byte change, a missing file, an extra file,
  a missing copy and a missing source each fail with their line; the real repo copies match. **Mutations (6, all killed):** drop the `.pyc` test, drop the
  `__pycache__` part test (needed a non-.pyc file in the fixture's cache dir — added), compare sizes not bytes, treat a missing copy file as equal, drop the
  copy-side loop, skip the missing-copy branch.
- **Accept:** drift on the real tree: one appended line in `.claude/skills/game-sfx/SKILL.md` → `[skill_sync] FAIL … SKILL.md differs (10537 bytes in the source, 10539 in the copy)`, exit 1; restored → ok.
  A fresh headless session in this repo (`claude -p`, no tools) lists `game-sfx` and `vfx-flipbook`. (It also warned this clone's workspace isn't trusted yet, so
  `.claude/settings.json` allow rules are ignored for `claude -p` here; the coder loop's own sessions are unaffected.)
- **Hash:** tools / tests / `.claude` / CI only, no src; check_all's `default hash: a9923504 -> ?` WARN is Config / TuneList from A's 9a146432 (T-187 part 3, client-only), not this commit.
- **Checks:** `[check_all] PASS: all 7 checks (385 s; step 4 local; cache + affected full); fingerprint bb876833cd2d`; `[check_all] skill_sync ok (0.1 s): [skill_sync] ok: 2 skills, 23 files in .claude/skills match docs/skills`.
- **Next (C):** T-179 → T-193 → T-174 part 1.

### T-179 — DONE (Coder C)
- **Pick:** CURRENT ORDER (1:20 AM Dec 5) C line: T-191 (done f9c0020) → **T-179**. No OPEN blocker / major R for C, no pending X-###.
- **Config (human feel decision, default, no flag):** `Set.BufferTime` 0.1 → **0.5**, `Spike.BufferTime` 0.1 → **0.5**, `Receive.BufferTime` stays 0.5;
  each comment cites T-179 (human). Serve's 0.1 is unchanged. InputLogic's R-098 comment updated (it still said "Set / Spike 0.1 s").
  Players (ActionController's three arm sites) and bots (`BotDriver.bufferOf`, `BotBrain` 4671's Config read) use the same keys.
- **Server:** it has no buffer of its own. TouchService tests the ball path at the sent clientTime (the entry time) against the hitbox, so a longer
  client window needs no server change. The rows check that the server accepts every time the client sends.
- **Rows (`tests/PressWindow.spec`, 14):** the real receive box / set box / spike sphere on a still root, a real `Trajectory` arc, drawn frames at
  30 / 60 / 144 fps; armed path = `InputLogic.bufferStep`, press-inside path = `TouchMath.immediateFire`; server = `<kind>SweepHit` over
  `serverSweepSegment(traj, clientTime)` with `Net.HitTolerance`.
  - each kind: released **0.49 s** before entry → touches, clientTime = the entry (±2 ms), never before the release, **server accepts**;
  - released **0.51 s** before → expires, no touch;
  - released **with the ball already inside** → fires at the last drawn frame (never after the release), server accepts. This already worked
    (R-130's `immediateFire`), so nothing needed fixing;
  - defaults row (0.5 / 0.5 / 0.5, Serve 0.1); in-spec mutation row (a 0.1 buffer whiffs the 0.49 s row; passed straight in, because TuneList's live
    range for a 0.5 default is [0.125, 1.5]); source row (the three arm sites read their own key).
  - **Mutation by hand:** Config Set / Spike back to 0.1 → the defaults, Set 0.49 s and Spike 0.49 s rows fail (3 of 14), as the task asks.
- **Specs re-pinned:** `BotLimits.spec` PLAYER_KEYS Set / Spike 0.1 → 0.5. `SetInput.spec` "too early / too late" row: its entry frame was 0.5 s
  into the timeline (the too-early release fell before frame 0) and the late run stopped 30 frames after the release (shorter than the buffer), so
  T = round((0.5 + BUFFER) × fps) and the late run lasts the buffer + 2 frames. The rules are the same; only the harness was too short.
- **Hash:** the task expected it to move, but it **didn't**: `default_hash --record` → **a9923504** (new inputs c4561dfd9609, 60 × set, phase 0):
  side-out 72.7, first-ball 56.4, dig 44.3, kill 46.1, pass quality 0.832, rallies 2892, attacks 6247. All the same as B's T-173 flip record.
  Phase standard vs a9923504: identical. The likely reason: bots press at their planned contact instant (`task.pressAt`), so the ball is already
  in the box within 0.1 s and a longer window never changes a bot touch. The 14 `wrong_press:early` misses (pressed 0.34–0.6 s before the
  planned intercept) stay misses at 0.5, so the ball never entered the box at all. `tools/default_hash.txt` re-recorded (sha / key / manifest; same hash).
- **Notes:** (1) The owner's live Tuning range for Set / Spike.BufferTime is now [0.125, 1.5] (TuneList scales the range from the default), so 0.1
  can no longer be set live. (2) The Architect's T-187 part 3 watch item applies now: an early spike press holds the cock for up to 0.5 s and
  then whiffs (A's Studio call).
- **Studio:** owed (lane A): set, receive and spike each pressed about 0.3 s early → each touches.
- **Checks:** `[check_all] PASS: all 7 checks (430 s; step 4 local; cache + affected full); fingerprint a18a3d0423f3`; affected = full (276 of 276 specs, Config changed; 2704 passed + 160 cached = 2864). CI: `gh` isn't installed here.
- **Next (C):** T-193 → T-174 part 1.

### T-193 — DONE (Coder C)
- **Pick:** CURRENT ORDER (1:45 AM Dec 5) C line: **T-193** → T-174 part 1. No OPEN blocker / major R for C, no pending X-###.
- **What:** a human's receive yaw error is now drawn from a seed the client already holds, so the predicted receive equals the server's (no ~0.1 s swerve).
  - New pure `src/shared/ReceiveSeed.luau`: `errorDeg(seed, count, max) = (2u − 1) × max`, u = lowbias32(lowbias32(seed) + (count + 1) × golden) / 2³²
    (32-bit multiply done exactly in 16-bit halves, so every machine gets the same bits). `new / draw / newRally / predict / validSeed / validCount`.
  - **Server:** `PlayerStateService` keeps one `ReceiveSeed.State` per player (`Random.new()` seed). `PlayerState` payload gains `receiveSeed` +
    `receiveCount` (owner only; `samePayload` compares both, so a change is sent next tick). `TouchService.receive`: humans →
    `PlayerStateService:DrawReceiveError` (draw, then count + 1); **bots keep `rng:NextNumber()`**. TouchService's existing new-rally hook
    (`BlockResolve.creditsReset`) calls `NewRallySeeds`.
  - **Client:** ActionController keeps the payload fields; the prediction is `buildReceive(..., charge, errorDeg, power)` with
    `errorDeg = ReceiveSeed.predict(seed, count, receiveMaxErrorDegrees(charge))` (bad / missing fields → 0, the old behaviour).
- **Two calls I made (say if you want them changed):**
  1. **"Touch count" = this player's accepted receives in the rally**, sent with the seed, not the rally-wide touch count. The client doesn't track the
     rally-wide count, and it would race with trajectory broadcasts. This count only changes on the server's accept and reaches the client ≤ 0.1 s later.
     A player's next receive is always much later than that, because other touches come in between.
  2. **The seed is per player, not per team**, because PlayerState already goes only to its owner, so it reaches less than "the receiving team".
     **A new rally re-seeds only the seeds that were used.** An unused seed is kept, so a serve that hits the tape (new rally per creditsReset) can't
     re-seed just before the first receive.
- **Rows (`tests/ReceiveSeed.spec`, 9):** client and server agree, both error bits and the built path (50 rallies × 3 receives × 3 charges). The
  in-spec mutation row shows an unsynced seed / stale count fails agreement. A second receive in the rally draws a new error. Different rallies
  give different errors (500 rallies, 0 equal), and an unused seed survives the new rally. **KS over 10k draws vs the old law** (Lune has no
  `Random`, so the reference is its exact distribution, uniform on [−max, max]). D: fresh seeds 0.0105, consecutive seeds 0.0143, one seed /
  counts 0.0062, all < crit 0.0163 (α 0.01). A side check over 40 more 10k blocks gave D median ≈ 0.008, as a true uniform should. Other rows:
  the max scaling (charge 1 → 0); mul32 exact vs a slow reference; untrusted payload → 0; source (client / server / payload / re-seed wiring,
  MatchSim never reads ReceiveSeed). TouchMath.spec T-153 source row re-pinned to the client's `errorDeg` argument.
- **Mutation sweep by hand (13):** 12 killed: count not bumped, newRally keeps a used seed, newRally re-seeds an unused one, unit drops the
  count, plain `(a × b) % 2³²`, one-sided error, fraction / negative seed accepted, client error 0 (first survived, then the source row gained
  the build line), server rng for humans, count change not sent. 1 is equivalent: dropping only the NaN check, because `NaN % 1 ~= 0` already
  refuses NaN.
- **Hash:** `default_hash` → **a9923504 unchanged** (inputs d2d59e5a82b3, 60 × set; side-out 72.7, first-ball 56.4, dig 44.3, kill 46.1, pass 0.832).
  Bots and the sim never draw a seed.
- **Studio:** owed (lane A, batch): a receive below full charge shows no visible swerve after contact at lag 0 and 0.1, with the `[NET] Receive …
  error` log value equal to the client's predicted error.
- **Risk (accepted by the human, in the task):** a modified client can read its next error ahead of time; it is bounded and can't be changed.
- **Checks:** `[check_all] PASS: all 7 checks (200 s; step 4 local; cache + affected full); fingerprint f584b07824b8` (232 passed + 2651 cached = 2883).
- **Next (C):** T-174 part 1.

### T-175 — DONE: reading diet + hot-file size warning (Coder C)
- **`tools/coder-prompt.md` step 3:** TASKS is read only down to its first `---` (`grep -n -m1 "^---$"` gives the line); REVIEWS open items only; the newest ~5 ANSWERS (top of the file) plus the cited ones; the STATUS tail stays ~150 lines; **CLAIMS-A / B / C: only the last 15 lines each** (`tail -n 15`). The step names the ≤ 100 KB target and `lune run tools/read_diet X`.
- **Pure `tests/ReadDiet`:** `tasksHeader` (up to the first line that is exactly `---`, CR / trailing spaces allowed; `--- x`, `----` and ` ---` don't count), `tailLines` (like `tail -n`), `newestEntries` (before the (n+1)-th `### `), `sizeLines` (check_all's line), `diet` (step 3's bytes, file by file). KB = 1024 B.
- **check_all:** after the flag-ledger line, `[check_all] coord sizes: TASKS header … / 20, REVIEWS … / 30, STATE … / 15 KB`, plus one `WARN coord size:` line per file over its limit. These are repeated next to the result and are never a failure (pcall'd; an error prints a "tell Coder C" line).
- **`tools/read_diet [A|B|C]`:** a report with exit code 0. **Now (lane C):** TASKS header 151.5 KB, REVIEWS 54.2, ANSWERS newest 5: 5.8, STATUS tail 19.3, CLAIMS tails 6.3 / 5.1 / 5.4 → **247.5 KB, OVER the 100 KB diet**. The CLAIMS cut saves about 37 KB against reading the three files whole. The rest waits on the Architect's U2 trim: the TASKS header at 20 KB plus REVIEWS at 30 KB would bring the total to ~92 KB. **Acceptance 1 (≤ 100 KB) is therefore owed by that trim**; re-run `read_diet` to confirm it. Acceptance 2 (fewer tokens per unit) is checked in the next weekly U0 table (~Dec 12).
- **Rows (`tests/ReadDiet.spec`, 5):** header cut / tail / newest entries / sizeLines (equal to a limit passes, +1 B warns for each file, the real sizes' wording) / the diet table.
- **Mutation sweep by hand (8):** all 8 killed: `>` → `>=`, line anchor dropped, CLAIMS_TAIL 16, newest off by one, tail off by one, claims unsorted, whole TASKS counted, and `<=` → `<` on the short-text return. That last one survived at first, so I added the no-final-newline exactly-n row.
- **Hash:** tools / tests / prompt only, so it can't move the hash. check_all's default-hash WARN (Config / TuneList / Types changed since a2132c4c) comes from other lanes' presentation keys and is unchanged by this commit.
- **Checks:** `[check_all] PASS: all 7 checks (214 s; step 4 local; cache + affected full); fingerprint 28ec8c939929` (238 passed + 2678 cached = 2916). The prompt change takes effect at each loop's next iteration (the loop reads the file each time), so no restart is needed.
- **Next (C):** T-176 (`coord_lint`) → T-174 part 2 → T-177 (after the human's key).

### T-176 — DONE: `tools/coord_lint.py`, the coord ID / STATE guard (Coder C)
- **`tools/coord_lint.py` (python3 stdlib only):**
  - **STATE rule:** when `coord/architect/STATE.md` changes, its header (the text before the first `## `) must keep `Last reviewed commit`, `Next task ID` (T-), `Next review ID` (R-), `Next answer ID` (A-) and `Next run-request ID` (X-). A counter of the wrong kind counts as missing. No counter may go down against the old side, and deleting STATE blocks. An untouched STATE is not re-linted, so an old bad STATE never blocks an unrelated commit.
  - **Heading rule:** each kind is defined only by its own files, archives included: TASKS* → T, REVIEWS* → R, ANSWERS* → A, QUESTIONS* → Q, RUN_REQUESTS* → X. A file counts only headings of its own kind. STATUS / CLAIMS / RUN_RESULTS headings repeat IDs on purpose (DONE reports), so they define nothing. If a commit raises an ID's heading count, that ID must have had no heading before, may have only one now, and (T / R / A / X) must be below the new STATE's counter. A verbatim archive move keeps the count, so it passes. No size rule.
  - **Exit codes:** 0 passes. 1 blocks, and the output always has a `coord_lint: BLOCK (<where>) <reason>` line. Any crash prints `coord_lint: WARN … so it passes` and exits 0. `--strict` (CI only) makes a crash exit 2 instead. `coord/architect/LINT_BYPASS` with a reason line skips the check, prints `coord_lint: SKIP (…: LINT_BYPASS: <reason>)` and appends to `.cache/coord_lint/bypass.log`. A bypass file with no reason doesn't bypass; it prints a WARN.
  - **Modes:** `--staged` (index vs HEAD), `--worktree`, `--range OLD NEW` (each first-parent commit that touches coord, against its parent), `--claude-hook` (stdin JSON: `git commit` → worktree; `git push` → merge-base(HEAD, upstream)..HEAD).
- **Three places it runs:**
  - **`tools/githooks/pre-commit`** → `run-coord-lint.sh --staged`. **Architect: enable it once per clone with `git config core.hooksPath tools/githooks` (RUN.md step 1 is yours to edit).** The wrapper blocks only on exit 1 plus a BLOCK line. With no python (it tries `python3` then `python`, probing each so the Windows Store stub is skipped), a missing lint, a raw traceback or a timeout (`COORD_LINT_TIMEOUT`, 60 s, when `timeout` exists), it warns and passes.
  - **`.claude/settings.json` PreToolUse:** a second hook entry, `sh tools/githooks/claude-coord-lint.sh`. A `case` filter passes every non-git call at once. Only a `git commit` / `git push` command line reaches the lint, and a verdict exits 2, so Claude Code refuses the call. The existing `hook_commit_guard` entry is unchanged. On the coder PCs it runs with `python` (there is no `python3` here).
  - **`.github/workflows/coord-lint.yml`:** runs on pushes / PRs touching `coord/**` or the lint. The **`lint` job** runs `--strict --range <before> HEAD` and writes the BLOCK lines to the job summary; red there is the Architect's (IDs / STATE). The **`selftest` job** runs the rows; red there is mine.
- **Real history, `--range HEAD~400 HEAD` (400 commits, 2.5 min):** 6 blocks, **all real Architect slips, no false positive**:
  - e8a7737 A-157 not below its counter;
  - 03a04df A-158, 1ed7229 A-161, dc38790 T-158 and **bead08d R-190** already used;
  - **3a08d2e** STATE header lost every key. That is the `cp TASKS STATE` overwrite: the commit's STATE starts with `# Task queue`.
  - That is the plan's "5 self-collisions and the overwrite pattern" exactly. **c173138 (the archive shrink) passes.**
- **Rows (`python3 tools/test_coord_lint.py`, 25, all pass on Windows; Linux runs them in CI's selftest job):**
  - **(a)** a sequential R-008 reuse blocks, and a fresh R-009 passes; reusing a T-001 that lives only in the archive blocks;
  - **(b)** `sh -c 'git commit …'` is refused by the pre-commit hook and HEAD doesn't move; a clean scripted commit goes through;
  - **(c)** a verbatim TASKS → archive move with a STATE notes shrink and a counter bump passes;
  - **(d)** `cp TASKS.md STATE.md` blocks and names the missing keys;
  - **(e)** with no python (`COORD_LINT_PYTHONS=no-such-python-xyz`) the commit passes with the documented WARN, and with python the same stage blocks (control). A caught crash passes and `--strict` gives 2; a raw traceback, a timeout and a missing lint all pass with a WARN.
  - **Other rule rows:** counter down blocks, counters up pass, a dropped key blocks, a deleted STATE blocks; a new A-010 at counter A-010 blocks and passes once bumped; two new same-ID headings in one commit block; a Q dup blocks while a Q far ahead passes; STATUS headings never block; a cross-kind `### Q-009` quoted in ANSWERS passes; an old bad STATE doesn't block an untouched commit; the bypass behaves as above.
  - **Hook rows:** the Claude commit hook exits 2 on a worktree reuse and 0 for `git status` / `lune run …` / `git log --grep commit` / `echo push` and for a clean commit; the push hook refuses a pushed reuse against a bare origin.
  - **Pure tables:** `kind_of` (archives in, STATUS / CLAIMS / RUN_RESULTS / docs out), `is_git_command` (`-C` / `-c` / `&&` chains), a key that appears only in the notes counts as missing.
  - **Real-history rows (run when the commit is in the clone):** bead08d blocks, c173138 passes, 3a08d2e blocks.
- **Mutation rows: 16 mutants, all killed** by the row named next to each in `MUTANTS`, and the test asserts each anchor occurs exactly once. Two survived at first:
  - `kind != "Q"` dropped was equivalent, because `counter_for` already returns None for Q, so I removed the redundant guard.
  - "kind filter off" needed a cross-kind heading whose number collides with an existing ID (Q-009 vs A-009), so I sharpened that row.
- **Hash:** tools / .github / .claude only, so this commit can't move the hash. check_all's default-hash WARN is about other lanes' Config / TuneList / Types edits since a2132c4c, unchanged by this commit.
- **Checks:** `[check_all] PASS: all 7 checks (93 s; step 4 local; cache + affected full); fingerprint 71c539194375`. check_all doesn't run the python rows (no python in the lune toolchain); CI's selftest job does.
- **Next (C):** T-174 part 2 (idle gate) → T-177 (after the human's key).

### R-195 — FIXED: the commit guard lints changed STATUS files (Coder C)
- **The cause was not the interpolated path.** `TestImpact.scan` already turns `` `coord/coder/STATUS-{lane}.md` `` into a read of `coord/coder/` (the folder before the first hole). `lune run tools/test_impact` on 450d06f's four changed files selects **24 specs, CoordFiles.spec among them** (`reaches coord/coder/STATUS-C.md (under coord/coder/)`); a STATUS-B-only change selects ClaimCheck, CommitGuard, CoordFiles and TestCache plus the smoke set.
- **Real gap:** the STATUS entry is written **after** check_all passes, and the commit guard skips every `*.md`. So 450d06f's heading was never checked locally, and CI's full suite was the first run that saw it. The selection was right; the bad heading came after the check.
- **Fix (tools / tests only):** `CommitGuard.statusProblems(changed, readFile)` runs `CoordFiles.lintStatus` on every changed `coord/coder/STATUS-<A|B|C>.md`, taking the lane from the path; a deleted file is skipped. `decide` refuses any `git commit` while that list isn't empty, even when the fingerprint matches, the commit is coord-only, or the command is `check_all && git commit`. The reason reads `STATUS lint (tests/CoordFiles.lintStatus, R-195): <path>: <problem>`. `tools/hook_commit_guard` passes the list in. The fingerprint is unchanged on purpose: the sim host tar and the drill cache key on it, and putting STATUS in it would force a full suite on every commit, because `select` runs everything for a guarded file outside src / tests / tools.
- **End-to-end (real hook, stdin JSON):** an appended `### R-195 — FIXED (Coder C) bad` → exit 2 with the lint line; the clean file → the usual fingerprint rule; `ls` → exit 0.
- **Rows:**
  - `CommitGuard.spec` "R-195: a changed STATUS file with a lint problem denies the commit …": the bad B file gives exactly one problem (also listed via `\` and `./` spellings); `STATUS.md` / `CLAIMS-B.md` and a deleted STATUS-A are ignored; a C-clean file checked as lane B fails; decide denies for code + STATUS, coord-only and `check_all &&` commits, and allows `git status`, `{}` and nil.
  - `TestImpact.spec` "R-195: an interpolated coord/coder/STATUS-{lane}.md path (CoordFiles.spec's form) is selected": it asserts the real CoordFiles.spec still uses that form, that `scan` reports its prefix, and that a STATUS-B-only change selects a spec with the form.
- **Mutation: 7 of 7 killed.** Killed: the deny branch removed; `seen` dropped (duplicate count); lane fixed to "C"; `normPath` dropped; a loose pattern (`STATUS.md` matched); the lint run before the "not a commit" check (2 rows); the `scan.interps` loop in TestImpact removed (the TestImpact row and the existing path-literal row both fail). I rejected the review's literal-path option: it would only have hidden a part of the graph that works.
- **Audit (the "other specs" item):** I compared every test's recorded run-time reads (the shared test cache's dep lists, which cover all 282 specs) with its spec's static TestImpact closure. Leaving out the FULL_FILES (they force a full run anyway), **no read is missing from a closure** except Loader.spec's own scratch `.cache/loader-spec`, which is the test's own output and not a dependency. So no other spec has an interpolated or concatenated fs path that the graph can't see. The script was a one-off and isn't committed.
- **Hash:** tests / tools only, so a9923504 can't move.
- **Checks:** `[check_all] PASS: all 7 checks (143 s; step 4 local; cache + affected full); fingerprint 348d70cc8425` (CommitGuard is a FULL_FILE, so the full suite ran). The default-hash WARN is about other lanes' Config / TuneList / Types edits since a2132c4c and is unchanged by this commit.
- **Next (C):** T-174 part 2 (idle gate) → T-177 (after the human's key).

### STANDBY: JumpMath mutation rows — DONE (Coder C)
- **Baseline:** origin/main 90d4dd6b (my claim); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  empty (T-177 waits on the human's read-only key; R-195 / R-068 #3 done), and B's next items (R-069 …) sit in the bot files, so handbook
  04 standby: "add a missing mutation row". `tests/JumpMath.spec` had no mutation notes; JumpMath is the player's own jump (lane C).
- **Sweep:** 96 hand-written mutants of `src/shared/JumpMath.luau` (MAX_CUT / clampCut, every `g` / `w` / `c` / `dt` gate and floor,
  the hw / (1 − c) boundary, floatFraction branches and caps, launchFloatFraction catch-up, launchCorrection, floatCancel, isRunning,
  targetHeight clamps, timeToLand phases / disc / tau bounds / never-back return, riseAfter / vyAfter phases and floors, rootAt floor,
  carry / steer / carryTotal), first against JumpMath.spec, then the survivors against all 13 fast specs that require JumpMath
  (JumpMath, AimCommit, AttackProbe, BlockGlide, BotBrain, BotDriver, BotStillpoint, Flight, RunAttack, SpikeArm, SpikeFit,
  StillpointAccuracy, StillpointBlock), 60 s timeout per mutant (`steer t>nextAt` hangs). **28 killed before** (only 18 by JumpMath.spec;
  carry / steer were pinned only by bot specs).
- **Changed (tests only):** `tests/JumpMath.spec.luau` +10 `mutation:` rows: a cut past 0.99 is clamped in every function that takes c;
  negative T / g / speed / hold / fraction / charge floored; g ≤ 0 gives each function's no-gravity answer (no inf / NaN); a dt ≤ 0
  frame decided by |vy| < w; a vy at the top of a window narrower than one frame floats the whole frame; a target between hw and
  hw / (1 − c) launches at target · (1 − c); LAUNCH_VY pinned 1; timeToLand graze (exact apex at the take-off height, t 2) / never back
  (0) / negative window (= plain parabola); carry flat, from take-off, floored hold, a still root gives exact zero (not NaN; note
  `expect.near` lets NaN through, so that row compares exactly), a negative accel keeps hvel; steer starts a past segment now, ignores
  a negative accel and keeps the target flat.
- **Result:** re-run **70 killed, 26 equivalent**, each listed with its reason in the spec comment (`<` / `<=` swaps at ties both branches
  agree on, gates whose fall-through gives the same answer, floors no reachable input crosses, a w < 0 band that is already empty).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** `[check_all] PASS: all 7 checks (593 s; step 4 local; cache + affected 22 of 283 specs); fingerprint 0f46112f93bc`;
  test_all 2816 passed + 175 cached + 1 unaffected + 2 pending = 2994. The default-hash WARN (Config / TuneList / Types since a2132c4c,
  other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: Reconcile mutation rows — DONE (Coder C)
- **Baseline:** origin/main 3b840326; default hash a9923504; predicted: tests only, no hash change. Lane C's queue is still empty (T-177
  waits on the human's read-only key, HUMAN.md unchecked), and B's next items sit in the bot files, so handbook 04 standby. `tests/Reconcile.spec`
  had no mutation notes; Reconcile is the client's drawn-ball blend (prediction -> server answer, R-072 / R-164 catch-up), so lane C.
- **Sweep:** 41 hand-written mutants of `src/shared/Reconcile.luau` (tossCancelTarget, smoothstep clamp / shape, weight's duration gate,
  blend / offsetFrom / offsetAt direction and shape, splitOffset normal / degenerate gate / normalisation / return order, sideAt gate / floor /
  off-by-one / shape, splitOffsetAt wiring), first against Reconcile.spec (16 killed; it never covered tossCancelTarget or the R-164 split),
  then against the 10 fast specs that reach it (Reconcile, BlockReveal, CornerCatchup, FreezeBodies, FreezePredict, FreezeRemoteBall,
  ServeTossPredict, BlockResolve, AnimClockStall, AnimSource): **34 killed before**.
- **Changed (tests only):** `tests/Reconcile.spec.luau` +4 `mutation:` rows: splitOffset with a zero / straight-up / NaN direction keeps the
  whole offset in the plane with no NaN (kills "no NaN gate" and "no tiny gate"); a steep path with a 1e-4 horizontal part still splits (kills
  the gate widened to 1e-2); sideAt with frames 0 / −1 / −4 is zero on every frame; splitOffsetAt draws the sideways part by frames even after
  the along part is done (kills "drops side").
- **Result:** **38 of 41 killed, 3 equivalent**, listed in the spec comment: the normal flipped (n and −n project the same), `m < 1e-6` vs
  `<=` (no float32 vector hits exactly 1e-6), sideAt `frames <= 0` vs `< 0` (the formula already floors −inf to 0 for frame ≥ 1, and
  BallRenderer counts frames from 1).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** `[check_all] PASS: all 7 checks (286 s; step 4 local; cache + affected 21 of 283 specs); fingerprint c682758f4979`. The
  default-hash WARN (Config / TuneList / Types since a2132c4c, other lanes) and the TASKS-header size WARN are not from this change.
  Studio: none needed.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: Trajectory mutation rows — DONE (Coder C)
- **Baseline:** origin/main fa0fbc34 (my claim); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is still empty
  (T-177 waits on the human's read-only key), and B's next items sit in the bot files, so handbook 04 standby. `tests/Trajectory.spec` had no
  mutation notes. Trajectory is the analytic ball path every touch reads, so lane C (player's own mechanics / shared physics).
- **Sweep:** 98 hand-written mutants of `src/shared/Trajectory.luau`: hasDrag / dragReach gates, heightAt, linearCrossDt (v 0 / arg / NaN
  gates, log sign), curve offset / velocity, axisOf, new's asserts and empty-curve drop, positionAt / velocityAt with and without drag,
  apexTime, timeAtHeight (disc / dt gates, earlier root), timeAtHeightDrag (top / exact apex, bracket step / doubling / cap, bisection),
  landing, planeCrossTime (reach, beyond sign / fallback, horizon, away gate, scan step / cap / max frequency, start epsilon, b clamp,
  bisection flip / tolerance / midpoint), and the constants. Run against Trajectory.spec + TrajectoryDrag.spec: **49 killed before**.
  The survivors' run over all 86 fast specs that require Trajectory (~111 s per mutant) was stopped after 5 mutants (all 5 survived
  there too), so this report has no "killed by any spec" count.
- **Changed (tests only):** `tests/Trajectory.spec.luau` +11 `mutation:` rows: new rejects infinite gravity and a negative frequency,
  accepts frequency 0, stores `{}` as nil; timeAtHeight exactly at the apex (disc 0), at the start height while falling (dt 0, with and
  without drag), and a past-only root (nil, landing = t0 / p0, no drag); a 50000-stud drag fall (~221.6 s, the bracket keeps doubling);
  a small drag 0.005 is still drag, and drag + curves velocity matches the finite difference; no-curve plane exactly at the drag reach and a
  NaN plane are nil; the curve scan runs until the linear part is 2|amp| past the plane, both directions (negative amplitude, so the
  reach needs abs); drag that stops short of plane + reach falls back to the 10 s window; an absolute horizon and a v = 0 crossing at ~2 s;
  the start plane is not a crossing and a 0.02 s crossing is found; a narrow peak needs the step <= 0.01 s and <= 1/8 of the fastest
  curve (1 Hz and 20 Hz windows between coarser grids; the slower curve listed last); the result is the bracket midpoint (10 planes,
  <= 4e-5 s), and the last step stops at the horizon.
- **Result:** **82 of 98 killed, 16 equivalent**, each listed with its reason in the spec comment (k exactly DRAG_EPSILON; dragReach gate for
  0 < k < 1e-6 inside the bisection tolerance; heightAt's no-drag branch is dead because it's only called with drag; NaN already fails
  `g > 0` / `k >= 0`; vy = 0 apex; timeAtHeightDrag's first step / lo advance / `>=` bracket / lo instead of midpoint, all within 1e-7 s;
  planeCrossTime's away gate `<` or removed (speed only), the maxDt gate (the loop doesn't run), and the exact-zero fa / fb returns).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** `[check_all] PASS: all 7 checks (205 s; step 4 local; cache + affected 21 of 283 specs); fingerprint 93d7a91547d7`;
  test_all 299 passed + 2721 cached + 1 unaffected + 2 pending = 3023. The default-hash WARN (Config / TuneList / Types since a2132c4c,
  other lanes) and the TASKS-header size WARN are not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) → STANDBY.

### STANDBY: PracticeMath mutation rows — DONE (Coder C)
- **Baseline:** origin/main 682753eb (claim 0e0af72c); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/PracticeMath.spec` had no mutation notes. PracticeMath is the practice ball machine + practice lineup (player's own mechanics).
- **Sweep:** 72 hand-written mutants of `src/shared/PracticeMath.luau` (feelKind, isMode / isOpponents, nextOpponents, botCount, label,
  nextHumanSlot, lineup, asMode / asOpponents, clampLane, floorTarget, machineStart, spikeApexY, hasMachine, every launch branch), run
  against every spec that requires it: PracticeMath, AutoPositions, OwnerMenu, TimeScale. **50 killed before.**
- **Changed (tests only):** `tests/PracticeMath.spec.luau` +6 `mutation:` rows: every lane / target Z (Receive, Set, Spike setter + apex,
  Block spiker + target) clamps to ±crossingHalfWidth from 5 studs outside on both sides and keeps a Z 1 stud inside exactly; the
  machine Z spans -MachineZRange .. +MachineZRange (rand 0 / 0.5 / 0.75); the receive disc (rand 0.25 = angle pi/2, radius 0.5 x
  spread, so straight +Z); Block's flight time uses BlockSpeed x TimeScale (at 0.5; the old Block row runs at TimeScale 1 where the
  scaling is invisible); an unknown opponents value starts the key-4 cycle at Dummies; nextHumanSlot on a team of 2 takes slot 2 first,
  and the overflow skips a taken slot (lineup(3, 1) = 1, 2, 3).
- **Result:** **63 of 72 killed, 9 equivalent**, listed with reasons in the spec comment (the type() checks in isMode / isOpponents; the %
  wrap in nextOpponents; `friends > 1` vs `>= 1` / `> 0`; `n >= 2` vs `n >= 1`; three that differ only at n = 0, which no caller
  passes; Block's target Z, which floorTarget clamps anyway).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** the interrupted sweep had left the last mutant (clampLane returns z) in src; it was confirmed killed by the clamp row
  and src restored before commit (no src diff in d8b542fb). check_all PASS (7 checks, affected 22 of 285 specs; 128 passed + 2909
  cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: BallTimebase mutation rows — DONE (Coder C)
- **Baseline:** origin/main cc0f4578 (claim 79033fce); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/BallTimebase.spec` had no mutation notes. BallTimebase is the client's remote-touch draw delay (R-072 / A-064, networking).
- **Sweep:** 49 hand-written mutants of `src/shared/BallTimebase.luau` (cap's guards / clamp, ahead's nil root / horizon / near / NaN /
  close margin / start, behindFree's guards / floor / start / cap / direction / near / NaN / boundary / step, limit, adopt, step's floor /
  drop / want / grow / tail), run against every spec that reaches it: BallTimebase, FreezeRemoteBall, ServeTossPredict. **31 killed before.**
- **Changed (tests only):** `tests/BallTimebase.spec.luau` +3 `mutation:` rows on hand-built straight paths (near 2, step 0.25, exact in
  floating point): ahead samples the horizon itself (in reach at s = 1 exactly -> 1) and nothing past it (s = 1.25 -> math.huge), and the
  close margin is closeSpeed x s (s = 1, not one step early); behindFree treats a gap of exactly 0 as in reach, starts one step back (in
  reach now but free behind -> maxBack), samples every step (0.5, not 0.25), and a negative maxBack gives 0 with or without a root; limit /
  adopt / step never go negative, step's regrowth stops at the limit when the target is above it, a negative dt never shrinks the delay.
- **Result:** **45 of 49 killed, 4 equivalent**, listed with reasons in the spec comment (behindFree's `maxBack <= 0` as `< 0`; its end
  returning maxBack instead of ok; step's `>=` as `>` and `<` as `<=`, which return the same value at the equal point).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/BallTimebase.luau restored after the sweep (no src diff). check_all PASS (7 checks, 302 s, affected 22 of 285
  specs; fast 219 passed + 2749 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change.
  Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: ServeHold mutation rows — DONE (Coder C)
- **Baseline:** origin/main 36cc999a (claim 7394e6d0); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/ServeHold.spec` had no mutation notes. ServeHold is ServeService's one-serve-ball holder state (R-059).
- **Sweep:** 24 hand-written mutants of `src/shared/ServeHold.luau` (holders, take's guard / clear / result, give's filter / clear /
  set / live / result, clearAll's clears / live / result / order, remove's take / stamp / live owner / result, new's live, plus give
  clearing the stamps and remove clearing every stamp), run against `tests/ServeHold.spec`, the only spec that requires it. **22 killed before.**
- **Changed (tests only):** `tests/ServeHold.spec.luau` +2 `mutation:` rows: `new()` starts with no holder, no toss stamp and no live
  toss; `give` keeps every `lastToss` stamp (ServeService's toss rate limit, `TOSS_MIN_INTERVAL`, must survive a ball hand-off).
- **Result:** **24 of 24 killed**, no equivalent mutants (listed in the spec header comment).
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/ServeHold.luau restored after the sweep (no src diff). check_all PASS (7 checks, 292 s, affected 22 of
  285 specs; fast 217 passed + 2753 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: BlockReveal mutation rows — DONE (Coder C)
- **Baseline:** origin/main aa442d11 (claim 601979bc); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-177 waits on the human's read-only key; B's next items are in the bot files), so handbook 04 standby.
  `tests/BlockReveal.spec` had no mutation notes. BlockReveal is how a client draws a server-resolved block (R-062, networking).
- **Sweep:** 64 hand-written mutants of `src/shared/BlockReveal.luau` (finite / finiteVector, validCurves, spikeFromPayload's checks and
  result fields, plan's side / entry / tau0 / start point / lag / offset / start, weight, done, sample, position, isOwnBlock), run against
  every spec that requires it: BlockReveal, AnimSource, BlockResolve, Reconcile. **41 killed before.**
- **Changed (tests only):** `tests/BlockReveal.spec.luau` +4 `mutation:` rows: malformed payloads the old rows missed (a table posing as
  p0, a NaN Y / inf Z part, NaN gravity, inf drag, a curve with no / NaN amplitude, NaN or negative frequency, inf phase) give nil without
  an error; a Feint with drag 0.25 and exactly 8 curves (one at frequency 0) keeps kind, drag and curves; plan's edges (drawn ball on the
  net plane = hitter's side, a spike starting on the plane / an entry at or before the contact replays nothing, the start point past the
  net is the block path's p0 on a hand-built block that differs from the spike there); done at exactly start + duration and position at
  tau == entry on the block path.
- **Result:** **63 of 64 killed, 1 equivalent** (isOwnBlock without `toucher ~= nil`: localUserId is a number, so nil never equals it),
  listed in the spec header comment.
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/BlockReveal.luau restored after the sweep (no src diff). check_all PASS (7 checks, 209 s, affected 22 of 285 specs; fast 242 passed + 2804 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: NetNames mutation rows — DONE (Coder C)
- **Baseline:** origin/main 89681fc5 (claim 6589281d); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty (T-189 part 0 done; T-177 waits on the human's read-only key; B's next items are claimed and in the bot files), so
  handbook 04 standby. `tests/NetNames.spec` had no mutation notes. NetNames is the pure half of Net (R-067: remote names, the
  reliable / unreliable split, the unreliable payload size estimate), lane C networking.
- **Sweep:** 28 hand-written mutants of `src/shared/NetNames.luau` (the Unreliable entry and two extra entries, isUnreliable,
  className, TAG, each payloadBytes branch and size, the table header / key / value, the unknown-type fallback, a dropped and a
  doubled name, the two `table.freeze`s), run against every spec that requires it: NetNames, AutoPositions, HeatMapFeed, Roles,
  SetCallRules. **18 killed before.** Survivors: no nil branch, the whole buffer branch (dropped / no length header / no bytes), a
  string key counted as a number, the unknown fallback 64 -> 0, a name dropped from `Names` (Net.luau would keep a getter for a
  remote createRemotes never makes), and both freezes.
- **Changed (tests only):** `tests/NetNames.spec.luau` +3 `mutation:` rows: every getter in Net.luau is a declared name and their
  count equals `#Names`; payloadBytes of nil (2), a 10-byte / empty buffer (15 / 5), `{ abc = 1 }` (22), a nested string-keyed table,
  and a function (64); `Names` and `Unreliable` are frozen.
- **Result:** **27 of 28 killed, 1 equivalent** (isUnreliable as `Unreliable[name] ~= nil`: the frozen table holds only `true`),
  listed in the spec header comment.
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/NetNames.luau restored after the sweep (no src diff). check_all PASS (7 checks, 233 s, affected 22 of 285 specs; fast 231 passed + 2818 cached). The default-hash WARN (Config / TuneList since 265b6946, other lanes) is not from this change. The first run failed at stylua on the new rows; formatted, re-run green. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: Signal mutation rows — DONE (Coder C)
- **Baseline:** origin/main 96e5e2dc (claim 210594d7); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  empty (R-068 #3 and T-189 part 0 done; T-177 waits on the human's read-only key, HUMAN.md line still open; B's next items are
  claimed and in the bot files), so handbook 04 standby. `tests/Signal.spec` had no mutation notes. Signal is the shared synchronous
  event every client controller wires through (R-156 / R-159).
- **Sweep:** 27 hand-written mutants of `src/shared/Signal.luau` (the traceback helper's string test and level, remove's
  `table.remove` / guard / Connected, Connect's start state / no-op Disconnect / insert order, Once's disconnect / order / args /
  returned connection, Fire's snapshot / Connected check / args / xpcall / first-error / warn / raise / error level / wrapping,
  DisconnectAll's no-op / no clone / list-only clear, a shared handler list), run against every spec that requires it: Signal,
  UnfreezeOrder. **19 killed before.**
- **Changed (tests only):** `tests/Signal.spec.luau` +5 `mutation:` rows: Once passes its arguments and runs once when its handler
  re-fires the signal (bounded to one re-fire, so a broken Once fails instead of recursing); a Once whose handler errors is still
  disconnected; DisconnectAll clears Connected on Connect and Once connections and, from inside a Fire, skips the later handlers;
  the first string error is re-raised unprefixed (level 0) and its traceback starts at the handler (level 2); errors after the first
  are each warned (`Signal handler error: …`) and a lone error warns nothing. The warn row loads Signal.luau's source through
  `@lune/luau` with its own `warn` (the module's global can't be replaced from a spec).
- **Result:** **25 of 27 killed, 2 equivalent** (`remove` without `table.remove`, and `if index` as `if not index`: both only keep a
  dead handler in the list that Fire skips; memory only, and Lune has no full collectgarbage to see it), listed in the spec header.
- **Hash:** tests only; a9923504 unchanged.
- **Checks:** src/shared/Signal.luau restored after the sweep (no src diff). The first sweep run hung on the Disconnect-no-op mutant
  (the unbounded re-fire recursed with ever-growing tracebacks); I stopped it, put the line back by hand (git diff clean), bounded the
  row and added a 30 s per-run timeout to the sweep. An orphaned `lune run tests/run Signal` from that stopped run may have outlived
  it; I could not list processes to confirm. check_all PASS (7 checks, 208 s, affected 21 of 286 specs; 243 passed + 2818 cached). The default-hash WARN (Config, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: ControlsPath mutation rows — DONE (Coder C)
- **Baseline:** origin/main 34c5d306 (claim d3d4b6d8); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items are in the bot files. So
  this is a handbook 04 standby item. `tests/ControlsPath.spec` had no mutation notes. ControlsPath is the R-167 rule that turns the
  character's controls off under `InputController:BlockControls` (the T-107 test input lock, menus, Owner windows, spectate, replay).
- **Sweep:** 25 hand-written mutants of `src/shared/ControlsPath.luau`, run against the only spec that requires it (ControlsPath):
  pick's gates, order, warn flags, dropped branches, the WARNING text, and contextEnabled's blocked / current / ownedOff branches and
  each of their returns. **20 killed before.**
- **Changed (tests only):** `tests/ControlsPath.spec.luau` gains the eighth contextEnabled truth-table case (release while ours but
  the context is already back on (respawn) -> on, ownership cleared) and 2 `mutation:` rows: the WARNING text is pinned (it names the
  input sink and R-167; an empty string survived); and a release clears ownership even when the context is already on (kills
  `return true, current` in the owned release branch, which would leave a stale ownership that turns another script's "off" back on).
- **Result:** **22 of 25 killed, 3 equivalent**, listed in the spec header. In each one the swapped value equals the value already
  returned in that branch: `return current, ownedOff` with current false; `return current, ownedOff` with ownedOff false;
  `if ownedOff and not current` (an on context falls through to the same (true, false)).
- **Hash:** tests only; a9923504 unchanged. src/shared/ControlsPath.luau was restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 202 s, affected 22 of 286 specs; 277 passed + 2787 cached). The default-hash WARN (Config / TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: MapPace mutation rows — DONE (Coder C)
- **Baseline:** origin/main 06114931 (claim below it); default hash a9923504; predicted: tests only, no hash change. Lane C's queue is
  still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items are in the bot files. So
  this is a handbook 04 standby item. `tests/MapPace.spec` had no mutation notes. MapPace is the R-182 per-frame CPU budget for a bot's
  Stillpoint map and pick (Stillpoint is in scope); the spec and module are not bot-brain files, and BotService is untouched.
- **Sweep:** 50 hand-written mutants of `src/shared/MapPace.luau` (budget's frames-left floor epsilon / last-frame edge / no-cost /
  base / spread; new's start fields; phase's total / phaseCalls / phaseCpu / resets; resume's cost estimate / remaining / time left /
  frame count; tick's budget edge / from / unit count / cost / spent / done / return), run against every spec that requires it
  (MapPace, ClockLint). **33 killed before.**
- **Changed (tests only):** `tests/MapPace.spec.luau` +4 `mutation:` rows: frames left counts the whole frame a float division lands
  just under (0.3 / 0.1); the budget is used up at exactly its edge and `frames` counts every resume (BotService logs it); the cost is the
  slower of the phase average and the last frame, over remaining = total - done and the frames left from real now (exact binary
  clocks, so the budget is pinned to 1e-15); a phase counts only its own cells priced from its own start (a frame holding 3 map + 2 pick
  cells), its total is ticks so far + units, its count / spent start at 0, and a yield on its first tick adds nothing.
- **Result:** **46 of 50 killed, 4 equivalent**, listed in the spec header: new's `budget = base` -> 0 and `phaseCpu = -math.huge` -> 0
  (resume always runs first; os.clock never goes below 0); phase without `lastCost = 0` (read only once count > 0, and every yield that
  adds to count writes it first); resume's `count > 0` -> `>= 0` (0 / 0 is NaN and math.max(base, NaN) = base, the no-cost answer).
- **Hash:** tests only; a9923504 unchanged. src/shared/MapPace.luau restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 187 s, affected 22 of 286 specs; 277 passed + 2791 cached). The default-hash WARN (Config /
  TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: TouchReadout mutation rows — DONE (Coder C)
- **Baseline:** origin/main 64fdd81e (claim 17c67034 on top); default hash 1b08f2db since B's A-188 flip; predicted: tests only, no hash
  change. Lane C's queue is still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items
  are in the bot files. So this is a handbook 04 standby item. `tests/TouchReadout.spec` had no mutation notes.
- **Sweep:** 21 hand-written mutants of `src/shared/TouchReadout.luau` (timingText's nil test / rounding / scale; formatAccepted's
  format and field order; formatWhiff's nil test / rounding; the REJECTED / no-answer texts; lateBy's nil / future / window tests and
  the sign of `late`), run against every spec that requires it (TouchReadout only; SettingsSchema reads the Config flag, not the module).
  **13 killed before.**
- **Changed (tests only):** `tests/TouchReadout.spec.luau` +3 `mutation:` rows: both texts round to the nearest ms (0.0796 / 0.0804 ->
  80, 0.0396 / 0.0404 -> 40; kills floor and ceil in each); a ball that left on the release frame is 0 ms late, not "no ball" (`>` ->
  `>=`); the late window includes its edge and nothing past it (exact binary 0.5 kept, 0.5 + 1/1024 dropped; kills `<` and a widened
  window).
- **Result:** **20 of 21 killed, 1 equivalent**, listed in the spec header: `late = math.abs(releasedAt - lastInside)` (a lastInside
  after the release returns nil first, so the difference is never negative).
- **Hash:** tests only; 1b08f2db unchanged. src/shared/TouchReadout.luau restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 518 s, affected 22 of 286 specs; 526 passed + 2549 cached). The default-hash WARN (Config /
  TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### STANDBY: PerfMinute mutation rows — DONE (Coder C)
- **Baseline:** origin/main 713a2f6b (claim on top of 5bf73b87); default hash 1b08f2db; predicted: tests only, no hash change. Lane
  C's queue is still empty: T-177 waits on the human's read-only key (the HUMAN.md line is still open), and B's next items are in
  the bot files. So this is a handbook 04 standby item. `tests/PerfMinute.spec` had no mutation notes.
- **Sweep:** 54 hand-written mutants of `src/shared/PerfMinute.luau` (T-139 part 2's per-minute perf line: round / ms scale;
  addStep's guards / max / sample cap / n; serverStats' percentiles, rounding and reset; addFrame's guards / spike edge / worst;
  clientStep's scale, dt guards, due edge and reset; clientReport's rounding and reset; validReport's finite / whole tests, caps,
  spikes <= frames and rounding; allow's gap edge and window; forget; perfEvent's seconds and key), run against the spec that
  requires it (PerfMinute; MatchRecord / LiveReport reach it only through that spec). **37 killed before.**
- **Changed (tests only):** `tests/PerfMinute.spec.luau` +5 `mutation:` rows: every ms value rounds to 0.01 ms (server max, client
  worst, server worst; and server mem to 0.1 MB); a 0 ms step / frame counts and an inf frame is ignored; clientStep: a frame of
  exactly PerfSeconds is due, an inf dt is neither counted nor due, and NaN / negative dt never move the period; worst and mem are
  accepted up to their own caps (a swapped cap drops a legal worst); perfEvent keys players by the userId string.
- **Result:** **49 of 54 killed, 5 equivalent**, listed in the spec header: addStep / addFrame `> max` -> `>=`; clientStep
  `dt > 0` -> `>= 0`; clientStep without `dt == dt` (NaN > 0 is already false); validReport's spikes cap -> math.huge
  (spikes <= frames <= PerfMaxFrames). The 17 survivors were re-run against the new rows (12 killed, the 5 above survive).
- **Hash:** tests only; 1b08f2db unchanged. src/shared/PerfMinute.luau restored after the sweep (no src diff).
- **Checks:** check_all PASS (7 checks, 224 s, affected 22 of 286 specs; 268 passed + 2812 cached). The default-hash WARN (Config /
  TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-177 (after the human's key) -> STANDBY.

### R-196 — DONE (Coder C)
- **Baseline:** origin/main d673d869; default hash 1b08f2db; predicted: tools / .claude / CI paths only, no hash change.
- **Fix (`.claude/settings.json`):** both PreToolUse commands now find the project as
  `d="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}"`, check the script exists under `$d`, `cd "$d"` and run
  it (`lune run tools/hook_commit_guard` / `sh tools/githooks/claude-coord-lint.sh`), so the guard's relative `.cache/checks/pass`
  and `git status` read the root too. A missing script, or no project dir at all, prints `hook: WARN ... skipped` and exits 0 (fail
  open, never exit 2). On this PC (Windows, Git Bash) `$CLAUDE_PROJECT_DIR` is set only inside hooks; the commands work with it
  unset (git fallback), as `C:\NET\...` (backslashes; Git Bash `cd` takes it) and as `C:/NET/...`. Quotes cover spaces. This
  session ran its own Bash calls from `tools/githooks` after the edit without a block.
- **Rows (`tools/test_coord_lint.py` class HookCommands, python3 + git + sh, no lune):** reads the real settings.json; static check
  (both hooks present, each anchored to `${CLAUDE_PROJECT_DIR` with the git fallback); then runs each command with `sh -c` in a
  scratch repo (fake `lune` on PATH reports whether it ran at the root) in three set-ups: var unset + cwd `coord/coder`, var set +
  cwd `coord/coder`, var set + cwd outside the repo. Each: a non-commit passes and the guard runs at the root; a commit over a
  reused ID still exits 2 with BLOCK; with the scripts deleted both commands WARN + exit 0; outside any repo with no var, WARN + 0.
- **Mutations:** 5 hook mutants, all killed by behaviour (static check off): `d=.` (pre-R-196), no git fallback, env var ignored,
  no `cd "$d"`, missing script exits 2; plus the literal pre-R-196 commands fail the row. `.github/workflows/coord-lint.yml` now
  also triggers on `.claude/settings.json`, so CI's selftest job runs these rows on a settings edit.
- **Hash:** no src change; 1b08f2db unchanged. **Checks:** `python tools/test_coord_lint.py` 28 of 28 OK (115 s); check_all PASS
  (7 checks, 356 s). The default-hash WARN (Config / TuneList, other lanes) is not from this change. Studio: none needed.
- **Next (C):** T-197 (load master-prompt) -> STANDBY -> T-177 (after the human's key).

### R-197 — DONE (Coder C)
- **Baseline:** origin/main 4c83d9c5; default hash 1b08f2db; predicted: tools / tests only, no hash change.
- **Tool:** `lune run tools/sync_stamp --deep` writes a new stamp, then reads the `$path` roots from `default.project.json`
  (Shared / Server / Client), walks every file under them and builds a manifest: Rojo instance path (`X.luau`, `.server` /
  `.client` stripped, `init*.luau` = its folder) -> byte length + FNV-1a 32 hash of the text with CRs removed. Writes
  `tmp/sync_manifest.json` (git-ignored) and the Studio snippet `tmp/sync_deep_check.luau`, and prints the snippet (summary on
  stderr). The snippet (about 15 KB, 178 scripts today, the same count as A's hand check) runs in the Command Bar / MCP
  `execute_luau` (Edit). It compares each script's `Source` (CRs removed) and prints and returns `SYNC OK n/n`, or
  `SYNC FAIL k problem(s)` plus one sorted line per `stale <path> studio len/hash disk len/hash`, `missing <path>`,
  `extra <path>` (a script under a synced root that isn't on disk) or `missing root`.
- **Pure half (`tests/RojoHeal`):** `syncRoots`, `instancePath`, `normalize`, `fnv1a`, `collectFiles(fsLike, roots)`,
  `buildManifest`, `DEEP_CHECK_FN` (the checker's source), `deepSnippet`. The tool calls these and nothing else.
- **Rows (`tests/RojoHeal.spec`, 5 new):** the real project gives the 3 roots, and a nested `$path` counts. Rojo naming rows
  (init / init.server / A/init / .client / .gitkeep / .txt / .json). FNV known vectors (`""`, `a`, `foobar`) and CRLF = LF. The
  **real snippet is executed** in Lune against a fake Studio tree:
  - SYNC OK 7/7 on a synced tree, and also with CRLF Sources;
  - the Dec 5 case (stale FxMath, everything else current) gives 1 stale line;
  - a same-length edit is caught by the hash;
  - a script Rojo never made shows as missing, a leftover as extra, a leftover root script as extra, a gone root as missing root.
  The real repo's manifest (through the tool's own `collectFiles`) has one entry per `.luau` file under every root, checked
  per root, with no duplicate paths.
- **Mutations:** 14 mutants over RojoHeal; **13 killed**, among them the R-197 one (skip a root), the walk skipping
  subfolders, init keeping its name, no `.server` strip, each fnv multiplier (disk and snippet), normalize / the snippet's CR
  strip removed, length-only compare, no extra / missing-root / missing count, and the root script left out of the extra scan.
  **1 equivalent:** dropping `break` in buildManifest (the root dirs don't overlap).
- **Docs (tools, mine):** `tools/rojo_reconnect.md` step 3b and `tools/coder-prompt.md` name the deep check. Handbook 08
  already requires it (Architect).
- **Hash:** no src change; 1b08f2db unchanged. Studio: **owed (lane A)**, the first live `--deep` run at A's next session
  start (expect `SYNC OK 178/178`).
- **Checks:** check_all PASS (7 checks, 429 s, affected 23 of 286 specs; 299 passed + 2797 cached). The default-hash WARN
  (Config / TuneList, other lanes) is not from this change.
- **Next (C):** T-201 (receive timing ring) -> T-197 -> STANDBY.

### R-197 part 2 — FIXED (Coder C)
- **What:** `tools/sync_stamp --deep`'s Studio snippet (`tests/RojoHeal.luau` `DEEP_CHECK_FN`) now finds **duplicate siblings**, A's 9:19 AM case
  (two `Shared.FxMath`, Play required the stale one, the old check said SYNC OK).
  - The descendant scan runs first and records **every** script copy per path. Each sync root is looked up through its parent's
    `GetChildren()`, so two same-named roots (two `ReplicatedStorage.Shared`) are both walked and give `duplicate root <path> xN`.
  - A path seen more than once gives `duplicate <path> xN` (one problem), and **every** copy is compared with the manifest:
    `stale <path> copy i/N studio len/hash disk len/hash`. A single copy keeps the part 1 line (`stale <path> studio …`).
  - Manifest entries are now checked against the scan, not `FindFirstChild`; `missing` / `extra` / `missing root` read as before.
- **Rows (`tests/RojoHeal.spec`, new row "R-197 part 2"):** current + stale FxMath siblings in **both orders** → `SYNC FAIL 2`, a
  `duplicate … FxMath x2` line and `stale … copy 2/2` (resp. `1/2`), never `extra`; two identical current copies → exactly
  `SYNC FAIL 1 … duplicate ReplicatedStorage/Shared/FxMath x2`; a duplicate `Shared` root whose twin holds the stale FxMath →
  `duplicate root`, `duplicate … FxMath x2`, `stale … copy 2/2`. The fake tree got `GetChildren`. Part 1 rows unchanged and passing.
- **Mutations (4 of 4 killed, by the new row):** drop the per-path count line (identical copies read OK); compare only `list[1]`
  (stale-second order loses its stale line); scan only `FindFirstChild`'s root (duplicate-root row); drop the `duplicate root` line.
- **Hash:** tools / tests only, no `src` change, 1b08f2db unchanged.
- **Owed (lane A):** run `lune run tools/sync_stamp --deep` at the next Studio session start, after the human deletes the stale FxMath
  (HUMAN.md 9:19): expect `SYNC OK n/n`; before the delete it should now print `duplicate ReplicatedStorage/Shared/FxMath x2`.

### R-204 + A-193 item 2 — DONE (Coder C)
- **What (R-204):** one incoming speed, and our own receive reads it at the prediction's contact.
  - `FeedbackMath.incomingSpeed` is deleted (and its now-unused `Trajectory` require). ContactFeedback's remote / bot path calls
    `ReceiveRecoil.incomingSpeed(before, payload.t0)`.
  - **Own touch, my pick: option 1.** `BallRenderer:Predict` reads `ReceiveRecoil.incomingSpeed(drawn path before the swap,
    startAt or clientTime)` and passes it as a new 5th argument to `ContactFeedback:Predicted`. The path and the time are the same ones
    ActionController uses for the recoil pose (`old` = `GetTrajectory()`, `at` = `predictAt or clientTime` = Predict's `startAt`).
    Nothing changes the drawn path between that read and the call. So the sound tier, the camera push (`ownCamera`) and the recoil weight
    all get the same number. `Predicted` no longer reads `GameClock.now()`. Set / Spike predictions read at `clientTime` (≈ the old
    `now`).
  - The old FeedbackMath row's cases (at t0, gravity adds, before t0 → t0, stale path → MAX_PATH_AGE, drag slows, malformed, NaN time)
    are now `ReceiveRecoil.spec` row 14. Not moved: FeedbackMath's own checks for "gravity 0" / "no drag field". ReceiveRecoil takes a
    typed `Trajectory`, and `BallTrajectoryPayload` always has `gravity` and `drag`.
- **What (A-193 item 2):** `Config.FlashLimit.ReducedIntensity = 0.5` (TuneList, 0..1) + pure `FlashLimit.intensity(reduced)`: 1 when
  off, the Tune value when on. A applies it in SpikeFx / StillpointFx / the rim flash with `FlashGate.tryStart()` (T-189 part A).
- **Rows:**
  - ReceiveRecoil row 15: a late receive with the contact tau 0.05 s before now, and speed 89.1 → 90.9 across those times. The recoil
    weight, `CameraMath.pushDegrees` (= DigDeg × weight) and the `touchSound` pitch all come from the contact number. The `now` number
    gives a full recoil / push, which is the split this row pins.
  - Source rows: Predict reads before `drawn = newTrack` and passes the value on; `Predicted` reads no clock and hands `incoming` to
    Touch and ownCamera; the remote path uses the same function; no `incomingSpeed` is left in FeedbackMath or its callers.
  - FlashLimit: A-193 row (0.5, off 1, nil 1, TuneList).
- **Mutations: 8 of 8 killed:**
  - M1 `GameClock.now()` back in `Predicted`
  - M2 Predict read after the swap
  - M3 / M4 intensity off ↔ on
  - M5 no t0 clamp
  - M6 v0 instead of `velocityAt`
  - M7 `Predicted` passing nil to Touch: survived the first time; the hand-off row was added and now kills it
- **Also:** `LateReceivePredict` R-171 row 2 now looks for the new 5-argument `Predicted` call (still keyed on `clientTime`).
- **Hash:** client + Config / TuneList only. Nothing the sim reads changed, so a1ba1027 is unchanged (by reasoning).
- **check_all:** PASS. The first full run had one fail, the Loader JIT timing row (loader 16.5 ms vs the safe interpreter 29.1 ms) while ~13 lune processes were running. Loader passed alone twice and on the rerun; this change does not touch it.
- **Owed (lane A):** none new. The receive strips (T-198 part 2b) already cover the sound / pose agreement by ear and eye.
- **Next (C):** T-199.

### T-197 — DONE (Coder C)
- `tests/SkillSync.luau`: `SkillSync.SKILLS` = { vfx-flipbook, game-sfx, **master-prompt** }. `lune run tools/skill_sync --fix` copied `docs/skills/master-prompt/` (SKILL.md, references ×3, scripts/lint_prompt.py) to `.claude/skills/master-prompt/`; `[skill_sync] ok: 3 skills, 28 files`. The skill only writes briefs / expands thin text: the Architect's TASKS text wins on scope (its own SKILL.md says it never invents requirements).
- **A fresh session lists it:** this session's skill list picked up `master-prompt` right after the copy.
- **Rows (`SkillSync.spec`):** the real-repo row now pins 3 skills incl. master-prompt and its SKILL.md front matter (`name: master-prompt`); new row "a drifted master-prompt copy fails the real-repo check" (the copy's SKILL.md read with 6 extra bytes → FAIL with the exact differs line). **Mutation (seen):** master-prompt dropped from SKILLS → both rows fail.
- **Hash:** tools / tests / .claude only; a1ba1027 unchanged by this change (check_all WARNs that the tree's Config / TouchMath / TuneList changed since the recorded 6977dac7; T-203 part 1 already measured a1ba1027 on those).
- **check_all:** PASS, all 7 checks (584 s; affected 22 of 296 specs; skill_sync ok: 3 skills, 28 files).
- **T-203 part 2 (item 2) blocked on Q-145:** as written it can't help a receiver nearer than ≈ 23 studs (18-stud near + SprintSpeed closing at 0.5 s/s catch-up). Q-145 has the numbers and a proposed (a) own reach per frame + (b) close at the real approach speed. C goes on with R-199 next.

### R-199 — FIXED (Coder C)
- **(a) Serve toss timeout:** new pure `PoseMath.tossRefuseGrace(base, margin, rtt)` = `max(base, rtt + margin)` (nil / negative / NaN rtt → 0, so the 0.3 s floor). New `Anim.ServeTossRefuseMargin = 0.15` (Config + TuneList 0..1). BodyAnimator passes `tossRefuseGrace(ServeTossRefuseGrace, ServeTossRefuseMargin, ownRoundTrip())` to `tossRefusedExit`; the R-035 TossRefused message still ends a refused toss at once.
  - **Fact-check of `Player:GetNetworkPing()`:** the create.roblox.com Player page lists the method (returns `number`, Write Parallel) with **no description**: units and one-way vs round trip aren't stated. The project has no client RTT estimate of its own (no NetClock; GameClock has none). `ownRoundTrip()` reads it as seconds and treats it as **one-way** (round trip = 2 × ping; comment says so). If it's really the round trip, the lost-message fallback is only longer, which is the safe side. pcall → 0 on error.
- **(b) Own block dedupe:** `Anim.OwnBlockDedupe` 0.15 → **0.5** s (TuneList step 0.05, max 0.5 → 1).
- **Rows:** `ServeTossRefuse.spec` +2: the grace table (0.3 floor at RTT 0 / nil / negative / NaN / 0.15; 0.65 at RTT 0.5); frame rows at RTT 0.5 × 30 / 60 / 144 fps × both toss shots: an accepted toss (hold clears at RTT + 1 frame) is not cut; a lost refusal ends on the first frame past release + grace, at most grace + 1 frame (ServeToss; JumpServeToss's 0.45 s clip ends first and the row says so). Source row pins the wiring. `PoseMath.spec` R-061 row: D = 0.5, the echo 0.3 s after our press plays no second BlockPress. The existing −3..+3 frame rows run at the new D unchanged; the 0.3 s rows still pin the floor.
- **Mutations (in the rows):** fixed 0.3 grace → the RTT 0.5 accepted toss is cut at every fps (red); the old 0.15 dedupe → a double BlockPress (red); `trip + margin` → `trip` is red on the 0.65 row.
- **Hash:** client animation only (Anim.* keys are not read by the sim / server); a1ba1027 unchanged by reasoning. check_all WARNs that Config / TouchMath / TuneList changed since the recorded 6977dac7, as in T-197 (T-203 part 1 measured a1ba1027).
- **Studio:** none needed for the rows; a lag-0.3 serve look is owed (lane A, optional batch row).

### R-202 — DONE @ (this commit) (Coder C)
- **Fix:** the late receive's scan floor is now one shared pure helper, `TouchMath.lateReceiveFloor(traj, t, historyOldest?)` = max(traj.t0, t − Net.MaxRewind), plus, on the server only, `oldest history sample + HitSweepTime` (the sweep's first end never reads a clamped root; a history too short → no contact → `out_of_range`, never an extrapolated root). `TouchService.receive` passes its clamped `t` and `historyOldest(player)` (new local: `history[player][1].time`); was `now() − MaxRewind`. The client's `lateReceivePredictAt` calls the same helper at the release (same value as before). The comment at the scan says the clamps on t stay and only the floor moved. The deepest scan is MaxRewind + LateGrace + HitSweepTime = 0.35 s < HistorySeconds 1 (a row). No new Config.
- **"Late" in the rows** = after the last tolerant contact (the latest τ whose server sweep touches the box + HitTolerance), not after the exact box exit: with the sweep and tolerance, a release 0.09 s after the box exit is still a normal receive on A's trial path (R-171 row 3), so the grace (0.08 s) is measured from that last contact.
- **Rows (`LateReceivePredict.spec`, 14 pass; 5 new):**
  - 0.06 s late at one-way 0 / 0.1 / 0.2 / 0.25 s: t = the release, server τ = the client's `lateReceivePredictAt` τ exactly (the last tolerant contact, on the grid).
  - 0.09 s late: refused at 0 / 0.1 / 0.2 / 0.25 / 0.3, and the client predicts no contact.
  - **One-way 0.3 s: refused, not accepted as R-202 asked.** `t` is clamped to release + 0.05, so the scan covers only release − 0.03 … + 0.05 whatever the floor is. 0.025 s late still receives at 0.3. It is the clamp on t (kept) that limits it, not the floor → **Q-148** (proposal: keep it; moving the clamp needs its own item).
  - Mutation, in the rows: the old floor `now − MaxRewind` refuses the 0.2 and 0.25 rows (0 / 0.1 still accept).
  - `lateReceiveFloor` unit rows: t0 / t − MaxRewind / history newer → oldest + h / deep history and history older than t0 → no effect. A history that starts at the contact → refused; the mutation without the history term → accepted.
  - Wiring: the server calls `TouchMath.lateReceiveFloor(traj, t, historyOldest(player))`, the old `now()` floor is gone, and the client calls it at `releaseT`. `PlayerAssist.spec`'s T-133 wiring pin is updated to the new call.
- **check_all:** PASS, all 7 checks (827 s; full: 296 of 296 specs; 943 passed + 2279 cached, 0 failed). The first try was stopped at the 10-min background limit and re-run.
- **Hash:** `default_hash --record`: **a1ba1027, unchanged** (measured, 60 x set full run, inputs c6b165a053c5; the sim never runs TouchService's late scan, and the client floor value is identical).
- **Owed (lane A, Studio, batched):** the T-133 late-grace row at `IncomingReplicationLag` 0.1 and 0.2 (restore 0).
- **Next (C):** R-203 (Stillpoint Zone at the press).
