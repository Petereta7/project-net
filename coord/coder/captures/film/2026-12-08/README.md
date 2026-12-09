# Film loop pass 2 — Bots6 remote views (T-256 part A item 2, Coder A, ~9:40 PM PST Dec 8)

Code on film: main @ 0f206fe (= e48e951: T-258 C slices 2 + 3 in). Studio Play Solo on test spike, Rojo synced (SpikeFx /
Config / JumpMath byte counts in Studio = disk), input lock ON for the session (off, read back false, at the end).
Bots6 bots-vs-bots rally watched from spectate with a pinned film camera (HUD, hitbox boxes and my own character hidden on
this client only). Every touch here is a **remote (others) view**: x0.6, no white core expected.

**Capture limits (read before judging):** MCP `video_capture` records ~10 fps here (Studio rendered 15 fps), caps at 30 s.
A 0.3 s effect is 2–3 captured frames. These are **look clips**, not 60 fps gate takes. The 60 fps own-view takes wait for
C's T-269 FxStage (the MCP `require` gets un-Init'ed module copies, so a client cue can't fire the live effect code).

| clip | what | verdict (one line) |
|---|---|---|
| `bots6-rally_wide_remote.mp4` | 27 s whole-court sideline, 3 rallies | Pipeline proof: at ~60–90 studs the touch effects are near-invisible except the spike star; the grey frames are Stillpoint's freeze, not VFX. |
| `stillpoint-spike-blocked_remote_net-side.mp4` (+ `_4x-slow`, `_strip.jpg`) | a Stillpoint spike into a block at the net | Magenta star + dark-rimmed ink flecks (2 captured frames) + a pale-blue band ring round the blocker that outlives the star by a frame; reads clearly at ~30 studs, star shape is loud for a remote x0.6 view. |
| `stillpoint-spike_remote_close.mp4` (+ `_4x-slow`, `_strip.jpg`) | a Stillpoint spike ~8 studs from the camera | Star fills most of the crop for 1 frame then breaks into ink flecks: shape and dark rim read well; the saturated magenta is the loudest colour on screen. Ball not in the burst frames, but at 165 studs/s it moves ~16 studs a captured frame: **inconclusive at 10 fps**, re-check G4 at 60 fps. |
| `spike_remote_net-side.mp4` (+ `_4x-slow`) | a spike burst mostly off-frame left of the camera | Only the tail is in shot; kept as a second spike sample, no verdict on shape. |
| `set-receive-glints_remote_close.mp4` (+ `_4x-slow`, `set-glints_strip.jpg`) | B-side sets / receives a few studs from camera | Small pink spark ring at the hands on contact: subtle, correctly quieter than the spike (G7 order holds); short (≈2 frames). |

Not seen in this pass: the jump take-off swirl (slice 3: no take-off near a camera while recording; logs show no
error), dive dust, serve pop, receive swirl at a readable distance, block band at its v3 id (see below).

**Console:** `ContentId: rbxassetid://91268942405481 failed due to: Asset content representation is being generated` ×3
during a block: that is `Textures.BlockBand` (pass5/block_band_net_2x2_v3, uploaded 5:36 PM). The band ring in the
blocked-spike clip may be a fallback, not the v3 sheet. Re-check the asset in the next session.

**qa.py net gates on these clips: NOT VALID** (reported, not used): its plate is frame 1, so the end of Stillpoint's grey
freeze reads as a 37–48 % "flash" and moving bots read as effect pixels (duration / freeze FAILs on bodies). Valid lines:
flash_rate PASS (≤ 1 start a second; 3 in the set clip, at the limit, from three different hands), red PASS on all four.
Valid gates need FxStage takes with a clean plate (`--plate-seq`, effects off).

# Film loop pass 3 — own views through the real input path (T-256 part A item 2, Coder A, ~10:40 PM PST Dec 8)

Code on film: main @ 36b70bd (= e48e951 + coord). Play Solo on test spike, input lock ON (off at the end, read back false).
My character moved onto the court at (-15, 3, 0); the ball launched by `BallDebugLaunch`; the touches pressed by
`InputInject` (BumpStance + PrimaryHit, SetForward, Jump + PrimaryHit), so the **client fires its own touch** (prediction + echo,
the real own-view effect path). Film camera pinned at RenderStep Last + 20, HUD and my hitbox boxes hidden on this client.
Same capture limit as pass 2: ~10 fps, so these are **look clips**. Real-time cuts are 0.6 scale; `_crop.jpg` = full-res crops.

| clip | touch (console) | verdict (one line) |
|---|---|---|
| `receive_own_pass3.mp4` (+ `_4x-slow`, `_crop.jpg`) | Receive, charge 0.64, buffered, correction 0.000 | The painted swirl moves: puff (27) -> ring of orange strokes spinning (28) -> flecks thrown off (29), gone by 30; reads at ~10 studs. **The 2 cloud puffs are still on** (frame 27): A-267 (`Puffs = 0` on own perfect / good) isn't in code yet (C). |
| `set_own_pass3.mp4` (+ `_4x-slow`) | Set forward, charge 0.64, buffered, correction 0.000 | Nothing visible at the hands: expected, this grade's rows are 0.25–0.3 studs with no sparks (perfect not reached by this harness). |
| `spike_own_pass3.mp4` (+ `_4x-slow`, `_crop.jpg`) | Spike, charge 0.70, 131.1 studs/s (Mid tier), correction 0.000 | Contact glint (25) -> pale-pink star beside the ball (26) -> purple ink flecks swirling round the hitter (27) -> thinning (28). The ball stays visible on every frame. Reads well own-view. |
| `takeoff_own_pass3.mp4` (+ `_4x-slow`, `_crop.jpg`) | the first spike try's jump (a whiff) | **No take-off swirl under the feet** on any frame (the pink disc is the landing marker). The rig fires but draws under the floor: Q-212 (`ZOffset -1` on a ring 0.05 up). |

Asset: `Textures.BlockBand` 91268942405481 reads back **Active + Approved** (Open Cloud) and PreloadAsync **Success** in Studio
now, so pass 2's "being generated" was the processing delay; no re-upload.

Not filmed: dive, block (stuff / soft: Q-211), jump / float serve, receive / set perfect, remote view of these, the spike's floor
ring on its own. qa.py net not run: same moving-body plate problem as pass 2; valid gates wait for FxStage.
Harness note: after the teleport the server logged `RootReport ... fell back to the server root` and the spikes printed
`root offset 7.10 / 12.77`: the server's root copy was stale from my teleport (harness-made, not play).
