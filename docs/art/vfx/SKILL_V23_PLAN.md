# vfx-designer v2.3 + FxKit: one source of truth for every effect

**Human, 10:2x AM PST Dec 9 2026:**
- "I shouldn't have had to tell you this it should've been known that the coders shouldn't interpret that's the point of the vfx skill is to do the heavy lifting";
- "Yes" to a game-ready export;
- "run some fable agents as planners to see if there's anything else the skill can do to make it easier for our coders".

**Sources:** three read-only Fable planners, one per angle (the coders' side, the skill end to end, lane A and the process). They converge on one root cause and one fix.

## Root cause

The skill hands over **free-form prototype code**, and the game has a **different, particle-only layer model**.

| | The prototype (`N13.luau`) | The game today |
|---|---|---|
| Size and structure | 1509 lines | Particle-only row / tier / override model (`FxMath.Layer`, `touchLook`, `Config.Feedback.Impact.Rows`) |
| Instances | Per-cast `Instance.new` | Pooled emitters |
| Beams | About 120 Beams posed every frame | No Beam or Part layer kind, no per-frame update |
| Properties | Full property bags | `SpikeFx.makeEmitter` writes about 20 whitelisted properties; everything else takes the pool's default |
| Spread | `SpreadAngle(60, 60)` | Spread hard-coded to zero with fanned emitters |
| Values | Used as written | Run-time multipliers (tier `mul`, ChargeScale, DistanceComp) multiply them |

The cost so far:
- **Progress:** after six C commits, 3 of 19 layers are ported.
- **The ink:** it took three commits and two failed film passes.
- **A live leak:** the prototype sets `LightInfluence = 0`; the game runs the default of 1.

## The fix: a Look module on a game-owned FxKit (no port at all)

- **FxKit** (`src/client/Fx/FxKit.luau`, Coder C) is a small runtime. It covers:
  - pooled ParticleEmitter / Beam / Part / Attachment / light rigs;
  - a generic property bag: every property the look sets is written, and every other property is reset to the engine default;
  - one effect clock (`ctx.clock`, seconds since contact; freezable for frame-exact capture);
  - `kit.rand` routed through the deterministic switch;
  - `kit.tex(key)`, which resolves an uploaded id (game) or a local content path (lab);
  - FlashGate and the player opt-outs;
  - a recorder that logs every instance it makes, with kind, name, axis, extents, texture, count and **all effective properties**.
- **A Look** (`src/client/Fx/Looks/<Name>.luau`) is one Luau file in a fixed shape: `return { build = function(ctx, kit) ... return update end }`.
  - It creates things only through `kit.emitter / beam / part / light / onBeat / tex / rand`.
  - It reads `ctx`: contact, `d`, `pathAt`, `cam`, `clock`.
  - Its numbers live in `Config.Anim.Fx.Looks.<Name>` (the "numbers in Config" rule holds); the file reads `N = Config.Anim.Fx.Looks.<Name>`.
- **The lab is a rojo build of the game**, so look-dev runs the **same FxKit and the same Look file**. "Export for NET" writes the Look file and its Config block. The coder **registers** it: which touch and grade play it, and the fallback. Nothing is rewritten.
- **The 1:1 rule becomes mechanical:**
  - **Code:** sha256 of the Look file and of the Config block equals the handoff's.
  - **Properties:** the FxKit recorder's snapshot in the game equals the lab's.
  - **Look:** the parity diff is a regression test.
- **Rows and tiers only choose which Look plays.** They never touch a layer's values.

## Architect rulings

1. Look modules under `src/client/Fx/Looks/` are allowed; their numbers live in `Config.Anim.Fx.Looks.<Name>`.
2. **vfx-lab counts as "the same place" for parity:** it is a rojo build of the same code. The "filmed in game" check still happens in test spike.
3. **A one-time upload staging folder outside git and OneDrive** (`C:\NET\vfx-staging`), approved by the human once. Handoff textures go there with a manifest, so library textures never enter the repo.
4. **`netfilm.py --game` may film test spike** (lane A, filming only: never build, edit or save there). The skill's own look-dev still never targets test spike.
5. **N13 is re-expressed once as `Looks/Spike.luau` on FxKit.** This replaces the T-270 row-by-row port, so the human's keeper is the first Look.

## Skill v2.3 (Architect, built privately; installed by the human)

1. **Cue format = the Look shape on FxKit.** The skill ships a reference FxKit (our own code) that the lab uses until the game's FxKit lands, and C adopts it. N13 is re-expressed in it.
2. **`Lab.snapshot()` / `net_props_diff.py`:** every effective property at f0 / f6 / f12 / f24, diffed between the lab and the game.
3. **Export writes the Look file, its Config block, `spec.json` generated from the recorder** (no hand-drafted spec, so no self-contradiction), `textures.manifest.json` (key, sha256, layout, origin) and the property snapshot.
4. **`net_lint.py`**, run before every film:
   - an axis tilted off `d` (the 35° class);
   - randomness not routed through the kit;
   - `os.clock` used instead of `ctx.clock`;
   - missing textures;
   - ball-riding layers without the near-camera fade;
   - ribbon tiling ≠ 1 per segment;
   - forces UTF-8 output in every tool.
5. **Flash pre-check** from frozen frames before any film; **parity self-calibration** (prototype vs prototype must PASS, and its noise floor is printed); parity on **every** filmed view.
6. **Frame-exact capture:** FxStage `step { e }` plus the injected `ctx.clock`, so gates and parity need no real-time recorder (no focus loss, no repeated frames). Real-time film stays for the human.
7. **Lab from a saved copy of the game place** (one File → Save to File by the human, then `net_lab.py build --base` swaps in the code). This removes the lighting dump and its by-hand rows.
8. **The automatic part × view table** (geometric from the recorder, confirmed per layer from film), for rule 2.11.
9. **Lane A side** (lane A or a small Coder tool):
   - `netfilm.py --game` (one command in test spike: set-up, 60 fps foreground capture, repeat check and re-film, teardown);
   - `--report` (gates, strips and a README draft with the previous pass and the stage reference);
   - `--since-last` (what changed since the last film);
   - `--one-to-one` (all three 1:1 checks in one go);
   - a preflight that writes HUMAN.md lines only when a check fails (disk, Studio, Rojo sync, duplicate modules, focus, staging approval, skill version);
   - an upload manifest tool (sha-checked, skip-if-uploaded, read-back, PreloadAsync, a paste-ready table).
10. **Later:** a tube ring mesh (the flat-ring side-on clash), `beats.py versus` for reference studies, a NET Screen template through FlashGate, and `geo.py` for code-drawn rings and glints.

## Game side (Coder C), in order

1. **FxKit + its spec rows**, from the skill's reference implementation (API, recorder, deterministic switch, pooling, opt-outs, FlashGate).
2. **`Looks/Spike.luau`** = N13 on FxKit, registered for spike perfect; the old SpikeFx rows for the spike stay only as the named fallback.
3. **FxStage ops:** `step { e }` (freeze the effect clock), `snapshot` (the recorder's dump), and a lab attribute that parks the match.
4. **`tools/fx_schema`:** exports the Look / Config schema that the skill's exporter validates against.

## The human (one-time, about 15 minutes at home)

1. Approve `C:\NET\vfx-staging` as an upload directory (Studio → Assistant settings → MCP Permissions).
2. Allow lane A's focus raise and `rec.py` in the auto-mode allow lines.
3. Install skill v2.3, then save one copy of the game place for the lab (File → Save to File).
4. Keep 20 GB or more free on C:.
5. In test spike, set Workspace.PhysicsSteppingMethod = Fixed and save (still open).
