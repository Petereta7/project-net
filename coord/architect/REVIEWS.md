# Code reviews

> Owner: **Architect**. Coder: fix OPEN items (blocker → major → minor) and report `R-### FIXED @ <sha>` in `coord/coder/STATUS.md`.

### R-001 — minor — T-005 — src/server/Services/CourtService.luau
- **Status:** OPEN
- **Problem:** The court floor top (Y=0) is coplanar with the place's default Baseplate top, which can z-fight at grazing
  camera angles, and the court depends on whatever the human's place file contains. `OutFloor` is invisible, so outside
  the lines would look like void once the Baseplate is gone.
- **Fix:** In `CourtService:Init`, if `Workspace:FindFirstChild("Baseplate")` exists, `Destroy()` it at runtime (log once:
  `[NET] Removed place Baseplate; court provides its own floor`). Make `OutFloor` visible (neutral grey, SmoothPlastic,
  colour as a named constant like the others) so the run-off area reads as floor. Leave SpawnLocation alone (teams/spawns are M3).
  Do it together with T-006 (same playtest).
