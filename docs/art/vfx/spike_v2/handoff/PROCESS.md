# Spike v2: how N13 was made

This is the process record for the spike in this folder, take **N13**, which you named the keeper on 2026-12-09 at
01:41. It covers:
- every rule and direction you gave, in your exact words;
- every take from N1 to N13, with what changed and why;
- the reference study and the art plan;
- every fix made to the vfx-designer skill on the way.

Times are local (UTC−8). The work ran from the evening of 2026-12-08 into the night of 2026-12-09, in two Claude
Code sessions plus the export session. Everything was built and filmed on the NET stage in the Studio place
`vfx-compare`. "test spike" and `C:\NET\project-net` were never opened, nothing was uploaded, and nothing was
published.

Where things are:
- **The takes:** `C:\Users\Ahmet\.claude\skills\vfx-designer\work\spike2\`. Each take's cue is in `cues\N<k>.luau`,
  and the films are in `film1` … `film17`.
- **This handoff:** `spec.md` / `spec.json` (19 layers mapped to Config keys), `clips\` (4 views plus the 1× four-angle
  film), `textures\`, `gates\`, and `compare\` (N12 vs N13 from own at the top level; side30 and floor in subfolders).

---

## 1. Your rules and directions, word for word

These are quoted exactly as you typed them, typos included. Each is followed by what it set.

### 1.1 Standing rules (in force for every take)

**2026-12-08 22:22, the brief (pasted):**
> Use the vfx-designer skill (v2). Studio: work ONLY in the place "vfx-compare", never "test spike"; set
> STUDIO_NAME=vfx-compare for every script. Never publish, never upload, never touch C:\NET\project-net.
>
> Step 1, smoke test: v2's stage and filming code has never run in Studio. Build the NET stage (Stage.build) in
> vfx-compare, serve one spike with Stage.serve, and film it with netfilm.py (presets own and side30). Tell me
> anything that errors and fix it.
>
> Step 2, the new spike: interview me first (the v2 taste interview), then design and build the best spike effect you
> can on the NET stage. Maximum effort: don't minimize it or keep it small for the ball's sake unless I say so in the
> interview. Use the beam ribbon, thorny rings, ink, a white-hot first frame and anything else that makes it hit
> harder. Film it, compare it with net_compare.py against tonight's take A and B-pure, then "export for NET" to
> Documents\vfx-handoff.

**The binding direction already in the skill** (SKILL.md §1, dated 2026-12-09, from an earlier session):
> "I don't care about minimizing the impact for the sake of not covering the ball or keeping it smaller. I want
> maximum effort put into this, don't limit yourself; you should only limit yourself if I mention it during the
> interview. Effect intensity isn't supposed to always be minimal." And: "no louder own view: the effect looks the
> same regardless."

**2026-12-08 22:31, the taste interview (your answers):**
- How big should the spike be? **Max (default)**
- May the spike effect cover the ball at the hit? **Don't care, max impact (default)**
- What should I work from for the new spike? **I have a clip** (you then sent
  `C:\Users\Ahmet\OneDrive\Documents\a46ec1c97af0f787074e478e3f0992eb.gif`)
- Should other players see the same spike as the hitter? **Same as mine (default)**
- Energy: aggressive. This came from the brief ("ink ... white-hot first frame ... hits harder"), so it wasn't asked.
- **Limits: none.**

**2026-12-08 22:35, the art plan (pasted):**
> Before building, make an ART PLAN from the reference study: for each element say REUSE (which existing PNG, full
> path), CODE (draw it with the skill's line tools), or PAINT. For every PAINT item write the complete ChatGPT
> prompt (shared header + item), the exact file name to save it as, and which 2 library PNGs I should attach as style
> references (full paths). Don't trace or copy the clip; describe shapes in your own words. I'll save the paintings in
> Documents\vfx-paint and tell you. For testing in vfx-compare ONLY, you may load PNGs with EditableImage instead of
> uploading (turn on Game Settings > Security > Allow Mesh / Image APIs in vfx-compare if needed); never upload, and
> never use EditableImage in the game repo.

**2026-12-08 22:43 (pasted):**
> Yes, film the stand-in take now. Also: my earlier paintings are now in Documents\vfx-paint\ours (spike stars,
> ink flecks v3, ball trail v3, receive/air strokes; already converted for our court). Use them as REUSE where they
> fit (P1 star, P5 ink, P2 ribbon body?) and only keep PAINT items that are really new for this reference. Update
> ART_PLAN.md and tell me which paintings are still needed.

**2026-12-08 22:51, how textures show without uploading** (asked after EditableImage proved not to draw on particles or
beams): **Studio content folder (Recommended)**.

**2026-12-09 01:22, rule 1 (now SKILL.md §2.10):**
> make it a rule that the effects are always squared with the direction the ball is hit in and the angles are perfect
> i shouldnt have had to tell you it was off, secondly for hte floor vierw the ball shouldnt go over my head it should
> come straight towards the camera but the ball will be invisible the ground view should show what it looks like
> coming straight at you with a ball and with no ball, but the ball will enter the camera head on and go through me
> basically

**2026-12-09 01:30, rule 2 (now SKILL.md §2.11):**
> make it anothe rule all parts of the vfx should be visible from all angles

### 1.2 Directions during the takes

| Local time | Your words | What it led to |
|---|---|---|
| 12-08 22:27 | "Yes, re-film now. I won't touch anything." | the smoke test was re-filmed |
| 12-09 00:51 | "ok im back show the video files" | N7's clips and comparisons were opened |
| 00:53 | "i love our version" | **N7 kept** |
| 00:54 | "give me the instructions for the ribbon painting" | the P2 prompt was given; you painted it |
| 01:07 | "try refilming it with your suggestions" | N9 and N10 (the ribbon tiling and conversion fixes) |
| 01:13 | "show me a normal speed recording of n10 for the vfx we just made" | the 1× film of N10 |
| 01:14 | "something is odd the shockwave after contacting the ball is angled but the ball is going straight can you check on that. this is the swirling effect in the air that happens on contact" | found the 35° ring yaw → N11 |
| 01:16 | "so we have 2 angles so far right i want an angle placed from the floor where the ball is coming directly toward the camera that would be the 3rd angle, so the spike stil happens from the sky, but our camera is placed where the ball would meet our camera on the ground" | the `floor` camera |
| 01:19 | "the angle is good but i dont like how the ball ends up still in the camera when it lands it should go past my camera so its not covering my whole screen also make sure that the shockwave is squared around the direction of where the ball is being hit towards, it shouldnt just be pointed off somewhere random" | the swirl was squared too → N12; the floor camera was moved |
| 01:22 | rule 1 (above) | SKILL.md §2.10; `floor` on the path plus `floor_noball` |
| 01:24 | "great now give the recording for n12 with all the angles this will be the version i pick" | **N12 picked** |
| 01:27 | "make it a mp4 and open the foldcer location" | its folder was opened |
| 01:28 | "just fact check do some of the affects not appear to be visible during certain angles" | the visibility table for N12 |
| 01:30 | rule 2 (above) | SKILL.md §2.11 |
| 01:30 | "yes make n13 with the fixes and open the file location for the mp4 once done" | **N13** |
| 01:41 | "This one (N13) is the keeper." | this export |

---

## 2. The reference study (the GIF, study only)

**Source:** `C:\Users\Ahmet\OneDrive\Documents\a46ec1c97af0f787074e478e3f0992eb.gif`. It is anime footage, 498 × 281,
297 frames at 30 fps (9.9 s). The working strips are in `...\vfx-designer\work\ref_study\` (`overview.png`, which
shows every 6th frame, plus `r0` / `r1` / `r2` at full frame rate). No frame of it is in this folder, in any prompt,
or in any texture: the clip supplied timing and shapes, described in our own words.

**The clip has three hits:**

1. **Frames 0–18, the pinpoint cross.**
   - A hair-thin horizontal and vertical line cross at one point, on a dark ground. The long arm runs along the
     motion.
   - Thin diagonal streaks fan through it in two families: warm yellow-orange, plus a few cool blue ones. The cool
     accent became our `CoolStreaks`.
   - The cross pulses: its centre flares to a tiny white star and the arms brighten for 2–3 frames (f9–f13), then
     relax.
   - It ends in a big hot fireball blob (f14–f23), which we did not use: it is mass, not line.
2. **Frames 138–200, the dark-backed cross with arcs and rings.**
   - A red vertical spike rises out of a banded cel halo: hard value steps (dark → orange → pale), not a soft blob.
     That halo became our code `cel halo` item and the hard-step idea behind P2.
   - A pinpoint white lens cross sits at the contact. Its long arm runs along the line of force.
   - A thick yellow swept arc draws on around the centre, its tail chasing. Droplets shed off the arc, and short
     dark slivers break away. This became our `Sweep` strokes and `Droplets`.
   - Thin vertical sparks stream upward and outlive everything (our `Sparks`).
   - Rings sit across the line of force: small hard ovals stacked along the beam (f≈235–240). Those are our
     `SonicRings`, strung along the path.
3. **Frames 200–255, the big flash and the beam.**
   - A full-frame white or yellow disc and inverted impact frames (white/black) cover the screen for many frames.
     **Not used:** they break the flash rule (no white over 20 % of the screen, at most 3 flashes a second).
   - After it: a long thin white beam, rings around it, and ground rings that grow and thin as they spread.

**What carried over** (timing at the clip's 30 fps, mapped to our 60 fps):
- the snap: full size on the first frame, peak within 2–3 of our frames;
- line, not mass: hairlines, thin strokes, torn slivers;
- the hard cel value steps;
- a cool accent against warm;
- rings across the line of force;
- one layer (the sparks) that outlives the rest.

**What did not carry over:**
- the full-screen white frames and the fireball blob;
- the clip's yellow and red: our spike's palette is hot pink → violet → deep violet, and red is a flash risk.

From the 2026-12-08 22:32 brief, before the clip arrived:
- **One idea:** the whip and the crack. A white-hot instant at the hand, then everything points where the ball
  went.
- **Beats:**
  - f0: white core, the star at 95 %, the ribbon already ahead of the ball;
  - f1: rings;
  - f2: the star peaks;
  - f3–f9: needles fly out and the rings tear;
  - f10–f18: everything erodes to violet;
  - up to f30: the sparks linger and the ribbon erodes from head to tail.

---

## 3. The art plan

The full plan, with the P2 prompt, is in `C:\Users\Ahmet\OneDrive\Documents\vfx-paint\ART_PLAN.md`. The final state:

| # | Element | Source | Art |
|---|---|---|---|
| 1 | White-hot core, f0–f3 | CODE | glow dot |
| 2 | Pinpoint lens cross (long arm along the ball, pulse f2–f4) | CODE | hairline beams |
| 3 | Front needle star, aimed along the ball | REUSE (yours) | `ours\spike_star_aimed_13_net_4x4_v2.png` |
| 4 | Back star | REUSE (library) | `hits\impact_stars.png` → `impact_stars_net_2x2` |
| 5 | Ribbon body and dark backing | **PAINT P2 (yours, done)** | `vfx-paint\spike_beam_strip.png` → second conversion `spike_beam_strip_net_strip_v2` (in `textures\` as `spike_beam_strip_net_strip.png`) |
| 6 | Ribbon white-hot core | CODE | untextured Beam |
| 7 | Cool speed streaks | REUSE (library) | `wind\wind_streaks.png` → `wind_streaks_up_net_2x2` |
| 8 | 2 thorny rings at the contact | REUSE (library) | `hits\shock_rings.png` → `shock_rings_net_2x2` |
| 9 | Thin sonic rings along the path | CODE | arcs |
| 10 | Floor ring | REUSE (library) | `explosions\shockwave_sheet.png` → `shockwave_net_4x4` |
| 11–12 | Swept arc: geometry + painted stroke | CODE + REUSE (yours) | `ours\receive_stroke_net_strip.png` |
| 13 | Droplets | REUSE (library) | `particles\dots.png` → `dots_net_2x2` |
| 14–15 | Ink tongues and flecks | REUSE (yours) | `ours\ink_flecks_net_2x2_v3.png` |
| 16 | Forward sparks | REUSE (library) | `particles\spark_streaks.png` → `spark_streaks_net_4x4` |
| 17 | Banded cel halo | CODE | – |
| – | Full-screen impact frames | not used | flash rule |

Added in N13 with no new art: the glow head (code), glow puffs and glints (`dots_net_2x2`), and the shock-cone lines
and floor crown (code).

How the plan changed:
- **First version (22:40):** 5 paintings (P1 star, P2 ribbon, P3 sweep stroke, P4 ink tongues, P5 ink flecks).
- **After your 22:43 message:** P1, P3, P4 and P5 were dropped because your `ours\` paintings cover them. **P2 was
  the only painting still needed.** You painted it on 12-09, and it has been on the ribbon from N8 on.

**Testing without uploads:** EditableImage loads into TextureContent, but ParticleEmitters show the default sparkle and
Beams show a white strip. So, as you chose, the converted sheets were copied into Studio's local content folder
(`...\Roblox\Versions\version-8d7a1009c17e4ff8\content\textures\netlookdev\`) and loaded as `rbxasset://` paths.
That folder is wiped on each Studio update and can be deleted.

