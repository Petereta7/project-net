# Architecture — Project NET

> Owner: **Architect**. Coder may propose changes via `coord/coder/QUESTIONS.md`; do not silently diverge.

## 1. Toolchain (files on disk → Roblox Studio)

```
 repo (Luau files)  --rojo serve-->  Roblox Studio (live sync)  <--Studio MCP-->  Claude Code
        ^                                                                           |
        +--------------------------- git push / pull -------------------------------+
                                            |
                                     GitHub (shared)  <---- Architect (Claude chat, scheduled reviews)
```

- **Rojo** syncs `src/` into Studio. The repo is the single source of truth; never edit scripts in Studio directly.
- **Roblox Studio MCP** (built in to Studio: Assistant → Manage MCP Servers → *Enable Studio as MCP server*)
  lets Claude Code playtest: `start_stop_play`, `get_console_output`, `execute_luau`, `user_keyboard_input`,
  `user_mouse_input`, `character_navigation`, `screen_capture`, `save_place`.
- **Rokit** pins tool versions (`rokit.toml`): rojo, selene, stylua, lune, luau-lsp.
- **Lune** runs pure-Luau unit tests outside Roblox (`lune run tests/run`).
- **GitHub Actions** (`.github/workflows/ci.yml`) runs format check, lint, unit tests on every push.

## 2. Folder layout (Rojo `default.project.json`)

```
src/
  shared/        -> ReplicatedStorage.Shared   (pure logic, no Instance access where possible)
    Config.luau            all tunables (GDD "TUNE" values)
    Types.luau             shared type definitions
    Trajectory.luau        analytic ball math (pure, unit-tested)
    Rules.luau             touch counting, faults, scoring (pure, unit-tested)
    Hitboxes.luau          hitbox geometry tests (pure, unit-tested)
    Net.luau               RemoteEvent names + payload schemas (single source)
    Actions.luau           action enum + default keybinds
  server/        -> ServerScriptService.Server
    init.server.luau       bootstraps services in order
    Services/
      MatchService.luau    state machine: Lobby→Serve→Rally→Point→...→MatchEnd
      BallService.luau     authoritative trajectory, collisions, landing
      TouchService.luau    validates touch requests (range, cooldown, stamina, rules)
      PlayerStateService.luau  stamina, zone, stance, jump state
      TechniqueService.luau    ability cooldowns & effects
      DataService.luau     (Phase 7) persistence
  client/        -> StarterPlayer.StarterPlayerScripts.Client
    init.client.luau
    Controllers/
      InputController.luau     raw input → Actions (remappable)
      CharacterController.luau movement, sprint, charged jump, stance, dive
      ActionController.luau    charge meters, sends touch requests
      BallRenderer.luau        renders ball from Trajectory each frame
      CameraController.luau
      HUDController.luau       stamina, charge, zone, score
tests/
  run.luau                 Lune test runner
  *.spec.luau              one spec per pure shared module
```

Pattern: **Services** (server) and **Controllers** (client) are ModuleScripts returning a table with
`:Init()` then `:Start()`; the bootstrap requires all, calls every `Init`, then every `Start`. No framework dependency.

## 3. Networking model (most important design decision)

**Server-authoritative ball, analytic trajectories, client-predicted animations.**

1. Ball state = `Trajectory { p0: Vector3, v0: Vector3, t0: number (server time), curve: CurveParams?, kind: TouchKind, toucher: UserId }`.
2. Server broadcasts every new Trajectory via `Net.BallTrajectory` (RemoteEvent). Clients evaluate
   `Trajectory.positionAt(traj, workspace:GetServerTimeNow())` every RenderStepped. No per-frame replication.
3. Player performs a touch: client checks locally that the ball is in its hitbox, plays animation immediately,
   and fires `Net.TouchRequest { kind, aim: Vector3, charge: number, clientTime: number }`.
4. Server `TouchService` validates:
   - player state allows it (stance, airborne, stamina, cooldowns, rules: touches/double-touch);
   - **lag-compensated range check**: ball position at `clientTime` (clamped to `now - MAX_REWIND`, `TUNE 0.25s`)
     - **Lag budget (A-064, 2026-11-28):** the server honours a player's past only up to `MaxRewind` (0.25 s one-way). A human blocker's RootReports count while they are ≤ `MaxRewind` old (`Net.RootReportFresh` = `MaxRewind`). An entry no fresh report ever covered is never resolved on the stale server root (no false wipes). Above ~0.25 s one-way lag, a block on a fast deep spike can't be honoured: that's by design, so a high-lag player can't rewrite a hitter's past.
     vs. player's hitbox at that time (server keeps a short history of character positions);
   - clamps `charge` to [0,1] and `aim` to a unit vector; never trusts client power values directly.
5. If valid → server builds a new Trajectory from `Config` + inputs and broadcasts. If invalid → `Net.TouchRejected`
   so client can cancel FX. First valid request wins when two players touch near-simultaneously.
6. Server steps collisions at Heartbeat by sampling the analytic path (net plane crossing, floor y, bounds).

Rationale: Roblox physics ownership on a fast ball causes rubber-banding and is exploitable. Analytic paths are
deterministic, cheap, and make landing prediction trivial.

## 4. Match state machine (MatchService)

```
Lobby -> TeamSelect -> PreServe(server chosen, 8s clock) -> Serving -> Rally -> PointScored(2s)
   ^                                                                     |
   +-- MatchEnd(results, 10s) <-- SetEnd? -- check win ------------------+--> PreServe
```
State changes are broadcast via `Net.MatchState` with full snapshot (score, server, touches, state, timer) so
late joiners resync.

## 5. Coding standards (enforced in review)
- `--!strict` at top of every file. Type every public function.
- No magic numbers outside `Config.luau`.
- Pure logic in `shared/` must not touch `game`/Instances → unit-testable with Lune.
- Every RemoteEvent handler validates argument types first (exploiters send anything).
- **Team-private data (T-099):** `Net.HeatMap` (reliable) is sent with `FireClient` to the conceding team's players only, and its payload holds only that team's map. A client request is rate-limited, its content is ignored, and it answers with the requester's own team (or nothing). Never broadcast it with `FireAllClients`.
- No `wait()`/`spawn()`/`delay()`; use `task.*`. No deprecated APIs.
- StyLua formatting, selene clean (roblox std).
- Each new pure module ships with a `tests/<Module>.spec.luau`.
- **Local headroom (A-129, T-138):** Luau allows 200 live locals per function, and a module's top level is one function. Every module must
  compile under Lune with 10 extra top-level locals (check_all gate). Big services keep helpers in `do` blocks, state tables or sibling modules.
- Requires (A-002): pure `src/shared` modules use relative string requires (`require("./Config")`) so they load in both
  Roblox and Lune; Instance-bound code uses Instance requires. No `.luaurc` aliases.

## 6. Testing levels
1. **Unit (Lune, CI):** Trajectory, Rules, Hitboxes, Config sanity.
2. **Studio smoke (Claude Code via MCP):** (MCP `execute_luau` runs in a separate VM — live services expose
   Studio-only debug bridges as BindableFunctions in `ServerStorage.NetDebug`, created only when `RunService:IsStudio()`.) start play, read console for errors, run `execute_luau` probes
   (e.g. spawn ball with known trajectory, assert landing point), stop play.
3. **Input playtest (Claude Code via MCP):** drive character with keyboard/mouse tools, `screen_capture` to verify visuals.
4. **Human feel test:** human plays and writes notes in `coord/HUMAN.md`.
