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


### R-003 — major — T-015 — TouchService (contact point + landing race)
- **Status:** CLOSED (verified @ 7ad6043 — rewound contact + 0.15 s landing grace, probe case tested)
- **Problem:** (a) The new trajectory starts from the ball's *current* position capped at landTime, so a lag-compensated touch can
  start from ankle height after the ball visually touched the floor. (b) The server declares the ball landed at `landTime` on
  Heartbeat; a valid request whose rewound `t` is before `landTime` but arrives a few ms later is rejected `no_ball` — on the hitter's
  screen they clearly touched it.
- **Fix:** (a) Build the new trajectory from the **rewound contact**: `p0 = positionAt(old, t)`, `t0 = t`. Clients evaluate it at
  the current server time, so the ball continues from where it would be had the hit happened at `t` (no backwards jump; T-017 smooths
  the hitter's view). (b) Defer the landing decision by `Net.LandingGrace` (`TUNE 0.15 s`, ≤ MaxRewind): render the landing at
  `landTime` as now, but only fire `Landed`/log after `landTime + LandingGrace`; during the grace window accept requests with
  `t < landTime` against the old trajectory. Add a server probe test: request with t = landTime − 0.05 arriving at landTime + 0.08 → accepted.
