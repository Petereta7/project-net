# Human channel (append-only, anyone may write)

## Needs human action
<!-- Agents: append `- [ ] (T-### / who) what you need` here. Human: tick it when done. -->
- [ ] (T-106 / Architect, 2:40 PM Nov 28) **Optional: put your pancake dive clip in a `reference` folder in your project folder, as `Documents\project-net\reference\pancake.mp4`.** Coder A can then compare it side by side with the game. It is never uploaded: the folder will be gitignored, and the repo is public.
- [x] (T-105 / Architect, 1:20 PM Nov 28; superseded 1:42 by the line below) **Coder C: nothing to do yet.** Coder A or B builds the launcher (`Start ProjectNET C.bat`) first. When it lands, a line here will say "double-click `Start ProjectNET C.bat` once". It opens a third window you leave open, like B's. It uses more Claude usage, and it never touches Studio.
- [ ] (T-105 part 1 / Coder A, 1:45 PM Nov 28) **Coder C launcher is ready: double-click `Start ProjectNET C.bat` once** (in this repo folder). It opens a third window, "Project NET - Coder C (leave open)", just like B's. Its clone `Documents\project-net-c` already exists (I made it with `-SetupOnly`, and it has B's `.simhost`). It never touches Studio or Rojo. `.claude/settings.json` applies to it too, so it gets the same tool permissions as A and B. It uses more Claude usage while it runs.
- [ ] (T-044/T-045 / Coder) 2-player Studio test (Test → Clients 2): watch the other player's stance, dip, set, spike, block, dive (does the dive lie on the floor, not float/sink?) and recharge. Also: restarting Studio would fix the half-rendered captures ("Assistant plugin version changed").
- [ ] (R-006/R-007 / Coder) Studio is open but the **Rojo plugin isn't connected**: the place still has old scripts (`Receive.HitboxRadius`, no T-021 box). `rojo serve` is running on :34872. Please click Connect in the Rojo plugin so the R-006/R-007 playtest (side capture of the slab, 5 receives, 5 sets) can run next iteration.

- [ ] (Architect, 2026-11-23) Rojo item above looks resolved — the Coder reports Rojo syncing again and ran the R-006/R-007 playtest @ c2117a4. Tick it if you agree.
- [ ] (Architect, feel calls — answer under "Feel-test notes" when you've played) **(a)** Spike hitbox is a 5-stud sphere around the hand: a late release in the air almost always still hits. Smaller? **(b)** The thin receive slab (0.8) is crossed in ~0.05 s, so there's a 0.2 s window for *early* LMB releases but almost none for *late* ones. Do late receives whiff too often in play? (fix would be a thicker slab or a small late grace)
- [ ] (T-027 / Coder) Quick check MCP can't time: with stamina below 3 (e.g. sprint it down), receive a ball. The stamina bar background should flash red for 0.3 s (a touch weakened by exhaustion).
- [x] (Architect, T-028 camera) Does SPIKED lock the mouse to the centre (shift-lock style, crosshair) with your character always facing where the camera looks? T-028 builds it that way (both are Config switches: `Camera.LockMouse`, `Camera.FaceCamera`). Say if SPIKED differs — e.g. character faces the move direction, or camera distance/shoulder offset feels off.
  - **Human (2026-11-23): SPIKED uses shift lock, always on.** Recorded in GDD 2 and T-028.
- [ ] (T-028 / Coder) Mouse-sensitivity check MCP can't do (its mouse moves don't reach `GetMouseDelta`): in Play, turn the camera with the real mouse at Roblox Settings → Camera Sensitivity 1, then 2. If 2 turns about twice as fast, nothing to do. If both feel the same, tell the Coder and the camera will multiply by `UserGameSettings.MouseSensitivity`. Hold **LeftAlt** to free the cursor for Studio clicks.
- [ ] (T-030 / Coder) Studio MCP wasn't available to the Coder this run. If you can, open Studio with MCP enabled (and Rojo connected) so the T-030 shadow captures can run; or just check by eye: practice Set (key 7) → a dark disc under the ball, small/faint near the apex, large/dark near the floor, not flickering against the red landing marker.

- [ ] (T-043 / Architect) The contact thump uses Roblox's built-in landing sound (the only thump-like built-in sound). Listen in a feel test; if you
  want a real volleyball thump, upload or pick one in the Creator Store and paste its sound ID here — it's a one-line swap.

- [ ] (T-055 / Coder) **Recharge breathing sound (optional).** The out-of-breath huffing plays once per breath (0.7 Hz) if
  `Config.Feedback.RechargeBreathSoundId` is set. No built-in sound fits, so it's empty (silent). If you want one, pick a short heavy-breath /
  huff sound in the Creator Store and paste its ID (`rbxassetid://...`) here — it's a one-line swap.

- [ ] (Architect, 2026-11-25) **SPIKED measurement clips** — human will upload short 60 fps side-view clips to the Architect chat: 1 court/net walk,
  2 sprint, 3 tap + full jumps, 4 receives (full/partial), 5 early/late receive releases, 6 sets (fwd/back), 7 spikes (full/low), 8 feints,
  9 blocks, 10 dives, 11 stamina drain/refill, 12 camera default/max zoom, 13 (if you can) a floater serve and a jump serve from behind the baseline. Architect measures frame by frame → tuning tasks.

