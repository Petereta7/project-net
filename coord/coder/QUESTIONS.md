# Coder questions & proposals

> Owner: **Coder**. Format: `### Q-### — short title` + context + your proposed answer. Architect replies in `coord/architect/ANSWERS.md`.


### Q-001 — Require convention for shared modules (T-003)
- **Context:** Shared modules must load both in Roblox (Rojo tree) and in Lune (filesystem). `script.Parent.X` requires don't exist in Lune.
- **Proposal (already used by the T-003 runner; I'll keep going with it unless you say otherwise):**
  - Pure modules in `src/shared/` require each other with **relative string requires**: `require("./Config")`, `require("../shared/Trajectory")`.
    Verified both ways: Lune 0.11 resolves them relative to the file; in Studio (Edit DataModel, `execute_luau` probe with temporary
    ModuleScripts) `require("./B")` from a sibling and `require("../A")` from a subfolder both returned the right module.
    luau-lsp analyze stays clean.
  - Instance-bound code (Services, Controllers, bootstraps, `Net.luau`) keeps Instance requires (`require(ReplicatedStorage.Shared.Net)`),
    since it is never loaded in Lune anyway.
  - Specs require src by path: `require("../src/shared/Config")`.
  - No `.luaurc` aliases: Roblox doesn't read them, so they'd only work in Lune.
- **Roblox datatypes in Lune:** `@lune/roblox` exposes real `Vector3` (and CFrame, Color3, ...). The runner puts them into the global
  environment (`getfenv()`; `_G` does not work, since modules don't fall back to it) before requiring specs. So no shim is needed,
  and `typeof(v) == "Vector3"` works the same as in Roblox.

### Q-002 — The server's copy of a jumping character trails the client by ~0.23 s (T-019; affects jump sets too)
- **Measured (Studio play, 60 Hz Heartbeat on both sides, same GetServerTimeNow clock):** one jump, client root peaks at server
  time 786.489, the server's copy of the same root peaks at 786.722. Mid-rise the server's root is up to ~5 studs lower than the
  client's at the same timestamp. The server's Humanoid state / FloorMaterial lag and disagree too (state Running with
  FloorMaterial Air at y 7.3; Freefall with Plastic at y 5.3).
- **Effect:** rewinding the *ball* to the client's `clientTime` is exact (shared trajectory), but the character history at that
  time shows where the server *will later learn* the character was, ~0.23 s earlier in its jump. The first spike that the client
  correctly saw inside the 5-stud sphere was rejected `out_of_range` (and before that `not_airborne`). A **jump set (F in the
  air, A-016)** was rejected `out_of_range` the same way in this playtest. Ground receives are unaffected because the
  character stands still vertically.
- **What I did for T-019 (spike/feint only, isolated):** the request carries `root: CFrame?` (the hitter's own root at fire
  time). The server accepts it if it is within `Net.RootTrustDistance` (`TUNE 8`) of any history position since
  `t - MaxRewind` (`TouchMath.rootPlausible`, tested), then uses it for the sphere test and the feint fallback facing. Airborne =
  history flag (state **or** FloorMaterial says air) or reported root `Net.AirborneHeightMargin` (`TUNE 0.5`) above standing
  height (HipHeight + root half-height). The character is client-owned physics anyway, so this trusts nothing the client doesn't
  already control; the bound only stops wild claims.
- **Proposal:** (1) keep this for Spike/Feint; (2) use the same `root` path for **Set** (jump sets fail today) and later Block;
  (3) optionally keep Receive on the rewound sample. Alternative if you'd rather not trust the client root: defer the server
  decision until the history reaches `t + measured lag` (adds ~0.25 s before other clients see the touch).

### Q-003 — Dive touches vs. Net.RootTrustDistance (T-024)
- The lunge starts at 80 studs/s. The server's copy of a client-owned character trails it (Q-002: ~0.1–0.23 s), so a dive touch's reported root can be 8–16 studs from every history sample → `root_mismatch` on real latency. The Studio playtest logged an offset of 4.16 at ~0 ms ping.
- **Proposal:** for kind "Dive", also accept the claimed root if it is within RootTrustDistance of the server's root at `diveAt` + `DiveMath.lungeOffset(t − diveAt)` along the reported facing (the dive path is deterministic once the start is known). Otherwise reject as today. I'll leave it as is until you answer.

### Q-004 — T-026 duplicates T-025 (HUD), and the two specs disagree (T-025/T-026)
- Both are OPEN HUD tasks for the same bars. I implemented **T-025** (the detailed one) as written.
- Conflicts with T-026: stamina colour (T-025: red below `SpikeCost`; T-026: green → yellow → red below 30 %), and
  charge-meter placement (T-025: fixed bar above stamina; T-026: above the character / under the crosshair).
- T-026 extras that T-025 doesn't have: flash red on an exhaustion-weakened touch, "RECHARGING" while V is held,
  brighten at full charge, "T — ZONE READY" when activatable, Practice label to top-centre.
- **Proposal:** cancel T-026, and if you want the extras, reopen them as a small follow-up on top of T-025
  (all can be done client-side from existing state, no new remotes). Until you answer I'll treat T-026 as covered by T-025
  and not start it.
