# Roadmap

## ⚠⚠ PROTOTYPE SCOPE (human, 2026-11-28 2:25 PM PST) — supersedes everything below where they differ
> "this game we are making is just a prototype i dont need anti exploit i just need the game mechanics functional"
1. **Bot intelligence first** (lane B queue: T-098 step 5 → T-090 part 9 → T-104 → R-063 + R-069 → T-097 → T-096 part 3 → T-100 → T-101 →
   T-102 → T-085 tuning).
2. **Lane C queue** in parallel, then the human's order continues with it: functional items only (see TASKS lane C line).
3. **Animation** is the only presentation work (M6 = animations of the core moves; no VFX, SFX, menus, keybind remap, gamepad / mobile).
4. **Out of scope (don't plan, don't build):** **every ability except Stillpoint** (human 9:42 PM Nov 28: "i dont care about zone or any other abilities i just need the core functions of the game and these ai bots"; 9:46 PM: "no stillpoint u can continue that i meant anything else like zone and other abilities"). **Stillpoint is IN scope**: bugs get fixed, the bots keep using it and get smarter with it, and it may be tuned. The Zone, the other M5 techniques and the roll system stay exactly as built: no fixes, tuning, bot logic or tests beyond keeping today's rows green. Never block core work on them; **No menus, UI, currency, shop or codes either** (human 9:44 PM: "no menu no UI no yen no shop none of that"). That means no main / settings / shop menus, no currency of any name, no inventory. **The HUD for core functions IS in scope** (human 9:48 PM: "the set and stamina bars u can work on those, anything that has to do with the core functions of the game u can continue to work on"): the stamina bar, the charge bars (jump / spike / receive / set) and any readout a core mechanic needs can be built and improved; all of M7
   (DataStore, coins, inventory, lobby, matchmaking, ranked); every **anti-exploit / trust-tightening** item (R-045, R-058, R-068, and the
   anti-exploit half of M8); VFX / SFX / UI polish.
5. **Hardening = "the mechanics work in real play", nothing more:**
   - no script errors;
   - the game stays playable (target 60 fps) with the full bot / player count;
   - the mechanics behave the same for 2 real clients and at lag 0.1–0.2;
   - a mechanics bug bash.
   No release checklist, no exploit review.
6. **Done** = bots polished + the lane C items + animations of the core moves + functional hardening, and the human signs off in HUMAN.md.

## ⚠ Human priority (2026-11-22) — read first
The human mainly cares about **ball physics** and the **base character mechanics: jumping, blocking, receiving,
diving, setting, spiking** — matching SPIKED's feel. Plan accordingly:
1. **Tier 1 (do now):** M1 ball physics, M2 player toolkit, feel tuning from HUMAN.md notes, plus a **practice mode**
   so the human can test every mechanic solo. Polish for these (animations/camera/SFX for the core moves) counts as Tier 1.
2. **Tier 2 (only as needed to test Tier 1):** minimal serve + rally + touch rules (M3 subset), wipe/feint (M4).
3. **Tier 3 (deferred — do not plan unless the human asks):** techniques/rolls (M5), menus/meta/DataStore/currency/
   ranked (M7), mobile/gamepad (M6 part), Zone activation UI.


> Owner: **Architect**. The Architect turns each milestone into concrete tasks in `coord/architect/TASKS.md`
> a few at a time, so later tasks can absorb review findings.

| # | Milestone | Exit criteria |
|---|---|---|
| M0 | Toolchain & skeleton | Rojo syncs into Studio; CI green; bootstrap prints "Server ready"/"Client ready"; empty Service/Controller pattern in place |
| M1 | Court + ball | Court (in/out lines, net, antennas) built from code; Trajectory module unit-tested; server can launch a ball and every client renders it smoothly; landing + in/out detection |
| M2 ✅ (built 2026-11-23, feel-tuning pending) | Player toolkit | Sprint, stamina, charged jump, bump stance + receive, set F/R, spike, block, dive; touch validation with lag compensation; HUD charge/stamina bars |
| M3 | Match flow & rules | Teams, serve (floater + jump), 3-touch rule, double touch, scoring, rotation, set/match end, spectators, late join resync |
| M4 | Advanced techs | Wipe, feint, The Zone (vault dropped by the human 2026-11-25) |
| M5 | Techniques | Two slots, cooldowns, all GDD 3.12 techniques, spin/roll system with odds |
| M6 | Presentation | Animations, SFX, VFX, camera polish, UI menus, keybind remap, gamepad + mobile input |
| M7 | Meta & persistence | DataStore (session locked), Coins, codes, inventory, lobby, matchmaking/ranked |
| M8 | Hardening | Anti-exploit review, performance (60 fps with 12 players), bug bash, release checklist |

The project is **done** when M8 exit criteria pass and the human signs off in `coord/HUMAN.md`.
