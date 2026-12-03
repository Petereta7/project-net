# 10 · Human touchpoints

Only the human can do these. Collect them in `coord/HUMAN.md` (append only) and tell him in plain words.

## Actions on his PC

- **Rojo → Connect** in Studio when the plugin drops. To make it automatic, allow `tools/rojo_click.ps1` in Coder A's Claude
  permissions (approve the prompt with "don't ask again", or add an allow rule to that clone's `.claude/settings.local.json`).
- **Relaunch a coder** that stopped (usage limit, crash). Check the window when a lane is silent for more than 90 minutes.
- **Open the right place:** test spike (Open from Roblox), not a local file or an AutoRecovery copy.
- **Open Cloud API key:**
  - scopes `universe-datastores.objects:read` and `objects:list` on test spike;
  - stored only as the repo secret, never pasted anywhere else.
  - It is still 403 as of Dec 3, so the live report is blocked until he fixes the key.
- **Publishing:** never done by an agent. Before any public test he also does the content-maturity questionnaire and the age
  settings (`docs/research/library/GAME_DESIGN.md` §4).

## Decisions (feel and product calls)

- Ball speed (the global Ball speed slider), and any change that alters how the game feels. Send him numbers and captures, recommend
  one option, then let him pick.
- **Open as of Dec 3 1 PM:**
  - idle-breath rise: (a) 0.2 with the waist gap, (b) 0.08, the interim default, or (c) a rise from the legs;
  - the remaining block-outs.
- "Do what you think is best" means the Architect decides and reports what it decided.

## How to talk to him

- Short status lines.
- Plain words: say "the early-middle block fix", not "A-147".
- Numbers in human terms: "bots dig 7 fewer of every 100 attacks".
- Say clearly when something is blocked on him, and what to click.
