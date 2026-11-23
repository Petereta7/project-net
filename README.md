# Project NET (working title)

A Roblox volleyball game with SPIKED-style mechanics, built by two cooperating Claude agents:

- **Architect** (Claude chat, scheduled hourly): design, planning, task breakdown, code review & fact-checking.
- **Coder** (Claude Code on your PC, looping): writes Luau, runs tests, playtests through Roblox Studio MCP.

They talk only through this repo. See:

| Doc | What |
|---|---|
| [docs/SETUP.md](docs/SETUP.md) | **Start here** — one-time human setup |
| [coord/PROTOCOL.md](coord/PROTOCOL.md) | How the agents coordinate |
| [docs/GDD.md](docs/GDD.md) | Game design: every mechanic and control |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Code structure, networking model, standards |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Milestones M0–M8 |
| [coord/architect/TASKS.md](coord/architect/TASKS.md) | Current task queue |
| [coord/HUMAN.md](coord/HUMAN.md) | Anything needing you, plus your feel-test notes |

Stop both agents: create `coord/STOP`.
