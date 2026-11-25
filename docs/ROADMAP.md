# Roadmap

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