---

## 4. Every take, N1 → N13

Flash figures are the share of the screen a flash covers (the limit is 20 %). Figures marked "meter" come from the
quick measure `flashmeter.py`; the rest are `qa.py net`'s gate.

| Take | Changed | Why | Result |
|---|---|---|---|
| (stand-in) | The prototype `fx_spike.luau` on the stage: every layer of the plan, one clock from the contact, the Ribbon v2 block inlined, textures from the content folder | first look at timing and layering | `film1`, `film2`: the pipeline worked end to end |
| **N1** | The first full take (scale ×1) | baseline | Failed "stands still" (a violet mush lingered); giant blue streak sheets close to the `own` camera; a weak ribbon; rings edge-on to the side cameras; ink, sparks and sweep too small. Own flash 28 % (meter) |
| **N2** | Rings tilted 35° (to read from the side); star lives shorter; streaks small; ribbon wider; ink, sparks and sweeps bigger | N1's problems | Beat N1 from side30 (`ab_N1_N2_side30`). **The 35° tilt was the error you found at 01:14; it stayed in N2–N10** |
| **N3** | A `Solid` spine layer added to the ribbon; everything ×1.35 | more presence and wow | Beat tonight's A (side: impact 14.5 % vs 3.2 %) and B-pure (side 14.5 % vs 7.2 %; from own, B-pure failed on saturated red and standing still). **But it failed flash safety from own: 35.1 % (qa), 41 % (meter)** |
| **N4** | The bodies (star, rings, sweeps) white only on f0, then straight to hot pink; star Brightness 1.4 → 1; back star plain pink → deep violet; sweeps and rings start at pink; smaller ink tongues | a pale-pink body over a third of the screen read as a white flash | Still 42.5 % (meter) from own. The measure counts any ±10 % luminance change, mostly *darker* pink over the sky, so colour alone could not fix it |
| **N5** | **The burst blooms forward along the ball** (`FWD` = 1: star 1.5, back star 3.5, rings 3 / 5 studs ahead, sweeps pushed forward); back star fainter; scale ×1.35 → ×1.15 | the own camera looks along the ball, so a burst on the contact fills its lens | Own 19.2 % (meter): just under the limit, too close. The recorder repeated frames |
| **N6** | `FWD` 1 → 1.8; back star fainter still (alpha 0.62 → 1) | margin under the flash limit | Own 13.7 %, side 6.4 % (meter). Gates pass |
| **N7** | A denser star: two drawings rotated ±14°, opaque for longer, a hotter pink (`HOT` #FF3CAF); ink: 7 tongues (was 5), bigger, drifting 9–16 studs/s with RotSpeed ±90, fading from 45 % | N6 read thinner than B-pure from the side | Own 15.6 %, side 5.6 %. Beat A; beat B-pure from own; too close to call against B-pure from the side. **You: "i love our version". Exported 2026-12-08** (`vfx-handoff\spike-2026-12-08`) |
| **N8** | Your P2 painting on the ribbon (first conversion) | you painted P2 | Gates pass (own 16.2 %). N7 narrowly wins on the numbers; by eye, N8's ribbon reads more like a beam of force. Cheap: the torn pieces repeat at an even spacing (one painting per ribbon segment), and the conversion filled the painting's holes |
| **N9** | Re-converted P2 (holes cut through, white on the spine only); a different tile length and scroll speed per ribbon segment | fix N8's even spacing and blobs | **Worse**: hard square cut-offs where segments meet. A Beam restarts its texture at each segment, so joins are smooth only with exactly one tile per segment. Idea dropped |
| **N10** | Second conversion, one tile per segment (even tiling) | keep N9's lacier conversion, drop its bad tiling | Lacier, see-through, smooth joins. Too close to call against N7; N8 narrowly beat it. You asked for N10's 1× film, and it became the base from here on |
| **N11** | Both ring sets **square to the ball's path**: `ringAxis = d` (was 35° yawed toward `w`), and each sonic ring's axis is the path tangent `tg` (was yawed 35°). New `floor` camera | your 01:14 catch: "the shockwave ... is angled but the ball is going straight" | From the floor, N10's rings read as squashed ovals off to one side and N11's as circles around the ball. Freeze warning traced to the floor ring's slow fade |
| **N12** | The two **swirl strokes squared** to the hit: `sweepAxis = d` (they had been tilted 25° up and 20° sideways). The floor camera moved onto the ball's path at eye height, looking back up it; `floor_noball` added. The cue grepped for any rotated axis: none left | your 01:19 / 01:22 rule | Every view passes (worst flash 7.9 %, own). **You: "this will be the version i pick"** |
| **N13** | Visibility fixes for rule 2, below; then the glow head fades over its last 9 studs to any camera, with no puffs within 10 studs | your 01:28 fact check and 01:30 rule. The first N13 film failed flash from the floor (the glow flying into the lens washed 38.8 % of the screen pink) | **Every gate passes from all four views** (own 8.4 %, side30 2.8 %, floor 6.9 %, floor_noball 2.0 %). **The keeper** |

**What N13 changed, and the N12 problem each change fixes** (the full patch is `work\spike2\patch_n13.py`, plus the
near-camera fade):

| N12 problem (the 01:29 visibility table) | N13 fix |
|---|---|
| The ball trail is a dot from own and from the floor (seen end-on) | **HeadGlow**: a camera-facing pink glow that rides the ball for 0.3 s. **GlowPuffs**: 2 puffs a frame left on the path |
| The thorny rings are a line from side30 (edge-on) | **ShockCone**: 12 lines a ring, evenly around `d`, flaring ahead. They read as spokes from the front and as a cone from the side |
| The sonic rings are thin from the side | 9 thorns a ring (was 5), raked back along the flight |
| The swirl is thin from the side | Each stroke now spirals **forward along `d`**, 4.8 studs a turn: a helix, still square to the hit |
| The floor ring vanishes from the floor camera | **FloorCrown**: 16 strokes standing on the ring, leaning out |
| Sparks and streaks shrink to specks head-on | **Glints**: 12 round camera-facing glints in the same cone |
| The star and lens cross have no direction head-on | They switch to a radial look when the hit comes at the camera (the screen-direction length is under 0.35) |
| The spears are dots end-on | Cone widened from 2–18° to 7–22° around `d`, so they read as spokes |

**N13's visibility check from the footage** (✓ = reads):

| Part | Own | Side30 | Floor | Floor, no ball |
|---|---|---|---|---|
| Ball trail + glow head | ✓ | ✓ | ✓ | ✓ |
| Shock rings + cone | ✓ | ✓ (cone; the flat ring itself is a line) | ✓ | ✓ |
| Swirl | ✓ | ✓ | ✓ | ✓ |
| Floor ring + crown | ✓ | ✓ | ✓ small | ✓ small |
| Star, lens cross, ink | ✓ | ✓ | ✓ radial | ✓ radial |
| Sparks / glints | ✓ | ✓ | ✓ | ✓ |

**The squareness check:**
- **In the cue:** the only `math.rad(` calls left are the swirl's sweep angles (300°, −260°, 165° spans) and the
  spear cone around `d`. None tilts an axis.
- **In the floor views:** every ring and swirl reads as a circle centred on the flight line.

**One honest clash between the two rules:** a flat ring square to the hit is always a line from exactly side-on. In
N13 the shock cone carries the shock from the side. If you want the ring itself to show side-on, it needs replacing
with a ring that has depth (a short tube). That is listed in the open points.

**N12 vs N13, measured for this export** (`compare\`):

| View | Winner | Why |
|---|---|---|
| own | **N13** | 4 of 4 tonal layers vs 2; impact 10.1 % vs 9.5 %. Against it: N12 has more dark ink (9 % vs 6 %) |
| side30 | **N13** | more white-hot core (6 % vs 2 %); impact 4.1 % vs 3.7 % |
| floor | N12 | impact 6.6 % vs 3.9 %. N13's glow head fades near the lens for flash safety, so less of the screen changes; the floor view also warns that the effect peaks at 41 % of its life (advisory) |

---

## 5. What was fixed in the vfx-designer skill

All of these are in `C:\Users\Ahmet\.claude\skills\vfx-designer\`. Backups of the first edits are next to the files
as `.bak`, or in `work\spike2\`.

**Smoke test (2026-12-08)**
1. **`scripts/luau/net/Stage.luau`:** `build()` hides the place's Baseplate and SpawnLocations (`hidePlace()`, values
   kept in an attribute), and `remove()` puts them back. Before this, the Baseplate z-fought the court and the spawn
   decal stood mid-court.
2. **`scripts/luau/net/Cameras.luau`:** during a take it parks the playtest character off-court and tries to hide the
   top bar, and `restore()` undoes both. The top-bar icons still show: `TopbarEnabled` doesn't hide them in this
   Studio build (a known limit).
3. **`scripts/tools/netfilm.py`:**
   - A **focus watchdog** re-raises Studio whenever another window takes the front, and the log names the window
     that took it. Windows Terminal, Discord and the Recording toolbar all did.
   - A `rec.py` crash (0xC0000005) that has already written a clip is now judged instead of ending the run.
4. **`scripts/tools/netfilm.py`, gate cuts:** it writes `<take>_gate.mp4` without the magenta sync flash (which alone
   failed the flash gate) and starts the cut **0.4 s** before the contact, so the camera move falls outside it.
5. **`scripts/net_textures.py`:** `--help` crashed on the cp1252 console; stdout now replaces characters it can't
   print.
6. **`references/prompts/net-volleyball-prompts.md`:** the wrong `--in-layout "4x4 flipbook"` became
   `--in-layout 4x4 --mode flipbook` (6 places, and in your ART_PLAN).
7. **`references/net-stage-film.md`:** a "Lessons from the spike v2 look-dev" section:
   - gate the cut, not the raw clip, with a clean plate;
   - the own camera looks along the ball, so bloom the burst forward and keep the bodies off pale;
   - EditableImage doesn't draw on particles or beams, so use the content folder;
   - the focus watchdog.

**Ribbon and filming (2026-12-09)**

8. **`scripts/tools/netfilm.py`, `--cue`:** a comma list of cue files used to film the ball alone without a word (N8's
   first attempt). It now stops with an error unless `--cue` names a folder or a file. A cue folder with no file for
   a take still films the ball alone, as the self-test expects (140/140).
9. **Ribbon tiling** (found in N9; added to `references/net-blocks-v2.md` under the ribbon's Texture rule during
   this export, because it hadn't been written down yet): a Beam restarts its texture on every segment, so a tiling
   strip must show exactly one tile per segment. Varying it per segment makes square joins.

**Your two rules (2026-12-09)**

10. **`scripts/luau/net/Cameras.luau` + `netfilm.py`:**
    - a new **`floor`** preset: on the ball's path at eye height, looking straight back up it, so the ball comes
      head-on and flies through the lens;
    - **`floor_noball`**: the same camera with the ball hidden.
    - Both are in the self-test, and `references/net-stage-film.md` documents them.
11. **`SKILL.md` §2.10, square to the hit.** Every element with an axis is built around the ball's out direction `d`
    (the path tangent at later beats), with no tilt unless you ask. Before any take is shown, the cue is grepped for
    rotated axes and the `floor` / `floor_noball` views are filmed, where every ring and swirl must read as a circle
    centred on the flight line. The check is reported with the take.
12. **`SKILL.md` §2.11, every part reads from every angle.** No layer may vanish or become a dot or a line from own,
    side30 (side10 / side60 / top), floor or floor_noball. The rule says how to fix each kind:
    - flat parts get depth or a camera-facing twin;
    - long parts get a camera-facing head;
    - aimed sprites go radial head-on.

    A part × view table is posted with every take, and any ✗ or "thin" is a bug.
13. **`SKILL.md` §3.6:** stage films always include `floor` + `floor_noball`.
14. **Flash safety learnt in N13** (in the cue, and named in this spec's open points): anything that rides the ball
    must fade near a camera the ball flies at. A receiver's view is the game's version of the floor camera.

---

## 6. Still open

- **Game film:** this is a stage take. The game film and its gates are owed to lane A: sizes at 10 / 30 / 60 studs,
  quality 1, a 30 fps phone strip, two clients, the opt-outs, and the flash gate on a rally.
- **Uploads:** every file in `textures\` is an upload owed (you or lane A, with your approval). Only the asset ids
  ever enter the repo.
- **Rotation sign:** `ROT_SIGN` = +1 is assumed (counter-clockwise on screen) and is unverified.
- **Config keys:** they come from the exporter's 2026-12-09 snapshot, not the live `Config.luau`, because the game
  repo was not to be touched. Each key needs checking.
- **Cost:** far over the phone target: 94 particles a touch, 8 grid sheets and 54 beam layers. A fallback is named
  in the spec.
- **Clean-up in vfx-compare:** `ReplicatedStorage.NETLookDevArt` and `workspace.NETArtCarriers` are leftovers from the
  EditableImage attempt and can be deleted. So can the `netlookdev` content folder.
