# 08 · Studio sessions (lane A only)

## Before any session

1. **Right place:** test spike, `PlaceId 88471203703459`, universe `10779935430`. Not a local `ProjectNET.rbxl` (PlaceId 0), not an
   AutoRecovery file.
2. **Rojo sync current** (T-145 routine):
   - the watchdog reports `ok`;
   - Studio's `Shared.SyncStamp` matches HEAD's stamp file;
   - `git diff <stamp sha>..HEAD -- src default.project.json` is empty.
3. **Plugin disconnected?** Run `tools/rojo_click.ps1 -Saved` (it clicks only inside Studio's window).
   - If the session's permission layer refuses it, **don't work around it** (no MCP mouse input).
   - Park the rows, write one `coord/HUMAN.md` line ("Rojo → Connect"), and do offline work.
4. **Input lock ON** if the human's character is used or driven (`NetDebugClient.InputLock`). Read it back. Turn it OFF at the end.
   Otherwise park his character off court and spectate.

## During

- Drive everything through the debug bridges (`BotDebug`, `BallPhysicsDebug`, `InputInject`), never real input.
- **Batch:** one Play session runs every owed row you can. List the rows before starting.
- Artefacts, not adjectives:
  - captures (`coord/coder/captures/<id>-*.jpg`);
  - console error count;
  - PerfProbe numbers;
  - exact readouts.
- Lag matrix for netcode rows: L0 (none), then the Network Simulator at L2 (and L3 for timing work).

## After

- Studio edits: **none.** Never edit scripts in Studio; edit `src/` and let Rojo sync. Nothing saved, **never published.**
- Harness changes made for the run: reverted with `git checkout`, then Studio re-synced to HEAD.
- STATUS: the session line (place, stamp, lock on/off), the table of results, captures, console, and what is still owed.
