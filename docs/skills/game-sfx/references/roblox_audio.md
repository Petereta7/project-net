# Roblox audio reference (checked Dec 5 2026)

Tags: **[V]** read in the cited source this session · **[V2]** community post or third-party summary,
not official · **UNVERIFIED** not confirmed, measure in Studio · **(rec)** our recommendation.

## Contents
1. Uploading: formats, limits, quotas, moderation, privacy
2. `Sound` properties
3. RollOffMode
4. SoundGroup, ducking and the SoundEffect classes
5. SoundService
6. Playing on the client: latency and preloading
7. The Audio API (AudioPlayer, AudioEmitter, ...) and whether to use it
8. Spatial audio
9. Project NET today and the wiring rules
10. Sources

## 1. Uploading

| Item | Value | Tag |
|---|---|---|
| Formats | `.mp3`, `.ogg`, `.wav`, `.flac`; single track | [V] audio assets page; Open Cloud lists the MIME types audio/mpeg, audio/ogg, audio/wav, audio/flac [V] |
| Size | < 20 MB | [V] |
| Length | < 7 minutes | [V] |
| Sample rate | ≤ 48 kHz | [V] |
| Channels | mono, stereo 2.0, 3.0 or 5.1 | [V] |
| Quota | **Conflicting.** The audio assets page: 100 per 30 days unverified, 2,000 per 30 days ID-verified ("a simplified monthly limit"). The Open Cloud usage guide: 10 per month unverified, 100 per month ID-verified. The May 2024 DevForum post also said 10/100. | [V] both pages; the audio page reads as newer, and the quota planner defaults to it (100 / 2,000). Read the account's real number on the upload page before the first batch and pass `--limit` if it is lower. Each take (variation) is one upload. |
| Cost | free within the quota | [V] |
| Updating | an audio asset can't be updated (re-upload makes a new id) | [V] Open Cloud table |
| Transcoding | "Studio transcodes imported audio" and may reject corrupt files or files with bad headers or frames | [V]. The output codec and bitrate aren't documented: UNVERIFIED. |
| Classification | Roblox labels each upload a *sound effect* or a *song* automatically. | [V] |
| Moderation | Uploads go to a queue and are visible only to you until they pass. Open Cloud returns an operation; poll it for `moderationResult.moderationState`. Moderation actions on sound effects can't be appealed. | [V]; the no-appeal rule is from the May 2024 post [V] |
| Rights | You must hold the legal rights to the audio, and it must follow the Community Rules and ToS. | [V] |

**Privacy and permissions.**
- New audio is **private** by default. Since March 22 2022 only the owner can use it until permissions are granted [V 2022 post].
- After moderation you can reuse it in your own projects and grant use to specific collaborators and experiences [V audio page].
- To grant access: Creator Dashboard → asset → Configure → **Permissions**. The Collaborators tab takes users or groups; the Experiences tab takes universe ids. In Studio, a clickable Output error offers to grant the place access [V asset privacy page].
- A grant to an experience can't be revoked [V].
- An experience without permission doesn't hear the audio, and Output shows a clickable error [V].
- **Rule (rec):** upload as the owner of the experience (the same user or group), or grant the universe right after upload. Then confirm in a live server, not only in Studio.

**Delivery: what we ship and why (rec, `scripts/roblox_delivery.py`).**
- **Our targets stay:** mono 48 kHz WAV master, **−18 LUFS momentary-max**, **≤ −2 dBTP**, lead **≤ 5 ms**.
  A bought SFX skill we studied ships stereo OGG at −17 LUFS *integrated*, ≤ −1 dBTP, with 2 ms of lead kept. Why we differ:
  - *Momentary-max, not integrated.* Integrated loudness is undefined under 400 ms and gated; most of our hits are
    0.25–0.65 s, so the 400 ms momentary window is the one measure that works for every one-shot (`loudness_and_format.md`).
  - *−2 dBTP, not −1.* We upload the lossless master and Roblox encodes it; −2 dBTP is the encoder-input level
    (EBU Tech 3344). −1 dBTP is right for a file that is already the decoded lossy file, which is his case.
  - *Mono.* Our contact sounds are 3D. A stereo file on a positional emitter behaves in undocumented ways (§8) and
    is twice the size. Stereo only for non-positional beds and UI.
  - *One level for every sound,* so `Config` Volume is the mix. His −17 vs our −18 is 1 dB: not worth a second standard.
