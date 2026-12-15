# VFX learning log (Architect)

Started Dec 12. Everything the human sent about VFX technique, what it taught, what failed and why, and the
v4.9 backlog. **Rule: every lesson names the tool, rule, helper or check that enforces it, or says
`NOT ENFORCED YET`.** A lesson only written here (or in a reference doc) does not count as done: that is
how the pro answer-key lessons went unused (see L-01).

Public file: no third-party asset ids, no answer-key numbers (those stay in the private skill:
`references/net-answer-key-*.md`, `net-recipes.md` §9 / §1.13).

## 1. Failures and their causes

| ID | What went wrong | Cause | Enforced by |
|---|---|---|---|
| L-01 | Pro answer-key techniques (Beam trio, spin groups, feed, ink twins per element) never reached builds | written into references only; the bot's build prompt still orders "every shaped element (arc, slash, ring, spiral, shard, cone, shell) is a Blender mesh" (v4.4 rule); FxKit has no trio / spin-group / feed helper; checks don't test for them | NOT ENFORCED YET (v4.9 B1-B4) |
| L-02 | v4.8.2 paint step regressed: lost the 2 reference PNGs per painting, the 4x4 flipbook sheets, clean prompts (P2 came out a swirl from a pasted plan fragment) | rewrite routed around the old path (`paint.public()` / `missing()` blank `refs`, `from_requests` drops them); nothing compared user-visible output across versions | NOT ENFORCED YET (v4.9 G1-G3: feature contract + release check) |
| L-03 | Red W1 receive (Dec 12): arcs came out of the head as flat candy-pink slabs, not 4 arcs rising from the floor; sparks from the head; no forcefield; lightning a tall whip | clip study records size / time / count / colour but not ORIGIN, PATH, or distance from the body; no motion rows; checker judges 19 stills; builder fixed checklist rows, not the visual gap | NOT ENFORCED YET (v4.9 S1-S4, C1-C3) |
| L-04 | 104 PASS on a take that looked wrong | measured PASS outranks the vision judge; plan rows only cover the plan | NOT ENFORCED YET (v4.9 C3) |
| L-05 | Our effects read "clean / procedural" | Blender meshes carry the look (about half of the 31 elements on W1); pros use 1-10 simple meshes and let emitters / Beams / textures carry it | NOT ENFORCED YET (v4.9 B5) |
| L-06 | I approved the W1 plan (helped set thickness 0.4 H) without catching the missing motion | reviewed the bot's written plan, not the clip | process: review from frames (v4.9 flow R1) |
| L-11 | The first v4.9 plan file (red aura, Dec 12) pointed at the full 13 s clip while the build is one 1.17 s burst | a plan file carries a time window in its notes, but nothing confirms the bot's side-by-side and judges honour it | process: trim the reference to the burst being built (re-encode, keep the plan's times) before a plan is pushed; NOT ENFORCED YET in the bot |
| L-12 | A check that reads "a dark red line inside a white-hot band" lets a judge pass white or candy-pink arcs (the W1 failure) | colour checks were written from measured bands, not from the owner's words, and named no dominant colour | process: colour checks lead with the owner's words and state what reads at a glance ("the arcs read RED"); NOT ENFORCED YET in the bot |
| L-13 | Terminal-mode red aura (Dec 12): 6 rounds, judge 35-40-45-47-50-50, stalled. Arcs were crescents on tilted planes: long ones closed into hoops, a shared tilt flattened into a bar, steep tilts cut the body and lifted off the floor; arcs matte crimson (white-hot 0.45x, saturation 1.5x) | geometry was re-guessed each round instead of using the plan's rising helix at a fixed radius (kit.helixArc starts at the floor and stays outside the shell by construction); glow treated as hue, not emission layers (ink / core / glow, LightEmission); my L-12 note ('read RED') pushed it toward matte; items outside the top 2 (late big pink sparks, popping ending) never got fixed | process: clean rebuild uses helixArc layers at radius 1.85-2 H and addresses every repeated judge item; NOT ENFORCED YET |
| L-14 | Real-time filming in Studio at ~1900x1100 dropped 13-31 % of frames, so motion numbers were rough | netfilm real time instead of the frame-exact path | use kit.setClock + stepcap.py (net-fxkit.md) for judged takes; NOT ENFORCED YET |
| L-15 | My pre-clear save list wrote arc radius 1.85-2 H into decisions.md, over the owner's later note typed in the terminal ("about 1 player width closer", 4 arcs 90 degrees apart: front, left, right, behind; lightning stays where summoned, stretches around the body, crackles and pops) | I wrote the list without seeing the terminal transcript; the owner's newest words were only in that session | process: before writing a save or plan for a terminal session, read its transcript for the owner's own notes; his newest words win; NOT ENFORCED YET |
| L-16 | The terminal filmed with a patched copy of the skill's film tool (camera matched to the clip) kept only in its scratch folder, which a clear deletes | a tool fix made outside the skill and outside the repo | process: any tool patch goes into the repo (tools/) the same session, and into the next skill version (a reference-camera option for the film tool); NOT ENFORCED YET |
| L-17 | rune-square-spike: my added "nothing below the floor" check made the terminal lift the third frame off the ball's path and shrink the circle haze; the owner: "the height shouldnt be adjusted just so it doesnt clip through the floor" | I added a constraint he never asked for and it overrode his layout | process: never add a constraint the owner didn't ask for as a pass/fail check; raise it as a note; the floor hides what goes under it; NOT ENFORCED YET |
| L-18 | rune-square-spike (Dec 12): the blind judges held at 4-5/10 for 3 rounds (stall rule fired), then the owner steered one part at a time and called the result "amazing" | judges score against the clip / storyboard; the owner's eye is the target. His notes were visual and specific (cloud forms 2.5 s BEFORE the hit, 3D; runes 1 H forward so the cloud doesn't cover the impact; aim the test spike at the back baseline so everything stays in view; brightness-matched comparison film) | rule 17 (stall) hands over to rule 19 (change one part from my words / picture); proposed rule 20 (owner review mode) |
| L-19 | A/B builds decided fast: the cloud built two ways (two Blender shells vs a particle volume), filmed 4 ways (each alone, each in the full effect), folder opened for him | one build per element forces guessing; two credible builds side by side let the owner pick by eye | proposed rule 21 |
| L-20 | What the owner watches: real-time films with a pre-roll (recording starts before the effect) and the folder opened for him; frame-exact films are for judges | judge films start on the contact frame and are not made for watching | proposed rule 22 |
| L-21 | Staging is part of the review: the test hit aimed so the whole effect stays in frame, and no element covering the contact moment; anticipation (cloud forming before the hit) made the impact land harder | the lab default (spike into the near court) hid parts of the effect and pushed them into the floor | proposed rule 23; the game still needs a pre-hit trigger (set / jump) for the cloud: a coder task later |
| L-22 | rune-square-spike, Dec 12-13: about 80 owner-directed takes in one night (r4 to r82), each one small visual note -> real-time film -> folder opened -> next note; the owner said it "did really well". The blind judges were not used after round 3 | fast, small, visual iterations with the owner beat score-driven rounds for taste; the terminal kept his words, asked one or two questions, and said what it chose | rules 20-23 (owner review mode, two ways, watch films, staging); proposed rule 24 (each take restorable) |
| L-23 | ChatGPT paintings came back too detailed and bold ("like when something is hyper ai you can tell because of how bold everything is, it should kind of mesh together and soom simple"); the explosion and cloud were redone simpler | paint prompts asked for detail and contrast | proposed rule 25: paint prompts ask for simple, soft shapes that blend, few details |
| L-24 | The owner's depth recipe for layered parts: one detailed design split into outer (biggest), middle and inner (smallest) layers, only slightly apart, repeating in that order like an upside-down umbrella; the middle layer turns against the other two | flat single-layer rings read plain | proposed rule 26 (craft, general) |
| L-25 | Real-time watch films stuttered (up to 43 % repeated frames); the owner asked to keep refilming until smooth; frame-exact capture can't film the full effect (drops cloud puffs, overwrites TimeScale), so no judge runs since round 3 | Studio load while recording; stepfilm limits with many emitters | proposed rule 27 (refilm watch films until under 5 % repeated, up to 3 tries, else say so); fix stepfilm before the next effect; NOT ENFORCED YET |
| L-26 | Game fit not yet settled: a 10 s cloud build-up before the hit, everything lasting 2x after contact, scale 2-3x, a full-screen flash plus 9-a-second pulses for everyone (owner's choice, with a flashes-off setting) | built as a showcase on a baseplate | before coders integrate: decide how the build-up is triggered in a live rally (a charged special? a shorter live version?), run the performance check (rule 18), make sure the flashes-off setting exists in the game; NOT DECIDED |
| L-27 | Answer key "TheSunEnvAffect" (owner's .rbxl, Dec 13; no scripts; made with the Eclipse animator plugin): a whole sun from 19 ParticleEmitters on ONE attachment, no meshes, no Beams, no code. Every emitter is a near-static FacingCamera sprite (Speed ~0, LockedToPart, Lifetime 10 s, Rate 1-10, random Rotation, slow growth or a fade-in / fade-out Transparency curve), so 10-100 copies per layer overlap at random angles and cross-fade: the surface boils and never looks frozen. Layers are ordered with ZOffset (lens flares and glare at -2..-1 behind, sun / circle sprites at 0, overlays +0.002..+0.011, smoke and specks +0.2). White textures tinted by Color (bright orange, plus darker orange-browns as the back layers). Negative LightEmission (-5, -10) makes dark / smoky layers; Brightness 5-50 with Bloom (Intensity 6, Threshold 2) makes only the hot sprites glow | our clouds and rings 'lock in' and look dead because each is one sprite or one spinning texture | technique for the terminal: alive = many overlapping long-lived sprites at random rotations cross-fading, ZOffset for layer order, negative LightEmission for dark layers. Caveat: built on a black scene with heavy Bloom; our daylight court can't use a scene-wide Bloom 6, so the glow must come from Brightness / layering. Asset ids stay private |
| L-28 | Answer key "crescent slash" (owner's .rbxm + clip, Dec 13; textures from the ZonitoVisuals library plugin): reads well on a daylight baseplate. Body = 4 FLAT static particles (Orientation VelocityPerpendicular, emission Top, Speed ~0, Lifetime 2, Rate 2: overlapping cross-fade), sizes 9-11, layered by ZOffset -0.1 / -0.05 / 0 / +0.1 (a second version uses child attachments named ZOffset_x). Motion with NO flipbook: the new particle Warp + Detail properties. Warp = a distortion texture scrolled along the sweep (WarpScrollSpeedX 1-2, WarpRotation -90, random WarpRotSpeed -10..10, WarpSize 0.2-0.5, BaseWarpStrength 0.3 on the clean glow layer up to 3 on the dim back layers); Detail = a streak texture scrolling through the body (DetailScrollSpeedY -0.6). Recipe: bright clean front layer (Brightness 8, low warp) + an additive glow twin (LightEmission 1) + dim, heavily warped back layers (Brightness 0.1-0.2) = a hot rim and a torn smoky tail. 7 straight Beams (Width 14-25, FaceCamera off, TextureSpeed 0.2-1, ZOffset -0.16..+0.2, colour light blue to dark navy, transparency windows) form the smear behind it. Sparks: paired additive / plain copies, Speed 5-10 with Drag -2 (they accelerate), size pop then shrink. Impact: blurry specks grown fast + one short custom-layout flipbook (the only flipbook). One tint for everything; value range comes from Brightness | flipbook-only motion and single-layer stamps | technique for the terminal; Warp / Detail may still be a Studio beta: confirm it renders in a live game before an effect depends on it, keep a fallback. Asset ids stay private |
| L-29 | Skill v2.13.0 (Dec 15) turns L-27 / L-28 into FxKit helpers: kit.crossfade (alive stack, front / glow / back roles), kit.caps + kit.warp (Warp / Detail with capability check + fallback, OFF in live games until the game opts in), kit.beamSmear; lints craft-alive-stack and craft-warp-fallback; recipes §11; two answer keys. Built by a Fable agent, audited independently by a second (no blockers; 6 should-fix + nits, all fixed), all 15 suites green (kit 467 -> 539, check 210 -> 215) | the pro techniques existed only as notes | ENFORCED by the helpers and lints; Studio tests still owed: Rotation read at Emit, Warp rendering, Clear at play end, negative LightEmission. v2.13.1 (same day): the suites run lune from the game repo (rokit's shim fails outside a rokit.toml folder); installed on the owner's PC, selftest_check 216 / 216 with the real Lune cases |

## 2. Sources and what each taught (Dec 12)

**Bot runs on the same model as me** (`claude-opus-5-5`, `CLAUDE_MODEL` empty). The gap is inputs, memory and
rules, not intelligence. Effort level of the build session: unknown, check (E1).

**Blender Builder channel (beginner tutorials, ~20 transcripts).**
- Frayed / broken shapes: subdivided mesh, Vertex Weight Edit with a cloud-noise texture, Mask modifier at a
  threshold, Smooth, Simple Deform twist 360; stack copies at different scale / rotation / threshold. Gives the
  ragged feathery edge our arcs lacked. -> new Blender mesh kind `frayed`, baked to a few frames (K1).
- Lightning pinned at both ends: thin strip, Displace by animated noise (an empty), weight paint holds the ends
  still; several copies with offset noise. -> pinned crackles that cling to arcs / the forcefield (K2).
- One copy plain black; dark base colour under bright emission (inner / outer tone). Confirms ink twins.
- Bloom via compositor Glare (Fog Glow): bake the soft halo INTO our flipbook renders (K3).
- Rigid-body shatter baked to frames: chips / shards for spike landings (later).
- Roblox's Blender add-on (upload as auto-updating packages): needs browser login, not for the bot.
- Live modifiers and Blender Bloom do not exist in Roblox: everything is baked.

**Forge "Spin Model" (bilibili 永远的孤月).** A Model with an invisible Part that Forge rotates (SpinRotation,
SpinDuration, speed / scale curves); ParticleEmitters on it with LockedToPart = true, Speed 0, a Cylinder
Volume shape: particles ride the rotation and orbit the centre. Beams and other emitters in the same model turn
with it. -> FxKit spin group carrying emitters / Beams / meshes (B2); recipe "orbiting particles" (cylinder,
locked, Speed 0, slight upward acceleration = sparks spiralling up WITH the arcs). The private fancy-slash key
already shows a spun curved-Beam trio slash.

**Fakella / "with Jella" 1 h 34 min course (Opus 5.5 at "Extra" effort shown).**
- His ChatGPT aura image was matched closely in Studio. Why: (1) Claude built it from **VFX Studio's own
  texture / mesh library** (it could not click the plugin either); (2) it switched the scene to night
  (ClockTime 14.5 -> 0.3): glow on black flatters everything, our court is daylight; (3) effort "Extra";
  (4) target = one still of a looping aura, front camera. His spiral ribbons are still flat see-through bands.
- Picture-to-model kit: study image, Blender script, render, COMPARE to the picture, fix, repeat. Our builder
  compares to checklist rows instead. -> key-frame matching (C2).
- "A reference video is all you need" for animation: frames split, per-frame matching.
- His Discord has a VFX md file, picture-to-model kit, ~25 skills, thousands of reference images: ask the human
  to download; review before use; private (P1).
- ForgeGUI: AI images / GUI / icons / thumbnails / 3D GLB via MCP; no VFX found. Possible automated texture
  source for the paint step: free tier test (P2). Never fed SPIKED UI (rule).

**"How to make GLOWING VFX" (Studio).** LightInfluence 0; a PALE colour (not full saturation); Brightness 2-4;
LightEmission ~0.2 -> white-hot core with a coloured rim (full red stays flat red). Same principle as the
pro "clip white" (higher Brightness on greyscale textures). "Run your VFX": Roblox cuts particle counts at lower
graphics quality -> **check and lock the lab's filming quality to maximum (Q1, first)**; W1's 0.29x coverage
and "barely any embers" may partly be filming quality.

**Slash VFX tutorial (TERKUNGTH_BRUH, uses VFX Studio panels).** A full slash from particles only:
- slash layers: flipbook crescent texture (4x4 recommended), Orientation VelocityPerpendicular, LightInfluence 0,
  LightEmission 1, Brightness 10, size ~8 (fit a size-guide part), single emit, size curve fast ease-out,
  RotSpeed high (about -300..-650), Rotation = slash angle, EmissionDirection Top/Bottom flips the spin; 3-5
  layered copies with different crescents / Rotation / RotSpeed;
- wind / swirl layers: STATIC crescent texture, longer life (0.2-1.2), slower spin (RotSpeed -100..-360),
  Speed 0.001, SpreadAngle 5-15, transparency curve;
- spec sparks: EmissionDirection Front, Lifetime 0.3-1, RotSpeed +-500-600, Speed 20-65, SpreadAngle 10-145,
  Drag 4-5 (push out, then slow);
- fire bits: like specs, RotSpeed 0, EmitCount 10-20, texture scale like the slash layer;
- flash: Lifetime 0.05-0.15, Speed 0, ZOffset 1, big, EmitCount 4-5, own attachment ON the slash line,
  size curve 0 -> 1-2 at t 0.15-0.25 -> 0;
- final sparks: VelocityParallel, SpreadAngle 360, Speed 5-45, Drag 4-5.
Shown on a dark grid with LightEmission 1 (additive): on our daylight court prefer clip white + ink.
-> **arcs that spin around the player can be VelocityPerpendicular crescent particles with RotSpeed** on
tilted planes (no mesh), riding a spin group to rise; recipe "particle slash / orbit arc" (R2).

**deso.mp4 (an AI pipeline: Unreal Niagara -> filmed frames -> Roblox flipbooks; Opus 5.5 and Fable 5.2).**
- Pipeline: real video -> AI builds it in Unreal (one script, a specs table per layer) -> his notes -> AI
  corrects -> films every frame -> flipbook sheets -> Roblox plays them. "Make it run by itself: open Unreal,
  build, film, close" (~30 s a run).
- **Black-and-white trick:** film every frame twice, on black and on white, to recover true alpha so dark
  streaks don't vanish (difference matte). Relevant wherever a render or capture has no clean alpha (K4).
- Anime look: one toon shader; colour over life cools in 5 steps (white / yellow core -> red / orange -> near
  black); noise-eroded holes. Note to the AI: "reach the quality of the videos, not copy ours".
- Stepped anime timing: each piece switches to a new shape every few frames; "make the aura's edge new every
  single frame so it crackles".
- Claim: "in Roblox a particle's Size is half its width": VERIFY against our measured sizes (V1).
- 3D glass shields built with a script + Blender in front of a projectile (meshes for real 3D only).

**fwjelaa vault 0.1.0 + claude-eyes v1 (Dec 12; the YouTuber "Fakella" is fwjelaa, FWJ STUDIOS).** Reviewed, nothing
run or installed. Licence: notes / skills CC BY 4.0 (credit "fwjelaa vault"); the make-map / make-anim / make-model
packs, the UI kit and the VFX method are (c) fwjelaa, and he says in his videos they are free to use as long as he is
credited and nobody claims them as their own (human, Dec 12: "we can take it all"). So: code and kits usable, with a
CREDITS line naming fwjelaa vault / FWJ STUDIOS. Roblox asset ids inside his builds belong to VFX Studio's library
and other uploaders. Roblox's asset privacy rule: an image or mesh only loads in another creator's game if its owner
set it to Open Use (any creator, any game) or granted access; Restricted assets fail with an Output error. Human
decision (Dec 12): public Open Use assets, including VFX Studio's library and the ids in fwjelaa's builds, are fair
to use. Check: an id must load in the lab without an Output error (= Open Use); re-uploads can be taken down later,
so keep a fallback texture per role. Ids stay in the private skill (standing rule), never this repo.
- **His blue aura, from his own build notes:** the spiral ribbons are **22 curved Beam segments along a 2-turn
  helix** per ribbon (two ribbons 180 deg apart), each ribbon = a sheet layer + a bright edge + a rim, width tapered,
  transparency fading at both ends, tail flicked outward; FaceCamera OFF (hence the flat bands). Beam facts: with
  FaceCamera off the width runs along the attachment's Y axis, so a ribbon wrapping a cylinder builds each
  attachment as `CFrame.fromMatrix(pos, tangent, tangent:Cross(radial))`; a positive CurveSize1 when both X axes
  point along travel (negative overshoots and leaves bright creases at joints); `Model:ScaleTo` scales beam widths,
  curves, particle sizes / speeds, billboards, not PointLight.Range. Pillar = core / glow / haze FaceCamera Beams +
  thin streak Beams; halo ring meshes precessing; ground rings, two counter-spinning pinwheels, SurfaceGui glow /
  swirl / ripple images; billboard crescents orbiting; crystals = two cones base to base + neon core; 4-point star
  billboards; flat ground ripples via a VelocityPerpendicular emitter; a burst folder with EmitCount / EmitDelay /
  EmitDuration attributes (the VFX Studio / Forge convention). Night lighting, as noted above.
  -> **the helix-of-Beam-segments ribbon is the construction for arcs that wrap and rise around the body** (B6),
  with our dark centre line as a third Beam inside (his "edge + rim" maps to our outer glow).
- **VFX Studio's library catalogue is a public JSON** (about 9,178 entries: id, name, keywords, flipbook grid /
  resolution) and ~400 default meshes ship in the plugin. Location and ids: private skill note. Usable when the id loads
  (Open Use), per the human's decision above.
- **fwjelaa-vfx kit (combat presets; his own asset pack not included, much "untested in Studio"):** rules worth
  adopting (R3): three tones every frame (thin white core, element body, SATURATED dark ink, never grey); flash small
  (~0.6x body), 1-2 frames, 1 frame after contact, at the blade / crescent head, ahead of the body; escalate a FEW
  layers and cut one for each added (his scores DROPPED 8.1 -> 7.7 when he added layers; the limit is the screen and
  the silhouette, not the particle cap); large translucent layers spawn ahead of the body, never wash the character;
  ground rings expand while fading (no stamps); sparks short, draggy, directional, in frame; erosion by cross-fading
  baked stages with soft-edged textures; budgets ~30-70 particles a cast, caps 900 PC / 360 touch.
- **Scoring by a blind panel:** 3 reviewers score a rubric (read at distance, timing layers, colour / value, motion
  curves, sync, direction), median per criterion, bar 8.5. -> our independent check becomes a 3-judge panel with a
  median (C4).
- **claude-eyes:** frame sheets + a side-by-side compare at the same % of each trimmed clip: we already have it
  (study sheets, sbs.py synced at the impact). Gotchas worth keeping: Studio's capture can return an empty dark
  viewport (Studio's fault, not the scene); a Client `execute_luau` that waits during a cutscene resets the camera
  when it returns (wait server-side); version-history notes must pass text moderation.
- His "VFX method" doc is a role prompt (levels, categories, a 7-step process: interpret, decompose, pick the tech,
  timeline, implement, test, refine), useful as a checklist, no new technique.
- Do NOT install the vault's hooks unreviewed (they run scripts on every tool call).
- Reuse plan (P5): port his helix-ribbon aura build, the readability rules and the quality-score rubrics into the skill with credit; consider his make-model kit for meshes. His slash module needs his separate asset pack (not in the vault).

**VFX Forge installed (Dec 12, website licence + Plus; launcher 1.3.0 dragged into the local Plugins folder, then
"Start").** After Start, `shared.vfx` exists in Studio's Edit context with: emit, emitWithDepth, sequence, enable,
disable, pause, resume, isPaused, setSpeed, getSpeed, getEffectiveSpeed, retime, resize, recolor, prepare, init,
deinit, cacheAttributes, restoreAttributes, hookProperty, hookAttribute, setBudget, getBudget, setFrameBudget,
getFrameBudget, effects, scope, setup, PausedChanged, SpeedChanged; plus shared.vfx_forge_sequencer_posed (sequencer
rig state), shared.forge_perf, shared.vfx_forge_hosted. Before Start only shared.VFXForgeLaunchers exists. Sine VFX:
shared.sv (enable / emit / disable). -> F1: the bot plays the pro answer-key files with Forge (ground truth beside our
FxKit copy, same lab camera), uses setSpeed for slow-motion filming, Forge lightning for pinned crackles; the launcher
must be Started each Studio session (check for an auto-start setting); Plus MCP: Forge settings > MCP: Studio Bridge ON; permissions set (Dec 12): Screenshots, Access The Place, Edit Effects, Write Effect Code, Edit Library, Edit Asset Lab, Edit Themes, Generate Images And Meshes = Allowed (generation uses his Plus credits, his choice); Run Code, Edit Scripts, Network, Upload Assets = Blocked; nothing on Ask (the bot runs unattended). No API key (per the human). Agent side (docs, Dec 12): remote MCP `https://mcp.zili.dev/forge`, OAuth in the browser (no key), approve on zili.dev ("Connect an agent", 10-minute one-time request); Claude Code: `claude mcp add --transport http --scope user vfx-forge https://mcp.zili.dev/forge`, then `/mcp`. Tools: guides (effect_guide, library_guide, lab_node_guide, lab_shader_guide, theme_guide), studio_list/target/ping/request_permission, studio_screenshot(+crop), studio_execute_luau (sandbox), effect_read/add/set/preview, effect_code_read/edit/write, library_list/search/read/preview/scan/import/edit/apply/upload/jobs, lab_node_* (Asset lab: textures render in an open https://lab.zili.dev tab; meshes in Studio; lab_node_render compares with a target texture), lab_mesh_read/edit/write/render (Luau mesh generators), lab_shader_* (web Lab shader nodes), theme_*. Relay time 40 h/week with Plus (Monday 00:00 UTC reset). **The bot runs Claude with --strict-mcp-config (runner.py), so a user-scope server is ignored: v4.9 adds vfx-forge to the bot's mcp.json + ALLOWED_TOOLS (F2) and a --check that it is authenticated.** **Connected (Dec 12, 9:26 PM):** Claude Code (user scope) signed in to vfx-forge; studio_ping: VFX Forge plugin 3.5.0, vfx-lab.rbxl (place id 0, local); held: place, lab, effects, effect_code, library, themes, screenshots, generate; blocked: edit_scripts, run_code, network, upload. Web Lab: no node files yet; renderer absent until a lab.zili.dev tab is open. **Verified (Dec 12):** `shared.vfx.emit(workspace["Flame Color Practice"])` plays the pro flame original in the lab (inserted from the human's rbxm; removed after, never saved into vfx-lab).

**Forge-only test (Dec 12, 13.5 min, Claude Code + vfx-forge, no pipeline):** right construction (helix arcs, a shell), wrong energy: everything about a third of the clip's size, the contact burst nearly empty, arcs thin clean lines without a clipped-white glowing core, arcs late (0.3 s vs 0.05-0.15 s), silhouette dark red at contact (should be black), no visible crackles, few sparks. Lesson L-07: an agent with tools but no measurements underbuilds; size in player heights, screen coverage, the body map and key-frame matching must gate every round. Lesson L-08: check the human's words against his frames before passing them on.

**Forge-only rounds 2-5 (Dec 12):** round 2 fixed scale (arcs ~3-3.5 H) but arcs became a stacked white coil and the burst a pink fog; round 3 got 4 tilted half-turn strokes, a red spiky burst and a real break-up, but overcorrected into flat dark red with no glow; round 4 ~65%: bands still thin and scratchy, contact too big and flat, arcs a flat ring at chest height, silhouette back too early, too many white cross-stars; the owner then saw later rounds get WORSE (patches piling up). Lessons L-09: keep the best version and revert a worse round; fix only the top 2 differences per round; rebuild clean from the full spec after 3 patch rounds; guard against overcorrection by checking brightness / coverage / size every round. L-10: FaceCamera ON for neon-band arcs; texture continuous across beam segments; fire particles on the effect clock. Written into the v4.9 spec before the build.

## 3. v4.9 backlog (BUILT Dec 12: skill v2.12.0 + bot v4.9.0; audited; see the bot README v4.9.0 and the skill CHANGELOG)

Guard: **G1** feature contract (FEATURES list, each with a selftest; backfill every version's README),
**G2** release check vs the previous zip (blocks a release on a lost feature), **G3** restore the paint step
(2 refs per item: clip crop + shape guide; 4x4 sheets on black for flame / smoke / wisp / ring / spark; clean
prompts; sheet-aware cleaner `--sheet` / `--bg`).
Study: **S1** per-element origin / path / distance from the body / core vs edge colour (ask when unsure),
**S2** body map (effect share at feet / torso / head per beat; centre-height curve), **S3** "what's missing"
pass (study + Gemini), **S4** ask the one or two things the effect must get right; top-weighted rows.
Checks: **C1** motion rows (start point, path) scored by S2, **C2** key-frame matching with a matched camera
(pull 4-6 stills, compare / fix each), **C3** ranked visual-difference list opens every round; a dispute by the
independent check beats a measured PASS. **Q1** lab filming at maximum graphics quality.
Build: **B1** rewrite the "every shaped element is a mesh" rule (arcs / slashes / rings default to Beam trio or
particle crescents), **B2** FxKit spin group (emitters LockedToPart, Beams, meshes; speed / scale curves),
**B3** FxKit Beam-trio + feed helpers, **B4** check: every bright arc / slash / ring has its own dark copy,
**B5** mesh budget near the pro ratio; art plan says why each mesh is a mesh, **B6** helix-of-Beam-segments ribbons for wrapping / rising arcs, **R3** fwjelaa readability rules, **C4** 3-judge blind panel (median), **R2** recipes (orbiting particles,
particle slash / orbit arc, glow model from the glow tutorial).
Blender: **K1** `frayed` mesh kind, **K2** pinned crackles, **K3** glow baked into flipbooks, **K4** black/white
double render where alpha is unreliable.
Flow: **R1** private repo `project-net-vfx` (human creates it; Claude GitHub app): Architect does study / plan /
audit, bot builds / films / measures; memory files (START-HERE, taste, lessons, decisions, FEATURES); bot
"build from a plan file" + result push. **E1** check / set the build session's effort level.
Assets: **P1** review Fakella's VFX md + picture-to-model kit (private), **P2** ForgeGUI free-tier texture test,
**P3** VFX Studio: price, library contents, licence for published games (look-dev only until cleared).
Verify: **V1** Roblox particle Size vs drawn width.

**Assets decision (Dec 12):** the human will buy **Sine VFX** (Creator Store, $7.99; 14k+ assets: textures, beams, meshes, mesh flipbooks; Studio API `shared.sv` + an in-game runtime). Sine VFX's Discord told him the library may be used in his published game. Library asset ids stay private (never this public repo). v4.9: library textures first, ChatGPT paintings / Blender fill gaps (P4). Probe its API from the command bar after install.

## 4. Human taste (from his notes, Dec 12)

- Arcs swirl around the body starting at the floor, rising; 4 distinct arcs. **Corrected Dec 12 (after the Forge-only test):** the arcs swirl FARTHER OUT than the forcefield, wide (about 3.5-4 player heights across in the clip), not tight to the body; "too far apart" was never "hug the body" (my mistake passing it on unchecked).
- The forcefield is a SPHERE around the body (not an oval / body-shaped shell); the arcs swirl outside it.
- Arc look: dark red neon centre line, light neon outer glow, frayed edges.
- Lightning compact, clinging to the arcs and the forcefield; never long whips.
- Sparks rise WITH the arcs, wrapping them.
- An electric forcefield sphere around the body (see above).
- His numbers beat measured ones (standing rule).

## 5. Delivered (Dec 12)
- Skill v2.12.0 (zip sha256 7e15442080232fa5...), bot v4.9.0 (fbca9554e54ff48d...; the first zip d2a632fcbc742044... failed 5 Forge checks on the owner's Windows PC: Python helpers piped to a file wrote cp1252 and crashed on a "✓"; now every Python child gets PYTHONIOENCODING=utf-8 / PYTHONUTF8=1 and two new checks simulate cp1252; 911/0, 913/0 with the skill installed, 911/0 under a cp1252 parent). Built by four Fable agents (S1 FxKit/lints/recipes, S2 measures/sheets/Blender/filming, B1 paint/guard/Forge/assets, B2 study/plan/rules/loop/repo), then an independent Fable audit (1 blocker: net_check could not find helixArc/beamTrio rows; 8 should-fix; all fixed) and a re-run of every suite: skill 15 suites green (selftest_kit 467 with lune), bot 909/0 (911/0 with the skill installed), release_check CLEAN, 107 contract features held. Not verifiable here: Studio (Beam/FaceCamera/LockedToPart behaviour, graphics-quality writes), Blender (frayed/crackle/compositor glow), Forge OAuth in the bot profile, Windows taskkill / Credential Manager.
