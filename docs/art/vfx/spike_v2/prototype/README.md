# The N13 prototype: the exact code of the human's keeper (T-270)

These are the human's look-dev files from `C:\Users\Ahmet\.claude\skills\vfx-designer\work\spike2\`, sent at 5:4x AM PST Dec 9.

| File | What |
|---|---|
| `N13.luau` | **The source of truth for T-270.** It's the complete cue that `netfilm.py` ran for the keeper take: the Ribbon v2 block inlined, then the effect, every layer a closed-form function of the time since contact, with all numbers, timings, colours and placements. |
| `fx_spike.luau` | The prototype body before `gen_cue.py` inlines the ribbon and the take knobs (`__SCALE__`, `__RIBBON_LEN__`, `__NO_ART__`). |
| `patch_n13.py` | The N12 → N13 changes as text replacements: head-on radial sprites, the wider spear cone, the ribbon's glow head and glow puffs, ShockCone, FloorCrown, Glints, and the near-camera fade. |
| `gen_cue.py` | How a cue is assembled. |

The handoff's `spec.md` / `spec.json` is a summary of this code, and the two can disagree. Where they do, **this code wins**. Example: the ink tongues (pass 7's N8: the spec said 16 at one size; the code has the graded tongues and flecks, bloomed forward along the ball).

The code is look-dev only and uses things the game doesn't:
- per-burst `Instance.new`;
- `rbxasset://textures/netlookdev/...` textures;
- its own camera maths.

Port it into SpikeFx / FxMath / Config (pooled, sequences at Init, textures by uploaded id). Don't paste it in.