- **Wind-ups get a `PreRoll`.** A sound with a lead-in before its hit starts `PreRoll` seconds before the contact
  frame. The value is the recipe's hit time (`render_sfx.py` writes `pre_roll_ms`), **not** the loudest event in
  the file. `roblox_delivery.py preroll FILE --render-log X.render.json` prints the Config line and the rule:
  `hitIn >= PreRoll`: `task.delay(hitIn - PreRoll, play)`; `hitIn < PreRoll`: `TimePosition = PreRoll - hitIn`, then
  play. The older `PeakOffset` field (`sound_spec.py --peak-sync`) is the measured-peak version for pure whooshes.
  Setting `TimePosition` before `Play()` on a preloaded `Sound`: works in the docs, timing accuracy UNVERIFIED in Studio.
- **Quota: every take is one upload.** 77 pass-1 takes = 77 uploads; four takes of ten sounds = 40.
  `roblox_delivery.py quota --manifest docs/art/sfx/manifest.json` plans 30-day batches (default 100, `--verified`
  2,000, `--limit N` for the account's real number, `--used`, `--reserve` 10 for re-uploads after listening,
  `--first Spike,Receive`). A re-upload is a new id and a new quota unit (assets can't be updated).
- **Repo versus live.** `roblox_delivery.py live --config src/shared/Config.luau --manifest docs/art/sfx/manifest.json`
  flags every `Config.Audio.Banks` entry with an empty id (that bank is silent in the live game) and every manifest
  take without `roblox_asset_id`, and compares slot counts with take counts. On Dec 9 2026: 20 of 20 banks empty
  (59 slots), 77 of 77 takes without an id [M]: the sounds exist in the repo, none is in the game yet.

**Public distribution (Creator Store).**
- Requires: age 13+, ID-verified, good standing, the Audio Distributor application and the audio ToS [V May 2024].
- Sound effects only (no music or speech), and **< 10 s** [V].
- Distributing is done in Creator Hub, not in Studio [V].
- Groups can't acquire Creator Store audio [V May 2024; may have changed].
- **(rec)** Never distribute Splice-derived or Sonniss-derived sounds. Both licences forbid passing on the sounds as standalone SFX (see `sourcing_and_licensing.md`).

## 2. `Sound` properties ([V] the Sound class page unless tagged)

| Property | Range / default | Use |
|---|---|---|
| `SoundId` | content id | `rbxassetid://<id>` or `rbxasset://sounds/...` (built-in) |
| `Volume` | 0–10, default 0.5 | Per-play gain. The mapping to dB isn't documented: we assume linear amplitude (0.5 ≈ −6 dB), UNVERIFIED. A SoundGroup scales playback without changing this property. |
| `PlaybackSpeed` | ≥ 0, default 1 | Pitch and speed together (tape-style). Semitones: `2^(st/12)`; ±0.5 st = ×0.9715…1.0293. |
| `RollOffMode` | enum, see §3 | distance curve for 3D sounds |
| `RollOffMinDistance` / `RollOffMaxDistance` | studs | 3D only (parent is a BasePart or Attachment). Meaning per mode, §3. |
| `SoundGroup` | SoundGroup | the mix bus (§4) |
| `TimePosition` | s, default 0 | set to 0 before `:Play()` on a pooled voice |
| `PlaybackRegion` / `LoopRegion` | NumberRange | play or loop part of a file (needs `PlaybackRegionsEnabled`) |
| `Looped` | bool | beds |
| `IsLoaded`, `Loaded` | | check `IsLoaded` **before** waiting on `Loaded`, or the wait can hang |
| `PlayOnRemove` | bool | plays when destroyed; don't use for gameplay feedback |
| `Playing` | bool | always replicates |
| Deprecated | `EmitterSize`, `MinDistance`, `MaxDistance`, `Pitch` → use the RollOff* properties and `PlaybackSpeed` | [V] |

**3D vs global.** A Sound parented to a BasePart or Attachment is 3D. It plays from the part's position (or `WorldPosition`), gets distance attenuation and **Doppler**. Anywhere else it is global, at the same volume everywhere [V].

## 3. RollOffMode ([V] enum page)

| Mode | Behaviour |
|---|---|
| `Inverse` (0) | Full volume up to Min, then gain = Min ÷ distance. **Max is ignored**: never fully silent. |
| `Linear` (1) | Straight-line fade between Min and Max. |
| `LinearSquare` (2) | Linear, squared: a steeper fade near Max. |
| `InverseTapered` (3) | The lower of Inverse and LinearSquare: natural near Min, reaches silence at Max. **Project NET uses this** (Min 10, Max 150 studs). |

## 4. SoundGroup, ducking and the SoundEffect classes

- `SoundGroup.Volume` 0–10 multiplies its sounds (0.5 × 0.5 = 0.25 effective). Groups nest. A Sound joins by its `SoundGroup` property, not by its parent [V groups page].
- The groups page now says SoundGroups are "discouraged in favor of the more robust functionality of audio objects" [V]. They still work; see §7.
- **Ducking:** put a `CompressorSoundEffect` on the low-priority group (Crowd) and set its `SideChain` to the high-priority Sound or group (Effects) [V].

| `CompressorSoundEffect` | Range / default [V class page] | Starting value (rec) |
|---|---|---|
| `Threshold` | −80…0 dB, default 0 | −30 |
| `Ratio` | 1…50 (groups page) | 4 |
| `Attack` | 0.1…1 s on the class page (the groups page says 0.001–1): conflicting | 0.1 |
| `Release` | 0…5 s (class page), default 0.1 | 0.4 |
| `GainMakeup` | −30…30 dB, default 0 | 0 |
| `SideChain` | Sound or SoundGroup | the Effects group |

| Other SoundEffect | Facts [V] | Use (rec) |
|---|---|---|
| `EqualizerSoundEffect` | `LowGain` (< 400 Hz), `MidGain` (400–4000 Hz), `HighGain` (> 4000 Hz); each −80…+10 dB, default 0 | Muffle distant or behind-net sounds (HighGain −6…−12). A fixed three-band EQ with no frequency controls. |
| `PitchShiftSoundEffect` | `Octave` 0.5–2, default 1.25. Changes pitch without speed. "Can be computationally expensive." | Avoid for per-play variation; use `PlaybackSpeed`. A forum reply says AudioPitchShifter sounds better [V2]. |
| `ReverbSoundEffect` | (named on the groups page) | Optional gym room on the Effects group; prefer the room baked into the asset (cheaper). |
| `SoundEffect.Priority` | order of effects | |

## 5. SoundService ([V] class page)

| Property | Default | Note |
|---|---|---|
| `RespectFilteringEnabled` | true | A sound played from a LocalScript plays **only on that client**. Our feedback is client-only by design. |
| `DistanceFactor` | 3.33 studs per metre | for Doppler |
| `DopplerScale` | 1 | **UNVERIFIED risk:** pooled Attachments that teleport to a new contact point may produce a Doppler pitch blip. Listen for it; if present, use a fresh voice or `DopplerScale` < 1. |
| `RolloffScale` | | scales all Sound attenuation |
| Listener | the current Camera by default | 3D sounds are heard **from the camera**, not the character. Keep `RollOffMinDistance` ≥ the camera-to-character distance, so your own touches play at full volume. |
| `AmbientReverb` | | applies to Sounds, not AudioPlayers |
| `PlayLocalSound(sound)` | | Plays a copy only for this client, whatever its parent. Keeps Volume, TimePosition and PlaybackSpeed, but not Looped. Fine for UI. |
| `CharacterSoundsUseNewApi`, `AcousticSimulationEnabled` | | the new-API switches (§7) |

## 6. Playing on the client: latency and preloading

- **Preload.** `ContentProvider:PreloadAsync({instances}, callback)` yields until the assets of those Instances load. Preload only what's needed early [V].
  - The deprecated `Preload` page notes that a sound "doesn't play for the first time" until it has loaded [V].
  - Community report: `PreloadAsync` on a Sound can return Failure until loading has started (`Play()`/`Stop()` once, or wait on `Loaded`) [V2].
  - **Rule (rec):** create the pooled Sounds in `Init` with their `SoundId` set, call `PreloadAsync` on them, log any non-Success status, and check `IsLoaded` before the first match.
- **Latency.**
  - Community reports of `Sound:Play()` delay: about 0.1 s, or 2–8 frames in **Studio**, while phones were "instant" and the live game was mostly fine. Cloning and destroying a Sound per play made it worse [V2, no staff answer].
  - **Rules (rec):**
    - Play pooled originals, never Clone+Destroy per hit (ContactFeedback already pools 6 voices).
    - Measure `Play()`-to-audible in a **live** server with the planned `LatencyProbe` (GAMEFEEL_RESPONSIVENESS.md) before tuning offsets.
    - Never use MP3 for one-shots (encoder delay, see loudness_and_format.md).
- **Sync budget.** Audio more than 45 ms ahead of, or 125 ms behind, the picture is detectable (ITU-R BT.1359, via the repo research) [V2]. Aim for ≤ 1 frame on contact sounds.
  - The asset adds its own lead silence, so check_sfx caps it at 5 ms.
  - For a whoosh, sync the **peak**: start it `peak_offset` seconds before the moment. sound_spec.py prints `PeakOffset`.

## 7. The Audio API (AudioPlayer, AudioEmitter, AudioListener, Wire, effects)

- The objects:
  - **AudioPlayer** plays an asset.
  - **AudioEmitter** is a 3D speaker at its parent's position (Attachment, Camera or PVInstance).
  - **AudioListener** is a microphone.
  - **AudioDeviceOutput** goes to the player's speakers.
  - **Wire** connects `SourceInstance` → `TargetInstance`.
  - Chains: 2D is `AudioPlayer → Wire → AudioDeviceOutput`. 3D is `AudioPlayer → Wire → AudioEmitter`, then `AudioListener → Wire → AudioDeviceOutput`. Effects: AudioEqualizer, AudioCompressor, AudioReverb, AudioFilter, and others [V objects page].
- AudioPlayer [V class page]:
  - `Volume` 0–10, `PlaybackSpeed` 0–20, `Looping`, `PlaybackRegion`, `AutoLoad` (else it loads on the first Play), and `IsReady` ("loaded, buffered, and ready to play").
  - `Play(atTime)` / `Stop(atTime)` schedule against `GetMixerTime()`, "for sample-accurate, framerate-independent timing".
  - Assets may be unloaded "under extreme memory pressure".
  - It has one playhead, so overlapping hits still need a pool (inferred from the docs).
- AudioEmitter `SetDistanceAttenuation({[studs]=gain})`:
  - Up to 400 points, linearly interpolated; an empty curve gives inverse-square.
  - `DistanceAttenuationMode` presets use `DistanceAttenuationBounds`, default [4, 10000].
  - `SetAngleAttenuation` gives directional sound.
  - `AudioInteractionGroup` must match the listener's [V class page].
- Status:
  - The API left Studio beta on Sep 10 2024 [V].
  - The docs now call Sound and SoundGroup "discouraged in favor of" audio objects [V].
  - AudioPlayer output was doubled (Sep 29 2025; no opt-out after Oct 29 2025) for parity with Sound, so the **same Volume number should sound about equally loud** on both [V PSA].
  - Acoustic simulation (occlusion, diffraction, reverb; `SoundService.AcousticSimulationEnabled`) reached full release per the DevForum title. The thread was unreachable (maintenance), so details are UNVERIFIED.
- **Recommendation for Project NET (rec, Architect's call):**
  - Keep the legacy `Sound` pool for T-189: it works, it's pooled and tested, and ducking exists through `CompressorSoundEffect`.
  - Put all playback behind one module (the `sound_spec.py --helper` template), so moving to AudioPlayer/AudioEmitter later touches one file.
  - Consider migrating when we want sample-accurate `Play(atTime)` sync, a custom distance curve, directional emitters or acoustic simulation.
  - Don't mix the two systems for the same sound.

## 8. Spatial audio

- Positional sounds should be **mono** (rec). Engines either spatialise a stereo file as two separate point sources (Unreal: "each left and right channel is treated as a mono source" [V]) or behave in undocumented ways. How Roblox handles a stereo `Sound` on an Attachment is UNVERIFIED.
  - Stereo is fine for non-positional beds and UI.
- The listener is the camera (§5). With our third-person camera, pan and attenuation follow the camera, not the head.
- **Per-viewer mix (repo research §3):**
  - The hitter's own sub-thump is non-positional.
  - The opponent hears the incoming spike crack +2 dB (the threat mix).
  - Spectators get crowd +3 dB.
- Occlusion (the net is see-through) isn't needed.

## 9. Project NET today and the wiring rules

What's in the code now [code, read Dec 9 2026; the Dec 5 version of this list is out of date]:
- `src/client/Controllers/SfxPlayer.luau` (T-189 part C) is the one playback module:
  - SoundGroups **Effects / Crowd / UI** under SoundService; a pool of `Config.Audio.Pool` (3) Sounds per uploaded take;
  - a random take, never the same twice in a row (`SfxMath.pick`); positional banks on pooled Attachments, the rest 2D;
  - **scripted ducking**: `SfxPlayer:Duck` lowers the Crowd group's volume by `Config.Audio.Duck` (−5 dB, hold 0.15 s,
    release 0.08 s) under a heavy spike or a stuff block. It is not a `CompressorSoundEffect` side-chain (§4 is the alternative);
  - the crowd bed is one looped Sound whose gain follows the rally intensity (T-199).
- `Config.Audio.Banks` has 20 banks (ReceiveSoft/Firm/Hard, Dig, Set, SpikeLight/Heavy/Sub/Sweetener, BlockTouch/Stuff,
  NetRattle, ServeFloat, Bounce, CrowdRoar/Bed/Swell/Ohh, TapePing, LetCord). **Every id is `""`**: a bank with no id plays
  nothing, and the contact's main layer falls back to the built-in thump.
- `src/client/Controllers/ContactFeedback.luau` still plays that built-in sample (`rbxasset://sounds/action_jump_land.mp3`)
  as the fallback, with `TimePosition = 0` then `:Play()`.
- `Config.Feedback.Kinds` holds Receive, Set, Spike, Feint, Block, Dive **and `Serve`** (0.7 / 1.06, T-187): the serve is no longer silent.
- Settings (defaults and ranges in `Config`, read through `ClientSettings`): **split sliders** `EffectsVolume`, `CrowdVolume`, `UIVolume`, plus the master `SoundVolume`.
- Not in the code yet: a `PreRoll` field or a wind-up scheduler (§1 delivery), and any uploaded asset id.

Rules:
- **Numbers live in `Config.luau` only** (CLAUDE.md). `sound_spec.py` prints Config entries with `-- T-xxx` comments in the repo style. Empty `""` ids mean "not uploaded yet" and stay silent.
- Client-only and cosmetic, with no new remotes. Every trigger comes from `BallTrajectory` (repo research §5).
- Your own touch plays at prediction; the server echo is deduped (exists).
- New banks go into `Config.Audio.Banks` and play through `SfxPlayer`; don't add a second playback path.
- After any upload, run `roblox_delivery.py live` and paste its SUMMARY line into the STATUS report.
- Upload through T-178 (Studio MCP, `docs\art` only, per HUMAN.md) or Creator Hub. The human publishes; agents never publish the game.

## 10. Sources

- Audio assets: https://create.roblox.com/docs/audio/assets
- Open Cloud assets usage: https://create.roblox.com/docs/cloud/guides/usage-assets
- Asset privacy: https://create.roblox.com/docs/projects/assets/privacy
- 2022 audio privacy change: https://devforum.roblox.com/t/action-needed-upcoming-changes-to-asset-privacy-for-audio/1701697
- Public sound effects (May 2024): https://devforum.roblox.com/t/public-sound-effects-upload-are-now-available-for-creators/2980704
- Sound: https://create.roblox.com/docs/reference/engine/classes/Sound
- RollOffMode: https://create.roblox.com/docs/reference/engine/enums/RollOffMode
- Sound groups: https://create.roblox.com/docs/sound/groups
- CompressorSoundEffect: https://create.roblox.com/docs/reference/engine/classes/CompressorSoundEffect
- EqualizerSoundEffect: https://create.roblox.com/docs/reference/engine/classes/EqualizerSoundEffect
- PitchShiftSoundEffect: https://create.roblox.com/docs/reference/engine/classes/PitchShiftSoundEffect
- SoundService: https://create.roblox.com/docs/reference/engine/classes/SoundService
- ContentProvider: https://create.roblox.com/docs/reference/engine/classes/ContentProvider
- PreloadAsync Failure on Sounds [V2]: https://devforum.roblox.com/t/why-does-contentproviderpreloadasync-return-failure-on-sounds/4075555
- Play latency [V2]: https://devforum.roblox.com/t/sound-has-a-latency-when-played/4223378 and https://devforum.roblox.com/t/playing-a-sound-by-any-means-and-playonremove-have-a-01-second-delay/2961664
- Audio objects: https://create.roblox.com/docs/audio/objects
- AudioPlayer: https://create.roblox.com/docs/reference/engine/classes/AudioPlayer
- AudioEmitter: https://create.roblox.com/docs/reference/engine/classes/AudioEmitter
- Audio API exits beta: https://devforum.roblox.com/t/roblox-audio-api-exits-beta-enhanced-sound-controls-now-available/3153454
- AudioPlayer volume PSA: https://devforum.roblox.com/t/psa-internal-playback-volume-for-audioplayers-will-soon-double/3907391
- Acoustic simulation (title only; unreachable): https://devforum.roblox.com/t/full-release-acoustic-simulation-emit-audio-with-presence/4307121
- Unreal spatialisation (stereo as two sources): https://dev.epicgames.com/documentation/en-us/unreal-engine/spatialization-overview-in-unreal-engine
- In the repo: `docs/research/library/GAMEFEEL_CAMERA_AUDIO_HAPTICS.md`, `GAMEFEEL_RESPONSIVENESS.md`
