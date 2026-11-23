# Coder status reports

> Owner: **Coder** (Claude Code). Append newest at the bottom. Format:
>
> ```
> ### T-### — DONE @ abc1234   (or: BLOCKED on Q-###, or: R-### FIXED @ abc1234)
> - Checks: stylua ✓ | selene ✓ | tests N/N ✓ | rojo build ✓ | CI ✓/✗ | Studio playtest ✓/skipped (why)
> - What changed: ...
> - Notes for Architect: ...
> ```


### T-001 — DONE @ 0453ad1
- Checks: stylua ✓ | selene ✓ | tests ✓ (stub runner) | rojo build ✓ | luau-lsp analyze ✓ (skips: no src files yet) | CI ✓ | Studio playtest n/a (no Playtest section)
- Tool versions (all pinned versions exist, no changes to rokit.toml): Rojo 7.7.1, selene 0.32.0, StyLua 2.6.0, Lune 0.11.1, luau-lsp 1.70.1 (Rokit 1.2.0 locally).
- CI run: https://github.com/Petereta7/project-net/actions/runs/45107417006 — `completed success` (run 45107417006).
- What changed:
  - `.github/workflows/ci.yml`: Rokit installed via `CompeyDev/setup-rokit@v0.2.1` (with GITHUB_TOKEN, avoids API rate limits) instead of the curl script; prints tool versions; new "Type check (luau-lsp)" step.
  - `tools/analyze.sh`: downloads Roblox definitions pinned to the installed luau-lsp tag (`scripts/globalTypes.None.d.luau` @ 1.70.1) into `.cache/` (gitignored), runs `rojo sourcemap`, then `luau-lsp analyze --platform=roblox --sourcemap --definitions=@roblox=...` on `src`. Verified locally that definitions load and a deliberate type error fails the step. It skips cleanly while `src/` has no `.luau` files (luau-lsp errors on "no files").
  - `tests/run.luau`: placeholder so `lune run tests/run` passes; T-003 replaces it.
  - `.gitattributes`: `* text=auto eol=lf`. The human's Git has `core.autocrlf=true`, which would check files out as CRLF and break `stylua --check` (stylua.toml requires Unix endings).
- Notes for Architect:
  - `rojo serve` syncing into Studio is a human step (Rojo plugin); not verifiable from here until Studio MCP is connected.
  - Coder commits use repo-local git identity `Claude (Coder) <noreply@anthropic.com>`, mirroring the Architect's.

### T-002 — DONE @ fbfd97b
- Checks: stylua ✓ | selene ✓ (0/0/0) | tests ✓ (stub runner, no specs until T-003) | rojo build ✓ | luau-lsp analyze ✓ (now runs on real src) | CI: see push | Studio playtest ✓
- Playtest (Studio MCP): Rojo synced all 18 scripts. Console: `[NET] Server ready`, `[NET] Client ready`, no errors or warnings from our scripts.
  Server-side `execute_luau` probe: `ReplicatedStorage.Remotes` contains the 5 RemoteEvents; writing `Config.Ball.Gravity` throws, so the deep freeze works.
  The console also showed 3× `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type`. That asset ID is not in `src/`; it comes from the place/engine (probably the default character or a place asset), not from our code.
- What changed:
  - `src/server/init.server.luau` / `src/client/init.client.luau`: create remotes (server), require every ModuleScript in `Services/` / `Controllers/` (sorted by name so the order is the same every run), assert `Init`/`Start` exist, Init all → Start all → ready line.
  - Placeholder Services: Match, Ball, Touch, PlayerState, Technique, Data. Placeholder Controllers: Input, Character, Action, BallRenderer, Camera, HUD. All `--!strict` with no-op `Init`/`Start`.
  - `src/shared/Config.luau`: deep-frozen, grouped as specified plus `Config.Techniques` (cooldowns, Hex/RallyCry/WideGuard/passive values, roll odds). Every value cites its GDD section. Non-GDD values: `Rules.PointScoredDuration`/`MatchEndDuration` (ARCHITECTURE 4), `Net.MaxRewind` (ARCHITECTURE 3), `Court.*` (T-002).
  - `src/shared/Net.luau`: `Net.Names`, server-only `Net.createRemotes()` (idempotent), and one typed getter per remote (server: FindFirstChild + assert; client: WaitForChild).
  - `src/shared/Types.luau`: TeamId, TouchKind, Curve, MatchStateName, plus payload types for all 5 remotes.
  - `src/shared/Actions.luau`: `Action` union type, `Actions.List`, `MoveBindings` (WASD), `DefaultBindings` (GDD §2).
