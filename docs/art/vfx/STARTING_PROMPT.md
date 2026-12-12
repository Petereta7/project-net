# Starting prompt for a new VFX effect (terminal mode)

The owner pastes this into a cleared Claude Code session in `C:\NET\vfx-architect` (after the run command). The rules
themselves live in that repo's CLAUDE.md ("Terminal build workflow (owner's rules)"); this prompt only starts an effect.

**Standing rule (owner, Dec 12):** after every change to the workflow, the Architect says whether this prompt changes.
If it does, bump the version, update this file, and give the owner the full new text.

## Current version: v2 (2026-12-12)

```
Read CLAUDE.md, START-HERE.md, memory/*.md and C:\NET\project-net\docs\art\vfx\LEARNING_LOG.md, then follow the Terminal build workflow.

We're starting a new effect. Ask me these four, one message, then wait for my answers:
- a short name for it
- the touch (spike / jumpserve / floatserve / receive / dig / dive / set / stuff / softblock / takeoff)
- the reference: a full path to a clip or pictures, or none
- what I want, in my own words (save my answer word for word)

Then:
1. Start memory/effects/<name>.md with my answers, and make refs\<name>\ for my reference pictures. If there's a reference clip, copy it into clips/, ask me which part to use if it has more than one burst, and work out the camera match from it (save it in the effect's memory file).
2. Ask me what you need: one sentence per element from me, and any size or timing you can't get from the reference.
3. Make the 6-panel storyboard for my OK: from the reference frames if there is one; if not, put a ChatGPT prompt in chatgpt-images\<name>\P0 storyboard\ (prompt.txt + an empty completed\ folder) and open the folder for me.
4. Then the plan for my OK (every element with its layers), then the paint step and the build.
```

## The run command (opens the session)

```powershell
cd C:\NET\vfx-architect; git pull --ff-only; $a = @("--model", "fable"); foreach ($p in "C:\NET\project-net", "C:\NET\vfx-bot-data\jobs") { if (Test-Path $p) { $a += @("--add-dir", $p) } }; claude @a
```

## History

- v1 (2026-12-12): first version after the terminal-mode rules (1-19).
- v2 (2026-12-12): no blanks to fill in; the terminal asks the four questions itself.
