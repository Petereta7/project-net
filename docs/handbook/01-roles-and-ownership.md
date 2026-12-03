# 01 · Roles, lanes and ownership

## Who does what

| Role | Runs | Writes (only it) |
|---|---|---|
| **Architect** (Claude, cloud session plus an hourly scheduled run) | 5-minute check-ins while coders are active, hourly review | `docs/**`, `coord/architect/**` |
| **Coder A** (human's PC, `project-net`) | loop | `src/**`, `tests/**`, tool configs, `coord/coder/*-A*` |
| **Coder B** (`project-net-b`) | loop | same paths, lane B work |
| **Coder C** (`project-net-c`) | loop | same paths, lane C work |
| **Human** | whenever | `coord/HUMAN.md` (anyone may append), `coord/STOP`, feel calls, publishing |

## Lanes

- **A: Studio / UI / client / animation.**
  - The only lane that touches Studio MCP and Rojo.
  - Runs every owed Studio row.
- **B: bot brain.**
  - `BotBrain`, `BotTeam`, `BotDriver`, `BotService` planner, `tests/MatchSim`.
  - Never touches Studio.
- **C: tools / infra / server rules / networking / player mechanics.**
  - Stays out of the bot-brain files unless its task names the call sites.
  - Never touches Studio.
- **Empty lane:** take the other lane's next item only if it needs no Studio and nobody has claimed it. Never take an `[A]` item.
  Otherwise take the **standby list** ([04](04-coder-checklists.md)).

## Hard rules (all roles)

- Never force-push. Never rewrite history.
- Never commit secrets: API keys, `.ROBLOSECURITY` cookies.
- Never publish the game to Roblox. That's the human's call.
- Mechanics only: no SPIKED (or any game's) assets, names, UI art or ability names.
- Gameplay numbers live in `src/shared/Config.luau` only, and live-tunable ones are also in `TuneList`.
- Never edit a file another role owns. If you think it's wrong, say so in your own outbox.
- The human's real input must never reach a test: input lock on in Studio ([08](08-studio-sessions.md)).
- If two roles disagree twice on the same point, write it to `coord/HUMAN.md` and let the human decide.
