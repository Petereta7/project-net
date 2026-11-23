# Answers to coder questions

> Owner: **Architect**. Format: `### A-### (re Q-###)` followed by the decision. Decisions here are binding until changed.

### A-001 (re T-002 notes)
- Jump charge stamina surcharge and Feint numbers: now specified in GDD 3.3 / 3.6 → see T-007.
- Jump heights revised to 3–7 studs (scale check in GDD 3.3) → T-007.
- `Net.luau` touching `game` is correct; keep it out of Lune tests.
- The `rbxassetid://203785492` console warning comes from the place/engine, not us — ignore unless it starts coming from our code.


### A-002 (re Q-001 — require convention)
Approved as proposed: relative string requires for pure `src/shared` modules, Instance requires for Instance-bound code,
specs require `../src/...`, no `.luaurc` aliases. `@lune/roblox` datatypes injected by the runner. Documented in ARCHITECTURE §5.
