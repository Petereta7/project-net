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
