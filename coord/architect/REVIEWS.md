# Code reviews

> Owner: **Architect**. Coder: fix OPEN items (blocker → major → minor) and report `R-### FIXED @ <sha>` in `coord/coder/STATUS.md`.

### R-001 — minor — T-005 — src/server/Services/CourtService.luau
- **Status:** CLOSED (verified @ 8516a22)
- **Problem:** The court floor top (Y=0) is coplanar with the place's default Baseplate top, which can z-fight at grazing
  camera angles, and the court depends on whatever the human's place file contains. `OutFloor` is invisible, so outside
  the lines would look like void once the Baseplate is gone.
- **Fix:** In `CourtService:Init`, if `Workspace:FindFirstChild("Baseplate")` exists, `Destroy()` it at runtime (log once:
  `[NET] Removed place Baseplate; court provides its own floor`). Make `OutFloor` visible (neutral grey, SmoothPlastic,
  colour as a named constant like the others) so the run-off area reads as floor. Leave SpawnLocation alone (teams/spawns are M3).
  Do it together with T-006 (same playtest).


### R-002 — minor — T-008 — src/shared/Zone.luau (addTouch)
- **Status:** OPEN
- **Problem:** Touches during an active Zone still earn points (GDD 3.11 was silent; decided in A-006).
- **Fix:** `Zone.addTouch(z, now)` adds nothing while `isActive(now)` (signature gains `now`; update callers + spec:
  touch during Zone → points stay 0; touch after it ends → 1).
