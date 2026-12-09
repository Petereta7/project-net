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
