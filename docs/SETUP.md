# One-time setup (human)

About 20 minutes. After this the two agents run on their own; you only check `coord/HUMAN.md` now and then.

## 1. Install on your PC (Windows or Mac — Roblox Studio doesn't run on Linux)
1. **Roblox Studio** (you probably have it).
2. **Git** and (optional but useful) the **GitHub CLI** `gh`, logged in: `gh auth login`.
3. **Claude Code**, logged in with your Max account: run `claude` once and sign in.
4. **Rokit** (tool manager): see https://github.com/rojo-rbx/rokit → install, then in the repo folder run `rokit install`.
   That installs rojo, selene, stylua, lune, luau-lsp at the pinned versions.

## 2. Get the repo
```
git clone https://github.com/<you>/<repo>.git
cd <repo>
rokit install
```

## 3. Connect Studio
1. Open Studio, create a new **Baseplate** place, save it (anywhere outside the repo, or as `*.rbxl` — it's gitignored).
2. Install the **Rojo** Studio plugin: run `rojo plugin install` in the repo folder (or get it from the Creator Store).
3. In a terminal in the repo: `rojo serve` (leave it running). In Studio: Plugins → Rojo → **Connect**.
4. Enable the **Studio MCP server**: in Studio open Assistant → `…` → Manage MCP Servers → turn on
   *Enable Studio as MCP server*. Then in Assistant Settings → MCP Servers → Quick connect → turn on **Claude Code**.
5. Check it: in the repo folder run `claude mcp list`. Note the server's name. If it is **not** `Roblox_Studio`,
   open `.claude/settings.json` and change `"mcp__Roblox_Studio"` to `"mcp__<that name>"` so the loop can use it
   without asking permission.
6. Game Settings → Security → turn on **Allow HTTP Requests** only if a task asks for it (not needed so far).

## 4. Start everything (Windows: one double-click)
Double-click **`Start ProjectNET.bat`** in the repo folder (tip: right-click → Send to → Desktop (create shortcut)).
It pulls the latest code, starts Rojo in a minimized window, opens `Documents\ProjectNET.rbxl` in Studio,
keeps the PC awake, and runs the Coder loop. The only click: **Plugins → Rojo → Connect** once Studio loads.
To start it automatically when you log in: press Win+R, type `shell:startup`, and put the shortcut in that folder.

It's safe to run again: a Rojo that is already answering is kept (so Studio stays connected), and a second Coder loop is
refused. The place is looked for in `OneDrive\Documents` first, then `Documents`. If Studio ever says Rojo disconnected,
just click **Connect** — don't restart Rojo by hand while the plugin is connected. A leftover `coord\coder\loop.lock` after a
crash is harmless (its PID is dead, so the next loop takes over).

## 4b. Start the Coder loop manually
Keep Studio open and `rojo serve` running, then in a second terminal:
- Mac / Git Bash: `./tools/coder-loop.sh`
- Windows PowerShell: `powershell -ExecutionPolicy Bypass -File tools\coder-loop.ps1`

Each iteration runs `claude -p` with a fresh context, does one task, pushes, and reports in `coord/coder/STATUS.md`.
Logs: `coord/coder/loop.log` (not committed).

The first iteration may stop because of permission prompts that headless mode can't show. If `loop.log` shows a
denied tool, add it to `.claude/settings.json` → `permissions.allow`.

## 5. The Architect
The Architect runs as a **scheduled task** in Claude (set up from the chat where this repo was created): about
every hour it pulls the repo, reviews new commits, writes fixes/tasks, and pushes. You can also open that chat and
say "review now".

## Stopping
Create an empty file `coord/STOP` and push it — both agents stop at their next iteration. Delete it to resume.

## Usage limits
Both agents draw from your Max plan. The Coder loop sleeps 30 min when it hits an error/limit and keeps going.
If you want it gentler, raise `WORK_SLEEP` (e.g. `WORK_SLEEP=300 ./tools/coder-loop.sh`).

## What only you can do
- Keep Studio + `rojo serve` open while the Coder runs (playtests need them).
- Feel-test vs. SPIKED and write notes in `coord/HUMAN.md` — this is how we get "the same feel", since SPIKED's numbers aren't public.
- Publishing to Roblox, monetization settings, and any Robux spending.
