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
> **ARCHIVE (2:45 PM PST Nov 30, human-approved speed-up, T-123):** finished tasks (ACCEPTED / CANCELLED, nothing owed) and the old dated
> order lines moved **verbatim** to `coord/architect/archive/TASKS-done.md`. Don't read the archive whole: `grep -n "### T-0xx"` it when a task
> or review cites one that isn't here.
> **THE BALL'S REAL MOVEMENT NEVER CHANGES (human 3:15 PM PST Dec 5: "whatever you do make sure it doesn't affect how the ball moves logistically"; then "keep both").** Receive-contact and feel work (T-202, T-203, T-198, T-188, T-189) may not change the ball's real path, speed, spin, landing point, the hitbox, the touch timing, the grades' effect or anything the server or sim computes. Allowed and kept by the human: only **where the ball is drawn**, (1) the ≤ 0.5-stud nudge onto the forearms around contact, decaying back onto the real path within ~0.1 s, and (2) the behind-real-time draw near a remote receiver (A-195), never inside our own reach. Every such commit: run `default_hash` (the current default hash (5afd20dc since 10:16 PM) must not move; "unchanged by reasoning" is not enough for these tasks) and keep a row that the drawn ball is back on the real path before its next bounce or touch, with the same landing point.
> **REAL TECHNIQUE FIRST (human 7:35 PM PST Dec 5: "always prioritize real technique … the arms look like its grabbing the ball, the hands are supposed to be together and you are meant to do a deep lean to get under the ball while keeping ur arms like a platform").** Every animation copies real volleyball technique (sources in `docs/research/library/SIDE_RECEIVE.md` and its reports). Where an earlier pose pick differs from real technique, follow the technique and flag it to the human. The forearm platform is one rigid unit at every frame: hands joined, elbows straight; the legs and trunk move it, never one arm.
> **JOINT LIMITS ARE A SUGGESTION (human 8:40 PM + 9:00 PM PST Dec 5: "yea the joint limit is mainly a suggestion but for more impact / better game feel go ahead and bypass it, apply this to all animations").** Every animation may pass the §8 limits wherever it adds impact or looks better (T-214 widens the clamp for all). Never: elbows or knees bending the wrong way, limbs through the body, arms that read as backwards, or a joint snapping more than 12° a frame. **One exception (human 5:55 PM Dec 7, "Follow the spiked clip", A-243):** the spike's wind-up and its tuck after contact (T-078's 2-frame tuck) keep their authored speed; nothing else.
> **REAL-CLIENT INPUT CHECK (8:2x AM PST Dec 8, after T-245: the C wheel passed every row and Studio Play, then failed in the published game).** Why it slipped: T-136's rows and A's Studio check drove the wheel through the debug bridge's `move` / InputInject, which **inject mouse deltas directly**, so the real mouse path (a free cursor gives no delta in the Roblox player) was never exercised; Studio Play Solo also differs from the published client. **Rule:** any task that reads the mouse, keyboard, camera or a GUI is done only after (1) a row that drives the **same event the real input fires** (not a bridge that skips it), and (2) a check in the **real Roblox client** (the published place or Team Test), **shift lock on and off, no button held**, by A or the human, named in STATUS. **And:** a bug the human reports from play goes to the top of the owning lane at once (not to the back of its queue).
> **VFX IS JUDGED MOVING, NEVER AS STILLS (human 2:5x–3:1x PM PST Dec 8: "i also shouldnt have to have told you whether or not its animated or just printed pngs create a workflow that prevents this"; "yea thats cool as long as it doesnt effect quality").** No VFX texture or effect is shown to the human, handed to a lane, or accepted until it has (1) a motion spec (`<sheet>.motion.json` or the pass's `motion.json`), (2) the moving preview from `docs/skills/vfx-flipbook/scripts/motion_preview.py` (real time + 4× slow, over our court, with the ball) and (3) one line saying how it moves ("flipbook N drawings", "single drawing moved by the emitter: …", or both). `check_motion.py` FAILs a sheet with no spec and WARNs "reads as a sticker" when the only motion is uniform scale / fade / whole-quad spin; a sticker WARN is fixed (a flipbook or real emitter motion) or ruled on by the Architect, never shipped silently. Lane A's Studio strips are the in-game twin of the preview. This adds a check only; it never lowers the art bar.
> **VFX "DONE" = SEEN IN THE REAL GAME (human 8:5x PM PST Dec 8: "so we were working on the vfx before everything was even done?").** Offline previews (motion_preview GIFs) are for the Architect's art checks only. A VFX task, slice or Config change is **code ACCEPTED** on green CI, but it is **DONE** only when lane A's film loop (the tuned vfx-designer skill in test spike: every affected touch filmed own + remote at 60 fps, `qa.py net` gates pass, clips committed under `docs/art/vfx/film/`) has run on that commit **and the human has seen the clips**. Lane A films within its next iteration after any C VFX commit; a VFX slice waits for its film before the next VFX slice is handed out, unless the human says otherwise.
> **NO HEALTH LIMITS (human 1:2x PM PST Dec 9: "you can remove health limitations this isnt a public game nor will it ever be a public game it will stay private forever, remove all limitations for health concerns"; binding, overrides every older flash-safety line):** no design, gate, tool or game limit exists for health reasons any more: no flash-rate / flash-area cap, no saturated-red ban, no global flash limiter, no "receiver's lens" fade required for safety. Flash numbers may still be MEASURED and reported (information, never a fail). The player settings (Impact / Flash / Screen effects, Reduce flashing, Reduce Motion) stay as personal options a player may switch on; defaults = full effects. A look's own fades that the human approved (e.g. N13's near-camera fade) stay: they are part of the look (1:1). Code change: **T-272**.
> **VFX INTENSITY AND VIEWERS (human 9:3x–9:4x PM PST Dec 8, binding for new VFX work):** "for this spike vfx i dont care about minimizing the impact for the sake of not covering hte ball or keeping it smaller i want maximum effort put into this dont limit yourself, you should only limit yourself if i mention it during the interview, remember that effect intensity isnt supposed to always be minimal"; and "no louder own view the effect looks the same regardless". So for new VFX: size, ball cover, duration and the others-see-smaller scaling are **defaults he sets in the look-dev interview, not limits**; every viewer sees the same effect unless he says otherwise. Kept as hard rules: the player opt-outs (Reduce Motion, Flash / Impact / Screen effects) as player choices, cosmetic only, pooled code (flash safety was removed by NO HEALTH LIMITS above, 1:2x PM Dec 9). The next spike is designed by the human in look-dev (tuned vfx-designer v2, place `vfx-compare`) and handed to the Architect as a `vfx-handoff` folder; the Architect turns it into C tasks. Existing rows that pin the old limits (R1 ball-front geometry, R3 others ×0.6) are changed by those tasks, not before. Also from his look-dev Studio test: a ring emitter aimed exactly straight up drew nothing (2° off vertical fixed it): check the game's floor ring when filming.
> **VFX GEOMETRY RULES (human 1:22 / 1:30 AM PST Dec 9, binding for every VFX):** (1) "make it a rule that the effects are always squared with the direction the ball is hit in and the angles are perfect i shouldnt have had to tell you it was off": every part with an axis is built around the ball's out direction `d` (the path tangent at later beats), no tilt unless he asks; checked from a camera ON the ball's path looking back up it (every ring / swirl reads as a circle centred on the flight line). (2) "make it anothe rule all parts of the vfx should be visible from all angles": no layer may vanish, or become a dot or a line, from own, side 10 / 30 / 60, top, or head-on (the receiver's view); flat parts get depth or a camera-facing twin, long parts a camera-facing head, aimed sprites go radial head-on. Every VFX film includes a head-on view and a part x view table; any miss is a bug. (Was: anything riding the ball fades near a camera it flies at, for flash safety; removed by NO HEALTH LIMITS, 1:2x PM Dec 9: a fade is now a look choice.)
> **VFX TIMING AND DEPTH RULES (human ~8:3x PM PST Dec 9, binding for every VFX):** (3) "some parts lifespan is longer and its weird"; refined minutes later: "it dissappears at the same rate it was created instead of all at once so the part closest to the player where the contact point was dissipates and the rest follow": every part has the SAME life after its own birth, so the effect erodes in the order it was built, from the contact outward, the dissolve front travelling at the ball's speed behind the ball; no straggler, nothing fading all at once (was: one shared final window, replaced; overrides the old "one layer outlives the rest"). (4) "any flat png image shouldnt exist all parts of the effect should have depth and appear 3d": no painted sheet stands alone as a flat card; every part has real depth (stacked depth layers with parallax, crossed planes, camera-facing pieces / particles in a 3D volume, curved camera-facing Beams) and never collapses into a sheet or line edge-on. Also: every curve is a curved Beam (CurveSize), never boxes or straight chords. (5) "all the vfx shouldnt just appear it should follow the path of the ball and get created as the ball travels": contact parts start at f0 at the hand; every part along the ball's path (rings, shapes, beam, spiral, trail, sparks) is born only when the ball reaches it, at exactly the ball's speed on its real path (ctx.pathAt); nothing is drawn ahead of the ball. In the skill (v2.4 SKILL.md §2.7b-d).
> **VFX RULES REVISED (human ~10 PM PST Dec 9, after outside expert feedback; replaces the older wording where they differ):** (a) **Intensity = a per-touch budget, not "fill everything":** spike 1.0, block / serve 0.75, receive / set / dive 0.35-0.5; "max" means the biggest touch stays readable. (b) **Readable from the 3 film cameras** (own, side30, floor), not an arbitrary 360° orbit; a thin edge for 1-2 frames is fine; no extra billboards just to cover angles. (c) **Spirals, rings, cones and shells are MESHES** (Blender, uploaded); Beams for trails, lines and fast dynamic arcs whose endpoints move mid-flight. (d) **The 33 ms drawing minimum stays a default, but 1-frame (16.7 ms) contact pops are automatic.** (e) **"No flat images" = no exposed card edges and no camera-facing sprites used as rings, cones or ground shockwaves** (a lint fails them); flipbooks are right for smoke, fire licks and the burst. (f) **Impact vs wake:** the impact is a one-shot punch-and-clear; the wake is spawned by distance travelled along the ball's path and dies contact-outward. Plus: a layer budget (about 5 roles: anchor, shot-axis form, secondary chunks, flight wake, decay; adding one means merging or removing one); redos edit the PLAN and rebuild from it, never patch the last take (at most 2 tweak passes); value separation (dark ink / smoke behind, saturated mid, a small hot core); asymmetric timing (1-2 frame hit, 3-5 frame expansion, long uneven tail). Roadmap: FxKit mesh support first, proven with 3 hand-made placeholder meshes, BEFORE any Blender automation.
> **VFX 1:1 RULE (human 10:0x AM PST Dec 9: "can we make that a rule to copy effects 1 to 1"; binding for every look-dev handoff):** an effect the human approved in look-dev is ported **1:1**: transliterate the prototype code (the handoff's `prototype/` folder) section by section, the same property values, curves, counts, placements, textures and timing (seconds since contact); only plumbing may change (pooling, asset ids instead of local paths, numbers living in Config). The whole prototype is ported before anything is shown to the human; no partial looks, no reinterpretation, no "improvements". **Code parity, not just look parity (human 10:1x AM: "I know two spikes will never look the same but I mean the code is 1 to 1 always"):** every property, value, curve keypoint, count, colour, texture and timing in the prototype appears unchanged in the port. C ships a mapping table (`docs`-side request → STATUS: prototype line → port file:line / Config key, value = value) plus a check (`tools/vfx_parity_code`, C's lane) that extracts every literal assignment from the prototype and from the port / Config and fails on any unmatched or changed value. Random ranges are copied as ranges (the randomness itself is the only thing allowed to differ run to run). **"1:1" means EVERYTHING (human 10:1x AM: "everything layers code vfx the whole nine yards"):** the same layers (count, names, kinds: emitter / beam / part / light), the same layering and draw order (ZOffset, Transparency, LightEmission / LightInfluence, Orientation, which layer sits in front), the same textures (the uploaded image's pixels = the prototype's PNG, checked by sha256 / read-back), the same sequences and curves, the same timing and beats on the same clock, the same attachments / placement / axes, and the same **effective** property values: properties the prototype left at Roblox defaults must hold those defaults in the game's pooled instances too (a pool template's own defaults may not leak in). **Runtime property parity (A, Studio):** snapshot every instance the prototype creates and every pooled instance the game uses for the effect (all properties, at f0, f6, f12, f24, deterministic switch on) and diff them: any property that differs (other than names, parents, pooling bookkeeping) fails the port. It is DONE only when the code check passes AND the parity diff passes (deterministic switch on in both, same place / spike / camera / frames: mask IoU ≥ 0.9, centroid and extents ≤ 2 px at 1080p, colour distance ≤ 0.20, f0–f24) from every filmed view, and the human has seen the side by side. Any deviation the engine forces is a written question to the human with the reason, before it ships. The only standing exceptions are the ones he set himself: the player opt-outs (Reduce Motion, effects toggles) and the phone / low-quality fallback (the flash-safety floor was removed, NO HEALTH LIMITS, 1:2x PM Dec 9).
> **NO DEAD-MAN SWITCH, NO KILL SWITCH, EVER (human 9:43 AM PST Dec 7).** No tool, watchdog, hook or setting of ours kills, aborts or times out a coder's claude call or anything it runs, and nothing acts or alerts automatically because a heartbeat went missing. Monitoring observes and reports (A-236). Restarting a loop whose process is already gone is allowed; the human's own STOP file / Ctrl+C stay his.
> **MAXIMUM UPTIME: BALANCE THE LANES (human 9:20 PM PST Dec 5: "always optimize workload between agents, if we know that one agent will be dry after their tasks are complete auto distrubute other tasks in queue to them to ensure maximum uptime on all agents").** At every check-in the Architect projects each lane's remaining hours; if a lane will be dry within ~2 h while another has > 4 h, the Architect moves or splits work to it (pure keys / helpers / rows → C or B; Studio, captures and BodyAnimator wiring stay A). **Any lane whose queue is empty takes the oldest unclaimed item in the SHARED POOL below, through CLAIMS, without waiting for the Architect.**
> **NEWER INFORMATION WINS (human 9:15 AM PST Dec 6: "yes any new information we find can overwrite old").** A newer human measurement, pick or research finding replaces an older decision, GDD line or task value on the same point. The Architect updates the GDD / task and notes "was …, replaced (date, source)"; coders follow the newest entry and ask in QUESTIONS only when two current entries disagree.
> **Standing human rules (kept from the old log):**
> **PERFECT BOTS (human 9:03 AM PST Nov 29: "dont tune down the bots for the sake of realism we are going for perfect ai bots"):** add **no** new handicap, deliberate error, noise or delay to make bots more human-like, and never lower a bot setting to match a 'realistic' number. The T-108 realism guard (A-087 / A-090) only checks that a **drill** measures the same situation a match has. It changes the drill, never the bots. Whether the existing floors at max difficulty go away: **answered 10:12 AM → T-116** (the limits switch off but stay on file; practice opponents at 100 % too; the player side is untouched).
> - **Territory for C (PROTOCOL "Third Coder", exception):** C owns two **new** modules, `src/shared/BotServe.luau` and `src/shared/TeamIntent.luau`, with their specs. In BotBrain, C may change only the bodies of `serveTask` / `jumpServePlan` so they call BotServe. C touches nothing else in BotBrain / BotTeam / BotDriver / MatchSim. B stays out of those two functions until T-102 is accepted. If C needs anything more in B's files, it leaves a hook and a note (STATUS + QUESTIONS).
> - **ABILITIES OUT EXCEPT STILLPOINT (human 9:42 / 9:46 PM: "i dont care about zone or any other abilities…"; "no stillpoint u can continue that i meant anything else like zone and other abilities"):** **Stillpoint is in scope**: bug fixes, the bots using it well, and tuning are all fine. The Zone and every other technique / ability are frozen as built. Nobody works on them; if a core change breaks one of their rows, use the smallest fix that keeps the old behaviour, or ask. T-108's BotParams **keeps** the `Bot.Stillpoint*` params and excludes `Zone*`.
> - **NO MENUS / UI / CURRENCY / SHOP (human 9:44 PM: "no menu no UI no yen no shop none of that"):** build no menus, currency, shop, inventory or codes. **Core-function HUD is in scope** (human 9:48 PM: "the set and stamina bars u can work on those, anything that has to do with the core functions of the game u can continue to work on"). T-096 part 2 gives the set charge a proper bar: either the existing charge bar labelled "Set", or its own if that reads better. Stamina-bar improvements are fine too. Existing debug / test tools stay. **Coder C:** BotParams keeps `Bot.StillpointThink*`; just make sure no `Zone*` param is tunable (a row).
> - **Quality bar unchanged:** same rows, mutation checks and sweeps as if B did them. Every bot change reports the 60 × set sweep vs the current default hash.
> **CURRENT ORDER (3:15 AM PST Dec 5; U2 trim: older check-in and order lines are in `coord/architect/archive/TASKS-log-nov30-to-dec5.md`, verbatim; grep it for a cited time or ID). Default hash **825e222e** (T-253 B slice 5, B 6865825, 5:1x PM Dec 8; was 243eb678, 5abd6ac; 125696e2, 0739529; bfbf7249, d6c2b35).**
> - **T-215 DONE** (A d7b05d50, ACCEPTED 1:05 AM Dec 6): our run is off, Roblox's Animate run plays; T-212's run items stay paused.
> - **A (10:4x PM live: NEXT after C lands T-275 = **T-275 A**: upload the 3 meshes from docs/art/vfx/fxkit/meshes, film MeshTest in vfx-lab, report the exit bar in MESHES.md §10). Earlier (7:1x PM PST Dec 9 scheduled run (03:1x Z Dec 10): **R-246 CLOSED** (8fe86b5e: your rows PASS at lag 0 / 0.1 / 0.2: the ball leaves on the first frame after the click, blend 1.13 / 0.95 / 0.59, correction 0.000; the reject row too) and your **N17 fix ACCEPTED** (`Config.Settings.Defaults.ReduceMotion` + the `ClientSettings.get` literal guard row; CI success 8fe86b5e). N17 → **R-260** (major, C: a throwing FX listener must never again unwind a gameplay call; it adds a Studio-only `FxErrorCount` you read at the end of each session once it lands). Order now: your claimed **film pass 9** (0ba77e6c; + A-282's Bloom A/B pair, T-271 item 2's list, R-254's rows, R-250's soft-float note; the own Look spike draws now, so this is the first film of it) → K5's joiner row + T-271 README §7 first-run list → R-248's lag-0.45 row → T-268 B3 slice 2; T-272's film row and R-260's `FxErrorCount` row once C lands them):** **Next:** **T-271 A (10:5x AM, skill v2.3: the commands are in T-271's A-283 status; once the human installs v2.3, the T-270 uploads go through `net_upload.py` and every game film through `netfilm.py --game`)** → ~~**item 0 slices 4 + 5**~~ (3ef7950, 609c48b; the diving row still owed once R-244 lands) → ~~**the FxStage floor camera check + R-243's rows**~~ (5ed0d0e8) → ~~**K3's rows**~~ (PASS c016ca3; the 2-client clock-step row joins T-202's strip) → ~~**R-245's three runs + R-244's diving row**~~ (PASS fc0caadd, 73e113eb) → ~~**R-249**'s toss rows~~ (PASS 0aa1ea74) → ~~**R-247**'s floor camera + post-contact re-film~~ (PASS 272d9580) → **item 0 slice 6 + T5's rows** (claimed 9858c907; T5 = B c430b5c9: at `IncomingReplicationLag` 0.1 / 0.2 jump, land, receive on the touchdown frame and 1–3 frames after: no `not_grounded`, `grounded=press` where the server copy was still up; lag-0 control; a mid-jump receive still refused) → ~~**film pass 8**~~ (b3e827b1: own f1 3.63 % vs bar 2.2, FAIL; star PASS) → **film pass 9** (A-281 landed a8be0cb2, CI green: go), with **A-282**'s template-Bloom A/B pair; the near-camera ink fade is ruled on pass 9's numbers → **R-246's rows** (38dc4746, CI green: go; the bar is in R-246) → **R-248**'s lag-0.45 reject row once landed → ~~**A-280**'s in-margin jump serve~~ (PASS cc5edfe7) → **R-251**'s dive rows again once B lands items 3–4 (the bar in R-251; record X / Z this time) → ~~**the real-time spike / jump-serve trail take**~~ (2ee29f6a; N14 → **R-253**, N15 no change) → ~~R-253's `floor` re-film~~ (PASS 84d5421a) → ~~**R-250**'s stuff + soft block take~~ (PASS 84d5421a; the soft float look owed in pass 9) → item 0 slice 6 (jump set, set call, wipe, a dig in the block window, bots 3 / 6; 144 fps and the 2-client rows stay owed to the human's real client). The **film loop** still re-runs after every C VFX commit (T-270 s2 … s6 next), ahead of the item-0 slices. **T-270 uploads FIRST** (8 Images: 1 from the repo, 6 library-derived from the human's PC handoff folder, never into the repo; ids in STATUS-A), then the film of C's port. **60 fps, not MCP video_capture (Architect 10:1x PM, from film passes 2–3: ~10 fps look clips only):** record the game window with the tuned skill's `rec.py` (ffmpeg gdigrab) with Studio in the FOREGROUND (a background Studio draws ~15 fps), check repeated frames per touch window and re-film; the human is installing the skill v2, whose `netfilm.py` does focus + banner + repeat check + re-film for the look-dev place: reuse its focus / repeat-check approach for test spike (netfilm refuses test spike by design). Clean plates (`--plate-seq`, effects off) make `qa.py net` valid. (**T-261 PARKED**: no sound work) **VFX FIRST (human 7:5x PM) / SKILL FIRST (human 9:0x PM):** **the film loop (T-256 A item 2) re-runs after every C VFX commit, ahead of anything below** (clips + one verdict line each in `coord/coder/captures/film/<date>/`, A-271; own takes by the court-spot + `BallDebugLaunch` + `InputInject` route until C's **T-269 FxStage** lands, then FxStage + `stepcap` + `qa.py net --plate-seq` gate takes). Takes owed: the take-off swirl + spike floor ring + Stillpoint floor ring after A-269; stuff + soft block after A-268; dive dust; jump / float serve; perfect receive / set; the burst re-shoot after T-265 C (A-270); T-267's ribbon / strokes when C lands them. Otherwise: ~~**T-268 lane A B1**~~ (code ACCEPTED b88fa76; the live Root readout at a 2–4 stud side receive rides the next Studio session) → ~~**R-239**~~ (CLOSED 419fe8c) → **item 0** (the published-conditions matrix, incl. R-239's live apex row + **T-268 T2's rows** (B efc95f6): at `IncomingReplicationLag` 0.2 and 0.25, a dig just before a net hit and a touch just before an antenna crossing → the `event undone (T-268 T2)` line and no point scored) → B3 / B5 / B7 / B8 / B6 → **A-260** (row 73 interpolated + the arrival bar) → the A-249 receive re-measure after **T-260** lands → T-202's 2-client strip (when the human is at the PC) → the T-249 Studio check → T-255 part A Studio checks → T-211 part A's remaining slices → the Bots6 reach re-measure (A-231 (a)) → **T-184 part A** → one batched Studio session (R-223 item 3's cost readout, T-198 part 2b pair, T-201 ring strip, T-188 part C rows, T-236's look) → T-181 part 4 + A-186 refit → T-188 part A Studio strip → T-182 part A. R-223 item 4 right after its readout.
> - **B (6:1x PM PST Dec 9 scheduled run: **T-260 per A-266 IN CODE** (603d1cef, CI success; flag 0, hash 80b02373 unchanged; read clean) but the sweep failed 2 of 3 margins → **A-286** answers Q-218. Order: your claimed **T-273** (69f9a76) → **R-251 item 6** (A's N16: a report stamped inside the lunge is carried along the dive's own path; Y = the dive root while diving) **+ item 7's report** (where `d.start` comes from) → **T-260 per A-286** → **T-259 part B** → the rest below):** ~~**T-263**~~ (human feel check owed; the two stale 0.57 comments, `BotBrain.luau:5065` / `HUDMath.luau:195`, ride the next lane-B src commit) → **T-268 lane B** (~~T3~~ → ~~**T2**~~ (code ACCEPTED efc95f6) → ~~**K2**~~ (code ACCEPTED 30e99a0) → ~~**R-241**~~ (CLOSED) → ~~**R-242**~~ (CLOSED 1763914a) → ~~**B2**~~ (code ACCEPTED 9c8acef) → ~~**K3**~~ (code ACCEPTED c172bae7) → ~~**R-245**~~ (IN CODE cd34b4b8; A's rows close it) → ~~**R-244**~~ (CLOSED cd34b4b8) → ~~**R-249**~~ (CLOSED fdcc83bf) → ~~**T5**~~ (code ACCEPTED c430b5c9; A's rows owed) → ~~**B4**~~ (code ACCEPTED 245f077c) → ~~**A-280**~~ (DONE 9d029231) → ~~**R-252**~~ (IN CODE e0c41454, CI green; A's row closes it) → ~~**R-251 items 3–4**~~ (IN CODE 94433793, reviewed clean; CI + A's item 0 re-run close it) → ~~**K5**~~ (code ACCEPTED 2e73506c, 12:1x PM Dec 9: `offRoster` + `preReason` first + both blocker lists; A's 2-client joiner row owed, item 0) → T4 ruling (after the human's `high-ping-touch` pick; + A-278's N4 hold in the same commit) → ~~T6~~ (code ACCEPTED 7f3c28ae); `docs/research/PUBLISHED_ONLY_AUDIT.md`) → **T-260 per A-286** (A-266's build IN CODE 603d1cef, flag 0, sweep failed → Q-218 → A-286: nearest-sweet candidate + press at the crossing, digs keep the fallback and leave the ≥ 80 % denominator, the aim diagnosis row first, `sweet` recorded; same sweep and margins; don't flip on a fail) → **T-259 part B** (C's part landed, e85a78d; **A-265**: a bot's air steering caps only the sideways share of its target, across its own facing, at `Movement.WalkSpeed`, the part along its facing unchanged; bots lean only while blocking; **`Bot.BlockGlide` stays 1**: the old "BlockGlide 0, no sideways air steering" was the withdrawn 5:4x reading; hash + table vs 825e222e) → T-253 B item 5's remaining report counts (STATUS-B a7a5329 lists them; vs 1cb2ec23) → T-255 B (+ **item 4**, the bots on the air lean, A-258) → **T-252** world scale (+ A-248 guard; T-242 re-fit at the new scale; + **A-272**: print apex time vs ChargeTime per jump kind × charge, then KILL or re-measure `Bot.DescentSpike`).
> - **C (10:4x PM live: NEXT = **T-275** (copy the mesh-layer FxKit + MeshTest byte for byte, Config.Anim.Fx.Meshes, FxStage plays a look by name; ahead of everything but T-272)). Earlier (7:1x PM PST Dec 9 scheduled run: **R-260 (major) FIRST after your claimed T-272** (A's N17 in 8fe86b5e: an undefined setting read inside `FxKitHost.viewer` threw through `Signal.Fire`'s re-raise and unwound the predicted pick and every own Look spike's path for ~22 h, CI green throughout; fix = pure `Isolate.wrap` + every externally called `ContactFeedback` method wrapped + a source row; spec in REVIEWS) → **R-256** → **R-257** → **R-258** → **R-259** (as before). **R-246 CLOSED** (A's rows PASS 8fe86b5e). FYI: `Config.Settings.Defaults.ReduceMotion` now exists (A, default false); T-257 builds its menu row and the `GuiService` read on that key):** **T-271 FxKit FIRST** (**6:1x PM Dec 9: items 2 + 4 code ACCEPTED, DONE after A's film**; **10:5x AM: the reference LANDED in `docs/art/vfx/fxkit/` → A-283 ruling in T-271: `FxKit.luau` and `Looks/Spike.luau` byte for byte, your 04c995ce skeleton retired, host wiring in `FxKit.new` opts; then item 2, then item 3 on `kit.setClock` / `kit.snapshot`**) → **T-272** (NO HEALTH LIMITS, human 1:2x PM: the global flash limiter goes, R-253's fade off by default; small, right after T-271 item 4) → **T-270 WHOLE-FILE PORT NOW** (human 9:5x AM: copy N13.luau line for line; every remaining section in one pass, above every other item) → ~~**A-275**~~ (code ACCEPTED 03e572da) → ~~**R-243**~~ (CLOSED) → ~~**T-270 port s2**~~ (code ACCEPTED f1ecd6b1) → ~~**R-247**~~ (CLOSED 70681456) → ~~**A-279**~~ (0744e76d; A films pass 8) → ~~**R-246**~~ (CLOSED 8fe86b5e, A's rows PASS) → ~~**A-281**~~ (code ACCEPTED a8be0cb2) → ~~**R-253**~~ (CLOSED, A PASS 84d5421a) → ~~**R-250**~~ (CLOSED, A PASS 84d5421a) → s3 → s4 → s5 → s6 (your 5554b28 plan; one commit each, A films each; each new layer gets its own Config key, never the spec snapshot's colliding `Look.Spike.ImpactBurst.*` lines; slice 1, the FxStage floor presets, code ACCEPTED 5554b28) → (**T-261 PARKED**: no sound work) **VFX FIRST (human 7:5x PM) / SKILL FIRST (human 9:0x PM):** ~~**T-269 slice 1**~~ (FxStage; code ACCEPTED, C da0a4f1, CI success; A films through it) → ~~**A-269**~~ (code ACCEPTED 9a764d9; A films) → ~~**A-268**~~ (code ACCEPTED 97a09c3; A films stuff + soft after A-274) → ~~**R-240**~~ (CLOSED, C 5fc57cb) → ~~**A-273**~~ (code ACCEPTED 6ad5f72; superseded by A-275 for the visible face; was: floor-flat `VelocityPerpendicular` layers with `Along = "Up"` emit DOWN, SpikeFx `place` + StillpointFx `play` + the pick ripple; pure row + mutant; A films) → ~~**A-274**~~ (code ACCEPTED b643849, filmed PASS d0f549d; was: FxStage `grade = "stuff"` for Block builds a path the real `blockOutcome` judges stuff; row + mutant) → **A-267** (receive `Puffs` 2 → 0 on perfect / good: still 2 in Config 1495 / 1505) + **R-238 item 2** (ink `RotSpeed` −90..90; row 20 re-pinned) → **T-265 C per A-270** (RotationSense 1, `Look.Spike.ImpactBurst.Rotation` {−14, −2}, screen angle only on FacingCamera quads) → **T-267** (A's ids: receive stroke **81568498982668**, air stroke **75094389459783**; ribbon body = BallTrail v3 133813451287636) → **T-266** (Stillpoint queued input) → **T-268 lane C** (~~**R-246**~~ (CLOSED) → **R-248** (minor) → F1 → F2 → T1 → K1 client → K4 with T-266 → F6 → F5 → F7 → K6) → **T-257** (Reduce Motion) → **T-255 part C** (remaining slices) → **T-243** → **T-247 part C** → **T-248** → T-240 parts 3 → 4 → the SHARED POOL → T-177. Each small fix is its own commit so A can film it.
> - **SHARED POOL (9:20 PM; any lane with an empty queue claims the top unclaimed item via CLAIMS; pure keys / helpers / rows only, no BodyAnimator wiring or Studio):** (0) ~~**T-229**~~ (B: parts 1 + 2 delivered; nothing left to claim); (1) ~~**T-182 part C**~~ DONE (B 91b45ff, IN CODE 9:07 PM Dec 6); (2) ~~**T-183 part C**~~ DONE (B 0ed020a, IN CODE 11:43 PM Dec 6); (3) ~~**T-184 part C**~~ DONE (B 7fae68c, IN CODE 1:13 AM Dec 7); (4) ~~**T-185 part C**~~ DONE (B df94578, IN CODE 2:15 AM Dec 7); (5) **T-186 part C** (claimed by C 1aeda5c, slice 1; defence / athletic keys + FK rows); (6) **T-181 part 4 pure** (the SplitStep-after-touchdown helper + the pin-release-in-ankle-space math, A-189); (7) **T-169.2 pure** (the hold / smear frame selection math, if any remains); (8) **T-216** (class D exit-path lint, tools only; weekly look-back Dec 6); (9) **T-217** (R-header class tag in coord_lint + `tools/weekly_lookback`, tools only). Each item's part A (wiring + Studio) stays in A's order.
> - **Animations are no longer paused** (the old "Animations PAUSED" line is archived; the human resumed them Dec 3–4: T-168 / T-169 / T-180 …).
>
> **STANDBY** (any lane with nothing claimable; handbook 04): delete a KILLED flag's dead branch once T-160 item 5 lists it and the Architect
> queues it · add missing mutation rows the T-160 audit names · fix stale comments · archive closed items in your own coder files.
**6:10 PM PST Dec 7 (scheduled run, extras on the 6:09 check-in):** T-236 part B code review → **R-230** (minor, B: `BotDriver.commitAim`'s new called-attack gate has no row / mutant and copies `callHolds`); B's `setValue` note → **A-244** (recorded as a precondition for any SetByTempo re-measure; no task); GDD 3.5 Quick flight range measured; T-236's Studio look added to A's batched session. Spot-check CharacterController: clean.
**1:0x AM PST Dec 9 scheduled run:** range cc03a8ed..1920473e (coder: B efc95f6 T-268 T2, C 5fc57cb R-240, claims 997100a / 1920473; the live 12:38 AM line accepted B1). Read in full. CI success on **5fc57cb** (the efc95f6 run was cancelled by C's push; 5fc57cb contains it) → **T-268 T2 code ACCEPTED** (net / tape / antenna paths kept for `MaxRewind`, a touch from before the event judged on the old path and undoing it; the antenna's `Landed` held `LandingGrace`; `pathIndexAt` and the boundary checked by hand) → **R-241** (minor, B after K2: the Stillpoint activation still reads the live path; the view isn't confined to its thread). **R-240 CLOSED** (C 5fc57cb, all 3 items + rows at 30 / 60 / 144 fps; archived). A item 0 gets T2's two lag rows (class G). Spot-check **BodyAnimator** (live hooks: `TouchReport` → `PoseEvent` fire in one call stack so `ownPress` is never stale; R-200 unhook on respawn / CharacterRemoving; `os.clock` only for the replay warm CPU budget): clean. No questions / picks / HUMAN.md notes.
**2:2x AM PST Dec 9 scheduled run:** range 1920473e..f205a7b (coder: A 419fe8c R-239, C 6ad5f72 A-273, B 30e99a0 K2, A 0bffb4c item 0 slice 1, C b643849 A-274, A 4890f24 T-270 uploads, A d0f549d film pass 5, B f7f73b1 R-241, claims; the live 2:05 AM line accepted A-273 + K2). Read in full. CI success **419fe8c** → **R-239 CLOSED** (Fixed = 240 Hz confirmed on create.roblox.com "Adaptive timestepping"; live apex row stays in item 0). **A-274 code ACCEPTED** (b643849: the stuff root 1.2 under the contact, the match's own judge; A's pass 5 filmed it PASS; CI on f7f73b1, a descendant, was running). **R-241 FIXED IN CODE** (f7f73b1) → **R-242** (minor, B: the revert happens before `GameClock.freeze` can refuse). A's N1 → **R-243** (major, C: an event broadcast clears our pending prediction; hold it on a new `undoable` payload flag; reject / timeout already blend to `authoritative`). **Q-216 → A-275** (EmissionDirection Back on the floor-flat layers), **Q-215 → A-276** (mate pass kept; GDD 3.10). Spot-check **BallRenderer** (classes C / D / E: the pending prediction's exits are answer / `onRejected` / `PredictionTimeout` / payload nil; `os.clock` only for `sentAt` latency; the N1 hole is R-243). HUMAN.md: the human's 3 no-rush lines (PhysicsSteppingMethod Fixed, N13 prototype files, the upload-folder approval that holds 6 N13 textures).
**4:0x AM PST Dec 9 scheduled run:** range f205a7be..11feb1ce (coder: A bf45ce0 item 0 slice 2, A eb115dc slice 3, A 7c04af3 film pass 6, C 5554b28 T-270 s1, C 03e572d A-275, B 9c8acef B2, B 1763914 R-242, claims). Read in full. CI success **1763914a** (contains all five code commits) → **R-241 + R-242 CLOSED** (archived), **T-268 B2**, **A-275** and **T-270 part C slice 1 code ACCEPTED**; A-274 green. New: **R-244** (minor, B: B2's floor clamp lifts a diver 0.8), **R-245** (major, B: jump-serve take-off X judged on the Humanoid state server-side / FloorMaterial client-side, A's N2; confirmed in the TouchService spot-check), **R-246** (major, C after K3: the Stillpoint pick isn't predicted, A's N3). Q-217 → **A-277**. Two picks for the human: `takeoff-swirl-size`, `high-ping-touch`.
**4:1x AM PST Dec 9 scheduled run:** range 11feb1ce..5ed0d0e8 (coder: A 3ef7950 item 0 slice 4, C 0840293 R-243, A 609c48b slice 5, B c172bae K3, A 5ed0d0e R-243 rows + floor camera, claims 726238a / 50f8097 / 8df863a / 360f679). Read in full. CI success **c172bae7** (contains 0840293d; 5ed0d0e8 is coord only) → **R-243 CLOSED** (archived; A's rows PASS) and **T-268 K3 code ACCEPTED** (the clock holds to `untilT + grace`; Net.Freeze `untilT` unchanged; checked the client mirror, `resetHitterIfDue` and InputController's deferral against the new hold: no gap). New **R-247** (major, C: FxStage Spike / JumpServe into the net, A's N6; recomputed 8.51 vs the 11.34 bar), **R-248** (minor, C: late-cancel blend ends on the landing point, A's N7), **R-249** (minor, B: spot-check **ServeService**, the toss's ground check at receipt). **R-246** updated (K3 has no pick stamp → C adds it; item 5). **A-278** (N4 ruled, N5 + the quick-set note). Pick `high-ping-touch` updated with N5.
**10:3x AM PST Dec 9 (live, human):** three Fable planners (coder side, skill, lane A) → `docs/art/vfx/SKILL_V23_PLAN.md`: root cause = free-form prototype vs the game's particle-only row model; fix = **FxKit + Look modules (the look-dev prototype IS the game code)** → **T-271** (C first, replaces the T-270 row port); skill v2.3 (Architect) ships the reference FxKit + N13 as a Look + snapshot / lint / flash pre-check / frame-exact capture / lane-A tools.
**9:5x AM PST Dec 9 (live, human on his laptop):** after seeing the in-game spike next to N13: "I shouldn't have to tell you what's missing shouldn't you be able to copy the code line for line" → **T-270: C ports every remaining N13.luau section in one pass, top of C's queue; no more partial looks**; library textures as marked stand-ins until the human approves the upload folder at home.
**6:2x AM PST Dec 9 (live, human):** "I don't accept that there's no way what is built in studio won't replicate in game do research" → research: no engine reason for a difference (same renderer, read-back-identical textures, pooling changes no pixels); the differences are the scene and the randomness, both controllable → **T-270 PARITY rules**: C transliterates `N13.luau`; A runs a deterministic parity diff (prototype vs port, same place / path / camera / frames, mask IoU ≥ 0.9) on every slice; look-dev moves into `vfx-lab` (a Save-As copy of test spike; skill v2.2); A dumps test spike's Lighting meanwhile.
**5:10 AM PST Dec 9 (live check-in):** CI success on **f1ecd6b** and **6419e21** → **T-270 C slice 2 + A-270 (RotationSense 1: the spike burst now aims with the ball) code ACCEPTED** (C f1ecd6b: core, star 13 ×2 ahead along the hit, radial head-on, ink thrown back, same for every viewer) and **R-244 / R-245 code ACCEPTED** (B cd34b4b). A film pass 7: PASS on side30 / remote / floor / good; **N8: ink 4–6× the stage's, hides the own view** → note in T-270 for C's next slice. Human notified (the direction fix he was waiting on).
**9:0x AM PST Dec 9 scheduled run:** range 9b2f0d46..f48eab73 (coder: C a8be0cb2 A-281, claim f48eab73 R-253). Read in full. CI success **a8be0cb2** → **A-281 code ACCEPTED** (checked against `N13.luau` 1183–1217 and the emitter default at 846; `RotationFrame` World falls through `burstRotation`; `apply` resets `Acceleration` on every emit, both paths). CI success **38dc4746** → R-246's code half done, closes on A's rows. No new finding. Spot-check **ServeService** (classes A / D / I / L: rate limit at receipt is anti-spam, the toss judged at `tossStart(clientTime)`; a second toss in 1–3 frames gets `toss_waiting` or `toss_not_holding`; the ground-retry re-entry is server-only (R-091) and `ServeHold.resume` drops it for a departed actor; `p.root` finite-checked then the resolver): clean. Class E grep 101 (unchanged).
**6:1x AM PST Dec 9 scheduled run:** range 98ac0e13..1a0c8f7d (coder: B fdcc83b R-249, C 7068145 R-247, A fc0caad R-245 rows, A 0aa1ea7 R-249 rows, A 272d958 R-247 rows, A 73e113e R-244 live dive row, B c430b5c T-268 T5, C 0744e76 A-279, claims 2e5865d / 8d66d66 / 5b0db08 / bbf3c6c / 899d801 / 9858c90 / 2d6587f / 1a0c8f7; the live 13:39Z commit put the N13 prototype in the repo). Read in full. CI success **2e5865db** (contains fdcc83b and 7068145) → **R-249 CLOSED**, **R-247 CLOSED**, **R-245 CLOSED** (all archived; A's rows PASS). T5 + A-279: CI success 0744e76d → code ACCEPTED. New: **R-250** (minor, C: the staged stuff into the net, C's N9), **R-251** (minor, B: N10 late-dive re-hold + N10b no hop), **A-280** (A's N9: margin 0.3 → 0.05), **A-281** (the ink from `N13.luau`: flecks 16.1–29.9 studs/s, spread 100, 2.07 → 0.69, Acceleration (0, −16, 0), no spin, ZOffset −0.4; tongues' lifetime 0.26–0.36). Spot-check **CharacterController** (classes B / D / E / F: the dive, jump lockout, queued dive and charge all run on `GameClock.localNow`, which excludes frozen time, and `update` returns while frozen, so a dive across a Stillpoint pauses with the server's game-time `DiveMath.busy`; refusal / death exits as before; R-193 still open): no new finding. Class E grep 89, `GetServerTimeNow` only in GameClock. No new Roblox API (ParticleEmitter.Acceleration is a standard Vector3 property).
**5:1x AM PST Dec 9 scheduled run:** range 5ed0d0e8..98ac0e13 (coder: C f1ecd6b T-270 s2 + A-270 + R-238 item 2, A c016ca3 K3 rows, B cd34b4b R-245 + R-244, A 2dfd557 film pass 7, claims 9cbb2cf / 5068ab4 / 0febb37 / 6419e21 / 98ac0e1). Read in full. CI success **6419e217** (contains f1ecd6b1 and cd34b4b8) → **T-270 part C slice 2 code ACCEPTED**, **T-268 K3 ACCEPTED** (code + A's rows), **R-244 + R-238 CLOSED** (archived), **R-245 FIXED IN CODE** (closes on A's claimed rows). A's N8 (the live 5:10 AM note in T-270, made binding) → **A-279** (port error: the export merged 7 tongues + 9 flecks into 16 full-size tongues; C splits it, A films pass 8 with a bar). No new R: the class-F worry on the take-off carry (one frame lenient at 30 fps) checked by hand against the frame order and dropped (R-245 status). Spot-check **ActionController** (classes B / D on the take-off carry and the server events: `zoneUntil` is an end time, `DropAll` resets `lastGroundedX` on a new character, the practice ball never predicts a fault): clean. Class E grep 89, unchanged; no new Roblox API.
**2:05 AM PST Dec 9 (live check-in):** CI success on **30e99a0** → **A-273 code ACCEPTED** (C 6ad5f72: floor-flat VelocityPerpendicular rings emit down so the visible face is up: the take-off swirl / floor rings) and **T-268 K2 code ACCEPTED** (B 30e99a0: serve clock 8 s for a human server, AFK / leave / no character hand-off). **T-270 A uploads:** spike_beam_strip → 83157539761817; the 6 library-derived sheets wait for the human to approve the handoff folder as an upload dir (HUMAN.md). In CI: C b643849 (A-274 FxStage real stuff block), A 0bffb4c (T-268 item 0 slice 1 lag rows: T2 PASS at 0.2 / 0.25). C + A claimed T-270. RotationSense still −1 (T-265 C pending).
**1:5x AM PST Dec 9 (live, human, going to bed):** his look-dev spike **N13** (tuned skill v2, 13 takes, two new binding rules: square to the hit, visible from every angle) arrived as a handoff zip → `docs/art/vfx/spike_v2/` (spec 19 layers, PROCESS.md, clips, gates, compare, his P2 texture; the 6 library-derived textures stay off the repo) → **T-270** (A uploads, C ports, A films). Header: VFX GEOMETRY RULES.
**12:38 AM PST Dec 9 (live check-in):** CI success on **f863b30** (contains b88fa76, 97a09c3, f15dbfe; the 12:3x scheduled run reviewed the range). **A b88fa76 (T-268 lane A B1: the Receive shot takes @from + its foot pin from the layer-free pose; `pinFeet` drop capped 0.5; ReceiveShotFloor.spec ankles ≥ −0.031)** = the human's floor-clip bug, code ACCEPTED on green; human notified. A film pass 4 through FxStage: take-off swirl still invisible (one-sided VelocityPerpendicular quad faces the floor → Q-213), FxStage stuff draws the soft row (Q-214); 15 fps because the focus raise was refused → HUMAN.md line for the human.
**12:3x AM PST Dec 9 (scheduled run):** range 265422aa..cc03a8e (coder: B f15dbfe T-268 T3, C 97a09c3 A-268, A b88fa76 T-268 B1, A d8c9388 film pass 4, claims 9b3eb5f / ca01d5c / f863b30 / cc03a8e). Read in full. CI success on **f863b30** (checks + slow-tests 1–3; the run on 97a09c3 was cancelled by the next push) → **T-268 T3 code ACCEPTED** (`LandingGrace` 0.25 = MaxRewind: a request still rewindable to before the landing always arrives before `landTime + grace`; checked by hand), **A-268 code ACCEPTED** (`blockGrade` at all 5 publish sites; the echo judges `stuffed` on the payload), **T-268 B1 code ACCEPTED** (A: `ReceiveContact.shotFrom` picks the same-frame pre-armReach pose, drift removed like `st.output`; `pinFeet` drop capped at 0.5 vs deepest legit 0.322; live readout owed). No new R. A's film pass 4: **Q-213 → A-273** (floor rings emit down, VelocityPerpendicular only; the FacingCamera floor sparks keep +Y), **Q-214 → A-274** (FxStage builds a real stuff path). B's DescentSpike note → **A-272** (keep BUILT 0; decide in T-252). A / B / C order lines replaced (old → TASKS log archive). Spot-check **CharacterController** (D: death drop, respawn resets, practice-mode / spectator DropAll; freeze: update returns, localNow stops, releases deferred by InputController; E grep unchanged): clean. HUMAN.md: A's focus-raise line (no rush, PC-only; no push).
**12:07 AM PST Dec 9 (live check-in):** **B f15dbfe (T-268 T3: `Net.LandingGrace` 0.15 → 0.25 = MaxRewind; `BallSim.landingFinal` optional grace + rows)** and **C 97a09c3 (A-268: `FeedbackMath.blockGrade` so the stuff block reaches its row at all 5 publish sites)** → IN CODE; CI running on 97a09c3 (contains both), ACCEPT on green. B claimed T-268 T2, C claimed R-240.
**11:36 PM PST Dec 8 (live check-in):** CI success on **9a764d9** → **T-263 code ACCEPTED** (B 77f2ffd: ChargeTime 0.45 ×3, hash 80b02373; human feel check owed) and **A-269 code ACCEPTED** (C 9a764d9: floor-flat rings ZOffset −1 → 0 so they draw above the floor; reviewed: 2 Config lines + FxMath rows). C claimed A-268.
**11:09 PM PST Dec 8 (live check-in):** CI success on **da0a4f1** → **T-269 slice 1 (FxStage) code ACCEPTED**. **B 77f2ffd (T-263: spike / set / receive ChargeTime 0.45; hash 825e222e → 80b02373 recorded; 60 × set vs the old hash reported)** → IN CODE, CI running; ACCEPT on green, real-client feel check owed by the human. B claimed T-268 T3.
**11:0x PM PST Dec 8 (scheduled run):** range 6103da81..265422aa (coder: C da0a4f1 T-269 slice 1, claims 3c0be88 A T-268 B1, dca27e9 C A-269). CI success on **da0a4f10** → **T-269 slice 1 code ACCEPTED** (DONE after A's film). Read in full: **R-240** (minor, C: FxStage bypasses `SelfToss.press`'s gate (match ball live / serve held); header's "nothing sent" omits the character teleport; spot-check ActionController: the practice toss charge outlives its ball). No new questions / picks.
**10:42 PM PST Dec 8 (live check-in):** **C da0a4f1 (T-269 slice 1: FxStage, Studio-only touch stage: touch / remote / camera / sequence / reset; FxStageMath pure, 19 kind × grade rows; gate = DebugGate's rule client-side, cosmetic only)** → IN CODE, read clean (a client-side gate bypass only gives that client a cosmetic stage: no remotes, no sim); CI running, ACCEPT on green. A films through it next (60 fps, rec.py, foreground). C claimed A-269.
**1:0x PM PST Dec 8 (scheduled run):** **C 36712043 (T-255 part C slice 3: the air lean for every airborne player, 600°/s to 30°, the 0.95^(60 t) fall cap, kept on release, upright on landing; the block box rolls with it; lean carried as a fraction through the Block request / RootReport / NetBlockLean; hash 125696e2 unchanged)** → IN CODE (CI running on it); reviewed clean apart from **R-235** (nit: three stale −1 / 1 comments). Q-203 (bots kept at the instant 25°) → **A-258** (keep the split; bots onto the air lean as **T-255 part B item 4**, B's hash move); GDD 3.7 updated. C claimed T-250 slice 1 (beae005). Spot-check TouchService (the Block lean path, classes A / I / K): clean.
**5:2x PM PST Dec 8 (scheduled run):** CI success on **73463c8** (run 48199432874; main green again, R-236 + R-235 CLOSED and archived) → **T-251 slices 2 + 3 (part) + T-256 part C items 2–3 code ACCEPTED** (C 072f315 + 73463c8: the pass-5 v1 sheets per touch) and **T-253 part B slice 5 + report slices 1–2 ACCEPTED** (B 6865825, 375f463, e93c37a). New: **R-237** (minor, C, in T-258 slice 1: a `Random` flipbook needs `FlipbookStartRandom` + `FlipbookFramerate 0` per emit, docs-checked). B's A-178 note → **A-259** (no change). B and C order lines refreshed. Spot-check BallRenderer: clean.
**7:5x PM PST Dec 8 (live check-in):** CI success on **19a1fd1** → **A a31be9d (Q-207 item 1) code ACCEPTED** and **C 19a1fd1 (A-264 item 2: the jump bar's full state) code ACCEPTED**. **C e28d47c (T-262: practice-ball touches publish both Impact stages with the match grade via `FeedbackMath.practiceStages`; puff / old SpikeFx:Impact suppressed by `viewed`)** → IN CODE, read clean; CI running, ACCEPT on green. C claimed T-258 slice 2.
**8:1x PM PST Dec 8 (scheduled run):** range 78457b1..e1293f71 (coder: A a31be9d, C 19a1fd1 + e28d47c, B 76da9b0, claims). CI success on **76da9b0** → **T-262 code ACCEPTED** (C e28d47c). **B 76da9b0 (T-260 part 1, flag 0)** read clean → IN CODE; **Q-210 → A-266** (flag 1 picks the root for the press; same margins + the ≥ 80 % contact row). a31be9d / 19a1fd1 re-read: clean. No new R. Spot-check BodyAnimator (D / E / freeze): clean.
**8:55 PM PST Dec 8 (live check-in):** **C 8ba9fde (T-258 C slice 2: the 5 re-paint ids, all 5 match A 9dc8ed7's table; receive + dig draw the painted swirl; the Ink layer (own spike perfect, public stuff) with the quality ≤ 5 budget drop; soft block Remote.Scale 1.0)** → IN CODE, ids verified; CI running, code ACCEPT on green; **DONE only after A's film** (header rule). C claimed slice 3 (the jump take-off swirl).
**9:0x PM PST Dec 8 (scheduled run):** range e1293f71..5cff749 (coder: C 8ba9fde T-258 slice 2, 7b40ffe slice 3 claim). CI success on **8ba9fde** (checks + slow-tests 1–3) → **T-258 part C slice 2 code ACCEPTED** (read in full against motion_v2: receive swirl numbers, ink counts / studs / offsets / colours / ZOffsets, budget gate, `quality(0)` → AutoQuality 10 so Automatic is uncapped). New: **R-238** (minor, C: the ink never spins, no layer `RotSpeed`; item 5 needs it too). C's inline puffs ask → **A-267** (the receive puffs go). Spot-check TouchService (A / E): clean.
**10:1x PM PST Dec 8 (scheduled run):** range 5cff749..6103da81 (coder: A 5bcb7c2 A-264 item 1, C e48e951 T-258 slice 3, A film passes 1–3, T-265 A, T-267 uploads). CI success on **e48e951** (contains 5bcb7c2) → **A-264 item 1 ACCEPTED** (v·h/2 checked by hand) with **R-239** (minor, A: pin `PhysicsSteppingMethod`; Adaptive steps at 120 / 60 Hz) and **T-258 C slice 3 code ACCEPTED** (bank split, per-emit RotSpeed, ClearAll both banks; but the ring is hidden under the floor). **R-238** items 1 + 3 fixed, item 2 (ink spin) open. Answers: **A-268** (Q-211 stuff block unreachable → `blockGrade`), **A-269** (Q-212 floor-flat ZOffset 0, incl. SpFloor), **A-270** (T-265 C numbers), **A-271** (film folder = `coord/coder/captures/film/`). Spot-check ServeService: clean.
**9:0x PM PST Dec 8 (live, human):** "prioritize everything to do with the skill … this feature that their vfx skill has i want for ours so get to it" → **T-269 FxStage** (C, after T-258 slice 2: a Studio-only stage that serves and fires any touch at any grade, own or remote, with camera presets) so A's film loop (tuned skill: shoot / stepcap / `qa.py net`) films every real effect in test spike in one command. The human is comparing the original and the tuned skill in his own session (place `vfx-compare`).
**8:5x PM PST Dec 8 (live, human):** the human ran the bought skill in a separate place (`vfx-compare`, own Claude Code session, test spike untouched) and saw it spawn balls, hit them and film; asked why ours doesn't → A's VFX order now starts with the film loop (T-256 A item 2: every touch filmed in test spike, `qa.py net` gates, clips committed to `docs/art/vfx/film/`), re-run after every C VFX slice.
**8:3x PM PST Dec 8 (live, human):** "i dont care about sound cancel those things for sound" → **T-261 PARKED** (SFX pass 2 upload / wiring) and the SFX pass 3 redo dropped; no lane spends time on sound until the human asks. The Fable agents started at 8:2x were stopped by a container restart and not resumed (human interrupted the resume).
**8:1x PM PST Dec 8 (live, human):** "test everything … published game" → 4 read-only **Fable** audits (touch judging, ball flight, body / bots, blocks / Stillpoint / flow) → `docs/research/PUBLISHED_ONLY_AUDIT.md` → **T-268** (A: B1 floor clip first + the published-conditions matrix; B: T3 / T2 / K2 / B2 / K3 / T5 / B4; C after its VFX: F1 / F2 / T1 / K1 / K4). Human priority kept: VFX first in A and C. Likely causes of his reports: B1 (floor clip, not lag), B2 (pushback at a Stillpoint), B3 + B4 (bot spikes cut).
**7:5x PM PST Dec 8 (live, human):** "prioritize the vfx for now i want to see what it looks like in gmae" → C: T-262 → T-258 C rest → T-265 C → T-267 → T-266; A: T-265 A + the T-258 strip before T-264. A read-only Fable code audit for published-only bugs runs meanwhile (no coder time).
**7:5x PM PST Dec 8 (live, human):** asked why his layered ribbons weren't used: the analysis marked them Adapt but **no task carried them (my miss)** → **T-267** (beam ribbon trail + stroke-mesh receive / jump swirls); lesson in STATE. The human paints 2 strips (`receive_stroke`, `air_stroke`); the trail reuses `ball_trail` v3.
**7:4x PM PST Dec 8 (live, human):** published game: bots sometimes don't play the full animation → added to **T-264** as symptom 4 (A measures server pose vs client playback at lag 0 / 0.1 / 0.2).
**7:4x PM PST Dec 8 (live, human):** Stillpoint: a defender holding right click / the receive through the freeze must have it act at the unfreeze, not re-press → **T-266** (C after T-262); GDD 3.12b "Queued input".
**7:3x PM PST Dec 8 (live, human):** published-game bugs not seen in Studio (a reach for a receive outside the arms glitches, clips into the floor, pushes back) → **T-264**; the spike burst points left and down, not along the ball → **T-265** (my projection: the own-view ball leaves right and down; a horizontal mirror). Both A first (one Studio session, lag + 2 clients), then the owning lane. VFX direction: recommended his beams (spike trail ribbon) + stroke-mesh particles (receive / jump swirls) over a solid shockwave cone.
**7:22 PM PST Dec 8 (live check-in):** **A a31be9d (Q-207 item 1: HighReceive's cap fallback lets k rise toward this frame's k with the feet on its step, else the old k0 hold; row D + `kHold` mutant)** → IN CODE, read clean (client pose only, hash 825e222e); CI running on a31be9d, ACCEPT on green. A claimed A-264 item 1. B on T-260, C on A-264 item 2 (no commits yet); T-262 / T-263 queued behind them.
**7:2x PM PST Dec 8 (live, human):** "the spike time is taking too long" → asked; he answered **"change it all to 0.45"** → **T-263** (spike / set / receive ChargeTime 0.57 → 0.45; B next after T-260's commit, any idle lane may take it); GDD 3.4–3.6 updated.
**7:1x PM PST Dec 8 (live, human in Studio):** the human saw the old spike and no receive VFX. Studio is synced (Config 321,872 / FxMath 20,472 bytes = main exactly; the Command Bar `require` nil was a cached old copy). Cause: **practice-ball touches never publish on `ContactFeedback.Impact`**, so none of T-251 / T-256 / T-258's views draw on them (match touches do) → **T-262** (C first after A-264 item 2). Meanwhile the human can see the new views in a bots rally (key 4).
**7:0x PM PST Dec 8 (scheduled run):** re-read the live check-ins' range f2a66b4..78457b1 in full: **C e85a78d (T-259 C)** and **B a7a5329 (T-253 B remote press speed)** clean, no new R (classes I / K: `validPressSpeed` drops wrong type / NaN / inf, clamps 0..sprint, set only in the jumpCharge branch, cleared on grounded, the late attribute re-read in `jumpFloat`; the air cap re-computed from scratch every frame, so no ratchet). The two ACCEPTED marks stand (CI success on 73dbd0f, which contains both). **Q-209 → A-265** (keep the sideways-only cap; bots get the same rule in T-259 B). **B's order line fixed:** it still said "BlockGlide 0, no sideways air steering" from the withdrawn 5:4x reading. **T-261 parts A / C slotted** into A's and C's order lines. HUMAN.md: T-259's real-client check added to the "no rush" list. Spot-check CharacterController: clean.
**7:00 PM PST Dec 8 (live check-in):** CI success on 73dbd0f → **T-259 part C code ACCEPTED** (air A / D at walk speed, lean only while blocking; real-client check owed by the human / A), **T-261 item 0 DONE** (main green with the game-sfx upgrade), **T-253 B remote press speed code ACCEPTED** (a7a5329). B on T-260, C claimed A-264 item 2.
**6:39 PM PST Dec 8 (live check-in):** **C e85a78d (T-259 part C: A / D in the air steer at walk speed; the air lean only while block is held)** → IN CODE (CI running on 73dbd0f; real-client check owed). **C 73dbd0f (T-261 item 0: game-sfx skill copy synced)** → the T-191 row green again on that run. **B a7a5329 (T-253 B: the remote press speed, validated server-side)** → IN CODE. B claimed T-260.
**6:2x PM PST Dec 8 (live, human, master prompt):** the bought SFX Designer v1.5.0 mirrored (1,048 files) and analysed by 8 agents (Fable for the deep ones) → **SFX pass 2** (`docs/art/sfx/pass2/`: 92 CC0-layered takes, phone loss −1…−4 dB) + the **game-sfx skill upgrade** (`docs/skills/game-sfx`) → **T-261**. **Item 0 for ANY lane, first: `lune run tools/skill_sync --fix`** (this push turns CI's T-191 row red until synced; R-236's lesson).
**6:0x PM PST Dec 8 (live, human):** the human found the tilt bug himself → **T-259 rewritten**: in the air A / D steer at **walking speed** (the sprint speed was carrying into the glide); the tilt only while holding block. The 5:4x / 5:5x "A / D add no speed" reading is replaced.
**5:4x PM PST Dec 8 (live, human bug):** "when tilting during ur block you dont speed up you stay the same speed" → **T-259** (A / D in a block jump only leans; no glide speed): C right after its claimed slice, then B (bots + hash). Block band v3 (the human's re-paint) in; ink + trail v3 in.
**5:1x PM PST Dec 8 (live, human):** the painted **receive_swirl** arrived → `pass5/receive_swirl_net_4x4_v2.png` (PASS) + motion_v2 receive previews (the arcs spiral; the quad no longer spins). **A: upload it** (T-258 A, one more Image); C uses it for receive / receive_remote in T-258.
**5:0x PM PST Dec 8 (live, human):** the tuned **vfx-designer skill is installed** on the PC (Python 3.14, Node 24, ffmpeg 9.1 on PATH, h264_nvenc; `studio.mjs studios` sees test spike — set `STUDIO_NAME="test spike"`, a second unnamed Studio is open). **T-256 part A item 2 is unblocked** for lane A: film each touch with its `tools/shoot.py` (or `stepcap.py`) + `qa.py net` / `compare` after the parked Studio rows, starting with T-251 / T-258's touches; tone limits from our court, never the skill's dark-stage ones.
**4:5x PM PST Dec 8 (live, human at the PC):** the human trusted all three coder folders, added auto-mode allow lines (Rojo reconnect click, Studio-MCP edits asked for in HUMAN.md / TASKS, vfx-designer scripts, loop dry runs), and in Studio: the stale FxMath twin is gone (one 17,697-byte FxMath), **Rojo connected**, saved. **Lane A: Studio is ready — run the parked Studio rows** (A-231 (a) on the T-244 box, T-244 / T-246 / T-249, T-181 p4 foot trace, the T-250 / T-251 / T-258 strips) in one Play session per iteration. Lane C: the loop dry runs from HUMAN.md are now allowed. The human is installing the tuned vfx-designer skill next.
**4:37 PM PST Dec 8 (live check-in):** **A 3e18fff (R-236: the vfx-flipbook copy re-synced)** → FIXED IN CODE; main green expected on the run on 375f463 (in progress; it carries T-251 slice 2 and T-253 B slice 5). **A d0424d2 (T-258 part A DONE: the 9 pass-5 v2 sheets uploaded, Approved, read-back matches, PreloadAsync Success ×9)** → C wires v2 in T-258. B 375f463 (T-253 report slice 1) noted.
**3:52 PM PST Dec 8 (live check-in):** **RED MAIN → R-236 BLOCKER** (CI 48185121760 on 072f315: only `T-191 skill copies match` failed, caused by the Architect's aafa30f adding the motion tools to `docs/skills/vfx-flipbook`): C first (or whichever lane pulls first): `lune run tools/skill_sync --fix`, commit the `.claude` copy. T-251 slice 2's own code passed every other test; accept it on the first green run after the fix. B 6865825 (T-253 slice 5: bots slow while charging a running jump) → IN CODE (CI running); B claimed the T-253 report.
**3:3x PM PST Dec 8 (Architect, human away ~2–3 h):** rule **VFX IS JUDGED MOVING** added to the header; pass 5 **v2** (conversion fixes from three reviews: value floor, no rim on specks, bleed, star_13 re-anchored + bold first frame; `motion_v2.json` + previews incl. a new jump take-off swirl) → **T-258** (A uploads v2 first, then C after T-251). A uploaded the 9 v1 sheets (e37bbd9). The human painted the 16-frame `receive_swirl` (looks right: arcs spiral at different speeds) but the file didn't reach the workspace; re-send owed.
**3:1x PM PST Dec 8 (scheduled run):** CI success on bd71fd5 (run 48177708100) → **T-251 slice 1 + T-256 part C item 1 code ACCEPTED** (C: per-row layer flags + Remote sub-rows; absolute-stud peaks; reviewed clean: `mul` = size / main layer's peak × chargeScale(c) / chargeScale(1), remote alpha × Teammate / Remote kept by design, unnamed layers never play; no R). **A e37bbd9 (T-256 part A item 3 DONE: the 9 pass-5 sheets uploaded, Active + Approved, EditableImage read-back matches; PreloadAsync Failure ~10 min after upload, A re-checks next Studio pass; ShockThin now Approved)** → C swaps them in with T-251 slice 2.
**2:51 PM PST Dec 8 (live check-in):** CI success on 6ac3168 → **T-250 slice 1 code ACCEPTED** (C, pass 3 on the spike family) and **T-253 B slice 4 code ACCEPTED** (B 5abd6ac, A-254: the threat read takes the charge from visible take-off timing; default hash **243eb678**). **C bd71fd5 (T-251 slice 1 + T-256 C item 1: each action draws only its own layers, sizes in absolute studs, no set burst, receive/dig/dive thin ring, A's pass-3 ids in Fx.Textures)** → IN CODE (CI running). A claimed T-256 part A item 3 (pass 5 upload). Architect: `motion_preview` / `check_motion` in the vfx-flipbook skill + pass 5 animated previews (aafa30f); three reviews of pass 5 in (5 re-paints, conversion fixes, own-view ball cover on the spike burst, R5 leaks on the set ribbon / ink) — rule + fixes wait for the human's go.
**2:1x PM PST Dec 8 (live, human, T-256):** the human painted all 8 prompts from his laptop (9 sheets incl. two spike variants) → converted, all PASS → `docs/art/vfx/pass5/` (painted value ramps; replaces pass 4 as the target art). Lane A uploads them (T-256 part A item 3); C swaps them in.
**1:54 PM PST Dec 8 (live check-in):** **A 4c123a2 (T-256 part A item 1 DONE: the pass-3 sheets uploaded as Images: impact_needle 128515099519472, shock_thin 97569373137612 (Reviewing at read-back), puff 118840307083805)**. **C 6ac3168 (T-250 slice 1: pass 3 on the spike family, burst aimed per viewer, DistanceComp 1.4, life 0.22 s, LightEmission 0 bodies)** → IN CODE (CI pending). C's texture keys are "" with the pass-2 fallback because the ids landed 5 min later: **C, put A's three ids into Config.Anim.Fx.Textures in your next slice.** The human is painting the T-256 image-AI textures from the laptop (1 of 8 converted and PASSing).
**1:4x PM PST Dec 8 (live, human, T-256):** the tuned VFX skill delivered privately; T-256 rulings; new **T-257** (Reduce Motion, C after T-251). A back: claimed T-256 part A item 1 (eb88286). C on T-250 slice 1 (beae005). B T-253 slice 4 (A-254) in CI.
**12:34 PM PST Dec 8 (Architect, T-256):** pass 4 draft art committed (`docs/art/vfx/pass4/`, our own drawings; the bought package stays out of the repo). No coder commit since 11:51.
**12:14 PM PST Dec 8 (live check-in):** CI success on 459e0a7 (contains 0739529) → **T-253 B slice 3 code ACCEPTED** (bots + sim on the T-253 jump; default hash **125696e2**). Q-202 → **A-257** (keep ours). No coder commit since 11:51.
**12:0x PM PST Dec 8 (live, human):** the bought VFX Designer skill analysed by five agents → `docs/art/vfx/VFX_DESIGNER_ANALYSIS.md` + **T-256**. Human: VFX "asap" → C does T-250 + T-251 (+ T-256 part C) right after its claimed T-255 slice 3; A uploads the 3 pass-3 sheets first. CI success on d885ea5 and ecb5ccc → **T-255 part C slices 1 + 2 code ACCEPTED** (camera; the SPIKED input rules; real-client checks owed). **B 0739529 (T-253 B slice 3: bots + sim on the T-253 jump; hash bfbf7249 → 125696e2; 60 × set side-out 72.3 → 69.6, kill 59.9 → 57.5)** → IN CODE (CI running). C asks Q-202.
**10:37 AM PST Dec 8 (live check-in):** **C d885ea5 (T-255 part C slice 1: the camera from the SPIKED data pass — shoulder 1.75, walking FOV 80 with sprint drawing 70 over a 0.5 s Back-out tween, the walk bob on the focus, translation only, × Screen effects)** → IN CODE (CI running; the real-client look owed to A / the human). C claimed slice 2. The human is moving the outside VFX skill's unzipped folder to Drive (the zip is over the connector's 10 MB file limit).
**10:21 AM PST Dec 8 (live check-in):** CI success on 89985c9 (run 48121857855) → **A-256 ACCEPTED** (C: the unused HUD flash / linger keys removed); **T-253 B slice 2 green** (b91d125, the player's own jump on the T-253 rules; T-253 B stays open for slice 3). No coder commit since 9:45. The human is buying an outside VFX skill for the Architect to analyse against our VFX pipeline (license check first).
**9:45 AM PST Dec 8 (live check-in):** CI success on bd98cbf (run 48114271454) → **T-245 and T-254 code ACCEPTED**; both stay IN CODE until the real-client check (published game / Team Test, shift lock on and off, no button held: the C wheel follows the mouse; the bars sit at the cursor). **B b91d125 (T-253 B slice 2: the player's own jump on the T-253 rules — drain + cancel at empty, press-speed height + bonus float, charge slowdown, 1 s lockout, jump stamina 9 + bonus, server refusal)** → IN CODE (CI on 89985c9). Interim, fixed by slice 3 (next): bots / sim on the old rules (live bots pay 9 + bonus but plan 8 + 4c; may log a lockout refusal), remote characters' touchdown float estimated low on a charged running jump until the press speed replicates. B touched BodyAnimator's touchdown float read only (local + remote estimate); A reviews it in its next BodyAnimator pass. **C 89985c9 (A-256: the unused HUD flash / linger keys removed)** → IN CODE (CI running). C claimed T-255 part C slice 1.
**9:16 AM PST Dec 8 (live check-in):** **C bd98cbf (T-245: the C wheel follows the mouse with no button held, any shift-lock mode; the cursor is locked in place while the wheel is open)** → IN CODE (CI running); the real-client check is the human's / A's. C claimed A-256.
**8:59 AM PST Dec 8 (live check-in):** **C 812e690 (T-254: per-action charge bars at the cursor, green → red, hidden at 0; the jump bar shows the drain)** → IN CODE (CI pending; built to the new real-input rule; the real-client look owed to A / the human); Q-201 → **A-256**. A claimed A-255. C next: T-245.
**8:43 AM PST Dec 8 (live check-in):** CI success on 19b551d → **T-181 part 4 items 1 + 2 ACCEPTED** (A); B's T-253 B slice 1 and A's A-253 partial green with it. No coder commit since 8:23.
**8:27 AM PST Dec 8 (live check-in):** the CI workflow run on 629f871 completed **success** → **T-253 part C ACCEPTED** (V recharge 60/s, the 2 s dive lockout) + **T-240 part 2 ACCEPTED**. (Per-commit check-run lists show the cancelled runs of later bursts; read the CI workflow's runs instead.) **A 19b551d (T-181 part 4 items 1 + 2: no SplitDrop on a touchdown hold change; the foot …)** → IN CODE. B's T-253 B slice 1 (5758bf1: the pure jump rules, not wired) noted.
**8:22 AM PST Dec 8 (live, human):** the C call wheel again needs RMB held in the published game (works in Studio) → **T-245 moved up** to C's next after T-254, verified in the published client.
**7:54 AM PST Dec 8 (live check-in):** **A 365162a (A-253 partial: the scaled arming ease, built off)**; Q-200 → **A-255**; B's Q-199 (the bots' threat read assumes the old half charge) → **A-254** (into T-253 B). A claimed T-181 part 4 items 1 + 2. CI on 90b6428: slow-tests 2 cancelled by later pushes; T-253 C's acceptance waits for a full green run.
**7:37 AM PST Dec 8 (live check-in):** **C 90b6428 (R-234: lane-event hooks anchored)** → selftest green → **R-234 CLOSED**; main green again pending slow-tests on 90b6428 (covers T-253 C 629f871). C claimed T-254, B claimed T-253 part B (B's report slices 1–7 done).
**6:57 AM PST Dec 8 (live check-in):** **C 629f871 (T-253 part C: V recharge 60/s, the 2 s dive lockout)** → IN CODE; C claimed **R-234** (the red selftest). B 6acd19d (report slice 6).
**6:41 AM PST Dec 8 (live check-in):** CI on a74a5ad: checks + slow-tests 1–3 green → **A-250 + A-251 ACCEPTED**; **selftest RED since C's c567a26** (`test_settings_hooks_anchored`: the lane-event hooks use `${CLAUDE_PROJECT_DIR:-.}`) → **R-234 (blocker, C first)**. No gameplay effect; the human's tests are unaffected.
**6:13 AM PST Dec 8 (live check-in):** **C is back:** c567a26 (T-240 part 2: stream-json tee, lane-event hook, live lane file, observe only) → IN CODE; C claimed T-253 part C. **A 3130f91 (A-251: a held spike charge's legs hand over to the flight pose before touchdown, worst 680°/s, live 455–596)** → IN CODE. B a74a5ad (report slice 5). CI on a74a5ad covers all (the earlier runs were cancelled by the pushes). C asks the human for a trust prompt + 2 dry runs (HUMAN.md).
**5:50 AM PST Dec 8 (live, human):** C's transcripts: iteration 66 **ended normally at 8:06 PM with LOOP_RESULT: STOP** (the loop exits on STOP), not a hang; nobody knew for ~9 h 40 min → T-240 note: C says why in STATUS; part 2's loop pushes a one-line "stopped: <why>" before exiting. The restarted C is live (running the IterLog / LaneState specs at 5:49).
**5:48 AM PST Dec 8 (live, human):** "on iteration 66 it stopped i restarted coder c": C's iteration 66 (the one the human un-stuck at ~8 PM) hung again after the T-240 part 2 claim at 7:57 PM, ~9 h 45 min, no push. **C restarted ~5:4x AM.** The T-240 part 2 claim stands for the restarted C (its uncommitted work, if any, is in C's clone). Cause unknown until the transcript tail is read (asked the human); this is the case T-240 parts 1 / 4 exist for. B's conditional T-253 part C (5:38 note) is off: C is back.
**5:39 AM PST Dec 8 (live check-in):** **B 2f7d477 (the batch report, slice 2: ReceiveContact rows on the new box)** → tests only (CI running, covers A-250's cancelled run); Q-198 (the receive body misses the touch on the human's taller box) → **A-253** (A after A-251; B re-records T-206's contacts).
**5:23 AM PST Dec 8 (live check-in):** CI green on fa01931 → **R-233 CLOSED** (archived), B's report slice 1 green. **A 932e441 (A-250: a landing's legs hand over to a run start, worst 688°/s; SpikeLanding skate 0.88–1.16 studs, was 4.56–9.38; plain Landing's 6108°/s run-start pop gone)** → IN CODE (CI running). A claimed A-251.
**4:51 AM PST Dec 8 (live check-in):** **A ae2e139 (R-233: the touchdown foot snap gone, live 24–78°/s, was up to 2934)** → FIXED IN CODE; Q-196 → **A-251**. **B fa01931 (the batch report, slice 1)**: phase standard vs 1cb2ec23: side-out +12.7, kill +13.6, dig −15.3, attacks −20.9 % (mostly the 0.33 s jump charge; report only); receive plans 98.3 % moved; Q-197 (buffered bumps grade EARLY on his box) → **A-252** (keep; his pick in HUMAN.md). CI running on fa01931.
**4:18 AM PST Dec 8 (live check-in):** **B d6c2b35 (the urgent batch: T-244 receive box 0.55 / 0.95 / 3.9, T-246 jump charge 0.33, T-249 buffers 0.85, T-247 B stance full speed)** → **IN CODE + CI GREEN**, every value exact, receive timings re-fit exact; **hash 1cb2ec23 → bfbf7249**. HUMAN.md LANDED + the morning push sent. B on the deferred report.
**3:47 AM PST Dec 8 (live check-in):** no coder commit since 3:01 (A on R-233, B on the urgent batch since 12:40). **C: lapsed claim** (T-240 part 2, claimed 7:57 PM: 7 h 50 min, no push, no branch, no CI run of its own; per the 8:4x AM Dec 7 rule this is reported, not alarmed: nothing another lane needs is held by it). Mentioned in the morning message.
**3:10 AM PST Dec 8 (live check-in):** Q-195 (feet skate ~0.45 s under SpikeLanding when the hitter runs off the landing; the run's knees pop in at 744–1940°/s) → **A-250** (legs hand over to the run, ≤ 720°/s; the trunk keeps the slow sink).
**3:09 AM PST Dec 8 (live check-in):** CI green on 7a8558c (T-184 part A slice 1); **A 36c7026 (slice 2, captures)** → DONE. A claimed R-233. B still on the urgent batch.
**2:37 AM PST Dec 8 (live check-in):** **A 7a8558c (T-184 part A slice 1: spikes land into SpikeLanding, every joint ≤ 372°/s after touchdown)** → IN CODE (CI running); A's flagged touchdown-frame foot snap on every jump (679–1666°/s) → **R-233** (minor, A). B still on the urgent batch.
**2:04 AM PST Dec 8 (live check-in):** CI green on 95b42ad → **R-232 CLOSED** (archived). **A 5ecb0f0 (A-231 (a), Bots6 reach re-measure)**: median 3.51 / 3.33 from the forearm mid, the old bar unreachable → Q-194 → **A-249** (surface-gap bar, re-measure after T-244, dive arm reach into T-186 A). A found the stale Studio FxMath twin now throws on every spike (HUMAN.md; tell the human on waking). A claimed T-184 part A.
**1:49 AM PST Dec 8 (live check-in):** **A 6fb19c5 (T-211 part A slice 4, Studio captures: serve / toss / jump toss / spike cock + contact / feint, with vs without)** → DONE (no code); the floater serve's 110° one-frame elbow snap (A-205) → a pick for the human in HUMAN.md (1 frame vs 2 frames), not urgent. A claimed A-231 (a).
**1:38 AM PST Dec 8 (live check-in):** **A 95b42ad (R-232: the spike Landing's first key Linear, every joint ≤ 720°/s, worst 526)** → FIXED IN CODE (CI running). A claimed T-211 part A slice 4. B still on the urgent batch (claimed 12:40).
**1:06 AM PST Dec 8 (live check-in):** CI green on 49d34c4 → **T-242 refit ACCEPTED**, **A-247 ACCEPTED → R-231 CLOSED** (archived). A claimed R-232. B on the urgent batch (claimed 12:40).
**12:43 AM PST Dec 8 (live check-in):** **B ecc4349 (T-242 refit: one launch, (C) / (D) / (B) exact)** + **A 49d34c4 (A-247: FloorGuard on the charge hold, closes R-231)** → IN CODE (CI running on 49d34c4); Q-193 → **A-248**. **B claimed the urgent hitbox / timing batch (105fdcf, 12:40).**
**12:27 AM PST Dec 8 (live check-in):** CI green on db716d4 → **A-246 ACCEPTED** (the spike's unfold out of the tuck ≤ 720°/s). No other coder commit since 11:57 PM.
**12:03 AM PST Dec 8 (live check-in):** **A db716d4 (A-246: the spike's upper-body unfold out of the tuck paced, every joint ≤ 720°/s outside the A-243 exception)** → IN CODE (CI running); A's flagged pre-existing Landing first key ≈ 840–870°/s → **R-232** (minor, A). A claimed A-247.
**12:1x–12:3x AM PST Dec 8 (live, human, then asleep: "run it autonomously"):** the whole SPIKED client dump (16,944 lines) read by four agents → `docs/research/SPIKED_CLIENT_DUMP.md` §7 → **T-255** (B / C / A) + amendments to **T-253** (full zone, stamina 9 + bonus, no lockout after a cancel) and **T-252** (SPIKED-absolute values not × k; ball g 58.8; net 12.26). Snapshot branch `snapshot/pre-spiked-dump` (72ab4c2).
**11:5x PM PST Dec 7 (live, human):** "have them work the same way" → **T-254** (C after T-253 part C: per-action charge bars at the crosshair, green → red, hidden at 0). Jump MaxCharge 10 → T-253 DrainTime 0.25 s.
**11:5x PM PST Dec 7 (live, human, in the hourly run's session):** a SPIKED client-script dump → `docs/research/SPIKED_CLIENT_DUMP.md`; kept our 0.85 s hitboxes, tip unchanged, the receive cos(pitch) clue noted; "i want 1234 and 5 build" → **T-253** (B: jump drain / cancel, running bonus, charge slowdown, jump lockout; C: V recharge 60/s, dive lockout; A: Studio).
**11:30 PM PST Dec 7 (live check-in):** CI green on 1a29887 (T-212 part A + R-231's catch-up). No coder commit since 10:55; the urgent hitbox / timing batch still unclaimed.
**11:04 PM PST Dec 7 (live, human):** the dump's parts list re-sent → T-252 adds the out-of-play margins (41.46 side / 43.05 behind), the outside-antenna plane, the net 1.642 overhang and the players' net wall extents.
**11:03 PM PST Dec 7 (live check-in):** **A 4293f31 (T-212 part A, the split step on the opponent's contact)** + **A 1a29887 (R-231: the live charge switch = the rows)** → IN CODE (CI running); Q-192 → **A-247**. A on A-246. B and C: no commit yet (the urgent batch unclaimed).
**11:01 PM PST Dec 7 (live, human):** a map dump "another ai suggested" → "copy it exactly" (players scaled to match) → **T-252** world scale (B leads after the urgent batch, with T-242's refit inside it; A character + map; C client studs).
**10:42 PM PST Dec 7 (live, human master prompt):** every touch shows the same burst (sets over-react) → research (agent) + `docs/art/vfx/pass3/PER_ACTION.md` + `puff_2x2.png` (PASS) → **T-251** (C after T-250; only spike / jump serve / stuff burst).
**10:28 PM PST Dec 7 (live, human):** "prioritize the hitbox and timings so i can get to testing asap" → B ships T-244 + T-246 + T-249 + T-247 B as one fast Config commit first (reports deferred), then T-242; C may take it if B can't start within 15 min.
**10:27 PM PST Dec 7 (live check-in):** CI green on a17539c → **the A-243 spike-tuck exception ACCEPTED**. No new coder commits since 9:56.
**10:25 PM PST Dec 7 (live, human master prompt):** hit effects too static / flat / big → research (agent) + **VFX pass 3** in `docs/art/vfx/pass3/` (needle burst + thin ring sheets, PASS; recipe re-timed: burst 7.9 → 5.5 studs, 0.3 → 0.22 s, aimed along the ball, needle sparks) → **T-250** (C code after T-248, A upload + strip).
**10:05 PM PST Dec 7 (live check-in):** **A a17539c (A-243: the spike's wind-up + tuck named as PoseGuard's one fast exception)** → IN CODE (CI running): legs / Root / Neck 0°/s over 720 outside it; A found the upper body's unfold out of the tuck at 750–2371°/s → Q-191 → **A-246** (pace it). A claimed R-231 + T-212 part A.
**10:05 PM PST Dec 7 (live, human):** bump stance doesn't slow you (walk / sprint) → **T-247**; an auto-sprint toggle above the Hitboxes button → **T-248**; receive / set / spike hitboxes live 0.85 s (was 0.5) → **T-249**.
**10:02 PM PST Dec 7 (live, human):** his jump charges to full in **0.33 s** (was 0.5, never measured) → **T-246** (B, with T-244).
**10:00 PM PST Dec 7 (live, human):** the C call wheel needs RMB held to move → **T-245** (C, after T-243).
**9:58 PM PST Dec 7 (live, human):** "try this as the new receive hitbox": BoxForward 0.55 (was 0), Thickness 3.9 (was 1.6), BoxUp 0.95 (was 0) → **T-244** (B, first).
**9:35 PM PST Dec 7 (live, human):** "i dont think jump affects the sets" + his jumping level set video: consistent with one launch (a jump only raises the contact) → T-242 (D) revised: no split; the level knot from (D), (A) replaced. A claimed the A-243 spike-tuck exception (0594244).
**9:22 PM PST Dec 7 (live check-in):** **B c119e37 (T-186 part C slice 3: sprint lean + recharge breath + RechargeDrop, pure)** → IN CODE (CI running); part A's wiring notes added. B next: T-242 (C) + (D). A and C silent since 8:35 / 7:57 (claims < 4 h).
**8:50 PM PST Dec 7 (live check-in):** CI green on 3fe8c94 → **the receive flip (A-243) ACCEPTED**; HUMAN.md LANDED. No new commits.
**8:39 PM PST Dec 7 (live check-in + human video):** **A 3fe8c94 (A-243, the receive flip: Rigid 1 + OneStepClose 1)** → IN CODE (CI running; one-step side balls now on the forearms 0.65–0.90, was 1.41–1.98). His level standing set across the court: 61 studs in 1.167 s vs our 65.9 in 1.056 → **T-242 (D)**: jump and standing sets need separate launches (B, with (C)). Header trimmed (27 lines archived).
**8:22 PM PST Dec 7 (live, human):** his half-power look-up set lands ≈ 14.3 studs forward = charge ≈ 0.545 on the full fit's shape → the charge scaling stands (T-242 (C) note).
**8:16 PM PST Dec 7 (live check-in):** **C 2d842a4 (the A-236 redo: no Bash / background limits, no MCP timeout)** → IN CODE. C claimed T-240 part 2 before T-243 existed → T-243 right after part 2. A (receive flip) and B (T-186 C slice 3) still working.
**8:13 PM PST Dec 7 (live, human):** his full-power look-up set lands ≈ 26 studs forward (≈ 81.1° launch at ≈ 94) → T-242 (C) has its target row; B can refit. Grid sent for the half-power test.
**8:05 PM PST Dec 7 (live, human):** C is running again (iteration 66: the human ended the stuck `tail`). His SPIKED picture: a full standing set at max look lands a few studs forward; ours was fitted at 90° but the camera stops at 80° → **T-242 (C) reopened** (B), waiting on his landing distance.
**8:00 PM PST Dec 7 (live, human):** T-243 covers the **bump and the set, not the spike**.
**7:59 PM PST Dec 7 (live, human master prompt):** a buffered set follows the camera at fire time, not at the key release → **T-243** (C, first). C's 9-hour hang: the stuck process is `tail -n +1 -f run.txt` (pid 37336); the human was given `Stop-Process -Id 37336` (his call, not confirmed yet).
**7:54 PM PST Dec 7 (live, human at the PC):** **C is stuck, not working:** its loop window shows iteration 65 started 9:50:55 AM and still open; the session transcript (`667c60f8…jsonl`) was last written **10:57:02 AM** (713 714 bytes), nothing since. Diagnosing with the human (the transcript's last lines next). R-230 CLOSED (CI green).
**7:45 PM PST Dec 7 (live, human):** **the human is at the PC now.** Lane A: after the receive flip, take T-202's 2-client remote-human strip while he is there (it needs him). He is asked to: check C's window (no commit since 9:51), delete the stale Studio `FxMath` twin, and play-test today's changes.
**7:34 PM PST Dec 7 (live check-in):** **B 20180b1 (R-230)** → FIXED IN CODE (closes on green CI); B claimed T-186 part C slice 3. A on the receive flip.
**7:13 PM PST Dec 7 (live check-in):** **B edffccf (T-186 part C slice 2, the dive retime)** → IN CODE (CI running); Q-190 → **A-245** (keep 161 + the hold). B claimed R-230. A on the receive flip.
**6:26 PM PST Dec 7 (live check-in):** **A c9bbc21 (T-211 slice 3)** → IN CODE (the run → charge switch ≤ 720°/s offline; live sole still −0.06 … −0.10 → **R-231**); A claimed **the receive flip** (354b4a4). The 6:10 scheduled run added R-230 (B) + A-244.
**6:09 PM PST Dec 7 (live check-in):** **B 6e57051 (T-236 part B, every Quick at full power)** → IN CODE (CI running): called Quicks never fall back (0 of 168 / 252 / 336), all charge 1, flight ≈ 0.05–0.19 s; default hash unchanged. B claimed T-186 part C slice 2 from the pool.
**5:56 PM PST Dec 7 (live, human picks):** set touch (c) leave it; receive look-up like looking down (he will test); **spike wind-up + tuck follow the SPIKED clip** (the one exception to 12°-a-frame); receive tilt "whichever looks better" → **TiltSide 12 + the flip approved** (A-243, lane A after T-211 slice 3).
**5:22 PM PST Dec 7 (live check-in):** **A 2790e24 (R-229)** → **CLOSED** (CI green; heel corner worst 0.013). **A 973893c (T-211 slice 2, Studio)** → done; Q-189 → **A-242** (fix the run → charge snap as proposed; A claimed it).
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

### T-059 — Idle breathing (human)
- **Status:** IN PROGRESS — **9:25 PM FINAL SPEC built @ 21e5fa7** (A; CI green; reviewed 11:10 AM PST Dec 3): 0.75 / 1.1 Hz, Waist offset rise, arm flare trailing by ArmLag 0.18 of a breath (= 0.24 s at full stamina; a share keeps the arms phase-continuous when stamina drops, accepted), legs-apart `Poses.Idle` (hip roll 9.5: feet 1.577, soles 0.000, toe-out 0), legs identical with the layer on / off; Studio 0.750 Hz, arm lag 0.25 s. **Sprint → settle row PASSED** (A 8c438f5: live rate = idleBreathRate(stamina) within 0.009 Hz from stamina 0.29 back to full, phase continuous, 0 errors). **Left (A-158 + its addendum):** WaistRise 0.2 / Shrug 0 / ArmFlare 12 + row targets and the waist-seam reading. Accepted when those pass. (Was: chest-only revision @ 35d8825.)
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

### T-078 — Spike, SPIKED-style feel: arm whip ×2.5 with no start wait, a wind-up that builds through the whole charge, tuck back on (human)
- **Status:** **ACCEPTED 9:10 AM PST Dec 3** (A 87ca514: arm 2.5 + scaled delays 0.048 / 0.065 / 0.082, the wind-up builds 65 % @ 0.13 → 100 % @ 0.5,
  tuck on at contact + 0.07 → 0.37; Studio full / tap traces + `coord/coder/captures/t078-backview-6.jpg`; Q-112 → A-157: the tuck pose deviation and the
  AngleSpikes narrowing accepted; the SpikeFit touchdown row is to be restated against the live flight hold). Was: OPEN — lane A, right after T-068
  (human 10:25 PM PST: "make those changes once you finish the ability"). Animation pause is lifted for this task only.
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

### T-117 — Test sessions: a free camera for the human while locked, and no frozen human teammate (human 7:12 PM PST Nov 29, confirmed 7:15)
- **Status:** **Autopilot spike-charge follow-up ACCEPTED 3:10 AM PST Dec 1** (A, 2b8c850; harness only): a task with no `charge` holds LMB from the take-off → human spikes charge 1.00 ×4 / 0.71 / 0.67 (was 0.04 ×6); rows at 30 / 60 / 144 + mutation. The remaining aim gap (pitch 0) is **R-170**. **Part 1 (items 1–3: free camera, harness look, exits) ACCEPTED 8:17 PM PST Nov 29 @ 3657927** (4 rows incl. the 8-case mode table, the yaw × pitch sweep = 1 distinct output, real keys moved the root 0.000; CI 46351767362 green). Owed: the human's own RMB-look check (HUMAN.md line; MCP can't fake a mouse drag). **Part 2 ACCEPTED 2:10 AM PST Dec 1** (A dcd3eb5: the autopilot step moved to Input + 1 after the new default control module erased its walk; 21 rallies, 6 spikes = 6 attack tasks, 0 human rejections, parked = 12 bots / humanSlot 0, free-cam capture; real W / D under the lock 0.00). Follow-up (harness only, A, ≤ 45 min): autopilot spikes at charge 0.04 / root offset 1.5–8.8 → press schedule. Was: **Part 2 OPEN** (item 4: parked / autopilot + the 20-rally Studio session), lane [A], then R-111. **Slices 1 + 2 IN CODE, reviewed 2:20 AM PST Nov 30** (A, 9433fda pure Autopilot + f56bdb5 wiring: human-timing schedule, `switch`, `LAND_TIMEOUT`, Studio-only debug remote with a checked `decode`, rows at 30 / 60 / 144). Parked mode = T-118's Spectator park, as A says. **R-126 minor** (stop the autopilot when the slot goes away) before the Studio session. Owed: the session (Bots6 + autopilot 20 rallies, one parked, a free-camera capture). The human watches these sessions.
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

### T-097 — Bots talk to their teammates: a shared intent board, coverage decided together, no fixed defence slots (human)
- **Part 2 CLOSED 2:05 PM PST Dec 3 (A-159 gate not met, C e0d550e): board 0 is the design; board 1 code stays behind `Bot.IntentBoard` 0.**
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
- **Status:** OPEN — **PART 2 A-124 seam slice (a) cause table ACCEPTED IN CODE 6:10 AM PST Dec 1** (C 7dfcb93, CI green; recording only: `BotBrain.auditReadCells` behind `intentAudit.wantCells`, seamAudit off = byte-identical, board 0 phase-0 32ea16e8 unchanged; 6 SeamAudit rows — the cells re-derive `defenceCoverage` to 1e-3 — + 3 mutations; no new top-level local). Board 1: **196 of 216 seam landings (91 %) are shadow cells** (mass 0, kill+tool 42.9 %, 0 dug, 2 members pass the gate), 0 reach gate, 0 lower rank, read spot moved 0.5 % → A-124 (b) is the right next slice. **Next (C): R-171 (claimed) → R-172 (major) → A-124 (b) (keep a shadowed cell at (1 − BlockStopShare), seal row, board 1 vs 0 on bf8c1c09) → R-168 → the gate.** Earlier: **PART 2 A-114 stacked-block slice ACCEPTED IN CODE 4:10 AM PST Dec 1** (C c74496b, CI green: k-th block takes p × (s_k − s_(k−1)), dig under k blocks p × (1 − s_k); board 0 113b5f36 IDENTICAL, s1 = s2 = 0.42 reproduces 38accc9; `Bot.BlockStopShare` 0.62 (re-measured 61.6 %), `Bot.BlockStopShare2` = 0.62 = s1 per **A-128**; board 1 dig still −1.9 vs board 0 → gate not met). Earlier: **PART 2 A-104 `dg` slice ACCEPTED IN CODE 2:10 AM PST Dec 1** (C 325ff0d: pure `BotTeam.gravityDepth`, closed form 37.606 re-checked, equivalence with `pathBlocked` lane by lane, board 0 / 1 hashes unchanged, BlockStopShare stays 0.42). **A-124 order:** A-114 stacked-block slice (claimed) → R-166 → seam cause table + defence read keeps (1 − BlockStopShare) under a block (seal row) → the gate. **PART 2 BlockStopShare slice ACCEPTED IN CODE 4:06 PM PST Nov 30** (C, 38accc9: remaining mass per cell, `blockBoard` join on the discounted gain, `coverage` counts a lone block at share × p; board 0 unchanged; board 1 keep 0 dig 39.3 (−0.2 [−0.9, 0.5]), short cross 7.0 %, but 2+ blocker plans 10 of ~5000). **A-114:** order stays T-123 part 3 → A-104 `dg` → **stacked-block slice (measure `s2`, `Bot.BlockStopShare2`)** → gate; gate report explains the side-out +7.1. Default hash is now 28586d40. **PART 2 A-107 `Bot.IntentKeep` slice ACCEPTED IN CODE 2:10 PM PST Nov 30** (C, 34c8585: keep 0 = a fresh read on a fresh board per plan / commit call, no ticks, R-144 for both values; board 0 hashes unchanged; keep 0 dig 29.2 vs keep 1 30.0 vs board 0 39.5; retasks ≤ 2 without a freeze). **BlockStopShare measured** (9371b9e tools/block_share: board 1 41.7 %, board 0 22.7 %) → `Bot.BlockStopShare` 0.42 (A-113). **A-113:** the real-spike re-auction is met by the spike replan (no third read point); remaining slices on keep 0: the discount → A-104 seam `dg` → the gate. **PART 2 slice 2c (A-106) + R-144 ACCEPTED IN CODE 12:15 PM PST Nov 30** (C, 956536e): the take-off commit reads the defenders where they stand under a new read id and locks; an unpicked member goes back to its planner task. Board 0 hashes unchanged; board 1 dig 30.0 % (best arm so far; board 0 39.5), first-ball cross [12, 18) still 58.8 % vs 2.7 → A-104's gate fails, `Bot.IntentBoard` stays 0. C's `IntentKeep` proposal withdrawn (A-106 answers Q-065). **Next for C:** the real-spike re-auction (A-103 a) → BlockStopShare (A-103 b) → A-104 seam `dg` → the gate, with the cross [12, 18) cause report first. **PART 2 slice 2a IN CODE 4:20 AM PST Nov 30** (C, 05a1525: `BotBrain.defenceCoverage` + the commit audit + tools/intent_table; recording only, the default hash unchanged; 8 / 8 IntentDefence re-run here. Board 1 vs 0, pre-R-110: dig +4.7 pts [3.8, 5.5], reachable misses 15–16 % → 6–7 %, coverage 0.101 → 0.129. **A-101: flip the default in slice 2b's commit if the post-R-110 table passes.**) **PART 2 slice 1 IN CODE 2:13 AM PST Nov 30** (C, 93b2afc: defence from the TeamIntent board behind `Bot.IntentBoard`, default 0 = hash unchanged; next slices switch it on with the phase standard). **Reviewed 2:20 AM (scheduled, A–L):** the options, area, reach gate (run by `tR − 0.1` or the rng-free `diveStart`), humans first, and the wiring into `readSpots` / `commitDefence` match the spec; IntentDefence 6 / 6 re-run here. **A-100:** C makes the BotDriver tick, and the lane-odds snapshot freezes once per attack in slice 2. PART 2 MOVED TO LANE C (12:00 AM PST Nov 30, human OK'd). **PART 1 ACCEPTED 4:20 AM PST Nov 29** (C, 5bff8e7; CI 749 green; TeamIntent 12/12 re-run here incl. the 1000-board row; 8 mutations): pure board, ordered auction by marginal reachable mass, injected `canCover`, CallDelay on plan changes only (A-085 item 3 confirms the reading), hysteresis `Bot.IntentSwitchGain` 0.05, lock at `lockAt`, re-auction per trajectory, humans first as facts, cross-team guard. Nit **R-099** (tie hash overflow) before part 2 is measured. **Part 2 (lane B, wiring) unchanged in the order.** **split (REBALANCE 9:00 PM):** **part 1 lane [C]** = spec step 1 + the 3:45 PM addendum's auction as a **pure `TeamIntent.luau`** module: the board, ordered-auction bidding, CallDelay on plan changes, claims locked at the hitter's commit, re-auction only on a new trajectory, and one board for all kinds. Reach comes in as an injected function `canCover(bot, cell, t) -> bool`, so it doesn't wait for R-063. Rows: the reachability gate, no double claim of the cut, no deadlock / oscillation over 1000 random boards, CallDelay never costs 2×, and visible state only. **Part 2 lane [B]**: wire it into BotBrain / BotTeam with R-063's real reach and replace the four greedy allocators. Was: lane [B], after R-063 (it needs R-063's true reach to know what each bot can cover). Studio look and counts by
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
- **Status:** **PART 3 STEP 3 ACCEPTED IN CODE 3:10 AM PST Dec 1** (B, 85c5a26; CI green; flag 0 `--same` IDENTICAL, default 113b5f36): outside / opposite pins slide toward the setter (≤ `Bot.PinSlideMax` 8, 0.5 steps, first point at the full hand), A-109 capped "Max" fall-back (legacy sets with the flag on: 143 → 0 per 60 matches). Flag 1 vs flag 0 (60 × 4): side-out +19.6, first-ball +25.8, kill +23.4, dig −12.2. **A-126:** flip `Bot.SetByTempo` → 1 once the dig-by-attack-quality split passes (B, after T-129). Studio look owed (lane A, REVIEWS header). Earlier: **PART 3 KILL TABLE + MEDIUM HIT TRACE ACCEPTED IN CODE 7:10 PM PST Nov 30** (B, a65c453 + 9bf634e; measurement only, no bot change, 02c4fe16 unchanged; CI green on 9bf634e): the flag-1 kill gap is the Medium tempo (hitter plans 0.017–0.03 s after the set touch → half-charge jump, contact y 14.6, power ~122). **Next (B): A-116 step 1 = the setter-call rule, then step 2 = full-spike target height capped by the set's reach**; the pin slide / capped fall-back only if step 2's reach table still needs them. **PART 3 MaxSpeed 56 ACCEPTED IN CODE 4:06 PM PST Nov 30** (B, d40fd57; the human's Q-066 (c)): a 45° full set returns to hand height at 43.55 studs in 1.179 s (Architect re-solved: linear drag k 0.12, g 65.6 → 43.549 / 1.1794; 51 → 36.412). TempoHigh 1.05 kept (at 1.3 the outside's window 0.82–1.21 s is missed). Flag 0 bit-identical (325026de on its tree); flag 1 side-out +11.9, first-ball +7.3, kill −4.8 [−5.7, −3.8] → A-108's rule still fails, `Bot.SetByTempo` stays 0. Middle share 46.8 → 7.9 %: B's next T-096 unit starts with the kill-by-option × tempo table (existing logs, no new sweep) before the pin slide. HUMAN.md feel-test line added by B. **PART 3 SLICE 2c (TempoHigh 1.05) ACCEPTED IN CODE 2:58 PM PST Nov 30** (B, 6dc3c8f; CI green cc3e685; flag 0 untouched, flag-1 side-out +10.5 / kill −5.1 vs flag 0, High 8 %, fall-back 5.6 %). Pinned at MaxSpeed 51: **B's next unit is MaxSpeed 56** (re-pin SetByTempo, re-measure 1.3 vs 1.05 at 56, flag-0 + flag-1 phase standard vs 325026de), then the pin slide → capped fall-back → the setter-call rule. **PART 3 SLICE 2a ACCEPTED IN CODE 12:15 PM PST Nov 30** (B, 6baf6b5: `BotDriver.chargeStale`; the 8538 flag-1 invariant gone, flag-0 hashes unchanged). It fixes R-147 items 1 + 3; **R-147 item 2 stays open** (a charging bot must not drop its charge for a non-jump task or a later retime: keep the jump task / carry the charge — see R-147's status). Slice 2b next: R-148 (claimed 11:55) + R-147 item 2 → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure. **PART 3 SLICE 1 ACCEPTED IN CODE 11:20 AM PST Nov 30** (B, 5e12058; CI green on 65eb585): bots set by tempo behind `Bot.SetByTempo` (default 0; flag-0 phase hashes bit-identical to R-137's). `BotTeam.tempoOrder`, `BotBrain.tempoLaunch` (setLaunchFor), `setContact` (plan from the set-box entry: the 1.37-stud miss is gone), (hitter, tempo) options scored on each tempo's flight, the player's charged set through the same TouchService path. Q-066 → **A-108 + A-109**. **Slice 2 (B, claimed 11:00):** R-147 → R-148 → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure; then multi-blockers (through C's board), jump sets, no-locked-roles, misreads. Earlier: **PART 2 ACCEPTED 10:05 PM PST Nov 28** (A, b7f3a9f; CI 720 green): hold F / R to charge, release to set, buffered release (`Set.BufferTime` 0.1; the human's feel check decides whether it should be 0.5 like the receive), the HUD charge bar ("Set" between Receive and Jump), and diving sets (a press in the open dive window charges; the auto pop is held back; the recovery cancels). 13 SetInput rows at 30 / 60 / 144 plus mutations; Studio feel Pass; HUMAN.md feel line. **Next: part 3 (B: bots set by tempo with setLaunchFor).** Earlier: **PART 1b ACCEPTED 8:40 PM PST Nov 28** (C, 52bdb6d; CI run 712 green): set = camera look (pitch included) × lerp(`Set.MinSpeed` 20, `Set.MaxSpeed` 51, charge) × power, with no clamping, binning or snapping. The apex / pitch TUNEs are gone. `setLaunchFor` returns nil outside MinSpeed..MaxSpeed × power. A diving set is accepted on the lunge path, and that dive's pop is marked used. The "1" tap rises 2.98 studs and lands back on the hands. The pitch-binning mutation fails 6 rows. The legacy nil-charge path stays only until the bots move over in part 3. **Next: A's part 2 (client) after T-106 part 2; B's part 3 (bots solve the tempo with setLaunchFor).** Earlier: **PART 1 ACCEPTED 8:10 PM PST Nov 28** (C, 3783a8b): `buildSet` with charge → distance and pitch → apex, travel solved with drag; the legacy set is kept for nil charge; an optional `setCharge` field is parsed and clamped. Rows: an 11 × 5 table, client = server to 1e-6, jump set = shifted path, mutation. Q-033 → A-071 (keep the contact-height end; part 2 must check a standing quick is **hittable**). **Part 2 (A client + feel) is unblocked; part 3 (B) waits for T-104 / 9d.** OPEN.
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

### T-092 — Stillpoint map models a defender who is mid-dive (A-051 / Q-018)
- **Status:** OPEN — **slice 2 + R-152 ACCEPTED IN CODE 4:06 PM PST Nov 30** (A, 84f1f41: MatchSim `mapDefenders` fills `dive`, the passive-diver stop-gap is gone, `pickContacts` checks the dive box; 20 pre-dive matches 0 invariant failures, 110 live divers on the map at a pick, 1 blue `"dive"` pick played; **default hash 325026de → 28586d40**). Left: **R-153** (B, claimed) and the Studio Pass (A, incl. R-152's server-payload row). **Slice 1 ACCEPTED IN CODE 3:10 PM PST Nov 30** (A, 84c1d20: payload `dive`, `parseDive`, the window-clipped dive box on the lunge, no receive / block box for a diver; CI green on da156a0; brute-force table 0 mismatches). **R-152** (minor, A: a player diver's `start.Y` must be the lowered dive root, `DiveMath.diveRootY`) goes in before or with **slice 2** (A: MatchSim `mapDefenders` fills `dive`, the stop-gap special cases go, 20 pre-dive matches with 0 map-vs-reality failures, hash reported). **R-153** (minor, B) puts the bots' dive root at the same lowered height. Studio Pass owed (lane A). Was: lane [B] (pure StillpointMath + payload fill), after T-090 part 7. Map check in Studio by **lane [A]**.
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

---

### T-123 — Faster loops without losing checks: smaller reads, no bookkeeping commits, affected-tests pre-commit, early-stop sweeps (human 2:40 PM PST Nov 30)
- **Status:** **PART 3 STOPPING RULE ACCEPTED IN CODE 2:10 AM PST Dec 1** (C 1bd047a, CI green; A-123: keep the α / m last look, quote both lines). Every phase-standard comparison now uses `--early-stop default` (or the task's margins). **Remaining:** only the Architect's 24 h commit count vs 305 (~3 PM PST Dec 1). **PART 3 SLICES 0b / 0c / 0d ACCEPTED IN CODE 7:10 PM PST Nov 30** (C, 1121116 / 5b78ee4 (+ A's e2dc63c spec fix, R-158) / f400dcd; CI green on 9bf634e): `--same` smoke checks (header minus sha / configHash, every event line, stops at the first differing phase); input-hash baseline cache (match_record's static closure + rokit.toml + per-phase argv with params by content; a hit re-runs one seed × phase bit-identical or drops the entry); `--metrics-only` digests give the log run's hashes / tables (8 × 4: 113 → 93 s, 55 → 3.7 MB). Slice 0a: CRN switch default off (A-115). **Remaining: the stopping rule (C, claimed) + its replay check.** **PART 2 AMENDMENT (content-hash result cache) ACCEPTED IN CODE 4:16 PM PST Nov 30** (C, f77daa4; **CI green** checks + slow 1–3, re-checked by the 5:10 PM hourly; residual not raised: a non-spec module that memoizes a computed-path read in a module-level table would hide that read from later tests' dep lists — none exists today; keep `fs` reads in specs / at call time): TestCache (static closure + recorded fs reads; process / outside-repo / budget rows never cached; failures never cached), shared dir outside the clones, check_all uses it by default, `--full` / CI / `--host` don't; 15 rows incl. end-to-end + mutations. check_all 266 s → **16 s** on a cached tree. C is on part 3 (slice 0a = CRN). **PART 2 (require-graph selection) ACCEPTED IN CODE 3:50 PM PST Nov 30** (C, c07277b; CI green): TestImpact graph (424 modules, path-literal reads, DYNAMIC_OK list), smoke set, full fallbacks, `--select`, check_all affected / `--full`, CI full suite + failing-test summary, CLAUDE.md block; mutation row. Measured step 4: tools change 350 → 4.5 s, BotBrain 350 → 216 s, Config = full. **The 3:45 PM amendment (content-hash result cache, shared across clones) is claimed by C (30705fa)** — it is what cuts the BotBrain / Config / post-rebase cases. **PART 1 ACCEPTED IN CODE 3:06 PM PST Nov 30** (A, da156a0; CI was queued at review — re-check): per-lane STATUS-A/B/C (seeded with each lane's open-item entries) + CLAIMS-A/B/C, STATUS / CLAIMS / RUN_RESULTS / answered Qs archived verbatim in `coord/coder/archive/`, coder-prompt reading diet + "STATUS in the code commit, no sha follow-ups", coder-loop.ps1 headers and lane_host / lane-host.ps1 moved to CLAIMS-<lane>, CoordFiles lint + CommitGuard rows. Coder-side coordination went 16,334 → 1,827 lines. Owed: the 24 h commit count vs 305 (Architect measures ~3 PM Dec 1). Was: OPEN — **part 1 lane [A]** (offline; A's Studio work waits on MCP anyway), right after R-150 + R-151. **Parts 2 + 3 lane [C]**, right
  after the T-097 part 2 slice C is in. The human chose all four speed-ups (AskUserQuestion, 2:40 PM: "Shrink reading, No bookkeeping commits,
  Affected tests only, Early-stop simulations"). The Architect side of part 1 is done (2:45 PM): TASKS / REVIEWS / ANSWERS / STATE history moved
  verbatim to `coord/architect/archive/` (TASKS 4434 → ~1300 lines, REVIEWS 3292 → ~380, ANSWERS 1403 → ~790).
- **Why (measured 2:35 PM on main):** 305 coder commits in 24 h, 59 of them bookkeeping only ("STATUS sha after rebase", "final sha", "check_all
  after the rebase"). `check_all` averaged **319.7 s** over the last 38 runs. Each coder job reads ~25,000 coordination lines (STATUS.md alone
  14,398) before it starts. **None of these changes removes a check:** the full suite still runs on every push (CI), and a borderline sweep
  still runs to 60 × set.
- **Part 1 — reading diet + no bookkeeping commits (lane A; tools/ + coord/coder/ only):**
  1. `git mv coord/coder/STATUS.md coord/coder/archive/STATUS-to-2026-11-30.md`; same for CLAIMS.md and RUN_RESULTS.md (results of X-001..X-011).
     New **`coord/coder/STATUS-A.md`, `STATUS-B.md`, `STATUS-C.md`** and **`CLAIMS-A.md`, `CLAIMS-B.md`, `CLAIMS-C.md`**: each coder writes only its own
     lane's files (no more STATUS.md rebase conflicts between lanes). Seed each STATUS-<lane> with that lane's newest entry for every item still
     open in TASKS / REVIEWS (copied verbatim), and each CLAIMS-<lane> with its unreleased claims. QUESTIONS.md: move every Q that has an A-### to
     `coord/coder/archive/QUESTIONS-answered.md`; keep the open ones. `RUN_RESULTS.md` restarts empty with a pointer.
  2. **`tools/coder-prompt.md` step 3** reads only: TASKS.md down to the first `---` (rules + order lines) **plus** the `### T-###` section of the
     item it picks (grep, don't read the file whole); REVIEWS.md (open items only now, short); ANSWERS.md entries the item cites (grep by ID,
     plus the newest ~5); its own `STATUS-<lane>.md` last ~150 lines; all three `CLAIMS-*.md`. **Never read `coord/**/archive/**` whole: grep it
     for an ID.** Same text in the coder-loop.ps1 / .sh header if it names STATUS.md / CLAIMS.md, and in PROTOCOL's wording (the Architect has
     updated PROTOCOL.md already).
  3. **The STATUS entry goes in the same commit as the code.** Heading `### T-### — DONE (Coder X)` with no sha (the commit's own subject starts
     with the ID; the Architect reads the sha from `git log`). That commit also releases the claim. **No follow-up commits** for "STATUS sha",
     "final sha" or "checks after the rebase": when a rebase before the push brings in code, re-run the checks, push if green, and put one line
     ("post-rebase check_all green, <n> tests") at the top of your **next** STATUS entry. Claims stay a one-line commit (they prevent double
     work), but into `CLAIMS-<lane>.md`. The commit guard already lets a coord-only change through and doesn't fingerprint coord/** (T-113),
     so adding STATUS to a checked commit needs no second check — confirm it with one CommitGuard row.
  4. **Rebase note for B and C when part 1 lands:** a rebase that hits "STATUS.md deleted in HEAD, modified by you" → put your new entry into
     your own `STATUS-<lane>.md`, `git rm coord/coder/STATUS.md`, continue. Same for CLAIMS.md. Say it in your STATUS.
  - **Rows:** CommitGuard row "code + coord/coder/STATUS-A.md in one commit after check_all → allowed; then a STATUS-only edit → allowed";
    a lint row in the existing coord-format spec (if any; else a tiny `tests/CoordFiles.spec`) that STATUS-<lane> headings end with their own lane.
  - **Measure and report:** lines read by step 3 for a typical item (before / after), and the commit count of the next 24 h vs 305.
- **Part 2 — affected tests before a commit, the full suite on every push (lane C):**
  **⚠ AMENDED 3:45 PM (C claimed part 2 at ~3:1x; read this before building): content-hash result cache instead of diff-only selection.**
  An audit found (a) `Config.luau` is in 157 of 179 spec closures, so a diff-based selection runs nearly everything for any Config edit;
  (b) some specs read files with `fs.readFile` / `process.exec` (EngineCloud, OwnerMenu, the lint specs) that a require graph can't see.
  Build it this way instead:
  - **Dynamic dependencies (Ekstazi-style):** tests/run wraps `require`, `fs.readFile` / `fs.readDir` and `process.exec` while a spec runs and
    records the exact files it touched (plus the runner / Lune version). Key = hash of (spec file + every touched file's bytes + the runner).
  - **Result cache** `.cache/testcache/<key>` = pass + duration. Before running a spec, recompute its key from the recorded dependency list:
    unchanged and passed → skip ("cached"). Changed, new, or never recorded → run (and re-record). A spec that fails is never cached.
  - **Shared between the three clones** on the PC: a cache dir outside the clones (`%LOCALAPPDATA%\ProjectNET\testcache`, override with an env
    var), written atomically (temp + rename, never under src/). Keys are content hashes, so sharing is safe.
  - **After a rebase** only specs whose inputs the rebase changed re-run — this is where most of today's 34 re-runs/day go.
  - The require-graph selector from items 1–2 is then only the fallback for specs with no recorded list yet; the full-run fallbacks in item 2
    still apply. `--full` ignores the cache. CI ignores the cache (full suite, always).
  - **Extra rows:** a spec that reads a fixture file re-runs when only that fixture changes; a flaky / wall-clock-budget row is marked
    `nocache` and always runs; a mutated module two requires down → the dependent spec re-runs and fails.
  1. Pure `tests/TestImpact.luau` (+ spec): the require graph of `src/**`, `tests/**` and `tools/**` (parse every `require(...)` the way the test
     runner resolves it, Rojo paths included). Input: changed files (`git diff --name-only $(git merge-base HEAD origin/main)` + staged + untracked
     under the guarded roots). Output: every spec that reaches a changed file through any number of requires, every changed spec, and a fixed
     **smoke set** (CommitGuard, the default-hash MatchSim row, the fast tier's Config sanity rows; coder picks ≤ 30 s, listed in the module).
  2. **Full run instead** (no selection) when: the graph can't resolve a require in a changed file; a changed file is outside src / tests /
     tools (rokit.toml, selene.toml, stylua.toml, `*.project.json`, `.github/**`); the test runner / test_all / CommitGuard itself changed; or
     the selection is > 60 % of the specs anyway. Print why.
  3. `lune run tools/check_all` = stylua + selene + analyze (all files, as now) + **affected test_all** + rojo build; `--full` = today's run.
     The pass file records the mode and the selected spec list; the commit guard accepts either pass for the same fingerprint. check_all
     prints `[check_all] affected: <k> of <n> specs (<reason>)` so STATUS can quote it.
  4. **Safety net:** `ci.yml` keeps running the **full** suite on every push to main (it does today; don't change that). Add a ci.yml step
     summary line with the failing spec names. **Rule (into PROTOCOL by the Architect when this lands):** a red CI on main is a blocker for the
     coder whose commit turned it red; it fixes it before anything else. The Architect checks CI on every check-in.
  5. **CLAUDE.md:** replace the four-line check block with `lune run tools/check_all` (affected by default, `--full` before a release / when
     asked) + "CI runs the full suite on every push; a red main is your blocker". The human approved the change at 2:40 PM.
  - **Rows:** graph over fixture files (A requires B requires C: change C → specs of A, B, C selected; change an unrelated D → only D's spec +
    smoke); Rojo-path and `script.Parent` requires; a changed `tests/helpers` module selects its dependents; each full-run fallback; **mutation
    check:** flip one sign in a module two requires below a spec → the affected run fails that spec.
  - **Measure and report:** check_all wall time on the PC for (a) a one-file tools change, (b) a BotBrain change, (c) a Config change, before /
    after, and the specs selected. (b) still pulls in MatchSim's slow specs; that's expected; say the number.
- **Part 3 — early-stop phase-standard comparisons (lane C, tools/sim_sweep + a pure tests/SeqTest module):**
  **⚠ AMENDED 3:45 PM (sim audit, 20-seed test + simulation of the stopping rules):** do these first, they are cheaper than the stopping rule:
  - **(0a) Turn CRN on in sweeps.** match_record / sim_sweep never set `crn` (T-108's streams exist). With CRN off the two arms' side-out was
    uncorrelated (r −0.15, SD of the difference 11.0 over 20 seeds); with CRN on r +0.38, SD 8.3 → ~40 % fewer seeds for the same CI.
    Confirm on 60 seeds × 4 phases (report r and the paired SD both ways); if confirmed, CRN on is the default for every comparison. It
    changes hashes: new default hashes reported once, old hashes kept as `--crn 0`.
  - **(0b) Hash checks with a smoke run:** a "flag 0 / refactor, nothing changed" claim = 8 seeds × 4 phases bit-identical to the cached
    baseline, plus CI's own default-hash rows. 11 of B's 22 sweeps in 48 h only proved "unchanged".
  - **(0c) Baseline cache by input hash, not sha:** key = hash of the sim's inputs (src/shared bot / sim modules, Config, params file, seeds,
    phases, length, fps). An unrelated commit on main no longer forces a baseline re-run (6 re-runs in 48 h). Verify a cache hit by re-running
    one seed.
  - **(0d) `--metrics-only`:** compute the metrics while the match runs and skip writing the full log (−18 % per set); re-record only the
    seeds a report needs (deterministic).
  - Then the stopping rule below, **with** an equivalence / futility stop (with no real effect, efficacy-only stopping saves nothing) and a
    correction for the number of metrics declared. Looks every 5 seeds are fine (simulated mean seeds at a 5-point effect: 23 vs 29 with 4 looks).
  1. `--phases 4 --against <dir> --early-stop <metric>:<margin>[,...]` (declared up front on the command line, never chosen after a look). The
     sweep runs seeds in **looks of 10 sets** (all 4 phases each), in the same seed order as a full run, so a stopped run is exactly the prefix
     of the full one (row). Max 6 looks = the current 60 × set.
  2. After each look, per declared metric: the paired difference (this − baseline) clustered by seed, as `PhaseSweep` does now. Stop with
     **"differs"** when |z| crosses an **O'Brien-Fleming** boundary for 6 looks at two-sided α 0.05 (pre-computed constants in Config-free
     `SeqTest`, documented); stop with **"same within margin"** when the repeated-confidence interval at that look lies inside ±margin
     (two one-sided tests). Otherwise go on; at look 6 the verdict is the plain 95 % CI, as today. Report the look, n sets, the estimate and the
     adjusted CI.
  3. **Hash checks fail fast:** a run that is supposed to be bit-identical (flag 0, refactor) stops at the first set whose hash differs from the
     baseline's and says which set. An identical claim still needs all 60.
  4. **Rows:** 10,000 synthetic null runs (difference 0, the real per-set SD) → "differs" ≤ 5.5 %; a true 3-point side-out difference stops
     before look 6 in most runs (report the share); the prefix row; the boundary constants against a published table to 3 decimals.
     **Replay check:** the last 5 real 60 × set comparisons in STATUS (A-101's gate, A-108's tempo rule, R-110, …) run through the rule from their
     per-seed files: report the look each would have stopped at and whether the verdict matches the full run's. A mismatch → keep the full
     60 for that decision type and say so.
  - Coders B and C use `--early-stop` for every phase-standard comparison once accepted, quoting the declared margins (default side-out
    ±1.5 points, kill / dig ±2 points unless a task says otherwise).
- **Acceptance:** [ ] part 1: per-lane files, prompt diet, STATUS in the code commit, rows; measured lines read and commit count [ ] part 2:
  TestImpact + rows + mutation; check_all affected / --full; CI full suite intact; CLAUDE.md block; measured times [ ] part 3: SeqTest + rows;
  replay check on 5 real comparisons; sim_sweep `--early-stop` documented in its header.


### T-125 — Per-iteration metrics for the coder loops (workflow audit 3:45 PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 5:49 PM PST Nov 30** (A, 5020a5f; CI green): json output + same LOOP_RESULT rule, IterLog rows + mutation, iter_report; also fixed a T-124 Loader.override bug. **Owed:** the loops only use it after their next restart (the human's); then the iter_report table in STATUS-A. Was: OPEN — lane [A], after T-124.
- **Why:** nobody can see where an iteration's time goes, so every speed-up is a guess. Claude Code's headless mode reports it.
- **Spec:** run each iteration with `--output-format json`; parse `LOOP_RESULT` from `.result` (same behaviour as now); append one line per
  iteration to `logs/iterations-<lane>.jsonl` (gitignored): start, end, `duration_ms`, `num_turns`, token / cache-read counts and cost if
  present, LOOP_RESULT, HEAD before / after. A tiny `tools/iter_report.luau` prints per lane per day: iterations, median duration, turns,
  WORKED / IDLE counts. The loop must keep working if a field is missing.
- **Acceptance:** [ ] json mode with the same LOOP_RESULT handling [ ] jsonl log [ ] iter_report output pasted in STATUS after a few hours.

### T-126 — The owner edits hitboxes (and tuning) in the live game; it applies to every player in that server (human 6:55 PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 7:10 PM PST Nov 30** (A, 02c2293; CI was running): Tune.canEdit(isStudio, allowLive, isOwner), AllowLiveTuning true, TuneService gate = OwnerService:IsOwner (creator path + PlaceOwner removed), client tools follow, OwnerLint rows. Owed: the 2-client replication row in Studio + the human's live check after republish. Was: OPEN — lane [A] NEXT. Small. Human: "make it so i the owner can
  change hitboxes in live games and it apply to all players".
- **Today:** the Hitbox Editor and Tuning are Studio-only: `Tune.canEdit(isStudio, Config.Debug.AllowLiveTuning = false, isCreator)` in
  TuneService:47, TuneMenuController:355, HitboxEditorController:937. Live, the owner menu says "not available to you here".
- **Spec:**
  1. **Live access = the owner only** (`OwnerGate.isOwner` by `Config.Owner.UserId` = Peter3ta, T-122), not "place creator" and never a
     friend. New `Tune.canEdit(isStudio, allowLive, isOwner)` = `isStudio or (allowLive and isOwner)`; set `Config.Debug.AllowLiveTuning = true`.
     The server (TuneService) decides on every request with the same rule (the authority); the client only hides / shows the tools.
     Remove the creator path (`PlaceOwner.isCreator`) from this gate (T-122 said revisit when live tuning is turned on: this is it).
  2. **Applies to everyone in the server:** the server already owns Tune values and replicates them (Tune.Changed on every client, bots read
     through Tune): confirm with a 2-client row that a hitbox change by the owner reaches the other client's hit checks and visuals at once,
     and that bots use it on their next plan.
  3. **Per-server, not saved:** a new server starts from the published Config. The editor shows a short note "Live change — this server
     only; Export to keep it" and keeps its Export button (the text for tools/tune_apply). On the owner leaving, values stay as they are for
     the rest of that server (say so in the note).
  4. **Safety:** TuneList ranges and the existing type / rate checks stay; a friend firing the remote gets `owner_only` (malformed-payload
     + non-owner rows); the hitbox debug visuals stay owner-only.
- **Rows:** canEdit table (studio / live owner / live friend / live owner with the flag off); TuneService refuses a non-owner live; the
  owner's change replicates (2 clients in Studio, Clients and Servers); a OwnerLint-style row that no client path grants access without the server.
- **Then tell the human** (HUMAN.md) to republish, and how to use it: Owner menu → Tools → Hitbox Editor in the live game.
- **Later (not this task, asked the human 6:55):** keep the owner's live changes across servers (a DataStore) with a "Reset to published" button.

### T-128 — A solid net for players: nobody walks, dives or jumps through to the other side (human 7:14 PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 9:15 PM PST Nov 30** (A, 95b5e18; CI running at review; Studio rows run by A): CollisionService + CollisionGroups (root-only wall, characters never collide with each other, NetWall ↔ Default off), wall from Config, dive lunge cut at the wall, bots clamped to |X| 0.6 (Court.netClear). Was: OPEN — lane [A], small. Human: "add a hitbox for the net so players cant go
  through it". Today the net is a mesh with CanCollide false (CourtService:15) and nothing stops a character crossing X = 0.
- **Rules (Architect's reading; told the human, he can correct):**
  1. An invisible solid wall in the net plane (X = 0), covering the court width + `Court.NetOverhang` on both sides, from the floor to
     **well above the highest jump apex** (net top + RunMaxHeight + margin; a Config number, e.g. `Net.WallTop`), thin (`Net.WallThickness`,
     ~0.4 studs). So players can't walk under, dive through or jump over to the other side.
  2. It stops **characters only** (players, bots, practice dummies): a `CollisionGroup` "NetWall" that collides with "Characters" and
     nothing else. **The ball never touches it** (BallService's own net / tape rules stay the only ball physics), nor do replay rigs,
     spectators parked off court or hitbox visuals.
  3. **Arms may reach over** (a block or a hit over the net is legal): only the character's body collides; set the wall to collide with the
     root / torso parts only, or keep R15 limbs in a non-colliding group (they are CanCollide false today; keep it so).
  4. **Bots and the sim obey it too:** BotDriver / MatchSim clamp every bot root to its own side (`|X| ≥ wall half-thickness + root
     half-width`) on run, glide, lean and dive; a planned target across the line is clamped on its own side. Report the default hash change
     (expected only if a bot ever crossed; if it never did, the hash stays — say which).
  5. **Not a fault by itself:** pressing against the wall is not a net touch; the existing `NetTouchFault` rule (GDD 3.13) stays as it is
     (check it doesn't start firing on wall contact; a row).
  6. **Added 8:12 PM (human): no player-to-player collision.** "turn collision off for players, whenever u dive u crash into another
     player and it messes stuff up." Characters (players, bots, dummies) never collide with **each other** (the "Characters" group doesn't
     collide with itself), but still stand on the floor and still hit the net wall. Set on every character part at spawn / respawn /
     avatar load (and parts added later, e.g. accessories), on the server. Touches, blocks and hitboxes are unaffected (they're our own math,
     not physics). Row: the collision-group table includes Characters ↔ Characters = false; Studio: two players / a bot dive through each
     other with no bump.
- **Rows:** wall geometry from Config (top above the run max apex, full width + overhang); collision-group table (character ↔ wall yes, ball
  / replay rig / visual ↔ wall no); BotDriver clamp at 30/60/144 fps for run, glide, lean, dive toward the net; MatchSim 0 roots across.
  **Studio:** a player walks, sprints, dives and full-charge running-jumps into the net from both sides — never ends on the other side; a
  block reaching over still touches the ball; the ball still crosses / hits the tape as before.
- **Then** HUMAN.md "republish" line.

### T-129 — Dives go 50 % farther (human + his tester, 7:5x PM PST Nov 30)
- **Status:** **ACCEPTED 7:46 AM PST Dec 1** (R-172 closed: dive stats 0 / 0 / 0 in Studio, CI green on 221728b) — **Studio rows PASSED 7:10 AM PST Dec 1 (A 3f4cef4: lunge 21.82–21.89 studs, peak 118–120 studs/s, standing at +1.20 s; net row never crossed at 60 / 30 fps, worst bounce 0.137; pose timeline identical to 14 — "lean-and-skate" for the first ~14 studs, reported not changed, fine). R-172 step 1 in (B 48789e4); ACCEPTED when R-172 step 2 + its Studio stats row pass.** Earlier: **IN CODE 6:10 AM PST Dec 1 (B 367b2dc, CI green), not accepted yet: R-172 (major) + the Studio rows (A claimed 949aad6).** Checked: `Dive.Distance` 21, Duration 0.35 (peak 120 studs/s), TouchService comment + Dive / HistoryStamp rows re-pinned; A-127 all items — the R-070 row pins Dive 14, the contrast row's `BotBrain._noStickyForTests` is read only at the auction's `stickyIntercept` call site (default false, restored on error), MAX_RALLY 180 + long-rally counts in every summary (> 60 s: 1 of 240 sets, max 60.1 s), JumpSet floor + mutation; HUMAN.md line. **New default hash bf8c1c09** (vs 32ea16e8: kill −13.7, dig +12.4, side-out −1.5 no verdict). R-172: the root-report bound still assumes the lunge's average speed (every human dive now falls back to the server root). Was: **B, done in WIP (`coord/coder/wip/T-129-B.patch`), blocked only on Q-082 → answered by A-127 (4:10 AM PST Dec 1): pin Dive 14 in the R-070 row + a contrast check; MAX_RALLY 180 and the JumpSet tight-pass row accepted.** Numbers in the WIP: default hash 6b632273, kill −13.5, dig +12.5, side-out −0.6 (ns). Studio rows (A, after it lands) in A-127. Was: **first free coder** (any lane), small. Human: "make dives go a longer distance id say 50 percent farther".
- **Do:** `Config.Dive.Distance` 14 → **21** (TuneList range: widen the max if 21 is outside it). Keep `Dive.Duration` 0.35 (the dive gets
  faster, as a longer lunge in the same time); if the dive pose / pancake fit (T-106) or the dive box (`BoxForward`, `HitWindowAfter`) look
  wrong at 21, say so in STATUS with numbers, don't silently change them. Bots use the same Config: their dive reach grows too (no
  handicap; PERFECT BOTS) — re-pin rows that pin 14, report the new default hash and the 60 × set dig / side-out change vs the current
  default (`--early-stop` if landed). HUMAN.md "republish" line. Studio row when MCP is up: a dive covers ~21 studs, lands, recovers.

### T-130 — The Stillpoint ability must not bypass blocks (human 7:5x PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 9:42 PM PST Nov 30** (C, 161ffe6): rows (a)–(d) + map = block + mutations; **0 bypasses**, no fix needed; new tools/pick_block_share for the 60 × set share; a sim-vs-live note for B (defenders go passive after a pick in MatchSim). CI red only from the STATUS heading lint → R-160. Was: OPEN — lane [C], after T-127. Human: "check to make sure that using the ability
  doesnt bypass blocks". (His tester also said the bots "cut through blocks" — include bots' spikes in the check.)
- **Check, with rows:** a Stillpoint spike (freeze → pick → hit, `CheckSpikeContact` + the post-freeze spike) whose path crosses a raised
  blocker's box at the net is **blocked exactly like a normal spike** at the same contact point and power (BlockResolve on the rewound
  path, T-089; the freeze window, A-049): table rows for (a) a blocker in the air before the freeze, (b) a blocker rising during the
  freeze, (c) a blocker landing during it, (d) a pick whose straight path misses the box but whose real (curved / dropping) path crosses
  it. Same for a bot's spike (MatchSim) and a normal player spike (control). Also check the coverage map: a **blue** (open) cell must not
  sit behind a blocker's box on the real path (if it does, that's the map lying, fix the map).
- **Result:** if any row shows a bypass → fix it in the same unit (server is the authority) + mutation; else report "no bypass" with the
  table. Either way, report the share of Stillpoint spikes blocked vs normal spikes over 60 × set (bots).

### T-131 — Matches: best of 3 sets (25 / 25 / 15, win by 2), teams swap sides after every set (human 8:05 PM PST Nov 30, confirmed)
- **Status:** ✅ **ACCEPTED 11:08 PM PST Nov 30 (live; recorded 11:15 scheduled)** — slices 1 / 2a / 2b in code (C d6d364c, 79409ab, e5ea169; CI green) + the 2b Studio rows (A 454b32e, Play Solo, 40 rallies, 0 errors, lag 0.1 row clean). **Owed: the human's 2-client look** (HUMAN.md, MCP runs Play Solo only). History: OPEN — **slice 1 ACCEPTED IN CODE 10:10 PM PST Nov 30** (C, d6d364c, CI green: pure `Rules.newMatch / setTarget / setWon / matchPoint / firstServer / sideOf / teamOn`, 11 Rules rows incl. 24-24 → 26-24, 14-14 → 16-14, 2-0, 2-1; MatchSim `matchFormat` + `length match` with the side swap, replay-identical + mutation; `length set` hash **04d098c6 unchanged**). GDD 3.13 updated. **Slice 2a claimed by C** (live flow) per **A-119**; slice 2b = the physical side swap of humans; owner set-score Studio row owed (lane A). Was: OPEN — **lane [C]** (server MatchService / Rules + a scoreboard line; A does the HUD bits if C can't test them), after T-130.
- **Rules (human-chosen):** sets 1–2 to **25**, set 3 (deciding) to **15**, every set **win by 2**, match = first to **2 sets**. After each
  set: both teams **swap court sides** (every player, bot and the serve order), a short pause (`Rules.SetBreak`, ~5 s, a "Set 1 — Team 1"
  banner), the scoreboard shows sets won + points. Set 3: first serve by the team that didn't serve first in set 1. Match end → existing
  `MatchEndDuration`, then a new match.
- **Config:** `Rules.SetsToWin = 2`, `Rules.PointsToWinSet = 25`, `Rules.DecidingSetPoints = 15`, `Rules.WinBy = 2`, `Rules.SetBreak`; the
  pure Rules module decides set / match end (table rows incl. 24-24 → 26-24, 14-14 → 16-14 in set 3, 2-0 and 2-1 matches).
- **MatchSim** plays the same format when asked (`length match`), so bot sweeps can run full matches; side swap must not change bot hashes
  for `length set` runs (rows).
- **Studio (A):** a quick owner-command "set score 24-23" debug (owner only) to see a set end, the swap, the banner, set 3 to 15.

### T-132 — Auto positions 1–6 before every serve + the owner locks a player's role (human 8:05 PM PST Nov 30, confirmed; image "AUTOS")
- **Status:** OPEN — **slice 2 Play Solo rows PASSED 2:10 AM PST Dec 1** (A e03a7f3: spot + 0.25 s fade, side-out rotation to the serve spot, rolelock L → slot 6, FadeTime 0 = no fade, set swap mirror, lag 0.1 one jump at +0.148 s with no snap back). Still owed: the 2-client fade look + R-163 bumped-human row (second human needed), the hold question (HUMAN.md). Was: **slice 2 ACCEPTED IN CODE 1:10 AM PST Dec 1** (C 92241be, CI green: `rallySpot` (server left to the serve code, R-056 extras 3 studs deeper on the role line), `BotService.autoPlace` after the roster / placeHumans / SettleAll / ClearAll and before the start formation, bots at rest then their base task, humans via `PracticeService:Place` only when `moves` (> 0.5 stud) + `Net.AutoPosition` to that player only, client fade on RenderStepped dt (`Match.FadeTime` 0.25, TuneList); R-163 fixed + CLOSED; roster logs say Team 1 / 2; no sim event change). **Owed:** A's Studio rows from STATUS-C (incl. lag 0.1 and FadeTime 0 / AutoPositions off; the 2-client fade look goes to the human with the T-131 one). **Decision on C's note:** the human server keeps GiveServe's z = 0 serve spot (practice shares it; the server may walk the baseline before the toss anyway) — no change unless the human asks. Still open: the hold question (HUMAN.md), B's start-formation call. Was: **slice 1 ACCEPTED IN CODE 11:08 PM PST Nov 30** (C acffd8f, CI green; re-checked 11:15: `Match.Spots` vs the image —
  1 / 6 / 5 back at x 0.7, 2 / 3 / 4 front at x 0.25, r +0.6 = the team's right; `slotAt` = clockwise side-out; 5-1 families; libero =
  back-row middle; `rolelock` owner check + rate limit + exact-key parse). **R-163** (minor): a bumped human takes the slot the lock left.
  **Next:** C slice 2 teleport + fade per **A-121** (+ R-163, "Team 1" log text); hold until the toss only if the human says so (A-121
  addendum, HUMAN.md). **A**: owner menu People-tab role lock (send `{ kind = "rolelock", userId, role }`, show `NetRoleLock`) + the owed
  Studio rows in STATUS-C. **B** (later): bots start on the auto spots (phase standard vs the default hash). Was: OPEN — **lane [C]** server part (positions + teleport), **lane [A]** owner-menu part (role lock UI); B checks bots use the same
  spots. After T-131.
- **Rules:** before every serve (and at set start) every player and bot on court is **teleported to their rotation spot** 1–6 for their
  team (the human's image: back row 1 / 6 / 5 right-to-left, front row 2 / 3 / 4, mirrored on the other side; the serving team's spot 1
  is the server behind the baseline). Players rotate clockwise when their team wins the serve back (real volleyball). **Roles:** outside
  (OH), middle (MB), opposite (OPP), setter (S), libero (L); the default is the standard 5-1 order around the rotation. **Owner role lock:**
  in the owner menu (People tab) the owner can set a player's role **permanently** for that server (stays across rallies / sets / rejoin in
  the same server); a locked role keeps its position family (e.g. a locked OH always lines up at an OH spot of the current rotation, a
  libero replaces the back-row middle). Unlocked players and bots fill the rest. Teleport is a short fade (no physics fling); a player can
  move freely once the serve is tossed.
- **Config:** spot coordinates per position as fractions of the court (from the image), `Match.AutoPositions = true`.
- **Rows:** spot table for both sides, rotation after a side-out, role lock survives rotation and set swap (T-131), libero swap, owner-only
  remote (`owner_only` for friends), bots read the same spot table (B, sim hash may change — report it).

### T-133 — Player assists ("coyote time"), players only; bots stay godly (human 8:05 PM PST Nov 30, confirmed)
- **Status:** OPEN — **lane [C]** (server touch rules + InputLogic), after T-132 (or earlier if C is idle). The human's tester: receives had to
  be "pitch perfect" while the bots never miss.
- **Rules (human-chosen: wider receive timing + longer dive window; NOT a taller box):**
  1. **Receive late grace:** a player's receive release that comes up to `Receive.LateGrace` (start 0.08 s) after the ball left the
     receive box still receives (server: the rewound ball path in [t − LateGrace, t] intersects the box at the player's rewound root);
     the existing 0.5 s early buffer stays.
  2. **Dive window:** for players, the dive box stays live `Dive.PlayerExtraWindow` (start 0.1 s) longer at the end of the dive (on top of
     `HitWindowAfter`).
  3. **Players only:** bots never get these (PERFECT BOTS: no change to bots either way); the server applies them by the toucher being a
     real player. Both numbers in TuneList so the owner can adjust them live (T-126).
- **Rows:** −3…+3 frames around the box exit with and without grace (30 / 60 / 144 fps), a bot gets no grace, dive extra window, malformed
  / spoofed timing still refused (clamps stay). Report how many of the last live recording's misses (if T-120 data exists) would have been
  saved.

### T-134 — B self-toss: a practice ball in your hand, hold left click to charge, release to toss it straight up (human 8:05 PM PST Nov 30, confirmed; video)
- **Status:** **ACCEPTED IN CODE 9:48 PM PST Nov 30** (A, 11c883c; Studio rows run; CI running at review): client-only practice ball (never reaches the server, so it can't score / be touched by others; trade-off: others don't see it — Q-073 proposes a replicated version), gate table + mutation. Was: OPEN — lane [A], after T-128.
- **Rules (human-chosen: anytime no rally is live):** pressing **B** (bindable in Settings, chat-safe) puts a ball in your hand (the serve
  hold pose) when no rally is live (practice, between rallies, off court). **Hold LMB** to charge, **release** to toss it straight up;
  higher charge = higher toss (toss height range in Config, e.g. 8–22 studs above the hand, like the video). Then you play it like any ball
  (receive, set, spike, dive). Each player's practice ball is **their own**: it never counts as the match ball, never scores, can't be
  touched by others or bots, disappears after it lands (or on a second B press), and is removed the moment a rally starts.
- **Rows:** the B gate (rally live → refused with a reason), charge → height table, release timing (−3…+3 frames), only the owner of the
  practice ball can touch it, cleanup on rally start / leave / respawn, rate limit + malformed payload. Studio: toss, then set / spike it.

### T-135 — Ball-physics editor: free camera at the baseline, watch a spike / set / receive, adjust how the ball flies (human 8:05 PM PST Nov 30)
- **Status:** **ACCEPTED 7:46 AM PST Dec 1** — slice 2 (A cc95229, window + free cam Baseline / Behind / Side, Spike / Set / Receive, sliders / Advanced / Reset / Export, Studio captures), slice 3 (A 883379a, corner client row → Q-078 / A-122) and R-164 (corner draw split, closed) all in. Not built (fine unless the human asks): a running approach in the spike demo, drag-the-aim-point on the court. Earlier: **slice 1 ACCEPTED IN CODE 10:10 PM PST Nov 30** (A, 415d0dd: pure `BallPhysicsEdit` + Config.BallPhysicsEditor + 8 rows incl. the line vs RK4 ≤ 0.05 and two mutations; `tools/corner_spike`: no corner physics bug, numbers re-checked by the Architect). **Slice 2 claimed by A** (window, free cam, demo rig, owner-only Export / Reset via TuneRequest, Studio captures + the corner-spike client row per **A-118**). Was: OPEN — **lane [A]** (client tool + Tune), big, after T-134; works in Studio and live for the owner (same gate as T-126).
- **The human's words:** "a kind of free cam mode like with hitbox editor where im looking at the player spike from the baseline and spiking
  in the air straight right, and ill be able to adjust the curvature and drop and distance the ball goes the same way i adjust hitboxes and
  i can also change where the character is looking to adjust the physics for how the ball acts when im spiking up or down … do the same with
  setting and receiving; simplify the menu so its easy for people to understand but make sure its customizeable to same degree".
- **Spec:**
  1. Owner menu → Tools → **Ball Physics**. Opens a **free camera** (hitbox-editor style) placed at the baseline looking down the court,
     and a **demo player** (stand-in rig) at a chosen spot. A **mode** switch: **Spike / Set / Receive**.
  2. The demo repeats the move on a loop (Spike: running jump + spike at the apex, straight ahead; Set: forward set; Receive: a served
     ball received), and draws the ball's **predicted path** (a line + landing marker) that updates live as values change.
  3. **Aim controls:** the demo character's **look direction** (yaw left/right, pitch up/down sliders, or drag the aim point on the court),
     so the owner sees how the ball flies when spiking up, down, cross-court or line.
  4. **Simple panel first:** a few plain-language sliders per mode mapped onto the existing BallFeel / TouchMath numbers:
     **Speed** (power), **Drop** (gravity scale), **Float / Drag** (air drag), **Curve** (how much the path bends down late = drag vs gravity
     balance), **Arc** (launch angle bias), **Distance** (target distance where the model has one, e.g. set / receive). Each simple slider
     changes its underlying Tune paths; an **Advanced** toggle shows every underlying Tune path (the full TuneList group: BallFeel.Spike.*,
     Spike.*, Set.*, Receive.*, …) with their real names and ranges, so it's exactly as customisable as the tuning menu.
  5. Changes are live Tune values (TuneService, owner-only, apply to the server like T-126) with **Export** (tools/tune_apply text) and
     **Reset mode** buttons.
  6. **Also investigate the tester's note** "it's weird when u hit it far corners, it moves unnaturally": compare a straight spike with a
     max-cross-court spike at the same power: is the horizontal drag / speed cap / AimError making corner shots slow down or bend oddly?
     Report the two trajectories (numbers) in STATUS and propose a fix as a Q if it's a physics bug.
- **Rows:** slider → Tune path mapping table (round-trip, ranges), the predicted path equals the real flight (BallSim) within 0.05 studs at
  10 sample times for each mode, look pitch / yaw → spike direction, owner-only, Export text parses in tune_apply. Studio captures of each
  mode.

### T-136 — C call wheel: the player calls his set (Quick / Medium / High), set to his spot along the net (human 9:5x PM PST Nov 30, confirmed)
- **Status:** OPEN — **part 1 lane [A]** (client wheel + remote + server call state + teammate display), **part 2 lane [B]** (the bot setter
  honours the call), after A's T-134 and B's current T-096 step. Human: "hold c which pops up a wheel in thirds, i drag and let go at top left
  for quick, drag and let go at top right for medium, drag and let go at bottom middle for high"; the set "should always go to the direction
  the player is in on net … dont set really far back if the player is there … and the x axis should trace as well".
- **Rules (restated to the human 9:4x PM; tempo method confirmed):**
  1. **Hold C** (bindable, chat-safe, owner-free: every player) while your team has the ball (our side, before the setter's touch) → a
     **wheel in thirds** appears at the mouse: **top-left = Quick, top-right = Medium, bottom-middle = High**. Drag toward a third and
     **release C** to call it; release in the centre dead zone = no call. While the wheel is open the camera doesn't turn (mouse drives the
     wheel). Calls outside that window are refused with a reason.
  2. **Where:** the set target is **at the net in front of the caller's position along the net** (his lateral coordinate, clamped to the
     court), at the normal attack depth for that tempo (the existing tempo targets' distance off the net), **never deep** even if the caller
     stands far back. The target **tracks the caller sideways** until the setter's touch (re-planned each frame), then locks. (Default reading
     of "x axis should trace": sideways tracking; if the human meant depth too, he'll say.)
  3. **Who sets it:** a bot setter on the caller's team uses the call (tempo + target) for its next set — **part 2 (B)**: through the
     T-096 tempo machinery, active for player calls even while `Bot.SetByTempo` is 0 for bot-to-bot play; the bot still makes a perfect set
     (PERFECT BOTS) to the called spot / tempo; if the pass makes the called set impossible, it sets the nearest feasible tempo to the same
     spot and the caller sees "Called Quick → Medium". A **human setter** sees the call as a small marker + label ("Peter3ta: Quick") at the
     target on the net (part 1).
  4. Only the caller's team sees the call. One active call per team; the latest call from a front-row hitter wins; the call clears at the
     set touch, a dead ball or a side-out.
- **Rows:** wheel sector math (angles → tempo, dead zone, release outside); the call window (states → allowed / refused reason); server
  validation (type / rate limit / team / malformed); target = net-line point at the caller's lateral, clamped; tracking until the touch then
  lock; part 2: bot setter sets the called tempo to the called spot within 0.5 studs, fallback rule, team-private. Studio (A): hold C, the
  wheel, each third, a bot setter delivers Quick / Medium / High to you while you move along the net.

### T-158 — Attack value: calibrate the set / ape value against real outcomes, behind `Bot.AttackCal` (Architect 9:10 AM PST Dec 3; A-150 addendum's "own flag")
- **Status:** **CLOSED 3:03 AM PST Dec 4 by its stop rule (A-176): `Bot.AttackCal` KILLED (kept)** (C a23f943, CI green; confirmed by the 3:07 AM
  scheduled review). The on-policy refit passes calibration (thirds 29.4 / 45.8 / 57.8 %) but the phase standard doesn't pay (side-out +0.3
  [−0.8, 1.4], kill −0.1, dig +2.2 [1.2, 3.2]; 93 % of good passes to the middle). C's bot-file permission below has lapsed. Was: OPEN — **lane C**, after the A-133 run in flight and A-156's QuickCharging measurement. This task names its bot-file edits:
  C may change **only** `BotTeam.setValue`'s value line, `BotBrain.apeValue`, and the setplan audit write in BotBrain's set branch
  (`w.setAudit` fields). The new logic goes in the new module below. B stays out of those three call sites until this is accepted.
- **Why:** B's ApeCalib table (cbc3045, pre-T-155) shows the value is not tied to outcomes:
  - Set attacks are charged **2.6 blockers on average, but only 23.5 % are block-touched**.
  - The value runs backwards: sets valued < 0.2 (n 21511) kill **43.2 %**, sets valued 0.2–0.5 (n 841) kill **27.2 %**.
  - The value is `SetValue[option] − BlockerCost (0.6) × blockers who could close in time` (BotTeam.setValue). The blocker term outweighs the
    option bases (0.8–1.2), so the set choice is mostly "fewest blockers who could close", at a size that has nothing to do with what a
    blocker does to the kill.
  - Apes inherit the same term. A-152 capped apes at 0 blockers to get around it (A-150 steps 3–4, C a343910), but clean apes still kill
    48.5 % vs the set's 51.2 % off a ≥ 0.90 pass, so the ape still can't be judged fairly.
- **Step 1 — the table on the current default (logging only, flag-0 IDENTICAL):**
  - setplan logs the chosen option, its `blockers` and its tempo (nil when the field doesn't apply). Skip any field that's already logged.
  - New `tools/attack_calib <logdir>` + `tests/AttackCalib.spec`. Match each set attack to its setplan with ApeCalib's rule (reuse that
    module; don't copy it). Bins: option (outside / opposite / middle / pipe) × blockers charged (0 / 1 / 2 / 3) × pass (good ≤
    `Bot.PassQualityRadius` / bad) → n, kill %, block-touch %, dug %, error %, mean value. Apes come from one `Bot.Ape` 1 +
    `Bot.ApeMaxBlockers` 3 arm (seeds 8500–8519 × 4 phases), binned by blockers × quality (< 0.5 / 0.5–0.8 / ≥ 0.8). Cells with n ≥ 50 count.
  - Logs: `a150base` (flag 0, 60 × 4 on 6e8d3d97) if it has the fields, else a 20-seed flag-0 re-run (8500–8519 × 4).
  - Rows: the bin edges, one set attack matched to its own plan, flag-0 sweep IDENTICAL (`--same`).
- **Step 2 — the calibrated value (`Bot.AttackCal`, default 0, TuneList 0 / 1):**
  - New pure `src/shared/AttackValue.luau`: `AttackValue.set(option, blockers, bad): number?` and `AttackValue.ape(quality, blockers): number`.
    **Flag 0 returns the old formulas exactly:** `SetValue[o] − BlockerCost·n`, `+ OutOfSystemBonus` on a bad-pass outside, the middle on a bad
    pass = nil, and `ApeValue·q − BlockerCost·n`. BotTeam.setValue and BotBrain.apeValue just call it.
  - **Flag 1 (value = predicted kill share):** set = `Bot.KillBase[option] × Bot.BlockKeep[n + 1]`, ape = `Bot.ApeKill × quality ×
    Bot.BlockKeep[n + 1]`, with `BlockKeep[1] = 1` and the table non-increasing. Fit by least squares weighted by n on step 1's good-pass cells
    with n ≥ 50. Put the fitted numbers in Config.Bot, with the fit's hash and seeds in the comment, plus TuneList entries. In STATUS, report each
    cell's residual (real − fitted kill). Flag any residual > 5 pt on n ≥ 200: that is a missing term (tempo, dig), so report it but don't add it here.
  - **Bad pass:** the middle stays forbidden. If outside / opposite / pipe each have n ≥ 50 on bad passes, fit their own `KillBaseBad`. Otherwise
    keep `OutOfSystemBonus × (mean KillBase / mean old SetValue)`. Say which.
  - `Bot.ApeTouchDiscount` / `Bot.ApeMargin` keep their numbers; at flag 1 they mean kill-share points. Say what that is in STATUS; no retune here.
- **Rows:**
  - AttackValue spec: flag 0 equals the old formula bit for bit on the grid option × n 0–3 × good / bad; flag 1 = KillBase × BlockKeep; BlockKeep
    non-increasing; a bad-pass middle is nil at both flags; quality 0 → ape value 0 at flag 1.
  - **Calibration row (the point of the task):** take a built flag-1 log (seed 8500 CRN, 40 rallies, or the smallest log that gives 3 bins with
    n ≥ 30). Bin set attacks by their value into tertiles. Real kill % must not fall from bin to bin (tolerance 3 pt). **Mutation:** the values
    negated → the row fails.
  - Flag-0 sweep IDENTICAL (`--same` vs the default at that time).
- **Step 3 — phase standard:** flag 1 vs the default at that time (6e8d3d97 unless A-155 has flipped), 60 × set × 4, `--early-stop default`.
  **Flip** only if it pays under A-150's rule (kill or side-out CI above 0, no metric CI below 0 past its margin). Report the set mix before / after
  (% outside / opposite / middle / pipe) as well, because the human will see it. After a flip, one new-hash commit, then `Bot.Ape` 1 at cap 0 and
  at cap 3, one arm each against the new default. Flip the ape only if it pays.
- **Playtest:** none while the flag is 0. After a flip, A runs a 3-minute Bots6 look: sets don't all go to one hitter, and 0 errors.

### T-167 — Input: device detection by `PreferredInput` + a plan for the new Input Action System (research, human 1:00 PM PST Dec 3: "do them all")
- **Status:** OPEN — **lane A**, after T-166. Small.
- **Why:** `docs/research/library/ENGINEERING_GUIDE.md` §5. The Input Action System is fully released (Jun 2026). Default player scripts
  switch in early 2027 and the old ones are removed around mid-2027. `UserInputService.PreferredInput` is the right way to detect devices.
- **Do:**
  1. Replace `TouchEnabled` / `KeyboardEnabled` device guesses with `PreferredInput` (plus its changed signal). Rows on a stub.
  2. Write a migration plan in STATUS-A for `InputController` → InputContext / InputAction: what maps 1:1, what needs work (charge holds,
     buffers), and the risks. The Architect turns it into tasks; **no migration in this task.**
- Hash unchanged. Studio: one check that keyboard and gamepad still work (owed if Studio is down).

### T-166 — Profiling and debug UI: adopt LibMP for live MicroProfiler labels; prototype one Iris debug panel (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **lane A**, after T-165 part 2.
- **Why:** `OPEN_SOURCE_LIBRARIES.md` (top recommendations 2 and 3).
  - LibMP is Roblox's official MIT MicroProfiler API and works in live games (Oct 2026).
  - Iris is an MIT immediate-mode debug UI with no dependencies.
- **Do:**
  1. **LibMP:**
     - vendor it (pinned version, license header kept);
     - make the existing `PerfProbe` labels also show in the MicroProfiler (BallService.step, BodyAnimator, BotService heartbeat,
       Stillpoint map);
     - zero cost when off (row).
  2. **Iris:**
     - vendor it (pinned, license kept);
     - build **one** owner-only, read-only panel listing every `Bot.*` / `Anim.*` flag and its value, behind the existing owner gate.
     - Report whether porting the bigger owner menus would be simpler. **No port in this task.**
- Hash unchanged. Studio: one capture of the panel, and a MicroProfiler capture showing our labels.

### T-165 — Ball readability and touch timing grades: spike trail + squash, early / good / perfect / late feedback (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **C** part 1, then **A** part 2. Values in TuneList; the human tunes the feel.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 8 and 9. The ball's speed should read at a glance, and players learn timing from feedback.
- **Part 1 (C):**
  - `TouchMath.timingGrade`: early / good / perfect / late, from the hitbox-sweep fraction at contact and the distance to the hitbox centre.
    Thresholds in Config.
  - Sent to the toucher only, in the existing touch echo.
  - Rows plus a mutation. Hash unchanged: feedback only, never changes the ball.
- **Part 2 (A):**
  - **Trail:** only above a speed threshold (Config, ≈ spike speeds); width and length ∝ speed.
  - **Squash:** 2–3 frames on a spike contact, along the velocity, volume kept.
  - **Grade feedback:** a short sound pitch and a small ring per grade, owner toggle.
  - Plain shapes, nothing copied. Landing marker unchanged (human later).
  - Studio captures (t165-*).

### T-164 — Charge wind-ups for receive / set and a receive recoil (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **lane A**, after T-163.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 5 and 6. The spike already winds up during its charge (T-078). Receive and set should too, so the
  first frame after release is already the action. A catch with push-back reads as weight.
- **Do:**
  - **Wind-up:** the receive / set pose builds with the charge 0 → 1 (like `PoseMath.spikeWindupWeight`); release starts from it.
  - **Recoil:** platform and torso pushed back ∝ incoming ball speed (cap in Config), spring decay.
  - Client pose only, hash unchanged. Rows: monotone in charge and speed, plus mutations.
  - Studio captures (light vs hard ball).

### T-163 — Smoother poses: inertialization instead of cross-fades; a landing dip scaled by fall speed (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **lane A**, after T-162.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 3 and 4 (Bollo's Gears of War inertialization). Snap to the new pose and decay the *offset* with a
  spring, instead of blending two poses.
- **Do:**
  - Replace the 0.12 s hold-pose cross-fades with a per-joint offset spring, half-life `Anim.InertialHalfLife` ≈ **0.05 s** (TuneList),
    behind `Anim.Inertialize` (0 = old cross-fade).
  - **Landing dip** ∝ vertical speed at touchdown (capped), with springs on pelvis height and torso pitch. Half-life form, so it's
    framerate-independent.
  - Rows:
    - same pose at 30 / 60 / 144 fps within a tolerance;
    - a bounded joint jump on a pose switch;
    - mutations.
  - Studio before / after captures (dive → recover, hard landing). Flip to 1 if the pose_bench cost is in budget.

### T-192 — Apply the human's picks of 11:50 PM PST Dec 4 (`coord/architect/PICKS.json`, answered)   [lane A unless marked]
- **Status:** OPEN. Each item is small. Fold it into the named task when that task runs, or do it alone in a STANDBY slot.
- **Now (A, one Config commit plus rows; flags handbook 07):**
  - `Anim.IdleBreath.LegRise` **0.1**.
  - `Anim.ArmReach` **1** with `Anim.Reach.Lean` **10**: this **flips the flag** (FLIPPED, `decide:` the human, pick `arm-reach`), which frees a ledger slot.
- **Camera (A, its own small task, after T-187):**
  - keep `ShoulderRight` 1.5 (no change);
  - **keep the camera framed on high sets:** decouple the orbit from the aim above +20° of pitch, so the aim keeps pitching while the camera stays ≥ 2 studs high and ≥ 9 back (MOTION_STAGING_CAMERA §9). Rows: identical aim; framing at +30° and +45°.
- **Hitbox visuals (A, small):** only your own in matches, everyone's in practice.
- **Into T-184:** spike landing = **slow sink, SPIKED-like** (about 0.4 s to the low point, ANIM_ATTACK §3's option). **No minimum wind-up**: spikes stay instant, and the remote-spike "start from the cocked key" visual stays.
- **Into T-186:** **idle fidgets yes** (`Anim.IdleFidget`, only while no ball is live) and **idle with weight on one leg, yes**.
- **Into T-188:** the **ball sticks 1–2 frames to the hitter's own hand** on their spike (G1, hitter's screen only, then `ReconcileTime` catches it up), and **anime impact flashes off by default**, as a Flash-effects option.
- **Into T-180:** capture the run at Bob **0.2 and 0.35**; the human picks after seeing both (pick `run-bob` stays pending for the capture). The run cycle switches on after T-180 (pick `run-cycle-on`).
- **T-193, lane C:** the seeded receive error.
- **Process:** the human answered "No" to auto-defaults, so a pick never takes its default on its own; it waits for him.

### T-195 — Audit the 9 old open reviews (`coord/architect/archive/REVIEWS-old-open.md`)   [lane B, STANDBY-sized; read-only on src]
- **Status:** OPEN, lane B (3:05 AM PST Dec 5).
- **Why:** R-077, R-073, R-069, R-068, R-063, R-023, R-058, R-038 and R-036 are still marked OPEN but have had no work since Nov 28–30. Since then T-116, T-129, T-155 (one ball), the T-171 deletions and A-110 have rewritten much of what they cite. Every coder reads REVIEWS each iteration, so stale OPEN items cost reading and can send a lane after a problem that's gone.
- **Do, for each one** (code reads and existing rows only; **no src change** in this task):
  1. Find each problem and fix step in today's code: grep the functions / Config keys it cites, and note which rows already pin the behaviour.
  2. Write a verdict: **DONE** (name the commit or task that fixed it and the row that pins it), **STILL OWED** (exactly what is left, in one or two lines, and which lane), or **OBSOLETE** (the code it describes is gone or was replaced; name what replaced it).
  3. For a STILL OWED item that a test can show, add a failing-today row **only if it is test-only and small**, marked pending (skipped with its ID), so the owed work has a ready check. Otherwise just describe it.
- **Report:** a table in STATUS-B (ID, verdict, evidence, lane). R-038 and R-036 are lane-A topics (Stillpoint online feel; dive-end root pop): audit them from the code only, without Studio, and say what Studio row would confirm.
- **Accept:** every one of the 9 has a verdict with evidence. The Architect then closes or re-opens each in REVIEWS.md.

### T-204 — The reach audits ask the dive search at the default (Coder B's A-187 note, 10:55 AM PST Dec 5)   [lane B]
- **Status:** **ACCEPTED 3:54 PM PST Dec 6** (B 13cc7df; CI green): `BotBrain.auditDiveReach` asks the dive search at the default (DiveSearch ≥ 1: `diveOptions` sampled from the lane's contact; 0: `diveStart`); the A-187 "deep starts" were a sampling bug (182 cells refused when the scan read the spike before the hit; 0 from the contact); `diveOptions` gets optional `ballFrom` / `anyOnly` (play unchanged); recorded log reach bits 2748 → 3192 (+444, 0 lost); AuditDiveReach 4 rows, mutant killed; hash unchanged. The play-side bug → T-231. Was: OPEN, lane B, after R-077 item 4. Audits / tools only; no play change.
- **Why:** with `Bot.DiveSearch` 1 (A-187), `diveStart` still decides "reachable by a dive" in `auditReadCells` / `defenceCoverage` (and in the KILLED board path's `intentDefence` / `blockBoard` gate). It accepts deep starts (X ≈ 38–46) that the search refuses (its start must be on court + 8). In IntentDefence's row, 15 of 28 diveStart-reached cells have no searched dive. So the audits can call a deep cell covered that no bot will dive.
- **Do:**
  1. When `diveSearchMode() >= 1`, the audits count a cell dive-reachable only if the search returns a dive for it. Mode 0 keeps `diveStart` (the flag stays a switch until T-160 item 5 cleans up its dead branch).
  2. Leave the KILLED board path alone unless the same helper serves both; say which in STATUS.
- **Rows:** a deep cell (X ≈ 40) that `diveStart` accepts and the search refuses: unreachable at the default, reachable at DiveSearch 0. The audit counts on one recorded log before / after, with the difference explained. Mutation: the mode check inverted fails.
- **Hash:** expected unchanged (audits are not read by play); confirm with `default_hash` (a1ba1027).

### T-221 — A small "hitboxes" toggle button in the bottom-left corner (human, 8:33 AM PST Dec 6)   [lane C, after T-220]
- **Status:** **ACCEPTED 10:55 AM PST Dec 6** (C 8e31254; CI green): bottom-left "Hitboxes: On / Off" (`HitboxButtonController`) flips the same ClientSettings `HitboxVisuals` as the M row (`HUDMath.toggleHitboxes`, no new setting; the label follows Changed; hidden while a replay is open); pure `HUDMath.hitboxButtonRect` (12 px corner, lifted over the HUD bars and the touch thumbstick: 1080p (12, 1040), 1366 × 768 (12, 728), phone 667 × 375 (12, 245)); the click is a game-processed GuiButton press (InputGate "gui"), no PrimaryHit; 5 rows, 3 / 3 mutants; hash 0cb276b9 unchanged. Studio check in A's batch. Was: OPEN, **lane C**, after T-220. Client UI only; the hitboxes keep existing (hit tests are TouchMath, not the drawing); hash unchanged. Allowed under the no-menus rule: the human asked for it and it is a debug / core-HUD toggle.
- **The human's words (8:33 AM PST Dec 6, verbatim):** "also add a small toggle visible hitbox button on the bottom left side of the screen so i can press it and my hitboxes wont be visible to me anymore, they will exist but not be visible"
- **Today:** the drawing already has an on / off: ClientSettings `HitboxVisuals` (default `Config.Debug.ShowHitboxes` = true), a toggle row in the Settings menu (M → Graphics, `SettingsMenuController` ≈ 562); off unparents `NetHitboxes` and stops the updates (`HitboxVisualizer` ≈ 288).
- **Do:**
  1. A small TextButton in the bottom-left corner (≈ 110 × 28 px at 1080p, `AnchorPoint` (0, 1), a 12 px margin, scaled with `UIScale` like the HUD), text "Hitboxes: On" / "Hitboxes: Off". It toggles the **same** ClientSettings `HitboxVisuals` value (no new setting), so the M menu row and the button always agree and SettingsSync saves it. Shown to every player (it's their own view only).
  2. Placement: check it overlaps nothing at 1080p, 1366 × 768 and a phone-sized viewport (Roblox's own bottom-left controls on touch, our HUD bars, the Owner button, the replay progress bar at (0, 10, 1, −30): hide the button while a replay is open). Say the final position in STATUS.
  3. The cursor: in shift lock the mouse is locked to the centre, so the button is clicked with the cursor freed (hold `FreeMouse`, Left Alt) or with shift lock off. A click must not also fire a game action (PrimaryHit on LMB): use a GuiButton (game-processed input) and add a row that `InputController` ignores the click. Hidden while a TextBox has focus? No: a button doesn't take keys.
  4. The hitbox editor's focus drawing (T-111) still shows its focused box when the toggle is off, as today.
- **Rows:** a pure `HudLayout` (or the existing HUD layout helper) row for the position at the three viewport sizes (inside the screen, no overlap with the listed rects); a ClientSettings row: pressing the button flips `HitboxVisuals` and the Settings row reads the same value; a source row that the PrimaryHit path ignores game-processed clicks. **Mutation:** the button writes a separate setting → the "same value" row fails.
- **Studio check (A's next batched session, or the human):** press it → every hitbox drawing disappears, touches still work (receive a served ball); press again → back; M → Graphics shows the same state; a rejoin keeps it.
- **Hash:** unchanged.

### T-229 — Re-find the pinned scenes on the live ball: every row pinned to an old ball (SpikePre226, ReceivePre227, SetT155) gets a twin on today's Config (Architect 2:10 PM PST Dec 6, after the T-226 review; testing before cosmetics, rule 7)   [SHARED POOL item 0, tests only; either lane]
- **Status:** **Part 1 ACCEPTED 6:35 PM PST Dec 6** (B slices b567db7 / 6af3b95 / 2b4f0ed / e38924b / 1ad2dfe; CI green via d3dff1a, 1ad2dfe's own run cancelled by the next push). Part 2 (the `ReceivePre227` rows + any `SetT155` row still pinned) OPEN in the SHARED POOL. Was: OPEN, SHARED POOL (top: a testing item ranks above the pool's pose items). Two parts, claim each separately: **part 1** = the 26 `SpikePre226` rows, **part 2** = the `ReceivePre227` rows (and any `SetT155` row still pinned). Tests only: hash c266769b unchanged. **Part 2 slice 1 IN CODE 7:51 PM** (B 953ee63; CI green): live-receive twins for BlockGlide blockReaim and TeamDefence R-074. **Part 2 slice 2 IN CODE 8:15 PM** (B 83d2b836; CI running at 04:15Z): the `SetT155` twins (SetByTempo ×6 on an exhausted setter, power 0.7, contact y 4.0 / z 72 / dz ±12; SetCall assign flag 0 on seed 8401, 4 fall-backs), every mutant caught pinned and live; maxSet's grid and R-148's ratio now read ball time (identical at TimeScale 1, so the pinned rows are unchanged; 0.7 × 94.94 × 0.85 = 56.49 re-derived here); R-148's tired-Max half: no live scene (seeds 8400–8519), the twin asserts the R-148 property. Left: slice 3 (the `ReceivePre227` scenes). **Part 2 slice 3 IN CODE 9:01 PM** (B 828af10; CI green): ReceivePre227 twins (BotDriver R-147 item 2 …); the 4 pinned drill rows wait on T-233.
- **Part 1 slice 1 IN CODE 4:32 PM PST Dec 6** (B b567db7; CI green): live-ball twins for PartialBlock (2) + StickyIntercept (5): pinned rows become functions of their scene, each twin "<name> (live ball)" runs the same body on today's Config. **Slice 2 IN CODE 4:51 PM** (B 6af3b95; CI green): SpikeCover (3) + BlockAudit (2) twins. **Slice 3a IN CODE 5:36 PM** (B 2b4f0ed; CI green): Stillpoint Map / Accuracy / Dive, TeamDefence block window, ThreatRead twins. **Slice 3b IN CODE 5:52 PM** (B e38924b; CI green): TimeScale mutation, PerfMinute, JumpSet twins. **Part 1 DONE 6:10 PM PST Dec 6** (slice 3c, B 1ad2dfe8; CI running at 02:10Z, covered by d3dff1aa's run): SetCall assign flag 1 twin on seed 8405 (210 calls, 2 fall-backs, worst miss 0.0001; `SetCall.order` mutant caught); JumpSet assign flag 1 passes as is on seed 8402 (mutant `jumpSetPick` always standing caught); MatchLog R-070 regression + contrast: **no live scene** (seeds 8500–8999, no `dropped` miss on the live ball; the same scanner finds 8556 on the old ball, so the scan works); the captured-world caches are keyed by seed + live spike now. **Part 1 is accepted once that CI run is green.** **Part 2 (ReceivePre227 / SetT155 pins) is the SHARED POOL's top unclaimed item.**
- **Why:** after T-226 the bots dig 33.7 % of spikes (was 53.7 %). The rows that check block, dive, Stillpoint and defence logic on a specific scene (StickyIntercept 5, SpikeCover 3, PartialBlock 2, BlockAudit 2, Stillpoint Accuracy / Dive / Map 1 each, TeamDefence 1, ThreatRead 1, MatchLog 2, JumpSet 2, JumpSetTally 1, SetCall 1, PerfMinute 1, TimeScale 1, OneBall 1) now run only on the old ball, so nothing but the sweep checks that logic on the spike the game throws. Keep each pin (it still guards the logic on a known scene) and add the live twin.
- **Do:** for each pinned row, find the same situation on today's Config: the same seed search / cell scan / log-case finder the row's comment names, re-run on the live ball; write the found scene as a new row next to the pinned one, named `<old name> (live ball)`, asserting the **same property**. Priority: block (StickyIntercept, SpikeCover, PartialBlock, BlockAudit) → dive / Stillpoint / defence (Stillpoint ×3, TeamDefence, ThreatRead) → the rest. If no scene on the live ball shows the situation (it can't happen any more, e.g. a ball that now always clears the block), say so in STATUS with the scan that showed it, and no twin. A MatchSim count row gets its live count re-recorded, not a twin (the counts are what moved). Lane rule: a twin in a bot spec (TeamDefence, ThreatRead, SpikeCover, StickyIntercept, MatchSim) is B's if B claims it; C may take it from the pool as T-226 did, tests only.
- **Rows / acceptance:** every pinned row has a live twin or a "no live scene" line; for each twin, the mutant that the pinned row lists (or one named in STATUS) fails the twin too; STATUS table: row → pinned scene → live scene (seed / cell / case) → mutant killed. `check_all` PASS; CI green; hash unchanged.

### T-264 — Published game only: reaching for a receive outside the arms glitches the body, the character clips into the floor and is sometimes pushed back (human, 7:3x PM PST Dec 8: "why are there so many bugs in the published game but not shown in studio my character moving over to reach a receive outside of my arms glitches out my character and i clip through the ground and getr pushed back sometimes")   [lane A FIRST (Studio repro under lag + 2 clients), then the owning lane per cause; HUMAN BUG]
- **Why Studio hides it (Architect):** Play Solo runs client and server on one machine with zero ping, so nothing the server corrects ever disagrees with what the client drew. The published game has 50–200 ms of ping, the server's root / touch checks, other frame rates, and **the published build may be older than main** (the human publishes). So every Studio row this touches also runs at `IncomingReplicationLag` 0.1 and 0.2 (restore 0) and in Test → Clients and Servers (2 players), as the header rule says.
- **Suspects, in order (read, don't assume):** (1) the reach for a ball outside the arms = HighReceive (`ReachSide`, the cap fallback; A a31be9d Q-207 item 1 changed it today: test before and after); (2) "clip through the ground" = the Root below the legs' reach (HighReceive's dig / low reach, `PoseMath.pinFeet` / HipStep, ReceiveRecoil's Root dip after the pin) or the server's copy of the character disagreeing under lag; (3) "pushed back" = ReceiveRecoil's Root push (T-198: must never move the real root), the camera push kick (T-189), or a server position correction (root checks / RootReportService) that only fires with latency.
- **Do (A):** reproduce with lag 0.1 / 0.2 and 2 clients, practice ball and bots: receives 2–6 studs to each side of the arms, low and high, walking and sprinting. Record the frames where the body snaps, the Root's height vs the floor (any frame below), and HumanoidRootPart jumps the input didn't cause (who moved it). Name the cause per symptom in STATUS-A with numbers and write the fix as rows for the owning lane (pose maths is pure). If it reproduces only on the real published client, say so: the human checks a build published from main.
- **Symptom 4 (human, 7:4x PM PST Dec 8: "also in the publishued game sometimes the bots dont even do the full animation"):** bots' one-shots cut short or skipped on the published client. Suspects: the bot pose goes out as the character's NetPose / rig attributes (BotService → BodyAnimator remote path); under latency a short one-shot's attribute may change twice inside one replication packet (the client never sees the first value), a later pose may overwrite it before its contact key, or the remote take-off / landing edge estimate cuts it. Measure in the same session: for each bot touch (receive / set / spike / block / dive / serve), the server's pose start vs what the client's BodyAnimator played (start, contact key reached, end), at lag 0 / 0.1 / 0.2. **Human 7:5x PM: "spikes got cut the most"** → measure the bot spike first: the SpikeCharge hold → swing → contact key → SpikeLanding chain on the remote client, and whether a remote landing / grounded edge (the take-off / landing estimate, `JumpMath.remoteTakeoff`, B a7a5329 today) or the next pose arriving early ends the swing before the contact key under lag. Fix so every bot one-shot plays to its contact key and its end on every client (e.g. a serial / start time in the replicated pose, not a bare name), with rows.
- **Done when:** each symptom has a measured cause and a fix in code with rows, re-checked at lag 0.2 and 2 clients; then the human checks a fresh publish.

### T-276 — The pre-commit hook catches a skill edit without its mirror (weekly look-back Dec 13, rule L0 / lesson L16; R-236)   [lane C, small; tools + tests only; after the lanes are relaunched]
- **Status:** OPEN, lane C (or any lane via the SHARED POOL, right after T-217). Tools / tests only; no `src` change; hash unchanged; no Studio.
- **Why:** this week's two red-main stretches (78 and 106 min) were both checks that only CI ran. R-234's half is fixed (check_all runs
  `test_coord_lint.py`). R-236's is not: the Architect edits `docs/skills/**` from a container with Python but **no lune**, and
  `tools/githooks/pre-commit` runs only coord_lint, so `skill_sync` first fails in CI.
- **Do:**
  1. In `tools/coord_lint.py` (it already runs in the pre-commit hook and in coord-lint.yml), add a `--staged` rule: when any staged path is
     under `docs/skills/<name>/` or `.claude/skills/<name>/`, compare the two folders for that `<name>` **as staged** (read the index with
     `git show :<path>` / `git ls-files -s`, not the working tree) for the skills in `tests/SkillSync`'s `SKILLS` list (T-191: `docs/skills/<name>/` is the source, `.claude/skills/<name>/` the copy);
     move that list to a small JSON both tools read (e.g. `tools/skill_sync.json`) so they cannot drift.
     Any byte difference, missing or extra file → block, naming each file and the fix: copy the edited side over the other and stage it
     (`lune run tools/skill_sync --fix` where lune exists; a `python3 tools/coord_lint.py --sync-skill <name>` copy helper where it doesn't).
  2. `--sync-skill <name>`: the same as `skill_sync --fix` for one skill (replace the copy with the source; files only in the copy are deleted),
     then stage the copy. Stdlib only. Editing only the copy is still blocked: the fix message says to make the edit in `docs/skills`.
  3. A `coord/architect/LINT_BYPASS`-style escape is **not** added for this rule: an out-of-sync mirror is never a false positive.
- **Rows (`tools/test_coord_lint.py`):** (a) a staged edit to `docs/skills/x/SKILL.md` with the mirror unchanged → block naming both paths;
  (b) the same with the mirror staged identically → pass; (c) an extra file only in `.claude/skills/x/` → block; (d) an edit to an unrelated
  path → the rule doesn't run; (e) the working tree differs but the index matches → pass (it judges what is committed);
  (f) `--sync-skill x` makes (a) pass. **Mutation:** compare the working tree instead of the index → row (e) fails.
- **Done when:** the rows pass in coord-lint.yml's `selftest`, and a deliberate one-line edit to `docs/skills/vfx-flipbook/SKILL.md` without the
  mirror is blocked locally by `git commit` with the fix command in the message (paste the output in STATUS). Then lesson L16's R-236 half reads ✓.

### T-275 — FxKit mesh layers, step 1 of the mesh roadmap (human ~10:3x PM PST Dec 9, after outside expert feedback: "Start step 1 now; hold step 3 until step 2 films")   [C: copy; A: upload + film the exit bar; Architect: reference done]
- **Why:** spirals, rings and cones built from Beams / Parts looked blocky and flat; good Roblox VFX uses authored meshes. The VFX RULES REVISED header line (c) makes spirals, rings, cones and shells meshes. Step 1 = the runtime, proven on 3 placeholder meshes BEFORE any Blender automation.
- **Reference (done):** `docs/art/vfx/fxkit/FxKit.luau` (new sha256 `841b4364…510a`, v2.9.1 adds `kit.highlight` + optional `ctx.character` (silhouettes; pass the player's character from FxStage / the touch event, MESHES.md §9b); v2.7.2 `735300e2…`: **STEP 2 PASSED on the owner's PC Dec 10** (all exit-bar lines; Blender-built templates; painted meshes need UPLOADED maps on the template's own SurfaceAppearance: local rbxasset:// maps render nothing; ring maps color rbxassetid://114444840722165 / mask rbxassetid://137663423106194; glowFade default false because the engine fades emissive with Transparency; MeshTest `8e28d4d9…`); v2.7.1 added the template-SurfaceAppearance fallback and cubic eases; v2.7 = v2.6 + the four mesh-trap fixes (fallback takes fail, MeshSize recorded, glow fades with Transparency, `rbxasset://` ignored outside Studio; updated ~1:50 AM PST Dec 10); v2.6 was MeshPart-first after a sourced capability check; Spike's behaviour and snapshot byte-identical to the old kit), `looks/MeshTest.luau` (the test Look), `meshes/` (cone / ring / spiral + a skinned slash: `.glb` / `.obj` + `.mesh` + previews), `MESHES.md` (the API, the mechanism, the exit bar). Mechanism: pooled MeshPart CLONES of shipped templates (a folder, e.g. ReplicatedStorage.FxMeshes, one MeshPart per key; the skinned slash keeps its Bones), else AssetService:CreateMeshPartAsync at Init, else SpecialMesh (fallback: no Neon / DoubleSided); Material incl. Neon, DoubleSided, SurfaceAppearance emissive keys, script-driven Bone.Transform; every mesh's local +Z = the shot axis; anchors `contact` / `ball`; pure-`e` evaluation with keyed eases (incl. `step` for 1-frame pops); visibility windows (never destroyed); distance-spawned wake that dies contact-outward; pool reset + snapshot rows.
- **C:** `src/client/Fx/FxKit.luau` = the new reference **byte for byte** (sha row updated to `841b4364…`); FxKitHost passes `meshTemplates` (the shipped MeshPart templates folder, built from A's imports) and `meshes = { cone = <id>, ring = <id>, spiral = <id>, slash = <id> }` from `Config.Anim.Fx.Meshes`, and prewarms MeshTest (ids from A; `""` until uploaded = the layer is skipped); `src/client/Fx/Looks/MeshTest.luau` byte for byte, registered as a Studio-only FxStage test look (not on any real touch); FxStage can play a look by name for filming. Rows: the sha rows, Spike still byte-identical, MeshTest registered only behind the debug gate. Client only, hash unchanged.
- **A:** import the 4 `.glb` from `docs/art/vfx/fxkit/meshes/` (our own meshes; the slash keeps its bones) with the Studio 3D Importer, save the MeshParts as the templates folder (rbxm for Rojo, coordinated with C) and note the mesh ids; ids + sha256 into STATUS-A and Config via C. Then film MeshTest in the lab (vfx-lab) from own / side30 / floor at 60 fps per `MESHES.md` §10 and report the **exit bar**: (1) the cone on `contact` expands along the out direction, holds orientation on a steep downward spike, no ghost frames when `e` jumps backward (step capture); (2) the flared rings on `ball`, distance-spawned, space cleanly on a hard spike AND a soft tip and die contact-outward; (3) the spiral tube on `contact` spins smoothly around the shot axis with no roll pops on all 3 cameras. Plus the Studio-only checks in `MESHES.md`: size / axis / handedness / centring after upload, Neon and texture alpha on a SpecialMesh, VertexColor tint, UV direction, transparency sorting, CPU.
- **Hold:** the bot / skill audit fixes and the new lints (step 3) and Blender automation wait for A's step-2 film to PASS.

### T-274 — Two Studios on one PC: lane A only ever acts in ProjectNET (human 5:2x PM PST Dec 9: the VFX Discord bot now runs on this PC and keeps a second Studio open, the look-dev place `vfx-compare`)   [lane A, small, NEXT]
- **Status:** **ACCEPTED 6:1x PM PST Dec 9 scheduled run** (A b5331021, CI success 603d1cef). The MCP offers `list_roblox_studios` (ids per launch) and a required `studio_id` on every Studio tool (no default instance) → PROTOCOL "Two Studios"; `tools/coder-prompt.md` rule; `rojo_click.ps1` picks only a non-`vfx-compare` ProjectNET / test spike window, refuses on none or two (RojoHeal pins). Skill-side notes (rec.py fallback, `netfilm --game` refusing ProjectNET) → **A-287** (local one-line change now; skill v2.5).
- **Why:** from today two Studio windows are open: `ProjectNET.rbxl` (yours; the local file the launcher opens, see STATE / HUMAN) and `vfx-compare` (the bot's; its builds bind to it by name and take Studio's focus for a few seconds while filming). An MCP call or a focus raise that lands in the wrong window either edits the bot's place or films the bot's effect as ours.
- **A:** before every Studio session in an iteration, read which Studio the MCP is talking to (`get_studio_state` / the place name; if the MCP can list or select instances, select ProjectNET explicitly) and **refuse to act unless it is ProjectNET**: say so in STATUS-A and skip the Studio rows that iteration (never close, edit or save `vfx-compare`). Your film tools (rec.py focus raise) raise ProjectNET's window by title, never "the Studio window". If a bot build is filming (the `vfx-compare` window has the film banner), wait for it before raising ours. Report what the MCP offers for choosing an instance, with the exact tool names, so the Architect can write it into PROTOCOL.

### T-273 — Three lanes on one PC must not freeze it (human 4:5x PM PST Dec 9, after a power cut restarted all lanes at once: "my computer is unbelievably laggy it was never this laggy with these agents running"; he measured 96 % CPU, 35 lune processes)   [lane B, small, NEXT after its claimed item; tools only]
- **Why:** after the outage the three loops started together, so A, B and C ran `check_all` / `test_all` (several parallel Lune processes each) at the same time; the PC and Studio (lane A's 60 fps filming) became unusable. The human is running a stopgap PowerShell loop that sets every `lune.exe` to BelowNormal.
- **B:** (1) `tools/test_all` (and anything else that fans out Lune processes) starts its workers at **BelowNormal priority on Windows** (no change on Linux / CI). (2) A **machine-wide gate**: at most one lane runs the parallel suite at a time on this PC (a lock file outside the clones, e.g. `%LOCALAPPDATA%\ProjectNET\test.lock`, holding the PID; a lane that finds it held waits and prints `[check_all] waiting for lane X's tests (pid N)`; a dead PID is taken over; CI and Linux ignore it). Waiting never times out or kills anything (NO DEAD-MAN SWITCH rule). (3) Rows for the lock (held / free / dead PID taken over) + a mutant. Report the wall-clock of one full check before / after in STATUS-B. Hash unchanged.

### T-272 — No health limits in the game (human 1:2x PM PST Dec 9: "you can remove health limitations this isnt a public game nor will it ever be a public game it will stay private forever, remove all limitations for health concerns")   [lane C, small, after T-271 item 4; A: one film row]
- **C:** (1) **The global flash limiter goes:** `FlashGate.tryStart` / `FlashLimit.allow` say yes to every flash by default (remove `Config.FlashLimit.MaxPerSecond` / `MinGap` and their TuneList entries, or set them to no limit; pick the cleaner one and say which). The **player's own "Reduce flashing"** setting stays as an option with its `Reduced*` values (a player choice, default off), and so do "Hit flashes" / Impact / Screen effects / Reduce Motion (defaults: full effects). (2) **R-253's trail near-camera fade** (it was added for the receiver's flash safety) is **off by default** behind one Config switch (`Config.Anim.Fx.NearFade.Enabled = false`, rows kept for the on state), so the human can turn it back on if he wants it for looks. (3) Grep `src/` for any other clamp that exists only for health (`photosens`, `flash area`, `FlashLimit`, `20 %`, `3 a second`, WCAG / XAG comments) and remove the limit (keep the code path if a player setting uses it); list each one in STATUS-C. **Not touched:** N13's own near-camera fade inside `Looks/Spike.luau` and `FxKit.luau` (byte-for-byte files; the fade is part of the human's approved look). Rows: with no player setting, 10 flash starts in 1 s are all allowed; with Reduce flashing on, the reduced limit still holds; NearFade off = the trail's transparency ignores the camera; mutants. Client only, hash unchanged.
- **A:** one film row after C lands it: own + side30 spike back-to-back three times in 2 s (bots or FxStage): every hit's white core draws (no refused flash); report `flash_area` / `flash_rate` from `qa.py net` as numbers only (skill v2.4: reported, never a fail).

### T-271 — FxKit: one source of truth for every effect (Look modules on a game-owned kit; the look-dev prototype IS the game code) (human, 10:2x AM PST Dec 9: "the point of the vfx skill is to do the heavy lifting"; "Yes" to a game-ready export; plan from three Fable planners: `docs/art/vfx/SKILL_V23_PLAN.md`)   [lane C FIRST: this replaces the row-by-row T-270 port; A: the film / parity side; Architect: skill v2.3 + the reference FxKit]
- **Read first:** `docs/art/vfx/SKILL_V23_PLAN.md` (root cause, the design, the 5 rulings, the order). The skill's reference FxKit implementation and the N13 Look arrive in `docs/art/vfx/fxkit/` (Architect, from skill v2.3): start from it, keep its API.
- **C, in order:** (1) `src/client/Fx/FxKit.luau` + spec: pooled ParticleEmitter / Beam / Part / Attachment / light rigs with a generic property bag (every property the Look sets is written; every other property reset to the engine default on acquire), one effect clock `ctx.clock` (seconds since contact; freezable), `kit.rand` through the deterministic switch (`Config.Anim.Fx.Deterministic` / Workspace `NetFxDeterministic` → `NetFxDeterministicAck`), `kit.tex(key)` (uploaded id), FlashGate + the opt-outs, the recorder (every instance: kind, name, axis, extents, texture, count, all effective properties). (2) `src/client/Fx/Looks/Spike.luau` = N13 on FxKit (from `docs/art/vfx/fxkit/`), numbers in `Config.Anim.Fx.Looks.Spike`, registered for spike perfect (others: the same Look; Reduce Motion / quality ≤ LowQuality: the named fallback = today's spike rows). (3) FxStage ops `step { e }` (freeze the effect clock at e for frame-exact capture) and `snapshot` (the recorder's dump, the skill's props.json format), plus a lab attribute that parks the match. (4) `tools/fx_schema` (the Look / Config schema the skill validates against). Rows: the kit (property bag reset, clock, determinism, pooling, opt-outs, recorder), the Look registered and its Config read, the 1:1 sha check (Look file + Config block = the handoff's). Hash unchanged (client presentation).
- **A:** the 1:1 proof on the result: FxStage `snapshot` diff vs the lab, parity (vfx-lab counts as the same place, ruling 2), then the film in test spike for the human.
- **Rulings (Architect):** Look modules allowed under `src/client/Fx/Looks/`, numbers in `Config.Anim.Fx.Looks.<Name>`; vfx-lab = same place for parity; one upload staging folder `C:\NET\vfx-staging` (human approves once; never in git); `netfilm.py --game` may FILM test spike (lane A only; never build / edit / save there); N13 is re-expressed once as `Looks/Spike.luau` (replaces the T-270 row port).
- **Status (6:1x PM PST Dec 9 scheduled run): items 2 + 4 code ACCEPTED** (CI success 603d1cef). Item 2: **R-254 FIXED in code** (C 2b37c495: the body flash rides the kit's one FlashGate answer via `FxKitOpts.answerGate` / `FxKitHost.takeFlashAnswer`, `SpikeFxModel.lookTouch` / `lookFlash` / `lookEchoFlash`, early return in `SpikeFx:Touch`; rows 7–8 on the real kit, 5 / 5 mutants) and **R-255 CLOSED** (archived); one gap → **R-256** (minor: the same-frame rim test is a time equality, never true live). Item 4 (C 385c7860): `tools/fx_schema` writes `tools/fx_schema.json` from the game's own files (kit sha a86cda58 / Look b0ced9f2 recomputed = the json; CLASSES forms from `@lune/roblox`; Look / N / Config rules; the 10 texture keys, not ids), `--validate` plays a handoff's Look on the kit under Lune; FxSchema.spec 6 rows, 6 / 6 mutants → **R-259** (minor: backtick interpolations not scanned). **DONE after A's film pass 9** (item 2's list + R-254's rows) and the human has seen it. For skill v2.5: the exporter validates against `tools/fx_schema.json` / runs `--validate` before a copy-in.
- **Status (1:1x PM PST Dec 9 scheduled run): item 2 IN CODE (C 4922b1c8, CI success), NOT ACCEPTED: R-254 (major) + R-255 (minor) first.** Checked: `src/client/Fx/Looks/Spike.luau` sha256 = `docs/art/vfx/fxkit/looks/Spike.luau` = b0ced9f2… (recomputed); `Config.Anim.Fx.Looks.Spike` canonical sha b1af0ec5 (row 1); Kit.Textures 10 keys, 4 ids + 6 library keys `""` (A-284: `star` = SpikeStar13 v2 is right); SpikeFx registers per README §5 (`Spike.N = Config`, `setFallback("SpikeRows")`, `prewarm(…, Kit.Prewarm 2)`); `FxKitOpts.route` (play / skip / rows with `PredictionTimeout`) and `pathAt` (`positionAt(t0 + t)`) pure and table-tested at 30 / 60 / 144; `ContactFeedback.Impact.path` threaded through all five publish sites; `ClearAll` stops the kit; trail gate; Config.spec exemption limited to `Anim.Fx.Looks.*` / `Anim.Fx.Kit.Textures.*` (covered by the sha rows). Class E grep 101 (unchanged). **Findings:** **R-254** (major: the kit takes the touch's FlashGate start, then the body flash asks again: never shown in practice / FxStage, late second flash at RTT ≥ 0.34; C's own note, answered in A-284), **R-255** (minor: any echo clears the spike's pending state; `lookTrail` reset only by Spike rows). **C next:** item 4 (claimed d2915e51), then R-254 + R-255 in one small commit. **A:** C's Studio list for item 2 (STATUS-C 4922b1c8) joins film pass 9; expect no body flash on own Look spikes until R-254 lands (film it anyway, it is the before).
- **Status (12:1x PM PST Dec 9 scheduled run): items 1 (again) + 3 code ACCEPTED** (C f4ed3f28 + 92027e94; CI success on both). Checked: `src/client/Fx/FxKit.luau` `cmp`-equal to `docs/art/vfx/fxkit/FxKit.luau` (sha256 a86cda58…); `FxKitOpts.canonical` = README §5's text; `FxKitHost` opts = README §5 (textures, viewer from ClientSettings with the Config defaults ImpactEffects / FlashEffects true, `FlashGate.tryStart`, named fallbacks, `Deterministic`, `watchWorkspace` / `record` = IsStudio); `step` = `setClock(e); step()`, `snapshot` = README §4's loop, then back to the pinned e (a step pin survives a snapshot: fine); `reset` unpins then stops; `stepArg` / `snapshotFrames` reject NaN / inf / negative / past MaxLife / fractional frames; the lab park needs DebugGate **and** `NetFxLab == true`, so a live server never parks. **Ruling on C's note:** the host's `RunService.PreRender:Connect(PerfProbe.wrap("FxKit.step", k.step))` instead of `kit.connect()` is ACCEPTED (README §2 allows it); the reference kit stays unchanged; `PerfProbe.spec`'s exemption names that one file. **Next: C item 2** (claimed 403a4003), then item 4; A owes README §7's first-run list + the lab-park row (A's order line).
- **Status (10:5x AM PST Dec 9, live; RULING, A-283): the reference has landed: `docs/art/vfx/fxkit/`** (`FxKit.luau` sha256 `a86cda58…`, `looks/Spike.luau` sha256 `b0ced9f2…`, N canonical sha256 `b1af0ec5…`, 654 values; README = the API, the snapshot format, the deterministic contract, how to register, N13 section by section). It is skill v2.3's own kit, tested under Lune (158 cases: property bag, clock, determinism, pool, opt-outs, recorder, every Spike layer against `N13.luau` line refs, zero per-frame allocation over 20000 frames).
  - **C, item 1 again (supersedes 04c995ce's skeleton, which was built before the reference existed; good work, wrong source now):** `src/client/Fx/FxKit.luau` = `docs/art/vfx/fxkit/FxKit.luau` **byte for byte**. Retire `src/shared/FxKitCore.luau` (or keep only what a spec helper needs, outside the kit). The engine host's jobs (ImpactEffects / FlashEffects / Reduce flashing / Reduce Motion / LowQuality, FlashGate, the fallback rows, the texture ids, `Config.Anim.Fx.Deterministic`, `watchWorkspace` / `record` = `RunService:IsStudio()`) become the `opts` of `FxKit.new`, passed from one controller (README §5), never edits to the kit. Re-aim `tests/FxKit.spec` at the reference (your 8 rows are the right behaviours; add the **sha row**: the file's sha256 = the README's). Then **item 2**: `src/client/Fx/Looks/Spike.luau` = `docs/art/vfx/fxkit/looks/Spike.luau` byte for byte, `Config.Anim.Fx.Looks.Spike` = its N block verbatim (canonical sha row = `b1af0ec5…`), registered per README §5 (`Spike.N = Config...` at Init; `kit.play` at the spike contact, every grade; fallback = today's spike rows). **Item 3** (claimed) maps onto the kit: FxStage `step { e }` → `kit.setClock(e)` (`step {}` → `kit.setClock(nil)`), `snapshot` → `kit.snapshot()` (already the skill's `props.json` format, README §4). If the reference does not fit our lint or strict types, report the exact lines in STATUS-C; do not fork it.
  - **Why byte for byte:** the human's rule is "the code is 1 to 1 always". The lab plays the Look on this file; a game kit written separately would need its own parity proof for every property and every frame, which is the port problem again one level down.
  - **A (skill v2.3, once the human installs it; full playbook in the skill's `references/net-lanea.md`), `$T` = `<skill>\scripts\tools`:** (1) `python $T\net_preflight.py --repo . --human-md coord\HUMAN.md` before any session (it appends what the human owes). (2) The 6 library textures: `python $T\net_upload.py plan|run|verify|record <handoff>\textures.manifest.json --creator 4668090481 --human-md coord\HUMAN.md` (stages in the approved `C:\NET\vfx-staging`, uploads through `open_cloud_invoke`, reads back, records ids; first `run` may need arg-name overrides in `C:\NET\vfx-staging\net_upload.args.json`: report what Studio says). (3) Films of the game: `python $T\netfilm.py --game --repo . --touches spike --preset own,side30,floor,floor_noball --out OUT --human-md coord\HUMAN.md` (film only in test spike: drives FxStage `touch`, 60 fps with focus, re-films repeated frames, `flashcheck.py` first; `--step` for frozen frames after item 3), then `python $T\netfilm.py --report OUT --prev <last pass> --stage-ref docs\art\vfx\spike_v2\handoff\clips --ink-bar own=2.2,side30=0.36` → STATUS-A; `--since-last --repo . --prev <last pass>` says which touches a C commit makes you re-film. (4) After C's items 1–3: the lab from a saved copy of test spike (`python $T\net_lab.py build --repo . --base C:\NET\vfx-lab\test-spike-base.rbxl --out C:\NET\vfx-lab`), then the three 1:1 checks in one command: `python $T\netfilm.py --one-to-one Spike --handoff <handoff> --repo . --films PARITY --props-lab A.json --props-game B.json --out OUT` (sha of Look + config; `net_props_diff.py` lab first; parity from `netfilm.py --parity --calibrate --cue <handoff>\look\Spike.luau --preset own,side30,floor,floor_noball --out PARITY` in vfx-lab). Until the human installs v2.3, keep the v2.2 / hand route and say which one each film used.

### T-270 — Spike v2 "N13" into the game: the human's look-dev keeper (human, 1:41 AM PST Dec 9: "This one (N13) is the keeper"; "it just produced an amazing vfx")   [A: uploads first; C: the port (FIRST VFX item after its claimed one); A: film own + side 30 + head-on; human: compare with the stage film]
- **Source (read all of it before coding):** `docs/art/vfx/spike_v2/` → `README.md`, `handoff/spec.md` + `spec.json` (19 layers mapped to Config keys from a 2026-12-09 Config snapshot: **check every key against the live Config**), `handoff/PROCESS.md` (his rules verbatim, takes N1–N13 and why), the clips (`N13_all_angles_1x.mp4` = own / side30 / floor / floor_noball), gates and compare. Binding header rules: max intensity, same for every viewer, flash floor, **square to the hit, visible from every angle**.
- **A (uploads, first):** upload 8 Images: `spike_beam_strip_net_strip.png` from `docs/art/vfx/spike_v2/handoff/textures/`; the 6 library-derived ones from the human's PC folder `C:\Users\Ahmet\OneDrive\Documents\vfx-handoff\spike-2026-12-09\textures\` (**never copy them into the repo**; Studio's approved upload folders may need that path: HUMAN.md if refused); `receive_stroke_net_strip` already has id 81568498982668. Ids + sha256 in STATUS-A as for T-258.
- **C (the port):** build every layer of the spec into the real spike path (SpikeFx / FxMath / Config.Anim.Fx), on the T-262 / T-269 paths (practice ball, FxStage, match), one clock from contact f0: the lens cross + white-hot core, the aimed star + back star (radial when the hit comes at the camera), ink tongues, the layered beam ribbon (spec's Ribbon v2: backing / P2 body with ONE tile per segment / solid spine / core; lead, erode, cool) with the glow head + glow puffs (both fade within ~9–10 studs of a camera the ball flies at), thorny rings + shock-line cone square to `d`, the forward helix swirl, floor ring + crown, sparks + glints. Every axis from `d` (no tilts: a row asserts it). Same effect for every viewer (others no longer x0.6 on this row; grade-based layers stay grade-based). Rotation sense +1 (A-270 / T-265). Pooled, sequences at Init, no per-frame allocation. **Cost:** 94 particles / 8 grid sheets / 54 beam layers is over the phone target by design (human: max effort): keep the spec's named **phone fallback** at quality <= LowQuality and Reduce Motion, report measured CPU p95 at quality 10 and 1; no other cuts. Rows: per-layer timing / size / colour from the spec, squareness (every axis parallel to d), the near-camera fade, the fallback, flash-gate inputs; mutants.
- **Status (4:0x AM PST Dec 9 scheduled run):** A: beam strip uploaded (83157539761817); the 6 library sheets wait for the human's upload-folder approval (HUMAN.md). **C slice 1 code ACCEPTED** (5554b28, CI success 1763914a: the FxStage floor presets below; `timeAtEye` bisects the real path after its apex; fallbacks with no path; `SetStageHidden` never clears the effects; FxStage269 row 12 + 3 mutants); A's Studio check owed. Next: C s2 (today's particle layers on N13 looks) → s3 (new particle layers, fallback textures until the uploads) → s4 (beam layers, squareness rows) → s5 (Ribbon v2 + HeadGlow, supersedes T-267's spike ribbon) → s6 (phone fallback + A's CPU p95).
- **C also (FxStage):** add the `floor` / `floor_noball` camera presets (on the ball's path at eye height looking back up it; ball hidden) to FxStageMath, as the skill's Cameras.luau has them.
- **A (film):** FxStage at 60 fps (focus allowed per HUMAN.md), own / side30 / floor / floor_noball + the part x view table; side by side with `handoff/clips` (stage); the human judges.
- **PROTOTYPE ARRIVED (5:4x AM Dec 9): `docs/art/vfx/spike_v2/prototype/N13.luau` is now the source of truth** (the exact code the keeper ran; README there). C: port every remaining slice from it, numbers / timings / colours / placements as written, and re-check slice 2 against it, starting with the ink (N8: graded tongues + flecks, bloomed forward along the ball like N5–N6, not 16 at one size). Where spec.md / spec.json disagree with N13.luau, the code wins.
- **Status (9:0x AM PST Dec 9 scheduled run):** **A-281 code ACCEPTED on CI success a8be0cb2** (C: the flecks and the tongues' lifetime exactly from `N13.luau` §7; 23 particles per spike perfect, unchanged). **Owed (A): film pass 9** (A-279's bar: own near-black ≤ 2.2 % on f1–f3, star on f1, `flash_area` < 11.1 %) + A-282's Bloom A/B pair; the near-camera ink fade is ruled on those numbers. Then C: R-253 (claimed f48eab73) → R-250 → slice 3.
- **Status (8:1x AM PST Dec 9 scheduled run):** A's **film pass 8** (b3e827b1) on A-279 alone: own near-black f1 **3.63 %** (bar 2.2, stage 1.2, pass 7 6.3), own flash_area WARN 12.1 % (rule 11.1), side30 4.2× the stage, floor 0.65 % vs 0 → **still FAIL**; the magenta star reads on f1 (PASS). Halving the count halved the own ink but not side30 (the 7 tongues dominate there). A's read of `N13.luau` §7 confirms A-281's port is still owed (flecks their own emitter with Drag 4 / Acceleration, tongues 0.26–0.36 s, ZOffset −0.8 on the tongues): C claimed it (9b2f0d46); **pass 9** re-meters, and the near-camera ink fade is ruled on those numbers. **Lighting dump** (A 6a2886bb) → `docs/art/vfx/spike_v2/test_spike_lighting.json`; the stage's 12 light keys were already right; the scene difference is the place's children + a second (template) Bloom → **A-282** (the lab copies the game's scene incl. both blooms; one A/B pair with pass 9, then the human picks). **Trail take** (A 2ee29f6a, MCP video ~30 fps encode, Studio 60): heavy trail on 0.6 s; faint on the serve, lost under the ink on the spike; **N14** (the receiver's lens swept by the trail) → **R-253** (C; the same fade helper serves this task's ribbon slice, rule 14); N15 (head one step behind) no change.
- **Status (6:1x AM PST Dec 9 scheduled run):** **A-279 code ACCEPTED on CI success 0744e76d** (C 0744e76d: Ink 16 → 7 tongues + `InkFleck` 9 on the same InkFlecks sheet, Same row, the budget drops both; 23 particles per spike perfect). **A-281** (C, after R-246): the fleck look and the tongues' lifetime exactly from `N13.luau` §7 (the ⅓ guess replaced; the ink is thrown BACK in the code, so the 5:4x note's "bloomed forward" is withdrawn for the ink). R-247 CLOSED (the stage's Spike / JumpServe fly real paths). **Owed (A):** film pass 8; the real-time trail take (drive C: full); slices 3–6 each filmed.
- **N8 (Architect, 5:1x AM Dec 9, from A's film pass 7; the exact build, rows and film bar are in **A-279**, same run):** slice 2's ink is 4–6× the stage's ink area (own peak 6.3 % near-black vs 1.1 % in `handoff/clips/spike_N13_own.mp4`) and, thrown back along −v_out, it flies at the own shoulder camera and hides the star f1–f3. The spec disagrees with itself (prose: 7 tongues + 9 flecks at graded sizes; spec.json: 16 at one size). **C, next slice:** follow the prose and match the stage clip's ink area per view (A measures it the same way: near-black share above the plate, own / side30 / floor); keep the tongues inside / behind the star from the own view (the stage's "FWD" bloom-forward placement, PROCESS.md N5–N6). Max intensity still holds: the target is the human's keeper, not smaller.
- **PARITY, NOT "CLOSE" (human 6:2x AM Dec 9: "I don't accept that there's no way what is built in studio won't replicate in game"; Architect's research: he is right).** Nothing about the engine forces a difference: the prototype and the game are both Luau on the same Roblox renderer, and the uploaded textures read back pixel-identical (A's T-258 / T-270 read-backs). Pooling, `:Emit`, ids instead of `rbxasset://`, and the Config layout change no pixels when every property is set the same way. The only real differences are the scene (lighting, court, camera) and per-particle randomness, and both are controllable. So:
  - **C transliterates, never reinterprets.** Port `prototype/N13.luau` layer by layer with the same property values, the same curves and the same e-clock (seconds since contact). Only the plumbing changes: pool instead of `Instance.new`, asset ids instead of `rbxasset://`, numbers into Config. Any value C cannot carry over 1:1 goes in STATUS-C with its reason (a Q if it changes the look).
  - **New parity row (A, every slice):** run the prototype cue and the game port **in the same place (test spike), the same FxStage spike (same path), the same camera preset and frame times**, with a deterministic test switch in both (every random range collapsed to its midpoint: Rotation, Speed, Lifetime, Spread, FlipbookStartRandom off). Diff the frames (stepcap at f0…f24): the per-frame effect mask IoU ≥ 0.9, the colour histograms of the effect pixels close, and the extents / centroid within 2 px at 1080p. Any miss is a bug for C, not "the game environment". Then a normal (random) run by eye side by side.
  - **The scene stops differing at the source:** the human's look-dev moves from the Baseplate stage to `vfx-lab` (built from the repo with rojo + test spike's lighting dump; the game's real court, camera and FxStage; never published, never Rojo-connected). The tuned skill gets a "vfx-lab mode" (Architect, skill v2.2). Until then A records test spike's Lighting (Technology, Brightness, ClockTime, Ambient, OutdoorAmbient, ColorShift, EnvironmentDiffuse / SpecularScale, Exposure, the post effects) to `docs/art/vfx/spike_v2/test_spike_lighting.json` (Stage.dumpLighting's fields), so the stage can match it.
- **Skill v2.2 contract (7:2x AM Dec 9; the human installs it):** (1) **vfx-lab** is built from the repo (`rojo build default.project.json -o ...\vfx-lab.rbxl`, or the skill's `net_lab.py build`) plus test spike's lighting applied from a one-time read-only dump (`lighting_dump.luau`, Command Bar in test spike); never published, never Rojo-connected while open, never test spike. (2) **C: add the deterministic switch to the game port:** `Config.Anim.Fx.Deterministic` (Studio test use only) or the Workspace attribute `NetFxDeterministic = true` collapses every random range in SpikeFx / the touch layers to its midpoint (Lifetime / Speed / Rotation / RotSpeed NumberRanges, SpreadAngle 0, FlipbookStartRandom false, any math.random jitter fixed); while on, set `Workspace.NetFxDeterministicAck = true` so the skill knows the port honours it. Rows + a mutant. (3) **A: parity** with the skill's `netfilm.py --parity` (prototype cue with ImpactEffects + ContactEffect off vs the game effect with the cue off, same FxStage spike / camera / frames, deterministic) and `net_parity.py` on stepcap folders for the strict check (IoU ≥ 0.9, centroid / extents ≤ 2 px at 1080p, colour distance ≤ 0.20, f0–f24).
- **SUPERSEDED BY T-271 (10:3x AM Dec 9):** the row-by-row port stops at what is committed; N13 becomes `Looks/Spike.luau` on FxKit (T-271), which is 1:1 by construction. Keep the committed slices only as the fallback rows.
- **ONE PASS, NOW (human 9:5x AM Dec 9: "I shouldn't have to tell you what's missing shouldn't you be able to copy the code line for line").** C: stop slicing. Transliterate **every remaining section of `prototype/N13.luau`** (lens cross, thorny rings + ShockCone, sonic rings, the forward helix swirl, floor ring + FloorCrown, the Ribbon v2 beam with glow head + glow puffs + near-camera fade, sparks, spears, glints, back star, cool streaks, droplets), section by section in file order, with the same values, curves and e-clock, in the next commit or two. This replaces the old Trail on the spike (it stays only as the phone / Reduce Motion fallback the spec names), plus the deterministic switch. **Top of C's queue, above R-253 / any R or A item.** Each section's port names its N13.luau line range in a comment. The 6 library textures without ids yet (they wait for the human's upload-folder approval) get their Config keys with id "" and the closest uploaded sheet as a marked stand-in, swapped when A uploads. The human must not see a partial spike again: A films only once the whole file is ported, then runs the parity diff.
- **Supersedes** T-267's spike ribbon part (the receive / jump stroke swirls stay in T-267); T-265's sense fix still applies to every other aimed burst.

### T-269 — FxStage: a Studio-only stage that serves a ball and fires any touch at any grade on demand, so every effect can be filmed in the real game in one command (human, 9:0x PM PST Dec 8, watching the vfx-designer skill spawn balls, hit them and film in a test place: "this feature that their vfx skill has i want for ours so get to it")   [lane C, FIRST after the claimed T-258 slice 2; lane A uses it in the film loop; Studio only, DebugGate]
- **Status (11:0x PM PST Dec 8 scheduled run):** slice 1 **code ACCEPTED** (C da0a4f1, CI success; read in full, R-240 minor follow-ups). Folder is `ReplicatedStorage.NetDebugClient.FxStage` (client-made; accepted over the spec's `NetDebug`). Known limits: Dive draws the soft row only (hard needs `speed = 95`), remote Block draws the soft row (the Q-211 gap, A-268). **Owed (lane A):** the first test-spike run (`sequence` per preset; ball not ended between touches, own camera faces each shot, stand-in pivots), then the film per Done-when. DONE only after A's film + the human has seen it.
- **Why:** the skill's film loop works in an empty Baseplate with its own stand-in ball. Ours must film **the real game's** effects (SpikeFx / ContactFeedback / BallRenderer, Config.Anim.Fx) in test spike, every touch, own and remote, repeatably. Today lane A would have to play each touch by hand with the practice ball, so grades and positions vary, and the remote view needs a second client.
- **Build (client, Studio only via `DebugGate.on()`; no remotes, no sim input; hash unchanged):** a ModuleScript `FxStage` with a BindableFunction `ReplicatedStorage.NetDebug.FxStage` (client side, like BallDebugLaunch on the server) taking `(op, args)`:
  - `"touch", { kind, grade, speed?, from?, aim?, view? }`: places the local character on a fixed court spot, builds the touch's trajectory with the real builders (TouchMath, the same as the practice path), and plays it through `BallRenderer:PracticeTouch` (T-262: publishes both Impact stages with that grade). Kinds: Spike (perfect / good / late), JumpServe, FloatServe, Set (perfect / good), Receive (perfect / good / late), Dig, Dive (hard / soft), Block (stuff / soft, against a ball launched into the hands), Feint.
  - `"remote", { kind, grade, ... }`: the same touch drawn as ANOTHER player's (the `remote` Impact stage + the remote ball path), with a stand-in rig (a DummyService dummy) as the toucher, so the remote-viewer look is filmable from one client.
  - `"camera", { preset }`: fixed presets: `own` (the real shoulder camera at the contact), `side10` / `side30` / `side60` (a remote viewer 10 / 30 / 60 studs off the contact, level), `top`. Restores the player camera on `"reset"`.
  - `"sequence", { list, gap }`: runs a list of touches with a gap (default 1.2 s) and returns the contact times (for `qa.py net --touches`).
  - `"reset"`: clears balls / effects / camera, back to normal play.
- **Film (lane A, tuned vfx-designer skill):** `shoot.py` / `stepcap.py` around `FxStage:sequence` per camera preset; `qa.py net` with `--touches` from the returned times, `--view own|others`; clips + verdicts committed to `docs/art/vfx/film/<date>/` (≤ 2 MB each). One command per batch, so the loop re-runs in minutes after every C VFX slice.
- **Rows:** pure parts (the preset camera CFrames, the touch list → trajectories with the requested grade, the sequence's contact times) in a shared `FxStageMath` with a spec; mutants (wrong grade passed, remote drawn as own, camera not restored). The BindableFunction exists only when `DebugGate.on()` (row: absent in a published server).
- **Done when:** A runs one `sequence` per preset in test spike, films every touch own + side30, `qa.py net` reports per clip, clips are committed and the human has seen them.

### T-268 — Published-only bugs: fix the audit's findings and test every mechanic under real network conditions (human, 8:0x PM PST Dec 8: "test everything so that it doesnt mess up in the published game threre could be more bugs we dont know about like blocks sets ball phasing ball hitbox and whatnot"; then "prioritize the vfx for now")   [all lanes, AFTER each lane's VFX items; item IDs from `docs/research/PUBLISHED_ONLY_AUDIT.md`]
- **Source:** `docs/research/PUBLISHED_ONLY_AUDIT.md` (4 read-only Fable audits on 86b6fb8: file:line, mechanism, scenario, repro and fix direction per item). Read the item before coding it; verify, don't trust. Each fix gets rows + mutants, and a re-check in A's matrix (item 0).
- **Item 0 (A): the published-conditions test matrix** (replaces "one Studio session" in T-264). Every mechanic: serve (float / jump), receive (in arms, 1.5 / 2 / 3 / 4 studs to each side, high, low, after a landing), dig, dive, set (F / R, buffered, jump set, set call), spike (charge, full, feint, quick), block (stuff, soft, wipe, a dig in the block window), net / tape / antenna touches, Stillpoint (as hitter, as defender, timeout), side-out / rotation / scoring, a player leaving or idling as server, joining mid-rally. Conditions: `IncomingReplicationLag` 0 / 0.1 / 0.2 / 0.3, Test → Clients and Servers with 2 and 4 players, fps caps 30 / 60 / 144, bots 1 / 3 / 6. Steady lag alone won't show B3 (jitter / stalls): add a jitter case (a network conditioner or the real published client, with the human). Log per run the audit's grep lines (`catch-up N studs`, `Contested`, `stale`, `no_ball`, `not_grounded`, `(server-resolved, late)`, the root Y on the touch frame, the bot spike shot clock at the cut). Report a table: mechanic × condition → OK / bug (audit item or NEW). NEW bugs get filed in STATUS-A with the same fields.
- **Lane A (BodyAnimator / pose), T-264 becomes these:** ~~**B1**~~ (code ACCEPTED A b88fa76: `ReceiveContact.shotFrom` + `Anim.FootPin.MaxDrop` 0.5; live readout owed) (P1, not lag: the Receive shot pinned on the shifted step-shuffle body drops the Root into the floor; offline Root −1.88 at the touch, ankles 1–1.5 under the floor; fix + a RigidDrive row that samples the Receive shot), then **B3** (bot spike swing: replicate touch time + planned landing, budget the hit-stop, SpikeLanding waits for the unfold key; **slice 1 code ACCEPTED 5866d3b2**, 12:1x PM Dec 9: the budget + the landing wait; slice 2 = the replicated touch time + planned landing, next), **B5** (receive layer clock), B7 (HighReceive fallback unpinned, your a31be9d path), B8, B6.
- **Lane B (server / sim / hash):** ~~**T3**~~ (code ACCEPTED B f15dbfe, CI success f863b30: `Net.LandingGrace` 0.25 = MaxRewind, hash 80b02373 unchanged) → ~~**T2**~~ (code ACCEPTED B efc95f6, CI success 5fc57cb; the Stillpoint entry → R-241, after K2) → ~~**K2**~~ (code ACCEPTED 30e99a0) → ~~**B2**~~ (code ACCEPTED B 9c8acef, CI success 1763914a; Q-217 → A-277; follow-up **R-244**) → ~~**K3**~~ (code ACCEPTED B c172bae7, CI success c172bae7: `pickGrace` + `holdUntil`; the pick stamp moved to C's R-246) → **R-245** (A's N2: the jump-serve take-off X) + **R-244** → ~~**R-249**~~ (CLOSED fdcc83bf; A's rows PASS) → ~~**T5**~~ (ACCEPTED: code c430b5c9; A's rows 2307913f PASS, `grounded=press` at lag 0.1 / 0.2, correction 0.000) → ~~**B4**~~ (code ACCEPTED B 245f077c, CI success 245f077c: `b.spikeAt` + BotPose's receiveHold then None; A's Bots6 live row owed, item 0) → **A-280** + **R-251** (claimed c426a34f) → **T4** per the ruling below (+ A-278's N4 stale-report hold) → **R-252** (a wipe always lands out, GDD 3.6: `TouchMath.wipeOut`) → ~~K5~~ (code ACCEPTED 2e73506c) → ~~**T6**~~ (code ACCEPTED 7f3c28ae, CI success 4922b1c8, 1:1x PM Dec 9: `TouchMath.rootAtTime` in `sendTouch`, `issuedFor` + `IsLiveOwnRequest` in `liveBallAndSample`; item 3 closed by A-285; A's two lag rows owed, item 0).
- **Lane C (client ball / input), after its VFX items and T-266:** ~~**R-246**~~ (CLOSED 7:1x PM Dec 9: C 38dc4746 + A's rows 8fe86b5e PASS; was: A's N3, the pick predicted) → **R-248** (A's N7: a late cancel blends onto the rolling dead ball) → **F1** (no landing thump / dead ball before the late echo can arrive) → **F2** (block reveal from a landed ball) → **T1** (hit tests on the real path while a catch-up offset is live) → **K1 client** (the blocker predicts its block from its own root history on the spike's arrival; B does the server hold) → **K4** (one thaw signal; with T-266) → F6 → F5 → F7 → K6.
- **Item 0 results so far (A 0bffb4c, bf45ce0, eb115dc, 3ef7950, 609c48b, 5ed0d0e8):** every mechanic accepted and on target at lag 0 / 0.1 / 0.2; NEW N1 → R-243 (CLOSED: A's rows 0.000 at lag 0.2), N2 → R-245, N3 → R-246; slice 4: B2's hold PASS at lag 0–0.2 (own snap ≈ v·d + 1 frame); slice 5: feint / quick and the 30 fps rows all accepted, 0.000 at lag ≤ 0.1 (any fps) and at 60 fps lag 0.2; N4 (stale reports at lag 0.3 → the server copy) + N5 (30 fps reaches `MaxRewind` at lag 0.2) → A-278; N6 → R-247 (FxStage), N7 → R-248. **Slice 6 (A 2307913f):** T5 PASS; jump set, block wipe, stuff block with a mate behind and set call OK at lag 0 / 0.1 / 0.2 (corrections 0.000); a dig in the block window can't be staged in Play Solo (owed with the 2-client rows); A's wipe observation (a slow spike's wipe lands in the blocker's court) → R-252. 144 fps isn't scriptable in Studio (FramerateCap needs RobloxScript): owed to the human's real client with the 2-client rows. **At one-way 0.3 (past `MaxRewind` 0.25) every touch is judged at the clamped t, 0.05 s after the press:** floater 9.1 studs off, spike 6.5, a set and a block into our own net (point lost), a Stillpoint frozen 3.8 lower with an empty map (cooldown spent), a dive `no_ball`, a dig still up (6.5). What to do there is the human's pick `high-ping-touch` (PICKS.json; updated 4:1x AM Dec 9 with N5: recommended now "rewind 0.3 s for everyone, refuse older as too late"); the T4 ruling below waits on it.
- **Ruling on T4 (Architect):** (1) now: `Bot.VirtualLatency` = the median human one-way delay (start 0.06 s, B measures RootReportService's estimates and sets it; hash moves), so bots stop winning every contest by the human's whole lag; (2) award-by-earliest-`t` (holding an accepted touch for the other candidates' delay) waits for item 0's `Contested` counts: B proposes in QUESTIONS with numbers.
- **Done when:** every P1 / P2 item is fixed with rows and passes item 0 at lag 0.2 + 4 players + 30 fps; P3 items fixed or ruled; the human checks a fresh publish from main.

### T-267 — His layered beam ribbon for the spike trail + 3D stroke-mesh swirls for the receive and the jump take-off (human, 7:5x PM PST Dec 8: "which looks better" → his methods; "why did we not use his layering ribbons technique before didnt i tell ur agents to search through and fine tune for us")   [C code after T-262 / T-266 / T-265 C; A uploads (meshes + 2 strips) and films; Architect: the stroke meshes + conversions]
- **Status:** OPEN. **A uploads DONE** (A 6103da81, 10:1x PM PST Dec 8 scheduled run): receive stroke **81568498982668**, air stroke **75094389459783** (Active + Approved, pixels read back equal, PreloadAsync Success). The stroke meshes themselves are code-generated (C). **C next** in its order (after A-268 / A-269 / A-267 / R-238 item 2 / T-265 C).
- **Why it was missed (Architect's fault):** VFX_DESIGNER_ANALYSIS §3 marked "Catmull-Rom Bezier beam ribbons instead of `Trail`" **Adapt**, but no task carried it: T-256 / T-258 wired only the painted sheets, so the trail is still Roblox's `Trail` with our strip. Rule from now: every Adopt / Adapt row of an analysis gets a task ID or a "done in <commit>" in the same commit (STATE lessons).
- **Ribbon (his `Fire.ribbon` / `Fx.arc` pattern, rebuilt our way):** three pooled `Beam` layers along a Catmull-Rom curve through the drawn ball's last N path samples (BallRenderer's drawn trajectory, never the server's): a dark backing (alpha-blended, slightly wider), the body (the pass-5 `BallTrail` v3 strip, `TextureMode` Wrap, scrolling with the ball), a thin untextured white-hot core (his note: thin-line textures vanish on narrow beams). Head-first: the head at the ball, a short bright taper at the head, a long taper to a needle at the tail via the transparency curves; the tail chases and the ribbon erodes head → tail at the end. Pooled segments (no per-frame Instance or NumberSequence allocation; sequences cached per tier). Spike / jump serve only; ≤ 1 ribbon per ball; Reduce Motion / quality ≤ LowQuality → the plain Trail.
- **Stroke meshes (his "mesh particles": stroke meshes on life curves):** the receive swirl = 3–4 arc strips (generated in code, `docs/art/vfx/pass6/`, U along the arc) around the platform at different radii / tilts, each wearing `receive_stroke` (the human's painting), turning at different speeds (the painted receive_swirl's spiral), growing and eroding (UV offset 0 → 1, clamped texture: "erode, don't fade"), 0.25–0.35 s; the jump take-off swirl = 2–3 thin strips wearing `air_stroke` rising around the legs. Pooled MeshParts (Anchored, CanCollide / CanQuery / CanTouch off, CastShadow off). Remote viewers: the same at their tier (the receive is public).
- **Rows:** the curve (through the samples, head at the ball each frame), the taper / erosion curves, the pool sizes, the stroke transforms per life t (pure `RibbonMath` / `StrokeMath`); mutants. Hash unchanged (client presentation).
- **Art (8:1x PM Dec 8):** both strips painted and converted: `docs/art/vfx/pass6/receive_stroke_net_strip.png` and `air_stroke_net_strip.png` (README). **A: upload both as Images** (any free moment; ids in STATUS-A for C). The ribbon body reuses the pass-5 `BallTrail` v3 id.
- **Done when:** A films own + remote at 30 / 60 fps, judged moving (the header rule), beside the current Trail; the human picks.

### T-266 — Stillpoint: keys held during the freeze act at the unfreeze, so a defender can "queue" a receive (human, 7:3x PM PST Dec 8: "when i try to pre receive in the still point ability i cant receive outside of it i have to restart my receive i should be able to \"queue\" my receive basically in still point because im holding right click")   [lane C, after T-262; HUMAN BUG; GDD 3.12b "Queued input"]
- **Today (read from main):** `InputController` drops every press during a freeze (`FREEZE_ALLOWED` = Menu / FreeMouse / ShiftLock) and only holds back releases; `ActionController.stepBuffers` returns early while `GameClock.isFrozen()`. So a right click (or LMB / F / R / Space) pressed during the 2 s freeze never reaches InputLogic, and when play resumes the player is holding keys that do nothing until released and pressed again. An armed buffer from before the freeze may also run out on the real clock during it (check which clock `expires` uses).
- **Do:** at the unfreeze (in the R-154 deferred flush, after the held-back releases), deliver a press for every gameplay action whose key is physically down then (UserInputService state) and that isn't already held in InputLogic: right click → bump stance, LMB with stance → receive charge from 0, F / R → set charge, Space → the jump / block as today's rules decide from the state at that frame. Presses that were down before the freeze and are still down are unchanged (already held). Armed receive / set / spike buffers pause with the game clock: the remaining window after the unfreeze equals the remaining window at the freeze. The hitter's own pick flow is untouched.
- **Rows (pure, InputLogic / a small `FreezeQueue` helper):** held-through-unfreeze keys become presses at the unfreeze frame for each action; a key pressed and released inside the freeze does nothing; an armed receive with 0.3 s left at the freeze fires on a ball entering 0.25 s after the unfreeze and expires at 0.3 s; the hitter's click / timeout paths unchanged; mutants (no press at unfreeze; buffer on the real clock; double press for a key held from before). Client input only: hash unchanged expected (bots don't use InputController); say so with the measured hash.
- **Done when:** CI green; A's Studio check (with T-264's session): hold right click + LMB through a Stillpoint as the defender, the receive is live from the unfreeze without re-pressing; the human checks it.

### T-265 — The spike burst must point where the ball goes on screen from the frame it leaves the hand; today it points left and down (human, 7:3x PM PST Dec 8: "the spike effect should be pointed towards where the ball is going as soon as it leavs my hand for a spike why is it pointing left and down")   [lane A measure FIRST (one Studio Play, with T-264's session), then C fixes; HUMAN BUG]
- **Status:** OPEN. **Part A DONE** (A 6d71294e, 10:1x PM PST Dec 8 scheduled run: `Rotation` is counter-clockwise on screen, so `RotationSense −1` mirrors the star about the screen horizontal; own view 172° off; sense +1 puts it within 2° for every aim and viewer; replicas in `coord/coder/captures/t265/`). **Part C: per A-270** (sense 1, `Look.Spike.ImpactBurst.Rotation` {−14, −2}, screen angle only on FacingCamera quads, rows + mutants). Then A re-shoots; the human judges.
- **Architect's read:** the burst IS aimed per viewer at the contact (`FxMath.screenAngle` → `burstRotation`, `RotationFrame "VOut"`, `RotationSense -1`, `AxisSign 1`), but the sense and the art's axis were never checked in Studio (Config's own comment: "Lane A verifies … flip it here if it points the mirror way"). From the own shoulder camera (ShoulderRight 1.75) a spike's ball leaves the hand to the **right and down** on screen (−30° to −70° for camera pitch 0 to −20°, my projection); the human sees **left and down**, i.e. ≈ 180° − θ: a horizontal mirror, which needs both the sense and the art axis wrong (or the sheet's long needle not on the cell's +x). The pass-5 star (`Look.Spike.ImpactBurst.Rotation` 2..14) goes through the same `burstRotation`, so it would inherit the error.
- **Do (A):** practice ball and a bots rally, own view, aims left / straight / right × level / down; for each, read the emitter's Rotation at emit, the ball's screen direction over its first 3 frames (WorldToViewportPoint) and a screenshot of frame 1–2. Report the offset between the drawn long axis and the ball's screen direction (expect a constant: 180° − 2θ pattern = mirror; a constant = an art-axis offset). Also from a remote viewer.
- **Do (C):** fix `RotationSense` / `AxisSign` / the per-sheet axis offset from A's numbers (one pure function with rows: the drawn axis equals the ball's screen direction within ±15° for every aim, own and remote, pass-3 needle and the pass-5 stars 12 / 13), and aim at the contact frame (already true: check the practice path computes the angle too).
- **Done when:** A's re-shot shows the star's long axis along the ball's screen path from the first frame for every aim; the human sees it.

### T-263 — Spike, set and receive charge time 0.45 s, all three (human, 7:2x PM PST Dec 8: "the spike time is taking too long", then "change it all to 0.45")   [lane B (Config + hash), FIRST after its claimed T-260 commit; any idle lane may take it if B is still deep in T-260; HUMAN TUNE]
- **Do:** `Config.Spike.ChargeTime`, `Config.Set.ChargeTime`, `Config.Receive.ChargeTime` 0.57 → **0.45** (comment: human 7:2x PM Dec 8, T-263; was 0.57 T-234). Nothing else changes (Jump.ChargeTime 0.33 and the toss 0.8 stay). GDD 3.4 / 3.5 / 3.6 already say 0.45.
- **Follow-through:** every pin that reads the old 0.57 (tests that hard-code it; the bots' full-charge timing: `BotBrain.contactTau` / `Bot.DescentSpike` notes, the T-234 / Q-181 reasoning that full bot spikes need the float; the charge bars at the cursor; the 0.85 s buffers are unchanged). Re-measure and report the default hash (it will move: the bots' charges are sim input) and the 60 × set sweep vs 825e222e, as for every bot-reaching change. Say in STATUS whether bots now reach full spikes on the rising branch / apex (T-234 was blocked at 0.57 because bot contacts are at 0.36–0.49 s).
- **Done when:** CI green, the hash re-measured and recorded, and the real-client check owed to the human (hold each key: full in 0.45 s).

### T-262 — Practice-ball touches play the same per-touch VFX as match touches (human, 7:1x PM PST Dec 8: "its the wrong effect its the old one", "and no receive vfx", testing in Studio with the practice ball)   [lane C, TOP (after the claimed A-264 item 2); A: confirm in Studio; HUMAN BUG]
- **Cause (Architect, read from main 78457b1):** `BallRenderer:PracticeTouch` calls `ContactFeedback:Touch(kind, p0, v0, true)`, i.e. `touchLive(..., viewed = false)`, so it never `publish`es on `ContactFeedback.Impact`. `SpikeFx:Touch` (every pass-5 sheet, `Sheets.Touch` / `Sheets.Look`, the T-251 touch layers) runs only from `Impact`. So a practice spike falls to `touchNow`'s `SpikeFx:Impact` (the pass-2/3 recipe, "the old one") and a practice receive / set / dive gets the puff only. Match touches (Bots1/3/6, key 4) already draw the new views. The human tests with the practice ball, so today he can't see any of T-251 / T-256 / T-258.
- **Do:** a practice touch is an own touch with no server: publish it exactly as a match touch publishes for our own view (`publish("predict", …, "own", confirmLayers("predict"))`, then the graded stage) so `SpikeFx:Touch` draws it, and suppress the puff / `SpikeFx:Impact` the same way `viewed` does. The grade: the one the same press earns in a match (the same pure grading the echo carries: find where the server / TouchMath grades it and call that on the client with the practice ball's local values). If a kind has no locally computable grade, use the predict layers alone and say which kinds in STATUS. Practice must also draw the trail on a practice spike (pass-5 strip) and the stuff / block rows if practice can produce them.
- **Rows:** a pure seam (e.g. `FeedbackMath.practiceStages(kind, grade)` or the publish arguments) with a spec row per kind (Spike / Receive / Dig / Set / Serve / JumpServe / Dive / Block where reachable): the practice touch publishes the same `Impact` (stage, tier, layers, marker) as the match touch of the same grade at the same speed; and no puff / no `SpikeFx:Impact` when it does. Mutants: practice skips publish; puff still plays; wrong grade source. Client presentation only: the default hash must stay **825e222e**.
- **Status:** **CODE ACCEPTED 8:2x PM PST Dec 8** (C e28d47c; CI success on 76da9b0, which contains it): `FeedbackMath.practiceStages` publishes predict + echo (delay 0) with the match grade from `reportRequest` (same clientTime; every call site reports before it predicts), `touchLive(viewed)` drops the puff / old `SpikeFx:Impact`, the practice toss makes a spike the jump serve. Owed: A's Studio strip below, then the human.
- **Done when:** CI green, and lane A's Studio strip (practice ball, own view) shows the pass-5 spike star + fanned sparks and the receive thump ring; then the human checks it himself.

### T-260 — Bots press a receive when the ball is nearest the platform inside the same box window, not at the box's top face (A-262, from A-249 (b) / Q-206; Architect, 6:1x PM PST Dec 8)   [lane B (bots + hash), after T-253 part B; A: the receive re-measure]
- **Status (6:1x PM PST Dec 9 scheduled run):** **A-266's build IN CODE** (B 603d1cef, CI success; read clean, flag 0, hash 80b02373 measured); the flag-1 sweep failed 2 of 3 margins (pass error +0.446 [+0.431, +0.471], in band 44.7 %; side-out +0.5 PASS) → Q-218 → **A-286**: the makeable candidate nearest the sweet height with the press at the crossing; digs keep the fallback and leave the ≥ 80 % denominator; the aim diagnosis row first; `sweet` recorded per receive; same sweep and margins.
- **Status:** **PART 1 IN CODE 8:1x PM PST Dec 8** (B 76da9b0, read clean: `receivePressAt` / `receiveWindowEnd` / `receivePressT` / `receiveSweet`, `Bot.ReceiveSweet` {1.811, −0.294} from `tools/receive_sweet`, flag `Bot.ReceiveAtSweet` BUILT 0, hash 825e222e unchanged, 6 rows, 3/3 mutants). The flag-1 sweep failed both margins with the entry root (Q-210) → **A-266: spec item 1 is replaced** (flag 1 picks the root for the press: the earliest makeable sample within `Bot.ReceiveSweetBand` 1.0 of the sweet height, root = ball − facing · fwd; no candidate → the entry root + the committed press). Same margins + "contact within 1.0 of the sweet height on ≥ 80 %". Flag stays 0 until that sweep passes. Hash moves when the flag goes on.
- **Why:** on the human's T-244 box (3.9 thick, tilted) `BotBrain.receiveIntercept` takes the **earliest** makeable in-band sample, so the bots touch where the ball enters the box's top face: p0 a median **+4.10 above the root** (~3 studs over the head; A 2f81d3d, n 31), 1.25 to the side. No receive pose reaches that (surface gap median 3.03 vs bar 1.0), and 12 of 18 above-head contacts sit past `HighReceive.ReachSide` (A c8a8675 / Q-207). A human pressing while the ball is inside the box touches at the press; a perfect bot picks the best press (A-262).
- **Spec:**
  1. **Root choice unchanged.** `receiveIntercept` still picks the earliest makeable sample and its root (positioning, cost and the R-101 front bias as today).
  2. **New pure helper** `BotBrain.receivePressT(traj, root, facing, tFrom, tTo, sweet): number`: over `[tFrom, tTo]` (the samples where the ball is inside that root's box, the box exactly as the server judges it, from the intercept's `t` to the last in-box sample minus one `INTERCEPT_STEP`), the time whose ball centre is nearest `sweet`; ties → the earlier. Golden-section or the 1/60 scan plus one bisection step; within 1/240 s of the analytic nearest point.
  3. **`sweet`** = the platform's forearm-mid in the bot's root frame for the default bump pose, from the same FK the client draws (not a literal): a Config key `Bot.ReceiveSweet = { fwd, up }` whose comment names the FK readout that produced it (B prints it; A confirms it against A-249's live forearm numbers).
  4. **The press:** the bot's receive press (or its buffered fire) happens at `receivePressT`, never earlier than the box entry and never after the last in-box sample: the ball is in the box at the press, the server judges it at the action time (class A), so it is a touch any player could make. **Exactly one** receive per ball (class L: no fire at the entry as well).
  5. **Flag** `Bot.ReceiveAtSweet` (FLAG BUILT, 0 = today's earliest touch; on after the sweep passes). The client's drawn receive (ReceiveContact's tc) follows the touch it is given: no client change expected; if one is needed, leave a hook and say so (A's lane).
- **Rows (pure, tests/BotBrain or a new spec):** `receivePressT` on a steep serve (60° descent), a 30° pass and a flat 10° drive, at 30 / 70 / 120 studs/s: the result within 1/240 s of the analytic nearest point and inside `[tFrom, tTo]`; a ball whose entry is already the nearest point → `tFrom`; a ball that leaves the box before reaching the sweet height → the last in-box sample. Mutant: `return tFrom` (today) fails the steep row. A one-press-per-ball row (two consecutive frames inside the window fire once). The table runs at 30 / 60 / 144 sim-frame spacings for the scan (class F).
- **Sweep (declare before running, L8; 60 × set vs the default hash of the day, flag 0 vs 1):** the bots' receive contact height above the root (median, report); receive-to-setter-target error, median, **CI upper bound of (flag 1 − flag 0) ≤ +0.25 stud**; side-out rate **within ± 3 pp** (CI); rally length (report). A borderline result runs the full 60 × set.
- **Acceptance:** rows + mutant pass; sweep inside the declared margins; flag on, new default hash in STATUS; **A** re-measures A-249 (b)'s receive surface gap on Bots6 (median ≤ 1.0, n ≥ 20) and the Q-207 share past `ReachSide`.
- **Playtest (A, after):** Bots6 spectate: the bots' receives meet the ball at the platform (waist to chest), not over the head; 2 labelled side captures, before / after.

### T-261 — **PARKED 8:3x PM Dec 8 (human: "i dont care about sound cancel those things for sound")** — SFX pass 2 into the game: upload batch 1, wire every bank, fill the silent layers and missing triggers (human, 6:3x PM PST Dec 8: "no limits no shortcuts … whatever we can use, use it, whatever we can build upon lets do that aswell", on the bought SFX Designer v1.5.0)   [any lane: the skill sync first; A: upload; C: wiring; human: listening]
- **Why:** 0 of our 77 sounds were ever uploaded. Every touch plays Roblox's default thump, and the extra layers are silent (T-189 part A dropped out of A's order on Dec 6). Our synth hits are 92–99 % below 300 Hz, so they lose 6–15 dB on a phone speaker.
- **Pass 2** (`docs/art/sfx/pass2/`, Architect, built from the bought skill's method):
  - 92 takes for 30 events, from 62 trimmed CC0 layers (Kenney + Freesound) plus our synth.
  - All pass `check_sfx`. Phone loss is −1 to −4 dB (was −6 to −15).
  - Reels and spectrogram sheets are in `pass2/reels/` and `pass2/sheets/`; the Banks mapping and the upload batch are in `pass2/README.md`.
  - The whistle and crowd are still improved synth. CC0 recordings are listed for the human to fetch.
- **Item 0 (ANY lane, first, one command; red-main guard):** `lune run tools/skill_sync --fix`, then check_all, then commit the `.claude/skills/game-sfx` copy. The Architect's `docs/skills/game-sfx` upgrade (recipe renderer, phone / hit / tone / variation checks, the quota / live / pre-roll tools, self-test 20/20) lands in the same push. Until a lane runs it, CI's T-191 row is red.
- **Part A (lane A, after item 0):**
  - Upload **batch 1**: the 60 files listed in `pass2/README.md` as Audio. Open each freesound URL in `pass2/sources/sources.json` once to confirm CC0 first.
  - Grant the experience access, and record the ids in STATUS-A and in `pass2/manifest.json`'s asset ids via C.
  - Check the account's real quota (100 / 30 days unverified, 2,000 verified). `docs/skills/game-sfx/scripts/roblox_delivery.py quota` plans it.
  - Studio look: the onset timing of 3 hits after upload (Roblox processing once added lead silence), and the voice pool under a rally.
- **Part C (lane C):**
  1. Put A's ids in `Config.Audio.Banks`, plus the new banks SetPerfect, DiveLand and later ServeJump, per the README mapping.
  2. Every layer falls back to nothing silently today. Keep the main-layer fallback, and **log once** per empty bank in Studio.
  3. Triggers that have no code yet: whistle (rally start = short, point = long, game = double), wind-up and pass-by whooshes, dive landing, and the UI tick / confirm / error.
  4. The let-cord path (no fallback, `ContactFeedback.luau:517`).
  5. `PeakOffset` for pass-by is about 0.04 s now.
  6. Variation pick with no immediate repeat.
- **Rows:**
  - each bank resolves to a non-empty id or logs once;
  - each trigger fires once per event at 30 / 60 / 144;
  - the variation picker never repeats.
- **Human:** listen to the three reels (pass 1 vs pass 2, plus `_phone300` copies). Say "keep", "punchier" or "softer" per section. Optionally fetch the CC0 whistle / crowd recordings named in the README.

### T-259 — Air movement and the tilt, as the human found them: A / D in the air steer at walking speed (never sprint speed); the tilt only while holding block (human, 5:4x–6:0x PM PST Dec 8)   [lane C first (player); lane B (bots + hash) after; HUMAN BUG: top of C after the claimed slice]
- **Status:** OPEN. **Part C code ACCEPTED 7:00 PM PST Dec 8** (C e85a78d; CI success on 73dbd0f): `InputLogic.airSteerSpeed` / `sideShare` (in the air only the sideways share of the target is capped at walk speed; **Q-209 → A-265: W / S keep their speed**), `TouchMath.airLeanKeys` (the lean reads A / D only while block is held). **Owed:** the real-client check (HUMAN.md "no rush" list, or lane A); **part B** (lane B, after T-260, by A-265's rule; `Bot.BlockGlide` stays 1).
- **The human, verbatim, newest first:** "holding a and d in the air always moves you like normal jumping but you only tilt when holding block" (6:0x PM: confirms rules 1 + 2 below: A / D in the air move you as in a normal jump, at walking speed, blocking or not; the tilt needs block held); "i figured out the problem with the tild speed when you tilted if u were holding speed before the jump you would glide at the same speed as if u were sprinting, tilting only happens when u are holding block and holding a and d in the air is always walking speed". Earlier: "when tilting during ur block you dont speed up you stay the same speed idk why you did that"; "tilting in all aspects keeps ur speed unchanged". **The newest message replaces the Architect's 5:4x / 5:5x reading** ("A / D add no speed"). Don't build that.
- **The bug:** if you were sprinting when you jumped, A / D in the air glided you along at sprint speed. The Humanoid's air control steers toward the current WalkSpeed, which is still the sprint speed in the air.
- **Rules (GDD 3.7 / 3.2):**
  1. **In the air, A / D steer at walking speed:** air control's target speed is `Movement.WalkSpeed` (16), never `SprintSpeed` (24.4), whatever you did before the jump. W / S and the take-off momentum are unchanged [assumption: the human named A / D; ask before capping a forward sprint jump].
  2. **The tilt (air lean) only happens while holding block in the air.** This undoes T-255 C3's "every airborne player": a spike, set or plain jump doesn't roll. The lean's rate, cap and fall decay (600°/s, 30°, 0.95^(60 t)) are unchanged. The block box rolls with it as before.
  3. Holding A / D while blocking does both: the tilt, plus steering at walking speed.
- **Part C (lane C, `CharacterController` + the lean source):**
  - While airborne, the Humanoid's WalkSpeed (the air-control target) is `Movement.WalkSpeed`. Sprint speed applies on the ground only, and the speed is restored on landing.
  - The lean reads A / D only while block is held in the air.
  - **Rows** (each at 30 / 60 / 144 fps):
    - a sprint jump with D held → the sideways speed settles at 16 (± 0.1), never 24.4;
    - a block jump with D held → tilt to 30° in 0.05 s and sideways 16;
    - a spike / plain jump with D held → no roll;
    - releasing block mid-air keeps the roll and lets the fall decay finish it.
  - **Mutants:** the air target left at sprint speed fails; the lean on non-block jumps fails.
  - Real-client check (the published game / Team Test) per the real-input rule.
- **Part B (lane B, after C):**
  - bots' air steering targets walk speed;
  - bots lean only while blocking;
  - the T-255 B item 4 air-lean scope follows rule 2;
  - the hash move and the 60 × set table vs 243eb678.

### T-258 — Wire pass 5 v2 with the review fixes: own-view burst never over the ball, no grade leaks, the receive without a whole-ring spin, a jump take-off swirl (Architect, 3:3x PM PST Dec 8, from three reviews of pass 5 + the human: "i dont like how the receive GIF rotates … it should be a swirl effect", the whole-ring spin "would be better for a jumping animation")   [A: upload first; C: code after T-251; A: Studio strip]
- **Status:** OPEN. **Part A uploads DONE** (A d0424d2: the 9 v2 sheets; A 9dc8ed7: the 5 re-paints, ids in STATUS-A). **Part C slice 2 code ACCEPTED 9:0x PM PST Dec 8 scheduled run** (C 8ba9fde; CI success on 8ba9fde: the 5 re-paint ids, item 4 receive swirl (Rotation 90 fixed, no spin; heavy side checked on film), item 3 ink (own spike perfect on the graded echo only, public stuff), item 7 `SpikeFxModel.sheetBudget` (quality ≤ 5: ≤ 2 sheets, ink dropped first), item 6 soft block `Remote.Scale` 1.0, the palette cache per layer table). **DONE only after A's film** (header rule). **Slice 3 code ACCEPTED 10:1x PM PST Dec 8 scheduled run** (C e48e951; CI success on e48e951): item 5 take-off swirl on its own 6-rig bank from BodyAnimator's `startTakeoff` edge, `FxMath.Layer.RotSpeed` written every emit (R-238 items 1 + 3). **Not DONE:** the ring draws under the floor (Q-212 → **A-269**, ZOffset 0); **A-267** (receive puffs → 0) and **R-238 item 2** (ink spin) not in yet; **A-268** (the stuff row never drew). **Part C slice 1 code ACCEPTED 6:1x PM PST Dec 8 scheduled run** (C 7409b2e; CI run 48207617480 on 163f52e success, contains it): the v2 ids, `Sheets.Look` + pure `FxMath.touchLook` (own / Remote), `Layout.OwnCore` (no core quad under the painted stars), Random = one static cell (R-237 CLOSED), band OneShot, trail LightEmission 0, dive dust 0.3 s FacingCameraWorldUp, float pop own only; spike perfect 6.0 studs + 4 sparks, good 4 sparks. **Left for C:** the 5 re-paint ids, items 3 (ink), 4 (receive swirl), 5 (take-off swirl), 7 (budget gate), soft block `Remote.Scale` 1.0 (A-261). **Row correction (Q-205 → A-261, the Architect's error):** item 2's "the own-view burst offset puts the ball in front at frames +1…+6 (pure geometry row)" is impossible by depth and is withdrawn; C's row 18 (in front at frame 0, off the star's centre on the v_out side at +1…+6) replaces it, and A's strip judges by A-261's declared rule (fallback own ZOffset −8). "Others the same for every grade" = nothing depends on the timing grade (A-261). **Owed (A, Studio):** the strip (own-view spike at 150 / MaxSpeed, frames 0…+6; the glints' static cells; the band's 1-3-2-4 order).
- **The spec is `docs/art/vfx/pass5/motion_v2.json`** (per touch: layers, sheets, sizes, curves, who sees it) with its moving previews in `pass5/motion_v2/` and the why in `pass5/README.md` "v2". Per the VFX-IS-JUDGED-MOVING rule, match the previews; Studio strips are the in-game check.
- **Part A (lane A, first, small):** upload the 9 `pass5/*_v2.png` as Images (new assets; v1 ids stay valid). Ids in STATUS-A for C. **Then (5:5x PM): upload the 5 re-paints** `receive_swirl_net_4x4_v2.png`, `ink_flecks_net_2x2_v3.png`, `ball_trail_net_strip_v3.png`, `block_band_net_2x2_v3.png`, `set_glints_net_2x2_v3.png`; C uses them instead of the same-stem v2 sheets (motion_v2.json already points at them).
- **Part C (lane C, after T-251's slices):**
  1. **SpikeFx builds every flipbook kind:** today only Grid4x4 OneShot is built (`SpikeFx.luau:134`). Add Grid2x2, `Random` (+ `FlipbookStartRandom`, `FlipbookFramerate 0` = one static cell per particle) and `None`, from Config per layer; pooled at Init.
  2. **Own-view spike never covers the ball (R1):** the burst quad sits ~1 ball width back along −v_out with ZOffset −2.5 (motion_v2 `spike_perfect`); Rotation = v_out − 8° ± 6°; Size 4.8 → 5.5 → 6.0. Others: star ×0.55 + 4 sparks, the same for every grade.
  3. **No grade leaks (R5):** the set ribbon is removed for everyone; set glints and the spike-perfect ink are own view only; the stuff-block ink is public.
  4. **Receive:** the ring keeps one orientation (RotSpeed 0, Rotation = the pass direction's heavy side), 1.2 → 2.0 studs, receive orange (never white), eroding; others ×0.6. **Now the painted 16-frame `receive_swirl_net_4x4_v2.png`** (5:1x PM; motion_v2 `receive` / `receive_remote`: Grid4x4 OneShot, 1.6 → 2.4 studs, 0.24 s, others ×0.6 0.22 s); **A uploads it** with the v2 set (one more Image).
  5. **New: jump take-off swirl** at the feet on every jump take-off (the v2 ring flat, 1.0 → 1.6 studs, RotSpeed 90–150 °/s, neutral dust tint, 0.25 s; others ×0.6). Hook it to the take-off edge the jump code already has.
  6. **Block band OneShot** (the v2 sheet is already in play order), soft block others ×1.0; **trail** `LightEmission 0`, spike / jump serve only; **dive dust** 0.3 s `FacingCameraWorldUp`; **float-serve pop** own view only.
  7. Stuff block runs 3 sheets: drop the ink when `Fx` budget / low graphics quality says so.
  - Rows: per-touch layer table (own / remote) through the real `touchView`; the own-view burst offset puts the ball in front at frames +1…+6 (pure geometry row); no remote layer differs by grade (R5 row); jump take-off fires once per take-off at 30/60/144. Mutants: offset removed, remote ribbon restored, RotSpeed on the receive.
- **Studio (A):** the motion_v2 previews' twins in Play: own-view spike (ball in front), receive (no spin), take-off swirl, stuff block, at 10 / 30 / 60 studs and graphics quality 1.

### T-257 — Honour Reduce Motion: GuiService.ReducedMotionEnabled gates camera kick / shake and any hit-stop (found while tuning the bought VFX skill, 1:4x PM PST Dec 8)   [lane C, after T-251]
- **Evidence:** nothing in `src/` reads `GuiService.ReducedMotionEnabled` (runtime agent, 1:4x PM). Our skill's flash-safety rules require it (`.claude/skills/vfx-flipbook/SKILL.md`, "Honour `ReducedMotionEnabled`").
- **Do:** one pure rule `CameraMath.motionScale(reducedMotion, screenEffects)`: 0 when Reduce Motion is on, else the Screen effects setting (0–1). Every camera kick / FOV punch / shake (T-189, T-255 C bob) multiplies by it; the T-162 body hold is unaffected (it's pose, not camera). Read `GuiService.ReducedMotionEnabled` at start and on its changed signal.
- **Rows:** the rule table; each consumer pinned to it; mutant: an unscaled kick fails.

### T-256 — Apply the bought VFX skill's methods: T-250 + T-251 now, sizes in absolute studs, then pass 4 (human, 9:5x–11:0x AM PST Dec 8: "I want to rival this guys vfx designer skill", "find out why we haven't applied it to our vfx"; priority "asap")   [C: T-250 + T-251 first (ahead of T-255 slices 3+); A: uploads + install + film loop; Architect: pass 4 art + skill]
- **Analysis:** `docs/art/vfx/VFX_DESIGNER_ANALYSIS.md` (five agents over the bought package). Live today is pass 2: every kind plays the spike star, about 2× too big (§2).
- **Part C (lane C, next, before T-255 part C slice 3 and later):** build **T-250 then T-251** as written, plus:
  1. **Sizes are absolute studs.** A tier's peak size is its own studs at charge 1 and distance 0, not `tier.Size / 4` of the burst (`SpikeFxModel.luau:358`). Per-action peaks come from `PER_ACTION.md`. Charge × ≤ 1.15 and distance comp ≤ 1.4 (pass 3) stay.
  2. **One cheap layer that outlives the burst** (spike, jump serve, stuff only): 3–6 forward sparks, lifetime 0.2–0.4 s, drag so they slow. Lifetimes ± 30 % random. Inside the ≤ 12-particle spike budget.
  3. **LightEmission 0 on the bodies** (burst, ring, puff). LightEmission > 0 only on the white core and sparks (`VFX_DESIGNER_ANALYSIS.md` §3, our rule).
  - Rows: the per-kind layer table (`PER_ACTION.md`) through the real `touchView`. Peak studs per kind at charge 0 / 1 and distance 0 / max. No set or receive star. Mutant: `/ 4` restored fails.
- **Part A (lane A, top of the queue, small):**
  1. Upload `pass3/impact_needle_4x4.png`, `shock_thin_4x4.png` and `puff_2x2.png` as Images (the approved upload folder). Put the ids in STATUS-A for C.
  2. When the human has copied the bought skill to `%USERPROFILE%\.claude\skills\vfx-designer` (HUMAN.md), film each touch kind with its `tools/shoot.py` + `qa.py motion` / `picture` / `compare` flow. Tone limits are re-measured on our court; its dark-stage numbers don't apply. Give the T-250 / T-251 Studio look (sizes at 10 / 30 / 60 studs, quality 1, the Rotation / Squash signs) with those takes.
- **Architect:** pass 4 sheets (value ramp core + 2–3 bands, torn motion-aligned edges, bright leading edge, dark flecks for spike perfect / stuff), and the vfx-flipbook skill updated with the adopted methods. **12:34 PM: pass 4 DRAFT in `docs/art/vfx/pass4/`** (5 sheets, all PASS `check_sheet.py`; 32 grey levels vs pass 3's 8; 16 drawings vs 5). Not for wiring yet: C builds T-250 / T-251 on pass 3; pass 4 swaps in after a Studio look. Ruling on its 33 ms WARN: in-betweens of one motion may run < 33 ms (a 30 fps phone shows a subset of the same motion); a distinct pose or hold stays ≥ 33 ms. Open: 4 sheets on a spike perfect vs the ≤ 2 live-sheet budget (ink only on stuff, or spark + ink merged). Hit-stop + trauma shake for spike / stuff (own screen, Reduce Motion) comes as its own task after T-251 lands.
- **The package is not in this repo** (the human's purchase). The repo carries the analysis and what we build.
- **Part A item 3 (lane A, next after item 1, small): upload the 9 pass 5 painted sheets** (`docs/art/vfx/pass5/*.png`, the human's ChatGPT paintings converted, all PASS) as Images; ids in STATUS-A for C. **C then swaps them in** for T-250 / T-251 per `pass5/README.md`'s table (spike star 13 for spike, 12 for stuff / jump serve, block band, thump ring, dive dust, serve pop, set glints, ink flecks, ball trail).
- **1:4x PM: the tuned skill (VFX-Designer-NET) delivered to the human privately** (five agents: a NET profile and a move sheet per touch, bright-court `qa.py net` gates (ball never covered, flash area / rate, ≤ 0.3 s, size vs ball), `stepcap` filming through Studio MCP screenshots, a portable encoder chain, `--!strict` runtime templates, a converter for his library into our format with 18 converted sheets that PASS `check_sheet.py`, and 8 image-AI prompts). Installed on the PC, lane A uses it for item 2. **Converted library textures may ship in the game** (uploaded as Images by A); the library, its conversions and the skill's code stay out of this public repo.
- **Architect rulings on the tuning's open points:** (1) the receive ring's *visible* ring is 2.4–3.2 studs (the PER_ACTION 1.2–2.0 was the quad and reads smaller than the ball) [TUNE in Studio]; (2) dive dust may live 0.35 s (the one exception to ≤ 0.3 s, it sits on the floor away from the ball); (3) others see a set-perfect ribbon only (no grade text, R5 holds); (4) a jump serve past the 90-stud cull shows nothing to the far side: keep (the sound carries it); (5) dust on every dive landing, touch or miss: yes; (6) T-252's rescale multiplies every stud value by its k (sizes are also given as × ball).

### T-255 — The SPIKED client-dump data pass: every usable number and rule, ours overwritten where SPIKED's code says otherwise (human, 12:1x AM PST Dec 8: "recycle and use as much data from it as you can even if it overwrites ours, create a snapshot of what we had before our changes so we can go back")   [parts B / C / A; B after T-253 part B and before T-252; C after T-254; A after the T-253 / T-254 Studio checks]
- **Source:** `docs/research/SPIKED_CLIENT_DUMP.md` §7 (four parallel readers over the whole 16,944-line dump, 12:1x AM). Mechanics only: never SPIKED's code, names, asset IDs or UI art. **The human's explicit calls tonight stand:** hitboxes 0.85 s (T-249), the tip unchanged, vault dropped, abilities / menus / currency out, our free-cursor mode (T-039) stays. **Snapshot to go back:** branch `snapshot/pre-spiked-dump` = 72ab4c2 (code 4293f31 / 1a29887, default hash 1cb2ec23); `docs/snapshots/PRE_SPIKED_DUMP.md`.
- **Part B (lane B; one hash move with T-253 B if B prefers):**
  1. **Stamina costs (SPIKED: only sprint, jump, regen, V and dive ever change stamina; the meter lives on the client, the server can't add costs):** `SpikeCost` 10 → **0**, `BlockCost` 6 → **0**, `SetCost` 4 → **0**, `ReceiveCost` 3 → **0**; `DiveCost` 15 → **10** [low confidence: a constant 10 sits next to the dive's stamina read in both copies]; `SprintCostPerSecond` 12.3 → **12** (0.2 a 60 fps frame; was his video's 8.16 s); `RegenDelay` 0.3 → **0** (regen runs from the first frame after sprint / jump / V ends, in the air too; **no regen while charging a jump**); `ExhaustedPowerMultiplier` 0.7 → **1** (SPIKED sends the raw meter; nothing weakens a touch at 0 stamina; the "weak touch" flash R-040 becomes dead: remove it with its rows). Keep `RegenPerSecond` 7.015 (the human's own +15 %, T-222) and `RechargePerSecond` 60 (T-253 C). Bots: stamina planning follows. Report the phase standard vs 1cb2ec23.
  2. **Dive = a 1.0 s decaying lunge** (SPIKED: the lunge velocity × (1 − 0.15 · 60 dt) every frame for 1 s, then removed): speed v(t) = v0 · 0.85^(60 t) (frame-rate free), **`Dive.Duration` 0.35 → 1.0**, `Dive.Recovery` 0.8 → **0** (the decaying slide is the recovery; busy 1.0 s, was 1.15), the distance stays `Dive.Distance` (v0 = D · 9.751 / (1 − e^−9.751) ≈ 9.75 D: 90 % of it in the first 0.24 s). The dive box's active window and the bots' dive reach re-solved on the new curve; the 2 s lockout from T-253 C.
  3. **`Serve.Clock` 8 is read by no code** (the readers' grep): verify; if so, wire it (a serve not made within the clock is a fault, GDD 3.10) with rows. (A gap of ours, not a SPIKED number.)
  4. **Bots on the air lean (A-258, Q-203; added 1:0x PM PST Dec 8):** each airborne bot's lean goes through `TouchMath.airLeanTrack` (C's T-255 C slice 3, 36712043) from its own A / D intent: 600°/s up to `Block.AirLeanAngle` 30 (1.2 lean units), the fall cap 0.95^(60 t), a release keeps the roll, upright on landing. Replaces the instant ±1 (= `Block.LeanAngle` 25) in BotService / BotDriver; `bot.blockLean` and the rig's `NetBlockLean` carry the fraction (`TouchMath.historyLean` already accepts ±1.2). Same mechanic as the players, no faster (perfect choices, not a superhuman lean). Rows at 30 / 60 / 144: a bot's lean reaches 30° 0.05 s after its side intent starts and is upright on its landing frame; mutant: instant side back → fails. Hash move (with items 1–3 if B batches); re-pin BlockAudit ×2, TakeoffContact, ThreatRead, Ape, MatchFormat seed 4, SetCall (C's Q-203 list); 60 × set phase standard vs 125696e2 in STATUS. Then drop "the bots' instant full side" from `Block.LeanAngle`'s Config comment and the GDD 3.7 bots line.
- **Part C (lane C):** **Slices 1 + 2 ACCEPTED (12:0x PM Dec 8); slice 3 (item 3, the air lean) code ACCEPTED 5:2x PM Dec 8 (C 36712043; CI success on 3671204, run 48158613382; R-235 fixed in bd71fd5 and CLOSED; Q-203 → A-258); real-client looks owed (A / the human).**
  1. **Input rules (verify each; fix where ours differs; table rows at −3 … +3 frames, rule 3):** (a) every charge press restarts its meter at 0; switching F ↔ R mid-charge restarts the set charge; (b) one RMB, in this order: holding the ball → the jump-serve toss; a spike charge running → tip; airborne → block (**pressing block cancels a spike charge in progress**); else → receive stance; (c) the receive stance can't show in the air, from the Space press until landing; it comes back on landing if RMB is still held; (d) a set or receive released at 0 charge does nothing; (e) **no jump** while holding the ball, diving, holding V, or with the root ≥ 5 studs above the floor; **no sprint or V start** in the air or while charging a jump; (f) a set charge running when Space is pressed carries through the jump (the jump-set pose: A).
  2. **Camera:** `Camera.ShoulderRight` 1.5 → **1.75**; **FOV 80 walking, 70 sprinting**, tweened 0.5 s Back (was a flat 70 setting: the setting becomes the walking FOV, default 80, sprint = setting − 10); **walk bob**: the camera offset eases toward (0.25 cos 5t, 0.25 |sin 5t|, 0) at 0.25 a 60 fps frame while moving and × 0.75 a frame when stopped (frame-rate free), scaled by the ScreenEffects setting (0 = off).
  3. **Air lean for every airborne player** (was `Block.LeanAngle` 25, blockers only, instant): holding A / D rolls the body toward that side at **600°/s up to 30°**; while falling the cap shrinks 30 · 0.95^(60 t) (the roll is not undone on key release: the shrinking cap squares the body by landing); landing → 0. The block box rolls with the body as today; no other hitbox follows the lean (the ball never changes).
  4. **Robustness / small:** turn off the Ragdoll, FallingDown and Physics humanoid states; the reset button off; opening the M menu frees the mouse; `PracticeBall` default key B → **G**; the low-stamina HUD cues keyed off `SpikeCost` (now 0) re-key to the jump's 9.
  5. **Sound (game-sfx skill placeholders):** a shoe squeak (checked 6 times a second: grounded, moving, direction turned > 60° → pitch 0.8–1.1, other players hear it); the net tape gets its own sound apart from the net.
  6. **A point callout** (core HUD): who and why each rally ended ("<player> hit the antenna / line fault / out / scored") and a visible serve countdown from `Serve.Clock` (part B 3).
- **Part A (Studio + poses):** (1) **dive poses in 8 directions** (front, back, left, right, four diagonals), picked from the move direction relative to the facing, retimed to the 1.0 s decaying dive; (2) a **hitting-hand setting** (right default / left) that mirrors only the spike charge and spike poses; (3) the jump-set pose for C 1 (f); (4) one batched Studio pass over parts B and C (lag 0.1 + 2 players for the stamina, dive and lean rows).
- **Not adopted (and why):** shift-lock-only input (T-039, the human's), the position picker / end-of-match stats (menus out), SPIKED's camera shake (a translation that moves the aim; ours is rotation-only with comfort caps), its client-reported hits without a distance check (ours rewinds), the gamepad's 5× regen (no gamepad phase yet), vault (dropped), abilities.
- **Closed (human 8:xx AM Dec 8: "those questions are irrelevant foot save and rec break are abilities"):** receive break and foot save are SPIKED abilities → out of scope (abilities frozen); the serve-toss charge, the B = SERVE key and a receive-vs-set re-time are not pursued. Nothing owed by the human.
- **Status:** OPEN.

### T-254 — Charge bars work like SPIKED's: one bar per action at the crosshair, green → red as it fills, hidden when not charging (human, 11:5x PM PST Dec 7: "have them work the same way")   [lane C (HUDController / HUDMath), after T-253 part C; A: Studio look]
- **A's Studio look (6:1x PM PST Dec 8 scheduled run, A 00318bc):** cursor bars 26 px above the mouse point, green → red, white stroke at full, hidden the frame after release: PASS. The jump bar's full state never lights (FullHold 0) → **A-264 item 2** (C: lit while c ≥ FullZone). The real-client look (shift lock on / off, the cursor moved) is still owed to the human (MCP can't separate the two).
- **IN CODE 8:59 AM PST Dec 8** (C 812e690, CI pending): receive / set / spike (feint) / toss each get their own bar at the cursor (`GetMouseLocation`, polled every RenderStepped: the real-input rule), green → red, up only while charge > 0; the jump bar fixed, shows the drain, hides on release / cancel; HUDMath rows 1–7 + 9 mutants. **Owed: the real-client look** (lane A or the human: published place / Team Test, shift lock on and off, no button held). Q-201 → A-256 (remove the unused flash keys after T-245).
- **Code ACCEPTED 9:45 AM PST Dec 8** (CI success on bd98cbf, which contains 812e690). Status stays IN CODE until the real-client look (published game / Team Test, shift lock on and off).
- **Source:** `docs/research/SPIKED_CLIENT_DUMP.md` §1 (the four `Shotbar` scripts + the jump bar script). **Behaviour only:** our own plain look (CLAUDE.md: no SPIKED UI art).
- **Today:** one shared charge bar at the bottom centre above stamina (Spike / Feint > Receive > Jump), lingering `HUD.ChargeLinger` after the charge ends, `ChargeFullColour` + a white stroke at full.
- **Do:**
  1. **Receive, set (forward and back), spike** (and a serve toss bar if a charged toss ever exists) each get their own bar, drawn **at the mouse position** (`UserInputService:GetMouseLocation()`, minus the GUI inset), just above the cursor, filling left → right. In shift-lock the cursor is the screen centre, so the bar sits at the crosshair.
  2. **Colour = lerp(green #00FF00, red #FF0000, fill)**: green when empty, red when full (SPIKED: lerp(red, green, 1 − fill)). Replaces `ChargeColour` / `ChargeFullColour` for these bars; the full-charge stroke may stay (our tell).
  3. **Visible only while that charge is above 0**: shown on the first charging frame, hidden the frame the charge ends (release, cancel, touch, whiff, death). **No linger** for these bars (`HUD.ChargeLinger` no longer applies to them; was T-025).
  4. Size changes tween over **0.05 s**, Quad InOut (SPIKED's); the fill is the predicted charge (no lag behind the input).
  5. **The jump bar stays a fixed bar** (SPIKED's jump bar does not follow the cursor): ours stays where the charge bar is now, shows T-253's drain (it shrinks after full) and hides on release / cancel.
  6. Numbers in Config `HUD` (offset above the cursor, width, height, the two colours, tween time); a pure `HUDMath.chargeBarColour(fill)` + `chargeBarVisible(charge)` with rows (fill 0 → green, 0.5 → (128, 128, 0) ± 1, 1 → red; visible above 0 only; 30 / 60 / 144 the same).
- **Studio (A, batched):** each bar at the crosshair in shift-lock and at the cursor with the mouse free; green → red; gone the frame after release; the jump bar drains then cancels at empty (with T-253). A strip at 30 fps.
- **Hash:** unchanged (client HUD only).
- **Status:** OPEN.

### T-253 — SPIKED's jump and recovery rules from the client dump: the jump bar drains and cancels at empty, a continuous running bonus, slowing while charging, V recharge 60/s, jump and dive lockouts (human, 11:1x–11:5x PM PST Dec 7: "i want 1234 and 5 build")   [part B: lane B (jump, bots, hash), after the urgent batch's report commit, before T-252; part C: lane C, next; part A: Studio]
- **Report slices 3–5 ACCEPTED 6:1x PM PST Dec 8 scheduled run** (B 5502d23 / bb460a5 / 163f52e, tests only: live twins for every RunPreSlow, JumpPre253 and ReadPre254 pin; CI run 48207617480 on 163f52e success). Remote press speed claimed by B (6798db2). **Part A Studio rows (A 00318bc): PASS** for the bar fill 0.33 s, drain 0.25 s + cancel at empty (one line per cancel), the slowdown 0.94^(60 t), the 1 s jump and 2 s dive lockouts, V 58–60/s. **Open:** the live full-jump apex is 0.105 short of 13.000 / 14.067 / 14.627 → **A-264 item 1** (A). **Owed to the human:** the 2-player rows (another player's jump height and lockout; HUMAN.md).
- **Part B slice 5 + report slices 1–2 code ACCEPTED 5:1x PM PST Dec 8** (scheduled run; B 6865825 bots slow while charging a running jump, hash 825e222e; B 375f463 / e93c37a live twins on the slowed run-up, tests only; CI run 48199432874 on 73463c8 success, which contains all three; e93c37a reviewed clean, B's A-178 note → **A-259**). Report slice 3 claimed by B (2c79330).
- **Part C ACCEPTED 8:27 AM PST Dec 8** (C 629f871; its CI workflow run completed **success** at 6:46 AM): V recharge 34.5 → **60**/s (0 → 100 in 1.667 s); **`Dive.Lockout` 2 s** from the last dive's start via pure `DiveMath.lockedOut` (the client press does nothing, the server refuses with a reason).
- **Source:** `docs/research/SPIKED_CLIENT_DUMP.md` §1.1, §2, §4 (SPIKED's client scripts, mechanics only: never its code or names). Describe-it-back given 11:1x PM; the human answered the empty case ("when the jump drains and the bar reaches empty ur jump just cancels") and picked items 1–5. **Newer information wins** (the code's rules replace older first guesses; each comment says "was …").
- **Part B (lane B; one hash move):**
  1. **Drain + cancel.** `Jump.ChargeTime` 0.33 fill unchanged. New `Jump.DrainTime` **0.25** (s full → empty = MaxCharge / (40 a) = 10 / 40: SPIKED's `JumpChargeMeter` MaxCharge **10** and drain a = 1, both from the dump the human sent 11:5x PM; was the 0.225 estimate) and `Jump.FullHold` **0** (s at full before the drain; the code shows none). Held past full + FullHold, the charge (0..1) follows the dump's shape in closed form (frame-rate exact): **c(t) = −1 + √(4 − 3 t / D)**, t = time since the drain began, D = DrainTime (c(0) = 1, c(D) = 0; rate −1.5 / (D (1 + c)): slow at full, 2× near empty). A release jumps with c(t). **c reaches 0 while held → the jump is cancelled:** no take-off, no stamina, the hold ends (charge pose / bar / slowdown exit like a release), and a new jump needs a fresh press. Pure helper `JumpMath.chargeAt(heldFor, chargeTime, fullHold, drainTime) -> (charge, cancelled)`; rows at 30 / 60 / 144: held 0.33 → 1; 0.33 + D / 2 → 0.5811 (−1 + √2.5); 0.33 + D − 1 frame → > 0, jumps; 0.33 + D → cancelled; a release 1–3 frames either side of each edge (rule 3).
  2. **Continuous running bonus.** Height = lerp(`MinHeight` 7, `MaxHeight` 13, charge) **+ v_press / `Jump.RunBonusDivisor` 15**, v_press = the root's horizontal speed **at the Space press** (not at take-off). Replaces the on / off `RunMinHeight` 9 / `RunMaxHeight` 14.8 for the height (was T-061 / T-064, at ≥ `RunSpeedThreshold` 20 at take-off; keep the threshold only where an animation picks a running vs standing take-off pose). At our sprint 24.4: full 14.627, tap 8.627 (was 14.8 / 9: his old F9 readings at an unknown speed; the formula replaces them; report both). The float: the hang stays exact at both of T-241's knots: standing full (bonus 0) **1.000 s**, a full jump with bonus **1.8** **1.100 s**; the cut is interpolated by the bonus between `FloatGravityCut` and `RunFloatGravityCut`, continuous and monotonic, continued past 1.8 the same way (T-252's ×1.2226 sprint gives ≈ 1.99). Rows: both knots exact ± 0.005 s at 30 / 60 / 144; walk 16 → +1.067; standing → +0.
  3. **Slowing while charging.** From the press, the movement speed cap × **0.94^(60 t)** (`Jump.ChargeSlowPerFrame` 0.06 at 60 fps, written frame-rate free; ≈ 29 % left at 0.33 s). The normal walk / sprint cap returns on release, cancel, death, respawn or the hold ending any other way (class D exit table). v_press is read before the first slowed frame.
  4. **Jump lockout.** `Jump.Lockout` **1** s from the release **of a real jump; a cancelled hold (charge 0) unlocks at once** (12:2x AM correction from the full dump: the older copy, cleanly decompiled, returns before the 1 s wait on a 0 charge; was "a cancelled hold too"): a Space press inside it does nothing (no buffer). Server: a take-off inside it is refused with a reason (class I / L).
  5. **Bots** (BotBrain / BotDriver / JumpMath readers): plan with the press-speed bonus, the slowdown on the approach, release before the drain (bots never hold past full + FullHold), respect the lockout. Report plans changed, full-charge share, timing misses; phase standard vs 1cb2ec23 (report only) and the re-pins the hash move needs.
- **12:2x AM PST Dec 8 amendment (the full client dump, `docs/research/SPIKED_CLIENT_DUMP.md` §7; newer information wins):**
  - **Height curve with a full zone.** SPIKED: bonus = meter / 1.5 (meter 0..10), and **any bonus ≥ 5.5 snaps to 6** (both copies: the older clean, the newer's `if 5.5 <= 6` remnant). In our 0..1 charge c: height = 7 + **(c < 0.825 ? 6.667 c : 6)** + v_press / 15. So 7 → 12.5 linearly up to 82.5 % of the bar, then **13 flat from 82.5 % to full** (the human's F9 13.000000000000039 = 7 + 6 + a standing root's speed noise / 15). With the drain, the jump stays full until c falls below 0.825: **0.0558 s** after the drain starts (−1 + √(4 − 3t/0.25) = 0.825). Replaces item 2's lerp(7, 13, c). Rows: c 0.8249 → 12.4993, 0.825 → 13, 1 → 13; the drain edge at 30 / 60 / 144.
  - **Jump stamina = 9 + bonus** (bonus 0..6 from the curve above: a full jump 15, a tap ≈ 9; was `JumpCost` 8 + `JumpChargeCost` 4 × c). **Short of it:** stamina → 0 and the bonus is capped at 1 (the jump still happens: 8 + speed bonus). Replaces GDD 3.2's "at 0 stamina can't jump-charge". A cancelled hold (c = 0) costs nothing.
- **Part C (lane C; small, next in C's queue so the human can test):** `Stamina.RechargePerSecond` 34.5 → **60** (SPIKED: +1 a 60 fps frame, 0 → 100 in 1.67 s; was 30 + the human's +15 %, T-222; rooted as now). **Dive lockout:** a new dive no sooner than `Dive.Lockout` **2** s from the last dive's start (SPIKED: 1 s of motion + 1 s; ours already 1.15 s busy); a press inside it does nothing; the server refuses one with a reason. Rows: recharge 0 → 100 in 1.667 s at 30 / 60 / 144; a dive press at 1.99 / 2.01 s.
- **Part A (Studio, batched):** the jump bar fills in 0.33 s and drains in DrainTime; holding to empty cancels (no jump, pose out within one frame); a walking full jump ≈ 14.07, a sprinting one ≈ 14.63 (F9 / NetDebug); the slowdown visible; the 1 s and 2 s lockouts; V recharge 1.67 s. `IncomingReplicationLag` 0.1 row + 2 players (another player's jump height and lockout).
- **Drain time settled (human 11:5x PM, the meter table):** `JumpChargeMeter` MaxCharge 10 → D = 0.25 s (half gone 0.146 s after the drain starts). The fill stays his measured 0.33 s (the dump's fill line did not decompile).
- **Status:** OPEN.

### T-252 — World scale: copy the map dump's court, net and ball exactly, players scaled to match (human, 10:5x–11:00 PM PST Dec 7)   [lane B leads (Config + every fit + hash), after the urgent hitbox / timing batch; A: the character + Studio; C: client studs]
- **The human:** pasted a map dump "another ai suggested" (court / net / ball parts of a Roblox volleyball place; source unknown: "idk where the ai got it but i wana use this scale"), then "adjsut it to match the new court", then picked **"copy it exactly"** = the dump's numbers as they are, **with the players scaled 1.22× to match** (jump heights, speeds and hitboxes scale too). **Mechanics / numbers only:** none of the dump's scripts, names or parts are copied (CLAUDE.md hard rule).
- **The dump's numbers (studs) → ours:**

  | | dump | ours now | ratio |
  |---|---|---|---|
  | court width (TEAM1COURT / InHitbox X) | **74.58** | 61 | 1.2226 |
  | court length (InHitbox Z; each half 65.79 from the net to its baseline) | **132.022** (half 66.011) | 122 | 1.082 |
  | ball (InvisBall) | **2.3** | 1.875 | 1.2267 |
  | net top (NetTop part, centre 12.425, 0.423 thick) | **12.636** (top), band 0.423 | 10.4, band 0.3 | 1.215 |
  | net width (Net part) | 77.864 (court + 1.64 a side) | 61 + 1 a side | — |

  So the world is ≈ **k = 1.2226** bigger (width, ball, net agree within 1 %) **except the court's length**, which is only 1.082× longer: the dump's court is 1.77 : 1, ours is 2 : 1. That proportion is the real gameplay change.
- **More geometry from the same dump (11:04 PM, the human re-sent the parts list), copy where our rules have a matching number:**
  - **Out-of-play area** (each team's ZONE part, 157.497 × 55.137 × 109.056 from the net): **41.46 beyond each sideline, 43.05 behind each baseline, up to 55.1 high**. Our single `Court.OutMargin` 30.5 → [41.46 to the sides and 43.05 behind: split it into `OutMarginSide` / `OutMarginBack` if the rules read it both ways; say which].
  - **Outside the antennas** (CourtA.Antenna zone parts, 41.77 × 41.49 in the net plane): from **37.09 to 78.87 from the court's centre line sideways** (≈ the sideline outward), **y 14.02 to 55.51**: a ball crossing the net plane there is out. Check ours does the same (crossing outside the antenna = out) at the new numbers; the antenna rod itself stays `AntennaThickness` / `AntennaHeight` × k.
  - **The net as a wall**: the Net part spans **y 0.31 → 12.52** (a ball under the net touches it: our A-039 rule already), the tape (NetTop) is 0.423 tall × 0.6 deep; the net is **1.642 wider than the court each side** (our NetOverhang 1 → 1.642).
  - **The players' net-plane wall** (PlayerCollide, 91.99 wide × 55.14 tall, 0.001 thin): **8.70 past each sideline, 0.31 → 55.45 high**. Our NetWall (T-128) at those extents (its 0.2 thickness × k).
  - Not used (no mechanic of ours): the team pads, the PlayerDetect meshes, the WALLS / autos zone.
- **Rules for the conversion (labelled assumptions in [ ]; the human tunes after testing):**
  1. **Exact from the dump:** `Court.Width` 74.58, `Court.Length` 132.022, `Ball.Diameter` 2.3, `Court.NetHeight` 12.636 with `NetBandHeight` 0.423, the net's overhang 1.64 a side.
  2. **Everything else in studs × k (1.2226):** `CharacterHeight` 5.089 → 6.222 (the T-062 normalization targets this height: A), every hitbox size / offset (receive, set, spike, block, dive, serve; **the human's new T-244 receive box too**: BoxForward 0.55 → 0.672, Thickness 3.9 → 4.768, BoxUp 0.95 → 1.161), reaches, jump heights (Min 7 / Max 13 / RunMin 9 / RunMax 14.8 → × k), `OutMargin`, camera distances, VFX sizes (T-250 / T-251 numbers × k), marker / ring sizes. [Walk 16 → 19.56: × k keeps the stride look; not measured.]
  3. **Every human TIME stays exact** (the hang 1.000 / 1.100 s, set 2.070 / 2.610 / 1.167 s, receive 2.360 / 2.450 s, charges 0.57 / 0.33 s, buffers 0.85 s): a length × k at the same time means **gravity × k** (ball 80 → 97.81, jump 196.2 → 239.88) and **speeds × k**; drag (1/s) and TimeScale unchanged. Re-solve each fit at the new numbers rather than multiplying blindly where a fit is anchored to a court line.
  4. **Human distances measured against court lines re-anchor to the new court:** receive LongDistance "2 behind their 10-ft line" = 4/3 × 66.011 + 2k = **90.46**, ShortDistance 0.3 × halfLength = **19.80**; the set rows (T-242) become: (B) 45° jump set → their back middle (Match.Spots on the new court) in 2.070 s; (C) 80° standing → **28.14** forward (his grid fraction 26 / 61 of a half × 66.011) in 2.610 s; (D) level standing across the court → **74.58** in 1.167 s; checks: half-power 80° ≈ **15.5**, jump level ≈ 63–68 × 74.58 / 61.
  5. **Sprint = the human's measurement:** baseline to baseline in 5 s = 132.022 / 5 = **26.40** studs/s (not 24.4 × k).
  6. Bots: every bot constant in studs × k (reach, spacing, `Bot.*` distances), `Match.Spots` from the new court; anything in seconds unchanged.
- **12:2x AM PST Dec 8 amendment (the full SPIKED client dump: these values are already in SPIKED's own studs, the same world as the dump's court, so they are NOT × k; was rule 2 / 3 "× k"):**
  - **Jump heights stay 7 / 13** (+ T-253's v_press / 15 bonus and full zone): they are SPIKED `JumpHeight` prints (F9), absolute. Check: at the sprint 26.40 (rule 5) the running bonus is 26.40 / 15 = **1.76** → a running full jump **14.76** (his 14.8 reading) and a running tap 8.76 (his 9): the units agree. The jump's own gravity / float cuts stay as fitted (hang 1.000 / 1.100 s unchanged).
  - **Walk 16 stays 16** (SPIKED `WalkSpeed = 16` in code; was the [× k] assumption).
  - **The ball matches SPIKED's exactly (human 12:4x AM Dec 8: "Don't say you will try zero or try to match it, match it 100 percent"):** effective gravity **58.8 studs/s²** for every ball (SPIKED attribute `GRAVITY` (0, −58.8, 0); its predictor's 29.4 × ballSpeed² with ballSpeed = √2), so `Ball.Gravity` × `TimeScale`² = 58.8 exactly; **`Ball.Drag` = 0** and every `BallFeel.*.Drag` override removed (SPIKED's ball has none); **every `BallFeel.*.Spin` = 0** (SPIKED pulls every ball the same, whoever touched it); `Ball.Diameter` 2.3. These are fixed, not fit parameters. **Every human time and distance row is met only through the launch** (speed and angle per touch / look / charge) by the fit tools. A row the launch can't meet under exactly these physics is reported in STATUS with its best value; drag or spin are never added back to close it.
  - **Net height above the floor ≈ 12.26**, not 12.636: the NetTop's top is y 12.636 but SPIKED's floor top is y ≈ 0.38 (the court / InHitbox parts: centre −0.41, 1.58 tall; the net itself starts at 0.31; the ball's shadow sits at 0.33). Use `Court.NetHeight` **12.26** (± 0.05; band 0.423).
  - **The character × k (6.222) stays** (the human's pick), and hitboxes sized to the body stay × k. Everything anchored to the floor in SPIKED code (the "root ≥ 5 above the floor → no jump" rule of T-255) stays absolute.
- **Do:**
  - **B (lead, one hash move):** a single source `Config.World.Scale` (k) is NOT wanted (values stay plain numbers, CLAUDE.md "numbers in Config"); write the converted Config in one pass with every comment `T-252 (dump scale k 1.2226), was …`; re-run every fit tool (set_fit with T-242's (B) / (C) / (D) rows **merged into this pass** = the T-242 refit, receive_fit, jump fit, tempo / quick solves) on the new world; every row that hard-codes a stud value reads Config; re-record the hash; phase standard report only; one re-pin pass. List in STATUS every Config number it changed (old → new) and every one it left alone and why.
  - **A (Studio):** the character at 6.222 (T-062's normalization; the rig's Motor6D offsets scale with it), PoseMath / BodyAnimator / ReceiveContact / ArmReach thresholds in studs × k, the foot / floor / net rows; the map (court lines, net mesh 5.1 × k deep, antennas, out zone) built from Config; a Studio strip: the new court from the human's camera and the overhead, side by side with today's.
  - **C:** client-side studs (camera distances / offsets, HUD world anchors, the receive ring, the C-wheel marker, the hitbox visualizer, T-250 / T-251 effect sizes × k).
  - **GDD 1 / 3.x** numbers: the Architect, when it lands.
- **Done when:** every human time row exact at the new scale; the court 74.58 × 132.022 with the net top 12.636 and ball 2.3; the character 6.222; check_all PASS; the hash moved once; the human's strip.
- **Order:** after the urgent hitbox / timing batch (the human tests that first; this pass then scales his new box ×k). B does T-252 **instead of** a separate T-242 refit (one fit pass). **Status:** OPEN.

### T-251 — Each action gets its own effect: no burst on a set, a flat thump on a receive, the burst only for the attack (human, 10:3x PM PST Dec 7, master prompt)   [lane C, right after T-250 (same files); A: upload + Studio]
- **The human, verbatim:** "master prompt: afterwards adjust the visual effect for the action a receive and a set and a spike all have the same effect and it over reacts for sets for example why the burst for just setting the ball? think about the impact of each action and how it looks from other players perspective". "Afterwards" = after the hitbox / timing batch (B) — this is view code, it doesn't wait on B.
- **Why it happens (measured):** `SpikeFxModel.touchView` keeps the ImpactBurst (the star) whenever `FeedbackMath`'s `burst` is true, which it is for every kind; the tier rows only scale / recolour it (Set perfect 1.8 / 4, Receive 1.6 / 4) and add a ring. So a set plays a small star burst.
- **The design (Architect, `docs/art/vfx/pass3/PER_ACTION.md`, with its sources):** effect size follows how much the touch changes the ball and how much it matters: **only the spike, the jump serve and the stuff block burst.** Per action, own view / others (others never get a white core):
  - **Set:** no burst, no ring. Perfect: 2 fingertip glints (0.3 studs, 0.12 s) + a thin set-colour ribbon on the outgoing ball (the Trail, set palette, width 0.35, 0.25 s); good: the ribbon only (0.2 s); late: nothing. Others: perfect's ribbon at 0.6 width (replaces the public perfect sparkle), good / late nothing.
  - **Receive:** a flat ring in the platform's plane (oriented by the outgoing direction), 1.2 → 2.0 studs by incoming speed, 0.16 s + 2 sideways puffs off the forearms (new `puff_2x2.png`, 0.8 studs, alpha 0.6); no star, no sparks; late: the ring only, alpha 0.5. Others: the ring × 0.6, 0.14 s.
  - **Dig (top incoming tier):** the ring 2.0–2.5 + 3 short streaks back along the incoming direction. Others: the ring × 0.6.
  - **Dive:** the ring + floor dust at the landing (3–5 puffs, 1–1.5 studs, 0.35 s, neutral beige, low). Others: the ring + 3 puffs.
  - **Spike:** T-250's needles + white core (own); perfect + the thin ring + floor ring; good: needles + sparks; late: needles × 0.6 only. Others: needles × 0.55, ≤ 5 particles, 0.18 s.
  - **Jump serve:** spike class × 0.8, no floor ring. **Float serve:** one sharp pop (the needle sheet's first drawing, 0.9 studs, 0.1 s), no trail. Others × 0.6.
  - **Stuff block:** the band in the net plane + 4–6 streaks back toward the attacker; white own. Others: the same × 0.6 (decisive for both teams). **Soft block touch:** a small band 1.5 × 0.6, 0.12 s, others × 0.7.
  - **Feint / tip:** like a set: nothing.
- **Do (C):**
  1. **Per-row layer flags instead of "burst for everyone":** extend `Config.Feedback.Impact.Rows` with explicit layers per row (`Burst` / `Ring` (Perp | Flat | Band) / `Sparks` / `Glints` / `Ribbon` / `Puffs` / `Streaks` / `Dust`) and make `touchView` keep **only** what the row names (the star only where `Burst = true`: spike, jump serve, stuff). FeedbackMath's `burst` channel stays as the "may draw" gate.
  2. **New layers** on the pooled rigs (≤ 15 alive a touch, ≤ 1 trail): Glint (CoreFlash, tiny, set palette), Ribbon (the existing ball Trail with a per-kind palette / width / life, outgoing ball only), Puff (new `Textures.Puff`, `""` until A uploads → fallback: CoreFlash at alpha 0.4), Streaks (SparkStreak pointing along −v_in), Dust (Puff at the floor under the landing).
  3. **Others' view** per the table: `stage == "remote"` picks the row's `Remote` sub-values (scale, which layers); no white ever.
  4. **Rows:** a set never emits ImpactBurst or a ring at any tier (own / remote); a receive never emits the star or sparks; only Spike / jump Serve / Block stuff ever emit ImpactBurst; particles per touch within the table's counts; the remote variants. Mutants: "burst for every kind" (today's rule) fails; a set ring fails.
  - **Hash unchanged** (client only). GDD 3.x effect lines are the Architect's.
- **A:** upload `docs/art/vfx/pass3/puff_2x2.png` (Image) with T-250's two sheets; the Studio strip covers a set (own + a teammate's view), a receive (soft / hard), a dive, a spike, a stuff — beside today's, **for the human's eye**.
- **Status:** **slices 2 + 3 (part) code ACCEPTED 5:1x PM PST Dec 8** (scheduled run; C 072f315 glints / puffs / dust / lingering sparks + T-256 C item 2; C 73463c8 the pass-5 v1 sheets per touch + T-256 C item 3; CI run 48199432874 on 73463c8 success, which contains both; one finding, **R-237** minor, folded into T-258 C slice 1). Still not drawn (named in STATUS-C, each waits on T-258 / a ruling): ink flecks, set ribbon (removed by T-258 item 3), dig streaks (v_in plumbing), dust on a touchless dive landing, the thump ring's heavy side (T-258 item 4). Owed: A's Studio strip for the human's eye. Earlier: slice 1 **code ACCEPTED 3:1x PM PST Dec 8** (C bd71fd5 + T-256 part C item 1: per-row layer flags + Remote sub-rows, sizes in absolute studs; CI success on bd71fd5; reviewed clean, no R). Left: **slice 2** (glints, ribbon, puffs, streaks, dust) on the **pass-5 sheets** (A e37bbd9's 9 ids → `Config.Anim.Fx.Textures` per `pass5/README.md`), then A's Studio strip for the human's eye. (Was: OPEN. C right after T-250.)

### T-250 — Hit effects: sharper, punchier, smaller (VFX pass 3) (human, 10:1x PM PST Dec 7, master prompt)   [lane C: code, after T-248; lane A: upload + Studio]
- **The human, verbatim:** "master prompt: the hit effects seem to static flat and a little too big i need it more of a sharper punchy effect thats not so basic".
- **Goal:** every touch's impact effect (the spike family and, through the tier rows, receive / set / block / serve) reads as a sharp, directional snap that's gone fast, at about two-thirds of today's size. Why: the human's play-test look; feel, not sim (hash unchanged).
- **The art and the numbers are ready (Architect, `docs/art/vfx/pass3/`):**
  - `README.md`: what was wrong, measured (burst 6.4 → 7.9 studs, growing all its life, × distance comp up to 2; a random-rotation billboard; square sparks in a sideways cone), and what changes.
  - `recipe.json`: pass 2's recipe with the spike layers re-timed; every changed field is listed per layer in `changed` (old → new). Sizes: burst peak 5.5 (from 95 % at t 0, peak by 12 %, shrink to 3.9); ring 5.4; floor ring 6.0; core 2.8 → 2.4; distance comp max 1.4. Timing: burst 0.22 s, emitted on the contact frame; rings +1 frame; core 0.04 s. Direction: the burst's Rotation = the screen angle of v_out for this viewer × `axis_sign` (+1) ± 12°; sparks a forward cone 8–35° around v_out, `Squash` 3 needles (0.35 → 0.08), speeds 32–72, lifetimes 0.1–0.22, drag 0.07.
  - Sheets `impact_needle_4x4.png` + `shock_thin_4x4.png` (PASS `check_sheet.py`; previews + `*_check.txt`), `size_compare.png` (before / after at the same scale).
  - The research behind it: the research agent's report (Architect, 10:2x PM: start at full strength, peak early, shrink while eroding; tapered uneven needles; Squash + VelocityParallel streaks; aim along the hit; shorter life) on top of `GAMEFEEL_IMPACT_VFX.md` §1 / §3 and `VFX_ART.md`.
- **Do (C, one task, slices OK):**
  1. **Config = pass 3:** `Config.Anim.Fx.Layers.Spike` takes every pass-3 value; `FX.DistanceComp.Max` 2 → 1.4; `Spike.Life` 0.3 → 0.22. **`tests/FxMath.spec` row 1 reads `docs/art/vfx/pass3/recipe.json`** (pass 2's file stays as history); extend its maps (RECIPE_NAMES / TEXTURE_FILES) and `FxMath.Layer` with the new optional fields `rotation_frame` / `axis_sign` / `squash` / `lifetime_range`, each checked by the row.
  2. **Textures:** new `Textures.ImpactNeedle` / `ShockThin` keys, `""` until A uploads; while `""`, those layers draw the pass-2 sheets (`ImpactBurst` / `ShockRing`) with the pass-3 curves (no blank effect, ever).
  3. **Aim the burst:** a pure `FxMath.screenAngle(camera CFrame, contact, v_out)` → degrees for a FacingCamera particle's `Rotation` (Rotation is screen-space). The burst sets `Rotation = angle × axis_sign + jitter` **before** `:Emit` on its pooled rig (per viewer; remote viewers too, it's public after contact, R5). Rows: a ball going screen-right → ≈ 0 (or whatever zero A measures), screen-up → ±90, the jitter bounds.
  4. **Sparks:** `Squash` from the layer; Lifetime / Speed as NumberRanges; the cone around v_out. **`SpikeFxModel.shapes`' Star (`StarDeg` 70, sparks fanned off v_out) becomes the forward cone** for the spike family (the Flat receive / Band block shapes keep their own geometry, at the new sizes); say in STATUS what each touch kind ends up with.
  5. **Tiers ride along:** the tier rows' `Size` stays relative (mul = tier.size / 4), so receive / set / block / serve shrink with the spike family. Don't change the rows; report each touch's peak burst size at near range.
  6. **Optional (only if A confirms it in Studio):** the own touch's burst holds its first drawing for the body hit-stop frames (`TimeScale` 0 → 1 on the pooled rig). If TimeScale doesn't freeze live particles, drop it and say so.
- **Keep:** the pooled rigs (no instances per touch), ≤ 15 alive a spike, the LowQuality set, FlashGate / FlashLimit on every white core, the aligned-camera variant, R5 (nothing before contact that leaks power), never covering the ball (ZOffset < 0; the burst starts at the ball and the ball draws over it).
- **Done when:** FxMath.spec row 1 passes against pass 3; rows for screenAngle, the texture fallback and the spark cone; `check_all` PASS; hash **unchanged** (client only). A mutant per new rule (random rotation instead of v_out; the old growing size curve; square sparks).
- **A (Studio, report only):**
  - upload `impact_needle_4x4.png` + `shock_thin_4x4.png` as **Image** from `docs/art` (MCP upload dir approved), and paste the ids into `Textures`;
  - verify the Squash sign and the Rotation zero / sign (frame 1's long needle along the ball's screen direction), and TimeScale 0;
  - capture a 60-fps strip of a perfect spike, a receive and a set (own view and a remote view, at 10 / 30 studs) beside the pass-2 captures, **for the human's eye**.
- **The human tunes by eye** after the strip: `Fx.Spike.BurstScale` (live, 0.8–1.3) is the size knob; `axis_sign` −1 makes the needles trail behind the ball instead.
- **Status:** OPEN. C after T-248 (the human can move it up); A's upload + strip after C's slice 1.

### T-247 — Bump stance (receive) doesn't slow you: walk or sprint as usual while holding it (human, 10:05 PM PST Dec 7)   [part B: lane B, with T-244 / T-246; part C: lane C]
- **The human, verbatim:** "also doing receive doesnt affect speed you can walk you can sprint". Was: `Movement.BumpStanceSpeedMultiplier` **0.6** (GDD 3.2 first draft) and the stance **overrides sprint** (CharacterController: `sprinting = … and not stance`; speed = Walk × 0.6 in stance).
- **Part B (Config + bots, in the T-244 / T-246 hash move):** `BumpStanceSpeedMultiplier` 0.6 → **1** (comment `T-247 human 10:05 PM Dec 7, was 0.6`; keep the key so a re-tune stays possible); BotBrain's stance speed (≈ line 421: Walk × the multiplier) becomes the same walk / sprint rule bots use outside the stance (≈ 416 / 447: sprint when stamina > 1 and the need calls for it). Rows that pin 0.6 or "stance = walk only" → read Config / the new rule. Report how many bot receive plans change (reach, timing).
- **Part C (client, CharacterController, after T-245):** in bump stance, `sprinting` no longer requires `not stance`: Sprint held (or auto-sprint, T-248) + moving + stamina > 0 sprints at `SprintSpeed` with the stance held; stance walking = `WalkSpeed` × the multiplier (now 1). The ActionState payload already sends `sprinting` and `bumpStance` separately: the server drains sprint stamina for both together (check PlayerStateService accepts both true at once; a row). Recharge still roots (0).
- **For A (report only, next Studio session):** the receive stance's lower body at sprint speed (the run cycle under a held platform): no foot skate / limbs through the body; a capture.
- GDD 3.2 updated by the Architect.
- **Status:** part B **IN CODE + CI GREEN 4:18 AM PST Dec 8** (B d6c2b35, the ship-first commit; every value exact; hash 1cb2ec23 → **bfbf7249**; the deferred report claimed 5b35b81); part C OPEN, lane C.

### T-248 — Auto sprint: a toggle button above the Hitboxes button (human, 10:05 PM PST Dec 7)   [lane C, after T-247 part C]
- **The human, verbatim:** "also have auto sprint enable be a toggle above the hitboxes button".
- **Do (C):** a new ClientSettings value `AutoSprint` (default **off**; saved by SettingsSync like `HitboxVisuals`) and a small "Auto sprint: On / Off" button **directly above** the T-221 Hitboxes button (`HitboxButtonController` / `HUDMath.hitboxButtonRect`: same width, style, margin, the same lift rules above a HUD bar / thumbstick, hidden while a replay is open, a GuiButton click never fires an action), plus the same row in the M menu (Controls) so the two agree. **On:** moving = sprinting whenever sprint is allowed (stamina > 0, not sprint-locked, not recharging; T-247: the stance no longer blocks it); holding Sprint does nothing extra; **R-040's sprint lock still applies** (at 0 stamina it stops until stamina returns; with auto sprint on it resumes by itself once stamina > 0 rather than waiting for a re-press: say if that needs a threshold so it doesn't flicker at 0). **Off:** today's behaviour (hold Sprint).
- **Rows:** pure (HUDMath / InputLogic): the button rect sits above the Hitboxes rect with the gap and never overlaps it on narrow / touch layouts; the sprint decision table (auto on / off × Sprint held × moving × stamina × locked × recharging × stance); settings round-trip.
- **Studio (A or C, report only):** both buttons visible bottom-left, one click each flips them, auto sprint on → walking keys run at 24.4.
- **Hash unchanged** (client only; bots don't read it). GDD 3.2 updated by the Architect.
- **Status:** OPEN, lane C, after T-247 part C.

### T-249 — The receive, set and spike hitboxes stay live 0.85 s after the press / release (human, 10:05 PM PST Dec 7; was 0.5 each)   [lane B, with T-244 / T-246 / T-247 part B]
- **The human, verbatim:** "also the duration of hitbox for receive set and spike should be 0.85 seconds what was it before". Was: `Receive.BufferTime` **0.5** (T-033), `Set.BufferTime` **0.5** (T-179), `Spike.BufferTime` **0.5** (T-179). The serve toss's `Serve.BufferTime` 0.1 is not named: unchanged.
- **Do (B, in the same hash move):** all three → **0.85** (comments `T-249 human 10:05 PM Dec 7, was 0.5`). Readers: TouchMath / ActionController's armed window, the bots' buffered-touch timing, the receive ring's "armed" display (A/C: the ring reads the same key?). Rows that hard-code 0.5 → read Config; a row each: a press 0.84 s before the ball enters still touches, 0.86 s doesn't (receive, set, spike; 30 / 60 / 144).
- **Interactions to check and report:** T-243 (a buffered set / bump keeps the release aim) now covers up to 0.85 s of looking away; T-236 / T-238 (bot sets) unaffected; a 0.85-s spike buffer vs the spike's whiff rule ("release outside the hitbox = whiff"): the buffer is what lets an early release still hit; confirm a release that never meets the ball within 0.85 s is still a whiff.
- **Measure:** the hash moves (one re-record with T-244 / T-246 / T-247 B); phase standard report only. GDD 3.4 / 3.5 / 3.6 updated by the Architect.
- **Status:** **IN CODE + CI GREEN 4:18 AM PST Dec 8** (B d6c2b35, the ship-first commit; every value exact; hash 1cb2ec23 → **bfbf7249**; the deferred report claimed 5b35b81).

### T-246 — Jump charge 0 → full in 0.33 s, the human's measurement (was 0.5, never measured) (human, 10:02 PM PST Dec 7: "it takes 0.33 seconds to charge jump to max")   [lane B, with T-244: one hash move]
- **The human, verbatim:** "it takes 0.33 seconds to charge jump to max what was it before". It was `Jump.ChargeTime` **0.5** (GDD 3.3's first-draft TUNE, unchanged since T-002, Nov 22). Human measurements are exact targets (STATE): **0.33**.
- **Do (B, in the T-244 commit or right after it):** `Config.Jump.ChargeTime` 0.5 → **0.33** (comment `T-246 human 10:02 PM Dec 7 (measured), was 0.5`). Nothing else in Jump moves: the heights (Min / Max / RunMin / RunMax) and T-241's exact 1.000 / 1.100 s full-jump hangs are at full charge and stay exact (row: re-assert them); a tap is still the minimum jump.
- **Readers to check (every one reads `Tune.get("Jump.ChargeTime")`, so the value flows):** BotDriver (564, 941, 1507), BotBrain (672, 3195, 3430, 3673, 3835, 3908, 4502: the charge lead before take-off, full-charge plans, the jump-at windows). Any row that hard-codes 0.5 for the jump charge (or a time derived from it: a 0.5-s lead, charge-at-time tables) → read Config. Bots can now reach a full jump 0.17 s sooner: report how many plans change (full-charge share, timing misses).
- **Client:** the jump charge bar / any UI fill reading the same key follows by itself: A checks in its next Studio session that the bar fills in 0.33 s (report only).
- **Measure:** the hash moves (with T-244's: one re-record); phase standard report only; re-pin twins in one pass with T-244 / T-242.
- **Status:** **IN CODE + CI GREEN 4:18 AM PST Dec 8** (B d6c2b35, the ship-first commit; every value exact; hash 1cb2ec23 → **bfbf7249**; the deferred report claimed 5b35b81).

### T-245 — The C call wheel follows the mouse with no button held: press C, move the mouse, release C (human, 10:00 PM PST Dec 7)   [lane C, after T-243]
- **The human, verbatim:** "also when i do c to drag for some reason im required to hold right clicko n the little circle in the middle to select, it shouldnt do that i should just be able to do c and move my mouse".
- **Likely cause (Architect read, verify):** `SetCallController` moves its virtual cursor only from `InputChanged` MouseMovement **`input.Delta`**. With shift lock OFF and no button held, `CameraController` leaves `MouseBehavior` Default (it locks only while RMB is held, line ≈ 215, or with shift lock ON), and with a free mouse Roblox gives no usable delta, so the wheel never moves until RMB locks the mouse (and HoldTurn keeps the camera still, so it looks like "hold right click on the circle").
- **Do (C):** while the wheel is open, the mouse moves the selection **in every mode with no button held**: shift lock on or off, RMB up or down. Pick one and say why in STATUS: (a) while open, `CameraController` locks the mouse at its position (`LockCurrentPosition`, cursor hidden, the wheel's dot is the cursor) so deltas flow, released on close back to the mode's own behaviour; or (b) with a free mouse, the virtual cursor = `GetMouseLocation()` − the wheel centre (clamped by `WheelMaxDrag`), deltas only when locked. Keep: the camera doesn't turn while open (HoldTurn), the dead zone, "past the rim still counts", a forced close sends nothing, chat-safe, the T-107 test lock (real mouse never moves it; the bridge's "move" still does). RMB pressed while the wheel is open must not be required, and must not cancel the call.
- **Rows (pure where possible):** a free-mouse open → a 60 px move up-left → release = Quick, with no RMB, in both shift-lock modes (through whatever seam the fix adds); the mouse mode is restored on close and on a forced close (menu / lock / freeze); the locked-mode delta path unchanged. Mutant: the old delta-only path with a free mouse fails the row.
- **Studio (A or C, report only):** shift lock off, no button: C + move + release calls each third; shift lock on: same; the camera never turns while the wheel is open; the cursor is back where it was after release (option a) or never moved (option b).
- **Hash unchanged** (client input only). GDD 3.5's call line is the Architect's.
- **8:22 AM PST Dec 8 — the human again, with a new clue:** "when I would hold c to call a set in game … it wasn't tracking my mouse and I had to drag a little white ball holding right click to do it, **in studio it worked when published it didn't**". So the free-mouse path differs between Studio Play and the **published Roblox client** (mouse deltas / `MouseBehavior` / shift lock behave differently there). **Verify the fix in a published-style client** (the Roblox player on the published place, or Team Test), not only Studio Play Solo; say which you used. If the cursor is free, option (b) (the wheel follows `GetMouseLocation()` − centre) works the same in both.
- **IN CODE 9:16 AM PST Dec 8** (C bd98cbf, CI running): option (a) — while the wheel is open the aim camera locks the cursor where it is (`LockCurrentPosition`, icon hidden; shift lock keeps `LockCenter`) via pure `CameraMath.mouseRule`, restored the frame after any close; `SetCallRules.wheelInput` takes the wheel's share of one **real** `InputChanged` event (no button gate; never under the T-107 lock). Rows: C + 60 px + release = each third in 4 mouse modes × 30 / 60 / 144 through the real event under the published client's "no delta from a free cursor" rule (the pre-T-245 code fails it); 6 / 6 mutants. **Owed: the real-client check** (the human or A: published place / Team Test, shift lock on and off, no button held).
- **Code ACCEPTED 9:45 AM PST Dec 8** (CI success on bd98cbf, run 48114271454). Status stays IN CODE until the real-client check (published game / Team Test, shift lock on and off, no button held), named in STATUS by A or the human.
- **Status:** IN CODE; done when the real-client check passes.

### T-244 — The human's new receive hitbox: `Receive.BoxForward` 0.55, `Receive.BoxSize.Thickness` 3.9, `Receive.BoxUp` 0.95 (human, 9:58 PM PST Dec 7: "try this as the new receive hitbox")   [lane B, first: before the T-242 refit]
- **The human's numbers (exact, verbatim):** `Receive.BoxForward = 0.55 -- was 0`, `Receive.BoxSize.Thickness = 3.9 -- was 1.6`, `Receive.BoxUp = 0.95 -- was 0`. Width 9.2, Length 6, the 30° tilt (front edge low), `BoxSide` 0 and `Shape` 0 (Box) stay. (Confirmed in Config at 9:58 PM: 0 / 1.6 / 0.)
- **Do (B, one commit):**
  1. Set the three values in `Config.Receive` with the comment `T-244 human 9:58 PM Dec 7 (was …)`; TuneList already lists all three (no new key).
  2. **Rows that pin the old box** (HitShape / Hitboxes / HitboxEdit / TouchMath / ReceiveFit / BotIntercept / Reflex / ImmediateFire / OwnTouchDisarm / TuneApply, wherever a row reads or hard-codes 0 / 1.6 / 0): update to read Config, not new literals; any row whose meaning changes (a ball that used to miss the thin slab now touches), say which and why in STATUS.
  3. **The human's receive timings stay exact:** if `ReceiveFit`'s scene contact moves with the box centre (BoxUp / BoxForward), re-solve `Receive.ArcHeight` / `ArcHeightSteep` so (L) level full 2.360 s and (D) straight-down full 2.450 s stay exact (± 0.005 s), and the landing rows (LongDistance 83.333, ShortDistance 18.3) stay exact. If the contact doesn't move (the fit uses a fixed contact y), say so and leave them.
  4. Bots receive through the same box: **the hash moves**; phase standard **report only** (side-out / kill / dig, invariants 0); re-pin twins together with T-242's in one pass if both land close together.
  5. GDD 3.4's box line is the Architect's (updated when this lands).
- **For A (next Studio session, report only):** the receive flip's forearm gap was measured with the old box; with the centre 0.95 up / 0.55 forward the touch frame moves earlier and higher: re-read the gap at k on the same 7 balls (the a243-flip set-up) and say if any ball now meets the platform off the forearms.
- **Status:** **IN CODE + CI GREEN 4:18 AM PST Dec 8** (B d6c2b35, the ship-first commit; every value exact; hash 1cb2ec23 → **bfbf7249**; the deferred report claimed 5b35b81); receive arcs re-fit for the moved contact (`ArcHeight` 38.55815, `ArcHeightSteep` 41.666579: 2.360 / 2.450 s exact); PressWindow rows 0.84 touches / 0.86 whiffs.

### T-243 — A buffered set or receive (bump) keeps the camera aim from the moment the key was released; the spike doesn't (human, 7:58 + 8:00 PM PST Dec 7, master prompt)   [lane C, first]
- **Status:** OPEN, **lane C**, first (before the A-236 redo and T-240 part 2). Client (`ActionController`, outside BodyAnimator) + a pure helper; hash unchanged (bots never buffer a set).
- **Human, verbatim:** "when setting after i release the ball and look away, as the ball enters my hitbox after looking away it follows the camera angle after ive looked away, not the camera angle i had when i released the set key, it should follow the path of my camera angle at the moment the set key was released, not just keep changing until the ball reaches my hitbox"
- **Why:** after an early release he looks elsewhere (the hitter, the block); today the set goes where he looks when the ball arrives, so he loses control of the set.
- **Observed:** a set released before the ball is in the box stays armed for `Set.BufferTime` (0.5 s, T-179); when the ball enters the box, `fireSet` (ActionController ≈ line 591) sends `aim = CameraController:GetAim()` read **at fire time**; the predicted build (≈ line 620) also uses `root.CFrame.LookVector` at fire time as the facing fallback. The server builds from `payload.aim`.
- **Do:** capture `CameraController:GetAim()` (and the facing used as the fallback, and the back-set (R) flag) **at the key release** into the armed set; `fireSet` sends that captured aim; the prediction uses the same values (client = server). Standing, jump and diving sets alike. A release with the ball already in the box is unchanged (release = fire, same frame). The root position / CFrame sent for validation stays the live one. Clear the captured aim on fire, buffer expiry, respawn / character reset, dive cancel and practice change (class D exit paths, standing rule 5). Check whether the charge is already the release charge; if not, say so in STATUS (don't change it without asking).
- **Rows (pure helper, standing rule 3):** release at aim A, the camera turns to B, the ball enters 0.1 / 0.3 / 0.49 s later → the launch follows A (to 1e-6), at 30 / 60 / 144 and −3..+3 frames around the release and around the buffer's end; a release with the ball in the box → today's aim; every exit path clears it. **Mutant:** the aim read at fire time fails. Client prediction = server build. `IncomingReplicationLag 0.1` once (rule 5).
- **Pass:** rows + mutant; check_all PASS; hash measured unchanged; one Studio check in A's next batched session (release looking left, swing right before the ball arrives, the set goes left).
- **The receive too (human, 8:00 PM PST Dec 7, verbatim: "it should apply to bump and set not spike"):** a buffered **receive (bump)** keeps the aim from the LMB release the same way (`fireReceive` ≈ line 552 reads `CameraController:GetAim()` at fire time today), with the same captures, exit paths, rows and mutant (the receive's buffer is `Receive.BufferTime` 0.5 s). The **spike keeps reading the aim at contact** (unchanged; a row pins that, so the shared helper can't pull the spike in by mistake). Studio check: the same left / right test for a bump.

### T-242 — Every other human ball timing exact too: the 45° set 2.07 s, the straight-up set 2.61 s, the level receive 2.36 s, the straight-down receive 2.45 s (Architect audit 9:51 AM PST Dec 7, after the human: "Now I'm worried you did this to other things aswell")   [lane B, with T-241, before T-234's re-pins]
- **REFIT ACCEPTED 1:06 AM PST Dec 8** (B ecc4349, CI green via 49d34c4): ONE launch for every contact, four knots: level from **(D)** (`Set.Lift` 28.060863, `MaxSpeedLevel` 76.827841: 61.0 across in 1.167 s, exact), **(B)** kept exact, top knot at **`Set.TopLook` 80** (= `Camera.MaxPitch`; `LiftTop` +1.116862, `MaxSpeed` 93.973245: **(C)** 26.0 forward in 2.610 s, exact). Checks: half-power 14.27 forward (want 14.3 ± 1 ✓), jump level 67.6 in 1.308 s (want 63–68 in ≈ 1.32 ✓), (A) report only. Hash unchanged (bots solve the ball path, then the look: same paths), phase diff 0. Q-193 → A-248. **T-252 re-runs this fit at the new scale.**
- **8:05 PM PST Dec 7 — REOPENED for (C) (human's picture: a full standing set "looking up" in SPIKED arcs very high and lands a few studs FORWARD, not on the spot).** Our camera can't look straight up: `Camera.MaxPitch` **80** (T-028), so in our game the "looking up" full set launches at an 80° look, but T-242 fitted (C) at **90°** (SetLift rows: "straight up stays straight up", x / z unchanged). So the set a player can actually make at max look doesn't match his 2.61 s, and it doesn't land where SPIKED's does. **Do (B, after the current pool slice, once the human gives the landing distance):** refit (C) at the max look the player can reach (80°, unless SPIKED's camera max differs: the human checks) to land his measured distance forward in **2.610 s**, keeping (A) and (B) exact; the 80–90° part of the curve only needs to stay continuous and monotonic (unreachable by players; bots never look past 80 either: check). Rows at ± 0.005 s / ± 0.05 stud.
- **8:13 PM PST Dec 7 — the human's landing (picture, SPIKED, full charge, max look up, standing on the baseline):** lands **≈ 26.0 studs forward of the baseline, centred** (row 26 / column ≈ 31 on the 1-stud grid made from his half-court picture; homography check: the 10-ft line predicted at 41.2 vs the drawn 40.67, so ± ≈ 0.5 stud). With our ball (g 80, drag 0.2, TimeScale 0.85) from contact y 5.3: **launch ≈ 81.1° above level at ≈ 93.98 studs/s lands 26.05 studs in 2.610 s**. Today's model at our 80° max look (speed 92.846) gives 2.5746 s and 28.57 studs: too short in time, too far. Note 93.98 ≈ `Set.MaxSpeedMid` 93.973505: the data fits **one full speed ≈ 94 from the 45° knot up, with ≈ +1.1° of lift at the 80° look** (B: test that shape first; keep (A) 2.07 s and (B) exact). **Target row for (C): look 80°, full charge, standing → 2.610 s, 26.0 studs forward, 0 sideways** (± 0.005 s / ± 0.5 stud until he gives a finer one). The half-power set's landing (his grid test) comes next: it pins how speed scales with charge at the steep look.
- **8:22 PM PST Dec 7 — his half-power look-up set (picture; "hard to do a half power set timed correctly", so the charge is only ≈ 0.5):** lands **≈ 14.3 studs forward, ≈ 0.2 left of centre** (homography from the same court lines: ± ≈ 0.5 stud). On the full-power fit's shape (launch 81.1°, speed lerp(MinSpeed 33.4, 93.98, charge)) 14.3 studs needs **charge ≈ 0.545** (66.4 studs/s, 1.92 s in the air): consistent with "about half", so **today's linear charge → speed and MinSpeed stand; no new parameter.** It is a check, not a target row (his charge is unknown). Today's model at an 80° look lands 15.7 studs at charge 0.5 (16.8 at 0.545), too far by the same pattern as the full set. **B: after the refit, a charge-0.545 row at the 80° look should land 14.3 ± 1 stud (report only).**
- **8:39 PM PST Dec 7 — (D) NEW: a full STANDING set at a LEVEL look (the human's video, 30 fps; he confirmed the look was level, the recording camera only looks down).** He stands on the left sideline at the 10-ft line and sets straight across: contact over the left sideline (frame 0, the trail turns), the ball lands **on the right sideline at the 10-ft line** at frame 35 → **61.0 studs (Court.Width) in 1.167 s** (35 frames; human timings are exact targets). **Today's model can't do it:** a standing level full set leaves at Lift 21.55° at 86.24 → **65.9 studs in 1.056 s** (4.9 too far, 0.11 s too fast). From standing contact, 61.0 in 1.167 s needs **≈ 28.1° at ≈ 76.8**; but (A), the level JUMP set from 17.36 above the floor contact, needs 21.55° at 86.24 (exact), and 28.1° / 76.8 from there gives 75.3 studs in 1.47 s, not 83.3 in 1.37. **So in SPIKED a jump set leaves flatter and faster than a standing set at the same look: no single launch hits both → add the parameter that can** (standing rule). **Do (B, with the (C) refit, one fit):** the launch (lift + full speed) depends on the contact: standing vs airborne (e.g. standing knots `Set.StandLift` / `Set.StandMaxSpeedLevel` beside today's jump ones, or one blend by contact height: B's pick, say which and why). **Rows, every one exact (± 0.005 s / ± 0.05 stud) at full charge:** (A) jump, level, baseline → 83.33 in 1.370 s; (B) jump, 45°, baseline → back middle in 2.070 s; **(C) standing, 80° look → 26.0 forward in 2.610 s**; **(D) standing, level, across the court → 61.0 in 1.167 s.** Check (report only): the half-power 80° row (14.3 ± 1 at charge ≈ 0.545). Bots set through the same launch (TouchMath.setLaunchFor): the hash moves; phase standard report only; re-pin twins in one pass. GDD 3.5 is updated when it lands.
- **9:35 PM PST Dec 7 — (D) REVISED: the human: "i dont think jump affects the sets" + his jumping full level set (video, 30 fps) + a sketch of the three arcs. NO jump / standing split: one launch per look; a jump only raises the contact.** His jump set, level, from the left sideline at the net (by the post) across to the right: contact ≈ frame 2.5, lands ≈ frame 42 just past the right sideline near the far post → **≈ 1.32 s, ≈ 63–67 studs** (± 0.07 s / ± 3 studs: the clip ends at the landing, oblique view). (D)'s single launch (28.1° at 76.8) from a contact ≈ 5.6 studs above the standing one (part-way up the jump) gives **1.31 s / 67.6**: consistent. The old (A) (level jump set from the baseline: 83.33 in 1.370 s, T-225, Dec 6) can't be met by the same launch (a full-apex contact would give 74.7 in 1.47 s) → **(A) is replaced by (D)** (newer information overwrites old: the human's 9:15 AM Dec 6 rule). His sketch: looking up = tall, narrow, lands a little forward; 45° = a medium arch; level = a real low arc, clearly rising, landing far (not a line drive): matches ≈ 28° at level, our 21.5° is too flat. **Do (B), one fit, ONE launch for every contact (replaces the split in the line above):** the level knot (`Set.Lift`, `Set.MaxSpeedLevel`) from **(D) standing, level, across → 61.0 studs in 1.167 s** (exact); the 45° knot keeps **(B)** (jump set, baseline → back middle, 2.070 s, exact; its contact stays the full jump's apex + BoxUp as fitted); the top knot from **(C) standing, 80° look → 26.0 forward in 2.610 s** (exact). Checks (report only): the half-power 80° row (14.3 ± 1 at charge ≈ 0.545); this jump level row (a contact part-way up the jump lands 63–68 in 1.28–1.39 s); (A)'s old row, printed with its miss. Bots set through the same launch: the hash moves; phase standard report only; re-pin twins in one pass; GDD 3.5 when it lands.
- **8:28 PM PST Dec 7 — his video of the same full look-up set from a fixed side camera (30 fps, 81 frames) corroborates the target row:** contact ≈ 2 frames before the clip, landing (green ring, ball stops) at frame 77 → **≈ 2.63 ± 0.05 s**; lands at ≈ 0.63 of the way from the baseline to the 10-ft line along the far sideline ≈ **25–26 studs forward** (rough, oblique view); the ball's shadow crosses the floor at a near-steady rate through mid-flight (light drag, as modelled) and the last frames fall straight down (steep, ≈ 81°). Nothing new to fit: (C)'s target row stands.
- **IN CODE 3:19 PM PST Dec 7** (B b6d0e63; CI green 4:19 PM via 8cee00a): **Set:** a middle knot at the LiftFade look, `Set.LiftMid` **−3.071328** (a 45° look launches ≈ 3° flatter), `Set.MaxSpeedMid` **93.973505**, `Set.MaxSpeed` (straight up) 94.936 → **92.846065** (matches the Architect's port 41.9° / 93.96 / 92.83): (B) x 42.70 in **2.0700 s**, (C) **2.6100 s**, (A) kept. **Receive:** `TouchMath.receiveArc(pitch)` = lerp(`ArcHeight` **39.057315**, new `ArcHeightSteep` **42.167484**, |pitch| / 90) × charge × power: level **2.3600 s**, straight down **2.4500 s**, places kept. Rows ± 0.005 s / ± 0.05 stud + 3 mutants; setLaunchFor round trip 2.3e-5. **Hash dc9fe43d → 1cb2ec23**; phase standard side-out −0.2 (no verdict), kill / dig same. Q-187 → **A-240** (|pitch| kept, asked the human about a look up). `SetPre242` pins 5 rows (twins in B's re-pin pass, claimed 3663e97).
- **Status:** OPEN, **lane B**. Gameplay (ball paths): `default_hash` moves; measure. The rule (STATE, 9:55 AM): the human's measurements are exact targets, ± 0.005 s / ± 0.05 stud; if the model can't hit them, add the parameter that can.
- **Audit of every timed measurement vs the build (Architect, from the fit reports):**

  | Human measurement | Built | Status |
  |---|---|---|
  | Set, level, full, jump set from our baseline: 2 behind their 10-ft line in 1.37 s | exact (T-225 A) | ✓ |
  | Set, 45°, full, jump set: their back middle in **2.07 s** | x 42.62 (−0.08) in **2.172 s** (+0.10) | ✗ time |
  | Set, straight up, full, standing: floor in **2.61 s** | **2.663 s** (+0.053) | ✗ |
  | Spike, level, full, max jump: 4 behind their baseline in 0.83 s | exact (x 65.00, 0.830 s) | ✓ |
  | Spike, straight up, full jump: 5.24 s | exact | ✓ |
  | Receive, level, full, standing: 2 behind their 10-ft line in **2.36 s** | place exact, **2.405 s** (+0.045) | ✗ time |
  | Receive, straight down, full: our back middle in **2.45 s** | place exact, **2.405 s** (−0.045) | ✗ time |
  | Jump hang 1.00 / 1.10 s | 1.017 / 1.085 | ✗ → T-241 |
  | Stamina +15 %: 6.1 → 7.015 /s, V 30 → 34.5 | 7.015 / 34.5 | ✓ |
  | Set box Depth 4.4 / Height 4.9 / BoxUp 2.3 | 4.4 / 4.9 / 2.3 | ✓ |
  | Charge 0.57 s (spike / set / receive) | in progress (T-234) | — |

  The misses come from the model, not the data: **set**: one `MaxSpeed` serves both the 45° and the straight-up set, so it was least-squared (my ± 0.15 / ± 0.06 bars let it pass); **receive**: with linear drag the flight time doesn't depend on the pitch, so one `ArcHeight` gives both receives the same 2.405 s.
- **Do (smallest model change that makes each exact; say which and why):**
  - **Set (Architect's port, 10:3x AM Dec 7: g 57.8, k 0.17 real units, jump-set contact y 18.3):** at a launch of exactly 45° no single speed gives both (B)'s spot and time: 94.97 reaches x 42.70 in 2.172 s; 88.80 takes 2.070 s but lands 10.5 studs short. A launch ≈ **41.9° at ≈ 93.96** gives both. (C) alone needs ≈ **92.83** for 2.610 s. So a 45° look should launch ≈ 3° flatter than the look, and the full speed must differ between 45° and 90°.
  - **Set:** keep (A) exact; make (B) **x 42.70 in 2.070 s** and (C) **2.610 s** both exact, e.g. a separate full speed (or lift / speed curve point) above 45°, or a pitch-dependent speed between 45° and 90°; the map stays continuous and monotonic (SetLift rows) and `setLookFor` still inverts it.
  - **Receive:** keep both landing places exact and make the level **2.360 s** and the straight-down **2.450 s** exact with an arc that depends on **power and aim** (the human, 9:56 AM Dec 7, verbatim: "The arc depends on power and where u aim dug if I look down and tap receive the ball arcs lower with less power"): `ArcHeight` a function of the look pitch (level → straight down, interpolated) times the existing charge × power scaling, so a look-down tap arcs lower. This replaces the reading of his Dec 6 words as "aim doesn't change the arc" (NEWER INFORMATION WINS; he meant the target spot).
  - **Coming (human, 10:5x AM Dec 7):** a side-view recording of the full-power level and straight-down receives with the arc drawn. Do the jump and set parts first; build the receive's aim-dependent arc to his timings, and when the recording lands (the Architect posts the measured apex heights / apex positions in ANSWERS), its apexes win over the time-inferred ≈ 39 / ≈ 42.
  - State the contact heights used (jump set 18.3, standing set 5.3, receive y 3, spike y 19.0: all stated assumptions from "taken at max jump height" / "on the ground"); if one is the reason a target can't be hit, say so instead of bending another number.
- **Rows:** each measurement as its own row at ± 0.005 s / ± 0.05 stud (SetLift, ReceiveFit); mutants (the old least-squares values fail). Bots: `setLaunchFor` round trip still ≤ 1e-4.
- **Measure:** `default_hash` (moves); phase standard (report only). Do T-241 + T-242 together, then T-234's re-pins once.

### T-241 — Jump hang exactly as measured: standing full 1.00 s, running full 1.10 s (T-235 landed 1.017 / 1.085: off by +0.017 / −0.015) (human, 9:48 AM PST Dec 7)   [lane B, first: before T-234's re-pins]
- **IN CODE 12:48 PM PST Dec 7** (B f78c7be; CI green 1:11 PM via 4d6d5e2): new `Jump.RunFloatGravityCut` **0.501268** (the running jump's own float), `FloatGravityCut` 0.487 → **0.469929**, `FloatTime` 1.085 → 1.12 (both cuts solved in closed form). Stepped sim: **1.0000 / 1.1000 s at 144 fps**, 1.0003 / 1.1003 at 60, 1.0011 / 1.1011 at 30; apexes 13 / 14.8 kept; taps 0.734 / 0.858 s. Every flight reader carries the jump kind (BotBrain, Air, FreezeDefender / Stillpoint, CharacterController, BodyAnimator). `fullHitY` 18.81 → 18.75. **Hash 3935439d → dc9fe43d**; side-out −5.5, kill +1.5, dig +1.7 (report only). `tests/JumpPre241` pins 7 rows (live twins in the one pass after T-242). Q-186 → **A-239**.
- **9:56 AM PST Dec 7, the human:** his timings come from a **trimmed video recording**, not a stopwatch ("standing is 1 and running is 1.10 adjust the float"): both are exact targets; adjust the float (the running jump's own float as below) so both hold, apexes kept.
- **Status:** OPEN, **lane B**, first. Gameplay: `default_hash` moves; measure.
- **Human (2:10 AM, verbatim):** "a non moving full power jump keeps me in the air for 1 second exactly a running jump keeps me for 1.10 seconds". **9:48 AM:** "Wait those jump times look wrong what did I say the timings were exactly". My T-235 bar (± 0.03) was too loose: the human's numbers are exact targets.
- **Why T-235 can't hit both (Architect check):** with `FloatTime` 1.085 ≥ every air time, every jump floats the whole flight, so gravity is one constant (196.2 × 0.513) and air time ∝ √apex: the running / standing ratio is locked at √(14.8 / 13) = **1.067**, but the human's is **1.100**. One shared float can't give both.
- **Do:** keep the apexes (13 / 14.8, taps 7 / 9: the human's measured heights) and give the **running** jump its own float (e.g. `Jump.RunFloatGravityCut`, or a running `FloatTime` / cut pair: pick the smallest change that solves both exactly, and say which). Solve, don't least-squares: standing full **1.000 s** and running full **1.100 s**, each within **± 0.005 s** (JumpMath.airTime and the stepped sim at 30 / 60 / 144). Print the taps' new air times (report only). TuneList entries for any new key. Apex rows unchanged (± 0.05).
- **Mutants:** the shared-float fit (T-235's values) fails the air-time rows; a running-float key ignored fails.
- **Order (B):** do this **before** T-234 + DescentSpike's scene re-pins, so the jump is final and the rows are re-pinned once; print the full jumps' apex time and the hand at 0.57 s again for A-233.
- **Measure:** `default_hash` (moves from e24ba845); phase standard 60 × set (report only).

### T-240 — Lane Status v1: the cloud and the phone know at all times what each coder lane is doing, and why it stopped (human, 8:4x AM PST Dec 7, master prompt; research `docs/research/library/CODER_OBSERVABILITY.md`)   [lane C first (parts 0–4), before T-239; part 4's sweep ticks with B]
- **Part 2 ACCEPTED 8:27 AM PST Dec 8** (C c567a26; CI green via 629f871's successful run; the human-owed dry runs stay in HUMAN.md): both loops tee `--output-format stream-json --verbose --session-id` to `logs/stream-<lane>-<time>.jsonl`; `tools/lane_live` folds it every 15 s into `.cache/lane-<lane>.json`; the async Git Bash lane-event hook (sync only StopFailure / SessionEnd); `iter_log` gains session_id / terminal_reason / claim / fail_sig and no longer sums running totals; FakeStream dry runs (idle / long / hung / retry / usage / crash: hung → STALLED on the 2nd check); 7 / 7 mutants. Observe only (A-236). **Owed by the human (HUMAN.md 6:1x AM):** the .ps1 dry runs + the hook cost run (the classifier refused them) and **the workspace trust prompt in `C:\NET\project-net-c`** (C's 32 allow entries are being ignored). C's STATUS calls iteration 66 a hang; its transcript says it ended at 8:06 PM (the 5:50 note): C still owes the STOP reason, and part 2's loop does not yet push a "stopped: <why>" line (next slice / part 3).
- **5:50 AM PST Dec 8 — C's 10-hour gap read from its transcripts (the human pasted them):** not a hang. Iteration 66's session (`612ef569`, started 7:57:14 PM after the human ended the stuck `tail`) **ended normally at 8:06:30 PM** (9.3 min, $3.11: the `cost-state` line is the last one), and the loop window said "stopped": `coder-loop.ps1` line 274 exits on a final `LOOP_RESULT: STOP`. So the loop **ended on purpose and told no one** for ~9 h 40 min (most likely C answered STOP because it was changing the loop script itself; to confirm). **C (restarted 5:4x AM, transcript `d4c02654` live): (1) say in STATUS-C why iteration 66 ended with STOP (its log line); (2) part 2's loop change: before exiting on STOP the loop commits + pushes a one-line `coord/coder/STATUS-C.md` reason ("stopped: <why>") so the Architect and the human see it at the next pull — observe / report only, never a kill (A-236); part 3's lane state then shows STOPPED with that reason.** This is the case the human asked T-240 for ("we should know why it's not working without me having to physically look at the terminal").
- **8:16 PM PST Dec 7: the A-236 redo IN CODE** (C 2d842a4; lint + selftest green, settings only): Bash default / max / background = **2147483647 ms** (no limit), background-wait ceiling **0**, `MCP_TOOL_TIMEOUT` **removed**. Exactly A-236. Live: a 660-s foreground call ran to its end. Done for part 2a.
- **7:58 PM PST Dec 7: C's 9-hour hang, diagnosed with the human (the case this task exists for).** Iteration 65 (started 9:50:55 AM, the A-236 redo) sits on one Bash call since **10:57 AM**: `tail -n +1 -f run.txt | grep -m1 "^end"; …` waiting on a nested `claude -p` test run. That is the classic pipe hang: when `grep -m1` exits, `tail -f` only dies on its **next** write, and a file that stops growing never gives it one, so the call never returns (and with no time limit it never will). **Part 4 (coder prompt + a hook check): never wait with `tail -f … | grep -m1` or any open-ended poll; wait on the process itself (`wait`, the job's exit) or a bounded loop that reads the file.** Part 1's judge must show exactly this as STALLED: tool in flight 9 h, no `tool_progress` growth in the child, child CPU ≈ 0, with the command line in the status.
- **Part 2a first cut IN CODE 9:59 AM PST Dec 7** (C cca9ce1, per A-235; CI green 10:13, covers 3dfc3a6 / 2cf2cdf): the `env` block in `.claude/settings.json`: Bash default / max / **`BASH_DEFAULT_BACKGROUND_TIMEOUT_MS`** / background-wait ceiling = 4 h, MCP 15 min. C found the 2.1.337 `-p` background deadline = max(600 s, `BASH_DEFAULT_TIMEOUT_MS`); a 660-s foreground call ran to its end (22 heartbeats). **The 10-min cut-off is already gone** from every coder's next iteration. C claimed the A-236 redo (cd362a8): 2147483647 / ceiling 0 / **no** MCP timeout.
- **Part 1 IN CODE 9:48 AM PST Dec 7** (C 2cf2cdf; CI green 10:13 via cca9ce1): pure `tests/LaneState.luau`: stream-json + hook parser, step kinds + budgets (learned p95, sweep ETA), the §6.2 judge (STALLED / DEAD only on the 2nd check), schema 1 + validate, stale = UNKNOWN; 19 rows incl. part 0's real 90-s stream, 9 / 9 mutants. Observe-only per A-236 (no action in the judge).
- **9:44 AM PST Dec 7 — HUMAN RULE "No deadman switch no kill switch ever" → A-236 (binding, replaces the parts below that kill or act on a missing heartbeat):** observe and report only. Part 2a: Bash timeouts = 2147483647 ms (effectively no limit, the human 9:45 AM: "why not just have no limit"), background-wait ceiling 0 (= none), no `MCP_TOOL_TIMEOUT`. Part 3: the watchdog publishes status and may restart a loop whose process is gone; it **never kills** (remove T-190's `kill_claude` and the kill-a-stale-loop path) and nothing acts on silence. The lane-move hand-over (T-121) waits for the iteration to end instead of `taskkill`. STALLED is a reported state, never an action.
- **Part 0 DONE 9:20 AM PST Dec 7** (C 7508952): claude 2.1.337; the plain CLI stream has `tool_progress` every 30 s and `session_state_changed` (with the env var); no Bash / MCP / background env set; **last 7 days: 182 calls moved to the background, 53 background jobs stopped at the 10-min limit (31 check_all, 6 sweeps, 12 waiters; A 7, B 22, C 24)**, each a re-run; no usage-limit iteration in 203; `result.duration_ms` covers only the last turn (82 of 203 off by > 20 min); hooks run in Git Bash (sh 66–146 ms, PowerShell 273–321 ms → Q-183 → **A-235**: async hook); **the watchdog has not run since Dec 5 06:16** (don't restart it before part 3). **Next: part 2a (A-235: the `env` block in `.claude/settings.json`, 4-h Bash timeouts, 15-min MCP), then part 1.**
- **Status:** OPEN, **lane C**. Tools / loop / hooks / watchdog only; no gameplay; `default_hash` unchanged.
- **Human, verbatim:** "we shouldn't be confused as to why something is down more often than not when we've suspected that a coder has been down it's just been working really hard on a very long task … It's like the boy who cried wolf we should be able to know at all the time that the [coder] is doing whether it's working or not it's not working. We should know why it's not working without me having to physically look at the terminal"
- **Why (research §0–§1):** git is the only remote signal; ~12 false "dead" alarms vs 5 real stops since Nov 24, no real stop's cause recorded remotely, duplicated work twice. Today: C committed A-232 at 06:18 and pushed at 08:47; the Architect alarmed at 8:16. All the needed data exists on the PC (heartbeat, iteration log, watchdog) and is git-ignored; `--output-format json` hides Claude Code's own live events.
- **Read first:** the research file §6 (the design: components, states, schema, limits, alert rules) and §7 (rollout). Build to it; ask in QUESTIONS (with a proposal) where the PC facts of part 0 disagree with it.
- **Part 0 (PC facts, no code, ~30 min):** `claude --version`; a `claude -p --output-format stream-json --verbose` run of a 90-s `sleep` (do `tool_progress` heartbeats and, with `CLAUDE_CODE_EMIT_SESSION_STATE_EVENTS=1`, `session_state_changed` appear in the CLI stream?); the current `BASH_DEFAULT_TIMEOUT_MS` / `BASH_MAX_TIMEOUT_MS` / `MCP_TOOL_TIMEOUT` / `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` on the PC; grep the last week of loop logs and `~/.claude/projects/*` transcripts for "moved to the background" and "stopped after reaching its background time limit" (count per lane: were long check_all / sweeps cut?); what a usage-limit iteration looks like in the loop log; the hook shell on Windows. STATUS-C with the numbers.
- **Part 1 (pure):** `tests/LaneState.luau`: the stream-json + hook-event parser, the state machine (WORKING / SLOW / STALLED / LOOPING / BLOCKED(kind) / IDLE / BACKOFF / STOPPED / DEAD / UNKNOWN / HOST_DOWN, research §6.2), step types and budgets with learned p95 (§6.3), the 2-consecutive-check confirmation, staleness, and the status JSON schema (with `unpushed_commits`, `last_local_commit_at`, `claim`, `iteration{id, session_id}`, `step{type, started_at, expected_s, progress, eta}`, `last_error`, `published_at`, `seq`). Rows: every state and transition, ±1 check around each threshold, a long sweep with ticks stays WORKING, a hung child with no CPU goes STALLED on the 2nd check only, a usage limit is BLOCKED with `resetsAt`; mutants (single-check stall, wall-clock-only stall, stale-as-last-value).
- **Part 2 (loop + hooks):** coder-loop.ps1 and .sh → `--output-format stream-json --verbose --session-id <uuid>` with the tee to `logs/stream-<lane>-<iter>.jsonl` and the live `.cache/lane-<lane>.json`; LOOP_RESULT still from the `result` text (routing unchanged; a row proves it on recorded output); the env timeouts from part 0's numbers (Bash ≥ the longest step, the background-wait ceiling with it, `MCP_TOOL_TIMEOUT` ≈ 15 min); one fast PowerShell hook (PreToolUse / PostToolUse / PostToolUseFailure / StopFailure / Notification / PreCompact / SessionEnd → one line to `.cache/lane-events-<lane>.jsonl`; measure its cost per call, bar < 50 ms); `iter_log` adds `session_id`, `terminal_reason`, claim id, failure signature. Dry-run rows (`-FakeClaude`): a long tool, a hung child, an API retry, a usage limit, a crash.
- **Part 3 (publisher):** add `status` to `ci.yml` `branches-ignore` **first**; the watchdog computes each lane's state every 60 s and pushes `status/<lane>.json` + `status/host.json` to the orphan branch `status` from its own worktree (append-only, never force; on a transition, else every 10 min while running); the flight recorder → `status/postmortem/<lane>-<iter>.json` on DEAD / STALLED / LOOPING; **the unconditional 60-min claude kill is replaced** by STALLED + the hard budget. A HUMAN.md line when the loops and the watchdog need one restart on the PC to pick it up.
- **Part 4 (cooperative signals):** `lune run tools/lane step start|progress|end|blocked …` (local, no commit); `tools/check_all` and `tools/sim_sweep` tick progress themselves (B reviews the sweep side); coder-prompt + PROTOCOL lines: push commits at once; `step start` before any step expected > 10 min; claims lapse by the published state, not by commit age (the Architect edits PROTOCOL's rule when part 3 is live: say so in STATUS).
- **Pass:** rows + mutants; check_all PASS; part 0's numbers; one live day: the Architect reads every lane's state from the `status` branch at each check-in, with no false "dead" call.

### T-239 — A receiving bot is drawn with no receive layer: NetPose `None` at the touch on 4 of 12 receives (Q-179 (c) / A-231)   [lane C, after T-236 part C]
- **IN CODE 9:03 AM PST Dec 7** (C 3bea49b; CI green 9:31): cause = the server replans the frame after the touch (None) while a client draws a remote touch up to 0.25 s late, plus a late stance entry. Pure `BotPose.of` (BotService `poseOf` calls it): Stance inside the receive task's stance window and for `receiveHold` (RemoteDrawDelayMax + 1/30) after its own Receive touch; movement / touches still read `b.stance`. 20 matches, 475 bot receives: None after the touch **475 → 0**; None frames in the 0.45 s before 2311 → 552 (backups / attack tasks: Q-182 → A-234, kept). Rows ±3 frames at 30 / 60 / 144, 2 mutants; hash e24ba845 unchanged.
- **Status:** OPEN, **lane C** (server `BotService.poseOf` + pure rows). Client pose only; the real touch unchanged; hash must not move.
- **Measured (A 290c564, Studio Bots6, Rigid 0):** 4 of 12 bot receives had NetPose `None` at the contact, so the client's `modeForHold` gives no receive layer (gaps 2.8–8.6 studs, vs median 3.78 with the layer).
- **Do:** find which state the bot is in at those touches (`poseOf` returns `Stance` only when `b.stance`; a bot that reaches its receive while moving, after a dive recovery or a retime may have `stance` false). Fix on the server so a bot with a live Receive task near its contact sends `Stance` (or a pose the client maps to the receive hold), without changing the bot's movement or touch. If the right fix is on the client instead (the client treating a bot's live receive task as the hold), say so in QUESTIONS with the trace, and it goes to lane A.
- **Rows:** a pure `poseOf` table over the receive-task states (standing, arriving at speed, after a dive recovery, after a retime) → never `None` within the receive window; mutant: the old `b.stance`-only test. Measure: the count of `None` at bot receive touches over a 20-match headless log (today's vs after), hash unchanged. A's next Bots6 session confirms 0 of n.

### T-238 — A set to the human only has to reach his spot: going over after it is a hitter error, for every tempo (human, 2:18 AM PST Dec 7, master prompt)   [lane B, after T-234, before T-236 part B]
- **IN CODE 5:43 AM PST Dec 7** (B 4a7ddc8; CI green 6:04): `setGoesOver` → `setOverBeforePoint(path, side, tPoint)`, refused only if the near surface touches the net plane between the set contact and `plan.at + plan.flight` (every 1/120 s + both ends). HumanSet grid **210 of 216 at the tight depth, 0 stepped** (was 54 / 126); called scenes **168 of 168 as called, 0 fall-backs** (was 56 "Called Quick → …"); the 6 left are far-pin Quicks out of reach (T-236 part B's full-power solver may reach them). Rows + 2 mutants + the 1/480 cross-check; hash c266769b unchanged.
- **Status:** OPEN, **lane B**. Replaces T-223's "never over" (NEWER INFORMATION WINS: was "never over for the whole flight", replaced 2:18 AM Dec 7). Bot-hitter sets unchanged; `default_hash` measured (expected unchanged: no human hitter in bots-only matches).
- **Human, verbatim (2:18 AM PST Dec 7):** "its fine if the set goes over like a quick set as long as it gets to my position if it goes over and is missed by me thats a hitter error this should apply to other sets aswell". His earlier bug (8:58 AM Dec 6) still holds: "i called a quick and the ball went over the net before it reached the blue circle on the floor, fix that". **Over before his spot = a bug; over after it = fine.**
- **Goal:** bots' sets to a human hitter (Quick, Medium, High; called or chosen) only have to reach his planned point. Why: the whole-flight never-over check makes the setter step the set out from the net (`HUMAN_DEPTH_STEP`) or fall back a tempo (`SetCall.order`), so he gets a worse set than he asked for.
- **Today (BotBrain):** `humanSet` rejects a depth whose untouched path ever reaches the net plane above the tape (`setGoesOver`, the whole flight), steps out 0.5 studs at a time to the old depth, then the next tempo.
- **New rule:** accept the plan when the ball reaches the planned point (`humanHitY` at `humanNetDistance`, the T-230 marker's point) on our side, with its near surface never touching the net plane (X · side ≤ radius) between the set contact and the planned contact time (`plan.at + plan.flight`, or the path's time at the point). After that time, crossing is allowed. Note (observed): a set's X is monotonic (drag along the velocity, spin straight down), so with the point on our side and clear of the net this holds by construction; keep it as an explicit check (a cheap guard against a future feel change), renamed so the name says "before the point" (rename the test hook with it).
- **Consequences to apply:** (1) the first depth (`humanNetDistance`) is used whenever the tempo reaches it, every tempo; keep the step-out loop only as the guard's fall-back; (2) **T-236:** its "as much charge as it can" no longer caps for going over: only for a point the set can't reach (or the before-the-point guard); (3) no rules change: an untouched set that crosses is already the other team's live ball, or out past the antenna.
- **Scope:** in: `humanSet` / `setGoesOver`, HumanSet.spec rows, the SetCall fall-back counts. Out: bot-hitter sets, the rally rules, the marker, the hitbox, the ball physics.
- **Rows:** a set whose path crosses the net after the point is **accepted** (the old whole-flight check as a mutant dies); a dense sample (1/480 s) from contact to the point never touches the plane on the HumanSet grid; a constructed path that touches the plane before the point is refused (the guard's own mutant). **Measure:** the "Called X → Y" fall-backs on the SetCall scenes before / after (expect fewer), each one left listed with why; the depth used (expect `humanNetDistance` for all reachable); `default_hash`.
- **Pass:** `check_all` PASS; STATUS-B with the counts table and the hash. One Studio look rides A's next batched session (a called Medium and High from his spot: tight to the net, no step-out).

### T-237 — The C call works at any moment of the game, not only while the ball is on our side (human, 2:13 AM PST Dec 7)   [lane C, after T-186 part C slice 1]
- **A-232 + A-230 IN CODE 8:55 AM PST Dec 7** (C 8990882, committed 06:18, pushed 08:47; CI green 9:31 via 3bea49b): `active` carries `human` (set-task holder, else the setter role, else false) and `open` (`replanNow`); the disc at `SetCall.target` for a human setter in the window, label only otherwise; 7 contexts × 2 + mutant. A-230: BlockSoft back to the audit's 0.05 (500°/s), BlockOver.Rate 6 → 17 (691°/s; 18 = 725 fails).
- **IN CODE 4:26 AM PST Dec 7** (C e1d6828; CI green 4:38): `window` refuses only no_team / back_row (+ malformed / rate); a call is used on the touch that takes our count from below 2 to 2 (per-call `seen`), no dead-ball / over clear (`deadBall` resets the count), `moveTeam` on the side swap, `replanNow` = the old window (only then the live ball is re-planned); 12 phases × −3..+3 frames at 30 / 60 / 144, 4 call-state scenes, 4 mutants killed; hash c266769b unchanged. Q-180 → **A-232** (a human setter gets the disc back). Studio rows → A's next batched session.
- **Status:** OPEN, **lane C**, first after the claimed slice. Server + pure rules + client gating; bots' plans unchanged; `default_hash` unchanged (bots-only matches place no calls; measure it anyway).
- **Human, verbatim (2:13 AM PST Dec 7):** "also when i use C to call a set it can be from any point in the game not just when the ball is on my side"
- **Today** (`SetCallRules.window`): refused as `not_our_ball` (their ball on their side), `our_serve`, `set_made` (our second touch made), `no_rally` (dead ball). A call also clears at a dead ball (`clearAll "dead"`) and when the ball goes over after we had it (`afterTouch` "over").
- **New rule:** a call is accepted **at any moment of a match** (rally live or dead, between rallies, during either serve, their possession, after our set) and **waits for our team's next set**. Refusals left: `no_team`, `back_row` (6 v 6 only, a back-row player is not a hitter; unchanged), `malformed`, `rate`. The latest call still wins (one per team).
- **When a call ends:** (1) it is used by the touch that brings **our** team's count to 2 (the set; a call made after that touch in the same possession waits for the next possession, so test `touches == 2` on the transition, not `>= 2`); (2) a newer call replaces it; (3) the caller leaves / loses the team (`clearCaller`); (4) the match stops (`clearAll "mode"`). **No longer:** the dead-ball clear and the "over" clear. A call kept across a dead ball applies to the next rally.
- **Marker (T-230):** while the call waits (no setter plan yet), the label shows the call with no disc on the far side; the disc appears when our setter plans the set (the existing `point` path). Check the label isn't drawn on their court.
- **Client:** if the client pre-checks the window (the wheel opening, the refusal toast), it follows the same rule; the refusal toasts for the removed reasons go.
- **Rows:** SetCallRules table rows for every phase (dead ball, our serve, their serve in flight, their possession on their side, their possession on our side, our 1st touch, after our set, after our attack crosses) → accepted; the call survives a dead ball and an attack crossing; cleared exactly at our next set touch; a call placed after our set survives our attack and is used by the next possession's set. Mutants: `>= 2` instead of `== 2`; the dead clear back. Standing rule 5: the remote's malformed / rate rows stay; 2 clients (a teammate sees the label at the right times); `IncomingReplicationLag 0.1`.
- **Pass:** rows + mutants; hash measured unchanged; one Studio check is lane A's next batched session (call during their possession, the bot sets the called tempo on our next possession).

### T-236 — A Quick is always a full-power set (the most charge the setter can give it), and why "Called Quick → Medium" shows (human, 2:12 + 2:16 AM PST Dec 7)   [part C (pure solver) lane C after T-237; part B (bots) lane B after T-234]
- **Part B IN CODE 6:09 PM PST Dec 7** (B 6e57051; CI green 6:51 PM via c9bbc21): `BotBrain.quickLaunch` = `setLookAtCharge` at charge 1 (else the highest charge an accept rule passes; nil only when charge 1 can't reach); `tempoLaunch("Quick")`, `humanSet`'s Quick with T-238's guard; the called hitter meets a Quick at its point. **Called Quicks: 0 fall-backs** in every SetCall scene (was 10 / 4 / 2), all at charge 1. Default hash 1cb2ec23 unchanged (`Bot.SetByTempo` 0). At `SetByTempo` 1 (report only): Quicks 0.5 % → 56 % of bot sets, all charge 1, flight median **0.087 s** (0.053–0.188; was 0.529 fixed); middle Quick kill 36.7 / dig 62.9 / block 0.4 %; side-out 89.6 → 49.1. **B's flag for later:** `setValue` scores a Quick by blockers only, so at flag 1 it beats a Medium that kills more: a look before `SetByTempo` is ever flipped (not now). Studio owed (A's batch): a called Quick from the human's spot.
- **6:10 PM scheduled review of part B:** numbers re-read from STATUS-B; flight units checked (`setLookAtCharge` and `setTempoTime` both in ball time); **R-230** owed; B's `setValue` note → A-244. **Accept when** CI is green on 6e57051 (or a later commit containing it), R-230 is fixed, and A's Studio look passes.
- **Part C IN CODE 5:26 AM PST Dec 7** (C e2485df; its own CI cancelled; 93c3d34 / e867508 were coord-only, no slow tests; covered by 4a7ddc8's run: green 6:04): `TouchMath.setLookAtCharge(contact, target, charge, power?) → (look?, flight?)`, the flattest look (flight scan 0.001–8 s by 0.01 + bisect); full-power Quick 0.130–0.302 s for 6–18 studs, +8 / +12 up (matches the estimate); SetLookAtCharge 6 rows, round trip worst 8.3e-6, flattest vs an independent scan, 3 mutants killed; hash unchanged. **Part B (B) after T-234 (A-233 order).**
- **Status:** OPEN. Gameplay (bot sets): `default_hash` moves; measure.
- **Human, verbatim (2:12 AM PST Dec 7):** "also a quick should always be a full power set if the bot setting is not able to reach full power it should be as much charge as it can possibly achieve in that instance, im noticing that a lot of the quicks im getting arent as fast". **2:16 AM:** "also question, when i call a set why does it say "peter3ta called quick --> medium"".
- **Why today's quicks are slow:** a Quick is a fixed flight time, `Set.TempoQuick` 0.45 s (0.53 s real at TimeScale 0.85), and `setLaunchFor` returns whatever charge that flight needs, so a close setter sends a low-charge, slow Quick. **"Called Quick → Medium"** is `SetCall.note`: no Quick at that fixed flight could reach the caller's spot within T-223's rules (tight to the net, the top of his hitbox, never over), so the setter fell back to Medium (`SetCall.order`).
- **New rule (every Quick, called or chosen, human or bot hitter):** the setter sets the Quick at **charge 1** (at its touch power: stamina / Zone / set-ball factor as today) and aims the **look** so the ball passes through the hitter's point (T-223's for a human: `humanNetDistance`, `humanHitY`; a bot hitter's `tempoTarget` point at `fullHitY`). Of the looks that do that, take the **flattest** (shortest flight): that is the fast Quick. The flight time is now an output, not `Set.TempoQuick`. Architect estimate (Set feel, the T-225 lift, level-look full speed 86.24 × 0.85): about **0.13–0.30 s** for 6–18 studs and a 8–12 stud rise, vs 0.53 s today, so the hitter has to be in the air at or just before the set.
- **"As much charge as it can":** when charge 1 can't make it (no flat look at full speed passes the point, or it would touch the net plane **before** the point: T-238 replaced the whole-flight never-over at 2:18 AM, so going over **after** the hitter's spot does not cap it), use the **highest** charge that does (bisect charge from 1 down; the flattest look at that charge). Only when no charge works does the Quick fall back as today (`SetCall.order`). Bots' sets have no hold time today (the bot applies the charge at contact, no SetCharge pose), so there is no hold cap: **don't add one** (PERFECT BOTS). Do report how many quicks had pass → set contact < `Set.ChargeTime` (0.57 s after T-234), information only.
- **Part C (lane C, pure, after T-237):** `TouchMath.setLookAtCharge(contact, target, charge, power) → (look?, flight?)`: the flattest look whose set at that charge × power passes `target` (the inverse of `buildSet` through `setLookFor`, the lift and the pitch's full speed included), nil when none. Rows: round trip through `buildSet` to ≤ 1e-4 studs at the target over a grid (distances 3–25, rises −2…+16, power 0.6 / 0.85 / 1); the flattest root (a mutant returning the lofted root dies); nil just past full reach; client = server.
- **Part B (lane B, after T-234; before T-235):** `tempoLaunch` / `tempoTarget` / `humanSet` / `maxSet` paths: a "Quick" plan = `setLookAtCharge` at charge 1, else the highest passing charge, with T-223's never-over and depth steps unchanged; `plan.flight` = the real flight. The hitter's timing (bot jump plans, `quickCommit`, blockers' quick read at line 3444's `(Quick + Medium) / 2` threshold, the setter-call rule) uses the plan's flight, not `Set.TempoQuick`: a bot hitter takes off early enough to meet it at its full hand (perfect timing). If a bot hitter can't be ready for a full-power Quick, the bot doesn't choose the Quick for it (another tempo); a **human's called** Quick is always set (he times himself). `Set.TempoQuick` stays only as a bound / threshold where something still needs one; list each use.
- **Measure (B):** before / after on 60 × set phase: Quick charge distribution (expect today's median well under 1; after: 1 except the capped ones, each listed with its reason), Quick flight times, quick share, quick kill %, side-out, first-ball; called-Quick fall-backs on the SetCall scenes ("Called Quick → Medium" count before / after; every one left listed with why). `default_hash` moves: report the new one. GDD 3.5 note is the Architect's.
- **Pass:** rows + mutants (charge 1 → the old tempo charge dies; flattest → lofted dies); the numbers above; one Studio look in A's next batched session (a called Quick from the human's spot 1–3: fast, top of hitbox, never over).

### T-235 — Jump hang fitted to the human's timings: a standing full jump is in the air 1.00 s, a running full jump 1.10 s (human, 2:10 AM PST Dec 7)   [lane B, after T-234]
- **9:49 AM PST Dec 7: not exact → T-241** (the human: "those jump times look wrong"; 1.017 / 1.085 vs his exact 1.00 / 1.10; one shared float locks the ratio at 1.067).
- **IN CODE 7:42 AM PST Dec 7** (B 8d6f777; CI green 7:59): `Jump.FloatGravityCut` 0.5 → **0.487**, `FloatTime` 0.49 → **1.085** (least squares; apexes 13 / 14.8 kept; Architect estimate was 0.49 / 1.09): standing full **1.017 s**, running full **1.085 s**, taps 0.746 / 0.846; every jump floats from take-off. Client `JumpMath.floatedLaunchCorrection` puts vy on the floated path at the first rising step (the old R-025 cap + R-015 catch-up left up to 0.106 of apex at 30 fps), apexes exact at 30 / 60 / 144. FullVy 73 → 55, `fullHitY` 18.79 → 18.41. Rows ± 0.03 + mutants. **Hash c266769b → e24ba845**; phase standard: side-out +10.5, first-ball +13.6, dig −12.8, kill +7.0, 0 invariants (report only: the human's measurement wins). **Owed (B, with T-234's re-pins):** live twins for the 13 rows pinned in `tests/JumpPre235`.
- **Status:** OPEN, **lane B**, after T-234. Gameplay: every jump, block and spike timing (players and bots: `JumpMath`, `BotBrain` / `BotDriver` jump plans, Stillpoint's defender motion, `HistoryStamp` limits) reads these; `default_hash` moves; measure.
- **The human's words (verbatim):** "also a non moving full power jump keeps me in the air for 1 second exactly a running jump keeps me for 1.10 seconds"
- **Today (Architect's port of `JumpMath.airTime`, g 196.2, FloatTime 0.49, FloatGravityCut 0.5):** standing full (apex `MaxHeight` 13) **0.93 s**; running full (`RunMaxHeight` 14.8) **0.98 s**; taps 0.72 / 0.80 s.
- **Fit:** keep the apexes (the human's earlier exact measurements: 13 / 14.8, taps 7 / 9) and the character gravity (196.2: walking, falls and every other body motion use it); fit the float, `Jump.FloatTime` and `Jump.FloatGravityCut`, so both full jumps match. Architect's port `[I]`: cut ≈ 0.49, FloatTime ≈ 1.09 s gives 1.02 / 1.09 s (the two can't both be exact with one float and these apexes: under a whole-jump float the longest possible hang at apex 14.8 is 1.10 s). Least squares on both, each within ± 0.03 s; print the taps' new hang. If the human's numbers can't be met within 0.03 s, report the closest and the trade (a separate running-jump float, or the apexes).
- **Rows:** standing full 1.00 ± 0.03 and running full 1.10 ± 0.03 s of air time (JumpMath.airTime and a stepped sim at 30 / 60 / 144); the apexes unchanged (13 / 14.8 ± 0.05); every jump-plan row reads Config. **Mutation:** FloatTime back to 0.49 → the air-time rows fail.
- **Measure:** `default_hash` (moves); 60 × set phase standard vs the T-234 hash, report only.

### T-234 — Charge times measured by the human: spike, set and receive reach full charge in 0.57 s (human, 2:05 AM PST Dec 7)   [lane B, first]
- **Re-pin pass DONE 4:41 PM PST Dec 7** (B e9a2361, slice 3; CI green 5:00 PM via 008c30a): live twins for SetPredictsHitter A-178, RunAttack R-093 + A-077's weaker-spike half, both MatchLog R-070 rows; no live scene (said why) for A-077's rescue half and R-184 item 1. Tests only, hash 1cb2ec23.
- **Re-pin pass slice 2 IN CODE 4:01 PM PST Dec 7** (B cd6530f; CI green 4:19 PM via 8cee00a): live twins for MatchLog R-074 / R-065, TakeoffContact A-153(b), VisibleStateGuard Q-054, and the three ThreatRead quick rows on a re-found scene (`ThreatScenes.quickFrom`); QuickCommit A-151: no live scene (pins stay, said why). Tests only.
- **Re-pin pass slice 1 IN CODE 3:42 PM PST Dec 7** (B 0590d2e; CI green 4:19 PM via 8cee00a): 7 live twins re-found on today's Config (BlockAudit ×2 → seed 8538, BlockGlide → 8506, SetCall flag-1 → 8411, SetByTempo R-148 → 8492; JumpSet / MatchFormat 2v2 pass as is), their pins removed, a mutant per twin; 14 rows left (slices 2–3). Tests only, hash 1cb2ec23.
- **IN CODE 10:46 AM PST Dec 7** (B fba2b94, committed 9:38, pushed 10:41; CI green 11:03): Spike / Set / Receive `ChargeTime` → **0.57**. Every apex (0.37–0.54 s) now comes before a full charge, so bot spikes are 0.70–0.97 of MaxSpeed; `fullHitY` 18.41 → 18.81, `humanHitY` 22.17 → 22.57. **`Bot.DescentSpike` FLAG BUILT 0** (A-233): only 7 of 378 full-charge plans wait (median 2.3 studs lower); flag 1 vs 0 side-out −1.0 [−2.0, 0.1], kill / dig same → stays BUILT by the A-108 rule. Phase standard vs e24ba845 (the human's measured charge, report only): side-out 91.2 → 65.1, kill 74.5 → 42.9, dig 13.9 → 44.1, 0 invariants. **Hash e24ba845 → 3935439d.** `tests/ChargePre234` pins 16 old-charge scene rows: **live twins owed** (with T-241 + T-242's, one pass).
- **5:26 AM PST Dec 7: BLOCKED → answered (Q-181 → A-233).** At 0.57 no bot spike can be full (contacts at or before the apex, 0.36–0.49 s; best 0.873 / 0.904). Bots may meet the ball in the float after the apex (`Bot.DescentSpike`, measured, flipped by A-108's rule); **T-235 goes first** so the 17 scene rows are re-pinned once. Helper commit 4468e75 (`TouchMath.receiveCharge`, behaviour-neutral; CI green) is in.
- **Status:** OPEN, **lane B**, next (before the pool). Gameplay: the bots' spike plan reads `Spike.ChargeTime` (`BotBrain` full-spike rise / `fullHitY`, the running-spike lead ≈ line 593), so `default_hash` moves; measure.
- **The human's words (verbatim):** "one thing we never checked was how long it took to complete a charge up for spikes sets and receive it takes 0.57 seconds to charge spike set and receive to full"
- **Do:** `Spike.ChargeTime` 0.4 → **0.57**, `Set.ChargeTime` 0.35 → **0.57**, `Receive.ChargeTime` 0.35 → **0.57** (real seconds held, as today: `TouchMath.spikeCharge` / `setCharge` / the receive charge). Comments "human 2:05 AM Dec 7 (measured)". `Jump.ChargeTime` 0.5 and the toss 0.8 unchanged (not measured). Check every place that derives from these (the HUD charge bars, `BotBrain.fullHitY` and `humanHitY` (T-223's set height for a human hitter), the bots' charge leads, the buffer / arm windows) still reads Config, no literals.
- **Rows:** a full-charge row per action at 0.57 s held (charge 1.0 ± 0.001) and half at 0.285; the bots' spike rows pass on the new value; T-223's human-set height follows `humanHitY`. **Mutation:** any one back to its old value → its row fails.
- **Measure:** `default_hash` (moves); 60 × set phase standard vs c266769b, report only (a human pick); note any change in the bots' spike timing (charge reached at contact) and the human-hitter set height.

### T-233 — First-ball pins came back: find why no serve-receive attack comes from a pin on today's Config, and fix it (Q-171 / A-222)   [lane B, first]
- **Status:** **DONE — KILLED (kept) 10:41 PM PST Dec 6** (B 61169f2; CI green): cause found (the set choice counted each option's blockers from the pass, so on the ≈ 2.2 s pass every option drew all 3 and the middle won 120 / 120; the outside running in then hits it); `Bot.BlockersFromSet` brings pins back (118 / 118) but first-ball side-out −24.7, side-out −18.0, kill −20.9, dig +12.8 → KILLED (kept) by the declared rule; **Q-173 → A-225**: keep the winning play, re-cut the pin drills. Was: OPEN, **lane B**, before T-182 part C. Bot play; hash moves if the fix changes picks (measure).
- **Found (B, T-229 part 2 slice 3):** the receiving team's first spike, 6v6 seeds 8500–8509: **0 of 118 from a pin** (|Z| ≥ `Bot.SealPinZ` 10); old receive + old TimeScale together: 58 of 59; pin spikes still happen later in rallies. Guess: the ≈ 40-stud pass is jump-set, and from that contact the tempo / option pick never chooses a pin.
- **Do:** reproduce; find the step that drops the pins (jump-set contact height, tempo / option value, `pinSlideTarget`, the reach table at the T-225 set speeds); fix it in the planner (no handicap, no added error).
- **Measure / accept:** first-ball pin share back toward a real share (state it), first-ball side-out and kill vs c266769b on the 60 × set phase standard (report); accepted when pins return and first-ball side-out does not fall. Then give T-229's 4 pinned drill rows their live twins.

### T-232 — Bots' receives meet the drawn ball: `entryT` on the drawn clock (A-204 item 3 / Q-169 / A-220)   [lane A, after the T-208 let-go + A-216 items 2 + 3]
- **IN CODE 7:10 AM PST Dec 7** (A 0329778; CI green 7:26, covers fac979b): pure `BallTimebase.echo` / `settle`: a bot / remote touch's echo that arrives while the drawn clock is at / before its contact keeps the delay, the old path is drawn to p0, the ball turns there, then the delay settles at `RemoteDrawCatchUp` (clock ≤ 1.5×); own reach, freeze drops and landed paths keep today's adopt. Rows: nearest approach to p0 **0.007–0.064** at 30 / 60 / 144 (old adopt 0.07–8.15), clock monotonic, back on the path; old-adopt mutant 11 / 12 fail. **Studio Bots6 (46 remote touches): median 0.19 / max 1.36** (was ~2 / 5.9), turn gap 0.00. Drawing only, hash unchanged. The ≤ 1.0-stud forearm bar (reach) is re-measured after the flip (A-231 (a)).
- **RE-SCOPED 3:40 AM PST Dec 7 (Q-179 → A-231):** A's Studio measurement (290c564) shows the plan already runs on the drawn clock (tc − t0 = −0.002…+0.000 s); the gap is reach (box-face contacts 1.5–5.4 flat) + the drawn clock jumping 0.016–0.05 s forward at the echo. **T-232 is now A-231 (b): the echo-jump fix in BallRenderer** (bot / remote touches only, never inside our own reach; drawing only, hash unchanged). The reach is re-measured on Bots6 after the flip; the `None`-pose receives are T-239. The text below is the original scope (replaced).
- **Status:** OPEN, **lane A**. Client pose only (remote / bot bodies); the real contact, ball and timing unchanged (3:15 PM rule); hash unchanged.
- **Measured (A's re-shoot, Rigid 1, 20 bot touches):** at the drawn contact the forearm mid is median **4.1 (Receive) / 4.5 (Dive)** studs from the drawn ball; the forearms pass ≈ 1.4 / 1.8 from the server contact: the draw clock (A-195, behind-real-time draw near remote receivers), not the reach.
- **Do:** the bot / remote receive layer plans its `entryT` / tc on the **drawn** ball's clock (the same clock BallRenderer draws that ball with near that receiver), so the platform meets the ball where it is drawn.
- **Rows + Studio:** a drawn-clock row (offset 0.1 / 0.2 / 0.3 s: the platform's tc follows the drawn contact); Studio Bots 6 spectate: median forearm-to-drawn-ball at the drawn contact ≤ 1.0 stud (n ≥ 20), and the server contacts unchanged.

### T-231 — The lane pre-dive searches the spike from its contact, not before it (Q-167 / A-218)   [lane B, after T-229 part 1]
- **Status:** **ACCEPTED 7:51 PM PST Dec 6** (B 414b0e2; CI green via 953ee63): `Bot.PreDiveFromContact` FLIPPED to 1 (a correctness fix): the one-team arm (60 × set × 4, side-swapped) is bit-identical (dig 26.5 % / side-out 80.5 % both teams, every diff 0.0), 459 real preDive calls probed: 0 gained / 0 lost, so it is inert in today's play (the slow deep lanes it fixes don't come up); rows + mutant; default hash c266769b unchanged at 0 and 1. The flag's 0 branch → delete as standby work (handbook 07). Was: OPEN, **lane B**. Bot play behind a new flag; BUILT at 0 bit-identical (c266769b); the arm decides.
- **Bug (B, found in T-204):** at the take-off `BotBrain.preDive` (DiveSearch ≥ 1) runs `diveSearch(w, b, o.traj, tEnd)` on a lane path whose `t0` is the read's contact, still in the future; `diveOptions` samples from `w.now`, so the first samples are the spike extrapolated backward; on an upward-launched lane (slow / deep) the first sample is below the floor and the scan breaks: **no dive for that lane from any bot**.
- **Do:** `preDive` passes `ballFrom = o.traj.t0` (T-204's `diveOptions` argument) behind `Bot.PreDiveFromContact` (Config + TuneList 0 / 1, FLAG tag `lane:B made:T-231 decide:T-231 rule:A-187 state:BUILT`).
- **Rows:** a slow deep lane (speedPower 0.5 to (59.5, −29)) gets a dive at 1 and none at 0; flag 0 bit-identical; mutant (ballFrom ignored) → the row fails.
- **Measure:** the one-team arm vs c266769b (960 sets, side-swapped, A-187's rule: the search team's dig must not drop, receiving side-out must not fall); report lanes regaining a dive per set. Flip in the same commit only if the rule passes (new hash), else KILLED (kept) with the numbers.

### T-230 — The blue call marker draws where the set will actually go (A-215 / Q-164 item 4; follow-up to T-223)   [lane C, after A-210 + R-219]
- **Status:** **ACCEPTED 4:51 PM PST Dec 6** (C a166c4f; CI green): `SetCall.Info.point` = the setter's plan target (`callSet`; `trackCall` moves it); BotService re-fires CallSet on a re-aim; SetCallService sends `active.point` (re-aims throttled by `SetCallRules.pointDue` 0.05 studs / 0.1 s + a Heartbeat flush); client `parseActive` → `SetCall.marker` (disc under the point; before a plan, `SetCall.target`); 6 rows over 180 cells (disc = planned point ± 0.05, the set passes within 0.5), 5 / 5 mutants; hash unchanged. Studio check in A's batch. Was: OPEN, **lane C**, after A-210 + R-219. Client marker + the call payload; hash unchanged.
- **Do:** the server's call state (SetCallRules / the bot setter's `SetCall.Info`) carries the planned contact point (depth off the net + lateral, the hitbox-top height) the setter chose for the human; `SetCallController` draws the blue marker at its floor point and moves it when the setter re-aims (`BotBrain.trackCall`); a fall-back tempo moves it with the note.
- **Rows:** the marker = the planned point (± 0.05) for called Quick / Medium / High × pass quality (perfect, 3 off, out of system); a fall-back moves it; no call → no marker; the payload parses junk to nil. **Mutation:** the marker at `SetCall.target` (the old depth) → the first row fails.
- **Studio check (A's batch, then the human):** call a Medium; the blue circle sits where the ball comes down at the net, not 7 studs out.

### T-228 — A spot-locked human plays his spot's role, and the setter role moves to the bot swapped out (A-213 / Q-162; follow-up to T-224)   [lane B, after T-227]
- **Status:** **ACCEPTED 2:41 PM PST Dec 6** (B ddf0e37; CI green): pure `BotTeam.teamRoles` + `BotService.applyLockRoles` after `reconcileRoster`: a spot-locked human plays `AutoPositions.spotRole(spot)`; when the swap puts him in the setter's slot, the Mate in his old slot sets (next bot back if a human holds it); SpotLockRoles.spec 5 rows (6 spots × 6 rotations, a second human, no lock identical, captured 6v6 worlds: offered 24 × as his lock's option, 0 wrong), mutant caught 6 / 6; hash c266769b unchanged. Was: OPEN, **lane B**, after T-223. **Unblocked 2:10 PM PST Dec 6:** C's `AutoPositions.spotRole(spot)` landed (2e4ce93; reviewed, clean): picker spots 1 / 4 → `"outside"`, 2 / 5 → `"middle"`, 3 / 6 → `"opposite"` (the team's left as it faces the net = the spot table's smallest r), never `"setter"`, `nil` for no lock / junk (pass the `NetSpotLock` attribute straight in; nil → the slot's lineup role). Its names are `BotTeam.LINEUP`'s, so `attackOption(role, real)` reads it as is (front = that option, back-row outside = pipe). Hash **c266769b** expected unchanged (the sim locks nobody; was 66d7af2e).
- **Do:** in `BotTeam.roleFor` / `attackOption` (or the one place the team reads a member's role), a human with `NetSpotLock` reads `AutoPositions.spotRole(spot)` (outside / middle / opposite by column); when his swapped-in slot is the setter's, the setter role goes to the bot that took his old slot for that rotation. Exactly one setter per team; never the locked human.
- **Rows:** 6 rotations × 6 spots: his role = his spot's role every rotation; one setter per team, a bot; the bots' setter offers him as that attack option (an outside lock gets outside sets); no lock → identical plans. **Mutation:** the setter not moved → the one-setter row fails.
- **Studio check (A's batch, then the human):** lock yourself on 1 (front-left), Bots 6, play six rotations: you are set as the outside every rotation you're front row, never asked to set.

### T-227 — The full receive fitted to the human's measurement: level, from our baseline, lands 2 behind their 10-ft line in 2.36 s; the arc scales with power only (human, 9:21 AM PST Dec 6)   [lane B, in the T-222 + T-225 commit or right after]
- **Status:** **ACCEPTED 1:31 PM PST Dec 6** (B 96e85e5; CI green): model unchanged (apex by charge × power only); fitted by `tools/receive_fit`: **LongDistance 52.9 → 83.333** (level, exact), **ShortDistance 16.3 → 18.3** (straight down, exact), **ArcHeight 16 → 40.598** (one apex for the mean 2.405 s: 2.36 + 0.045 / 2.45 − 0.045); ReceiveFit 6 rows, 3 / 3 mutants; `tests/ReceivePre227` pins the old scenes; **new default hash a4e2d0ef** (was 66d7af2e); phase standard report-only: side-out −5.1, first-ball side-out −11.5, kill −3.4, dig +4.9, 0 invariant fails. Was: OPEN, **lane B**, with the human-tuning batch (T-222 + T-225). Gameplay: every receive / dig pass; `default_hash` re-pinned; phase standard report.
- **The human's words (verbatim):** 9:27 AM: "a full power receive from our baseline which was taken on the ground lands at the same spot as a full power jump set but it takes 2.36 seconds to land also looking straight"; 9:28 AM (asked whether short passes rise as high): "its in proportion to the power for example a tap receive wont go nearly as far or high it should scale with power. the position you are receivng to wont affect anything".
- **The fit:** a charge-1, power-1 receive from a standing pass at our baseline (contact x = −halfLength, the forearm contact height of the receive rows), camera pitch 0, lands (ball centre at `floorContactY`) at x = +halfLength / 3 + 2 (22.3 past the net; T-225's (A) spot) at **2.36 s**. The receive model already splits these: `Receive.LongDistance` (level-pitch distance) 52.9 → **≈ 83.3** and `Receive.ArcHeight` (full-charge apex above the contact) 16 → **≈ 39** (Architect's port, contact 2.5–3.5 `[I]`; compute both with `BallSim` in a row and write them). The arc keeps scaling with charge × power only (`receiveApex`: `ArcAtZeroCharge`, `MinApex` unchanged), never with the aim: that is today's rule and the human's answer. `Receive.ShortDistance` 16.3 (pitched fully up / down) unchanged `[assumption: no measurement; newer information can replace it]`; `DistanceAtZeroCharge` 0.4 unchanged.
- **9:33 AM PST Dec 6 — second measurement (human, verbatim): "i think we might have cracked the physics, looking straight down and receiving at full power on our baseline makes the ball land exactly  back middle on our side of the court in 2.45  seconds".** Our back middle = `Match.Spots[6]` on our side, x = −0.7 × halfLength: **18.3 studs** forward of the baseline contact. Fit `[I]`: the level pass leaves with vertical speed ≈ 84 and the straight-down pass ≈ 88 (≈ 4 %, a hand-timing-sized gap), horizontal 50 vs 11. So today's receive model holds (apex by power only, distance by pitch) with new numbers: **`Receive.ShortDistance` 16.3 → ≈ 18.3** (|pitch| 90, so straight up = straight down `[assumption]`), **`Receive.LongDistance` ≈ 83.3**, and **one `Receive.ArcHeight` fitted to the mean of the two times (2.405 s)**, so each lands at its spot within 0.5 stud and its time within ± 0.06 s (2.36 / 2.45). This replaces "ShortDistance unchanged" above. Rows: both fit rows (distance ± 0.5, time ± 0.06).
- **Report (STATUS, for the human):** before / after for a full pass to the setter's spot from the back row (pitch, flight time, apex), a half-charge pass, a dig (Dive feel unchanged: say so), and the bots' pass → set timing (do bots still reach their set contacts: fall-back count).
- **Rows:** the fit row (22.3 ± 0.5 past the net at 2.36 ± 0.02 s); apex ∝ charge × power (a half-charge apex = lerp row); the pitch doesn't change the apex; bots' receive aiming reads Tune (no literals). **Mutation:** ArcHeight back to 16 → the fit row's time fails.
- **Measure:** `default_hash` (moves); 60 × set phase standard vs the previous hash, report only.
- **Studio check (A's batch, then the human):** from our baseline, standing, full receive looking level → lands 2 behind their 10-ft line, printed flight ≈ 2.36 s; a tap receive goes much shorter and lower.

### T-226 — Spike physics fitted to the human's measurement: a level full spike from our baseline reaches 4 studs behind their baseline in 0.83 s (human, 9:02 AM PST Dec 6)   [lane C, after T-221; moved from B 9:21 AM (uptime)]
- **Status:** **ACCEPTED 2:16 PM PST Dec 6** (C 9404834; CI green): fitted from a full jump's apex hand (y 19.0) on our baseline by `tools/spike_ball_fit`: **Drag 0.65 → 0.2398, Spin 0.45 → −0.0409** (gravity × 0.959; Spin 0 would miss 5.24 s by 0.29 s), **MaxSpeed 140 → 194.13**; level → 4 behind their baseline in 0.830 s, straight up 5.240 s; 5 rows, 3 / 3 mutants; 26 old-spike scene rows pinned (`tests/SpikePre226`); the editor's Spike Drop slider removed; **new default hash c266769b**; phase standard report-only: **kill +22.6, dig −20.0, side-out +14.0**, 0 invariant fails. Was: **ACCEPTED 2:10 PM PST Dec 6** (C 9404834; CI green): contact = the full jump's apex hand y 19.0 (stated); **Drag 0.65 → 0.2398, Spin 0.45 → −0.0409, MaxSpeed 140 → 194.13** (Architect re-solved it in Python from the closed form: level lands x 65.001 at 0.8300 s, straight up 5.2400 s); Spin-0 fit misses 5.24 by 0.29 s, so the negative Spin is used (TuneList floor −0.5 for the Spike only); SpikeBallFit 5 rows, 3 / 3 Config mutants; 26 old-scene rows pinned via `tests/SpikePre226` (re-finding them on the live ball = **T-229**); the Spike Drop slider removed (a slider scales a positive default); **new default hash c266769b** (on T-227's a4e2d0ef); phase standard report-only, stopped look 2: **kill 36.8 → 59.5 %, dig 53.7 → 33.7 %, side-out 63.8 → 77.8 %**, rallies 9.7 → 6.0 touches, 0 invariant fails (asked the human: pick `spike-fit-defence`). R-221 (minor): the public impact-speed tiers still assume a 140 spike. Studio check owed (A's batch). Was: OPEN, **lane C** (moved from B at 9:28 AM: B holds T-222 + T-225 + T-227 + T-223), its own commit **after B's T-222 + T-225 commit lands** (rebase onto its hash, then re-pin). Gameplay: moves every spike, jump serve and the Stillpoint map; `default_hash` re-pinned; phase standard report.
- **The human's words (verbatim):** 8:59 AM: "a full power spike looking straight from baseline should land about 4 studs from the other courts base line"; 9:02 AM: "first of all i said 4 studs behind their baseline so ouitside of the court. second of all idk if its speed or travel distance, because i jut checked the ball from our baseline lookign straight with full power spike should take 0.83 seconds to reach 4 studs behind their baseline outside of court".
- **9:22 AM PST Dec 6 (human):** "these were taken at max jump height": the spike contact is the full-charge jump's (as the fit already assumes); use the measured apex contact, not 17–19 as a range.
- **The fit:** a charge-1 spike from a full-charge jump at our baseline (contact x = −`Court.halfLength`, y = the jump's contact height: `BotBrain.fullHitY` or the measured spike contact of the T-155 rows; say which), aimed level (camera pitch 0) straight down the court, reaches the floor (`BallSim.floorContactY`) at **x = +halfLength + 4 (126 studs from the contact) at 0.83 s real time**. Two numbers fix two parameters: the fall time fixes the vertical pull (`BallFeel.Spike.Spin`), the distance fixes `Spike.MaxSpeed`. ~~Keep `BallFeel.Spike.Drag` 0.65~~ (replaced 9:48 AM: drag is fitted, see below). Architect's estimate (Python port, contact 17–19): **Spin 0.45 → ≈ 0.0–0.05, MaxSpeed 140 → ≈ 223** `[I]`; with drag 0.3 it would be Spin ≈ −0.1…0, MaxSpeed ≈ 198. Compute it with `BallSim` in a row and write those numbers. `Spike.MinSpeed` 60 unchanged.
- **9:33 AM PST Dec 6 — second spike timing (human, verbatim): "it takes 5.24 seconds looking straight up" (then "full jump": a full-charge jump, full power).** With the drag kept at 0.65 the fit predicts 4.7–4.9 s, so **the drag is a fitted value too** (newer information wins; replaces "keep drag 0.65"). Three numbers, two timings + the contact height: fit `BallFeel.Spike.Drag`, `BallFeel.Spike.Spin` and `Spike.MaxSpeed` so that **(1)** level from our baseline → 126 studs at 0.83 s and **(2)** straight up → back at the floor in 5.24 s, both from the **measured** full-jump contact height (`fullHitY`'s spike hand; state it). Architect's port `[I]`: contact 18 → drag ≈ 0.4, spin ≈ −0.06, speed ≈ 205; contact 19 → drag ≈ 0.25, spin ≈ −0.04, speed ≈ 195. The spin comes out slightly **negative** (a little lighter than plain gravity); allow it (Config comment says so) or, if the fit with spin clamped at 0 misses either timing by > 0.08 s, report both and use the exact one. Note in STATUS how close the fit is to the plain ball (`Ball.Drag` 0.2, spin 0): at contact 19 that gives 5.32 s vs 5.24. Row (2): 5.24 ± 0.05 s, x / z unchanged.
- **Report (STATUS, for the human):** before / after for (a) the baseline level spike (distance, flight time), (b) a front-row spike at the net aimed at the 10-ft line and at the deep corner (flight time, speed at the floor), (c) a jump serve from the baseline (its landing at the same look); a feint and a block are untouched (their own BallFeel).
- **Rows:** the fit row (126 ± 0.5 studs at 0.83 ± 0.01 s); every spike row reads Config (no literals); Stillpoint map rows still pass (the map reads the same feel); `buildSpikeTo` "too_far" / "net" refusals re-checked. **Mutation:** Spin back to 0.45 → the fit row's time fails.
- **Measure:** `default_hash` (moves); 60 × set phase standard vs the T-222 + T-225 hash, report only (a human pick): kill %, dig %, side-out, serve ace / error.
- **Studio check (A's batch, then the human):** from our baseline, full spike looking level → lands ≈ 4 behind their baseline, printed flight time ≈ 0.83 s.

### T-224 — Lock a player to a court spot (a clickable 1–6 court), not a role; a locked player stays on that spot every rally (human, 8:55 AM PST Dec 6)   [lane C, after T-221]
- **Status:** **ACCEPTED 12:33 PM PST Dec 6** (C d855ab0; CI green): the People tab's role-lock line is a court picker like his sketch ("net" over 1 2 3, 4 5 6, None; 6 = the serving spot, tooltip); `RoleRules.SPOT_TO_REAL` {4, 3, 2, 5, 6, 1}; OwnerCommand `spotlock` + `NetSpotLock` (owner-only; one present player per spot: client toast + server `spot_taken`); `AutoPositions.assign` swaps the locked player into the slot on his spot every rotation; role lock (+ libero) removed (nothing else read it); 8 rows, 3 / 3 mutants; hash 66d7af2e unchanged. **Q-162 → A-213 → T-228** (his role = his spot's, the setter moves to the swapped-out bot). Studio check in A's batch. Was: OPEN, **lane C**, after T-221 (human items first). Owner menu + auto positions; bots' play unchanged when nobody is locked (`default_hash` 0cb276b9 expected unchanged: the sim locks nobody).
- **The human's words (8:55 AM PST Dec 6, verbatim, via master prompt, with a drawing):** "i locked myself as outside hitter but still became back row, instead of making the locking positions make them numbers on a court likie this image attached to the chat that i can click. Another thing, when calling a set i called a quick and the ball went over the not before it reached the blue circle on the floor, fix that also the height of the ball should always be at the top of my hitbox. also this is the new setting hitbox Set.BoxSize.Depth = 4.4 -- was 3 / Set.BoxSize.Height = 4.9 -- was 3.2 / Set.BoxUp = 2.3 -- was 1.6 / finally up the power of a set a full powered set looking straight from the baseline should go over the net and hit the 10 foot line of the other side"
- **His drawing and picks (AskUserQuestion, 8:57 AM):** a court rectangle with **1 2 3** on the top row and **4 5 6** on the bottom row. Top row = **front row at the net** (left / middle / right as the team faces the net); bottom = back row (left / middle / right). "Stay there always": a locked player lines up on that spot **every rally**; the bots rotate around him.
- **Why the old lock did that (read at 8:55):** T-132's role lock (`RoleRules.LockRole` OH / S / MB / OPP / L, `NetRoleLock`) locks the role *family*, and an outside hitter in a 5-1 rotates through the back row half the time, so it worked as built, not as he means.
- **Do:**
  1. **UI:** in the owner window's People tab, replace the per-player role-lock control with a small court picker drawn like his image (a rectangle, 3 × 2 numbered buttons, top row labelled "net"), plus "none". Our labels map to the real rotation spots (`Config.Match.Spots`): **1 = front-left (real 4), 2 = front-middle (real 3), 3 = front-right (real 2), 4 = back-left (real 5), 5 = back-middle (real 6), 6 = back-right (real 1)**. Show his numbers, not the real ones. One player per spot per team (a second lock on the same spot is refused with a toast).
  2. **Server:** a new `NetSpotLock` attribute (owner-only command, same path and refusals as the role lock; `owner_only`, rate). `AutoPositions`: before every serve, a locked player is placed on his spot; the teammate the rotation would have put there takes the locked player's rotation spot (a swap, so six spots stay filled and the lineup order is otherwise unchanged). Rotation on side-out continues for everyone else.
  3. **Serving:** the server is whoever stands on real spot 1 (his 6). If he locks 6 he serves every time his team serves; any other lock never serves (the swap puts a bot there). Say so in a tooltip on 6.
  4. **Roles:** the old role lock is removed from the UI; keep `RoleRules` / `NetRoleLock` code only if something else reads it (say what in STATUS), else delete it in the same commit with its rows. The libero rule (a libero replaces the back-row middle) skips a spot-locked player.
  5. Bots' role logic (`BotTeam.attackOption` by role) keeps reading the role the lineup gives each slot; a human locked front-left is the outside's attack option for the bots' setter.
- **Rows:** `AutoPositions` (pure): lock on each of the six spots × 6 rotations → he is on his spot every rotation, six distinct spots filled, the others' order kept; serving with a lock on 6 → he serves; a lock on 1 → never serves; two locks on one team on different spots both hold; the same spot twice → refused; no lock → identical to today. OwnerMenuModel row for the label ↔ real spot map. **Mutants:** no swap (two players on one spot) → the distinct-spots row fails; the label map reversed → the map row fails.
- **Studio check (A's batch, then the human):** lock yourself on 1 (front-left), play 6 rotations in Bots 6: you start front-left every rally; lock 6 and you serve each time your team serves.
- **Hash:** unchanged (nobody locked in the sim).

### T-225 — Human tuning: the new set hitbox, and a stronger full set (45° from the baseline lands on their back middle) (human, 8:55 AM PST Dec 6)   [lane B, in the T-222 commit]
- **Status:** **ACCEPTED 11:46 AM PST Dec 6** (B 7812585, with T-222; CI green): set box Depth 4.4 / Height 4.9 / BoxUp 2.3 (Set.Radius 2.45); the lift model (`TouchMath.setLaunchPitch` / `setLookPitch` / `setFullSpeed`) fitted by `tools/set_fit` to his timed sets: **Lift 21.55°, MaxSpeedLevel 86.24** exact to (A); **MaxSpeed 63.5 → 94.94** by least squares on (B) (lands 42.62 of 42.70, 2.17 s vs 2.07) + (C) (2.663 s vs 2.61); `setLaunchFor` hands the bots the inverted look; SetLift 9 rows, 4 / 4 mutants; pre-T-225 scenes pinned via `tests/SetT155`; **new default hash 66d7af2e** (was 0cb276b9); phase standard report-only: side-out +1.6, kill +1.4, dig −1.2, 0 invariant fails. Was: OPEN, **lane B**, in the same commit as T-222 (one human-tuning commit, one hash re-pin). Gameplay: moves the sim (bots set with the box and the speeds).
- **The human's words:** as T-224's quote (the set box and set power parts), plus his pick at 9:00 AM (verbatim): "a full power 45 degree set should land directly back middle from baseline" (and "keep the physics the same but adjust set power as a whole").
- **9:07 AM PST Dec 6 — item 2 ON HOLD (released 9:15, see below) (the human's new measurement conflicts with his 45° pick):** human (verbatim): "and a full power set from our baseline looking straight should reach 2 studs behind their ten foot line in 1.37 seconds". With our Set physics a **level** look can only fly ≈ 0.5 s, so 1.37 s to 83.3 studs (61 + 20.3 + 2) needs the set to leave **≈ 28° above the look at ≈ 91 studs/s** (Architect's port `[I]`). That breaks the 45° pick: a constant 28° lift sends a 45° look at 73° (lands ≈ 46 studs out, 2.5 s), and with no lift 45° at 91 lands ≈ 89 (28 past the net, not the back middle at 42.7); no speed near 91 reaches 103.7 at any angle. The Architect asked the human for a timed 45° full set (landing + seconds) to fit a look → launch-pitch mapping. It also touches GDD 3.5's "no hard coded angles" (Nov 28). **Do item 1 (the box) and T-222 now; leave `Set.MaxSpeed` and the launch direction until the answer is here.**
- **9:13 AM PST Dec 6 — item 2 RELEASED, replaced by this fit (supersedes item 2 below).** The human (verbatim): "yes it is true that when setting the ball doesnt go completely straight it does rise a little but by how much i dont know also. a full power set from our baseline at 45 degrees  takes 2.07 seconds to land and lands at perfectly back middle on the other side of the court". Two timed full sets from our baseline (contact x = −halfLength, the standing set contact height), ball physics unchanged (`Ball.Gravity`, `Ball.Drag`, `TimeScale`, `BallFeel.Set`):
  - **(A) camera pitch 0:** lands 2 studs behind their 10-ft line (x = +halfLength / 3 + 2 = 22.3 past the net) at **1.37 s**;
  - **(B) camera pitch 45°:** lands on their back middle (`Match.Spots[6]`, x = 0.7 × halfLength = 42.7 past the net, Z 0) at **2.07 s**.
  - Each (distance, time) fixes a launch speed and a launch angle. Architect's port `[I]`: **(A) ≈ 28° launch at ≈ 91 studs/s; (B) ≈ 45° launch at ≈ 99 studs/s** (contact 6.5–7.5; ±1 stud on "back middle" moves (B) by < 1 studs/s, < 0.5°).
  - **Model (new, `TouchMath.setLaunchDirection` / the set speed):** launch pitch = look pitch + `Set.Lift` × fade, fade = clamp(1 − look / `Set.LiftFade`, 0, 1) for look ≥ 0, 1 for look < 0; full-power speed = lerp(`Set.MaxSpeedLevel`, `Set.MaxSpeed`, 1 − fade) (charge still lerps from `Set.MinSpeed`, unchanged, to that). Config: `Set.Lift` ≈ 28, `Set.LiftFade` 45, `Set.MaxSpeedLevel` ≈ 91, `Set.MaxSpeed` ≈ 99, in TuneList "Set". The yaw and the R back set mirror as today; a look straight up (90°) still goes straight up (fade 0).
  - **Bots:** `TouchMath.setLaunchFor` must return the **look** that produces the solved launch (invert the pitch map; it is monotonic) and check the speed against the full-power speed at that launch, so a bot's set path is the same path it planned (row: for every bot set in a 60-match record, the built set = the planned launch to 1e-6).
  - **Rows:** (A) and (B) land within 0.5 stud of their spots at their times ± 0.02 s; the map is monotonic and continuous at 0 and 45; look 90 → launch 90; the R mirror; `setLaunchFor` round-trip for a grid of launches; the tap row (straight up) unchanged. **Mutants:** `Lift` 0 → (A) fails; no inverse in `setLaunchFor` → the round-trip row fails.
  - **9:17 AM PST Dec 6 correction (human, verbatim: "oh i shouldve also stated these were taken at max jump height"):** both timed sets were **jump sets at the max jump height**, not standing. Use the set contact at the apex of a full-charge jump (the root's apex + the set box centre: state the number). Architect's refit `[I]` at contact 16–19: **(A) ≈ 22° launch at ≈ 86 studs/s; (B) ≈ 42° at ≈ 94**. Fit **(A) exactly** (`Set.Lift`, `Set.MaxSpeedLevel`); keep the fade reaching 0 at `LiftFade` 45 (a 45° look launches at 45°) and fit `Set.MaxSpeed` to (B)'s **distance**; the flight time then reads ≈ 2.17 s vs his 2.07 (a hand-timing-sized gap): print it and assert (B) within 0.15 s. This replaces the 28° / 91 / 99 numbers above (newer information wins).
  - **9:27 AM PST Dec 6 — third set timing (human, verbatim): "a full power set standing on the ground looking straight up takes 2.61 seconds to hit the ground".** A check of the model, and it passes: a 90° look launches at 90° (no lift above 45°), and the 45° fit's ≈ 94 studs/s gives ≈ 2.64–2.67 s from a standing set contact (5.3–7.5); 2.61 needs ≈ 92 `[I]`. Fit `Set.MaxSpeed` (the ≥ 45° full power) to **both** the 45° jump set's distance and this time (least squares on the two errors, each normalised by its tolerance: 0.5 stud, 0.05 s); expected ≈ 93. Row: straight up from a standing contact lands back at the floor in 2.61 ± 0.06 s, with x / z unchanged (a vertical set stays vertical: the R mirror and yaw don't add drift).
  - GDD 3.5 updated (the Nov 28 "no hard coded angles" line now carries the human's 9:15 AM correction).
- **Do:**
  1. Set hitbox, his editor values verbatim: `Set.BoxSize.Depth` 3 → **4.4**, `Set.BoxSize.Height` 3.2 → **4.9**, `Set.BoxUp` 1.6 → **2.3** (Width, Forward, Side unchanged). Comments: "human 8:55 AM Dec 6 (hitbox editor)".
  2. `Set.MaxSpeed` 63.5 → the value where a **charge-1 set from a standing setter on our baseline** (contact x = −`Court.halfLength`, y = the standing set contact height the T-155 rows use), aimed straight down the court at **camera pitch 45°**, lands (ball centre at `BallSim.floorContactY`) on the opponent's **back-middle spot** (`Match.Spots[6]`: x = 0.7 × halfLength past the net, Z 0). Ball physics unchanged (gravity, drag, `TimeScale`, `BallFeel.Set`). Estimate ≈ 99 studs/s (× 1.56) `[I]`: the Architect's Python port of the linear-drag path; compute it with `BallSim` in a row and write that number. `Set.MinSpeed` 33.4 (the tap) unchanged `[assumption: the human said "full powered"; he can veto]`.
  3. GDD 3.5 is updated by the Architect.
- **Rows:** the 45° baseline row lands within 0.5 stud of the back-middle spot; the tap row (straight up rises ≈ 1.3 × character height) unchanged; the set box rows read Config (no literals); `setLaunchFor`'s upper bound follows MaxSpeed. **Mutation:** MaxSpeed back to 63.5 → the 45° row fails.
- **Measure:** `default_hash` (it will move: the bots' set box and speed bound); the 60 × set phase standard vs 0cb276b9, report only (a human pick, not a decision rule); note any change in the set fall-back count.
- **Studio check (A's batch, then the human):** from the baseline, full set at 45° lands on their back middle; the set box drawn matches the editor's.

### T-223 — Bots set a human hitter tight to the net (never over), so a forward jump meets the ball in front of the hand (human, 8:40 AM PST Dec 6)   [lane B, after T-222]
- **2:18 AM PST Dec 7: "never over" replaced by T-238** (human: the set only has to reach his spot; over after it is a hitter error, every tempo). The tight depth and the top-of-hitbox height stay.
- **Status:** **ACCEPTED 2:16 PM PST Dec 6** (B a3a8397; CI green): `SetCall.HumanNetDistance` 1.2375 (the clearance floor), `BotBrain.humanHitY` 22.55 (the spike hitbox top − (r + 0.3)); `setGoesOver` guard; `humanSet` steps D + 0.5 toward the old depth, then the next tempo; wired for human hitters only (callSet / trackCall / chooseSet / the fall-back). **Called-Quick repro: 40 of 95 called Quicks went over (a line drive still moving 7.6 studs/s toward the net), 0 now.** In-system depths used 2.2–3.2 (was 7). 12 rows, 2 / 2 mutants; hash a4e2d0ef unchanged (no human in the sim). Q-164 → A-215 → T-230 (the marker). Was: OPEN, **lane B**, after T-222. Gameplay change for sets **to human hitters only**; bot hitters unchanged (`default_hash` 0cb276b9 expected unchanged: no human in the sim; state it).
- **The human's words (8:40 AM PST Dec 6, verbatim, via master prompt):** "also instead of making the set perfectly to the spot have the bots make it on the net not so much that its over but so that when i jump forward intothe net to spike the ball isnt behind me"
- **Today (read at 8:40):** every set aims the ball at the full spike hand height (`BotBrain.tempoTarget` → `fullHitY`) over `BotTeam.attackPoint` / `SetCall.target`: `Formations.PinNetDistance` **7** studs off the net (Medium / High, outside / opposite) or `MiddleNetDistance` 4 (Quick). Human hitters get it through `chooseSet` (uncalled: `mine` includes the human; `attackPoint`) and `BotBrain.callSet` / `trackCall` (called: `SetCall.target`). The spike hitbox is a sphere at root + `HandUp` + facing × `Spike.HandForward` 1 (`TouchMath.spikeHand`); the root (2 × 2 × 1) is the one part the NetWall stops, so a player against the net hits ≈ 1.5 studs off the net plane: a forward running jump carries him past a ball 7 studs out. PinNetDistance went 4 → 7 because pin sets closer drifted over outside the antenna (T-083's comment): the "never over" check below is the guard.
- **Added 8:58 AM PST Dec 6 (human, same message as T-224):** (a) "when calling a set i called a quick and the ball went over the not before it reached the blue circle on the floor, fix that": reproduce a called **Quick** whose path crosses the net before reaching the call marker (`SetCall.target`, the blue floor circle; Quick = `MiddleNetDistance` 4) from the recordings / a row (pass quality, caller lateral, the fall-back taken), name the cause in STATUS and fix it; the never-over check (item 3) is the guard for every human hitter's set, called or not. (b) "the height of the ball should always be at the top of my hitbox": the arrival height for a human hitter is **the top of his spike hitbox at the peak of a full-charge jump**: `fullHitY + Spike.HitboxRadius × hitboxMult − (ball radius + 0.3)`, so the ball centre is just inside the sphere's top `[assumption: "my hitbox" = the spike sphere, since he is the hitter]`; D (item 1) is measured at that height. Rows: every human-hitter cell arrives at that height ± 0.05.
- **Do:**
  1. New `Config.SetCall.HumanNetDistance` (TuneList "Set", Tune-able live) = **D**: the spike-hand centre's distance off the net plane with the root flush against the NetWall facing the net (`TouchMath.spikeHand` at `fullHitY`; the NetWall's own half-thickness included), floored at `Ball.Diameter / 2 + 0.3`. Compute it in a row and write the number into Config with that row's name in the comment (expected ≈ 1.5–2 `[I]`).
  2. When the set's hitter is a human (`h.human`), the target depth is D for every tempo (called or chosen; the caller's lateral clamp unchanged). Bot hitters keep `attackPoint` / `SetCall.depth` exactly.
  3. **Never over:** for a human hitter's set, the untouched planned path must not cross the net plane (X = 0, ball centre ± radius) above the tape before it falls below the tape top, and must stay inside the antennas laterally. If a tempo's path at D breaks that, try D + 0.5 steps up to the old depth, then the next tempo in `SetCall.order`; report which. Say in STATUS how often each happens on the grid below.
- **Rows (`tests/SetCall.spec` / `BotBrain` set rows):** the D row (spike hand against the wall → D, the floor); a human hitter's set reaches the hitbox-top height (added 8:58) at D (± 0.05) for Quick / Medium / High × laterals (pins, middle, the caller clamp at ± the pin line) × pass quality (perfect, 3 studs off, out of system); the never-over check on every cell (no crossing); a bot hitter's set bit-identical to before (same target / launch); `default_hash` unchanged. **Mutants:** the human branch off → the D rows fail; the never-over check dropped → a crossing cell fails (build the grid so at least one cell would cross at D without it, or say why none can).
- **Studio check (A's next batched session, then the human):** Bots 6, call Medium as the outside, run in and jump toward the net: the ball is in front of the spike hand at the peak (hitbox visuals on: the ball inside the red sphere); same uncalled; a Quick as the middle. No set crosses the net untouched in 10 tries each.
- **Classes:** K (one rule for the human's contact geometry: D comes from `spikeHand` + the NetWall, not a typed number), D (fall-back paths).

### T-222 — Stamina recharges 15 % faster (human, 8:34 AM PST Dec 6)   [lane B: right after the CommitMatch 2 flip commit]
- **Status:** **ACCEPTED 11:46 AM PST Dec 6** (B 7812585, with T-225; CI green): `Stamina.RegenPerSecond` 6.1 → 7.015, `RechargePerSecond` 30 → 34.5; StaminaRate rows; new default hash 66d7af2e. Was: OPEN, **lane B**, right after the CommitMatch 2 re-run's result / flip commit (don't change Config under a running sweep). Gameplay number: moves the sim if bots spend stamina; `default_hash` measured and re-pinned in the same commit.
- **The human's words (8:34 AM PST Dec 6, verbatim):** "make the stamina recharge 15 percent faster aswell"
- **Do:** `Config.Stamina.RegenPerSecond` 6.1 → **7.015** (× 1.15; empty → full in ≈ 14.3 s after the 0.3 s delay, was 16.4) and `Config.Stamina.RechargePerSecond` (holding V) 30 → **34.5** (× 1.15). `RegenDelay` 0.3 unchanged (the human asked for the rate). Update both comments ("human 8:34 AM Dec 6: +15 %, was 6.1 / 30") and the TuneList steps if they key off the default. The GDD 3.2 line is already updated (Architect).
- **Rows:** every Stamina spec that asserts a time-to-full or a regen amount moves with the constant (assert through `Config`, not literals, where you touch them); the client prediction (`Stamina.predict*`) and the server tick use the same tuned config (`Stamina.tunedConfig`), so a row that client = server after 5 s of idle and of V-hold at the new rates. **Mutation:** a literal 6.1 left in either path → that row fails.
- **Measure:** `default_hash` (state whether 5afd20dc moves: do bots spend / regen stamina in MatchSim?); if it moves, the 60 × set phase standard vs 5afd20dc, report only (a human pick, not a decision rule).

### T-220 — A dive with two direction keys held goes diagonal; with two opposite keys, the newest one wins (human, 8:22 AM PST Dec 6)   [lane C, after T-219]
- **Status:** **ACCEPTED 10:33 AM PST Dec 6** (C be8c674; CI green): pure `DiveMath.keyDirection(held, look)` (per axis one key / the later press wins / equal drops; flat camera look + right; unit; nil when none or no finite look); `InputController` times `Actions.MoveBindings` presses (key-up, `releaseAll` and `CharacterAdded` clear) via `MoveKeysHeld()`; the dive reads keys → `MoveDirection` → facing, keys ignored under the test input lock; Dive.spec 5 rows, 3 / 3 mutants; hash unchanged (0cb276b9 in the file; the message's "5afd20dc" predates its rebase). Studio check in A's batch. Was: OPEN, **lane C**, right after T-219 (same client area as R-217: `CharacterController`). Player input only: the server already takes any valid `diveDir` (`PlayerStateService` ≈ 301, `DiveMath.validDirection`); bots don't use keys; hash unchanged.
- **The human's words (8:22 AM PST Dec 6, verbatim):** "also make it so when i dive if im holding two directional keys lke a and w it goes diagonal in that direction if its two opposite keys like a and d just make it go to whichever one was pressed newest"
- **Today (read at 8:22):** `CharacterController` ≈ 396: `diveDir = DiveMath.direction(h.MoveDirection, root.CFrame.LookVector)`. `MoveDirection` is Roblox's summed control vector: **A + D (or W + S) sums to zero, so the dive falls back to the facing**, not to either key. W + A should already be diagonal through `MoveDirection`, but the human sees otherwise; the key-based direction below makes both cases deterministic whatever `MoveDirection` reads on the press frame (a buffered dive, the sprint, the stance's slowed walk).
- **Do:**
  1. Pure `DiveMath.keyDirection(held: { Forward: number?, Backward: number?, Left: number?, Right: number? }, look: Vector3): Vector3?`: each value is the key's press time (nil = up). Per axis: one key held → that key; both opposite keys held → **the later press time wins**; equal times → no move on that axis. Forward / back along the flat camera look, left / right along its flat right; the sum is normalised (W + A is exactly 45° between forward and left, unit length). Nothing held, or the two axes cancel to nothing → nil.
  2. Track the press times for `Actions.MoveBindings` (W / A / S / D; follow the binding table, not literals) from `UserInputService.InputBegan` / `InputEnded` (game-processed presses and chat typing ignored, `ChatFocus`; a release clears the time; character respawn and focus loss (`WindowFocusReleased`) clear all four). Use the same clock for all four (os.clock is fine: only the order matters).
  3. The dive reads `DiveMath.direction(keyDir or h.MoveDirection, root.CFrame.LookVector)`: the keys first, then `MoveDirection` (gamepad, the autopilot, the harness's `Humanoid:Move`), then the facing. `look` = the camera's flat look (`CameraController:GetLook()`; with shift lock off too, as Roblox's own movement is camera-relative). A buffered dive (`diveQueuedUntil`) reads the keys at the dive's actual start, as it reads `MoveDirection` today.
  4. **The test input lock (T-107, the human's rule "if my player is being used for tests make sure none of my inputs can interfere"):** while `InputController:IsInputLocked()`, the keys are ignored (keyDir nil) so the harness's `Move` direction decides.
  5. Only the dive changes. Walking with A + D held still stands still (Roblox's control module); say so in the header comment.
- **Rows (`tests/DiveMath.spec`):** W + A → unit, 45° between forward and left; A then D → right; D then A → left; W + S (S newer) + A → back-left diagonal, unit; equal press times on one axis → that axis drops out; none → nil; a released key → the other key alone; look rotated 90° → the result rotates with it; NaN look → falls through to nil (direction then takes `MoveDirection` / facing). Source row: the dive's `DiveMath.direction` call takes `keyDirection` first, and the input-lock check is there. **Mutants:** older-wins on opposite keys → the A-then-D row fails; no normalise → the unit-length row fails; drop the lock check → the source row fails.
- **Studio check (A's next batched session, or the human):** hold W + A, press Q → a diagonal dive (print the dive start dir); hold A, then D, press Q → right; hold D, then A → left; with the test lock on, the harness's direction wins over held keys.
- **Hash:** unchanged (player input only); `default_hash` measured.

### T-219 — The camera passes through bots and dummies like it passes through players (human bug, 8:20 AM PST Dec 6)   [lane C, next after R-217]
- **Status:** **ACCEPTED 9:07 AM PST Dec 6** (C 296f8da; CI green): `CollisionGroups.CAMERA_RAY` (= Characters) on the camera's `rayParams`, the player / NetHitboxes exclusion kept; ReplayCam / replay / spectator / Stillpoint cameras have no ray; the `LockMouse = false` Popper fallback still treats bots as walls (not the default; noted); NetWall.spec 2 rows, 2 / 2 mutants; hash 5afd20dc unchanged. Studio check in A's batch. Was: OPEN, **lane C**, right after R-217 (a human-reported bug, small). Client camera only; hash unchanged; no gameplay change.
- **The human's words (8:20 AM PST Dec 6, verbatim):** "another bug i found, when playing i may nto be able to collide into them but my camera can, it acts as if the bots are a wall and it makes my camera jump because of it turn on no collision for cameras aswell"
- **Cause (Architect, read at 8:20):** `CameraController.refreshRayFilter` (≈ lines 179–196) excludes only `Players:GetPlayers()`' characters and `NetHitboxes` from the obstacle ray (`Workspace:Raycast(focus, desired − focus, rayParams)`, ≈ line 325). Bot rigs (`BotService` ≈ 434) and practice dummies (`DummyService` ≈ 76) are not players' characters, so their parts (CanQuery true, group "Characters") stop the ray, and `CameraMath.pullIn` snaps the camera in front of every bot that crosses the line between the focus and the camera. Replay rigs are already CanQuery false.
- **Do:**
  1. Give the camera ray the character collision group: `rayParams.CollisionGroup = CollisionGroups.CAMERA_RAY`, a new constant in `shared/CollisionGroups` equal to `CHARACTERS` with a comment (the ray then ignores every part in "Characters", "CharacterRoots" and "NetWall", exactly like a character body, and still hits Default: the floor, the court, the stands). This covers bots, dummies, other players and any future character without a list. Keep the existing player / `NetHitboxes` exclusion as it is (harmless, and covers a character not tagged yet in its first frame).
  2. Check every other camera ray / occlusion path in the client and say in STATUS which you checked: the T-117 / spectator free camera (`ReplayCam`), the replay camera, the Stillpoint map camera, and the `LockMouse = false` fallback (Roblox's Popper camera, which ignores collision groups: say whether it still treats bots as walls there; if so, note it, as that mode isn't the default).
  3. Module header line in `CameraController` (T-219).
- **Rows:** `tests/CollisionGroups.spec` (or the existing spec for the table): `CAMERA_RAY`'s pairs in `PAIRS`: no collision with Characters, CharacterRoots, NetWall; collision with Default. A source row on `CameraController` that `rayParams.CollisionGroup` is set to `CollisionGroups.CAMERA_RAY`. **Mutation:** drop the line → the source row fails; `CAMERA_RAY` = "Default" → the pair row fails.
- **Studio check (A's next batched session, or the human):** Bots 6, stand behind a bot with the camera at the default zoom and walk so the bot crosses between you and the camera: the camera doesn't move in; a wall or the stands still pull it in.
- **Hash:** unchanged (client camera only); `default_hash` measured.

### T-218 — The Stillpoint map brakes a released, never-glided block arc (Q-152 / A-203; T-209's second cause)   [lane B]
- **Status:** **ACCEPTED 7:26 AM PST Dec 6** (B dbfd71f2; CI green; hash 5afd20dc unchanged). Was: OPEN, **lane B**, before the `Bot.CommitMatch` 2 re-run (A-201 / A-194). Small (~6 lines + the pending row). Moves the maps (so bot picks): `default_hash` measured.
- **Seen (C, T-209's probe; Q-152):** `BotDriver.glideView` returns no steer when the arc has none. A running take-off released at take-off (`air.hold` + `air.accel`, the R-117 / T-104 release) that never glides is braked to 0 at `Bot.AirAccel` (144) by `BotDriver.airCarry`, but the freeze payload carries only the stored velocity, so the map moves the root at full speed for the whole flight. Frozen inside the braking (≈ 0.15 s after a sprint take-off) the map's block box runs ahead of the body by up to v² / 2a (≈ 2 studs from 24.4 studs/s; 0.4 from 10.9). The probe: all six faces disagree (blue misses ≤ 0.05–0.1, red touches). 0 in the five Q-150 seeds.
- **Do:**
  1. In `BotDriver.glideView`, when `air.steer` is nil and `air.hold` and `air.accel` are set, read the release as the list `steerAir` would start with: `{ { at = air.hold, target = Vector3.zero } }`, through **the same loop** (so a release already past gives `{ at = 0, target = 0 }`, one not yet reached gives `at = hold − tau`). Lean stays `airLean` (0 with no glide). One code path; no special-case maths. `BotService:GetFreezeDefenders` and `MatchSim.mapDefenders` already pass `steer` through, and the client's payload reader (`StillpointMath` ~664–681) gives a steer list `accel = Bot.AirAccel`, the same constant `airCarry` brakes at (BotDriver ~98): say so in STATUS with the line numbers you checked.
  2. An arc with no release (`hold` nil) keeps returning `0, nil` (the plain motion) — a row.
- **Rows:** C's pending `BotDriver.spec` "Q-152: a released, never-glided block arc braking at the freeze…" goes live (all six faces agree, map vs check); a freeze before the release (`at = hold − tau > 0`) and after it (`at = 0`); a glided arc unchanged (the existing T-104 rows); no-release arc → nil. **Mutation:** the old `return 0, nil` → the Q-152 row fails.
- **Measure:** `default_hash` (does 5afd20dc move? the default's bots pick against these maps); then the CommitMatch 2 960-set arm runs on top of this (0 invariant fails is A-201's bar) and the A-194 flip commit follows. `match_record`'s `teamparams=` takes a **file**, not inline JSON (C's note on T-209's command).
- **Classes:** K (two models of one body: driver vs map) — the fix makes them one; A (time base: `tau` is the freeze's game time, as glideView already uses).
### T-216 — Class D exit-path lint: every piece of per-character state in a client controller is reset on respawn or says why it persists (weekly look-back Dec 6, rule L0)   [SHARED POOL item 8; tools + tests only]
- **Status:** OPEN, SHARED POOL (any lane with an empty queue; C is the natural owner). Tools / tests only; no `src` change except comments; hash unchanged; no Studio.
- **Why:** the week's most common tagged bug class is **D, exit paths: 25 of the 69 class-tagged R (Nov 29 – Dec 5)**, e.g. R-193 (a reset mid-dive kept the lunge driving), R-096 (a drag's flush lost on a mode switch), R-035 (ghost ball). Lesson L6 already asks for exit rows per state, but L0 says a repeated mistake gets an automatic check.
- **Do:**
  1. `tools/exit_lint.luau` (or a step inside `tools/check_all`): for each `src/client/Controllers/*.luau` that connects `CharacterAdded`, collect the module-level `local <name> = <literal | nil | {} | -math.huge | Vector3...>` declarations that are **assigned inside any function** (mutable state). Each must either be assigned in the character handler (`onCharacter` or whatever function `CharacterAdded:Connect` receives, followed one level into functions it calls), or in a function named `DropAll` / `reset*` that the handler calls, **or** carry a trailing `-- persists: <reason>` comment on its declaration.
  2. Run it in `check_all` (FAIL on a new hit) and in CI.
  3. First run: fix the hits by adding the reset or the `-- persists:` reason (comments only, or a reset line where the state is really per-character, each listed in STATUS with one line why). Expected `persists` examples: `serverStamina` (the server re-sends), `sentPose` / `lastPoseSend` (a send cache). Note: CharacterController's `onCharacter` already resets the dive / charge / float state (spot-check 12:15 AM Dec 6).
- **Rows (`tests/ExitLint.spec`):** a fixture controller with (a) a state assigned in a function and reset in `onCharacter` → pass; (b) the same without the reset → fail naming the variable; (c) with `-- persists: x` → pass; (d) reset in a `DropAll` the handler calls → pass; (e) a constant never assigned in a function → ignored. Mutation: drop the one-level call follow → row (d) fails.
- **Done when:** check_all runs the lint, the current tree passes, the five rows pass, and lesson L6's "Automatic check" column can name it.

### T-217 — Every new review carries its bug class, and the weekly look-back is one command (weekly look-back Dec 6)   [SHARED POOL item 9; tools + tests only]
- **Status:** OPEN, **FRONT of the SHARED POOL (weekly look-back Dec 13: L15 recurred, 18 of 51 R untagged)**, any lane; C is the natural owner, it wrote `coord_lint` and `iter_report`. Tools / tests only; hash unchanged; no Studio.
- **Why:** 51 of the week's 120 R headers (R-090 … R-209) name no class A–L, so the look-back can't count them by class; the numbers this week took a hand-written script. Next look-back is Sunday Dec 13.
- **Do:**
  1. `tools/coord_lint.py`: a **new** `### R-###` header in `coord/architect/REVIEWS.md` (an ID not present in HEAD) must contain `class ` followed by one or more of `A`–`L` (separated by ` / `, `,` or `+`) or a quoted name (`class "sim ≠ game"`). Old headers are exempt. The message names the ID and the expected form.
  2. `tools/weekly_lookback.py --since <ISO> --until <ISO>` (Python, stdlib + `gh api` like `idle_gate`): prints (a) R issued in the window (from STATE's "Next review ID" at both ends, read with `git show <rev>:coord/architect/STATE.md`), by severity, by class (header `class …`) and by lane (`lane X` / `Coder X` in the section); (b) red-main stretches from the CI workflow's runs on `main` (failure → next success, minutes, the failing head's subject); (c) tasks named by two or more R headers; (d) claim → first delivery commit hours (median, p25, p75, per lane: a `claim…` commit naming `T-/R-/A-###`, then the first non-claim, non-architect commit whose subject starts with that ID). Output is a Markdown block ready to paste.
- **Rows:** `tests/test_coord_lint.py` (or the existing coord_lint fixture): a new untagged R → fail; tagged `class D` / `class "one model"` → pass; an old untagged R → pass. `weekly_lookback`: a fixture git log + a fixture runs JSON → the pinned block (one red stretch of 20 min; one task with two R; a claim → delivery of 0.5 h).
- **Check against the hand count:** run it for Nov 29 – Dec 6 and compare with the Dec 6 block in `docs/analysis/weekly-lookback.md` (120 R; 10 red stretches, median 19.5 min; 97 claim → delivery pairs, median 0.43 h). Say in STATUS where it differs and why.

### T-213 — High receives use the hands: overhead pass on soft balls, joined-cup overhead dig on hard ones (human pick "Hands overhead", 8:15 PM PST Dec 5; `docs/research/library/OVERHEAD_HIGH.md`)   [lane A, after T-208]
- **Part A IN CODE 9:48 AM PST Dec 7** (A 3dfc3a6; CI green 10:13 via cca9ce1): `HighReceive.headCentre / handsPose / stepFeet / frame`, `BodyAnimator.highReach` after armReach; a sideways reach gate `ReachSide` 2.0 (Q-184 → **A-237**: kept, `On = 1`); the body shift drawn as a two-foot step (feet latched); the drawn pose capped at 720°/s. T-206's 105 receives at 30 / 60 / 144: 45 / 44 / 42 on the hands (all dig), 58 bit-identical, miss ≤ 0.024, planted slide 0; 3 mutants. Studio grid owed (next batched session).
- **Status:** OPEN, lane A, after T-208. Client pose only: still the Receive action, the same real ball path, box and timing (3:15 PM rule); measured hash.
- **Part C IN CODE (C 7688cc1b, reviewed 5:05 AM PST Dec 6, CI green):** pure `shared/HighReceive` (select with hysteresis, `canSwitch` / `step` / `weight` time-based, `backShift` / `sideShift` / `bodyShift`, `offsets`), `Config.Anim.HighReceive` + TuneList, keys `OverheadPass` / `OverheadPassPush` / `OverheadDig` / `OverheadDigEnd`, 6 rows, 10 / 10 mutants; not wired. **Deviations accepted:** `HeadClear` 1.85 (inside the report's 1.55–1.9 contact band; 1.55 folds the elbows past 130), `Blend` 0.22 (a 98° Stance → OverheadDig step through smoothstep stays ≤ 720°/s = 12° a 60-fps frame; switch window tc − now ≥ 0.32), sideways hips `SideMax` 0.75. **Owed in part C: R-215** (the behind-the-root cells + the `ClearMax` residual to the footwork, and the trunk tilt for x 1.0–2.5). The "T-207's real High contacts" row stays with part A (needs the wired layer's contact frames). Part A wires `step` / `weight` / `bodyShift` (+ R-215's `rest` and tilt) as C's STATUS-C "For part A" lists.
- **1:05 AM PST Dec 6: part C moves back to lane A** (uptime rule: A's wiring waited on it while C has T-214 and the T-213 / T-210 / T-211 parts; A wrote ReceiveContact). A does part C and part A end to end after R-209 items 1 + 4; R-209 items 2 + 3 (PoseMath) ride C's T-214. **Old SPLIT (9:20 PM rebalance):** **part C (lane C)**: the switch helper (heights, speed, hysteresis), the overhead pass / overhead dig keys, FK rows (hands on the ball, never inside the head); **part A (lane A)**: wiring + the Studio grid for the human.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Why:** every High contact (48 of 140 real ones) is within 1.74 studs of the root at head level; the forearm platform's elbows fold to 126–150° there; two hands overhead reach all of them with zero miss (port numbers `[I]`: confirm with a row first). Coaches: above the shoulders, hands (overhead-high/report.md §2–§4).
- **Do** (`OVERHEAD_HIGH.md` "Design"; `h` = ball centre above the root at the touch):
  1. Switch: forearms `h` ≤ +0.6; hands `h` ≥ +1.0 (soft) or ≥ +0.6 when incoming ≥ `DigSpeed` 70; hysteresis 0.1; blend the switch over ≥ 0.1 s, never inside the last 0.1 s before contact.
  2. **Soft → overhead pass:** hands 1.7 apart above the forehead, elbows out, trunk 8° back, hips 1.4, a short push along the launch direction.
  3. **Hard → overhead dig:** hands joined in a firm cup in front of the face, lean back, no wrist motion.
  4. Ball over the head: the drawn body steps back 0.3–0.6 so the ball is never drawn inside the head (≥ 1.55 from the head centre).
  5. To the side: trunk tilt + hips to 2.5; T-208's travel beyond.
- **Rows:** the switch table at the edges (± hysteresis) at 30 / 60 / 144; hands on the ball (≤ 0.15) on T-207's High contacts; never inside the head; no pop > 12°/frame through the switch; reads differently from the Set pose (state how). Mutants: no hysteresis; hard balls taking the soft pose.
- **Studio:** high balls soft / hard × centre / side, with / without, side + game camera; grid for the human (he also judges whether it reads as a set).

### T-212 — Movement by real technique: a low shuffle / backpedal when moving backward or sideways **at the same speed**, a lower Ready, the split step on the opponent's contact, landings and take-off (human pick 8:15 PM PST Dec 5; `docs/research/library/TECHNIQUE_AUDIT.md` faults 1, 8, 9, 11)   [pure parts lane C; BodyAnimator wiring + Studio lane A]
- **Status:** OPEN. **Part C (lane C, next):** pure helpers + Config keys + rows, no BodyAnimator edit. **Part A (lane A, after T-213):** wiring + Studio.
- **Part A IN CODE 11:03 PM PST Dec 7** (A 4293f31; CI green 11:30 PM via 1a29887, its own run cancelled): the split step plays on the opponent's Spike / Serve contact for every drawn character (live + replay, once per contact); our own bump press plays SplitDrop only (never over a running split); a replacing additive fades the replaced one's last delta (Root 0.000 on the replace frame, was 0.113–0.120). StanceMoveKeys rows 8–10 + 4 mutants; hash unchanged.
- **Part C IN CODE 9:01 PM PST Dec 6** (C f462761; CI green via 828af10): Ready (Root Y −0.26, hips 34 / 25, knees −50, elbows 50: knee 130, COM 80 %), pure `SplitStepCue` (the other side's Spike / Serve contact, once per t0) + SplitUp / SplitDown keys, Landing / BlockLanding (roll 24, low point ≈ 0.2 s), Takeoff keys (→ Q-170 / A-221: ≤ 720°/s), `tests/StanceMoveKeys` 8 rows; hash unchanged. Items 1–2 still PAUSED by T-215.
- **A-221 IN CODE 11:43 PM PST Dec 6** (C 070171f; CI green via 0ed020a): take-off legs ≤ 720°/s (Takeoff / BlockTakeoff first key Linear, Ends hips / hip height 0.14, knees 0.14, ankles 0.145; Block 0.06 / 0.07 / 0.10); hash unchanged.
- **PAUSED in part (11:45 PM, T-215):** the run is off until the human designs a new one, so items 1 (the direction-aware hold vs the sprint), the "more upright when slow" scaling and the crossover run wait; items 3–5 (Ready, split step, landings / take-off) go on.
- **Human picks 10:00 PM PST Dec 5:** (a) **"More upright when slow"**: the sprint lean scales with speed: an upright, shorter-stepped jog at walk speed up to his full sprint lean at top speed (the speed itself unchanged); (b) **crossover for long side moves: "Yes, for long moves"**: short side moves keep the low shuffle; past about three steps' worth of sideways travel, a crossover run with the hips turned and the chest facing the play (a pelvis turn only, chest square), speed unchanged; (c) landings at shoulder width (1.86) are taken as real technique (no pick needed).
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **The human's pick, verbatim:** "the low shuffle but make sure the speed is the same". **Movement speed, acceleration and the root never change.** Only the pose shown changes; no WalkSpeed or gameplay value is touched, and a row pins it.
- **Do** (technique-audit/stance_movement.md has the keys and sources):
  1. **Direction-aware hold:** when travel is more than ~50° off the facing, show a low "Move" hold (the Ready pose, the existing shuffle legs, arm weight ≥ 0.6) instead of the forward sprint; backward = backpedal low. The sprint (his `run-on-2` pick) stays for forward travel. Pure helper for the choice with hysteresis; table rows at −3 … +3 frames around each switch (rule 3).
  2. **Shuffle cadence** by speed: cycle length `max(4, speed / 1.9)` as the starting fit; feet must not skate at the unchanged speed (planted-foot slide ≤ 0.1 or report the slide per speed).
  3. **Ready stance lower:** Root Y −0.26, knees −50, hands above the knees and 2.97 apart (keys in the report); re-run Balance, HitboxBody and DiveAnim rows.
  4. **Split step on the opponent's spike or serve contact** (cosmetic, from the broadcast), not on our own key press; wider and no floor sink.
  5. **Landings** shoulder-width (hip roll 24), low point at ~0.2 s for non-spike landings (the spike keeps his slow-sink pick); **take-off** legs straight by 0.04–0.06 s.
- **Rows:** as listed per item, at 30 / 60 / 144; a source row that no movement speed value changed; mutants per item.
- **Studio (part A):** back / side travel with / without from the gameplay camera, for the human.

### T-211 — Spike and serves by real technique: approach steps, contact reach, elbow up, serve and feint keys (`docs/research/library/TECHNIQUE_AUDIT.md` faults 4, 5, 7, 12)   [lane A, after T-210]
- **Part A slice 3 IN CODE 6:26 PM PST Dec 7** (A c9bbc21; CI green 6:51 PM, covers B 6e57051): A-242's fix: the run → charge switch catches each leg joint up at ≤ 720°/s from what was drawn last frame, the Root rises so each sole stays ≥ the charge pose's − 0.02 (`FloorGuard.raiseTo`; the knee lift couldn't clear the floor under the cap); ApproachCatchUp 8 phases × 30 / 60 / 144: ≤ 720.00°/s, sole deficit 0.000; Studio after the switch 715–737°/s (was 1814–2502), left sole −0.06 … −0.10 (was −0.22 / −0.25) → **R-231** (the live gap). A claimed the receive flip (354b4a4).
- **Part A slice 2 (Studio) DONE 5:22 PM PST Dec 7** (A 973893c, no code): the step-close works live (left foot 1.05–1.10 ahead, down by +0.12 s; right heel plant in the Dip band); live-only defect: the run → charge switch snaps 28–42° in a frame and drags a trailing left toe 0.17–0.20 through the floor → Q-189 → **A-242** (slice 3, claimed af7f90d). Serve / cock / contact / feint captures still owed.
- **Part A slice 1 IN CODE 4:01 PM PST Dec 7** (A 8cee00a; CI green 4:19 PM, covers B cd6530f / 0590d2e / b6d0e63): the approach charge is a timed step-close: `PoseMath.approachFlag` reads the velocity along the facing; `Anim.ApproachStep` (left-leg lift refit on part C's plant, down over PlantTime 0.12, 657°/s); JumpCharge off on an approach charge; the pre-existing heel-plant ankle release (4530°/s at 144) eased over 0.05 s (631°/s). ApproachStep 4 rows, 5 mutants; hash unchanged. A found the heel corner 0.41 below the floor → **R-229**.
- **Status:** OPEN. **Part C IN CODE 6:10 PM PST Dec 6** (C d3dff1aa; hash c266769b unchanged; CI green, checked 6:35 PM): S6 cock roll 140 / Waist roll −4 (elbow −0.20 → +0.22 over the shoulder); S9 contact Root −8 / yaw 5, Waist yaw 0 / roll +20, RightShoulder 155 / 35 (hand +0.36 over the head top, the audit said +0.39: 0.03 short, accepted; see-saw 1.22; pelvis / shoulders 5 / 9 past square); S3 plant hips 0 / 0 + LeftKnee 28 (left sole −0.02 … +0.02 at every dip depth, COM 29–34 % braking); F2 / F3 feint 165 / 10, elbow 15, wrist −10 → FeintPush +15, contact key 0.10, Cocking, neck / legs kept on the 0.2 s swing; V7 `ServeStop` replaces the ServeFollow fold; V2 the draw at 0.317 s (was 0.469); J2 the jump toss steps onto the right foot. 8 / 8 mutants killed. **The widened bars are accepted** (newer audit wins; `docs/ANIMATION_RESEARCH.md` §3 updated: elbowBack ≥ 0.25, forearm ≤ 35, handUp −0.5 … 0.6 + the world elbow-over-shoulder row; spike contact pelvis / shoulders 0 … +15, separation ≤ 10). The feint's 22.9°/frame hitting-arm step and the toss draw's 12.5° are authored motion inside a key segment (A-205), not pops. C took part C under the 5:10 PM C order line; the 1:05 AM "part C moves back to lane A" line below is replaced by it. **Part A (lane A, in A's order):** `JumpCharge` in `SHUFFLE_HOLDS`, the timed step-close (S1 b) gated on forward speed (S1 c); captures with / without of every serve pose, the moving approach plant from the side at depth 0.25 / 0.5 / 1, the cock and contact from the game camera, the feint; A-205's serve one-frame 110° elbow snap next to a 2-frame version for the human. **Not in part C, left in the audit:** S4 per-foot heel windows, V5 `ServeTossStep` (needs `PinFeet` to free the left foot: code, part A), J2 (c) the crouch-then-rise; the optional S2 / S7 / V3 / V6 values stay optional. Client pose only; jump physics, charge timing and the ball unchanged.
- **Human pick 10:00 PM PST Dec 5: "Keep SPIKED style"** for the spike's knees-to-chest tuck, the ×2.5 arm whip and the slow-sink landing. Those three stay as they are and are not offered side by side again; the impact pass may push them further in the same style. The rest of this task (approach steps, contact reach, elbow, serves, feint) is unchanged.
- **1:05 AM PST Dec 6: part C moves back to lane A** (uptime rule: A's wiring waited on it while C has T-214 and the T-213 / T-210 / T-211 parts; A wrote ReceiveContact). A does part C and part A end to end after R-209 items 1 + 4; R-209 items 2 + 3 (PoseMath) ride C's T-214. **Old SPLIT (9:20 PM rebalance):** **part C (lane C)**: every Config key change (SpikeAction, cocked elbow, approach plant, ServeStop / ServeToss / JumpTossUp / Feint) + FK and timing rows; **part A (lane A)**: `JumpCharge` in the shuffle holds, the timed step-close in BodyAnimator, the Studio captures.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Do** (technique-audit/attack_serve.md has the keys and sources): `JumpCharge` into the shuffle holds, then a timed step-close (long low right step, short quick left) fitted into the unchanged charge time, gated on forward speed; `SpikeAction` contact reach (hand +0.39 above the head, the shoulder see-saw); cocked elbow at or above the shoulder (`RightShoulder` roll 140, Waist roll −4); the approach plant's floating left sole; `ServeStop` / `ServeToss` / `JumpTossUp` / `Feint` keys.
- **Kept as the human picked them (flag only):** the SPIKED-style tuck, the ×2.5 arm whip, the slow-sink spike landing, the instant minimum wind-up.
- **Corrections to T-184** (its cocked Waist roll −12, off-arm roll 25 and "jump serve uses ServePunch" are wrong; see the audit): T-184's remaining items run with these.
- **Rows:** FK rows for each new key (hand height, elbow vs shoulder, sole height), timing rows that the gameplay charge / contact times are unchanged, Balance; mutants. **Studio:** captures of every serve pose, the moving approach and the feint (none exist), with / without.

### T-210 — The set makes a window, the block closes the hole and goes over, and both contact poses land on time (`docs/research/library/TECHNIQUE_AUDIT.md` faults 2, 3, 6, 10; `RIG_SHOULDERS.md` N7)   [keys + rows lane C, next; Studio lane A]
- **Elbow-fold fix IN CODE 12:48 PM PST Dec 7** (A 4d6d5e2; CI green 1:11 PM): a Block touch keeps last frame's reach point through the hold and let-go (the elbows folded 35–60° toward a re-drawn ball 1.4 from the shoulders); BlockDrive row 7 (arms ≤ 375°/s, held frame ≤ 0.08°), 3 / 3 mutants; Studio: right elbow 27.4 / 24.4 / 24.4 through the hit-stop (was 8 → 48 → 54). A found the hit-stop release jumps the shoulder 23° → **R-227**.
- **Part A Studio DONE 12:31 PM PST Dec 7** (A f45d81b, no code): set knees 18.1 / 16.2° on the touch with SetDrive vs 52.2 / 49.7 without (peak 415 vs 1102°/s), reconcile 0.000; block hands over the tape, 0.74–0.77 ahead of the shoulders on the touch frame. Found: a pre-existing post-touch elbow fold (35–60° in 1–2 frames) the new hit-stop freezes for 3 frames → A fixes it next; Q-185 (a steep set touched ≈ 1.5 above the hands) → **A-238** (the human's call). 4 captures.
- **Part A slice 2 IN CODE 12:15 PM PST Dec 7** (A 784bba1; CI green 12:48, covers 872c248): the block's press before the touch, recoil / hold after: `BodyAnimator.blockHold` (arms from BlockTakeoff's way-point to the hold by the live wrist's overWeight, stepOver at `BlockOver.Rate`), `BlockMotion.stepPress` capped up / released down, `blockTouchShot` (BlockRecoil / BlockSoft over the held press; remote / resolved touches too), `HitStop.stopAt` for AtTouch shots, `Anim.BlockDrive`. BlockDrive 6 rows (press 1.000 on the touch at 30 / 60 / 144, ≤ 690.8°/s, PoseGuard clean), 6 / 6 mutants; hash 3935439d unchanged. Studio next.
- **Part A slice 1 IN CODE 11:25 AM PST Dec 7** (A 872c248; its push started no workflow; covered by 784bba1's run): the set's pre-contact drive: `Poses.SetContact` (knees 81–82 % of the extension, soles / ankles on SetReady's), pure `SetDrive` (ArmReach's predicted contact starts a linear drive on ContactSnap's clock, released when the prediction goes), BodyAnimator `setDriveLayer` (legs re-pinned), `SetReadyAir` for jump sets, `Anim.SetDrive` 1; Set / BackSet follow keys 0.30 → 0.20. SetDrive 6 rows (full weight at the touch in 36 runs at 30 / 60 / 144, ≤ 518°/s), 5 / 5 mutants; hash unchanged (3935439d re-recorded). Next: the block slice + Studio.
- **Status:** OPEN. **Part C (lane C, next, before T-212 part C):** the Config keys + FK rows (offline, `tests/RigFK`). **Part A (lane A):** the pre-contact drive wiring in BodyAnimator + Studio captures.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Do** (technique-audit/set_block.md has every key and source):
  1. **Set:** `SetReady` S(130, 20, −60) E55 → hands 2.24 apart, 0.57 above and 0.72 ahead of the head centre, elbow ~125°; `SetExtend` S(145, 5, −50) E20; `SetFollow` S(145, 0, −60) E5 aimed at the target; `BackSetExtend` S(170, −5, −30) E25; a new `SetReadyAir` for jump sets (no seated crouch). Starting values: fit them so the FK rows hold.
  2. **Block:** `Block` shoulder roll 8 → −10 (clear gap between the hands 2.38 → ≤ 1.4, under a ball's 1.875); arm line 21° → 35° forward with T-186's pike ("over, not up"); `BlockReady` S(100, −5, −20) E90 → hands 2.21.
  3. **Contact on time (part A):** drive to a `SetContact` pose before the touch (legs ~80 % extended at first touch), keys 0.06 / 0.20; the block press before the touch, recoil and hold after (the receive's part 2c pattern).
- **Supersedes:** T-183's `Block` roll 18, T-186's `BlockReady` (85, roll 14), T-185's set rows and deeper `SetReady` legs.
- **Kept as the human picked them (flag only):** the 25° instant block lean, the block box facing the camera, T-127's block box size.
- **Rows:** FK rows for hand spacing, hand position vs the head, arm line, elbow angles per key; Balance; the Set / Block ArmReach modes still reach (re-run their rows); mutants (old roll back). **Studio (part A):** set and block with / without from the gameplay camera and from across the net.

### T-208 — Side receive by real technique: a rigid platform with the hands joined, the legs get under the ball, tilt not twist, footwork by distance (human 7:35 PM PST Dec 5, via master-prompt; `docs/research/library/SIDE_RECEIVE.md`)   [lane A]
- **A-229 IN CODE 6:52 AM PST Dec 7** (A fac979b; CI green 7:26 via 0329778): FrameCap as a rate (720°/s at every fps; Rigid's applied-arm cap likewise) + the Rigid 1 `k` cap on the applied shift. Row 62 asserts R-220 on every ball again (high balls 30 vs 60: **0.004 / 0.001**, was 0.118 / 0.135); row 73 (720°/s at 30 / 60 / 144, per-frame mutant fails), 73b (scaled left-high, old k cap fails); 68b / 70 bars as 720°/s. Hash c266769b unchanged. **The flip now waits only on the human's TiltSide pick.**
- **A-228 measured 3:12 AM PST Dec 7** (A 5551ea7, tests only, hash unchanged; CI green via 57d4733): the High-share travel scaling made every high / waist ball worse, not kept; row 62 asserts A-228's bars. The high balls' 30 fps miss is `stepLimit`'s per-frame FrameCap → Q-177 → **A-229** (FrameCap as 720°/s; the Rigid 1 `k` cap on the applied shift).
- **A-216 items 2 + 3 IN CODE 2:15 AM PST Dec 7** (A 0e54700; CI green): item 3 live (the near foot down over the last StepStop on every ball, row 64c 0.0000); item 2 built behind `Anim.ReceiveContact.OneStepClose` 0 (FLAG BUILT, Rigid only; gaps 1.53–1.89 → 0.55–1.02). Q-176 → A-228: the high-ball fix next, then both flags flip together on the human's TiltSide pick.
- **Status:** OPEN, lane A. **7:15 AM PST Dec 6 (A-209):** the 12° / joint rows of part A step 2 also run T-202 part 2d's flat-ball cases (the three flat balls armed at −0.17 and −0.28, and the earlier re-pick on each) at 30 / 60 / 144; a fail there is fixed in the joint step limits (`stepLimit`, `HipSpeed`), not in the weights: ask with the numbers. **6:10 AM PST Dec 6: part A step 1 IN CODE** (A 9fb30348, CI green): `ArmReach.rigidReceive` wired behind `Anim.ReceiveContact.Rigid` 0 (FLAG A, BUILT); hips inside the caps net of the body layer, ≤ HipSpeed, planted ankles ≤ 0.03, let-go on every other path, R-211 warn-once. Planted feet give the hips only ~0.4 sideways, so on the grid rigid ≈ per-hand (6 % vs 9 % within 0.15) with the shape whole. Reach comes with step 2 (footwork / Travel). → **R-216** (minor: skip the search on throttled frames; one shared step-limit fraction for both arms; shape asserted frame by frame). **4:15 AM PST PST Dec 6:** **part C done except item 2's tilt** (a wiring rule): items 3 + 4 IN CODE (d68f42a4: `hipsForRigidPlatform`, `footwork` / `footworkAt`; HipBack 0.6 / HipUp 0 are `[assumption]` until the re-shoot), R-211 CLOSED (6cbba704: `pivotSkew`, the warn-once goes in with the wiring). Part A step 1 claimed (f8b1f96c). **New part A acceptance row (A-207 item 2):** max joint step ≤ 12° over touch −16 … −4 in a pre-started run at 30 / 60 / 144 (reproduce today's failing number offline first), plus a −3 … 0 readout of the pre-started shot in the re-shoot. **2:10 AM PST Dec 6:** item 1 IN CODE (A 55935796, `ArmReach.solveRigidPlatform`, not wired on purpose: alone it meets 1–4 / 325 targets, sideways reach is the body's job); R-209 items 1 + 4 FIXED (2853351f); items 3 + 4 pure claimed (ec1c4546). **Q-155 → A-206** (the shape rows: hand spacing, straight elbows at contact, the V carried whole, a flat symmetric platform; no absolute "parallel ≤ 10°"). **R-211** (the shared pitch step is rigid only while both shoulder pivots sit on one torso-X line: item 2's tilt goes through the trunk, not asymmetric shoulder offsets). **New acceptance rows (2:10 AM):** `PoseGuard.check` 0 failures on every frame of the receive layer over row 24's grid + T-206's real contacts at 30 / 60 / 144 (T-214 found **28 / 72** grid balls fold the arms into the chest / head today); A-204 item 2's rows (hips ≤ 0.1 stud / frame, every joint ≤ 12° / frame over touch −2 … +4); A-204 item 3's per-arm bot / replay-rig row in the re-shoot. Earlier: after T-202 part 2c's box-entry contact (6cc4813, item 6 in progress). Client pose only; the real ball, hitbox, timing and root never change (3:15 PM rule); measured hash a1ba1027.
- **Step 2 slice 1 IN CODE 10:33 AM PST Dec 6** (A 78af92c; CI green via be8c674): the step-shuffle wired behind `Rigid` 0 (`frame` latches `footwork(d, lead)` on the contact's first frame; pure `ReceiveContact.footLayer`; `backFrom` / `backStep` with the HipSpeed floor; `rcFeet` checkpointed); rows 59–62, m64–m66 killed; hash 0cb276b9 unchanged. **Q-161 → A-212:** the shuffle becomes a real step-close (next slice).
- **Step 2 = A-212 IN CODE 12:08 PM PST Dec 6** (A bf79cdc; CI green): the step-close (pure `ReceiveContact.stanceOf`: ankle gap 2.349, hips 1.0, wide 2.703; k = ceil(travel / (wide − narrow)) pairs, Travel 3.0 = 2 pairs of 1.5; the far foot closes ≥ hip width; fewer pairs when HipSpeed can't fit; the step back mirrors it). Row 61b live (plant / skate 0.0000, flat 1.000, hips sink 0.055, gap ≥ 1.203, travel error 0); wide-ball gaps at 60 fps **0.37 / 0.33 / 0.35 / 0.59** (were 0.94–1.42 folded); m67 / m68 killed; hash 66d7af2e unchanged. Next: the Waist tilt, the A-206 shape / PoseGuard / 12° rows, then the re-shoot. **12:09 PM (second scheduled firing, same range):** the 0.055 hip sink on the widest frames is **accepted** (real technique stays low; 2 pairs at 0.1 s beat 3 at 0.071 s); my A-212 "both fit" for the step back was wrong (HipSpeed wins, 0.47 s at Travel 3.0; corrected in ANSWERS). **R-220** (minor, A, before the re-shoot): row 62's 144 fps spread on the far shuffle balls (wide-right-5.5 0.59 at 60 vs 0.88 at 144) + row 65, a plan latched while the Receive key still blends in.
- **A-214 IN CODE 2:59 PM PST Dec 6** (A 4d8199c; CI green): the visible ball-side-up tilt (Waist roll = clamp(s · (tilt(n) + TiltSide 12 · side), ± TiltMax); level while a planned foot is in the air; eased over TiltIn 0.15); lever 1 (`rigidCaps` side cap + step / 2); lever 2 `PelvisRoll` built at 0 (buys 0.00); row 64b (shoulder ≥ 0.89 of the command, 0 in the air, ≤ 4.13°/frame, mirrored); m74–m78 killed; hash unchanged. **Q-165 → A-216:** keep it; one-step balls take one step-close; the near foot lands on the ungated ramp.
- **A-217 IN CODE 5:52 PM PST Dec 6** (A 0792816; CI green via e38924b): elbows ease to ElbowSet 0 by tc − 0.15 (worst 4.56°), the shared shoulder step stops short of the torso (`ArmReach.armPenetration`, ChestTol 0.10: **PoseGuard 0 failures** on the 13 balls and the 72-ball grid at 30 / 60 / 144), k carried + the final Root offset at HipStep 6 studs/s + arms ≤ min(stepLimit, 12) a joint (hips 0.100 / frame at 60, non-leg joints ≤ 12°). The legs still exceed 12° → **Q-168 → A-219** (the bar is 720°/s; ease the plant / step-out at the source, Rigid 0 too; the rigid hips cap only what they add).
- **Re-shoot DONE 8:30 PM PST Dec 6** (A dc09eda, live Studio on 693de51, 39 / 39 touches reconcile 0.000; 13 balls × Rigid 1 TiltSide 12 / Rigid 1 TiltSide 0 / Rigid 0; grid + per-ball pictures sent to the human): Rigid 1 keeps the platform joined (elbows 179–180) and the shoulder ball-side up on every side ball (today: ball-side down 1.1–1.5, the "grabbing" look); wide balls 0.6–1.0 from the forearm mid (today 1.3–2.3); one-step low / waist side balls worse (1.1–2.0 vs 0.3–1.4: owed A-216 item 2) and high balls (T-213); TiltSide 12 costs 0.35–0.5 there. A post-touch one-frame snap → **Q-169 → A-220**; bots on the drawn clock → **T-232**. Rigid stays 0 until the fixes + the human's pick.
- **A-217's real contacts IN CODE 6:10 PM PST Dec 6** (A 23b902de; tests / tools only, hash c266769b unchanged): `tools/receive_contacts` replays match_record logs (6v6 seeds 1–5 × 20 rallies: T-206's seeds 1–3 give only 89 contacts on today's sim) into `tests/data/ReceiveContacts.json`, **147 contacts (105 Receive, 42 Dive)** in RigidDrive's frame. Row 70 (slow): elbows ≤ 8.10° over tc − 0.15 … tc, **PoseGuard 0** over 3835 / 7344 / 17521 frames, hips at the HipStep bar, non-leg joints ≤ 12 at 30 / 60 / 144; legs 31.5 / 20.6 / 17.0° printed (A-219 / row 68c). Row 70a (fast): the moved contact sits on the stored path (≤ 0.0000), 105 / 105 receives enter the box at the logged touch, facing-dropped mutant moves 137 / 147. The fixture is a snapshot of the c266769b sim: regenerate it with `tools/receive_contacts` in the commit that moves the receive or spike physics (a pinned row, as T-229's). **Left for part A:** A-219 (legs, row 68c), then the re-shoot.
- **A-219 IN CODE 8:15 PM PST Dec 6** (A 693de515; client pose only, hash c266769b unchanged): `Anim.ReceiveContact.LegRate` 720 deg/s (TuneList 120–1440; class F: 24 / 12 / 5 a frame at 30 / 60 / 144). At the source: `ReceiveContact.body` draws the largest fraction of last frame's (w, wanted shift) → this frame's that keeps every leg joint within `legBar` (bisection; both feet on their planted points at every fraction), the stepping leg and the let-go read `legBar`, the first frame starts from the plain pose. The rigid hips: `RigidCarry.legs / layered / legBar`, the Root bisection holds the legs to max(legBar, the layered pose's own step). Row 68c live: legs **24.00 / 12.00 / 5.00** (was 33.5 / 23.9 / 17.0), 68d (Rigid 0) 23.97 / 12.00 / 5.00, row 70 (147 real contacts) 24 / 12 / 5; mutants 37.6 / 21.1 / 9.2 and 54.3 / 28.1 / 12.1 caught. Reach unchanged except flat-left armed −0.17 0.494 → **0.531** (0.031 past the 0.5 cheat: an invisible gap; the re-shoot judges it). → **R-223** (minor: the fallback frames' planted ankles + the cost). Next: the re-shoot (claimed d798140f) → R-223 items 1 + 3 offline.
- **T-208 let-go (A-220) IN CODE 11:07 PM PST Dec 6** (A b71dc614; client pose only, hash c266769b unchanged; **accept on green CI for b71dc614**, run 47768625400 in progress at 07:15Z): the four causes of Q-169's 0.6–1.0 stud snap found and removed: `ReceiveContact.body` eases the shift back at HipStep through the layer at weight 0 and holds the drawn Root ≤ HipStep · dt while the weight falls (a second, Root-only bisection when no progress fits the legs); BodyAnimator releases the body under a touch that holds no platform (`bodyHeld`) and keeps it at bw 0 when the touch's hold ends (`clearRc(st, true)`); new `ArmReach.rigidLetGo` (from the anchor toward none, the Root ≤ HipStep, the legs ≤ LegRate, carried in `rcRoot` / `rcLegs` / `rcLayered`; fallback counted `letGo`) + `capRoot` extracted + `anchorShift` (4 fixed-point rounds so a carried Root counts the legs' re-pin drop; bit-identical without one). Row 72 (36 cases, release +1 / echo +3): Rigid 0 hips 0.200 / 0.100 / 0.042 = 6 · dt and legs 24.00 / 12.00 / 5.00 = 720 · dt at 30 / 60 / 144 (re-derived), snap mutant 1.56. Rigid 1 printed (0.328 / 0.133 / 0.112): its residuals are R-223 item 4 (gated). **R-225** (minor): the other release / echo offsets, a bar on the step back's travel, one duplicate solve.
- **Item 2 (the Waist tilt) IN CODE 1:09 PM PST Dec 6** (A 11e00bf5; CI green): FK: + Waist roll drops the **left** shoulder, so the old zone keys' roll 30 dropped the ball-side shoulder (the wrong way); pure `ReceiveContact.tilt` (−phi by the platform normal, ≤ `TiltMax` 20) / `applyTilt`; with Rigid on the keys' roll and `ArmReach.lean` are out; row 64, m69 / m70 killed; hash 66d7af2e unchanged. Reviewed: clean, no R. **Q-163 → A-214:** the normal's tilt is only 0.8–1.6° and the lost lean widened the one-step gaps 0.36–0.82 → 1.49–1.62, so: (1) a visible ball-side-up tilt `TiltSide` 12 · side share on top, level shoulders while a foot is in the air, eased in over `TiltIn` 0.15; (2) the reach from the hips over the feet, then a pelvis roll (near hip down) if short; row 62 target ≤ each ball's lean number + 0.10. **Item 2's line above is replaced:** was the normal's roll alone (NEWER INFORMATION WINS). Order: R-220 → A-214 → the A-206 shape / PoseGuard / 12° rows → the re-shoot.
- **1:05 AM PST Dec 6: part C moves back to lane A** (uptime rule: A's wiring waited on it while C has T-214 and the T-213 / T-210 / T-211 parts; A wrote ReceiveContact). A does part C and part A end to end after R-209 items 1 + 4; R-209 items 2 + 3 (PoseMath) ride C's T-214. **Old SPLIT (9:20 PM rebalance):** **part C (lane C)**: the rigid platform solve (`ArmReach`) and the hips / travel / footwork-by-time solve (`ReceiveContact`), pure, with every row in this task that doesn't need BodyAnimator; **part A (lane A)**: the BodyAnimator wiring (shuffle steps, catch-up, release), the Studio re-shoot for the human. C claims the files in CLAIMS-C; A doesn't edit ArmReach / ReceiveContact while C's claim is open.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **T-207's measure (8:10 PM PST Dec 5) makes this the lever:** on real receives at the real touch time the per-axis budget promises 99 % within 0.5 stud, but today's pose delivers **32 %** (median 1.85; the Outside group 0 %, median 2.33; serve receives sit at |side| 5.1–5.5). More slide or cheat (Q-146 options 2 / 3) adds ≤ 3 points, so A-200 keeps the caps. Report T-207's receives-only table (oracle timing: budget promise vs measured pose, per zone, with / without) before and after this task; the step-shuffle is Q-146's option 1.
- **The human's words:** "do research on how people receive balls to the side of them in volleyball and copy that and implement it" · "always prioritize real technique the reason these receives look off is because the arms look like its grabbing the ball, the hands and are supposed ot be together and you are meant to do a deep lean to get under the ball while keeping ur arms like a platform".
- **Do** (`SIDE_RECEIVE.md` §4; numbers `[I]` unless sourced there):
  1. **Rigid platform solve** (replaces `ArmReach.solvePlatform`'s per-hand aims): pick the platform centre (the forearm point) and normal (the bisector); hold the joined-arm shape (wrist gap ≤ 0.15, elbows ≥ 170°, forearms parallel ≤ 10°); aim it with the shoulders + trunk tilt; out of reach → the whole shape stops short, never one arm. One arm branch (no flips). The far arm must never sit on its three §8 limits at once (our_build.md §2.4).
  2. **Tilt, no twist:** ball-side shoulder **up**, far shoulder down, the roll set by the platform normal toward the target; chest yaw 0. **First verify the sign of today's Waist roll 30** ("inside shoulder down"); flip it if it drops the ball-side shoulder.
  3. **Get under the ball:** ball-side knee bends deep and points outside the ball's line, far leg extends, hips low and toward the ball, trunk in front of the hips. Hip abduction ~30–40°, ≤ 45° on the widest balls.
  4. **Footwork by distance** (d = sideways from the sweet spot): ≤ 1.0 no step (platform tilt + small hip shift); 1.0–3.0 one lateral step, square (today's); > 3.0 **step-shuffle** (ball-side foot, far foot closes, ball-side again) moving the drawn body up to **S = 1.5** off the root [assumption; the human can raise], feet planted between steps (no skate), stopped ≥ 0.1 s before contact, stepping back after the hold. No crossover at contact.
  5. **High side balls:** drop step of the ball-side foot back; pass beside the body, ball-side shoulder up; arms and feet together; no swivel (overrides the 4:15 PM level-feet pick there, under the 7:35 rule; the human is told).
  6. **Timing:** platform formed from the commit (≤ tc − 0.6), angle set by tc − 0.15, held through contact (≥ 0.15 s on soft balls, a short follow-through toward the target); hard balls keep T-198's recoil as an additive "give" on the held shape.
  7. **Out of reach:** keep the shape; the gap shows with the ≤ 0.5 draw-only cheat. No one-arm (the human's "hands together").
- **ADDENDUM (8:15 PM PST Dec 5; the human's picks after four more research rounds: `OUT_OF_REACH.md`, `RIG_SHOULDERS.md`, `OVERHEAD_HIGH.md`). These replace the numbers above where they differ:**
  - **Pick "Body goes to ball": the travel cap S is 3.0 studs, not 1.5.** With the hands truly joined the platform reaches only the hips' travel + ~0.5 stud at waist height (+0.14 with the shoulders level or ball-side up); the 3.2 measured before was the split-arm "grabbing" reach (out-of-reach/report.md §3, port numbers `[I]`: confirm with a row first).
  - **The hips go where the platform needs them**, in three axes: sideways, **back** (even at the sweet spot the target is 0.67–1.05 from the shoulder, so straight arms need room) and down. Solve the hips first, then the rigid platform.
  - **Reach comes from the feet and hips; the shoulder tilt only aims.** On our rig, leaning the trunk toward the ball drops the ball-side shoulder and buys reach, while the real tilt (ball-side up) buys none. Use travel for reach and keep the tilt real. Report the roll sign you find.
  - **Time decides the footwork:** ≥ 0.6 s to contact → step-shuffle up to S; less → the lunge alone and the gap shows with the cheat. Steps back after the hold; if the player moves off, the drawn body catches up over ≤ 0.35 s with stepped feet.
  - **Shoulders (RIG_SHOULDERS N1 + N2 + N3):** the platform-first solve; a protraction + shrug by shoulder `Transform` offsets (forward 0.35, in 0.13, up 0.08 as starting values); the asymmetric shoulder-line tilt by offsets. **R-209 first** (the offset bugs). Hands touching side by side (≈ 1.0–1.1 apart), not a clasp (the clasp sits on the −40 adduction limit). Avatars are not reshaped (human pick).
  - **High balls leave this task:** `h` > +0.6 … +1.0 above the root goes to **T-213** (hands overhead, human pick). T-208 item 5's drop step applies to chest-high side balls taken on the forearms.
  - **Not in this task (gameplay, needs its own measured flag and the human's say):** bots stepping closer than the box edge before receiving (`BotBrain.receiveRoot` stops at 5.14 studs; out-of-reach/report.md).
- **Rows** (30 / 60 / 144): platform shape at every frame of every ball (the 10 Studio balls, row 24's grid and T-206's 140 real contacts): wrist gap, elbow, forearm parallel; no arm-branch flip; shoulder tilt sign (ball-side up) on every side ball; feet level ≤ 0.15 except the high-ball drop step; shuffle steps never skate (planted foot ≤ 0.03 between steps) and stop ≥ 0.1 s before contact; **trunk keys rate-capped ≤ 12°/frame** (our_build.md §6); Balance soles ≥ −0.05; T-206's tool re-run (with / without), coverage reported. Mutants: per-hand aims back; roll sign flipped; shuffle without planted feet.
- **Studio:** `sync_stamp --deep`, input lock, ShiftLock off, balls in the live root's frame (as 7da928e); the same 10 balls + three wider ones (side 4.5 / 5.0 / 5.5, waist), with / without, side + game + top view; grid to the Architect for the human.

### T-205 — Receive body: the chest keeps facing the camera, the arms aim, the legs move; a square deep lean, not a staggered step (human 4:15 PM PST Dec 5, via master-prompt)   [lane A]
- **Status:** **IN CODE** (A fa59bf8, reviewed 6:15 PM live + 6:17 PM scheduled: criteria 1–4 met offline at 30 / 60 / 144, hash a1ba1027 measured, 4 of 4 mutants; centre balls keep the Stance's own 0.21 ankle stagger, which the human's words were about the lunge, not the ready stance). **Owed: criterion 5's re-shoot** (claimed e76c51a). Then ACCEPTED. Client pose only.
- **The prompt (shown to the human unabridged):**

```
Goal: rework the receive lunge's body layer so the body keeps facing where the player's camera looks, the arms do the aiming, and the legs do the moving, with a square, deep sideways lean instead of a staggered step. Why: the human sees the body sometimes facing away from its own arms, which breaks the "I hit that" read the receive work exists for.

The human's words (4:15 PM PST Dec 5, verbatim): "sometimes the body is facing the wrong direction and is facing opposite of the arms also prioritize keeping the body looking where the players camera is and haven't the legs be the ones that move and shift instead, also rather than always having 1 foot out and 1 foot back for the lunge think of it more as a deep lean with both the feet in the same x axis"

Context (observed):
- T-202 part 2b (7bbe67c) twists the trunk toward the ball: ZoneKeys Waist yaw 8–12 plus the near hip turned out 30–35, and the near foot steps out (StepOut 1.3) while the far foot stays.
- The Studio grid (f0acc0c, docs/art/picks/receive-lunge.png) shows centre balls shifting the hips right, the right foot stepping in every run, high balls ending farther from the forearms (Q-147, A-197).
- With ShiftLock on (the default) the root already faces the camera (Config.Camera.FaceCamera, CharacterController).

Scope:
- In: ReceiveContact.body / the zone keys / BodyAnimator's receive layer; A-197's fixes in the same unit.
- Must not change: the HumanoidRootPart's position or facing, the receive box, the pass direction, the touch timing, anything the server or sim reads (the 3:15 PM rule).

Done when:
1. The chest faces the root's look on every zone: |trunk yaw vs root| ≤ 10° [assumption], never turned away from the ball.
2. The arms never point opposite the chest: the horizontal angle between the chest's forward and shoulder → forearm point ≤ 90° for every ball ahead of the shoulders.
3. The lean is square: both ankles stay at the same depth along the root's look (|Δ| ≤ 0.15 stud [assumption]); the sideways reach comes from a wide stance, knees and a sideways trunk lean (inside shoulder down), not from a step forward or back.
4. A-197's rows pass: centre-ball shift ≤ 0.1, left / right mirror, no hip drop on high balls, the layer never farther from the ball than off.
5. default_hash measured a1ba1027; check_all PASS; the same 10 balls re-shot with / without, plus a top view of the feet.

Assumptions:
- With ShiftLock off, the root faces its move direction. The body follows the root there, because turning the root would turn the receive box and the pass, which is gameplay.
- The far foot keeps the 0.4 slide. Q-146's options stay the human's pick after the re-shoot.
```
- **Architect's notes for A:**
  - The twist the human sees is most likely the zone keys' Waist yaw plus the near hip's 30–35° turn-out, and the mirror for Right (the same right bias A-197 names). Check the sign of every yaw after `PoseMath.mirror` first.
  - "Same x axis" = both feet on one line across the body (Roblox X is the root's right), neither foot ahead of the other. The near foot steps straight out sideways if it steps at all; the reach comes from width, knee bend and the sideways trunk lean (Waist roll, inside shoulder down), the research's "drop the inside shoulder" (RECEIVE_CONTACT.md §2).
  - The platform still aims at the pass target through the shoulders (ArmReach / `solvePlatform`), so the arms may angle across the body; only the trunk stays square.
  - Report a table per zone: trunk yaw vs root, chest-to-arms angle, ankle depth difference, forearm gap on / off, hips sideways / down. Re-shoot the same 10 balls (side + gameplay camera + a top view of the feet), lunge on / off.

### T-202 — The forearms meet the ball everywhere in the receive box: lunge / lean zone poses, platform IK on the forearms, the contact pose on time (human 10:40 AM PST Dec 5, via master-prompt; `docs/research/library/RECEIVE_CONTACT.md`)   [lane A]
- **Status:** OPEN, lane A. **7:15 AM PST Dec 6: part 2d IN CODE** (A c95c7011: `ReceiveContact.tcEase`, rows 54–57, 2 / 2 mutants, hash 5afd20dc). **Q-158 → A-209** (the 1.5 × bar holds for later re-picks only; snap when the switch doesn't change this frame's weights; the earlier-contact cases are readout rows; T-208 part A's 12° rows include them). **R-218** (minor, A: the switch test vs a drifting tc, class F; the drift branch's `dur` cap). **ACCEPTED when:** R-218 (with A-209's snap) + the 2-client remote-human strip (A-207). **4:15 AM PST Dec 6:** **R-212 CLOSED** (d82f97d7). **Q-156 → A-207:** part 2d is the envelope's tc switch easing (not the shot's blend-in; the pre-started shot only starts at tc − 0.05). **ACCEPTED when (A-207, replaces the line below):** part 2d with its rows at 30 / 60 / 144 + the 2-client remote-human strip (with `NetAnimPrestartDropAt` unset on receives whose touch came). The 12° rows moved to T-208 part A. **2:10 AM PST Dec 6: part 2c Studio session DONE** (A bc38f200): 20 / 20 own touches, reconcile 0.000, `NetAnimContactKeyErr` +0.001 … +0.006 s, replay seek = play (0.0006); side / wide balls closer with the layer (1.2–1.5 vs 1.6–2.8), centre balls worse (1.33–1.50 vs 0.73–0.98). **Fails the "no joint > 12°/frame" row:** the pre-start (elbows 28–33° in a frame) and the touch-frame hips pop (+0.33 forward, 0.38 drop, a 59° knee) → **Q-153 → A-204**: item 1 = **part 2d** (A, after T-208 part C items 3 + 4), item 2 inside T-208 part A, item 3 (bots / replay rigs 2–4 studs off) measured per arm in T-208 part A's re-shoot. **R-212** (the pre-started shot has no exit when its touch never comes). **ACCEPTED when:** part 2d + item 2 rows pass at 30 / 60 / 144, R-212 fixed, and the 2-client remote-human strip is in. Earlier: **Part 2c item 6 IN CODE** (1529c76, reviewed 9:10 PM PST Dec 5: OK, no R; Studio look at `NetAnimContactKeyErr` owed in part 2c's session). **Part 1 IN CODE** (e306848, pure maths). **Part 2** (wiring + keys + the on-contact rows) claimed 47a239a, with **R-205**, **R-206** (cheat / decay in seconds) and **R-207** (a given box entry is the contact). Then the Studio session and the human's pair. Client presentation only: the hitbox, the touch timing, the server and the sim are unchanged, so the hash is unchanged.
- **Part 2c item 12 (8:10 PM PST Dec 5, from T-207): bots' box entry.** T-207 measured every real bot touch (140 / 140) within one frame of its box entry (the press lands ~6 ms after the skin, in the entry's own frame), so hand bots their entry exactly as the own armed press does:
  - In BodyAnimator, for a **bot** character (no `Player` for the model: `Players:GetPlayerFromCharacter(model) == nil`, or the bot marker the client already reads; say which), pass `entryT = ReceiveContact.entryTime(path.traj, path.t, root, mult, rcP.Horizon, rcP.ScanStep)` to `frame`. `mult` = the replicated hitbox multiplier if the client has one, else 1 (Zone is frozen).
  - Dives (item 10, if the dive uses the layer): give `entryTime` a `kind` (`"Receive"` | `"Dive"`) that picks `TouchMath.diveSweepFraction` for dives; default `"Receive"` (no change to the own-press call).
  - **Remote humans: no `entryT`** (a live click can't be predicted; closest approach + the ≤ 0.5 cheat stay).
  - Keep the kept contact: while the ball is already inside the box `entryTime` returns `now`, so `frame` keeps the entry as the contact and never re-aims at a later closest approach (T-207's caveat). A row pins it.
  - **Rows** (30 / 60 / 144): a bot on row 27's 10 balls → the contact equals the entry (± 1 frame) and the platform gap at the touch frame ≤ today's; a remote human → `entryT` nil, frames identical to today; a ball 2 frames inside the box with a later closest approach → `tc` stays the entry; a dive ball → the dive box's entry. Re-run `tools/receive_coverage` (it already drives `frame` with `entryT`): report all / receives / dives within 0.15 / 0.5 / 1.0 with the bots' entry. **Mutations:** `entryT` handed to remote humans → the remote row fails; the dive using the receive sweep → the dive row fails. Client pose only; `default_hash` measured a1ba1027.
- **The human's words:** "when receiving the ball your arms should meet the ball in your hitbox rather than just reflecting off… have it synergize with our other animations and the recoil of a spike". **His picks (10:40 AM):**
  - route: "The player should **lean to make up the distance, kind of like a lunge**" (cosmetic route A: the body makes up the distance; no gameplay change);
  - the feet may slide on the widest balls;
  - PERFECT and the ring re-centre on the forearms (that's T-203, lane C).
- **Why (measured, `docs/research/library/RECEIVE_CONTACT.md` §1):**
  - the touch fires on the skin of a hip-centred box up to **5.5 studs** to the side, while the forearm platform reaches only **1.15–1.43 studs** from the shoulder (arms alone: ~1 % of the box);
  - the Receive contact pose lands **~4 frames after** the ball turned (2.5–2.7 studs away by then);
  - `ArmReach` aims the **hands** (1.0 under, 0.9 beside the ball), not the forearms, and nothing aims the platform.
- **Do** (the `docs/research/library/RECEIVE_CONTACT.md` §4.2 layers, all TUNE, all in BodyAnimator's PreSimulation write, our Luau IK, not IKControl):
  1. **Predict the contact** each frame from the drawn path: `tc`, plus `pc` = the closest approach to the platform sweet spot, or the box-skin entry for buffered presses and bots.
     - Smooth `pc` with a critically damped spring: half-life 40 ms, speed cap 40 studs/s.
     - On a jump > 1.5 studs, re-pick the zone with a 0.15 s inertialization.
  2. **Zone poses, 3 × 3** (low / waist / high × left / centre / right), as new pose keys and a 2D blend by `pc`, from commit or `tc − 0.6`:
     - **low:** collapse; knees ~90–110°; platform parallel to the floor;
     - **waist:** the standard platform; elbow ~172°, upper arm 51–75°, trunk ~20°, knee 147–155°;
     - **high:** a chest shrug / tilt, and a firm-hands overhead-dig variant at face height;
     - **sides: a lunge** (the human's ask): a long lateral step with the near knee bent and the far leg extended, the **inside shoulder dropped 15–30°**, the trunk yawed 20–45° toward the ball and leaning toward it. Authored reach up to ~2.5 studs.
  3. **Root / hips:** shift up to 1.0 stud toward `pc` (≤ 12 studs/s), with the feet re-pinned by legIK. On the widest balls the **feet may slide up to 0.4 stud** (human pick), the slide easing in with the lunge.
  4. **Spine:** lean toward the ball up to 15° (ArmReach's Lean is 10 today), from `tc − 0.4`.
  5. **Platform IK** (ArmReach's Receive mode, retargeted):
     - **target:** the forearm point ≈ 0.25 stud proximal to the wrists, midway between the arms, placed on the ball's surface along the platform normal `n = normalize(normalize(−v_in) + normalize(v_target))`, biased up 5–10° on digs and clamped so the ball stays on our side;
     - **timing:** from `tc − 0.30`, full by `tc − 0.10`, held at full weight until `tc + 1` frame, then a 0.20 s blend out;
     - **limits:** ≤ 6°/frame, 12° in the last 0.1 s; soften from 0.95 of the straight arm;
     - the arms stay straight; the reach comes from the lunge, the hips and the spine.
  6. **Contact pose on time:** the Receive one-shot's contact key lands **at** the predicted contact (start the drive before contact, T-185 §4), not +0.05 s after the touch. The touch itself is unchanged.
  7. **Last-resort ball cheat** (draw-only, on every client's drawn ball), only for what the lunge + hips + spine + slide leave:
     - ease in over 3 frames, cap 0.5 stud, vertical preferred;
     - zero gap (≤ 0.1) on the contact frame; the turn within 1 frame;
     - sideways error gone in 2–3 frames; the along-path error decays at ~0.85 per frame;
     - `ReconcileTime 0.1` as the fallback.
  8. **Recoil after the IK** (T-198's `ReceiveRecoil`, re-timed): onset `tc + 1` frame, peak **+50 ms** (today +0.07 s / 0.12 on the shot clock), decay 150–200 ms, scaled by incoming speed, as an additive on top of the solved pose. The arms never leave the ball before contact.
  9. **Hit-stop** stays at the human's pick (hard digs only, 1–2 frames, pose only). It's added in T-198 part 2.
  10. **Dive contacts:** the dive's forearm reaches the ball by the same platform IK at the touch.
  11. **Bots and remote players** get the same layer from their drawn ball; never roll back a contact that has already been shown.
  12. **Performance:** skip the procedural layers on frames where `Animator.EvaluationThrottled` is true. PerfProbe target ≤ 0.05 ms per active character on mobile.
- **Rows (new `ReceiveContact.spec`):**
  - a grid of ≥ 405 contact points across the box (the 18-zone table + a dense grid; `receive-contact/measure/` has the geometry scripts) at 30 / 60 / 144 fps;
  - on the contact frame the drawn ball surface is **≤ 0.15 stud from the platform zone** wherever the reach budget covers it, and the cheat is ≤ 0.5;
  - the platform normal is within 20° of the outgoing path;
  - no joint moves > 12°/frame; the feet stay pinned except the allowed slide (≤ 0.4); Balance soles ≥ −0.05;
  - the contact pose lands on the contact frame ±1;
  - **mutations:** the IK on the hands, the contact key back at +0.05, the recoil before the IK, no cheat. Each fails a row.
- **Studio:**
  - `sync_stamp --deep` first;
  - side and gameplay strips for the 9 zones, frames −2 … +3 around contact, own and remote;
  - a **before / after pair for the human** on the same balls.

### T-203 — Re-centre PERFECT and the receive ring on the forearms; stop nearby remote receivers' balls flying through them (human 10:40 AM PST Dec 5; `docs/research/library/RECEIVE_CONTACT.md` §4.2 items 10–11)   [lane C]
- **Status:** **ALL THREE ITEMS IN CODE** (4:25 PM PST Dec 5): items 1 + 3 C 2da5d56 (reviewed OK 2:10 PM), item 2 C 8427c5e (per-speed `near`: 20 / 25-stud remote receives at lag 0.1 now 0 studs past the platform; 15 studs keeps a smaller fly-through, 4.6–4.9 vs 6.0; in-reach delay 0 while sprinting; match logs: 14–19 band 12 % of teammate views, under A-195's 30 % bar). CI green. Owed (lane A, Studio): a lag-0.1 look at a bot teammate ~20 studs away + the T-201 / T-203 ring strip. Then ACCEPTED.
- **Do:**
  1. **PERFECT on the platform sweet spot, not the hip centre** (human pick). Grades are looks and sound only now (9:05 AM), so this is cosmetic.
     - The sweet spot is the forearm midpoint, ≈ 1.4 studs ahead of and 0.2 above the root, rotated with the root. Use `BallPhysicsEditor.RootOffset.Receive` if it matches; say so if it doesn't.
     - Re-centre the same way in `TouchMath.timingGrade` / `gradeTouch`, the client's `TouchCallout.predictGrade`, and the T-201 `ReceiveRing`, so the ring closes where the ball meets the forearms.
     - A well-timed buffered press must be able to grade PERFECT.
     - Rows: the grade table re-pinned, a buffered top-face entry at the sweet spot grades PERFECT, the ring's closing frame matches the predicted grade at 30 / 60 / 144 fps; mutation: the hip centre fails.
  2. **Nearby remote receivers:** today the drawn ball has no BallTimebase delay when a teammate or bot within 18 studs receives, so it flies ~6 studs *through* them for the network lateness and is dragged back. Apply the behind-real-time draw near a remote receiver too (the R-072 rule, with the local player's own reach still exempt), so their forearms meet the drawn ball.
     - Rows: a remote receive at lag 0.1 never draws the ball more than 0.5 stud past the receiver's platform; the local hit tests are unchanged (0 frames off the real path in our own reach).
  3. **The public perfect bit takes the mash cap (A-192, 10:55 AM PST Dec 5).** The server applies `FeedbackMath.mashGrade` to `TouchMath.publicPerfect`'s input only, with a per-player last graded press time kept server-side on `GameClock` and the touch's own `t`. The toucher's own grade and every gameplay rule are unchanged. Clear the per-player entry on leave.
     - Rows: perfect 0.24 s after the last graded press → no public bit; 0.25 s → the bit; a first press has no previous; a player who left and rejoined starts clean. Mutation: `<=` at the edge fails.
- **Hash:** grades and drawing are client / cosmetic, except `TouchMath.timingGrade` on the server, which only labels. State it.

### T-201 — Receive timing ring: a ring on the incoming ball that shrinks to the perfect moment (human pick `receive-assist-ring`: ON by default, 9:05 AM PST Dec 5)   [lane C, view + Studio row by A]
- **Status:** OPEN, **lane C next** after R-196 (C may build the client view; A takes the Studio row in its next batch). Client-only, cosmetic; the hash is unchanged.
- **Why:** the research (`GAMEFEEL_CASE_STUDIES.md` §5 Q3; Super Mega Baseball's shrinking focal ring, Super Mario RPG's timing "!") shows a timing helper teaches the window. The human wants it **on by default** to see how it looks.
- **Who sees it:** only the local player, and only on a ball **they** are about to receive: their team's side, and they're the nearest / assigned receiver (reuse the landing-marker logic). Never on opponents' screens and never before the opponent's contact. It starts after the ball leaves the attacker, so it reveals nothing R5 protects.
- **Do:**
  1. **Pure `ReceiveRing`:**
     - from the drawn trajectory and the player's receive box, compute the time until the ball reaches the **perfect zone** (the same rule the server's PERFECT grade uses);
     - ring radius = lerp(start, end, 1 − t / lead), with lead about 0.6 s; full size → the perfect size exactly at the perfect moment, then a 0.1 s fade;
     - rows at 30 / 60 / 144 fps: the ring closes on the same frame the predicted grade would be PERFECT, within one frame, for straight / lob / spiked balls;
     - nothing when the ball isn't yours or is already past.
  2. **View:** one pooled ring (a flat billboard or SurfaceGui circle) around the ball, thin, in T-188's receive orange. It must never cover the ball (a ring with a clear centre). Hide it on a whiff, a touch, a rally end or a replay.
  3. **Setting:** "Receive timing ring" in the Graphics / Assist tab, **default ON** (the human's pick). No auto-hide streak for now, so he can see it every time; the streak auto-hide is a later option.
- **Done when:**
  - the rows pass, plus a mutation row (a lead-time sign flip fails it);
  - a Studio strip (gameplay camera) of three receives (soft, mid, spike) shows the ring closing on the touch frame;
  - `lune run tools/check_all` passes.

### T-199 — Near-miss cues and a crowd that builds over the rally (`docs/research/library/GAMEFEEL_CASE_STUDIES.md` §3.5, rec. 10; human 8:55 AM PST Dec 5)   [lane A, after T-189]
- **Status:** OPEN, lane A, after T-189 (it needs the crowd bed and the SoundGroups). Client-only, cosmetic; the hash is unchanged.
- **MOVED to Coder C (human 10:00 AM PST Dec 5: "yes"):** C builds all of it after T-189 part C. A only does the Studio audio capture of a long rally and a just-out ball, in a later batch.
- **Do:**
  1. **Rally intensity**, a pure client value from touch count and average ball speed (0 at the serve, rising each touch, capped). It never feeds gameplay.
  2. **Crowd intensity and feedback size follow it**, so the 8th touch sounds bigger than the 1st (Knockout City's Overcharge; FIFA audio's troughs and peaks). Cap the size growth at +15 %.
  3. **Near-miss cues:**
     - a net-tape / antenna "ping" whose pitch follows ball speed (0.8 → 1.3; Rocket League's crossbar ping);
     - a crowd "ohh" when the ball lands just out (within ~1 stud of the line);
     - a let-cord sound on a serve that clips the tape.
- **Done when:** rows for the intensity curve (monotone, capped, reset on a new rally) and the near-miss classifier (in / just out / out); Studio audio capture of a long rally and of a just-out ball; the human's ear on the reel.

### T-200 — Dead-ball spectacle: match-point finish and joust replay (`docs/research/library/GAMEFEEL_CASE_STUDIES.md` rec. 13; human 8:55 AM PST Dec 5)   [lane A, later]
- **Status:** OPEN, **later**: after the rally loop and T-188 / T-189 are final.
- **Do:**
  - **Match / set point kill:** after the ball is dead, a 0.4 s camera push to the landing spot, a team-colour vignette ≤ 20 % of the screen and one unique sting.
  - **Joust in the replay:** 0.35× time for 0.4 s around a joust.
  - Both are **never during live play**, skippable, and behind the Screen-effects slider.

### T-198 — Receives with a kick: the body absorbs a hard ball, and a satisfying sound (human 8:35 AM PST Dec 5, via `master-prompt`)   [lane A]
- **Status:** OPEN, lane A. **Part 1 IN CODE** (52f7034). **Part 2a IN CODE** (6d77c35: R-201 analytic incoming speed + the `SlideBack` knob, default 0). **Part 2b** = the Studio pair + strips, shot after T-202. The hit-stop is C's (T-188 part C, in code); the sound tiers and camera kick are C's (T-189 part C). Client presentation only; the hash is unchanged.
- **Case-study additions (human 8:55 AM PST Dec 5, `docs/research/library/GAMEFEEL_CASE_STUDIES.md` §3.2; queue-all pick):**
  - **Digger-only hit-stop:** 0 on a soft receive, 1–2 frames on a hard dig, × the grade multiplier g (perfect 1.5 / good 1.0 / late 0.7). The spiker gets no hold from the dig.
  - **Horizontal micro-shake** on the hold (Sakurai: grounded contacts shake horizontally): ~0.15 studs × g on frame 1, decaying over the hold. Visual only; the hitbox never moves.
  - **The camera kick points backward**, toward the receiver (the ball pushes you), ≤ 0.5°.
  - **Grade layers (Sekiro deflect vs block):**
    - perfect dig: a bright "ping" layer +4–6 semitones at −6 dB under the thump, 3–4 sparks and a flat shockwave ring;
    - good: the warm thud;
    - late: the thump low-passed (~2 kHz) and −3 dB, a small ring, no "bad" sound.
  - **VFX shape:** a puff that spreads sideways off the forearms (not a burst out of the ball), in T-188's receive colour.
  - **Crowd:** an "ahh" on a hard dig that keeps the rally alive (via T-189's crowd).
  - **Dig slide: build both and show the human (human: "build both and show me and I'll pick").** New knob `Anim.ReceiveRecoil.SlideBack`: 0 = planted, 0.3 = a cosmetic slide of up to 0.3 studs on full-power spikes only, feet re-pinned after. Capture the same Studio strip both ways and send a side-by-side pair; the default stays 0 until he picks.
- **The human's words:** "give the receives more of a kick feeling like if it's a hard spike your arms recoil back with ur body and stuff and give it a satisfying sound".
- **Goal:** a receive should show how hard the ball came in. A hard spike visibly drives the platform and the body back, then you recover. A soft ball stays calm. The sound matches the hit. Why: the receive is the most common touch, and today every receive looks and sounds the same, with the contact key landing 0.12 s late (ANIM_BALL_CONTROL §4).
- **Observed context:**
  - The Receive one-shot keys are `@from` → ReceiveContact 0.12 → ReceiveEnd 0.3 → `@hold` 0.5, with `PinFeet` (T-181).
  - **T-185's receive items belong in this unit:** contact key 0.05, held to 0.10, plus the closed platform. Build the recoil on that timing.
  - `FeedbackMath.touchSound` already has the Incoming tier (Receive / Dive: soft < 50, hard ≥ 90 studs/s, −3 st +3 dB) from T-189 part 0, but it isn't wired.
  - Hit-stop exists for spike / block only (T-162); T-188 plans a 1-frame hold on receives.
- **Do:**
  1. **Pure `ReceiveRecoil.weight(incomingSpeed)`:** 0 below 50 studs/s, 1 at ≥ 90 (a spike), eased between. Use the server-confirmed incoming speed; for our own predicted receive use the drawn ball's speed at contact.
  2. **A recoil layer** added from the contact key, × weight:
     - the platform (shoulders / elbows) is driven back and up;
     - the trunk rocks back;
     - the Root is pushed back and dips;
     - the knees absorb;
     - then it eases back into ReceiveEnd.
     - Starting values **[assumption, tune by eye]**: shoulders +30° back, trunk −10°, Root back 0.2 and down 0.1, knees +12° bend. Peak ~0.06 s after contact, recovered by 0.3 s.
     - **Feet stay planted** (the pin holds). [assumption: no slide back; ask the human if he wants a small slide on the hardest spikes]
  3. **Impact punctuation, scaled by the same weight:** a 1-frame hit-stop on a hard receive (2 frames at weight 1), and a camera kick on **your own** hard receive ≤ 0.5° (T-188's cap, rotation only, never the aim).
  4. **Sound:** wire `touchSound(kind, master, power, incoming)` for Receive. The placeholder tiers are in `docs/art/sfx/receive/`: soft / firm / hard, 3 takes each, all `check_sfx` PASS, plus a listening reel. Upload them (approved folder), pick by tier (soft < 50, firm 50–90, hard ≥ 90), and use a no-repeat take with ±0.5 st jitter.
  5. **Every viewer sees it** on remote players too: it shows the ball's speed, which they can already see, so no power leaks.
- **Done when:**
  - rows: weight curve (monotone, clamped, NaN → 0); the recoil at weight 0 is exactly today's pose; feet drift ≤ 0.03 through the shot; no joint pop > 12°/frame; Balance soles ≥ −0.05; 30 / 60 / 144 fps;
  - Studio strips (side + gameplay camera) at incoming ~40 / ~70 / a full spike: the recoil clearly grows; the hit-stop and camera kick only at the hard end;
  - the three sound tiers play by speed;
  - `lune run tools/check_all` passes;
  - report the tuning knobs for the human's eye and ear.
- **Out of scope:** the touch timing, hitbox, ball path or server; the receive VFX colour (T-188); the perfect-pass grade effects.

### T-194 — Spike and Stillpoint VFX pass 2: wind-up, layered impact, fade, trail; the Stillpoint activation (human 11:30 PM PST Dec 4)   [lane A]
- **Status:** OPEN, lane A. **Parts 1–4 in code; textures uploaded (776f2f3); six-view Studio session RUN (A d1f6e5a, 7:00 AM PST Dec 5): checks (a) ball never covered by an effect after +0.05 PASS (behind / gameplay: hidden by the hitter's own body, raycast-confirmed, not an effect), (b) ZOffset vs net PASS, (c) bloom PASS, (d) texture directions PASS, (e) Lua cost max 0.49 ms (low-end preset not settable from MCP), (f) before / after pairs done.** Owed: 2-client (remote viewer: no core, fixed 2.1 wind-up; a blocker for (b)), the pick ripple via a real click, a low-end phone PerfProbe (human). Two design picks to the human: `spike-impact-scale`, `stillpoint-release-burst`.
- **Read first:** `docs/art/vfx/SPIKE_STILLPOINT_VFX.md` (audit, design, rules, knobs) and `docs/art/vfx/pass2/recipe.json` (**every layer's numbers**: texture, size / colour / transparency curves, LightEmission, lifetime, count, orientation, ZOffset, offset, emit time). Also the `vfx-flipbook` skill (`docs/skills/`).
- **Assets:** upload, as **Image** (T-178 route: Studio MCP `open_cloud_invoke`, `docs\art` folder):
  - `pass2/impact_burst_4x4.png`, `shock_ring_4x4.png`, `stillpoint_lines_4x4.png`, `core_flash.png`, `spark_streak.png`;
  - `docs/art/vfx/run_smear_2x2_v3.png` (it replaces the old sheet for T-170).

  Put the ids in `Config.Anim.Fx.Textures`. Until they are uploaded, the code falls back to today's puff (same behaviour).
- **Build** (client only, cosmetic, hash unchanged):
  1. **Pooled emitters made in Init** (no Instance per contact), in `ContactFeedback` or a new `SpikeFx` / `StillpointFx` view, with pure maths in `shared/FxMath.luau`: the layer timings, the per-viewer distance compensation `clamp(dist / 12, 1, Max)`, the aligned-viewer test (camera forward within `AlignedAngle` of the ball's direction → the ZOffset −8 variant) and the remote fixed charge size.
  2. **Spike:**
     - the wind-up (`charge_lines` + `charge_core` at the hitting hand while SpikeCharge holds, own size from the charge, remote fixed 2.1, `Clear()` at contact);
     - the impact at contact: core (own screen only, 3 frames), then at t = 0.03 the burst + shock ring (VelocityPerpendicular) + 5 sparks on fanned child attachments + the floor ring;
     - all timed under the existing 3-frame HitStop;
     - **the trail:** a speed-gated Trail on the drawn ball for 0.6 s after a spike (`Trail.Width` 0.9 → 0, `Life` 0.15, the pink → violet → clear sequence, LightEmission 0.5), cleared on a new path, practice reset or replay (BallRenderer).
  3. **Stillpoint:**
     - on activation (FreezeController's freeze, including the hitter's predicted one), **tween the grey grade over `Stillpoint.GrayTween` 0.15 s** instead of snapping, and play `sp_core`, `sp_ripple`, `sp_floor` and `sp_lines`. Everything ends before the map tween does;
     - on the pick, a small floor ripple on the chosen cell;
     - on the release, an outward ripple while the saturation tweens back.
  4. **Settings:** behind `ImpactEffects` (on); the core flashes behind `Flash effects` (on; full-screen impact frames stay out). At `SavedQualityLevel` ≤ 3: core + burst only.
- **Rows:**
  - FxMath timing, distance compensation, the aligned test, remote charge size (no power leak), budget counts (≤ 15 particles alive per spike);
  - mutations;
  - reset, death and rally end clear every emitter and the trail (L6);
  - 30 / 60 / 144 fps give the same timings (L5).
- **Studio verification (handbook 08 pose / VFX captures, six views), at 1080p:**
  - front (opponent), side, top-down, behind, the gameplay camera, and 2 clients;
  - distances 8 / 20 / 40;
  - frames at t = −0.2, 0, 0.05, 0.12, 0.22, 0.35;
  - for a full-power spike, a 0.3-charge spike, and a Stillpoint activation + pick + release.
- **Checks to make in Studio, and report:**
  - (a) the ball is never covered after t = 0.05;
  - (b) the ZOffset −8 variant isn't hidden by a blocker or the net (if it is, try −3 and say so);
  - (c) HDR / bloom doesn't wash out the sky (lower the LightEmission if it does);
  - (d) the texture direction under VelocityParallel / VelocityPerpendicular is right;
  - (e) PerfProbe on the low-end preset: under 0.5 ms a frame for the effects;
  - (f) labelled before/after pairs against today's puff (L7).

  Send the pairs to the human, and list in STATUS every tuning value that needs his eye.

### T-189 — Camera, audio and haptics feel (`GAMEFEEL_CAMERA_AUDIO_HAPTICS.md` §3, §6)   [lane A; C may take the pure math]
- **Status:** OPEN. **Part C IN CODE** (C 7bc52b8, 11:35 AM PST Dec 5; A-193; R-204 follow-up). **Part A next in lane A's order:** upload the 71 takes into `Config.Audio.Banks`, wire `FlashGate.tryStart()` + A-193's half-strength reduced flash into SpikeFx / StillpointFx / the rim flash, the Studio pass (aim identical with shake on, strips per action, listening pass, the CameraKick → ScreenEffects migration with a real saved `CameraKick = false`). Earlier: after T-188 (T-187's unshaken-aim fix is in: T-187 ACCEPTED). Part 0 (pure math) ACCEPTED (C 4ffe1e7). **Part 0, lane C, may go now (3:15 AM PST Dec 5): the pure math only.** `shared/CameraMath.shake` (with a helper that applies the shake to the rendered camera CFrame and leaves the aim ray untouched), the `CameraFeel` Config table, and `shared/FeedbackMath.touchSound`, with the rows below (shake at 30 / 60 / 144 fps, the aim-identical row on the math side, volume / pitch rising with power, bounded ±0.5 semitone spread) and mutation rows. No views, no Sound or HapticEffect instances, no Settings tab, hash unchanged. A wires them up in T-189 proper.
- **SPLIT (human 10:00 AM PST Dec 5: "yes", move A's non-Studio work to C):**
  - **Part C (Coder C):**
    - the `touchSound` tier wiring in ContactFeedback (power / incoming / grade / jitter), SoundGroups (Effects / Crowd / UI) with crowd ducking (−4 to −6 dB for 150–250 ms under a heavy spike or stuff), and a pooled no-repeat SfxPlayer (`sound_spec.py --helper` as the template);
    - the camera wiring: `CameraMath.shake` / `fovPunch` / `actionTrauma` into the camera controller, with an aim-identical row, the directional kicks (own stuff 0.8° back; own hard dig per T-198) and never zooming in;
    - the settings: a 0–100 % "Screen effects" slider replacing `CameraKick`, "Reduce flashing", the global ≤ 3 flash starts / s limiter, and effects / crowd / UI volume sliders;
    - every row, with placeholder ids until A uploads. Leave the BodyAnimator and VFX views alone.
  - **Part A (Coder A, after part C lands):**
    - upload the placeholder set (`docs/art/sfx/`, approved folder) and paste the ids;
    - the Studio capture strips and listening notes;
    - one Studio pass that the aim stays identical with shake on.
- **Case-study additions (human 8:55 AM PST Dec 5, `docs/research/library/GAMEFEEL_CASE_STUDIES.md` §3–4; queue-all pick):**
  - **Layered contact audio wired through `touchSound` tiers:**
    - spike: sub thump 60–90 Hz + palm slap + high crack, volume 0.6 + 0.4p, ±3 % pitch jitter, plus a **sweetener layer only at p ≥ 0.7** (NHL);
    - receive: volume 0.45 → 0.8 and pitch 1.0 → 0.9 over soft → hard incoming;
    - block stuff: a hard slap + short ring + crowd roar;
    - set: a short high clean tick (perfect +2 st).
    - The Architect makes the placeholders (all done 9:30 AM PST Dec 5: `docs/art/sfx/`).
  - **Crowd ducking:** −4 to −6 dB for 150–250 ms under a heavy spike or a stuff block (Rocket League's mix approach; the ball isn't made louder).
  - **Camera:** never zoom in (FIFA's lesson); the FOV only widens, ≤ 0.25 s. Directional kicks: own stuff 0.8° pitch pushed back toward your own court; own hard dig per T-198. Optional 0.3° nudge along the ball's travel on your own spike.
  - **Accessibility (needed before more flashes land):**
    - a 0–100 % "Screen effects" slider replacing the on/off `CameraKick`;
    - a "Reduce flashing" option;
    - a **global limiter of ≤ 3 flash starts per second**, with impact frames ≥ 0.34 s apart (WCAG 2.3.1 / XAG 118);
    - separate effects / crowd / UI audio sliders.
- **Camera:**
  - `CameraMath.shake(trauma, t)`: a 3-axis Perlin rotation with trauma²; rows at 30 / 60 / 144 fps.
  - A `CameraFeel` Config table holding the per-action trauma (receive, block, dive, serve, a kill nearby).
  - An FOV punch added on top of the player's FOV setting, capped.
- **Audio:**
  - `FeedbackMath.touchSound(kind, power, incoming, grade)`: volume and pitch tiers plus a random ±0.5 semitone; rows that loudness / weight rises with power, pitch moves monotonically toward `HeavySemitones` (−2 st heavy spike, §3; A-184), and the spread is bounded.
  - Layered sounds per kind, wind-up and pass-by whooshes, the whistle, ambience, a crowd that grows with rally length.
  - SoundGroups (Effects / Crowd / UI), with the crowd ducked under impacts.
  - **Assets (human 7:20 AM): synth placeholders now. DONE (9:30 AM PST Dec 5): `docs/art/sfx/` (README wiring table + manifest.json; 71 takes, all PASS).** The Architect generates the placeholder set with the game-sfx skill into `docs/art/sfx/` (the approved upload folder), all `check_sfx` PASS, plus a manifest. A uploads them and wires them in. The human swaps in real sounds later, after A/B listening (the reel goes in HUMAN.md).
- **Haptics: DROPPED** (human 7:20 AM PST Dec 5: "don't build it"). No HapticController and no setting.
- **Settings tab:** a screen-shake slider (migrating `CameraKick`), a Flash effects toggle, an Audio section and ReducedMotion defaults. Comfort caps as in §4. **Shake default (human 7:20 AM): subtle and ON:** own spikes, blocks and hard digs, plus a lighter shake when a big spike lands within ~15 studs of you.
- **Accept:**
  - the aim is identical with shake on and off;
  - a capture strip per action;
  - each value the human has to tune is listed in STATUS (by ear / eye / hand).

### T-188 — Impact recipe system (`GAMEFEEL_IMPACT_VFX.md` §3, §6)   [lane A]
- **Status:** OPEN. **Part C IN CODE** (C 3c48e8a, 10:55 AM PST Dec 5; A-191, A-192). **Part A views slice 1 IN CODE 9:07 PM PST Dec 6** (C 10aa0e4, scheduled run): `ContactFeedback.Impact` → `SpikeFx:Touch`, every touch on the pooled pass-2 rigs in its palette, sized / timed / faded by its tier (`SpikeFxModel.touchView`, `spread`, `fade`), the graded layer on the echo, the public marker, our own body flash + the perfect spike's 1-frame rim, every white core behind `FlashGate` × `FlashLimit.intensity`; the puff skipped for published live touches once `SpikeFx:Draws`; dormant until the upload. Row 11 + 8 / 8 mutants. **R-224 (major, C):** the body flash / rim never show (a second gate ask in the same frame) and the rim timer starts at the echo, not the first drawn frame. **A-223:** per-touch cap ≤ 12 (8 sparks kept). **Slice 2 (C, after R-224):** the shapes (Star glint, sideways receive puff, net-plane stuff shockwave, heavier trail + crackle at p ≥ 0.85). **Part A Studio strips** in lane A's order. All visual, client only, hash unchanged.
- **Part A views slice 2 IN CODE 1:13 AM PST Dec 7** (C e5fac9a; CI green): the per-touch shapes on the uploaded pass-2 layers (no new texture / layer / particle; ≤ 12 a touch, A-223); hash unchanged. **1:15 AM detail:** pure `SpikeFxModel.shapes` (Star: the sparks an even star at StarDeg 70 off v_out, rigs fan 8 = `sparkFan`, the recipe's 5 directions kept via `fan`; Flat: the receive burst upright (`FacingCameraWorldUp`) with `Squash` −1, wider than tall; Band: the block burst `Squash` −1.5, sparks radial in the net plane, the stuff-only net-plane ShockRing 1.5 × the spike perfect ring for 0.15 s); Squash / Orientation / Rotation set on every emit (pooled rigs); `trailLook` (charge from the drawn path's v0 ≥ 0.85 → width × 1.5, life × 1.33 = 0.2 s, a 30 /s crackle in the spike colours, cleared with the trail); row 13, 6 / 6 mutants. Squash −1 / −1.5, StarDeg and the 1.5× ring are judged in A's strips (one Config line each); watch there whether a pooled rig's Squash / Orientation change restyles an earlier touch's live particles.
- **9:20 PM rebalance:** the part A **view code** (SpikeFx / StillpointFx / rim flash reading `ContactFeedback.Impact`, `FlashGate.tryStart()`, `FlashLimit.intensity`) moves to **lane C** (part C is done, so the 10:00 AM file rule no longer splits these files); A keeps the Studio strips and uploads.
- **SPLIT (human 10:00 AM PST Dec 5: "yes", move A's non-Studio work to C):**
  - **Part C (Coder C, first):**
    - all the logic: `FeedbackMath.impactTier` rows with power × grade hold (`floor((2+3p)·g)`, cap 6) and remote × 0.5 / teammate × 0.75;
    - stuff block: blocker 3, spiker 5; the joust;
    - the HitStop wiring for every kind, digger-only;
    - the two-layer confirmation (neutral on predict, graded on echo, skip the sparkle when the echo is later than 150 ms);
    - anti-mash (second graded press within 0.25 s caps at good);
    - the public perfect marker *decision* (who sees what, at what scale) as a pure function, plus every row.
    - C changes no VFX view file (SpikeFx / StillpointFx / ContactFeedback's emitter code). C exposes what the views need, e.g. `ContactFeedback:Touch` gets a resolved tier table.
  - **Part A (Coder A, after part C lands):** the views:
    - the per-touch colours on the pass-2 sheets;
    - the sideways receive puff, the net-plane stuff shockwave, the perfect glint / sparks / ring, the public sparkle view;
    - the heavier trail at p ≥ 0.85;
    - the 1-frame rim flash;
    - plus every Studio strip.
- **Case-study additions (human 8:55 AM PST Dec 5, `docs/research/library/GAMEFEEL_CASE_STUDIES.md` §3–4; queue-all pick):**
  - **Hit-stop by power × grade, body only, capped:** spike `floor((2 + 3·p) × g)` frames, cap 6, with g = perfect 1.5 / good 1.0 / late 0.7. Set: 0–1 (perfect only). Receive: per T-198. **Remote viewers see the hold × 0.5, teammates × 0.75** (Smash's player-count factor). Never the ball or the sim.
  - **Stuff block: both bodies freeze, the spiker longer (human pick):** blocker 3 frames, spiker 5. Soft block touch: blocker 1–2, spiker 0. Joust (simultaneous hands): both 4.
  - **Grade layers on every touch:** perfect gets one exclusive layer that good never has (spike: 6–8 sparks + "ping" crack; dig: per T-198; set: a 4-point mint glint on the ball). Good uses a *different* timbre or shape, not the perfect one at lower volume. Late removes layers, never adds a "bad" one; off-timing callouts stay neutral (no red).
  - **Two-layer confirmation:** a neutral predicted thump + burst on the input frame; the grade colour, callout and perfect layer on the server echo; if the echo arrives later than 150 ms, skip the sparkle and keep the callout.
  - **Public perfect marker (human pick: yes):** teammates and spectators see one tiny silent sparkle, at remote scale, after a PERFECT dig or set. It shows after contact only, so it reveals nothing early. The grade text stays private.
  - **Per-touch shapes:** the receive puff spreads sideways off the forearms; a stuff block gets a flat shockwave in the **net plane** at the hands (~1.5× the spike puff, 0.15 s, stuff only).
  - **Power after contact:** a heavier trail plus crackle at p ≥ 0.85 (no yellow; nothing before contact).
  - **Perfect-spike impact frame:** a 1-frame high-contrast rim on the hitter's **own body only**, never full screen. Behind the Flash setting (rename it "Hit flashes") and the global flash limiter (T-189).
  - **Anti-mash:** a second graded press within 0.25 s of the previous one caps at "good" (check against `OwnRetouchGuard` 0.15 s).
  - **Sakurai micro-touches inside the spike hold:** the hitting arm drifts very slightly along the hit; never the ball.
- **HUMAN DECIDED (7:20 AM PST Dec 5): every touch gets its own colour,** with smaller layered effects scaled to the touch.
  - **Reuse the uploaded pass-2 sheets.** They are luminance-only with the dark rim baked in, so the colour comes from each layer's ColorSequence. No new textures, no recipe.json edit.
  - **Palette** (hot core → inner → mid → outer; every sequence cools as it ages, like the spike):

    | touch | hot core | inner | mid | outer |
    |---|---|---|---|---|
    | spike (unchanged) | #FFFFFF | #FFE0F4 | #FF5FC8 | #9B4DFF |
    | block | #FFFFFF | #D8F8FF | #3FD0FF | #1E6BFF |
    | receive / dig / dive | #FFFFFF | #FFE6CC | #FF9A3C | #D2452A |
    | set | #FFFFFF | #DDFFF0 | #3FE0A0 | #129C6A |
    | serve | #FFFFFF | #F2F6FF | #B9C8FF | #7487C8 |

    **Set is mint, never gold:** gold reads as the yellow ball, which is why the spike went pink.
  - **Sizes** come from the tier function (spike > block > serve > set > receive), with the new shapes and the Pass-2 rules for distance comp, aligned ZOffset, ball never covered, and ImpactEffects / Flash / low-quality gates.
- **The tier function:** `FeedbackMath.impactTier(kind, speed, grade?, isLocal, dist)`, pure, with its values in `Config.Feedback.Impact`. Specs: the hierarchy (spike > block > serve > set > receive; perfect > good > late), remote ≤ local, and mutations.
- **Effects:**
  - the burst flipbook (`VFX_ART` §4) plus streak sparks (`VelocityParallel`), drawn **behind the ball**; the old puff stays only as the low-memory fallback;
  - **ball squash**, which needs a mesh ball because a `Shape = Ball` Part stays uniform;
  - a speed-gated trail, cleared on hide, new path, practice reset and replay, with the spike tint;
  - **hit-stop by tier:** dive added, a 1-frame hold on set and receive, both players hold on a stuff block, plus a vertical micro-shake;
  - a flash on our own character (a Highlight, ≤ 8 % lift);
  - a small camera kick on our own stuff block and on a hard perfect receive (≤ 0.5°);
  - remote effects scaled down;
  - an `ImpactEffects` setting.
- **Accept:**
  - 30 fps captures of every recipe row, local and remote;
  - a frame check that the ball is never covered;
  - phone PerfProbe numbers within §5's budget.

### T-186 — Defense and athletic animation pass (`docs/research/library/ANIM_DEFENSE_ATHLETIC.md`)   [lane A]
- **Part A dive slice adds (A-249 (d), 2:04 AM PST Dec 8):** a dive **arm reach toward the contact p0** within the Dive pose (IK on the arms only; the body stays on its lunge path): bot / remote dives touch 3.3–7.4 studs ahead of a 1.0–2.4 arm reach today (A-231 (a)). Bar: the A-249 surface gap ≤ 1.0 (median, n ≥ 20, dives alone), ≤ 720°/s, no limb through the floor.
- **Part C slice 3 (§5 sprint + §6 recharge) IN CODE 9:22 PM PST Dec 7** (B c119e37; CI green 9:36 PM): Sprint lean Root −4 / Waist −8 / Neck +10 with pure `PoseMath.sprintLeanWeight` (settled over BlendIn: 90 % in 7 frames at 60, was 1); Recharge Neck −16, Breath WaistLift 5.5 / Shrug 0.10 with the base refit (passes `rechargeFails` at 25 breath points), `Breath.FullRate` 0.45 + `PoseMath.rechargeBreathRate`; new `RechargeDrop` pose + one-shot (0.06 lower, legs by legIK, PoseGuard-clean, ≤ 720°/s). `tests/AthleticPass` 6 rows, 12 / 12 mutants; hash unchanged. **Deviation accepted:** both RechargeDrop segments Linear (the eased ones broke 12° a frame). **Part A owes (wiring, from B's STATUS):** BodyAnimator keeps `st.sprintW` and calls `sprintLeanWeight` (grounded = not airborne and not Dive; reset on CharacterAdded); `rechargePose` must move to a stored phase (`advanceBreathPhase`) **before** the rate varies or the breath jumps; remote stamina may not replicate (fall back to time in the hold); the Stance → Recharge blend already dips a sole to −0.121 (pre-existing: a T-181 foot pin or a Root-first blend); Studio strips: §5 walk → Shift → release → jump → land at 60 fps, §6 palms at 12 breath points + a 15 s rate strip, RechargeDrop from Idle and Stance. Not done (by design): §5's cut / bank term (T-182), idle fidgets (need the human's OK).
- **Part C slice 2 (the dive) IN CODE 7:13 PM PST Dec 7** (B edffccf; CI green 7:54 PM via 20180b1): §3 retime (PushOff 0.16 / KickRise 0.20 / new ContactHold 0.30 / Land 0.34 / Slide 0.40 / KickPeak 0.47; get-up 12 frames at 30 fps), the moving `DiveContactHold` (the contact reads on ≥ 2 drawn frames at 30 fps), kick knee straight, `HitStop.Shots.Dive` + `diveContactAt` (part A arms it); reach held at 161 (+3 hold) for the floor row (Q-190 → **A-245**); DiveRetime 5 rows, 8 / 8 mutants; hash unchanged.
- **Part C slice 1 (the block) IN CODE 3:40 AM PST Dec 7** (C 57d4733; CI green 3:53, covers 5551ea7): new pure `BlockMotion` by the set_block audit (T-210 item 3; newer than this task's press / BlockFall: A-230), BlockTakeoff / BlockPress / BlockRecoil / BlockSoft / BlockLeanReach, 4 TuneList keys; BlockPass 9 rows, 10 / 10 mutants; hash c266769b unchanged. Part A wiring per STATUS-C.
- **Status:** OPEN, lane A, after T-185. Visual only; items tagged GAMEPLAY there are not part of this task.
- **SPLIT (9:20 PM rebalance):** the pure parts (Config keys, helpers, FK rows) are in the **SHARED POOL** (any dry lane, via CLAIMS); the BodyAnimator wiring and Studio stay lane A.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Case-study addition (human 8:55 AM PST Dec 5, `docs/research/library/GAMEFEEL_CASE_STUDIES.md` §3.3):** on a stuff block **the spiker reacts too**: a cosmetic recoil on landing, paired with T-188's 5-frame spiker hold. The blocker's press + recoil as planned.
- **Block:**
  - apex lean toward the net with a slight pike (Root −9, Hips +12, Knees −12, Wrists 20);
  - the press 40 % harder with a recoil (Duration 0.22);
  - a new `BlockFall` layer, so the ~20 frames in the air aren't frozen;
  - `BlockReadyArmFloor` 0.6 with the hands at 85, so the "will block" tell survives moving along the net;
  - the lean-reach additive (§2).
- **Dive:** a `ContactHold` key; `RecoverTime` 0.4 (the get-up is a rushed 9 frames today); the dive goes into `HitStop.Shots`; the reach to 175 with a straighter kick; and `DiveLags` that are actually visible at 30 fps (§3).
- **Sprint:** the lean starts at the Root (−4), and the sprint weight is filtered so it doesn't pop in 1–2 frames on Shift or landing (§5).
- **Recharge:** the breath slows as stamina fills (§6).
- **Not without the human's OK:** idle fidgets (HUMAN.md).
- **Accept:** handbook 08 pose captures (six views) plus each test in the note.

### T-185 — Ball-control animation pass (`docs/research/library/ANIM_BALL_CONTROL.md`)   [lane A]
- **Part C IN CODE 2:15 AM PST Dec 7** (B df94578; CI green via 0e54700): set / back-set extension key 0.06 (Linear), BackSetFollow + ServeDraw (no dead holds), ServePunch / ServeStop root + off-arm roll, pure `ContactSnap` (wiring with T-210 part A, lane A); 6 rows, 10 / 10 mutants; hash c266769b unchanged.
- **Status:** OPEN, lane A, after T-184. Visual only; there's no contact-time, hitbox or travel change.
- **SPLIT (9:20 PM rebalance):** the pure parts (Config keys, helpers, FK rows) are in the **SHARED POOL** (any dry lane, via CLAIMS); the BodyAnimator wiring and Studio stay lane A.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Case-study addition (human 8:55 AM PST Dec 5, `docs/research/library/GAMEFEEL_CASE_STUDIES.md` §3.4; the receive keys moved into T-198):** **snap the set's hands to the contact moment** (Hi-Fi Rush beat interpolation). Re-time the approach so the contact pose lands on the touch, within 0.75×–1.33× speed, so a slightly off press still looks clean and the grade says it was off. Pairs with the contact key at 0.06.
- **Contact keys land late:** the receive contact key moves to **0.05**, held to 0.10, and the set extension to **0.06**. Today they arrive 0.12 s after the ball has left (the serve already does this, A-044).
- **The set window:** SetReady shoulders (130, 35, −60), elbows 80. The hands go above and in front of the forehead, 2.29 apart; today they're on the ears.
- **The bump platform:** stance shoulders (53, −30, −20), so the hands are 1.14 apart, not 2.53.
- **Float serve:** a new `ServeStop` key holds the "high five" before the arm drops.
- **Split step:** 0.2 s, deeper and wider. Its cue is visual only; moving it to the opponent's contact is in §3.
- **Not possible:** ready and stance depth are at their limit (the dive spec and Balance.spec); leave them.
- **Architect owes:** the ANIMATION_RESEARCH §2 / §10.2 / §10.3 sheet rows (contact times, SetReady targets) and the `tools/pose_harness` targets (the C rows), before A starts.
- **Accept:** the §6 capture tests (six views, hitboxes off) and every spec green.

### T-184 — Attack animation pass (`docs/research/library/ANIM_ATTACK.md`)   [lane A]
- **Part A slice 2 DONE 3:09 AM PST Dec 8** (A 36c7026, Studio captures, no code: spike release → touchdown at 30 fps; SpikeLanding with / without: low point +0.450 vs +0.198 s, worst joint after touchdown 334 vs 513°/s). **Part A slice 1 IN CODE 2:37 AM PST Dec 8** (A 7a8558c, CI green 3:09): the landing edge plays `PoseMath.landingShotFor` (a spike lands into the slow-sink SpikeLanding, low 0.45 s; plain jumps into Landing 0.20 s); SpikeLanding from the touchdown pose (A-246 leftover in) at h 7 / 9 / 13 / 14.8 × LandScale: worst 372°/s; live ≤ 292°/s after touchdown. A flagged the touchdown-frame foot snap (679–1666°/s) → **R-233**. Slice 2 owes the captures / strips.
- **Status:** OPEN, lane A, after T-183. Visual only unless marked.
- **Part C IN CODE 1:13 AM PST Dec 7** (B 7fae68c; CI green via e5fac9a): attack pass keys with the attack_serve audit's corrections (`Anim.SpikeWindupFirstArm` 0.9, pure `PoseMath.SpikeHittingArm` + the wind-up arm weight); hash unchanged. Part A (wiring + Studio) stays lane A. **1:15 AM detail:** Takeoff V 160 / roll 20 + ankles −45 held to 0.22 (Duration 0.40), FlightFall knees −22 / hips 18 / ankles −20 / roll 35, the off arm folded in front of the chest (S10), tuck hold 28, Landing roll 20, the jump-serve toss crouch → rise, the slow-sink `OneShots.SpikeLanding` + pure `PoseMath.landingShotFor` (not wired); `tests/AttackPass` 11 rows, 11 / 11 mutants; T-211's corrections win over T-184's cock / contact / feint / jump-serve values. **Deviations accepted:** the hold key 0.22 (not 0.18: A-221 moved the arrival to 0.15), Hips 18 (15 stepped the feint landing 12.03°), and the early-bow bar (on T-211's cock, 0.9 at 0.13 s gives elbowBack 0.15–0.22, so the row asserts ≥ 0.12; the strict 0.25 needs ≈ 0.97, which stalls the arm 0.13–0.5 s). **Part A judges the bow:** a blind reader names the cock from behind at 0.13 s; if not, raise `SpikeWindupFirstArm` toward 0.95 and report the stall. **R-226** (B): BlockLanding's 12.59° frame + the FlightFall comment.
- **SPLIT (9:20 PM rebalance):** the pure parts (Config keys, helpers, FK rows) are in the **SHARED POOL** (any dry lane, via CLAIMS); the BodyAnimator wiring and Studio stay lane A.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Spike wind-up:**
  - new `SpikeWindupFirstArm` **0.9** (small code), so the bow-and-arrow cock shows by about 0.13 s. Today it only completes at about 0.41 s, so a quick spike never shows it.
  - `RightShoulder.roll` 125 (elbow up);
  - `Waist.roll` −12.
- **Contact pose:** `Waist.roll` +15 and `Root.pitch` −12, so the shoulder line tilts about 1.1 studs (it reads as a straight "I" today); the off arm gets roll 25.
- **Feint, bugs from the code reading:** the contact key moves 0.20 → **0.10** (the hand trails the ball by 2–4 studs today); add the missing `Cocking` and `Slerp` (a 15° pop today).
- **Takeoff:** hold the stretch to 0.18 s with the arms open in a V. `FlightFall` gets straighter legs.
- **Jump serve:** use `ServePunch` / `ServeFollow` instead of the Spike / Feint keys; the toss gets a crouch then a rise. **Keep the 0.08 release key** (remote sync).
- **Not in this task, the human's calls:** the spike landing timing, and a minimum cock time (gameplay).
- **Accept:** handbook 08 pose captures, the §2 sequence strip at 30 fps, and FK rows for the feint contact.

### T-183 — Staging: poses read from our camera and for opponents (MOTION_STAGING_CAMERA §6–§8)   [lane A]
- **Status:** OPEN, lane A, after T-182.
- **Part C IN CODE 11:43 PM PST Dec 6** (B 0ed020a; CI green): staging keys, pure (BackSetExtend Waist 15 / Neck 35; DiveContact RightHip −25 …); hash unchanged.
- **SPLIT (9:20 PM rebalance):** the pure parts (Config keys, helpers, FK rows) are in the **SHARED POOL** (any dry lane, via CLAIMS); the BodyAnimator wiring and Studio stay lane A.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Do (§7, all TUNE):**
  - **SpikeCocked:** `LeftShoulder.roll` 35 (the off arm clears the head from behind), `LeftKnee` −55.
  - **Block:** `Shoulders.roll` 18. The arm gap becomes 1.24 studs, readable at 30 studs.
  - **BackSetExtend:** `Neck` 35, `Waist` 15. **Caution (ANIM_BALL_CONTROL §5):** on its own this makes BackSet's worst Balance.spec margin worse (−0.591 → −0.644). Land it only after T-181's foot pin (or T-115), or with a deliberate `KNOWN` update explained in STATUS.
  - **ReceiveEnd:** Root offset (0, 0.05, −0.3), a visible up-and-forward push.
  - **DiveContact:** `RightHip` −25. Check A-068's exception.
  - **Remote spike:** when a remote swing arrives without its cock having been seen, start it from the `SpikeCocked` key, so opponents always see a wind-up (small code).
- **Accept:** handbook 08 "Pose captures" (six views); a blind reader names all six actions from our camera and from the far opponent view.
- **Not in this task:** the camera changes and the hitbox visuals belong to the human (HUMAN.md).

### T-182 — Acceleration lean and drag (MOTION_WEIGHT_BALANCE §3.4–3.5)   [lane A]
- **Status:** OPEN, lane A, after T-181. **Part C IN CODE 9:07 PM PST Dec 6** (B 91b45ff, scheduled run): pure `shared/AccelLean` (second-order filter on the root's ground acceleration, stepped with the exact constant-input solution so 30 / 60 / 144 agree; Root pitch / roll, stop knees, shoulder / wrist drag, Neck takes the lean back), `Config.Anim.AccelLean` (the spec's numbers + Drag 0.06, DragMax 15, HeadHold 1, MaxDt 0.25, SnapSpeed 80), 11 TuneList keys, 9 rows, 7 / 7 mutants; hash c266769b unchanged. Numbers re-derived here (ζ 0.5, ωn 18.85 rad/s: a 0.05 s sprint start clamps at 12°, the second lobe is e^(−ζπ/√(1−ζ²)) ≈ 16 % of the first ≈ 4–5°, < 1° by ≈ 0.35 s), matching B's 0.13–0.17 s at ≥ 8°, one 4.2–4.9° overshoot.
- **Part A (wiring) notes from the part C review:** step it per rendered frame from the root's ground velocity for players and bots; reset on CharacterAdded / death / teleport / practice change / the freeze. **Fade its weight to 0 (over ≈ 0.1 s) wherever the feet are planted by a solver** (the receive body layer / `ReceiveContact`, Set / BackSet / Serve one-shots with T-181's foot pins) **and in the air**: an added Root pitch under planted feet makes them skate, the thing R-223 just measured. Apply it before `footPlant` where both run. Studio strip as the task says.
- **SPLIT (9:20 PM rebalance):** the pure parts (Config keys, helpers, FK rows) are in the **SHARED POOL** (any dry lane, via CLAIMS); the BodyAnimator wiring and Studio stay lane A.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Do:**
  - New `Anim.AccelLean = { PerAccel = 0.12, Max = 12, Bank = 0.08, Freq = 3, Damp = 0.5 }`. A second-order filter on the root's ground acceleration adds Root pitch (forward on a start, back on a stop) and roll into turns; on a stop the knees add −10.
  - Drag from the same filter: shoulders pitch −k·a, wrists lag twice as much, and the neck compensates so the head stays steady.
  - Visual only, with no gameplay or hash effect. **No new flag** (the ledger is at the cap): `Max = 0` turns it off.
- **Rows:**
  - filter step responses at 30 / 60 / 144 fps agree (L5);
  - reset, death or teleport clears the filter state (L6);
  - bots get the same layer.
- **Studio:** a side 60 fps strip of a sprint start and a hard stop: ≥ 8° extra lean for about 0.15 s, one overshoot, settled within 0.4 s; the hands trail ≥ 10°.

### T-181 — Landings and grounded weight (MOTION_WEIGHT_BALANCE §3.1–3.3, §3.7)   [lane A]
- **Status:** OPEN, lane A, after T-180.
- **Impact pass (human 9:00 PM PST Dec 5: "for more impact / better game feel go ahead and bypass it, apply this to all animations"):** push this move's extremes (anticipation, contact, follow-through, landing) past the §8 limits where it adds impact, within T-214's guards (no wrong-way hinge, no limb through the body, no backwards arm, ≤ 12° a frame); numbers per key; with / without capture for the human.
- **Do:**
  1. **Landing / BlockLanding:** Hips 55 → **70**, Knees −55 → **−75**, Root Y stays −0.5. The soles stop sinking (−0.22 → about −0.04).
  2. **`Anim.LandScale = { RefVy = 73, Min = 0.4, Max = 1.3 }`:** scales the landing offset by impact speed, with spike landings ×1.25 and a QuadInOut recovery.
  3. **Pin the feet in grounded one-shots** (Receive, Set, BackSet, Serve): `legIK` locks each sole at the shot's start.
  4. **Weight onto the balls of the feet:**
     - `Stance` Root pitch −14;
     - `BlockReady` −8;
     - the standing `Dip` Root −18 and Waist −20;
     - `Approach` hips +10.
- **Rows:**
  - Balance.spec margins;
  - landing sole height ≥ −0.05;
  - a foot-drift row ≤ 0.03 stud during a receive;
  - the scale clamps at Min / Max.
- **Studio:**
  - a strip of hop / block / spike landings, with root dips of about 0.2 / 0.5 / 0.65 stud;
  - a side capture at the 0.08 key;
  - a receive foot trace.

### T-180 — Run pass 3: exaggerate the sprint like the clip (human 8:10 PM PST Dec 4)   [lane A]
- **HUMAN DECIDED (6:00 AM PST Dec 5, pick `run-lean`): "Follow the clip" → more upright.** **Part 4 (A, next after the T-181 Studio session):**
  - Start.Lean −55 → about **−42** (the clip's f9 trunk ≈ 40°), with End.Lean re-fitted to keep the rise through the hold;
  - re-fit the foot rows (row 5 / 18; still "touch, don't skate");
  - re-check row 19 (forward hand below the head centre);
  - one Studio session with the same clip-camera method as part 2 / 3. **Bars:** head visible at all four frames (≥ 40 of 162 rays), head / hip within 10 % of the clip at ≥ 3 of 4, silhouette w/h within 15 % of the clip, head bob ≤ 6 %, 1-frame touches. Send the new clip | ours pair image.
  - `Anim.RunCycle` stays 0 until the human sees the pair and says turn it on.
- **HUMAN (7:46 AM PST Dec 5, pick `run-on`): "Lower the front arm first."** **Part 5 (A, next after T-188 part 1):** at the step-A keys (f9 / f13), lower FrontShoulder so the forward upper arm sits at **chest** height, below the chin, like the clip. Pull the forearm a little across the chest (not the full crossing), and keep FrontArmOut ≥ 10 so the splay still reads from behind. Re-run the clip-camera rays (aim ≥ 30 at f9 / f13), keep head bob ≤ 6 % and 1-frame touches, and send the new clip | ours pair. `Anim.RunCycle` stays 0 until the human sees it.
- **Status:** OPEN, lane A. **Part 1 (keys + hip curve + snap + RateExp, offline) in code** (A 8b3f3a2, CI green, 3:30 AM PST Dec 5; A-183: row 18's "touch, don't skate" bar replaces 0.1 stud). Next: part 2 (Studio pairs, claimed 5627a2c); a foot-lock part 3 only if the frames show a slide. Research: `docs/research/library/MOTION_POSE_DESIGN.md` §1–§5.
- **Why:** the human says ours is "a lot less exaggerated: the limbs are further out and he's tilted further down". The measured causes, most important first:
  1. Every limb moves in one plane: no hip or arm splay, and the back arm is crossed in behind the body.
  2. The fit matched angles from the wrong camera (head height, not the clip's hip height) and stopped at pass 2.
  3. The R15 arm hides the torso.
  4. The neck holds the head up on top of the shape.

  Joint limits are not the cause.
- **Do (§4 values, all TUNE):**
  - Lean −55 / −53; Waist −6 / −8; Neck 14 / 12.
  - FrontHip 92 / 118; BackHip −33 / −37.
  - FrontShoulder 148 / 143; BackShoulder −45 / −45; **BackArmCross +20 / +22**.
  - FrontAnkle −20 / −45; BackAnkle −50 / −50.
  - New key fields **`FrontArmOut` +20 / +25** and **`HipSplay` +12 / +12** (shoulder / hip roll) in `RunCycle.keyPose` and `KEY_FIELDS`, with rows. Add cos(roll) to `RunCycle.drop` if a roll goes over 15°.
  - Every value stays inside §8. Keep `HipExtendMin` at −40 unless the back leg can't reach flat; then −45 is allowed for the run only.
- **Added by the complete research (8:40 PM; MOTION_ROOT_FEET_SPACING §4, MOTION_WEIGHT_BALANCE §3.6, MOTION_STAGING_CAMERA §7):**
  - `End.Lean` **−46** instead of −53: the trunk rises as the hips sink, as in the clip.
  - **`Bob` 0.2 / `BobEase` 2.** The hip curve is decoupled from the floor pin (`drop` stays only as a floor), so the front foot lifts after the snap instead of skating about 6 studs per hold. A floating front foot seen from the high camera is the human's call (try Bob 0.35).
  - **Snap root:** lerp the two keys' heights, plus `SwingTuck` 90°, so the swinging foot clears the floor. This kills the +1 stud hop.
  - **`RateExp` 0.5**, so the stride shortens below sprint speed.
  - Splay, because sideways motion is what reads from behind: `HipSplay` **15** (add cos(roll) to `drop`), `FrontArmOut` **30**, and a Root roll of ±4° toward the stance leg.
  - Tests:
    - a head-Y trace peak-to-peak ≤ 6 % of height;
    - a world-space foot trace: no planted foot moves more than 0.1 stud;
    - no hop at the snap.
- **Studio (8 · Studio sessions, pose captures; six views), plus three cameras:**
  - the clip's camera, eye at **hip height**, horizon through the hips;
  - the side view;
  - the gameplay camera.

  Make labelled pairs (clip | ours) at f1 / f5 / f9 / f13, plus a **filled-silhouette** overlay row.
- **Accept on silhouettes:** at least 3 of 4 limbs clear of the torso in each hold, hip height within 10 % of the clip's, and the head on the line of action. No foot below the floor (FloorGuard rows still pass). Report the knob values read back.
- **Then:** send the human the pair image. Switching `Anim.RunCycle` on remains his call.

### T-178 — Assets through Studio MCP `open_cloud_invoke` (plan A1; docs/plans/TOOLING_AND_USAGE_PLAN.md)   [lane A]
- **Status:** OPEN, **lane A, first thing after it is back** (after the R-193 / T-173 Studio rows). The human approves the upload folder once in Studio's MCP permissions.
- **Do:**
  - Upload `docs/art/vfx/test_frame_order_2x2.png`, then `run_smear_2x2.png`, as **Image**, not Decal (a Decal id doesn't load in texture properties).
  - Put the ids in `Config.Anim.Smear.Sheets`, plus a STATUS line with each asset id and the file's sha256.
  - Studio row: a ParticleEmitter with Grid2x2 / OneShot plays the frames in the order 1 2 / 3 4.
- **Never:** publish the place, or upload anything outside `docs/art/**`.

### T-177 — Live report reads with its own read-only key (plan F2)   [lane C, after the human makes the key]
- **Status:** BLOCKED on the human's key (HUMAN.md).
- **Do:** repoint `live-report.yml` to the new secret `ROBLOX_LIVE_READ_KEY` (`universe-datastores` objects read + list, live universe only). The existing `ROBLOX_API_KEY` stays as it is for engine tests.
- **Acceptance:** the next scheduled run reads at least 1 match, or reports "0 matches" for a real reason, not a 403. The key appears in no log.

### T-174 — Measure usage, then an idle gate in the coder loops (plan U0 + U1)   [lane C; the human restarts the loops]
- **Status:** **ACCEPTED** (part 1 C 450d06f + 774d2e4; part 2 U1 idle gate C c847dd1, CI green, 3:30 AM PST Dec 5; live once the human restarts the loops). Archive at the next scheduled run.
- **Part 1, measure (U0):**
  - `lune run tools/iter_report` per lane over the last 7 days: iterations, IDLE count, input / output / cache-read / cache-write tokens, and tokens per accepted unit.
  - Put the table in STATUS-C and repeat it weekly. This is the baseline for every later saving claim.
- **Part 2, idle gate (U1, with the Reviewer's wider wake list):**
  - In `tools/coder-loop.ps1` (and `.sh` if it exists), IDLE backs off 2 → 4 → 8 → 15 min.
  - Between sleeps it costs 0 tokens: a `git fetch` plus `git diff --quiet <lastSeen> origin/main -- coord/architect/TASKS.md coord/architect/REVIEWS.md coord/architect/ANSWERS.md coord/architect/RUN_REQUESTS.md coord/PROTOCOL.md tools/coder-prompt.md coord/coder/CLAIMS-*.md coord/HUMAN.md`, plus a failed head check-run on main through `gh api`.
  - Any hit wakes the lane at once. A STATE-only commit never wakes it. Keep the last-seen sha per lane in `.cache/`. Run at least once every 15 min regardless.
- **Acceptance (dry-run log):**
  - a STATE-only Architect commit causes no iteration;
  - a new TASKS line wakes the lane within 60 s;
  - a CLAIMS release wakes it;
  - a red main wakes it;
  - after 3 IDLE results the wait is 8 min.
- **Restart:** the human restarts the loops once (HUMAN.md).

### T-173 — Bot hitters turn toward their aim: the body shows the committed spike direction, behind `Bot.AimTurn` 0 (A-165 option 2, A-179; Architect 3:07 AM PST Dec 4)   [part 1 lane B, part 2 lane C, Studio lane A]
- **Status:** OPEN — **part 1 lane B** after T-171.6; **part 2 lane C** after R-193 (tools + the one logging line named below; C stays out of
  BotBrain / BotDriver). Studio rows → lane A's next batch. Ledger: `Bot.AimTurn` is the **4th undecided flag (= the cap of 4)**; allowed.
- **Why (A-165):** bot hitters always face the net, so a human blocking against bots has no body to read. A human with shift lock faces his
  aim; bots should give the same cue. This is a readability feature for humans, not a bot-strength one, so the bar is **no harm**, not "pays".
- **Rule of the turn (declared now; nothing else changes):**
  1. Only a **bot's attack task with an aim commit** (`task.aimCommit`, A-054; the commit is at `contactAt − (Bot.AimCommit + Bot.AimCommitPerLevel
     × (1 − d))` = 0.15 s at d 1, 0.25 s at d 0). No commit (Stillpoint attack, jump serve, sets, receives, blocks) → no turn. The autopiloted
     human slot (R-170, `Autopilot.commitAim`) never turns: its facing is the client's.
  2. Target yaw = the signed yaw from the task's facing (`netFacing(side)` for every attack today) to `flat(commit.aim)`, clamped to
     **±`Bot.AimTurnMaxDeg` (30)**.
  3. The turn is a **function of time since the commit**, not of frames (class F): `yaw(g) = sign × min(|target|, Bot.AimTurnRate × max(0, g −
     commit.at))`, `Bot.AimTurnRate` **300 °/s** (30° in 0.1 s, so at d 1 the full turn shows 0.05 s before contact).
  4. The body's facing = `rotateYaw(task facing, yaw(g))`. The root is drawn from `facing` (BotRootWrite), so the hand column (`root + facing ×
     Spike.HandForward`) turns with it: at 30° and HandForward 1 it moves **0.50 stud sideways and 0.134 back** (15°: 0.259 / 0.034), well inside
     HitboxRadius 5. The ball, the aim and the hitbox radius never change; the planner is not told about the turn (the commit is 0.15 s out).
  5. Flag 0 → the facing is the task's, bit for bit (`--same` IDENTICAL vs 177f502c).
- **Part 1 (B, one commit):**
  - Pure helper `BotBrain.aimTurnFacing(base: Vector3, commit: AimCommit?, g: number): Vector3` (flag read inside); BotDriver's two task-facing
    writes (`b.facing = flatUnit(plan.facing)` in the move step and the `atRest` branch) go through it for `kind == "attack"`. MatchSim gets it
    for free through BotDriver (sim = game).
  - Config `Bot.AimTurn = 0` (+ `FLAG B made:T-173 decide:T-173 rule:T-173 state:BUILT`), `AimTurnMaxDeg = 30`, `AimTurnRate = 300`; all three
    in TuneList (rule 1).
  - **Table rows** (MaxDeg 30, Rate 300): commit nil → base exactly; aim along base → base; aim 20° off at Δt 0 / 1/30 / 1/15 / 0.2 s → 0 / 10 /
    20 / 20°; aim 50° off → 30° (reached at 0.1 s); aim −50° → −30° (mirror); g < commit.at → base; zero / NaN flat aim → base; flag 0 → base
    for every row above. Check the yaw by the angle between the result and base and the sign of `base:Cross(result).Y` (don't hard-code
    rotateYaw's sign).
  - **Driver rows:** one hitter body stepped through commit → contact at **30 / 60 / 144 fps**: facing at the same g agrees within 1e-9
    (class F); after the task changes (rally end / new base task / dive) the first step gives the new task's facing (class D); the autopilot
    slot's facing is untouched at flag 1. **Mutations:** rate × frames instead of × seconds → the fps row fails; drop the clamp → the 50° row fails.
  - **Report (STATUS):** one phase standard, flag 1 vs **177f502c**, `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --early-stop
    default`: side-out / kill / dig, **whiff rate** (bot spike presses with no touch) both arms, and part 2's readout if it has landed.
  - **Decision rule (declared now):** **flip** (`Bot.AimTurn` 1, new default hash, FLIPPED) if side-out, kill and dig are each SAME (CI inside
    ±2) **and** the whiff rate rises ≤ 0.5 pt; if one DIFFERS, **one** narrowing round at `AimTurnMaxDeg` 15, same rule; still DIFFERS →
    KILLED (kept) with the table. Don't flip before lane A's Studio rows pass (below): the flip commit can wait for them.
- **Part 2 (C, after R-193):** `tools/aim_cue` over MatchLogs: for every bot non-serve spike, the hitter's facing yaw at the contact vs the
  spike's flat yaw (both relative to the net normal), by difficulty: **sign agreement** for spikes with |spike yaw| > 5° (expect ≥ 90 % at flag 1,
  ~chance at 0), mean |facing − spike| yaw, and the cue lead (contact − commit.at) median. If the spike event has no facing, C adds one
  `facingYaw` number (degrees, rounded to 0.1) to MatchLog's spike event and its MatchSim / BotService write sites (**only those lines**;
  named here, so allowed in B's files). Rows: a fixture log with known yaws → the table; flag 0 fixture → agreement ≈ the 0° case (no sign).
  Logging a number doesn't move the play hash; re-record if the log hash input changes.
- **Studio (lane A, owed, one batch session, before the flip):** Bots6 at flag 1 (Tune live), spectate from the blocking side: capture 5 bot
  spikes (the turn starts before contact, the pose has no snap); **2 players** (Clients and Servers): the second client sees the same turn
  (class H); **lag 0.1** (`IncomingReplicationLag`, restore 0): the turn arrives ≤ 0.1 s late and the hitter doesn't snap at the contact
  (class G). Input lock on (rule 8). Flag restored to 0 after.
- **Acceptance:** part 1 rows + mutations, phase standard + decision per the rule, part 2 readout on the same sweep, A's Studio rows, CI green.

### T-172 — Idle breath rises from the legs: the clip's full 0.2 rise with no waist gap (human pick (c), 6:13 PM PST Dec 3)   [lane A]
- **Status:** **ACCEPTED** (A 07b5c56, CI green; 11:07 PM PST Dec 3 scheduled review). Ships at `Anim.IdleBreath.LegRise` 0.2 (the knob
  went under `Anim.IdleBreath`, not `Anim.Idle`: fine). The rise size (0.2 / 0.1 / 0.05) is the owner's tuning pick, open in HUMAN.md.
- **Why:** human picked option (c) of A-158: "Rise from the legs". At WaistRise 0.2 the R15 waist seam opens; 0.08 is only the interim.
- **Do:**
  - The inhale lifts the whole upper body by a tiny knee / hip extension (feet planted by the existing leg IK) so head and shoulders rise
    +0.20 ± 0.02 like the clip.
  - `WaistRise` goes to 0, so the seam never opens. Shrug 0, ArmFlare 12, Rate 0.75 Hz stay.
  - One knob, `Anim.Idle.LegRise` (TuneList).
- **Rows:**
  - head top +0.20 ± 0.02 at the inhale peak;
  - waist seam gap ≤ 0.005 every frame;
  - feet never move (≤ 0.01);
  - knees within §8;
  - mutation: the rise from the waist again → the seam row fails.
- **Studio:** one front capture at the peak for the human. It ships as the default when the rows pass and the capture shows no gap.

### T-171 — Delete five KILLED flags' dead branches: RunFullSpike, IntentKeep, ReadShadowKeep, ReadMatch, SealLine (A-168, C's Q-122 audit)   [lane B]
- **Status:** **CLOSED 3:38 AM PST Dec 4** (T-171.6 95df6f7 accepted, CI green; all six dead flags deleted). Was: OPEN — **lane B**, STANDBY work between A-165 steps or after A-164 step 4. RunFullSpike first (smallest). **T-171.0 ACCEPTED**
  (C eb35ceb, CI green, 7:07 PM PST Dec 3). **T-171.3 ACCEPTED** (B 104acab, CI green, 1:07 AM PST Dec 4). **T-171.4 ACCEPTED** (B cb55ccb, CI green, 2:07 AM PST Dec 4). **T-171.5 ACCEPTED** (B 584c023, CI green, 3:07 AM PST Dec 4). Left: .6 ServeIntent (claimed d1b0c8f). C may do .1 (7:09 PM live check-in); **.2–.5 stay lane B**.
- **Goal / non-goals:** remove the flag-1-only code paths and their Config / TuneList keys, rows and ledger tags / no behaviour change; the
  default hash stays 177f502c (A1 refactor).
- **Parts:** **T-171.0 first (A-169, comment only, either B or C, whoever is idle first):** retag `Bot.Ape` and `Bot.QuickCommit` → `state:KILLED` (kept), re-pin `FlagLedger.spec` if it counts; expect `BUILT 5, MEASURED 0, FLIPPED 15, KILLED 13, RELEASE 2`. · T-171.1 RunFullSpike · T-171.2 IntentKeep (+ `IntentTickHz`, `intentTick`) · T-171.3 ReadShadowKeep · T-171.4 ReadMatch (+ its
  spec's perf row) · T-171.5 SealLine (keep the `blockplan` read fields if anything logs them). One `refactor:` commit each.
- **Acceptance:** `sim_sweep --same` exit 0 vs the 177f502c 8 × 4 smoke run per commit; `tools/flags` shows the switch gone; check_all PASS.

### T-170 — Hand-drawn smear sprite sheets: flipbook smears replace the parts / Beams stand-in (human 3:00 PM PST Dec 3)   [lane A + Architect art]
- **Status:** OPEN — **lane A, after T-169**. The art comes from the Architect after its art-technique research (the human: "I will have you
  hand draw them after u learn some art techniques").
- **Why:** the clip's smears are hand-drawn 2D frames. Parts / Beams (T-168.3, T-169.2) prove the timing but can't match that look.
- **Goal / non-goals:**
  - **Goal:** smears drawn from sprite-sheet images (ParticleEmitter flipbook: Grid 2×2 / 4×4 / 8×8 on one image of up to 1024 px, OneShot
    mode).
  - **Non-goals:** timing and triggers don't change; T-168 / T-169 decide *when*, this only changes *what is drawn*. No art from the clip's creator.
- **Parts:**
  - **T-170.1 (A):** smear renderer that reads asset ids from `Config.Anim.Smear.Sheets` (per kind: run-leg, arm-swing, dive, spike-arm). An
    empty id falls back to the parts / Beams smear, so nothing breaks before the upload. Pooled emitters, oriented along the limb's motion,
    scaled to limb length. Rows: fallback when the id is empty, one emit per smear trigger, pool size bounded.
  - **T-170.A (Architect):** read `docs/research/library/VFX_ART.md` (done Dec 3). Draw the sheets as PNG with transparency, white streaks with soft alpha edges, 4×4 or 8×8. Source files go in
    `docs/art/vfx/` with a README (frame order, pivot, intended kind).
  - **T-170.H (human):** upload the PNGs to Roblox (Studio Asset Manager or the Creator Hub) and paste the ids into a HUMAN.md line, or
    later via an Open Cloud key with asset-upload scope.
  - **T-170.S1 Studio (batched session):** side-by-side captures, sheet vs the parts stand-in.

### T-169 — Anime style for every pose: held poses ("on twos") + automatic smear frames (human 2:52 PM PST Dec 3)   [lane A]
- **Status:** OPEN — **lane A, after T-168** (the run is the reference look; reuse its smear code). **T-169.1 ACCEPTED** (A 1e6cee1,
  CI green, 11:07 PM PST Dec 3 scheduled review). A's reading of HoldDrift (linear in u to HoldDrift by the end of the step, then the
  tick snaps the rest) is the intended one; no exponential ease.
  - **T-169.3 wiring notes (from the .1 review):** (1) `held` keeps a reference to the live pose table, so the pose passed to `step` must
    never be mutated afterwards (PoseMath's "poses are never mutated once built" rule; no in-place post-pass like `reachSolve` on the drawn
    pose) — add a row that mutates nothing and checks `held` is unchanged after the next frame's layers. (2) `now` = BodyAnimator's own
    frame clock (the one its other layers use), not `os.clock` / `GetServerTimeNow` (class E). (3) One State per character model; drop it on
    character removal / respawn (class D row: the first frame of a new character snaps). (4) A remote character's contact snaps on the frame
    its echo arrives (cosmetic; no prediction needed).
- **Why:** the human asked whether the run clip's style (held poses + smear frames, like Guilty Gear and Spider-Verse) could apply to every
  animation, and said **"Yes"** to queuing it.
- **Goal / non-goals:**
  - **Goal:** one layer in BodyAnimator that gives every drawn pose this style.
  - **Non-goals:** the ball, the camera, the root / character movement and hitboxes stay smooth and unchanged (cosmetic only, hash
    177f502c). No per-move hand-made art.
- **Parts:**
  - **T-169.1 pure `shared/PoseStepper` (+ rows):** sample the final pose on a fixed step clock, `Anim.Style.StepRate` ≈ 15 Hz
    (12–20 tunable; 0 = off). Rules:
    - The hold drifts: the pose eases `Anim.Style.HoldDrift` (~0.15) of the way to the live pose between steps, so a held pose never freezes.
    - Contact frames snap: on any touch (set / receive / spike / block / serve) the pose snaps to the live pose that frame, and the step clock
      re-phases there, so contact timing reads exactly.
    - Rows:
      - frame-rate independence at 30 / 60 / 144;
      - a contact always draws the exact live pose;
      - StepRate 0 = live pose `--same`;
      - mutations.
  - **T-169.2 automatic smears:** on each step, any limb whose end moves faster than `Anim.Style.SmearSpeed` (studs/s, tune in Studio) gets a
    one-frame smear along its path (T-168.3's pooled parts / Beams). Our own art, no asset upload. Perf row (pool, no per-frame Instances).
  - **T-169.3 wiring:** behind `Anim.Style.Anime` 0. Flag 0 `--same` IDENTICAL. Applies to every character (players and bots) and stacks with
    T-162 hit-stop, T-161 reach and T-168 run. The run's own stepped keys skip the stepper, so it isn't stepped twice.
  - **T-169.S1 Studio (batched session):**
    - Captures of set / receive / spike / block / dive / run at StepRate 12 / 15 / 20, side by side with the flag at 0.
    - The human picks the rate and decides whether it goes on; a readability check on sets and receives is part of it.
- **Park if:** stepping makes a contact read late in captures even with the contact snap → Q with the measured lag.

### T-168 — Running animation matched to the human's clip: stepped anime sprint + smear frames (human 2:45 PM PST Dec 3)   [lane A]
- **Status:** OPEN — **lane A, next after T-162** (the human's direct ask; ahead of T-163..T-167). T-168.1 / .2 in code; **T-168.3 ACCEPTED
  IN CODE d065e8e** (R-189 minor open, A-170: no see-through); T-168.S1 Studio fit now (5:51 PM batch).
- **Why:** human: "Use this as the running animation … to achieve a 1 to 1 copy of this". Reference: `docs/research/RUN_CYCLE_CLIP.md` and
  `docs/research/clips/runcycle-30fps.jpg` (timing, approximate poses, smear description).
- **Goal / non-goals:**
  - **Goal:** our own pose-to-pose run in BodyAnimator replaces Roblox's default Animate run in the `Run` state (LocomotionMath), for players
    and bots (BotLocomotion).
  - **Non-goals:** walk, idle and jump stay the same. No gameplay, hitbox or sim change (hash 177f502c unchanged). No animation asset or texture
    from the clip's creator, and no plugin-made Animation asset; poses go through PoseMath / JointWriter like every other pose.
- **Parts:**
  - **T-168.1 pure `shared/RunCycle` (+ rows):**
    - Two mirrored steps. Each step has a start key and an end key (the hold drifts between them), then a 1-frame snap into the next step.
      `Anim.Run.Stepped` 1 = hold + snap like the clip; 0 = smooth blend, for comparison.
    - Step time `Anim.Run.StepTime` 0.267 s at `SprintSpeed` (24.4). Rate ∝ ground speed, clamped.
    - Limbs straight (elbows and knees 0) for the R6 look. Start keys from the doc's table; live-tunable via TuneList.
    - Rows:
      - cycle 0.533 s ± 1 frame at 24.4;
      - mirror symmetry;
      - frame-rate independence at 30 / 60 / 144;
      - no foot below the floor;
      - keys inside §8 joint limits;
      - mutations.
  - **T-168.2 wiring:** behind `Anim.RunCycle` 0 (0 = Roblox Animate run). Flag 0 `--same` IDENTICAL.
  - **T-168.3 smear:** behind `Anim.RunSmear` 0. Our own art from parts / Beams, pooled with no per-frame Instance creation and no asset
    upload: 1 frame at each step switch plus the trailing-limb streak 1 frame before. Shown on every character. Perf row.
  - **T-168.S1 Studio (batched session):**
    - Match the clip's camera (low, front-left 3/4).
    - Capture f0–f16 side by side with the sheet and fit the keys until the silhouettes match.
    - Flags go to 1 after the human sees the captures.
- **Fitting help (only if A asks in a Q):** C builds `tools/clip_fit`, a silhouette fit of the box rig to the clip frames. The background is
  saturated blue and the rig is low-saturation, so the mask is easy.
- **Park if:** §8 limits can't reach the near-horizontal back leg or arms → write a Q with the closest reachable pose and the gap in degrees.

### T-162 — Impact: hit-stop on the hitter's body and a small camera kick (research, human 1:00 PM PST Dec 3)
- **Status:** ACCEPTED IN CODE a348652 (Studio capture owed) — **lane A**.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 2 and 7 (Smash, Guilty Gear, Lethal League freeze the hitter on a heavy hit).
- **Do:**
  - **Hit-stop:** on a spike or block contact, freeze **only the hitter's drawn body pose** for `Anim.HitStopFrames` (default 3 at 60 fps;
    0 = off). The ball, the sim, the server and other players keep running; cosmetic only.
  - **Camera kick:** local player only, rotation-only, ~0.12 s decay, ∝ spike charge. A **player setting** toggle, default on.
  - Rows: frame-rate independent hold; ball path unaffected (server row); mutations. Studio capture.

### T-161 — Hands meet the ball: arm reach toward the drawn ball for the last ~100 ms before a set / receive / spike / block (research, human 1:00 PM PST Dec 3)
- **Status:** ACCEPTED IN CODE 6ba96f5 (flag `Anim.ArmReach` 0; Studio captures owed) — **lane A**.
- **Why:** `ANIMATION_AND_FEEL.md` idea 1, ranked first. The poses play near the ball; the hands should visibly meet it.
- **Do:**
  - **Our own two-bone arm IK** in Luau, not IKControl. Research says IKControl likely won't apply to joints we write at full weight.
  - For `Anim.ReachLead` ≈ **0.1 s** before the predicted contact, blend the arm(s) toward the drawn ball. Eased weight, clamped reach,
    released after contact.
  - Cosmetic only: hitboxes and the hash are unchanged.
  - Rows: hand-to-ball distance at contact shrinks (T062 rig fit); no elbow over-extension; mutations.
  - Studio captures per touch. `Anim.ArmReach` defaults to 1 once the captures pass.

### T-160 — Process tooling from the handbook: stale-hash gate, flag ledger, determinism lint, claim hook, sim report extras (research, human 1:00 PM PST Dec 3)
- **Status:** **CLOSED 5:29 PM PST Dec 3** — slices 1 (0581dd8), 2 (72ab1fc), 3 (1052cd7, CI green via e8dfcb0) all accepted. Follow-ups: T-171 deletes, ServeIntent (b) (A-168).
- **Read:** `docs/handbook/` notes 02, 04, 05, 07 and 11.
- **Do:**
  1. **O2 stale-hash gate:** `check_all` prints `[check_all] default hash: <recorded> → <now>` (a cached `sim_sweep` keyed by the src tree
     hash) and warns loudly when they differ.
  2. **A2 flag ledger:**
     - a `-- FLAG <lane> made:T-### decide:T-###.D rule:<id>` tag on each 0 / 1 switch;
     - a `tools/flags` report of BUILT / MEASURED / KILLED-not-deleted;
     - a `check_all` **warning** (not a failure) above 4 undecided experiment flags.
  3. **M1 claim check:**
     - an optional `commit-msg` hook installed by `tools/setup`;
     - it warns when a `T-###:` / `R-###:` commit touching `src/` or `tests/` has no matching claim in the committer's CLAIMS file.
     - **Warning only, no hard block**, to start with.
  4. **A3 determinism lint:**
     - a spec that scans `src/shared` and the sim modules for `os.clock`, `tick`, `math.random`, `DateTime` and `game:` outside an
       allow-list, and dictionary `pairs` in the sim path;
     - existing hits go in an allow-file with reasons.
  5. **Flag audit:** last decision and current state for `ServeIntent`, `IntentKeep`, `ReadShadowKeep`, `ReadMatch`, `SealLine`, `RunFullSpike`
     and `SetByTempo`. Proposed delete tasks go in a Q.
  6. **N3 / N4:**
     - the phase-standard output prints ratio denominators and warns on a shift above 5 %;
     - a `--confirm` preset runs the disjoint seed range (`--seed0 10001`).
- Tools and tests only; hash unchanged; `check_all --full` green.

### T-157 — UseFixedSimulation probe before Roblox makes it the default (Architect research, 10:12 PM PST Dec 2)
- **Status:** OPEN — **lane A, parked on the human** (11:10 PM PST Dec 2 review of A 3ce624c: the probe and the offline audit are accepted;
  the on / off runs wait for the setting). **Fact-check (create.roblox.com Workspace page):** `UseFixedSimulation` is tagged **Not Scriptable**
  (type `Enum.RolloutState`). So no script, plugin or `execute_luau` can ever read or set it, whatever the rollout. It is not "still hidden in
  0.748"; STATUS-A's "ReadWrite, security None" was wrong. It can only be set in the **Properties window** (Workspace), by a person. A's HUMAN
  line stands (clarified there by the Architect).
- **New risk found this run (raises the value of this test, not its urgency):** an open DevForum Engine Bug (Oct 9 2026, no staff reply):
  with the Avatar Joint Upgrade (AJU) on, **`AnimationConstraint.Transform` written in `RunService.PreSimulation` is ignored when
  UseFixedSimulation is on** (the arm doesn't move). That is exactly what BodyAnimator does (`findJoints` takes Motor6D *or*
  AnimationConstraint; `step` runs on PreSimulation, BodyAnimator.luau:1777). If Roblox flips the default before that bug is fixed,
  **every procedural pose would stop** and Roblox's default animations would show. Roblox's own AJU migration note says to write
  `AnimationConstraint.Transform` for procedural offsets inside `RunService:BindToSimulation`. AJU becomes **mandatory on Feb 18 2027**
  (DevForum "[Action Required] Avatar Joint Upgrade on February 18", Dec 1 2026; `StarterPlayer.AvatarJointUpgrade` is removed then).
  Our rigs are all engine-made (players, `CreateHumanoidModelFromDescription` for bots / dummies / replays), and BodyAnimator already handles
  both joint classes, so AJU alone needs nothing from us.
- **Add to the Studio rows (A):**
  - **(now, in the next Studio batch, no setting needed):** in Play, print the joint class counts (AnimationConstraint vs Motor6D) for the
    local character, one bot and one dummy. Tells us whether AJU is already on in test spike.
  - **(when the setting is on, in the Save-As copy):** the pose check must say for each of idle / run / jump float / set / spike / dive
    whether **our** pose shows or Roblox's default does. If our poses don't show: no code yet; write a Q with the proposed fix (BodyAnimator
    writes in a `BindToSimulation(…, Hz60)` callback when fixed simulation is on and in PreSimulation when it is off; how the code tells
    which, since the property can't be read: e.g. a write-then-read-back check of one joint's world CFrame on the next frame).
- **Why:** Roblox is rolling out `Workspace.UseFixedSimulation`. It moves Humanoid, animation and ControllerManager updates to a
  fixed 60 Hz. It is opt-in now, becomes opt-out later (no date) and then always on. Forum reports: an FPS drop, Motor6D writes in
  `BindToSimulation` erroring, choppy animation on high-refresh screens. Our ball is analytic and doesn't care. Our pose /
  Motor6D code (BodyAnimator, the CharacterController jump float) might.
- **Do:**
  - In a **scratch copy** of the test place (File → Save As a local `.rbxl`; never publish), set `UseFixedSimulation = Enabled`.
  - Run the PerfProbe scene (Bots6, 1 min) and a pose check: idle, run, jump float, set, spike, dive.
  - Report in STATUS-A: anything broken or visibly different, and client ms vs the off run.
- **No code change** unless something breaks. If something does, write it up as a Q with a proposed fix.

### T-156 — Ball Physics editor: show what each touch does in heights and seconds (Architect research, 10:12 PM PST Dec 2)
- **Status:** OPEN — **lane A, next after T-059 / A-158** (offline model + rows first; Studio captures after; T-154 is accepted)
- **Why:** research brief §4: designers think in **apex height and hang time**, not speeds and gravity. The human said the ball
  physics "needs to be more clear".
- **Do (readouts only, no behaviour change; sim hash unchanged):**
  - Every touch panel (Receive, Set, Spike, Serve) shows two lines: **Tap** (charge 0) and **Full** (charge 1), at the panel's
    current look. Each line gives:
    - apex above contact, in studs **and** body heights (`Config.CharacterHeight`);
    - time to apex;
    - hang time back to contact height;
    - horizontal distance at contact height.
  - Compute these from the same `TouchMath` / `Trajectory` builders the game uses (pure function in `BallPhysicsEditorModel`).
  - The Ball section is headed "The ball (every touch)". It shows the effective gravity (`Ball.Gravity × TimeScale²` × the
    touch's GravityScale while T-155 is on hold, so the per-touch difference is **visible**) and the global speed.
- **Rows:**
  - the Set tap line reads **6.61 studs ≈ 1.30 bodies, back at the hands in 0.956 s** (T-155's accepted tap at the one-ball default,
    TimeScale 0.85; **11:10 AM Dec 3:** T-155 has landed, so there is no per-touch GravityScale any more — the Ball section shows
    `Ball.Gravity × TimeScale²` once, and each touch line shows its Spin instead);
  - full > tap on every touch;
  - changing global speed changes the times, not the heights;
  - one mutation (readout from the wrong charge).
- **Studio (A):** one capture per touch panel (t156-*), sent to the human.

### T-155 — One ball: one gravity and drag for every touch; power = launch speed; spin for dives (Architect research, 10:12 PM PST Dec 2)
- **Status:** **ACCEPTED 4:52 AM Dec 3** (C 3eaae2f, CI green, hash 2d036c6d; A 70c648e captures; bots → R-184). Was: OPEN — lane C, right after T-153 (released 10:20 PM Dec 2: the human said "do what you think is best"; the Architect
  decided Q1–Q3 below). One unit of work, one new default hash. GDD 3.1b is rewritten to match (read it first).
- **Read first:** GDD 3.1b, `docs/research/BALL_PHYSICS.md` (sections 1, 2, 5 and 7) and the frames in `docs/research/clips/`.
- **Decisions:**
  - Q1, one ball: **yes**.
  - Q3, tap height: **yes**, the lightest set rises ≈ 1.3 body heights.
  - Q2, global speed: **calibrate to the clip**. The tap's round trip from contact back to contact height is 0.95 s ± 0.1. With
    Ball.Gravity 80 that is `Ball.TimeScale` ≈ **0.85**. The owner can still move the slider live.
- **Do:**
  1. **Spin instead of per-touch gravity.**
     - Rename `BallFeel.*.GravityScale` to `BallFeel.*.Spin` (extra downward acceleration as a fraction of Ball.Gravity; 0 = none).
     - Spike 0.45, Serve 0.05, Block 0.35, Feint 0.15 (= the old GravityScale − 1, so those paths are unchanged at TimeScale 1).
     - Set, Receive, Dive, Default and Toss get **0** (so their old 0.82 / 0.95 / 0.90 become 1.0).
     - `BallSim.feelFor` returns gravity = Ball.Gravity × (1 + Spin) × TimeScale².
     - TuneList and editor labels say "Spin (dive)".
  2. **One drag.**
     - New `Ball.Drag` (TuneList), default **0.2**.
     - Per-touch `Drag` becomes an optional override, kept only on Spike (0.65) and Serve (0.20).
     - Set, Receive, Dive, Block and Feint use Ball.Drag. Write the measured landing-distance change per touch kind in STATUS.
  3. **Power = launch speed, for every touch.**
     - Set and Spike already work this way (T-096 / T-019).
     - **Receive:** T-153's height-scales-with-charge result stays. If T-153 is already merged, re-express it as one launch
       elevation (from the pitch table) with speed × √lerp(DistanceAtZeroCharge, 1, charge) only if that is bit-identical within
       0.05 studs on the rows; otherwise keep T-153's form and say so.
  4. **Calibrate.**
     - `Ball.TimeScale` = **0.85**.
     - `Set.MinSpeed` so that a tap straight up (look +90°, full stamina) rises **6.6 studs** (1.3 × CharacterHeight 5.089) above
       contact. Analytic first guess at Set gravity 80 with drag 0.2: ≈ 33 studs/s before TimeScale.
     - Re-check `Set.MaxSpeed` 56: a 45° look should still reach the outside pin at the tempos (A-108). If it doesn't, adjust it
       and say by how much.
  5. Everything stays closed-form (linear drag + constant acceleration in `Trajectory`): landing prediction, lag comp and the bot
     planners are unchanged in kind.
- **Rows:**
  - tap rise 6.6 ± 0.1 studs, round trip 0.95 ± 0.1 s (+ mutation: Spin applied to Set);
  - Spike path at TimeScale 1 bit-identical to before (+ mutation);
  - Set and Receive gravity equal;
  - client predictor = server path for every touch kind;
  - the editor's Ball section shows one gravity.
- **Sim / bots:**
  - Write the new default hash.
  - B re-runs the phase standard and re-baselines the tempo tables (bots plan sets with the new set gravity).
  - Report side-out / dig / kill against f5e72408 or c53122f6, whichever is the default when you start.
  - Also report, before and after: % of blocks whose path hits the blocker's **own** side of the net (a second-opinion review
    worried that the fixed 30° block exit self-nets from 3–4 studs off the net). Just the number; the Architect decides if it
    needs a change.
  - Also report the rally length and dig rate change. The characters are not scaled by TimeScale, so a slower ball gives
    defenders more time.
- **Studio (A, after):** t155 captures (tap vs full for Set and Receive; spike) for the human.

### T-151 — Live report: show the per-minute perf lines and a stutter verdict (Architect, 7:05 PM PST Dec 1)
- **Status:** OPEN — **lane C, now** (instead of the gate re-run, which waits for T-148 step 2: it changes block timing, so a gate now would be thrown away).
- **Why:** T-139 part 2 (B dda0554) records one perf line per minute in live recordings (server Heartbeat n / p50 / p99 / max; per player: frames,
  spikes > 50 ms, worst frame, memory). `tools/live_report` doesn't print them yet (no "perf" in it). The human's stutter report needs this view the
  moment recordings flow (the key fix is in progress).
- **Do:** live_report gets a **Performance** section: per match — server step p50 / p99 / max over the match and the worst minute; per player —
  spikes > 50 ms per minute, worst frame, memory trend; a one-line verdict per match: "server hitch" (server max > 33 ms in a minute with client
  spikes at the same minute), "client stutter <player>" (spikes on one client, server clean), "network" (no spikes but rejected / late touches),
  or "clean". Bug! marks keep first place in the report. Rows on a synthetic recording (each verdict + a mutation); the job summary shows it.

### T-150 — Ball Physics editor: one global ball speed for all touches; per-touch Power; Arc that never changes the speed (human 6:40 PM PST Dec 1)
- **Status:** **ACCEPTED 9:03 PM PST Dec 1** (A a60aa5a). Was: OPEN — **lane A, right after R-183** (same files). Design below is the Architect's reading; the human can correct it.
- **Human:** "when I adjust the arc for the ball the ball itself slows down — those two should be different settings, and the speed of the ball
  should be the same across receive, spike and set; it's just that they manipulate the ball with different levels of power, so I shouldn't be
  able to adjust a spike speed without adjusting receive and set speeds as well."
- **Model (binding unless he says otherwise):**
  1. **Ball speed = one global setting** for every touch: `Ball.TimeScale` (T-140; how fast the ball moves through the air, same arcs). Shown at
     the top of the panel in **every** mode with "affects Spike, Set and Receive". The orange **timing handle** drives this global value (not a
     per-mode Speed + Drop pair any more), and its readout says so.
  2. **Per touch: Power** — the old per-mode "Speed" (Spike / Set) and "Distance" (Receive) sliders are renamed **Power** ("how hard this touch
     hits the ball"): it changes how far / how fast *that* touch launches, never the others. The landing handle drives Power.
  3. **Arc keeps the timing:** Receive's Arc (and the blue peak handle in Receive) changes the pass height **with the flight time held** — solve
     Arc + that touch's Drop together so the time from touch to landing stays as it was (a higher arc falls faster to arrive on time); the readout
     shows the time unchanged. For Spike / Set the peak handle stays the look pitch (A-135); their Drop stays an Advanced value.
  4. Export lists the global speed once, then each touch's Power / Arc / Drop.
- **Rows:** global speed change moves all three modes' flight times by the same factor, landings unchanged (+ mutation: per-mode only → caught);
  a Power change in one mode leaves the other two modes' flights bit-identical; an Arc drag holds the flight time within 1 frame and the landing
  within 0.1 stud, apex moves as dragged (+ mutation: Arc alone → slower ball caught). Studio captures (t150-*) of the new panel in each mode.
- **Bots:** nothing to change (they read the same Tune paths); a TimeScale change by the owner moves the live bots' timing exactly as T-140 did.

### T-149 — Live report: use the live universe 10779935430 without the repo variable (human 6:33 PM PST Dec 1)
- **Status:** OPEN — **lane C, first after your cleanup** (≤ 10 min; ahead of R-181). Lane A / B may take it if C hasn't within 30 min.
- **Why:** the human gave the live game's universe id (**test spike = 10779935430**; not secret) and is adding the API key's datastore read
  permission. The Architect can't set Actions variables through its proxy (403), so `live-report.yml` keeps skipping.
- **Do:** in `.github/workflows/live-report.yml` use `${{ vars.ROBLOX_LIVE_UNIVERSE_ID || '10779935430' }}` in both places (the variable still
  wins if the human sets it later), and add an optional `universe` workflow_dispatch input that overrides both. Update the header comment and the
  HUMAN.md line (variable now optional). CI's workflow lint (if any) green. Then tell the Architect in STATUS-C: the Architect dispatches the run.

### T-148 — Bot defence gets beaten by apes and early attacks (e.g. a low set to the outside hit early by the middle) — read the real threat, not the set's destination (human playtest 6:14 PM PST Dec 1)
- **Status:** OPEN — **lane B, right after A-141** (ahead of T-147 and the Q-099 trace, which it absorbs: same root cause). PERFECT BOTS: a perfect
  defence is not fooled by an early hitter it can see.
- **Human:** "when playtesting the bots get scored on apes a lot as well as spikes that are early — for example ground sets that are going to outside
  but hit from middle by another attacker make it through almost all the time".
- **Likely cause (B's Q-099 numbers point the same way):** the block and the dig read key on the **set's destination** (the intended hitter / attack
  point) and the set's timing. A player who hits the ball **earlier on its path** (a middle intercepting a low outside set, or an ape on touch 2)
  attacks from a place and time the defence never planned for: no block up (1831 / 2850 flag-1 attacks had 0 blockers), diggers placed for the wrong
  angle.
- **Do:**
  1. **Trace first** (offline, MatchSim + a scripted human attacker, since bots don't do this yet): scenes — low outside set hit by a middle at
     0.3 / 0.5 / 0.7 of its flight; an ape off a tight pass; a quick set. Per scene: when the blockers commit / jump vs the hitter's contact, which
     defender owns the landing, the read's start time. Table in STATUS-B.
  2. **Fix:** the defence's threat model = **every opponent who can reach the ball at a hitting height along its live path** (not only the set's
     target), re-evaluated each plan step from **visible** state (an attacker's run-up / take-off toward the ball is visible; their intent is
     not). Blockers shift / jump on the nearest credible hitter's take-off (in ball time, T-140); diggers re-read when the threat changes. Second-touch
     threats count (apes). No peeking at player inputs or plans (VisibleStateGuard rows).
  3. **Rows:** each trace scene → a block up (or a credible digger in place) for the early hitter at 30 / 60 / 144 fps; the normal set-to-outside
     scene unchanged; a fake (a player running but not jumping) doesn't pull the block more than a real hitter would (no free exploit the other way);
     mutation (threat = set destination only → the middle-intercept scene fails). Phase standard 60 × 4 vs the c53122f6 default.
  4. **Studio (A):** a 2-client or autopilot row where a player hits a low outside set early from the middle and apes off a tight pass: the bot block
     forms in time; captures.

### T-147 — Bots "ape": attack the second touch when it scores better than setting (human 6:07 PM PST Dec 1)
- **Status:** OPEN — **lane B**. Step 1 ACCEPTED (6f19c1e); A-148 window in code (d92bd52); **step 2 run, no flip** (B cb6ebb5: flag 1 kill
  −0.9 [−1.7, −0.2], side-out +0.2 n.s.; apes contact 7.8 off the net at Y 18.7, dug 60 %). **Step 3 = A-150 + addendum** (calibrate predicted vs
  real kill for apes and set attacks, fix the term that is off, re-run vs the default at that time; B claimed steps 1–2 at 189535b).
  Was: after A-141's block-out cause table (before the Q-099 trace if B prefers: it's a separate planner branch). Behind
  `Bot.Ape` (default 0) until it passes the phase standard; then on (PERFECT BOTS: a perfect team uses it when it pays).
- **Human:** "include the process of aping when the bots think it can score a point — aping is spiking on second touch rather than waiting for a set".
- **Rule (Architect):** on touch 2 the planner already chooses the setter's set (chooseSet). Add a candidate: **an attack on this ball now** by any
  bot that can legally reach it at a hitting height (front row in 6 v 6 if the game enforces back-row attacks — check `Rules`; any player in smaller
  modes), using the same attack planner as a normal spike (`planAttack` / `attackAim` on the second-touch path, real jump charge, real approach).
  Score it with the same expected-value terms as a set's attack (kill odds vs the visible block and defenders, error / block-out risk incl. A-141's
  findings), and compare with the best set option's EV **discounted for the extra touch** (the defence gets one more read). Ape when the ape EV
  wins by `Bot.ApeMargin` (Config, TuneList). Typical winners: a tight pass near the net at height, an overpass-ish dig, a set-able ball where the
  block is late / absent (Q-099's finding). Visible state only (VisibleStateGuard row), no peeking at the other team's plans.
- **Defence side:** the other team must read an ape like any attack: blockers and diggers react to the visible take-off on touch 2 (no free kill
  from a read that only starts at touch 3). Row: a scene where an ape is forced, the defence's read starts at the ape take-off.
- **Rows:** ape chosen in the tight-pass-at-net scene, set chosen on a deep / low pass, the margin respected, back-row legality, the stamina /
  charge rules unchanged, flag 0 `--same` IDENTICAL + mutation (EV without the extra-touch discount → apes everywhere, caught). Measure flag 1 vs 0
  (60 × 4, phase standard, ape share by pass quality, kill / dig / block / error on apes). **Studio (A):** a bot ape looks like a real spike on touch 2.

### T-146 — Ball Physics editor: a simple "Look height" control so the owner can see a shot at different look angles after changing the physics (human 5:55 PM PST Dec 1)
- **Status:** **ACCEPTED 6:30 PM PST Dec 1** (A 72c4455, CI green: slider + Down / Straight / Up + Reset, synced with the ball handle, no TuneRequest; compare lines with IN / OUT discs; Studio rows + captures sent to the human). Was: OPEN — **lane A, next** (after the current Studio batch item)
- **Human:** "for the ball physics thing obviously it changes depending on where you are looking — are those screenshots assuming looking perfectly
  straight? Also add a setting where I can change the height my character is looking during the physics adjustment so we can visualize after we
  have changed it." (The demo look is yaw 0 and pitch `DefaultPitch` = Spike −12°, Set 55°, Receive 45°; since T-143 the pitch lives only in the
  white-ball handle and the Advanced bars, which he didn't find.)
- **Do:**
  1. **Simple panel, always visible:** a "Look height" slider (the demo look's pitch, `PitchDown`..`PitchUp`) with the current degrees, plus three
     quick buttons **Down / Straight / Up** (−30° / 0° / +30°, Config) and a "Reset to default" for the mode. Moving it only changes the demo look
     (never a Tune path), same as the white-ball handle; the two stay in sync.
  2. **Compare-looks view (toggle "Show other looks"):** draw faint extra lines for the same shot at look −30 / 0 / +30 (Config list) beside the main
     one, each with its own small landing disc + IN / OUT tint, so after a physics drag he sees how the change plays across look heights at once.
  3. Readout shows the look ("Look: −12° down, straight ahead").
- **Rows:** slider ↔ handle sync, presets set the pitch exactly, no Tune request from look changes (mutation: a look change sending a TuneRequest is
  caught), the extra lines equal `BallPhysicsEdit.flight(demoShot(mode, yaw, pitch_i))` for each listed pitch. **Studio:** captures of Spike at
  Down / Straight / Up and the compare view on, PNGs to coord/coder/captures/t146-* (the Architect sends them to the human).

### T-145 — Rojo self-heal: the coders detect a stale Studio and reconnect Rojo themselves, every time (human 1:56 PM PST Dec 1)
- **Status:** **ACCEPTED 4:15 PM PST Dec 1** (A 803ade2 + R-179 fix 79e278a, CI green on 79e278a). Was: lane A, NOW (T-144 step 1 made permanent).
- **2:20 PM:** in code (A 803ade2, CI green via a0607a0; reconnect click proved in Studio). **Accept when R-179 lands** (watchdog start path broken by a `\r` escape).
- **Human:** "let's build something that allows you to physically click the reconnect button on my pc because this seems to be a recurring issue".
  Rojo dropping (PC sleep, a `rojo serve` restart, the WebSocket 400 seen last night) has blocked every Studio row twice in two days.
- **Build (tools/** + coord, no gameplay code):**
  1. **Sync stamp:** a generated, git-ignored `src/shared/SyncStamp.luau` (`return "<HEAD sha>-<UTC time>"`), rewritten by `tools/sync_stamp` whenever the
     loop starts Studio work (and by check_all's Studio step). Studio is in sync when `require(ReplicatedStorage.Shared.SyncStamp)` equals the file.
  2. **`rojo serve` watchdog (PowerShell, `tools/rojo_watchdog.ps1`):** if nothing listens on 34872, start `rojo serve default.project.json` from the clone,
     hidden, logging to `.cache/rojo-serve.log`; one instance only (lock file); safe to run every iteration. A how-to line for an optional Windows
     Task Scheduler entry at logon (the human's choice; don't install it without him).
  3. **Reconnect routine (`tools/rojo_reconnect.md`, run by A through Studio MCP):** check the stamp with `execute_luau` (Edit); if stale →
     `screen_capture` → find the Rojo widget (open it from Plugins → Rojo if hidden) → `user_mouse_input` click **Connect** (or Disconnect then
     Connect) → wait ≤ 10 s → re-check the stamp; up to 3 tries; then a clear STATUS-A line + HUMAN.md "needs a click" only if all fail. Record the
     button's screen position in `.cache/rojo-button.json` to try first next time (re-find it by capture if the click doesn't sync).
  4. **Every lane-A iteration that touches Studio runs 2 → 3 first** (add it to A's loop notes in STATUS-A / the coder prompt file A owns).
  5. **Look first** for a built-in option in the Rojo plugin's settings (auto-connect / reconnect on start) for this Rojo version; if one exists, turn it
     on via the same MCP clicks and say so — it complements, doesn't replace, the stamp check.
- **Never:** publish, edit scripts inside Studio, change Studio settings beyond the Rojo widget, or click outside Studio's window.
- **2:00 PM update (A 3d7d68b proved the MCP route can't do it: capture is viewport-only, mouse input is Client-only, plugin toggles are built-in only).
  Step 3 goes through the OS instead, from the PC shell (PowerShell, `tools/rojo_click.ps1`):** bring Studio's window to the front
  (`AppActivate` / `SetForegroundWindow` by process `RobloxStudioBeta`), capture **that window's rect** to a PNG (`Graphics.CopyFromScreen`, T-142's method),
  look at the PNG yourself to find the Rojo widget / Connect button (open it via the Plugins tab if hidden), then click it with user32 `SetCursorPos` +
  `mouse_event` **only if the point is inside Studio's window rect** (refuse otherwise), restore the cursor, and re-check the stamp. Save the button's
  position relative to the window in `.cache/rojo-button.json`; next time try it first, re-capture if the stamp doesn't sync. The human asked for this
  ("physically click the reconnect button on my pc"), so clicking inside Studio's window is authorised; nothing outside it.
- **Rows:** pure parts only (stamp parse / compare, watchdog's port + lock decisions as functions with a fake `netstat` table) + mutation; the click path is
  Studio-only — prove it once: disconnect Rojo yourself via the widget, run the routine, show the stamp re-synced (captures in coord/coder/captures/t145-*).

### T-144 — Try to reconnect Rojo yourself, then screenshot the drag-the-ball editor for the human (human 1:53 PM PST Dec 1)
- **Status:** OPEN — **lane A, NOW** (before more T-139 items)
- **Human:** "Show screenshots" (of what landed since 11 AM — the T-143 drag editor is the visible part). Studio has old files because Rojo stopped syncing.
- **Step 1 — reconnect (try, ≤ 10 min):** from the PC shell check whether `rojo serve` is running for your clone (port 34872); if not, start it in the
  background from your clone (`rojo serve default.project.json`). Then in Studio via MCP: `screen_capture` to find the Rojo plugin widget (Plugins tab →
  Rojo), click **Connect** with `user_mouse_input`, and confirm the sync by reading a new file back (e.g. `Shared.PerfProbe` size = the repo's, or
  `BallPhysicsEdit.solveTime` exists). Don't change Studio settings beyond that; never publish. If it can't be done from the loop, say exactly what
  blocks it in STATUS-A (the human will do it at home).
- **Step 2 — if synced:** Play Solo as Peter3ta → Owner → Tools → Ball physics. PNG/JPG captures (T-142's method, `coord/coder/captures/t144-*`):
  Spike and Receive, each with the four handles visible (ball / landing / peak / time), one mid-drag of the landing handle (line moved, readout changed),
  one of the peak handle, and the simple panel + Advanced open once. ~6–8 files. Commit them + a 5-line STATUS-A note.
- **Step 3 — if synced:** go straight on to the parked Studio rows (T-139 before / after with PerfProbe, T-143, R-175, R-176 native on / off, T-141 when C lands).

### T-143 — Ball Physics editor: drag the ball's path to set the physics, instead of judging it with bars (human 11:10 AM PST Dec 1)
- **Status:** OPEN — **lane A**, after T-142 and the BodyAnimator pooling (T-139 suspect 1) unless the human reorders.
- **Human:** "Rather than all these bars judging the travel path I want to drag the ball as well and adjust the physics that way."
- **Design (Architect; the human can correct it):** in the editor's 3D view, the drawn path gets **draggable handles**; dragging one back-solves the
  mode's physics values so the demo shot (same contact, same Power) goes through the handle. Live line while dragging; the values go to the server
  through the existing merged / throttled `Net.TuneRequest` path on release (and at most every 0.2 s while dragging), owner-only as today.
  1. **Landing handle** (the IN / OUT disc, dragged on the floor): **sideways** = aim yaw (demo aim only, no physics change); **farther / shorter
     along the aim** = the mode's Speed multiplier (Receive: Distance) solved so the shot lands at the dropped spot.
  2. **Peak handle** (the highest point of the path, dragged up / down): the mode's Drop multiplier (Receive: Arc) solved for that apex height while
     the landing stays where it is (solve Speed + Drop together, 2 unknowns, 2 targets: Newton / bisection on `BallPhysicsEdit.flight`).
  3. **The ball itself at the contact** (dragged around the hitter): launch direction (yaw / pitch) for the demo — this replaces the aim bars.
  - Curve (air drag) has no handle: it stays a slider under **Advanced**. The simple panel shows only the readout + mode / view buttons + Export /
    Reset; the bars move into Advanced (kept for exact values), not deleted.
  - Values clamp to their TuneList ranges; a drop the physics can't reach (e.g. past max speed) snaps the handle to the nearest reachable point and
    shows "max" in the readout. Undo = Ctrl+Z for the last drag (client-side stack of the values sent).
- **Pure core first (BallPhysicsEdit / BallPhysicsEditorModel):** `solveLanding(mode, aim, power, target)` → Speed mult; `solvePeakAndLanding(...)` →
  Speed + Drop mults; `aimFromDrag(...)`. Rows: round trip (solve → flight lands within 0.1 stud of the target, apex within 0.1) for all 3 modes ×
  5 targets; out-of-range snap; sideways drag changes no Tune path; mutation (solver ignores drag or gravity scale → caught).
- **Client:** handles = small spheres with hover highlight, mouse ray onto the floor plane (landing) / a vertical plane through the path (peak) /
  a sphere around the contact (ball); works in all 3 views; no real mouse under the input lock (debug bridge drives it in Studio).
- **Studio (A):** each mode: drag landing farther → readout distance and Export show the new Speed; drag peak up → Drop changes, landing stays;
  drag the ball → aim changes, no Tune change; Ctrl+Z; Reset. Captures as PNGs in coord/coder/captures/ (T-142's method).

### T-142 — Screenshots of the Ball Physics editor's power control in Receive / Set / Spike, for the human (human 11:06 AM PST Dec 1)
- **Status:** **ACCEPTED 11:24 AM PST Dec 1** (A bc8504f: 11 JPGs in coord/coder/captures/t142-*, sent to the human). Was: OPEN — **lane A, NOW** (≤ 20 min, before the pose-path work; Studio MCP is connected and the editor (cc95229) synced before Rojo stopped)
- **Human:** "Screenshot to me what it looks like when customizing the power for receive set and spike". He is away from the PC; the Architect sends him the files.
- **Do:** Play Solo as Peter3ta → Owner menu → Tools → Ball physics. For **each mode (Receive, Set, Spike)**, two shots: Power bar at a low value and at a high
  value (e.g. 30 % and 100 %), Baseline view, panel visible, so the line / landing disc / readout visibly change. Plus one shot of each mode's BALL sliders
  (Speed / Drop / Curve, Receive's Distance / Arc) with Advanced open once.
- **Save as real PNG files**, not only the MCP image: capture the Studio window from the PC shell (PowerShell `System.Drawing` `CopyFromScreen` of the Studio window
  rect, or `Add-Type` + `Graphics.CopyFromScreen`), ≤ 1600 px wide, into `coord/coder/captures/t142-<mode>-<power>.png` (~7–9 files, keep each < 600 KB).
  If Studio is minimised / off-screen, restore it first; if the PC can't capture, say so in STATUS-A and attach what MCP's `screen_capture` gives.
- Commit the PNGs + a 5-line STATUS-A note (what each shows). No code change.

### T-141 — The ball is 25 % bigger, and so is its hitbox (human 7:50 AM PST Dec 1)
- **Status:** OPEN — **lane B from 4:50 PM Dec 1** (C's claim lapsed; Q-095 → **A-140**: B finishes it from C's WIP, credited), in the same unit as T-140 — **one** default-hash change and one bot re-baseline for both.
- **Correction (5:10 PM PST Dec 1, A-140 (2)):** the "every touch test already adds the ball radius" line below was wrong for **Set and Spike**: `setSweepFraction` / `spikeSweepFraction` test the ball **centre** (tolerance only). Binding: Set and Spike get the **radius growth** only — inflate = `(Ball.Diameter − Ball.TouchRefDiameter) / 2 + tolerance` with a new `Config.Ball.TouchRefDiameter = 1.5` (the size their boxes were tuned at), so today (1.5) is bit-identical and at 1.875 every touch kind reaches 0.1875 farther, which is what the reach row below asks.
- **Human:** "make the ball 25 percent bigger which also means a bigger ball hitbox".
- **Do:** `Config.Ball.Diameter` 1.5 → **1.875**. Every touch test already adds the ball radius (`TouchMath.segmentHitsShape(…, Diameter / 2 +
  tolerance)` for receive / set / spike / block / dive, BlockResolve, AttackProbe), so the hitbox grows with it: no per-hitbox change. Check every
  other `Ball.Diameter` reader (28 files: floor contact, net / antenna / tape clearance, in / out line call, BotBrain / BotTeam caps, the drawn
  ball / shadow / marker / replay / ball-physics demo sizes) and any literal 0.75 / 1.5 standing in for it (grep). Make it a TuneList entry if it
  can be read live everywhere; if not, Config only and say which readers block it.
- **Rows:** a touch at the old reach + 0.18 studs misses at 1.5 and hits at 1.875 for each touch kind (+ mutation: radius not added); floor contact /
  landing height = new radius; a ball touching the line by its edge is IN; net clearance uses the new radius; drawn ball size = Diameter.
- **Bots (B):** same re-baseline as T-140 (one run for both).
- **Studio (A):** batch with T-140 / T-139: the ball looks 25 % bigger, its shadow / marker match, a touch at the edge registers.

### T-140 — The ball travels 30 % slower: same paths, more time (human 7:47 AM PST Dec 1)
- **Status:** OPEN — **lane B from 4:50 PM Dec 1** (Q-095 → A-140: B finishes T-140 + T-141 from C's uncommitted WIP as one unit, credits C, then re-baselines the bots); was lane C.
- **Human:** "make the ball travel 30 percent slower". **Architect's reading (told to the human, he can correct it):** every ball flight takes
  1 / 0.7 ≈ 1.43× as long, but lands in the **same place on the same arc** — a slower game, not shorter shots. (Only lowering speeds would make
  every spike / set / pass fall short.)
- **How (one knob, physics layer):** `Config.Ball.TimeScale = 0.7` (TuneList, owner-editable live; 1 = today). With linear drag, scaling time by
  s keeps the path exactly when launch velocity × s, gravity × s², drag × s. Apply it **once**, where a ball's flight is built / stepped
  (Trajectory / BallSim / TouchMath builders, the serve toss, net bounces, float window), not per caller. Every **time** in Config that is "how long
  the ball takes" (Set tempo times Quick / Medium / High, float window, serve toss timings, anything solved against flight time) scales by 1 / s
  through one helper, so set shapes and tempo heights stay the same; speed caps (Spike / Set / Serve Max / Min speed) scale by s. **Not scaled:**
  characters (jump, run, dive, charge times, reaction) — that is the point: players and bots get more time.
- **Rows:** for every touch kind and the toss: path at s 0.7 = path at s 1 point-for-point at t / s (≤ 0.01 studs), landing identical, flight
  time ×1/0.7 (+ mutation: speed-only scaling caught as a short landing); tempo heights unchanged; TuneList / owner live edit of TimeScale
  round-trips; BallPhysicsEdit readout shows the new times. MatchSim: new default hash stated; flag-0 `--same` is expected to differ (say so).
- **Bots (B, right after):** they plan through the same physics, so they adapt; re-run the phase standard on the new default (side-out / kill /
  dig vs the old) and report — no handicap, PERFECT BOTS. Fix any planner time literal the rows expose.
- **Studio (A, batch with T-139):** a rally at s 0.7: serve, pass, set, spike look 30 % slower, same landings; the ball-physics editor readout.

### T-138 — BotService local headroom + a compile gate that catches the 200-local limit offline (Q-084 / A-129, Architect 5:10 AM PST Dec 1)
- **Status:** OPEN — **ACCEPTED IN CODE 7:10 AM PST Dec 1** (B 6d6047b; CI green on c63684f / 3e22fac, which contain it): BotService max headroom **31** (≥ 20), Lune failed on it before the refactor (calibration row), every other module passes; `tools/compile_gate` in check_all (step 2b) and CI; `--same` IDENTICAL 32 sets on bf8c1c09. **A-129's interim "no new top-level local" rule is lifted** (the gate enforces the limit now). Owed: A's Bots6 rally row (BotService loads, 0 errors); A's later Play Solo sessions on d0c062c+ already showed 0 errors, so this is a formality. Was: lane **B** (owns most of BotService). **When:** right after T-129's commit, before the A-126 split. ≤ 60 min.
- **Why:** A's first R-170 build passed every offline check and CI, then BotService **failed to load in Studio** ("Out of local registers …
  exceeded limit 200": no bots, no debug bridges — a dead live server). Headroom at HEAD is ≤ 3 locals; B and C add BotService locals often.
- **Do:**
  1. **Refactor (behaviour-neutral):** group BotService's top-level state and helpers so Lune's `luau.compile` passes on it with ≥ 20 dummy
     top-level locals appended (A-129). Ways, in order of preference: move cohesive helper groups into `do` blocks that assign forward-declared
     locals; gather related scalars / tables into one state table (`local S = { … }`); move a self-contained group (e.g. the autopilot slot,
     debug bridges, rally logging) into a sibling module under `src/server/Services/BotService/` or `src/server/`. No logic change, no Config
     change. `--same` on the default (**32ea16e8**, or the then-current one after T-129) must be IDENTICAL.
  2. **Gate:** `tools/` check (wired into `check_all` and CI): every `src/**/*.luau` compiles with Lune, and again with 10 non-foldable dummy
     top-level locals appended; message as A-129 says. Calibration rows: HEAD-before-refactor BotService fails, every other module passes;
     after the refactor all pass. Report the max N for BotService.
  3. Remove the interim rule from your notes once green (A-129's "binding now" line ends when T-138 is ACCEPTED).
- **Acceptance:** gate in check_all + CI and green; BotService max N ≥ 20; `--same` IDENTICAL; Studio (lane A, next batch): BotService loads
  (one Bots6 rally, 0 errors) — a 2-minute row, batch it.