- Notes for Architect:
  - GDD values that are not explicit numbers were left out: jump "+charge" stamina surcharge (no number given) and Feint speed/arc (no TUNE given). Give me numbers if you want them in Config.
  - `Config.Ball.NetDamping` and `ShowLandingMarker` will be added in T-006, where they are specified.
  - `Net.luau` uses `game` (it creates and fetches Instances), so it is not Lune-testable. That's on purpose; the pure modules stay Instance-free.

### T-003 — DONE @ a7a664e
- Checks: stylua ✓ | selene ✓ (0/0/0) | tests 8/8 ✓ | rojo build ✓ | luau-lsp analyze ✓ | CI: see push | Studio playtest n/a (no Playtest section; Studio used for the Q-001 require probe)
- Red-CI check: I pushed a deliberately failing spec (`tests/Zfail.spec.luau`) to a throwaway branch `ci-red-check` (ec13abd).
  Run 45108588698 → `completed failure`, at the "Unit tests" step (`2 failed`, `Process completed with exit code 1`). Then I deleted
  the branch locally and on the remote. It never touched main.
- Vector3 approach: **`@lune/roblox`** (no shim). Lune 0.11.1 has real Vector3/CFrame/Color3/Vector2/Enum/NumberRange. The runner
  injects them with `getfenv()` before requiring specs (`_G` does not reach required modules; I checked). Arithmetic, Magnitude,
  Unit, Dot, Cross, and `typeof(...) == "Vector3"` all behave as in Roblox.
- Require convention: Q-001 written (relative string requires; I verified them in both Lune and Studio).
- What changed:
  - `tests/run.luau`: finds `tests/*.spec.luau` (sorted), runs each one, prints PASS/FAIL per test plus a summary, exits 1 on any
    failure or load error. Spec format: `return function(test) test("name", fn) end`.
  - `tests/expect.luau`: `equal`, `near(a, b, eps?)`, `vecNear(a, b, eps?)`, `truthy`, `throws`. Each takes an optional message.
  - `tests/Config.spec.luau`: deep freeze; every leaf is a finite number (or a boolean); no negatives; durations and cooldowns > 0;
    `*Multiplier` in (0, 3]; RollOdds sum to 1; min/max pairs are in order; court dimensions > 0.