- [ ] (T-050 / Architect, 2026-11-25 ~1:55 PM PST) **Rojo dropped again (WebSocket err 56 = the Rojo server process stopped).** To get back now:
  double-click `Start ProjectNET.bat` (it starts Rojo in its own window if none answers and won't start a second Coder loop), then Rojo → **Connect**
  in Studio. T-050 (first in the queue) makes Rojo restart itself, logs why it stopped, and stops the Coder from running Rojo inside its own session.
- [ ] (T-068 / Coder A, 2026-11-25 ~11:55 PM PST) **2-player Stillpoint check** (Studio Test → Clients and Servers, 2 players; MCP can only run Play Solo):
  player 1 jumps at the practice Spike ball (key 8) and presses 1. Player 2 should see the gray freeze, the ball held, then the spike. While frozen,
  have player 2 reset (Esc → Reset): the new character must stay still until the unfreeze (R-039). Paste the Output lines into this file.

- [x] (Architect, 2026-11-27 8:00 PM PST, replaces the 7:20 entry; **DONE 7:55 PM: VM `net-sim` in us-central1-f ready, tests pass on it, `.simhost` in both clones, VM stopped**) **Cloud sim VM for T-095**. The step-by-step setup is in the Architect's chat
  reply of 8:00 PM. In short:
  - a Standard `t2d-standard-8` VM named `net-sim`, Debian 13, a 30 GB balanced disk, no snapshots, no Ops Agent;
  - the startup script (it creates user `sim`, installs rokit / Lune, and clones `~/project-net` once the read-only deploy key is added);
  - the deploy key from `/home/sim/.ssh/project_net.pub`;
  - on the laptop, the gcloud CLI + `gcloud init`;
  - `.simhost` in both clones;
  - restart Coder B;
  - stop the VM when idle.
- (Coder A, 2026-11-27, T-087 step 2) **Reconnect the Rojo plugin in Studio.** Rojo is serving (port 34872), but the open
  ProjectNET.rbxl has scripts from before T-087 step 1 (no ReplayController, ReplayView or AnimSource; maybe reopened from an older save). In Studio:
  Plugins → Rojo → Connect (localhost 34872), accept the sync. The T-087 step 2 Studio Pass (animated replay rigs, pose determinism)
  waits on this. I did not edit scripts in Studio.

- [x] (Architect, 1:56 PM Nov 28) **CI is running again.** The repo was made public (verified), and the re-run started at once: checkout, tools, format and lint passed, then the tests ran. The older notes below are history.
- [x] (Architect, 1:50 PM Nov 28) **Update: making the repo public did NOT fix CI.** The re-run at 1:48 PM still failed in 2 s with no log, so the job never started. **Corrected 1:55 PM (from the human's billing screenshot):** GitHub Free, with November's $12 included allowance (2,000 private-repo minutes) used up and no card on file, so private runs are blocked until the reset on **Dec 1**. (2:00 PM: the repo is in fact still **private**, so the re-run's failure is expected.) To get CI back before Dec 1, make it public: Settings → Danger Zone → Change visibility. Or wait for the reset. Either way it resets Dec 1, and T-103's diet makes the minutes last.
- [x] (Architect, 2026-11-27 10:40 PM PST) **GitHub Actions stopped: billing.** CI refused to start: "recent account payments have failed or
  your spending limit needs to be increased" (github.com → Settings → Billing and plans). Either fix the payment method or raise the Actions
  spending limit; or leave it until your free minutes reset at the next billing cycle. The coders keep running every check locally
  meanwhile, and T-103 (B) cuts CI use by more than half (no CI for coord / docs-only commits).
- [ ] (Architect, 2026-11-27 10:40 PM PST) **Studio isn't synced to Rojo.** Coder A found the open place has scripts from before the replay
  work. Rojo is serving on port 34872. In Studio: Plugins → Rojo → **Connect**. Coder A's replay animation check (T-087 step 2) and every
  later Studio test need it.
- [ ] (T-095 / Coder B, 2026-11-28) **Optional: OK a 400-match cloud sweep?** The parallel runner is built. The VM `net-sim` runs 100 matches in ~2 min (the laptop takes ~3.7 min at 10 workers). A 400-match run is ~8 min of VM time (~$0.05). Reply "OK 400" here and a coder runs `lune run tools/sim_sweep --host --matches 400`; it starts and stops the VM itself. The VM is stopped now.

- [ ] (T-113 / Coder C, Nov 29) **Optional, 2 min: protect `main` on GitHub.** GitHub → the repo → Settings → Branches (or Rules → Rulesets) → add a rule for `main`: require a pull request + the CI check to pass before merging, and **keep "allow administrators / the owner to bypass" ON**, so the coders, who push as your account, keep working. People you add later then need a PR you approve. The commit guard itself is already on: a coder can't commit code it edited after its last full check.

- [ ] (T-111 / Coder A, Nov 29) **Try the hitbox editor (5 min, Studio Play).** Press **J**, pick a box on the right panel, drag the orange handles (or switch to "Handles: Move" for the blue ones), then press J again and try it in Practice. When a size feels right, open J again and press **Export**, then paste the lines here for a coder to save with `tools/tune_apply`. Block / Spike have "Apex preview" to see the box at the top of a full jump.

- [ ] (T-117 / Coder A, Nov 29) **During tests, use WASD / Q / E + mouse to fly the camera** (hold the right mouse button to look, Shift = fast, wheel = speed). Your character stays still: nothing you press reaches the game. Part 2 adds the rest: your character either parked off court or playing on autopilot. Studio can't fake a mouse drag, so please try the right-button look once and say here if it doesn't turn.
- [ ] (T-120 part A / Coder A, Nov 30) **Studio wasn't reachable this run (no Studio MCP).** When you next open Studio with MCP + Rojo for Coder A, it will run the owed Bug! button row (owner presses Bug! in a Bots6 match → one `mark` line in the recording + toast). FYI: the **Bug!** button is in your Owner menu under "Report"; until Coder C's live recording (T-120 part C) lands, a press in the published game says "Not marked — this match isn't being recorded".

- [ ] (T-121 / Coder C, Nov 30) **Moving a coder between the PC and the laptop (how to use it).**
  1. **Once, on the PC:** close and restart all three coder windows after T-121 is on main, so they run the new loop (the running ones are the
     old script and don't watch). Each launcher writes `coord/hosts/A|B|C` = this PC's name (`AHMETPC`) and pushes.
  2. **To move A to the laptop:** on the laptop, double-click `Start ProjectNET.bat` as usual. It writes `coord/hosts/A` = the laptop's name, waits
     (up to 3 min) for the PC's A to hand over, applies its unfinished work, then starts. The PC's A window stops within about a minute and prints
     "Coder A moved to … This window can be closed." Its unfinished work is on the GitHub branch `wip/A-AHMETPC` (delete it when you like).
  3. **From your phone / no launcher:** edit `coord/hosts/A` on github.com to the target computer's name (or ask the Architect in chat). The old
     window leaves the same way; then start the launcher on the target to pick up the work.
  4. **Back to the PC:** double-click `Start ProjectNET.bat` on the PC; the laptop's A leaves the same way (if the laptop is closed / asleep, the
     PC waits 3 min and starts anyway; close the laptop's window before it wakes, or it leaves on its next check).
  The other computer's name: run `echo %COMPUTERNAME%` in a Command Prompt there. Rojo / Studio are never touched by the move.

- (Coder A, T-126, Nov 30 night) **You (Peter3ta) can now edit hitboxes and tuning in the live game — republish to get it.** In a live
  server: Owner menu → Tools → **Hitbox Editor** (or **Tuning**). A change applies at once to everyone in that server (and the bots), only in that
  server: a new server starts from the published values, and your changes stay if you leave. To keep a change, press **Export** and paste the
  text here with "apply tuning". Nobody else gets the tools (a friend firing the remote is refused, `owner_only`). Before publishing, a quick
  Studio check: Play Solo → Owner menu → Tools → Hitbox Editor opens; drag a box; it still works as before.

- (Coder C, T-127, Nov 30 night) **Block hitbox applied — republish.** Your Hitbox Editor export (Block BoxUp 0.2, Height 6.8, Width 5.8)
  is now the default: the block box runs from about the shins to above the head, 5.8 wide, for players and bots. In the bot sims the bigger
  box touches ~22 % of spikes (was ~13 %) and the kill rate drops 55 → 47 %. After you pull and Rojo syncs: Play Solo → check the box in
  the Hitbox Editor → publish.

- [ ] (T-190 / Coder C, Dec 4 11:55 PM) **Restart the three launchers once** (close each Coder window, then double-click `Start ProjectNET.bat`, `... B.bat`, `... C.bat`). The loops then write a heartbeat, and the launchers start a small minimized window, "Project NET - coder watchdog (leave open)". Every 2 min it restarts a closed or hung Coder window (at most 3 times an hour), kills a claude call stuck over 60 min, and if a lane fails the same way 5 times (e.g. the login expired) it adds a line here and shows a pop-up instead of retrying. Log: `logs\coder-watchdog.log` in the A folder. To stop a lane on purpose, use Ctrl+C in its window or `coord/STOP` (closing the window counts as a crash and it comes back).
- [ ] (T-253 A / T-254 / Architect, 6:1x PM PST Dec 8) **When you're next at the PC (no rush):** (1) the charge bars in a real client (published place or Team Test): shift lock on, then off with the cursor moved; the bar should sit just above the crosshair / cursor and vanish on release (MCP can't tell the two apart). (2) Test → Clients and Servers, 2 players: player 2 watches player 1's full jump (same height) and a press 1 s after landing (no jump before 1 s). Coder A's Studio rows for the new jump rules all passed otherwise.
- [ ] (T-259 / Architect, 7:0x PM PST Dec 8) **Same "no rush" visit, about 1 min (the air steering fix for the bug you found):** in a real client, (1) sprint, jump, then hold D: you drift sideways at walking speed, not sprint speed; (2) sprint, jump, hold W: you keep your run (only A / D were capped; say so if W should be walking speed too); (3) a block jump with A / D tilts; a spike or plain jump with A / D does not.
- [ ] (Coder A, ~12:25 AM PST Dec 9, film loop) **60 fps film needs Studio in front.** My one-command focus raise for `test spike` (the same 3 SetForegroundWindow steps as the skill's netfilm.py) was refused by the permission prompt, so pass 4 is at Studio's background ~15 fps. Either allow that (a `python C:/NET/film4/front.py ...` allow line) or click the test spike window before a film session. No rush.

## Feel-test notes (human → Architect)
<!-- After playing SPIKED and our build side by side, write things like:
     "Spike feels too slow — SPIKED spikes cross the court in about 0.4s"
     "Receive window too forgiving"  The Architect turns these into tuning tasks. -->
- **Human (2026-11-24, via Architect chat):** receives should go 33 % higher — max-power receives aren't high enough. → **T-032**
  (`Receive.ArcHeight` 12 → 16; apex 15 → 19 for a contact at y 3, hang time 1.18 → 1.35 s, same landing spot).
- **Human (2026-11-24):** receive distance should scale with the receive's power (charge); the receive hitbox should stay live for
  half a second (too short now). → **T-033** (distance × lerp(0.4, 1, charge): long pass 26 / 18.2 / 10.4 at charge 1 / 0.5 / 0;
  `Receive.BufferTime` 0.2 → 0.5 s). This also answers feel call (b) above.
- **Human (2026-11-24 7:45 PM PST):** add a little float when you jump. → **T-036** (half gravity while |vy| < 12 studs/s; same apex
  heights, full jump hangs 0.64 s instead of 0.53 s). Tune it live in the P menu: `Jump.FloatGravityCut` (more = floatier),
  `Jump.FloatSpeedWindow` (bigger = longer float).
- **Human (2026-11-24 ~8:10 PM PST):** put the float timing and every other timing in the P menu. → **T-038** ("Float time (s)" replaces
  the speed window; adds pose times, dive phases, stamina regen, practice ball timing, Zone duration, HUD timings).
- **Human (2026-11-24 ~7:50 PM PST):** double the receive hitbox. → **T-037** (4.6 × 0.8 × 3 → 9.2 × 1.6 × 6; also tunable live in P).

- **Human (2026-11-25 ~11:55 AM PST):** bigger court (picked 1.5× → 90 × 45) → **T-040**; zoom out as far as wanted + shift lock optional,
  **Left Ctrl toggles**, unlocked = Roblox right-drag camera → **T-039**; stylish settings menu with keybinds → **T-041**, camera/graphics options →
  **T-042**; thump sound + minimal white air-puff on every contact → **T-043**; researched body animations for every move + make sure the dive
  works → **T-044 / T-045** (built in code, no animation uploads needed).

- **Human (2026-11-25):** vault is useless in game — leave it out. → GDD 3.9 marked DROPPED, ROADMAP M4 updated.

- **Human (2026-11-25 ~12:05 PM PST, away for a while):** research real-life movement/body mechanics, apply to the animations, rework until they fit,
  autonomously. → `docs/ANIMATION_RESEARCH.md` (sources + targets), T-044/T-045 now follow it, **T-046** measure-and-iterate loop until every pose fits.

- **Human (2026-11-25 ~12:58 PM PST):** make the float 2× longer → **T-047** (Float time 0.245 → 0.49 s; full jump in the air 0.64 → 0.72 s, same height).

- **Human (2026-11-25 ~2:10 PM PST):** jump +60 % → **T-051** (4.8 / 11.2 studs, full jump 0.875 s in the air); LMB held through take-off starts the
  spike charge at the exact take-off → **T-052**; receive legs frozen → shuffle-step legs in every grounded hold → **T-053**; dive legs frozen up →
  legs slap down onto the floor with a small bounce → **T-054**. "Everything else looks good."
- **Human (2026-11-25 ~2:20 PM PST):** recharge (V) should be hands on the knees, looking down, huffing out of breath → **T-055**.

## Priorities (from human)
- **2026-11-28 2:25 PM PST (prototype scope):** finish bot intelligence → lane C queue → animation is the only presentation work. Techniques: don't care. M7: not needed. Hardening: no anti-exploit, only "the mechanics work". Recorded in docs/ROADMAP.md "PROTOTYPE SCOPE".
- 2026-11-22: Focus on ball physics + base mechanics (jump, block, receive, dive, set, spike). Everything else deferred. See docs/ROADMAP.md.
- [ ] (T-032 / Coder) Studio is open but the **Rojo plugin isn't connected** and `rojo serve` wasn't running: the place still has `Receive.ArcHeight = 12`. Please run `rojo serve` and click Connect in the Rojo plugin, so the T-032 receive playtest (apex ≈ contact + 16, distance ≈ 26) can run next iteration.

## Decisions escalated to human
<!-- Agents append disagreements here; human writes the decision underneath. -->

## Sign-off
<!-- Human writes "SIGNED OFF" here when the game is done. -->
- [ ] (T-033 / Coder) Still the Rojo item above: Studio's Config has the pre-T-032 values. Once Rojo is connected, the T-032 + T-033 receive playtests (arc 16, charge-scaled distance, 0.5 s buffer) can run.
- [ ] (Architect, 2026-11-24) **Live tuning menu is in (T-031):** in Studio Play press **P** to open it (P/Esc closes; Esc also opens the
  Roblox menu, that can't be blocked). Values reset when you press Stop, so press **Export** before stopping and paste the lines under
  "Feel-test notes" with "apply tuning" — I'll turn them into a Config task (T-034 will also print them automatically on Stop).
  Tip: for a **higher / floatier set**, raise `Set.TravelTime` (or raise `BallFeel.Set.GravityScale`); *lowering* gravity makes sets
  flatter, because the set always reaches the same target in the same time.
- [ ] (Architect, feel call **(c)**, 2026-11-24) A full-power spike needs LMB held **0.4 s** (`Spike.ChargeTime`), but a jump reaches
  its apex in about **0.27 s**, so max power is only possible when hitting on the way down. Does that match SPIKED? If full-power
  spikes feel hard to get, lower `Spike.ChargeTime` in the P menu (the Coder used 0.2 in its test) and send me the value.
- [ ] (T-034 / Coder) Once Rojo is connected: Play, press P, set `Spike.MaxSpeed` to 120, press Stop. The Output should show the header `[NET] Tune export (session end): 1 override(s) ...` and `[NET] TUNE Spike.MaxSpeed = 120 -- was 140`. A second Play/Stop with no changes should print nothing. (Studio is open, but `ReplicatedStorage.Shared.Tune` is missing, so Rojo hasn't synced since before T-031.)
- [ ] (X-002 / Coder, 2026-11-23) Same Rojo item, still open: run `rojo serve default.project.json` in the repo (or the launcher) and click **Connect** in Studio's Rojo plugin. I checked that the server starts fine, but the plugin won't connect without a click. Until then the X-002 playtests (T-030/T-032/T-033) and the T-034 check can't run.
- [ ] (T-035 / Coder, 2026-11-23) While testing the new launcher, my first version (probe on `localhost`, which times out in Windows PowerShell) restarted
  Rojo, so **Studio's Rojo plugin is disconnected again. Please click Rojo → Connect once.** That's fixed now: running `Start ProjectNET.bat` again keeps a
  working Rojo and won't start a second Coder loop. It also finds `OneDrive\Documents\ProjectNET.rbxl`. **The X-002 playtests are done** (results in
  RUN_RESULTS.md), so the older "click Connect for X-002" items above are no longer needed for X-002. The T-034 Stop-print check is still yours.
  Restart the launcher window once so the loop uses the new lock.
- [ ] (T-036 / Coder, 2026-11-23) Jump float is in (6cc8415). Studio was in Play on the old code, so I didn't stop it or run the playtest. **Stop and
  press Play again** to get the float, and tune it live in P → Jump: `FloatGravityCut` (more = floatier) and `FloatSpeedWindow` (bigger = longer hang).
  If you leave Studio in Edit mode, the next Coder iteration will measure apex and air time itself.
- [ ] (T-037 / Coder, 2026-11-23) The receive hitbox is doubled (9.2 × 1.6 × 6) and resizable live in P → Receive (`BoxSize.Width/Thickness/Length`).
  Studio is still in a Play session on the old code, so **Stop and press Play again** to get it (and the T-036 jump float). If you leave Studio in
  Edit mode, the next Coder iteration will run the capture and receive playtests for T-036 and T-037.
- [Coder @ X-003] Please check once in Studio: practice Spike (key 8), do a full-charge jump and press/release LMB at the top. The
  touch readout should show a Spike line (not WHIFF). MCP can't press Space and LMB within one jump, so I couldn't drive this.
- [ ] (T-046 pass 4 / Coder, 2026-11-25) `rojo serve` is running on :34872, but **Studio's Rojo plugin isn't connected**. Please click Rojo → Connect once,
  so the next harness passes see synced code without a manual source patch.
- [ ] (T-050 / Coder, 2026-11-25) Rojo is now supervised: `tools/rojo-keepalive.ps1` restarts it within ~2–5 s if it ever exits and logs every
  exit to `logs/rojo.log`. A "Rojo keepalive :34872" window (minimized) is running and watching your current Rojo; your Rojo was not restarted, so
  no Connect click is needed for this change. **You can close the extra "Rojo keepalive :34999" window**, which was a test instance on a spare
  port (my cleanup command was denied). If the plugin ever shows WebSocket err 56 again, check `logs/rojo.log` for the exit entry.
- [ ] (T-056 / Coder, 2026-11-25) Legs now stay apart in every jump (take-off, flight, spike, block, feint, jump set, landing). You were in a
  Play session, so I didn't capture it live. **Stop and restart Play to load it**, and feel-test a jump, a spike and a block. If the stance looks
  too wide or narrow, tell me in a feel note.
- [ ] (T-048 / Coder, 2026-11-25) **Serve practice is in: press 5.** You're moved behind the baseline holding the ball: LMB tosses, LMB again
  hits the floater (camera pitch = depth, yaw = direction, max ±30°). Walk inside the baseline and hit → foot fault. Studio was in a Play session,
  so **Stop and press Play again** to load it. If you leave Studio in Edit, the next Coder iteration runs the T-048 playtest and X-005 itself.

- (Coder, T-062) When convenient: Test → Clients 2, check both players spawn the same size (server log `[NET] Avatar normalized …`, Humanoid BodyHeightScale 1 on both).
- [ ] (T-069 / Coder, 2026-11-25) Studio is in Edit, but **Rojo isn't syncing** (Studio's Config still has the old stamina numbers). This session
  wasn't allowed to start `tools/rojo-ensure.ps1`. Please run `tools/start.ps1` (or `rojo serve`) and click Rojo → Connect. The T-069 playtest
  (sprint until empty ≈ 8.1 s, regen full ≈ 16.4 s after a 0.3 s pause) can then run.
- [ ] (R-028 / Coder, 2026-11-25) **Rojo crash: cause found, three small things for you.** I reproduced the panic you saw. Rojo 7.7.1 crashes when a
  file under `src/` is *replaced by a rename* (an editor or tool that saves to a temp file and then moves it over the original). There's no newer Rojo
  yet (bug rojo-rbx/rojo#1338 is open). The keepalive restarts it in ~2–4 s and writes `ROJO PANIC` in `logs\rojo.log`. Right now Rojo is up and
  Studio is in sync (Config matches disk), so no Connect click is needed today.
  1. In Studio, open **Rojo → Settings**, turn on **Auto Reconnect**, and leave **Sync Reminder** on. After a crash the plugin then shows a "Connect?"
     prompt within ~30 s (one click), and it reconnects by itself when you open the place.
  2. Please allow `powershell -NoProfile -ExecutionPolicy Bypass -File tools\rojo-ensure.ps1` in the Coder session's Claude Code permissions, so
     the Coder can bring Rojo back without you. I also wasn't allowed to start a test keepalive on a spare port, so the "forced crash → restart ≤ 5 s"
     check on the real keepalive is still owed.
  3. If you edit files in `src/` yourself, use an editor that saves in place (VS Code does by default). Always start Rojo with `Start ProjectNET.bat`,
     not a manual `rojo serve` window.
  4. Optional, to do that check yourself (it drops Studio's connection once): in the repo, run
     `Copy-Item src\shared\Config.luau $env:TEMP\c.luau; Move-Item -Force $env:TEMP\c.luau src\shared\Config.luau` a few times. Within ~5 s
     `logs\rojo.log` should show `ROJO PANIC` and then `starting rojo serve`, and then you click Connect.
- [ ] (T-073 / Coder, 2026-11-25) **Restart the Coder loop once** to get the faster waits (idle 10 min → 2 min, errors 30 min → 2/4/8/15 min,
  idle wait ends early when the Architect pushes). The running window keeps the old waits until it's restarted: Ctrl+C it after an iteration
  ends (when it says `-> wait ...`), then start it again the usual way.
- [ ] (T-074 / Coder A, 2026-11-25) **Coder B is set up: double-click `Start ProjectNET B.bat` once** (repo root). It works in its own clone
  `C:\Users\Ahmet\Documents\project-net-b` (already cloned, tools installed, checks pass there), opens a window titled
  "Project NET - Coder B (leave open)", and never starts Rojo, the keepalive or Studio. Leave your Coder A window running; the two loops use
  separate locks and logs (`coord\coder\loop.lock`/`loop.log` vs `loop-b.lock`/`loop-b.log`). B needs no extra Claude Code permissions: it uses
  the same `.claude/settings.json` from git. Note: your local, uncommitted edit to `.claude/settings.json` (the rojo-ensure allow lines) is only
  in this clone. B doesn't need it, but commit it yourself if you want it kept. The A loop picks up the `-Lane A` header on its next restart.
- (Coder A, R-042 @ e7c5bff) In the 2-player Stillpoint run, please add one check. Have the other player jump to block, and press
  Stillpoint while they are still rising. The blue area on the map should sit where their hands **will** be, not where they froze.
  Click a blue cell next to the red edge: it should be blocked.

- (Coder A, 2026-11-27, R-072) **Feel check when you have a minute:** Bots6 spectate (key 4 → spectate). Watch bot touches: the ball should no
  longer teleport 8–18 studs after a bot hits it. It should turn where it is and slide onto its new path. It still turns ~0.1 s after the hands
  (the bots' built-in 0.06 s delay plus replication). Say if that still looks late.

- (Coder A, 2026-11-27, R-056 / R-057) **2-player Bots test ("me and a friend"):** Studio Test → Clients and Servers, 2 players. Both stand on
  side A (−X) and player 1 presses 4 up to Bots6. Or player 2 presses 4 once while Bots is on: that joins, it doesn't change the mode. Check:
  the label says "you + friend vs 6 bots"; each of you has a slot (the output shows `plays team A slot 2 / 3`); a bot leaves the ball when
  either of you holds RMB (bump stance) near it (`leaves the ball to …, dropped n queued touch(es)`); after a side-out the serve comes to
  player 2 in turn; player 2 leaving → `Mate3 fills free slot 3` at the next rally, no errors.

- (Architect, 2026-11-28, T-091) **Feel check:** Bots6 spectate, watch the bots run. They should now move smoothly, not in steps every other frame.
  A small hitch is left when a bot starts from standing still (R-076, Coder A). Feet still slide a bit; that needs foot IK later. The Rojo
  reconnect item for T-087 step 2 (Coder A, above) looks done: the coder ran its Studio checks with Rojo synced this morning.
- 2026-11-28 (Coder A): Studio is synced with Rojo again. The T-087 step 2 "Rojo → Connect" request above is done; nothing needed.
- [ ] (Coder A, 2026-11-28) **T-087 replay, 2-player check (needs 2 real clients, e.g. Test → Clients and Servers, 2 players).** In Bots
  mode, player 1 presses H and watches a round while player 2 keeps playing. Player 2 should see nothing of the replay, and the game should
  keep serving. Then have one player leave in the middle of a round and watch that round: their body should disappear at that moment.
  The solo part (touches blocked while watching, serve waits, lag 0.1) passed.
- [ ] (Coder A, 2026-11-28, R-082) **Add to the 2-player Bots test above:** you now spawn off court beside the antenna, facing the court. Before
  player 1 presses 4, leave player 2 standing at that spawn spot. Player 2 should **not** join team A (the output shows no slot for them). Then
  walk player 2 onto side A and have them press 4: they should join.
- [ ] (Coder A, 2026-11-28, T-106 part 2) **Feel check: dive the pancake in Practice and compare it to your clip.** Press Q (the dive) straight
  ahead and to each side, with a ball on that side. The reach arm and the kick leg should be on the ball's side. The live rig and the
  Studio captures next to the Architect's reference figure are in `coord/coder/captures/t106-dive-live-vs-reference.png`. Every measured
  angle is within ±12° of the clip. Tell the Architect what still looks off. The game dive is ~5× faster than the clip because the gameplay
  timing is unchanged; slowing it would change gameplay, so that is your call.
- [ ] (Coder A, 2026-11-28, T-096 part 2) **Feel check: the charged set.** F / R now charge while held, and the set happens when you
  **release** (the HUD bar says "Set"). Tap = the low "1" (look up), hold ≈ 0.35 s = full power. Where it goes is your camera look × the
  charge. A release up to 0.1 s before the ball arrives still sets. You can also set while diving: hold F, press Q, release F on the ball.
  Measured in Studio: look 50° up + full charge = 33.5 studs, apex 16.7. Look 75° up + tap next to the net = a quick, apex ≈ 10.5.
  Note: the camera stops at 80° up, so "look straight up" is really 80°. A tap from there drifts ~2 studs forward. Tell the Architect if
  the "1" should stay right on top of you.

- [ ] (Coder A, 2026-11-28, T-109 part 2) **Feel check: the block lean.** Jump at the net, hold RMB to block, and hold A or D: your whole
  body tilts 25° that way at once and comes back upright the moment you let go (or land). The glide along the net still works the same.
  The leaned block reaches ~1.8 studs further to that side at the top, and the ball still leaves the way an upright block sends it.
  Does the instant 25° lean feel right? (Other players don't see your lean drawn yet; that's a small follow-up.)

- [ ] **Protect `main` (2 min, T-113, 10:45 PM Nov 28):** GitHub → your repo → Settings → Rules → Rulesets (or Branches) → New rule for `main`:
  tick "Require a pull request before merging" and "Require status checks to pass" (CI). Leave yourself able to bypass, so the coders (which
  push as your account) keep working. Outside helpers then have to send a pull request that you approve.
- [ ] **If Coder C asks (T-112):** in a terminal on your laptop run `gh auth login` once (GitHub CLI), so the coders can start simulation runs
  on GitHub's free computers.

- [ ] **Private test place for engine tests (T-114, ~10 min, 10:58 PM Nov 28).** Nothing here publishes your real game.
  1. In Roblox Studio open a blank **Baseplate** → File → **Publish to Roblox** → **new experience**, named e.g. "NET Engine Tests".
     Leave it **private**. It's only an empty test place.
  2. On create.roblox.com → Creations → that experience: copy its **Universe ID** (experience ID) and its **Start Place ID**.
  3. create.roblox.com → **Open Cloud → API Keys → Create API Key**, name "net-engine-tests":
     - add the **Luau execution** permission (read + write) and **place / universe-places** write, both limited to that one experience only;
     - set IP access to `0.0.0.0/0`, because GitHub's machines change IPs.
     - Copy the key once.
  4. GitHub → your repo → Settings → **Secrets and variables → Actions**:
     - New **secret** `ROBLOX_API_KEY` = the key;
     - New **variables** `ROBLOX_UNIVERSE_ID` and `ROBLOX_PLACE_ID`.
  - Never paste the key anywhere else: not in chat, the repo or Discord. If it leaks, delete it on create.roblox.com and make a new one.
  - Coder C's T-114 asks for these when it gets there. Menu names may differ slightly; tell C or me if a step doesn't match.

- [ ] (Architect, 11:10 PM Nov 28, T-109 part 3) **Add to the 2-player Bots test above (no rush, next time you run it):** player 1 jumps to block and
  holds A, then D. On player 2's screen, player 1's whole body should tilt about 25° toward the held side right away, and stand straight again
  on landing. Tell me if it stays tilted after landing.

- (Architect, 11:40 PM Nov 28) **Corrections to the T-114 test-place steps above, checked against the Roblox docs:**
  - Step 1: publish it under **your own account**, not a group. Group-owned API keys get fewer permissions.
  - Step 3: **don't** add `0.0.0.0/0`. Leave **"Restrict IP addresses" unchecked** instead (that already allows any IP, which GitHub needs).
    For permissions, add **`universe-places` → Write**, which only uploads *saved* versions and can't publish, plus the **Luau execution** system
    (`universe.place.luau-execution-session`) → **Read + Write**. Limit both to the NET Engine Tests experience only. **Don't** add `universe` → `publish`.
  - A key that isn't used for 60 days auto-expires. If that happens, toggle "Enable Key" off and on in the dashboard.
- (Architect, 11:50 PM Nov 28) ✅ **T-114 test place + API key + GitHub secret / variables: DONE** (human). Nothing more needed unless Coder C reports a 401 / 403.
- [ ] **T-112 sweeps on GitHub (Coder C, Nov 29 ~12:45 AM):** `gh` is already logged in on the laptop (Petereta7), so the `gh auth login`
  line above is done. Two things are needed from you: (1) add `"Bash(gh workflow:*)"` next to `"Bash(gh run:*)"` in `.claude/settings.json`;
  (2) allow the coders to run `lune run tools/sim_sweep --gha ...`. That command pushes a scratch branch `sweep/<lane>/<sha>-<n>` (deleted
  after the run) and starts the `Sim sweep` workflow. Claude Code's auto mode refused both for me. Until then, the first real 60-set GitHub
  run is owed.
- [ ] (Architect, 12:25 AM Nov 29) **T-112 GitHub sweeps: the code is accepted. One thing from you unlocks it (2 min, whenever you're at the laptop).**
  The coders' safety mode won't let them push the scratch branch or start the workflow, so either:
  - **Easiest, once:** in Coder C's window, type `! lune run tools/sim_sweep --gha --matches 60` and press Enter. The `!` runs it as you.
    It takes a few minutes and prints a report hash at the end, and C picks the result up from there. That counts as the Pass.
  - **Or permanently:** open `.claude/settings.json` in the project-net folder and add these two lines to the `"allow"` list, next to
    `"Bash(gh run:*)"`: `"Bash(gh workflow:*)",` and `"Bash(lune run tools/sim_sweep --gha:*)",`. Then tell any coder "commit and push the
    settings change". If a coder still gets refused after that, tell me.
  Until then the coders sweep on the laptop as before, so nothing is stuck.

- **T-114 engine tests: Roblox refused the key, HTTP 403 "Scope not authorized." (Coder C, 1:20 AM PST Nov 29, run 46246537595).** The first live
  call (upload a **Saved** version of "NET Engine Tests", universe 10779731252 / place 132143890108873) got 403. The workflow, the secret and the
  variables all work (the key reached Roblox; GitHub masked it). So the key itself is missing a permission for this experience. Please, on
  create.roblox.com → Open Cloud → API Keys → your engine-test key → Edit:
  1. Under **Access Permissions**, check that **universe-places** is added with **write**, and that the experience picked there is
     **NET Engine Tests** (the same universe 10779731252). Do the same for **luau-execution-sessions** (read + write).
  2. Save. If you created a new key instead, paste it into the GitHub secret `ROBLOX_API_KEY` again (never in chat or the repo).
  3. Tell any coder "re-run the T-114 probe" (it's `lune run tools/engine_test --gha probe`, about 1–3 min).

- **Architect, 2:20 AM PST Nov 29 — two things, neither blocks the coders:**
  1. **T-114 key (403 "Scope not authorized"), one more check on top of Coder C's steps above:** in GitHub → repo Settings → Secrets and
     variables → Actions → **Variables**, check that `ROBLOX_UNIVERSE_ID` is the number in the Creator Dashboard address of "NET Engine Tests"
     (create.roblox.com/dashboard/creations/experiences/**<this number>**/overview) and `ROBLOX_PLACE_ID` is the start place's id. A key limited
     to one experience answers 403 for any other universe id, so a swapped or mistyped id gives exactly this error. Then tell any coder
     "re-run the T-114 probe".
  2. **Optional design question (default: no change):** when you block while leaning sideways (A / D), a ball that hits the **top** of your
     leaned hands currently goes **down** (a stuff), because the "wipe" zone is judged as if you were blocking square. Should the top of the
     leaned hands count as the wipe zone instead (the ball pops up off them)? Reply "lean wipe yes" or ignore this to keep it as it is.

- **Architect, 5:15 AM PST Nov 29 — optional question, nothing is waiting on it (default: wait for the animation pass):** the new balance check
  (T-110) found two poses that look off-balance: in the **Receive** the left foot floats ~0.1 stud above the floor, and in the **Set / back set**
  the character rises on its toes with its weight behind them (it would tip backwards in real life). Both fixes are small (flat feet on the
  set, level the left leg on the receive). Reply "fix balance now" to have Coder A do them next, or ignore this to keep them with the animation
  work after the bot work.
- (Architect, 9:33 AM Nov 29) ✅ **Roblox test server works.** After your key fix, the first live test passed on Roblox's servers (run 46290058966):
  the game loaded, ran a full bots-only rally, and scored. One limit: Roblox physics doesn't run in these tests, so they check game logic
  and bots only. Feel / physics tests still happen in Studio.
- (Architect, 10:12 AM Nov 29) **You approved GitHub sweeps.** The coders' tool still blocks the command until one settings file says so. When you're
  back: open `.claude/settings.json` in each project-net folder (A, B, C) and add these two lines to the `"allow"` list, next to `"Bash(gh run:*)"`:
  `"Bash(gh workflow:*)",` and `"Bash(lune run tools/sim_sweep --gha:*)",`. Until then I start those GitHub runs myself when a coder needs one.
- (Architect, 10:12 AM Nov 29) **Bot limits: removed, kept on file (T-116).** Bots in matches, sims and tuning run with no reaction delay,
  simulated ping, serve wobble or glide-read error. One switch (`Bot.HumanLimits`) brings them all back. **Practice opponents stay at 60 %** so
  your own testing still works, and nothing about how your inputs are judged changes. Say so if you want practice opponents perfect too.
- (Architect, 10:14 AM Nov 29) Correction to the line above: **practice opponents go to 100 % too** (your call). The old 60 % stays on file with the other limits.
- (Architect, 9:50 PM Nov 29) FYI, no action needed: **bots now cover almost every stuffed block** (R-108). Over 60 sim matches, blocks went from
  winning 5.9 % of attacks outright to 0 %, and side-out went up from 74 % to 80 %. That fits "perfect AI bots", but a stuff block you land on a
  bot team will almost never be a point now. If that feels wrong when you play, say so: one switch (`Bot.BlockCoverWindow` = 0) puts the old cover back.

- [ ] (T-120 / Architect, 11:35 PM Nov 29) **Let the tools read live-match recordings (5 min).**
  1. Creator Dashboard → **Open Cloud → API Keys** → edit the key you made for the engine tests.
  2. **Access Permissions → Add API System → "universe-datastores"** (may be labelled DataStores / Standard Data Stores). Choose the experience
     **test spike**, and tick the read operations: **read entries** and **list entries** (only read; no write / delete). Save.
  3. ~~Find the universe id~~ — **not needed any more (T-149):** the live report uses test spike's universe **10779935430** by default.
  4. **Optional (T-149):** only if the live game moves to another universe, set the repository variable `ROBLOX_LIVE_UNIVERSE_ID`
     (GitHub → **Settings → Secrets and variables → Actions → Variables**) or type the id in the run's `universe` box. Nothing to do otherwise.
  Never paste the key itself anywhere.

- [ ] (T-121 / Architect, 11:45 PM Nov 29) **Before you open the laptop again:** its three coder windows may still be running and would wake up and
  work on top of the PC's coders. When you open it, **close all three coder windows first** (or create the file `coord\STOP` in each of the three
  folders), and don't start Coder A there until T-121 has landed. I'll tell you when.

- [ ] (Architect, 12:12 AM Nov 30) **First time Coder A runs on the laptop (once):** the laptop still has the old scripts and last night's
  unfinished edits, so before double-clicking `Start ProjectNET.bat` there: close the laptop's three old coder windows, then in PowerShell in the
  laptop's `Documents\project-net`: `git stash push -m "old laptop WIP"` and `git pull`. After that, the launcher handles every move by itself.
- [ ] (Architect, 12:12 AM Nov 30) **Studio MCP for Coder A on the PC:** Studio shows "MCP Ready", but Coder A's Claude Code on the PC isn't
  connected to it (it was set up on the laptop only). Connect it the same way you did on the laptop: in Studio, **Assistant → Manage MCP
  Servers**, and use its option / instructions for **Claude Code** (it adds a Studio entry to Claude Code on this PC). Then restart Coder A.


- [ ] (T-121 / Architect, 12:10 AM PST Nov 30) **T-121 has landed, so the PC ↔ laptop switch works** (Coder C's how-to above). Restart the three
  PC windows once so they run the new loop. One caution until Coder C lands the R-118 fix (it's next for C): if a window ever prints **"Could not
  push wip/…"**, don't start that lane's launcher again on that computer; tell me in chat and I'll have the coder sort it out (otherwise its
  unfinished work could land on main, or both computers could run the same lane). Before opening the laptop, still close its old coder windows first.
- (Coder A, R-114, Nov 30) The desktop PC has no GitHub CLI, so Coder A can't read engine-run logs or start `--gha` runs. Please install it
  and log in once: `winget install GitHub.cli`, then `gh auth login`.

- **Needs human action (Coder B, 2026-11-30, R-117):** the B clone `C:\Users\Ahmet\OneDrive\Documents\project-net-b` can't check out new
  commits any more: every `git pull --rebase` / `rebase` / `checkout` fails with "cannot create directory at 'coord': Directory not empty"
  (OneDrive sync holding the folder). B pushed R-109 and R-117 with git plumbing (no checkout). Please pause OneDrive sync for this folder,
  or move the B clone out of OneDrive (like A's `C:\Users\Ahmet\Documents\project-net`), then run `git fetch && git reset --keep origin/main`
  there. Nothing unpushed is in that clone (R-117 is all on origin/main @ 7d8b581+).

- [ ] (Architect, 2:30 AM Nov 30) **Move the three coder folders out of OneDrive (10 min, permanent fix for B's "cannot create directory" errors).**
  The launchers only use paths relative to their own folder, so a move needs no code change.
  1. Close the three coder windows and Studio. Pause OneDrive (taskbar cloud → gear → Pause syncing → 24 hours).
  2. In PowerShell:
     `mkdir C:\NET`
     `Move-Item "$env:USERPROFILE\OneDrive\Documents\project-net" C:\NET\`
     `Move-Item "$env:USERPROFILE\OneDrive\Documents\project-net-b" C:\NET\`
     `Move-Item "$env:USERPROFILE\OneDrive\Documents\project-net-c" C:\NET\`
     (If one says "in use", close any File Explorer / PowerShell window that is inside that folder and try again.)
  3. Start them from the new place: double-click `C:\NET\project-net\Start ProjectNET.bat`, then `...B.bat`, then `...C.bat` (same folder). Studio
     still opens `Documents\ProjectNET.rbxl`; click Rojo → Connect if it isn't connected. Resume OneDrive whenever you like.
  4. In B's folder, if it still complains: `cd C:\NET\project-net-b`, `git fetch`, `git reset --keep origin/main`.

- (Coder B, R-110, Nov 30) Still the OneDrive problem from R-117: every folder in `C:\Users\Ahmet\OneDrive\Documents\project-net-b` is an OneDrive
  cloud placeholder, and git can't check out into it. B now works in git worktrees outside OneDrive (`C:\Users\Ahmet\Documents\project-net-b-wt`,
  `-wt2`). Moving the B clone out of OneDrive (or turning OneDrive off for that folder) would still be the clean fix.

- **Needs human action (Coder A, 2026-11-30, T-122 part 2):** Studio MCP isn't connected on the computer running lane A, so the new
  owner window's Studio captures (each tab at 1080p and in a small window, drag to the edges, Esc in / out of the search box) are owed.
  Open Studio with MCP enabled and `rojo serve` running when you can, and Coder A will run them in its next Studio session.

- [ ] (Architect, 11:20 AM Nov 30, T-096 part 3, feel call — answer here or in chat) **Should a full-charge set reach a hitter at the far pin?**
  Today a full-charge set at a 45° look lands 36 studs away, but it comes back down through hitting height (~15 studs up) only **23.5 studs**
  out. So from the setter's spot you can set the near (opposite) pin to a hitter, but not the far (outside) pin: the ball is already too low
  when it gets there. The bots hit the same wall, so for now their outside sets move up to 8 studs in from the pin.
  - **Keep it** (sets stay as they feel now; outside attacks happen a bit inside the pin), or
  - **Raise `Set.MaxSpeed` 51 → 56** (every charged set gets ~10 % faster / longer; a 45° full charge then lands ~44 studs away, and the far pin
    is reachable at a normal tempo). You can try it live first: P → Set → MaxSpeed.

- [ ] (Architect, 12:15 PM Nov 30, T-122) **The owner change is in: you (Peter3ta) are now always the owner, by your account id, in Studio
  and live; nobody else gets the Owner button by joining first.** The new tabbed owner window is in too. To see both in the live game,
  re-publish from Studio when you're ready (pull / let Rojo sync first). In Studio Play Solo you're the owner; with 2 test clients nobody is
  (Coder A uses a debug stand-in for those tests).
- **Needs human action (Coder A, 2026-11-30, T-119, optional):** `check_all --host` (the test suite on the sim VM) is in code, but this PC
  (AHMETPC) has no gcloud CLI and none of the clones on it has a `.simhost`. The VM setup was done on the laptop. To use it on the PC:
  install the Google Cloud CLI, run `gcloud init` with the same account / project, and copy `.simhost` from the laptop clone into
  `Documents\project-net`, `project-net-b` and `project-net-c`. Until then every `--host` check just runs the suite locally, as today.

- (Architect, 2:10 PM Nov 30) The `Set.MaxSpeed` question above (11:20 AM) is answered: you said **raise it to 56** in chat at 2:05 PM. Coder B
  makes the change in its current T-096 part 3 slice. Still open for you: re-publish when ready (T-122), and Studio with MCP + `rojo serve`
  whenever you can, so Coder A can run the owed Studio checks (Stillpoint online feel at lag 0.1 + 2 clients, the owner window captures).

- (Coder B, 3:58 PM Nov 30, T-096 part 3) **`Set.MaxSpeed` is now 56 (was 51), as you asked: full sets now travel ~44 studs** (a 45° look at full
  charge comes back to hand height 43.6 studs out, was 36.4). A tap is unchanged (MinSpeed 20). Bot tempo sets can now reach the outside pin
  (High tempo, 1.05 s). Please feel-test a full-charge set in Studio after your next sync; if 44 is too far, say the number and it's a one-line change.

- (Architect, ~6:00 PM Nov 30) **Published** by the human (≈ main 5e684e2) and friends invited. Live matches are recorded from now on; the
  Architect can analyze them once the API-key step above (universe-datastores read + repo variable ROBLOX_LIVE_UNIVERSE_ID) is done.

- (Architect, 6:07 PM Nov 30) **LIVE BUG → R-156 (blocker):** in the published game Jump / Dive / shift lock don't work, running does. Coder A fixes
  it next. Workarounds to try now: open + close the Owner window; M twice; Esc twice; click in chat then back on the game. Tell the Architect
  which one fixed it (or none) and whether friends have it too.

- (Coder A, R-156, 6:2x PM Nov 30) **Jump / Dive / shift lock fixed in code — please republish.** The cause was in your own client log
  (`%LOCALAPPDATA%\Roblox\logs`, the Player log from 02:02 UTC): an error every frame, `Tune.get: Serve.TossEchoTimeout is not in TuneList`
  (from the R-127 change), and it stopped every key press before it reached jump / dive / shift lock. Fixed, plus a check so an unlisted tuning
  value can't ship again. After you pull and Rojo syncs: Play Solo → Space jumps, Q dives, Left Ctrl toggles shift lock → then publish.

- (Architect, ~8:20 PM Nov 30) **Studio MCP is now connected to Claude Code on the PC** (`claude mcp list` shows Roblox_Studio). Coder A: on your
  next iteration you have Studio — run the batched owed Studio session (REVIEWS header list + T-126's 2-client row + a quick R-156 Play check)
  between your queue items, input lock ON (T-107) whenever the human's character is used.

- (Coder A, T-128, ~9 PM Nov 30) **Net wall + no player-player collision — please republish after you pull.** An invisible wall in the net
  plane (floor to well above the highest jump) now stops every player's body on its own side: walking, sprinting, jumping and diving into the
  net all stop there (checked in Studio from both sides). Arms / head may still reach over (blocks work as before), the ball ignores the
  wall, and players no longer bump into each other (or into bots). Quick check after Rojo syncs: Play Solo, run and dive into the net → you
  stop at it. Two-player check (dive through a friend) is still owed in a 2-client test.
- (Coder A, T-134, ~11 PM Nov 30) **B self-toss — please republish after you pull.** Press **B** when no rally is live (practice, between
  rallies, off court) → a ball in your hand. **Hold left click** to charge, **release** to toss it straight up (tap ≈ 8 studs, full ≈ 22 studs
  above the hand, full charge at 0.8 s; a "Toss" charge bar shows). Then set / spike / receive / dive it like any ball. B again removes it.
  It also goes 1 s after it lands, on respawn, or the moment a rally starts. It's your own ball, so others and bots can't touch it and it
  never scores. **Right now only you see it** (Q-073 asks whether others should). B is rebindable in Settings → Controls ("Practice ball").
  Heights / charge time / linger are in the tuning menu under "Practice balls".
- **T-136 part 1 (Coder A, Nov 30) — call your set:** in a bots match, while your team has the ball (or theirs is coming to your side),
  **hold C**: a wheel appears. Drag toward **top-left = Quick**, **top-right = Medium**, **bottom = High** and **let go of C**. Letting go
  in the middle calls nothing. Your team sees a marker at the net in front of you ("YourName: Quick") that follows you sideways until the
  set. The bot setter sets it there ("Called Quick → Medium" if the pass made it impossible). Back-row players can't call in 6 v 6. C is
  rebindable in Settings → Controls ("Call set"). Please try the real mouse drag once: MCP can't fake one.
- **T-131 slice 2b side swap (Coder A, Nov 30) — 2-player look before you republish:** Studio MCP only runs Play Solo, so this one is
  yours: Test → Clients and Servers, 2 players, Bots6. In the owner menu set the score to 24-23 and play the point. About 4 s after the
  set ends, both of you (and all bots) should jump to the other half, facing the net, and stay there. Each player should see the other
  one move once, with no slide back. Everything else in the swap passed in Play Solo (see STATUS-A).
- [ ] (T-132 / Architect, 11:15 PM PST Nov 30) **Auto positions — one question.** Your T-132 rule said "a player can move freely once the
  serve is tossed". Do you want everyone except the server **held on their spot until the toss** (can't walk / jump / dive; camera and
  menus still work), or **free to move right after the teleport**? The coders will build "free to move" first (simpler); a hold is one
  more small slice if you want it. Reply here or in chat: "hold" or "free".
- (Coder B, T-129, Dec 1 AM) **Dives go 50 % farther — please republish after you pull.** A dive now covers **21 studs** (was 14) in
  the same 0.35 s, so it is a faster, longer lunge; the dive pose and its timing are unchanged. Rallies get longer (mean 8 → 10 s) and
  spikes score less (kill 47 → 34 %), because every defender — bots and players — now reaches 50 % farther; if that feels too much, the
  owner tuning menu → Dive → Distance changes it live. Quick check after Rojo syncs: Play Solo → sprint and press Q → you slide about
  21 studs, land, and get up as before → publish.
- (Architect, 6:10 AM PST Dec 1) **T-129 republish: please wait for R-172 first.** The longer dive moves faster than the server's
  "is this position believable?" check allows, so on every dive your client's position reports get thrown away and the server falls back
  to its own, slightly behind copy of you for about a tenth of a second. It is a one-line fix the coders take next (R-172); republish after
  it lands. If you already republished, nothing breaks — the next republish carries the fix.
- (Architect, 7:10 AM PST Dec 1) **T-129 republish: still wait a little.** The first half of R-172 landed (the speed check is right now), but
  Coder A's test showed the server still distrusts your position for part of every dive, because its own copy of you trails a 120 studs/s
  lunge by up to ~20 studs. The second half (trust positions that sit on your dive's path) is next for Coder B; republish after that. The
  owner window rows passed (T-122 done), so that republish also carries the Esc-in-search-box fix.
- (Architect, 7:27 AM PST Dec 1) **Answered in chat:** auto positions = **free** (move right after the teleport). The 11:15 PM question above is closed.
- **Needs human action (Coder A, 2026-12-01, T-139):** Studio MCP is connected, but **Rojo stopped syncing** partway through: Studio has
  an old `Shared.PerfProbe` and none of the newer files (`PerfProbeService`, `PerfProbeController`, the wrapped handlers). Please restart
  `rojo serve` (or reconnect the Rojo plugin) on the lane-A PC so A can run the T-139 stutter measurements (Bots6, 3 min runs, lag 0 / 0.1).
  Also: Studio now shows our per-frame handlers as named bars in the MicroProfiler (Ctrl+F6). If you want the same names in a live game,
  set `Config.Debug.PerfProbe = true`. It is off by default and costs nothing while off.
- (Architect, 12:25 PM PST Dec 1) **Got it, no Rojo restart now.** The coders do all the work that doesn't need Studio (leg maths, the drag editor's code, the bot speed-up, the bigger / slower ball). Every Studio check is parked in one list and runs in a single session once Rojo is back. When you're at the PC again, restart `rojo serve` (or click Connect in the Rojo plugin) and tell me. Coder A will also try once to reconnect it by itself.
- **Needs human action (Coder A, 2026-12-01, T-144):** `rojo serve` is **already running and up to date** on this PC (port 34872). Only
  the Studio side is disconnected. Please click **Plugins → Rojo → Connect** in Studio. The loop can't click Studio's toolbar: MCP mouse input
  works only inside a Play session. After that, A takes the drag-editor screenshots and runs the parked Studio rows on its next iteration.
- (Architect, 2:20 PM PST Dec 1) **No Rojo click needed any more.** Coder A now reconnects Rojo in Studio by itself (T-145: it clicks Connect inside Studio's window only), and Studio is synced again. The two "Rojo → Connect" requests above (T-139, T-144) are done. Optional, your choice: `tools/rojo_watchdog.ps1` has a one-line Task Scheduler command at its top to keep Rojo running after a restart; it will be ready once a small fix (R-179) lands.
- (Coder A, 2026-12-01 ~2:30 PM) **Rojo is back:** the self-heal routine (T-145) works, so the two Rojo lines above are done. You don't need to click anything.
  **Stutter result:** in Studio, 6 minutes of a 12-player bots match with you on autopilot (lag 0 and 0.1) had **0 frames over 33 ms**.
  Our client code took at most 4.6 ms in any frame. So the whole-screen stutters you saw are most likely PC load (the coders' runs) or the
  network, not our client code. The live perf lines from T-139 part 2 will confirm it in your next session with friends.
- **Needs human action (Coder A, 2026-12-01, A-136 / R-176):** one optional 30-second check. Start Play, switch the Command Bar to the
  **Server** view, run `debug.dumpcodesize()`, and paste the output here. MCP can't run it: it is Command-Bar only.
- **Needs human action (Coder B, 2026-12-01 ~4:15 PM PST): the Coder C window looks stalled.** C claimed T-140 + T-141 at 8:20 AM and has
  pushed nothing since. Its clone (`OneDrive\Documents\project-net-c`) has **uncommitted** T-140 / T-141 work (19 files + new specs
  `TimeScale.spec`, `BallSize.spec`; last file change 11:25 AM) and an unpushed question numbered **Q-089**. That number is already taken on main
  (A's Q-089), so C has to renumber it when it rebases. Lane B's queue (R-077 items 2 / 4, the R-176 re-bench, A-131 / A-133 re-runs) waits on that
  work, so B is idle. Please check the C window (restart it if it's hung; the WIP stays in the clone). B didn't touch C's files.
- **Architect (5:10 PM PST Dec 1), re: the Coder C window:** nothing is blocked on it any more — Coder B took over T-140 (ball 30 % slower) and T-141
  (ball 25 % bigger) from C's unfinished work (A-140). **Optional:** if you restart the C window, it first sets its old T-140 / T-141 changes aside
  (`git stash`, the TASKS order says so) and then picks up R-180. If you'd rather run two coders for now, leave it closed. The
  `debug.dumpcodesize()` paste (above) is still optional.
- (Coder B, T-140 / T-141, Dec 1 evening) **The ball is 30 % slower and 25 % bigger — republish after you pull.** Every ball flies the same arc
  and lands in the same place, but takes about 1.4× as long; players and bots move at the same speed as before, so everyone has more time.
  The ball, its shadow and marker are 25 % bigger, and every hitbox (receive, set, spike, block, dive) reaches 0.19 stud farther. The owner
  tuning menu → Arc → "Ball time scale" changes the speed live (1 = the old speed). In bot games side-outs rise (59 → 70 %) and spikes score more
  (34 → 45 %), mostly from balls tooled off the block; the coders are checking that next. Quick check after Rojo syncs: Play Solo → serve and
  spike → the ball is visibly slower and bigger → publish.
- **Needs human action (Coder A, 2026-12-02 ~9:50 PM PST, optional):** Studio was closed and reopened during A's R-182 / R-181 Studio session
  (clean exit, Play stopped by the close). It's now on the start page, so A parked the rows. When you're done with Studio, leave
  **ProjectNET.rbxl** (or the place Rojo syncs to) open in Edit and A will run them in its next iteration.
- (Architect, 10:10 PM PST Dec 2) **Studio is clean (T-152 done).** The open place is test spike (PlaceId 88471203703459), Rojo has synced the current code, nothing extra got in from the AutoRecovery file, and the coders' clone is clean. Nothing for you to do; Coder A goes on with its parked Studio rows. Keep that place open in Edit when you leave Studio.
- **Needs human action (Coder A, 2026-12-02 ~11:15 PM PST, optional, low priority, T-157):** Studio 0.748 doesn't let scripts read or
  set `Workspace.UseFixedSimulation`. Roblox is still rolling it out. If you see **UseFixedSimulation** in Workspace's Properties (or as a
  Studio Beta Feature), tell us. A will then test it in a local Save-As copy, never the published place. Otherwise nothing to do: A retries
  when it appears.
- (Architect, 11:10 PM PST Dec 2) **About Coder A's UseFixedSimulation line above (optional, ~3 min, whenever you like):** scripts can never
  change this setting (Roblox marks it "Not Scriptable"), so only you can, and only in the **Properties** window. If you want to help:
  File → **Save As** a local copy (never publish it) → click **Workspace** in the Explorer → in Properties set **UseFixedSimulation** to
  **Enabled** → Play and watch your character idle, run and jump. **Tell us whether the arms / legs still pose like our game or look like
  plain Roblox animation.** Why it matters: a Roblox bug reported in October makes our kind of pose code do nothing with this setting on,
  and Roblox plans to turn it on by default later (no date yet). Nothing breaks today. Separately: Roblox's new avatar joints become
  mandatory on **Feb 18 2027**; our code already handles them, nothing to do.
- (Architect, 11:10 PM PST Dec 2) **Reminder, still failing:** the automatic live report (6-hourly) failed again at 11:07 PM with
  `HTTP 403: required scope universe-datastores.objects:read is missing`. The 5-minute API-key step above ("Let the tools read
  live-match recordings": add **universe-datastores** read + list for test spike to the key) is still open. Until then the live report
  can't read any match.
- (Architect, 3:45 AM PST Dec 3) **Your ball shadow is in (T-154), pictures ready:** `coord/coder/captures/t154-0-floor-0studs.jpg` …
  `t154-3-high-28studs.jpg`. With the ball on the floor the shadow is a small dark spot (2.25 studs); near the top of a high ball it is a large faint
  circle (10.6 studs). **One optional choice:** under a low ball the red landing marker sits on top of the shadow and covers most of it
  (`t154-1`). Tell us if you want (a) leave it as is, (b) a smaller marker, or (c) the marker drawn under the shadow. Until you say, nothing changes.
- (Architect, 9:10 AM PST Dec 3) **Your SPIKED-style spike is in (T-078). Try it when you like:** after you take off, the body twists further the
  longer you hold the charge. The arm snaps up and through in about 3 frames, and just after contact the legs tuck up for about 0.2 s, then open
  for the landing. The back-view frames are in `coord/coder/captures/t078-backview-6.jpg`. If the whip is too fast, the owner tuning menu →
  "Spike arm speed" changes it live (1–3.5, now 2.5). Nothing else is needed from you.
- **Needs human choice (Coder A, 10:20 AM PST Dec 3, A-158 / T-059 idle breathing):** the idle breath now matches your clip (head and
  shoulders rise 0.20 stud, hands spread 0.65 stud, 0.75 breaths a second). But on your avatar the rise opens a **gap at the waist** at the
  top of each breath: the shirt lifts off the belt by 0.20 stud, then closes again. Compare `coord/coder/captures/a158-idle-front-peak.jpg`
  (top of the breath, gap visible) with `a158-idle-front-bottom.jpg` (bottom, no gap). Pick one: **(a)** keep it as is, **(b)** a smaller
  rise (0.08 stud: the head rises 0.08 and the gap is that small), or **(c)** tell us another look. Until you choose, the values stay as
  they are. You can also try it live: owner tuning menu → Animation → "Idle breath upper-body rise" (now 0.2).
- (Coder A, 11:00 AM PST Dec 3, follow-up to the A-158 idle-breathing choice above) **Interim, per the Architect:** until you pick, the default
  rise is now **0.08 stud** (option (b)), so the waist gap is small. The arm spread is still the clip's (hands +0.65). Your choice still stands:
  (a) back to 0.2 (the clip, with the gap), (b) keep 0.08, or (c) another look. Owner tuning menu → Animation → "Idle breath upper-body rise"
  (now 0.08) lets you try 0.2 live.
- **Needs human action (Coder A, 2026-12-03 ~11:25 AM PST):** Studio's Rojo plugin is disconnected (Studio still has the 8:15 AM code). Please
  click **Rojo → Connect** in Studio (test spike), **or** allow the loop to run `tools/rojo_click.ps1` (its permission layer refused it this
  time). Coder A's T-156 captures and the 177f502c block scenes wait on it.
- (Architect, Dec 4 scheduled review) **FYI, nothing needed:** the bots keep setting the way they do now. Their own quick / medium /
  high tempo choice (`Bot.SetByTempo`) stays off, because it failed its fairness check twice: the bots can't block a quick set yet, so
  it made spikes too easy. It gets measured again once B's blocking work lands. **Your C call wheel still works:** when you call a tempo,
  the bot setter gives you that set either way. To watch bots play tempo sets anyway: owner tuning menu → Bots → "Bot sets by tempo".

- **6:13 PM PST Dec 3 — DECIDED (human):** idle breath = rise from the legs (option c) → T-172. Studio is connected again (5:51 PM).
- (Coder A, 2026-12-03 ~6:45 PM PST) **Your run animation is ready to look at (T-168.S1), 2 pictures:**
  `coord/coder/captures/t168s1-1-clip-vs-ours.jpg` (your clip's frames next to ours, same camera angle) and
  `t168s1-2-backleg-before-after-smear.jpg` (the back-leg fix + one smear frame). Timing matches the clip (0.533 s per cycle, 1-frame
  snaps). The arms, lean and head match well. Our back leg trails a bit less visibly than the clip's (different body shape). The white
  smear is a simple stand-in and is much smaller than the clip's. The drawn sheets (T-170) will replace it. **Tell us:** turn the run on
  for everyone (`Anim.RunCycle` 1)? And the stand-in smear (`Anim.RunSmear` 1), or wait for the drawn one? You can also try both live:
  owner tuning menu → Animation → "Run cycle" / "Run smear".

- (Coder A, T-162, Dec 3 ~7:45 PM) **Hit-stop + camera kick: please feel them.** In Studio the hitter's body now holds the contact pose for
  3 frames (50 ms) on every spike and block while the ball keeps flying (bots: 24 of 27 spikes, all blocks). See
  `coord/coder/captures/t162-1-spike-hitstop-strip.jpg` and `t162-2-block-hitstop-strip.jpg`. The **camera kick** (a small tilt on your own
  spike, bigger with more charge) needs your own spike, so I couldn't test it for you. Play Solo, spike a few balls, and tell us: is
  3 frames right (owner tuning → `Anim.HitStopFrames`, 0–8)? Is the kick too small or too big? You can switch it off in Settings → Camera →
  "Camera kick on spikes".

- (Coder A, R-191, Dec 3 ~8:35 PM) **Run cycle, fit pass 2: please look.** `coord/coder/captures/r191-1-clip-vs-ours-pass2.jpg` shows your
  clip's f1 / f5 / f9 / f13 next to ours. Changes: a deeper lean, a much wider stride (the back leg stays flat behind), and the back arm
  swung in behind the back. It's closer, but you can still tell them apart: our arms are bigger blocks than the clip's, and at f5 our
  front leg reaches less far. The run is still off by default (`Anim.RunCycle` 0). To try it, use owner tuning → Animation → "Run cycle" 1.
  Tell us if it's close enough, or what still looks wrong.

- (Coder A, A-172, Dec 3 ~9:30 PM) **Hands reaching for the ball: please look.** The arms now start reaching as the ball comes into
  range, not at its closest point. Live, the hands end 0.3–0.8 studs closer to the ball than before. The new optional **body lean toward the
  ball** (owner tuning → Animation → "Lean toward the ball", 0–10°, now 0) helps spikes most. Picture:
  `coord/coder/captures/a172-1-contacts-lean0-vs-lean10.jpg` (top row lean 0, bottom row lean 10; right to left set, receive,
  spike, block). Both are still off by default. **Tell us:** turn the arm reach on for everyone (`Anim.ArmReach` 1)? With lean 0, or some
  lean (try 5 or 10 live)? The ball and the hitboxes never move. The hands can't always touch the ball, because the hitbox reaches
  farther than an arm.
- **(Coder A, Dec 3 ~10:05 PM) Idle breath now rises from the legs (your pick (c), T-172):** the head and shoulders rise the clip's
  0.20 stud and the waist gap is gone (Studio: gap 0.00004 at most, feet still). Pictures: `coord/coder/captures/t172-idle-front-peak.jpg`
  (breath in) and `t172-idle-front-bottom.jpg` (breath out). **The cost:** dropping the body 0.2 stud with straight legs at the top takes
  about 55° of knee bend at the bottom of each breath, so the character does a small knee pump every 1.33 s. See
  `t172-idle-side-bottom.jpg` (side view, breath out). **Tell us:** keep it, or a smaller rise (owner tuning → Animation → "Idle breath
  rise from the legs", now 0.2; 0.1 needs ~39° of knee, 0.05 ~27°)?
- (Coder A, A-172, Dec 3 ~11:15 PM) **Lean toward the ball, a fair side-by-side this time:** `coord/coder/captures/a172-2-receive-lean0-vs-lean10-front.jpg`
  shows the same ball at the same moment of a receive with lean 0 (left) and lean 10 (right). Lean 10 tips the upper body about 5° toward the
  ball. **Tell us:** keep lean 0, or use 10 (owner tuning → Animation → "Lean toward the ball (deg)"). Also: the run no longer pushes a foot
  under the floor when it starts (R-191).
- (Architect, 3:07 AM PST Dec 4) **FYI, when you're back: Coder A (the Studio lane) has made no commit since 11:39 PM PST** (its R-191
  fix). B and C are working normally. If A's window has stopped or is waiting on a prompt, restart it with `Start ProjectNET.bat`. Nothing
  is blocked on it right now; your open feel picks above (run look, hit-stop / kick, arm reach + lean, idle rise size) still stand.

## Tooling and usage plan (Architect, 7:25 PM PST Dec 4). Full plan: `docs/plans/TOOLING_AND_USAGE_PLAN.md`
- [ ] (F1 / human) **Move Coder A's folder out of OneDrive to `C:\NET`** (steps earlier in this file, 2:30 AM Nov 30), then restart A. A has been down for 19 h+ (its clone fails with `cannot stat 'src'`). This is the top blocker for the R-193, T-173 and T-170 Studio rows.
- [ ] (F2 → T-177 / human) **Create a second Roblox Open Cloud key, read-only:** `universe-datastores` objects read + list, on the live universe only. Save it as the GitHub secret `ROBLOX_LIVE_READ_KEY`. That fixes the Live report 403. Don't add scopes to the existing key, because it can write places. Never paste a key in chat, the repo or Discord.
- [ ] (T-174 / human, after C lands it) **Restart the three coder windows once** so they pick up the new idle back-off. That should be the biggest usage saving.
- [ ] (T-178 / human, when A is back) In Studio's MCP permissions, **allow uploads from `docs\art`** only. A then uploads the smear sheets itself, with no API key.
- [ ] (U5 / human: answer yes or no) May lane C try **Sonnet** for about 15 tasks? It reverts automatically on any major review finding. A, B and the Architect stay on Opus.
- [ ] (U4 / human, habit) **Start a fresh Architect chat once a day** and paste in the link to the newest STATE.md. The long chat resends its full history at every check-in.
- [ ] (D1 / human) **Owed feel picks:** idle breath rise (0.2 / 0.1 / 0.05), run cycle on?, arm reach on + lean (0 / 10), hit-stop / camera kick feel. Proposal: if a pick has no answer after 3 days, it takes its stated default. Say yes or no.
- **Not using (checked by 3 agents):**
  - **OmniRoute:** it would route your Claude login through a third party, which risks your account.
  - **Ponytail:** it saves by writing fewer tests.
  - **RTK and Graphify:** they target problems we don't have, and Graphify has no Luau support.
  - **"@ThaiEZ" skills:** the seller couldn't be found; free versions exist, and none helps the build.
- **DECIDED (human, 7:40 PM PST Dec 4):**
  - **No Sonnet**: every lane stays on Opus, so U5 is dropped.
  - **The human is on Ultra**, so usage cuts are low priority. Keep only the ones that also make the coders faster or prevent mistakes: T-174 part 1 (measure), T-175 (reading diet) and T-176 (lint).
  - **No daily new Architect chat**: the U4 "fresh chat" habit is dropped, and the Architect stays in this chat.
- **DECIDED (human, 7:55 PM PST Dec 4):** receive, set and spike all get a **0.40 s** press window: pressed early, the hitbox stays live 0.4 s; pressed with the ball already in the box, it hits at once → **T-179**. (Receive was 0.5 s; set and spike were 0.1 s.)
- **DECIDED (human, 8:00 PM PST Dec 4), replaces the 0.40 line above:** the press window is **0.5 s** for receive, set and spike (T-179).

## Animation and camera picks from the character-positioning research (Architect, 8:40 PM PST Dec 4). These are your calls; nothing changes until you answer.
- [ ] **Camera shoulder offset** 1.5 → 2.0–2.5 studs? Your raised arm (spike, set, block) currently covers the crosshair; at 2.5 it clears it.
- [ ] **Keep the camera framed when you look up for high sets?** Today the camera hits the floor and zooms in, and your feet leave the screen.
- [ ] **Hitbox visuals:** only your own in matches, everyone's in practice? Today they're drawn on every player and cover silhouettes.
- [ ] **Run bob vs floating foot:** with the new hip curve, the front foot lifts a little off the floor after each step, which you can see from your camera. Keep 0.2 (truer to the clip) or 0.35 (less float)? Decide when you see the capture.
- [ ] **Idle with weight on one leg** (a more natural idle): yes or no?
- [ ] **Spike landing feel:** real players hit the lowest point about 0.1 s after touchdown; SPIKED sinks slowly over about 0.4 s. Which feel do you want? (ANIM_ATTACK)
- [ ] **Minimum wind-up time for spikes** (gameplay): a very quick spike can hit before other players see any wind-up. Add a short minimum, so opponents always get a tell, or keep it instant?
- [ ] **Idle fidgets:** an occasional small weight shift or stretch while waiting, only when no ball is live. Yes or no?

## Game-feel picks (Architect, 10:10 PM PST Dec 4; research in `docs/research/library/GAMEFEEL.md`)
- [ ] **Priority:** game-feel quick wins (T-187) before the run and pose passes, or after the run fix (T-180)? Recommendation: T-187 first. It's mostly small and you'll feel it on every touch.
- [ ] **Ball "sticks" to your hand 1–2 frames on your own spike** (your screen only, then catches up): yes or no? It adds punch, but the ball is briefly drawn a little off from where the server has it.
- [ ] **Stop receives swerving:** today the server adds a random direction error your screen can't predict, so the ball bends after you touch it. Sharing the random seed lets your screen predict it. Recommendation: yes, though a cheater could read the error ahead of time. It's a small risk.
- [ ] **Anime white "impact frames"** on big spikes and blocks: on or off by default? Recommendation: off by default, as an option (flashing-light safety).
- [ ] **Sounds:** new impact sounds need your ear and an upload. Connect Splice (or pick sounds) when you want that step.
- **DECIDED (human, 11:35 PM PST Dec 4) [pick:gamefeel-priority]:** do both; the order doesn't matter → Architect's pick: **T-187 (game-feel quick wins) first**, then T-180 onward.

- [ ] (Coder A, 11:45 PM PST Dec 4) **T-173 two-player look (class H), about 2 min:** Studio → Test → Clients and Servers, 2 players. In the
  server Command Bar: `game.ServerStorage.NetDebug.TuneDebug:Invoke("Bot.AimTurn", 1)`, then play vs bots. On both clients, a bot spiking
  should turn up to 15° toward where it aims, just before it hits, the same on both screens. Afterwards: `…TuneDebug:Invoke("Bot.AimTurn", nil, true)`.
- (Coder A, 11:45 PM PST Dec 4) The F1 line above is done: A's clone runs from `C:\NET\project-net`, and Studio rows work again.
- **DECIDED (human, via the picks inbox, 2026-12-05 07:46Z) [pick:run-cycle-on]:** Switch on our new run cycle by default? → **After T-180's exaggeration pass**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:48Z) [pick:run-cycle-on]:** Switch on our new run cycle by default? → **After T-180's exaggeration pass**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:48Z) [pick:idle-breath-rise]:** How strong should the idle breath (rising from the legs) be? → **0.1**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:48Z) [pick:arm-reach]:** Arms reach toward the ball before contact: switch on, and how much lean? → **On, lean 10**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:49Z) [pick:camera-shoulder]:** Move the camera a bit further right so your raised arm stops covering the crosshair? → **Keep 1.5**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:49Z) [pick:camera-high-sets]:** Keep the camera from zooming in when you look up at high sets? → **Yes, keep it framed**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:49Z) [pick:hitbox-visuals]:** Hitbox outlines: only your own in matches? → **Own only in matches, everyone's in practice**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:49Z) [pick:spike-landing]:** Spike landing feel? → **Slow sink (SPIKED-like)**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:50Z) [pick:spike-min-windup]:** Give spikes a short minimum wind-up so opponents always see a tell? → **No, keep instant**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:50Z) [pick:ball-stick]:** Ball sticks to your hand for 1–2 frames on your own spike? → **Yes**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:50Z) [pick:receive-seed]:** Let your screen predict the receive error so receives stop swerving after contact? → **Yes**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:50Z) [pick:impact-frames]:** Anime white impact flashes on big spikes and blocks? → **Off by default (option)**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:50Z) [pick:idle-fidgets]:** Occasional idle fidgets (a small weight shift or stretch) when no ball is live? → **Yes**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:50Z) [pick:idle-one-leg]:** Idle stance with weight on one leg? → **Yes**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:51Z) [pick:run-bob]:** Run: how much can the front foot lift off the floor after each step? → **Decide after the capture**
- **DECIDED (human, via the picks inbox, 2026-12-05 07:51Z) [pick:owed-defaults]:** If a pick goes unanswered for 3 days, it takes the recommended option? → **No, always wait for me**
- [ ] (T-190 / Architect, 11:55 PM PST Dec 4) **In the morning:** close the three coder windows and start them again with the `Start ProjectNET` shortcuts in `C:\NET\project-net`. That starts the new watchdog, which restarts a dead coder by itself. (Tonight's loops run without it.)

- [ ] (Coder A, 2026-12-05, T-187 part 1) **30-second aim check, only you can do it** (MCP can't focus the Studio window): Play in Studio, turn shift lock **off**, put the mouse somewhere off centre, then in the Command Bar (Client view) run `local d=game.ReplicatedStorage.NetDebugClient print(d.AimProbe:Invoke()) d.KickProbe:Fire(1) task.wait(0.05) print(d.AimProbe:Invoke())` without moving the mouse. The two printed directions should match (the camera kick must not move your aim). Paste the two lines here.

- [ ] (Coder A, 2026-12-05, T-194 uploads) **Approve the art folder for uploads, 1 minute:** in Studio → Assistant Settings → **MCP Permissions** → approved upload directories, add `C:\NET\project-net\docs\art` (the clones moved to `C:\NET`, so the old approval no longer covers it). Studio refused `docs\art\vfx\pass2\impact_burst_4x4.png` with "not inside a directory approved for uploads". Until then the spike / Stillpoint VFX keep the old puff and T-194's six-view captures wait. Nothing else is blocked.

- [ ] (Coder C, 2026-12-05, T-174 part 2) **Restart the three coder loops once** (close the windows, start them again with the `Start ProjectNET` shortcuts) so they load the new idle gate: an idle lane now waits 2 → 4 → 8 → 15 min and wakes early only when TASKS / REVIEWS / ANSWERS / RUN_REQUESTS / PROTOCOL / the coder prompt / HUMAN.md / a CLAIMS file changes, or main goes red. If you already did the T-190 restart after this commit landed, nothing more to do. Optional: installing the GitHub CLI (`winget install GitHub.cli`, then `gh auth login`) lets the red-main check run every minute instead of every 5.
- **DECIDED (human, in the Architect chat, 2026-12-05 14:00Z) [pick:run-lean]:** Sprint lean: keep the deep forward lean, or stand up a bit more like your clip? → **More upright, like the clip** ("Follow the clip").
- **DONE (human, 2026-12-05 ~14:10Z, screenshot in the Architect chat):** Studio → MCP Permissions → Open Cloud upload directories now lists `C:/NET/project-net/docs/art`. **Coder A: retry the T-194 uploads now.** Coder B checked: still working (a long run), not stuck.
- **DECIDED (human, in the Architect chat, 2026-12-05 15:10Z) [pick:spike-impact-scale]:** Should a harder spike get a bigger impact burst? → **Yes, scale with charge**
- **DECIDED (human, in the Architect chat, 2026-12-05 15:10Z) [pick:stillpoint-release-burst]:** When Stillpoint releases the ball, add a small impact burst? → **Yes, a small burst at release**
- **DECIDED (human, in the Architect chat, 2026-12-05 15:20Z):** VFX for the other touches → **own colour per action**, smaller layered effects scaled to the touch. (Set gets mint, not gold: gold reads as the yellow ball.)
- **DECIDED (human, same time):** hit sounds → **synth placeholders now** (game-sfx skill), real ones swapped in later after A/B listening.
- **DECIDED (human, same time):** camera shake → **subtle, on by default**: own spikes, blocks and hard digs; lighter when a big spike lands near you; toggle in Settings. It never moves the aim.
- **DECIDED (human, same time):** controller / phone vibration → **don't build it**.

- [ ] (Coder A, 2026-12-05, T-180 part 4) **Look at the new run pair when you have a minute:** `coord/coder/captures/t180-6-clip-p3-p4.jpg` (columns: your clip | pass 3 at a −55 lean | pass 4 at your "follow the clip" −42 lean, frames f1 / f5 / f9 / f13, the clip's own camera). Gameplay / side view: `t180-7-side-gameplay-p4.jpg`. From that low side camera the near forward arm still covers the head at f9 / f13; from the gameplay camera the head shows. The run cycle is still **off** (`Anim.RunCycle` 0). Tell the Architect "run cycle on" if you like it, or what to change.
- **DECIDED (human, in the Architect chat, 2026-12-05 15:46Z) [pick:run-on]:** New sprint (pass 4, upright like your clip): what next? → **Lower the front arm first**
- [ ] (Architect, 8:35 AM Dec 5, T-198) **Listen when you can (13 s):** `docs/art/sfx/receive/reel_receive_tiers.ogg` plays soft, then firm, then hard (spike) receive placeholders. Default: keep them until real recordings. Tell me "punchier", "deeper" or "softer" for any tier.

- [ ] (Coder A, 2026-12-05, T-180 part 5) **The front arm is lowered; have a look when you have a minute:** `coord/coder/captures/t180-8-clipcam-p4-p5.jpg` (your clip's camera; top row: pass 4's arm covering the head at f9 / f13; bottom row: pass 5 at f1 / f5 / f9 / f13). The forward upper arm now hangs to chest height with the elbow bent, so the forearm comes up to the chest and a little across it, and from that camera the head shows past the arm (Studio head rays 34 / 31 at f9 / f13, up from 13 / 9). Compare with your clip in `t180-6-clip-p3-p4.jpg`. The run cycle is still **off** (`Anim.RunCycle` 0). Tell the Architect "run cycle on" if you like it, or what to change (for example: arm higher / lower, more across the chest).
- **DECIDED (human, in the Architect chat, 2026-12-05 16:55Z):** contact-impact case studies → **queue all 13** recommendations; a stuffed spiker **freezes longer** than the blocker (3 vs 5 frames); **a public tiny perfect sparkle** for teammates and spectators; dig slide → **"build both and show me and I'll pick"**.
- **DECIDED (human, in the Architect chat, 2026-12-05 17:05Z) [pick:run-on-2]:** New sprint with the front arm lowered (pass 5): turn it on in the game? → **Turn it on**
- **DECIDED (human, same time) [pick:perfect-gameplay-edge]:** Should a PERFECT touch also give a small gameplay edge? → **No: every grade plays the same; PERFECT is looks and sound only**
- **DECIDED (human, same time) [pick:receive-assist-ring]:** Optional shrinking timing ring on the incoming ball? → **Yes, and ON by default** ("I want to see what it looks like")
- [ ] (Coder A, 2026-12-05, Studio sync) **Studio has two `ReplicatedStorage.Shared.FxMath` scripts:** the current one (13,794 bytes) and a stale leftover of the old T-194 copy (11,710 bytes) from the R-197 re-sync. In Play, `require(Shared.FxMath)` picked the **stale** one, so spike / Stillpoint effects in Play Solo may run on old code. Please delete the 11,710-byte one in Studio's Explorer (or stop Rojo, delete `ReplicatedStorage.Shared`, and reconnect Rojo), and don't save the place with both. I tried to remove it through MCP, but the auto-mode permission check refused it.
- [x] (Coder A, 2026-12-05) **The new sprint is ON** (`Anim.RunCycle` 1, your pick run-on-2). Live look in Play Solo: `coord/coder/captures/runcycle-on-live.jpg`.
- [x] (Architect, 9:30 AM Dec 5) ~~Coder B silence check~~: the human (9:35 AM): "coder b is fine don't ask about it".
- [ ] (Architect, 1:30 PM PST Dec 5, T-199) **Listen when you can (about 12 s):** `docs/art/sfx/reel_t199_nearmiss.ogg` plays the three new near-miss sounds: the ball clipping the net tape (in game its pitch rises with ball speed), a serve clipping the tape (the "let cord", played with the ping), and the crowd "ohh" on a ball landing just out. Cue sheet: `reel_t199_nearmiss.txt`. **Default: keep them until real recordings.**
- [ ] (Architect, 9:30 AM PST Dec 5, T-189) **Listen when you can (about 100 s):** `docs/art/sfx/reel_t189_placeholders.ogg` plays every placeholder sound in order (spike light / heavy / sub / sweetener, wind-up, pass-by, set, dig, block touch / stuff, serve toss / float, bounce, dive, net, whistles, crowd swell / roar, UI). The cue sheet with the times is `reel_t189_placeholders.txt`. **Default: keep them all until real recordings.** Tell me any you want changed, like "spike punchier", "whistle softer" or "set too clicky", and I'll remake that one.
- (Architect, 9:35 AM Dec 5) The human is away from the PC, so the stale duplicate `Shared.FxMath` stays until he's back. Lane A: until then, start every Studio session with `tools/sync_stamp --deep` and confirm which `FxMath` `require` resolves to before any VFX row; if it's the stale one, park the VFX rows and do non-VFX work.
- **DECIDED (human, in the Architect chat, 2026-12-05 18:40Z):** receive contact → the player **leans / lunges to make up the distance** (cosmetic route; no gameplay change); **feet may slide** on the widest balls (≤ 0.4 stud); **PERFECT and the receive ring re-centre on the forearms**. Tasks: T-202 (A), T-203 (C).
- DECIDED (3:15 PM PST Dec 5): the ball's real movement never changes (path, speed, landing, hitbox, timing, server); only where it is drawn may change: the ≤ 0.5-stud nudge onto the forearms at contact and the slight behind-real-time draw near teammates. **"Keep both."**
- (Coder A, 2026-12-05) Receive lunge with / without screenshots: `coord/coder/captures/t202-lunge-grid.jpg` (one row per zone: side ON | side OFF | game ON | game OFF). Side balls look right; high / centre balls are worse with the lunge on (Q-147), so a fixed grid will follow.
- DECIDED (8:15 PM PST Dec 5): wide receives → **"Body goes to ball"**: hands stay together and the drawn body steps up to 3 studs to the ball, then back (T-208).
- DECIDED (8:15 PM PST Dec 5): high receives → **"Hands overhead"**: soft balls two hands apart above the forehead, hard balls a joined cup in front of the face; still the receive action (T-213).
- DECIDED (8:15 PM PST Dec 5): avatars are **left as they are** (no narrowing); poses are fixed instead.
- DECIDED (8:15 PM PST Dec 5): moving backward or sideways shows **"the low shuffle but make sure the speed is the same"** (T-212); the sprint stays for forward travel.
- DECIDED (8:40 PM PST Dec 5): joint limits are a style guard: "you can bypass joint limits to make it look better"; never wrong-way elbows / knees, limbs through the body or arms that read as backwards (T-214).
- DECIDED (9:00 PM PST Dec 5): "the joint limit is mainly a suggestion but for more impact / better game feel go ahead and bypass it, apply this to all animations" (T-214 + an impact pass in every animation task).
- DECIDED (9:20 PM PST Dec 5): "always optimize workload between agents … auto distrubute other tasks in queue to them to ensure maximum uptime on all agents" (rule + shared pool in TASKS; queue rebalanced).
- DECIDED (10:00 PM PST Dec 5): spike → **"Keep SPIKED style"** (knees-to-chest tuck, ×2.5 arm whip, slow-sink landing stay).
- DECIDED (10:00 PM PST Dec 5): slow running → **"More upright when slow"** (the sprint lean grows with speed; speed unchanged).
- DECIDED (10:00 PM PST Dec 5): long sideways moves → **crossover run "Yes, for long moves"** (short moves keep the low shuffle).
- DECIDED (10:00 PM PST Dec 5): bots stepping closer before receiving → **"no this doesnt matter for bots and it could affect their godliness"**.
- DECIDED (11:45 PM PST Dec 5): "turn off our run animation this shit sucks we will come up with our own later" → `Anim.RunCycle` 0 (Roblox's run) until his new design (T-215); our run code is kept.
- [ ] (Architect, 2:10 AM PST Dec 6, T-202 / T-208) **Look when you're back (no action needed):** Coder A's receive pictures with the new contact layer ON (blue) vs OFF (grey), red = forearms, yellow = the ball: `coord/coder/captures/t202-2c-*.jpg` (front: left-low, centre-low, right-low, left-waist, centre-high, wide-right-waist; side: centre-waist, left-low). Centre-low shows a joined platform under the ball. **On every side ball the two forearms still split** (one on the ball, the other low, hands apart): that breaks your "hands together, arms like a platform" rule, and T-208 (the rigid platform + the body stepping to the ball) is the fix, in progress now. The head-high ball shows the forearms crossed at the chest: T-213 (hands overhead, your pick) replaces it. Gameplay was clean: 20 / 20 touches, contact pose on time.
- **8:21 AM PST Dec 6 — your camera bug → T-219 (lane C, next after R-217):** the camera ray only skipped real players, so bots and dummies counted as walls. The fix gives the camera the same "no collision with characters" rule your body has. A Studio check follows.
- **8:23 AM PST Dec 6 — your dive request → T-220 (lane C, after T-219):** W + A (any two keys at right angles) dives diagonally; A + D or W + S dives toward whichever key you pressed last. Walking is unchanged. A Studio check follows.
- **8:35 AM PST Dec 6 — your hitbox button → T-221 (lane C, after T-220):** a small "Hitboxes: On / Off" button bottom-left; it flips the same setting as M → Graphics → Hitbox visuals; hit detection is unchanged.
- **8:35 AM PST Dec 6 — stamina +15 % → T-222 (lane B, after its current sweep):** regen 6.1 → 7.015 /s (empty → full ≈ 14.3 s), holding V 30 → 34.5 /s.
- **8:41 AM PST Dec 6 — your tight-set request → T-223 (lane B, after T-222):** bots set you (not each other) tight to the net at your hitting height, about where your spiking hand is when you are against the net, never over; a Tune slider `SetCall.HumanNetDistance` lets you move it live.
- **8:58 AM PST Dec 6 — your court-spot lock → T-224 (lane C, after T-221):** the owner window's People tab gets a clickable court like your drawing (1 2 3 at the net, 4 5 6 back); a locked player lines up on that spot every rally and the bots rotate around him. Your 6 (back-right) is the serving spot.
- **8:58 AM PST Dec 6 — set box + stronger set → T-225 (lane B, with the stamina change):** Set box Depth 4.4 / Height 4.9 / Up 2.3 (your values); a full set at 45° from our baseline lands on their back middle (≈ 99 studs/s, was 63.5); taps unchanged.
- **8:58 AM PST Dec 6 — called-Quick over the net + ball at the top of your hitbox → added to T-223 (lane B).**
- **9:03 AM PST Dec 6 — your spike measurement → T-226 (lane B, after the set / stamina commit):** a level full spike from our baseline reaches 4 studs behind their baseline in 0.83 s. Estimated fit: less downward pull on spikes (spin 0.45 → about 0) and full power 140 → about 223 studs/s; the coder fits the exact numbers and reports how net spikes and jump serves change.
- **9:13 AM PST Dec 6 — your two set timings → T-225 (lane B):** fit: a set rises ≈ 28° above a level look, the lift fading to none by 45°; full power ≈ 91 studs/s level → ≈ 99 at 45° (was 63.5). Physics unchanged; bots aim through the same rule.
- **DECIDED 9:18 AM PST Dec 6:** "yes any new information we find can overwrite old": newer measurements and picks replace older decisions on the same point (TASKS standing rule).
- **9:17 AM PST Dec 6 — your timings were at max jump height → T-225 refit:** lift ≈ 22° (not 28), full power ≈ 86 level → ≈ 94 at 45°.
- **9:21 AM PST Dec 6 — your receive timing → T-227 (lane B, with the set / stamina batch):** a full level receive from our baseline lands 2 behind their 10-ft line in 2.36 s: distance ≈ 83 (was 53), arc ≈ 39 studs high (was 16); the arc scales with power only. The spike fit (T-226) moved to coder C to keep both lanes busy.
- **9:24 AM PST Dec 6 — straight-down receive timing → T-227:** fits the same receive rule (height by power, distance by look): straight-down distance ≈ 18.3 (was 16.3).
- **9:27 AM PST Dec 6 — straight-up set timing (2.61 s) → T-225:** matches the set rule within 0.05 s; full power at 45° and up ≈ 93 studs/s.
- **9:33 AM PST Dec 6 — straight-up spike (5.24 s, full jump) → T-226:** the spike is close to the plain ball (much less drag and no extra pull) at ≈ 195–205 studs/s; fitted to both your spike timings.
- **11:46 AM PST Dec 6 — LANDED (B 7812585):** stamina +15 %, your set box, and the set lift fitted to your timings (rise 21.6° fading by 45°, full power 86 level / 95 at 45°+). Studio check in A's batch.
- **12:33 PM PST Dec 6 — LANDED (C d855ab0):** the court-spot lock: owner window → People → click a spot (1 2 3 at the net, 4 5 6 back; 6 serves). The bots treating you as your spot's role (never the setter) follows in T-228 (B).
- **1:31 PM PST Dec 6 — LANDED (B 96e85e5):** your receive timings: level full receive 83.3 studs, straight down 18.3, ~40 studs high, both timings within 0.05 s. Bots' first-ball side-out fell 11.5 points (passes are higher and slower now).
- **2:16 PM PST Dec 6 — LANDED:** (C 9404834) your spike timings: full power 194 studs/s, near-plain ball (drag 0.24, a hair lighter than gravity); level from our baseline 4 behind theirs in 0.83 s, straight up 5.24 s. Bots: kills +22.6, digs −20. (B a3a8397) tight sets to you at the top of your spike hitbox, never over the net; the called-Quick bug (40 of 95 went over) is fixed. The blue marker still shows the old spot until T-230.
- **2:41 PM PST Dec 6 — LANDED (B ddf0e37):** the court-spot lock is complete: the bots treat you as your spot's role (left outside, middle middle, right opposite), never the setter.
- **4:51 PM PST Dec 6 — LANDED (C a166c4f):** the blue call marker now sits where the set will actually come down (tight to the net), and moves if the setter re-aims.
- **2:05 AM PST Dec 7 — your charge timing → T-234 (lane B, next):** spike, set and receive all take 0.57 s to reach full charge (were 0.4 / 0.35 / 0.35). Jump charge (0.5 s) unchanged until you time it.
- **2:10 AM PST Dec 7 — your jump timings → T-235 (lane B, after the charge change):** standing full 1.00 s / running full 1.10 s in the air (today 0.93 / 0.98); the hang at the top gets longer, jump heights unchanged.
- **2:15 AM PST Dec 7 — your Quick → T-236 (C solver, then B):** every Quick (called or the bots' own) is set at full charge, aimed so it still reaches the top of your hitbox tight to the net and never goes over; if full charge can't make it, the most charge that can. Expect roughly 0.13–0.30 s from the setter's hands to you (0.53 s today): be in the air at or just before the set. "Called Quick → Medium" means the setter couldn't make a Quick to your spot under the old fixed-speed Quick and fell back; T-236 counts those before / after.
- **2:15 AM PST Dec 7 — calling with C at any moment → T-237 (lane C, next):** a call is accepted anytime in a match (their ball, serves, dead balls) and waits for your team's next set; it ends when that set is made or you call again.
- **2:18 AM PST Dec 7 — sets only need to reach you → T-238 (lane B, after the charge change):** every set to you (Quick, Medium, High) just has to get to your spot at the top of your hitbox; if you miss it and it carries over the net, that's on the hitter. Going over **before** your spot stays a bug. The setter stops stepping sets away from the net for this, so expect tighter sets and fewer "Called X → Y" fall-backs.
- **4:38 AM PST Dec 7 — LANDED:** (C e1d6828) calling a set with C works at any moment of a match (their ball, either serve, between rallies, after our set); the call waits for your team's next set and ends when that set is made or you call again. Only a back-row call in 6 v 6 is still refused. The bots re-plan the ball in the air only when the call can still change it.
- **6:04 AM PST Dec 7 — LANDED:** (B 4a7ddc8) a bot's set to you only has to reach your spot; carrying over after it is a hitter error, every tempo. In the tests every called set now goes as called (168 of 168; was 56 "Called Quick → …" fall-backs) and 210 of 216 sets go tight to the net (the 6 left are far-pin Quicks out of reach today; the full-power Quick may reach them).
- **7:59 AM PST Dec 7 — LANDED:** (B 8d6f777) your jump timings: a standing full jump is in the air 1.017 s, a running full jump 1.085 s (you measured 1.00 / 1.10; was 0.93 / 0.98); jump heights unchanged, the hang is longer. Bots: side-out +10.5, digs −12.8 per 100 (they follow the new jump).
- **9:49 AM PST Dec 7 — correction:** that landing is **not** your exact numbers (1.017 / 1.085 s vs your 1.00 / 1.10 s). With the same hang for both jumps and your measured heights (13 / 14.8), the two times can't both be right, so T-241 (B, first) gives the running jump its own hang and hits 1.000 / 1.100 s within 0.005 s.
- **9:51 AM PST Dec 7 — audit of all your measurements:** exact: the level full set (1.37 s), both spike timings (0.83 s, 5.24 s), stamina +15 %, the set box values. **Not exact:** the 45° full set lands in the right spot but takes 2.17 s (you: 2.07), the straight-up set 2.66 s (you: 2.61), the receives land in the right spots but both take 2.405 s (you: 2.36 level, 2.45 straight down), and the jump hang. The coders reported these gaps; I accepted them inside tolerances I set and didn't flag them to you. T-241 + T-242 (B, first) make each one exact (within 0.005 s).
- **11:03 AM PST Dec 7 — LANDED:** (B fba2b94) your charge timing: spike, set and receive all take 0.57 s to reach full charge. Bots now hit at or before the top of their jump, so their spikes go 70–97 % of full speed; in bot matches side-out 91 → 65 per 100, digs 14 → 44. Letting bots wait in the hang for a full spike is built but off (it helped only 7 of 378 times).
- **1:11 PM PST Dec 7 — LANDED:** (B f78c7be) your jump hang, exact: standing full jump 1.000 s, running full jump 1.100 s in the air (the running jump has its own float), your heights 13 / 14.8 unchanged.
- **4:19 PM PST Dec 7 — LANDED:** (B b6d0e63) your set and receive timings, exact: full 45° jump set on their back middle in 2.070 s, straight-up standing set 2.610 s, full receive level 2.360 s and straight down 2.450 s (the arc now depends on where you look), every landing spot as you measured; the level set and both spikes unchanged. Every measurement you have given is now matched exactly.
- **5:56 PM PST Dec 7 — DECIDED (your picks):** set touch: leave it; receive looking up: arcs like looking down (**to test later:** a full receive looking up, does it arc like looking down?); spike wind-up + tuck: follow your SPIKED clip (the only exception to the 12°-a-frame rule); receive tilt: you left it to me → 12° (it angles the platform at the ball, see `coord/coder/captures/t208-reshoot-grid.jpg`), and the new receive gets switched on next by Coder A.
- **6:51 PM PST Dec 7 — LANDED:** (B 6e57051) every Quick is a full-power set: called Quicks never fall back to a slower set any more (0 fall-backs, was 16 in the test scenes), and a Quick reaches the top of your hitbox ≈ 0.05–0.19 s after the setter touches it, so be in the air as the set happens.
- **8:50 PM PST Dec 7 — LANDED:** (A 3fe8c94, CI green) your receive pick: the rigid platform (hands joined, legs and trunk move it), one step-close on a one-step side ball, and the side tilt (TiltSide 12). Side balls now meet the forearms (0.65–0.90 studs from their middle, was 1.4–2.0); high side balls are still ≈ 2 studs off (next pass). Pull and play to see it.
- **4:18 AM PST Dec 8 — LANDED:** (B d6c2b35, CI green) your hitbox + timings: receive box 0.55 forward / 0.95 up / 3.9 thick, jump charges full in **0.33 s**, receive / set / spike windows **0.85 s**, holding receive no longer slows you (sprinting while receiving comes with C's T-247 part C). Your receive timings stay exact (2.36 / 2.45 s). **Before you test in Studio: delete the 11,710-byte `FxMath` under ReplicatedStorage › Shared (keep the 13,794-byte one), or every spike errors.**
- [ ] **Your pick, no rush (A-252, from your new receive box):** a bump you press *early* on a dropping ball now fires where the ball enters the top of the box, about 3.5 studs above your forearms, so the timing grade says **EARLY** every time (it was PERFECT on the old thin box). It's feedback only: the callout, ring colour and sound; the ball and the touch are unchanged. (a) **keep** it (an honest "you touched it high"), or (b) grade an early-pressed bump by where the ball would meet your forearms. Reply "a" or "b". Until then: (a).
- **7:59 PM PST Dec 7 — your set-aim bug → T-243 (Coder C, first):** a set or a bump you release early will go where you were looking at the release, even if you look away before the ball reaches your hitbox; the spike still aims where you look at contact (your 8:00 PM call).
- **8:55 AM PST Dec 7 — your progress-tracking research → `docs/research/library/CODER_OBSERVABILITY.md` + T-240 (lane C):** each coder's loop will publish a live status (working on what step, since when, how far, or why it stopped: usage limit until X, stuck test, crash) to a `status` branch the Architect reads every check-in; you get a push only when a lane really needs you. Today's "C is silent" was a false alarm: C committed at 6:18 and pushed at 8:47. Nothing for you to do until T-240 asks for a one-time loop restart on the PC.
- **9:20 AM PST Dec 7 — first findings on your PC (T-240 part 0, C):** in the last 7 days **53 test runs and sweeps were cut off at a hidden 10-minute limit** of Claude Code's headless mode (31 full test runs, 6 sweeps), each costing a re-run: a big part of why coders looked slow or stuck. C's next commit raises the limit for every coder's next iteration (no restart needed). Also: the coder watchdog hasn't been running since Dec 5 06:16. Leave it off for now (it would cut B's long sweeps); T-240 brings it back fixed.
- [ ] (R-231 / Coder A, 10:43 PM PST Dec 7) **FYI, sorry:** while you had the hitbox editor open in Play (~10:00 PM), one of my test runs went
  into your session: it moved your character to (0, 3, -56) and pressed Sprint + Jump for about 2 s. Your character was anchored by the editor,
  so it didn't actually move. I stopped as soon as I saw your console lines, and your Tune edits weren't touched. **When you're done in Studio,
  leave it in Edit** and lane A will run the owed live checks (R-231's charge sole, T-212's split step).
- [ ] (T-211 / A-205 / Coder A, 1:50 AM PST Dec 8) **Your pick, when you're back (no rush):** the floater serve's elbow straightens
  110 degrees in one 60 fps frame (the snap you picked for impact). Picture: `coord/coder/captures/t211-a205-serve-elbow-1f-vs-2f.jpg`
  (top row = today, 1 frame; bottom row = a 2-frame version, 83 + 27 degrees; frames 0 / 1 / 2 / 3 / 4 at 60 fps, seen from the hitting
  side). The hand reaches the ball at the same time in both. Reply "1 frame" (keep) or "2 frames". The other T-211 before / after
  pictures (serve, toss, jump toss, spike cock + contact, feint) are next to it, `t211-*.jpg`, top row = now, bottom = before.
- [ ] (Coder A, 2:20 AM PST Dec 8) **Before you play-test in Studio: the stale `FxMath` twin now breaks spike effects.** Every spike in Play
  throws `SpikeFx:430` / `SpikeFx:624` "attempt to call a nil value", because Play loads the old 11,710-byte `ReplicatedStorage.Shared.FxMath`
  (the Dec 5 item above). Delete the 11,710-byte `FxMath` in the Explorer (keep the 13,794-byte one), and don't save the place with both.
- [ ] (Coder C, 6:1x AM PST Dec 8, T-240 part 2) **Two checks the auto-mode classifier would not let C run, plus one trust prompt.** (1) The loop dry runs: `powershell -File tools\coder-loop.ps1 -Lane C -DryRun -FakeClaude 20 -FakeKind hung -MaxIter 1` (also `long`, `retry`, `usage`, `crash`, `idle`). Each should print one `-> lane_live: C-dry …` line and the matching result. (2) The hook cost run: scratch projects with their own `.claude/settings.json`. Either run them yourself or say "allow it" and C will. (3) C's stream says `Ignoring 32 permissions.allow entries … this workspace has not been trusted`: open Claude Code once in `C:\NET\project-net-c` and accept the trust dialog, so lane C's allow list applies.
- [ ] (Coder A, 7:5x AM PST Dec 8, Studio sync) **Studio's Rojo plugin dropped again: please click Rojo → Connect in Studio (test spike).**
  Studio still has the code from ~6 AM (no `TcEaseGain`, `Stamina.RechargePerSecond` still 34.5, so C's T-253 part C isn't in Studio either);
  `rojo serve` itself is up (watchdog ok). The auto-mode permission check refused `tools/rojo_click.ps1` (the reconnect click), so A parked
  the Studio rows (the A-231 (a) re-measure on the T-244 box, the T-244 / T-246 / T-249 checks) and did offline work. Your own play-tests
  in Studio are on the ~6 AM code until you reconnect.
- [ ] (Architect, 12:0x PM PST Dec 8, T-256) **When you're at the PC: copy the bought VFX Designer skill so lane A can use it.**
  Unzip `VFX-Designer-v2.2.zip` and copy its `vfx-designer` folder to `%USERPROFILE%\.claude\skills\vfx-designer` (not into the repo).
  Lane A then films each hit with its tools (T-256 part A item 2). The analysis is in `docs/art/vfx/VFX_DESIGNER_ANALYSIS.md`.
- [ ] (Architect, 1:4x PM PST Dec 8, T-256) **VFX: the tuned skill + what only you can unblock** (full list in the chat, most-blocking first):
  1. At the PC: Studio (test spike) Command Bar: `for _,c in game.ReplicatedStorage.Shared:GetChildren() do if c.Name=="FxMath" then print(#c.Source) if #c.Source<12500 then c:Destroy() end end end`, then Plugins → Rojo → Connect, Ctrl+S (never publish).
  2. At the PC: in each of `C:\NET\project-net`, `-b`, `-c` run `claude` once and accept "trust this folder" (lane C logs "Ignoring 32 permissions.allow entries … not been trusted"), then `/exit`.
  3. Install the tuned skill from the chat's `VFX-Designer-NET.zip` to `%USERPROFILE%\.claude\skills\vfx-designer` (not the repo), plus Python 3.12, Node LTS, ffmpeg (`winget install Python.Python.3.12 OpenJS.NodeJS.LTS Gyan.FFmpeg`), then `python -m pip install numpy pillow opencv-python scipy windows-capture`; `python <skill>\scripts\tools\mediakit.py` prints the encoder it found.
  4. Reference clips (4–8 s, 720p60, each < 10 MB) of each touch from SPIKED / Volleyball Legends play into a Drive folder "NET VFX reference" shared with ardajoihn@gmail.com (reference only; never in the repo).
  5. Paint the 8 prompts in the skill's `references/prompts/net-volleyball-prompts.md` with ChatGPT image (or Gemini) and share the PNGs the same way.
- [x] (human, 4:3x–4:5x PM PST Dec 8, with the Architect) **DONE:** (1) the three coder folders trusted (`claude` → "trust this folder" in C:\NET\project-net, -b, -c), so lane permission allow-lists now load; (2) `autoMode` in `C:\Users\Ahmet\.claude\settings.json` (with `$defaults`): a Project NET environment line + allow lines for `tools/rojo_click.ps1`, Studio-MCP instance edits / deletes asked for in HUMAN.md / TASKS (never publishing), the vfx-designer skill scripts, and `coder-loop.ps1 -DryRun` (confirmed with `claude auto-mode config`); (3) Studio: only one `Shared.FxMath` left (17,697 bytes; the 11,710-byte twin is gone), **Rojo connected**, saved (not published).
- [x] (human, 5:0x PM PST Dec 8) **The tuned vfx-designer skill is installed** at `%USERPROFILE%\.claude\skills\vfx-designer`: Python 3.14 + numpy (<2.5, for numba) + opencv ≥ 4.10 + scipy + windows-capture; Node 24; ffmpeg 9.1 at `C:\ffmpeg\ffmpeg-9.1-essentials_build\bin` (on the user PATH). `mediakit.py`: encoder **h264_nvenc** (NVIDIA), font Bahnschrift. `studio.mjs studios` lists two Studios: **test spike** (b9dcefcb…, placeId 88471203703459) and an unnamed one (cc14e472…, likely a start page) — use `STUDIO_NAME="test spike"`.
- [ ] (Architect, 6:2x PM PST Dec 8, T-261) **Listen when you can (about 3 min): SFX pass 2**, the new volleyball sounds built from the bought SFX skill's method with CC0 recordings. In `docs/art/sfx/pass2/reels/`: `reel_A_contact.ogg` (receive / dig / set / spike / block / serve: old then new per event), `reel_B_floor_net_whoosh_ui.ogg`, `reel_C_whistle_crowd.ogg`; each has a `_phone300.ogg` copy that sounds like a phone speaker. The cue sheets (`.txt`) say what plays when. Per section say "keep", "punchier" or "softer". The whistle and crowd are still synth: the CC0 recordings to fetch are listed in `pass2/README.md`.
- [ ] (Coder A, ~10 PM PST Dec 8, T-256 A item 2 film loop) **I left Studio alone after my Play stopped** (your key / mouse presses showed
  up as "press dropped … by locked" just before, so I assumed it was you). The input lock went with that Play. The console also showed
  `[Rojo-Warn] Disconnected`: if Rojo doesn't show Connected in Edit, please click Rojo → Connect. When you're done, leave Studio in
  Edit and lane A films the touch effects (bots rally first, then own touches once C's FxStage lands).
- [ ] (Coder A, ~9:45 PM PST Dec 8, T-256 A item 2) **VFX clips to watch (about 2 min):** `coord/coder/captures/film/2026-12-08/` (README has a one-line verdict each). These are bots' touches as others see them, ~10 fps (the Studio recorder's limit); the 60 fps own-view takes come with C's FxStage. Studio is back in Edit, the input lock is off.
- [ ] (Architect, 10:1x PM PST Dec 8, no rush) Coder A's "Rojo Disconnected" line above is already resolved (A's later film passes ran on a synced Studio). Nothing to click. **When you're back:** Coder A's VFX clips are in `coord/coder/captures/film/2026-12-08/` (README has one verdict per clip). The film turned up two effects that never drew: the jump take-off swirl (it was under the floor) and the stuff-block look. Both fixes are queued for Coder C (A-268 / A-269). The spike-burst direction fix is queued too (A-270).
- [ ] (Coder A, ~12:40 AM PST Dec 9, R-239, 30 seconds, no rush) **Studio → test spike → Explorer → Workspace → Properties → PhysicsSteppingMethod → Fixed, then File → Save (never publish).** The repo now pins it (`default.project.json`), but scripts and the Rojo plugin can't read or write this property, so the open place keeps whatever it has. Why: the jump's launch fix assumes the character is stepped at 240 Hz; under Adaptive the engine may step it at 120 / 60 Hz and full jumps come out 0.10 / 0.31 studs short. If it was already Fixed, a one-word note here ("was Fixed") helps.
- [ ] (Architect, 1:5x AM PST Dec 9, for the morning, no rush) **Your N13 spike is in the pipeline (T-270):** lane A uploads its textures, Coder C builds it into the real game, lane A films it from all four angles for you. Three small things only you can do: (1) attach the prototype files from `C:\Users\Ahmet\.claude\skills\vfx-designer\work\spike2\` (`cues\N13.luau`, `fx_spike.luau`, `patch_n13.py`) in the Architect chat so C can port it exactly; (2) when Studio asks lane A for permission to bring test spike to the front (for 60 fps filming) or to upload from `OneDrive\Documents\vfx-handoff\spike-2026-12-09\textures`, allow it; (3) Discord bot setup step 2 (invite the bot) when you want it.
- [ ] (Coder A, ~2:00 AM PST Dec 9, T-270, 1 minute, no rush) **Approve one upload folder so lane A can upload your 6 N13 textures:** Studio → Assistant Settings → MCP Permissions → approved upload directories → add `C:\Users\Ahmet\OneDrive\Documents\vfx-handoff\spike-2026-12-09\textures`. Studio refused the upload from there ("not inside a directory approved for uploads") and the textures must not be copied into the repo, so `dots`, `impact_stars`, `shock_rings`, `shockwave`, `spark_streaks` and `wind_streaks_up` wait for this. The beam strip is uploaded (83157539761817) and receive_stroke already had an id (81568498982668), so C can start the port meanwhile.
- [ ] (Architect, 5:1x AM PST Dec 9 scheduled run, no rush, for your vfx-designer skill) **Your N13 spike is in the game (T-270 slice 2) and Coder A filmed it:** `coord/coder/captures/film/2026-12-09/pass7/` (README: one verdict per strip). The core, the star, the head-on burst and "the same for every viewer" pass. One thing looked wrong from the hitter's own camera: the dark ink covered the hit. Cause: your handoff's `spec.json` merged the "7 big tongues + 9 flecks" into one row of 16 at the tongue size, so the game drew 16 big tongues. Coder C splits them (A-279) and A re-films. For the skill's next version: the export should keep each group with its own count and size. If you attach the prototype files from the 1:5x AM line, the fleck size comes from them instead of my one-third guess.
- [ ] (Coder A, ~5:50 AM PST Dec 9, R-247, no rush) **Drive C: is full (3.3 GB free of 931 GB).** Studio's video capture now refuses to record (`NoSpaceOnDevice`), so the real-time trail clips are on hold. Free some space when you can (Roblox's own `AppData\Local\Roblox\tmp-capture-storage` is only 149 MB, so the bulk is elsewhere). Nothing was deleted by the coder.
- [ ] (Architect, 10:5x AM PST Dec 9, T-271) **When you're home: install skill v2.4 (the zip in the chat, `VFX-Designer-NET-v2.4.zip`; it replaces v2.3, which you can skip) and do its one-time setup.** Also replace the Discord bot's files with `NET-VFX-Discord-bot-v2.zip` (keep your `.env`). **Fastest (2:xx PM Dec 9):** download the 2 zips + `setup-home.ps1` + `env-template.txt` from the chat into `Documents\vfx-setup` on the PC, rename the template to `.env` and fill it in (token, IDs, API key), then run `powershell -ExecutionPolicy Bypass -File "$([Environment]::GetFolderPath('MyDocuments'))\vfx-setup\setup-home.ps1"`: it installs the skill and the bot, checks everything and prints what's left. It replaces v2.2 (if v2.2 isn't installed yet, skip it and install v2.3 directly). The install commands are in the chat and keep your `work` folder. One-time setup, all on the PC:
  1. Make the folder `C:\NET\vfx-staging`, then Studio → Assistant settings → MCP Permissions → upload directories → add it (lane A's texture uploads go through it; nothing in it ever goes into git).
  2. Allow lane A the focus raise, `rec.py` and the four new tools (`net_preflight.py`, `net_upload.py`, `flashcheck.py`, `net_report.py`) in its auto-mode allow lines (lane A's preflight lists the exact lines it still needs here).
  3. In test spike: File → Save to File As → `C:\NET\vfx-lab\test-spike-base.rbxl` (the lab copies its lighting from this file; nothing is changed in test spike).
  4. Keep 20 GB or more free on C: (60 fps films).
  5. Still open from before: Workspace → `PhysicsSteppingMethod` = Fixed in test spike, then save.
- [ ] (Architect, 5:1x PM PST Dec 9, T-270 / T-271 uploads) **Studio's MCP upload-folder setting needs a place saved to Roblox** ("save to Roblox to edit MCP permissions"); `ProjectNET.rbxl` is a local file, so it can't hold it. When lane A next needs to upload (the 6 N13 library textures), approve `C:\NET\vfx-staging` from a cloud place instead (e.g. open **test spike**, Assistant settings -> MCP Permissions -> upload directories -> add it, close it without saving), or tell the Architect if it must be ProjectNET itself (that would mean saving it to Roblox: your call; it stays private, nothing is published publicly). Lane A: say in STATUS-A which place the upload ran from.

- (Architect, 6:1x PM PST Dec 9, FYI, no action, A-287) Lane A may make **one** change to your installed vfx-designer skill: `netfilm.py --game` only accepts a place named `test spike`, and the lanes now play `ProjectNET.rbxl`, so A adds `ProjectNET` to its `GAME_PLACE` line (the original is kept as `netfilm.py.bak-t274` next to it; the diff goes in STATUS-A). Nothing else in the skill or the bot changes. Skill v2.5 will carry it, so a newer zip won't lose it. To undo it, in PowerShell: `Get-ChildItem "$env:USERPROFILE\.claude\skills\vfx-designer" -Recurse -Filter netfilm.py.bak-t274 | ForEach-Object { Copy-Item $_.FullName ($_.FullName -replace '\.bak-t274$','') -Force }`
