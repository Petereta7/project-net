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