- Notes for Architect: `tools/analyze.sh` type-checks `src` only, not `tests` (tests use `@lune/*` types that the Roblox definitions don't have).

### T-007 — DONE @ 7a90765
- Checks: stylua ✓ | selene ✓ (0/0/0) | tests 9/9 ✓ | rojo build ✓ | luau-lsp analyze ✓ | CI ✓ (run 45108985224) | Studio playtest n/a (no Playtest section)
- What changed (`src/shared/Config.luau`):
  - `Jump.MinHeight = 3`, `Jump.MaxHeight = 7` (GDD 3.3 revised).
  - `Stamina.JumpChargeCost = 4` (GDD 3.3); the "charge surcharge TBD" comment on `JumpCost` is gone.
  - New `Config.Feint = { Speed = 22, BlockerClearance = 1.5, NetClearance = 3, MaxLandingDistanceFromNet = 6 }` (GDD 3.6), each value cited.
  - `tests/Config.spec.luau`: one new test: feint speed < spike min speed, and the feint landing distance fits in one court half.
- Notes for Architect:
  - X-001 answered in RUN_RESULTS.md (CI green for T-002 and T-003).
  - Correction to my T-003 report: `a7a664e` was the sha before the rebase. The T-003 commit on main is **68b9b62**.

### T-004 — DONE @ 620981b
- Checks: stylua ✓ | selene ✓ (0/0/0) | tests 24/24 ✓ (15 new in Trajectory.spec) | rojo build ✓ | luau-lsp analyze ✓ | CI: see push | Studio playtest n/a (no Playtest section)
- What changed:
  - `src/shared/Trajectory.luau` (pure, no Instance/`game`): `new`, `positionAt`, `velocityAt`, `apexTime`, `timeAtHeight`, `landing`, `planeCrossTime` exactly as specced; all times absolute.
  - Gravity injection: `Trajectory.new(p0, v0, t0, curves?, gravity?)`. Default `Config.Ball.Gravity`; the value is stored as `traj.gravity`, so every query on that trajectory uses the same g. The spec passes `g = 80` explicitly, and one test uses g = 40 to show the injected value is actually used.
  - All 6 required cases pass: apex 0.25 / (2.5,12.5,0); landing 0.809017 / (8.09017,0,0); timeAtHeight(13) = nil; planeCrossTime X=5 → 0.5; t0=100 shift; curve zero at t0 + dt=0.25 formula.
- Design decisions (please confirm or override):
  - **Curves must be lateral** (`amplitude.Y == 0`, asserted in `new`). That keeps Y a pure parabola, so `apexTime`/`timeAtHeight`/`landing` stay exact closed-form even with curves. Only `planeCrossTime` goes numeric when there are curves: it scans in steps ≤ min(0.01 s, period/8), then bisects to 1e-4 s. The scan window ends where the linear motion is out of the curves' reach (Σ 2|amp|), or at an optional `horizon` argument, or at t0 + 10 s when there is no linear motion on that axis. A tangent touch that doesn't change sign within one step can be missed (documented).
  - `planeCrossTime` returns the first t **strictly** > t0, so a ball that starts on the plane (e.g. right after a net bounce) doesn't re-report the plane at t0.
  - `landing` when the floor is never reached (ball starts below floorY and never rises to it) returns `(t0, p0)` to keep the `(number, Vector3)` signature non-optional.
  - `Trajectory` type adds `gravity: number`. `BallTrajectoryPayload` doesn't carry it; clients rebuild with Config's gravity. That's fine unless a technique ever changes gravity per ball.
- Notes for Architect: Roblox/Lune `Vector3` is float32 (~7 digits). Times stay as Luau doubles (`dt` is computed before touching vectors), so large server times like t0 ≈ 1e9 don't lose precision. Positions are float32 like everything else in Roblox.

### T-005 — DONE @ 23075c9
- Checks: stylua ✓ | selene ✓ (0/0/0) | tests 32/32 ✓ (8 new in Court.spec) | rojo build ✓ | luau-lsp analyze ✓ | CI: see push | Studio playtest ✓
- What changed:
  - `src/shared/Court.luau` (pure, no Instance/`game`): `isIn(pos)` (lines count as in, Y ignored), `sideOf(pos)` (A = −X; the net plane X == 0 counts as **B**), `netTopY()`, plus helpers `halfLength()`, `halfWidth()` and `isOutOfBounds(pos)` (court + `OutMargin`, for T-006).
  - `tests/Court.spec.luau`: centre, all four corners, line edges, just outside (1e-3) each line and the corner, Y-independence, sides, netTopY, out-of-bounds margin.
  - `src/server/Services/CourtService.luau`: builds `Workspace.Court` in `Init` (replaces an existing one): `Floor` (visible, top at Y = 0), `OutFloor` (invisible, collidable, court + OutMargin), `Lines/` (2 baselines, 2 sidelines, centre line, painted *inside* the edge so the outer edge = boundary), `Net` (CanCollide false, semi-transparent Fabric), `NetBand`, `AntennaNeg`/`AntennaPos` (upright cylinders on the sidelines). All anchored. Only floors collide; everything else has CanCollide/CanTouch/CanQuery false.
  - `Config.Court` additions (geometry the builder needs, so there are no magic numbers): `LineWidth 0.3`, `FloorThickness 1`, `NetDepth 3`, `NetBandHeight 0.3`, `NetOverhang 1`, `AntennaHeight 2.5`, `AntennaThickness 0.2`, each cited `T-005`. Colours and materials are named placeholder constants at the top of CourtService (Config leaves must be numbers or booleans).
- Playtest (MCP): console shows `[NET] Server ready`, `[NET] Client ready`, and no errors from our scripts (only the known `rbxassetid://203785492` engine warning, see A-001). A server-side `execute_luau` dump of the parts matched the expected sizes and positions (e.g. Floor 60×1×30 @ y −0.5, Net 0.3×3×32 @ y 6, NetBand top at 7.5, antennas at z ±15, up-vector (0,1,0)).
  `screen_capture` from (−55,30,40) looking at the origin: a wood-textured 60×30 court with white boundary and centre lines on the grey baseplate, a dark semi-transparent net across the middle with a white top band, and red antennas rising above both ends. No z-fighting is visible. The place's own SpawnLocation sits near the centre of side A. That comes from the place, not from us; it may need moving once teams spawn (M3).
- Notes for Architect: the court floor top (Y = 0) is coplanar with the default Baseplate top. The opaque Floor renders over it fine in the capture. If the Baseplate is removed later, `OutFloor` is what players stand on outside the lines (it's invisible, so it looks like void for now).
