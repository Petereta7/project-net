# G: camera, screen, audio and haptics feel (research, Dec 5 2026)

Legend:
- **[V]** = verified in the source this session.
- **[V2]** = verified through a secondary source that cites it.
- **[code]** = read in the repo at b11817d.
- **UNVERIFIED** = not yet measured in Studio.
- **HUMAN** = needs the human's eye, ear or hand.

## 1. Principles

1. **Polish never touches the simulation.** Swink defines polish as "any effect that artificially enhances interaction without changing the underlying simulation". Sound and effects must agree with the motion, or the sense of physicality breaks [V]. So everything here is client render only.
2. **Juice carries information.** Medium juice beats none and extreme (Kao). Hit-stop, audio-visual sync and camera control separate the best impact feel; shake and slow motion were not decisive (Lin et al.; both [V2], `ANIMATION_AND_FEEL.md` §4). Scale every channel by power and quality.
3. **Trauma-based shake** (Eiserloh, GDC 2016 [V abstract]; mechanics [V2] via Bevy and a Unity port citing the talk):
   - Events add **trauma** in 0..1, which decays linearly. Shake = trauma² (linear "doesn't feel punchy").
   - Sample smooth **Perlin noise**, not per-frame random values, which jitter and depend on the frame rate.
   - In 3D prefer **rotation**: translation moves the eye and can clip into walls. Bevy's 10° and 0.5/s are 2D values, far too big for us.
4. **A kick is not a shake.** Vlambeer separates camera lerp, screenshake, knockback, hit pause and recoil [V2]. The T-162 kick is a one-way push: it reads direction, the shake reads force.
5. **Impact audio is layered and tiered.**
   - Mortal Kombat 1: "the size and shape of the impacts correspond … to the amount of damage". Ducking makes "each hit punches through the mix" [V].
   - Killer Instinct sorted 1,700 takes into "low, medium or heavy" [V].
   - Practitioner layering [V]: a **transient** ("click/crack"), a **body** ("the weight"), a **sub** (30–60 Hz "punch") and a reverb **tail** on the body. Rough lengths *(rec)*: 0–10 / 10–80 / 80–400 ms.
   - Repetitive sounds distract (Swink, via [Wikipedia](https://en.wikipedia.org/wiki/Game_feel)), so vary the pitch on every play.
6. **Mix for the listener.** Overwatch's "Play by Sound" mix boosts the threats aimed *at you* and dims the rest. Friend and foe sounds are distinguishable [V2].
7. **Sync.** ITU-R BT.1359 puts detectability at about **45 ms of audio lead** and **125 ms of lag** [V2]. Games should land on the same frame as the visual contact.
8. **Comfort is a setting.**
   - XAG 117: avoid shake, bob and motion blur or let players turn them off; adjustable FOV. Halo Infinite scales shake 0–100 % [V].
   - XAG 118: flashing fails above ~3/s over ~20 % of the screen. Cut contrast, size or rate rather than warn [V].
   - Celeste and Hades: shake can be disabled, vibration is optional [V].
   - Roblox exposes `GuiService.ReducedMotionEnabled` and `PreferredTransparency`, and asks for separate volume sliders and a visual twin for every sound cue [V].

## 2. Our build, measured [code]

| Channel | Today |
|---|---|
| Camera kick | `CameraMath.kick`: rotation only, pitch −1.2° and roll 0.5° × the spike charge, (1 − age/0.12)². One push, no oscillation. Only on **your own spike** (`ActionController.fireSpike`). The `CameraKick` toggle defaults to on. |
| Shake, FOV punch, slow motion | None. FOV is the player's setting (70; range 50–110). The camera is rigid on the root, with no lag. |
| Hit-stop | Body only: 3 frames on Spike and BlockPress, on every client. |
| Screen | Static Bloom 0.35 plus ColorCorrection (the PostEffects toggle) and the T-068 map grey. No vignette, flash or UI punch. The T-165 grade reaches the toucher, but **no client code reads it** (part 2 isn't built). |
| Sound | **One built-in sample** (`action_jump_land.mp3`) for every touch, with a fixed Volume/Pitch per kind: Receive 0.6/1.0, Set 0.5/1.15, Spike 0.9/0.85, Feint 0.4/1.2, Block 0.8/0.9, Dive 0.6/1.0. No power, grade or random variation. Six pooled positional voices, InverseTapered 10–150 studs. Floor bounces scale with speed; a net thump. No SoundGroup, ducking, ambience, crowd, whistle or whoosh. One `SoundVolume` slider. |
| **Serve contact is silent** | `Feedback.Kinds` has no `Serve` entry, so `touchSound` returns volume 0. The puff still plays. UNVERIFIED in Studio. |
| Haptics | None: no `HapticService` or `HapticEffect` anywhere. |
| Sync | On an immediate own spike, thump, puff, kick and ball fire **at the release**; the drawn hand reaches contact **~0.081 s later** (`HitStop.contactAt`): audio leads by ~5 frames, over the 45 ms threshold. UNVERIFIED. |
| Aim risk | Shift lock **off**: `GetAim` casts the cursor ray through the camera *after* the kick, so shake or FOV punch bends the aim. Harmless at 0.12 s; not with a 0.35 s shake. |

## 3. Per-action recipes

**Inputs, all from the `BallTrajectory` payload on every client:**
- the kind;
- the outgoing power p = |v0| ÷ the kind's maximum (Spike 60–140, Set 33–64 studs/s);
- the incoming ball speed, for receive, dig and block;
- the toucher's team;
- the grade (toucher only).

**Rules:**
- Trauma T adds up to a cap of 1. Shake = T² × the §4 caps.
- "Kick" is the T-162-style directional push.
- Pitch is in semitones (st). Every layer gets ±0.5 st of random variation on every play.
- Haptics are `HapticEffect` Custom waveforms: ms / 0..1. Keep every key at **≥ 0.1**, because lower values may not fire [V].
- Every number in the table is a starting proposal *(rec)*, for the HUMAN to tune.

| Action, tier | Camera (you) | Sound layers | Haptic (you) | UI (you) |
|---|---|---|---|---|
| **Receive**, soft (incoming < 50) | T 0.1; kick 0.3° back along the incoming ball | transient forearm slap + body leather pop; no tail | 40 ms @ 0.3 | grade word |
| **Dig**, hard (≥ 90, a spike) | T 0.3; kick 0.6° | + low thud (−3 st, +3 dB); a short room tail | 40 ms @ 0.8 → 0 over 60 ms | grade; "DIG" pop on perfect |
| **Set** | none | quiet fingertip pat + a high tick; tap set +1 st, perfect +2 st and cleaner | 20 ms @ 0.2 | grade |
| **Spike**, charging | none | wind-up whoosh, playback 0.9 → 1.2 and volume 0.1 → 0.35 with charge; a "ready" tick at full | optional 0.1 hum, off by default | none (the charge HUD is unchanged) |
| **Spike**, contact p < 0.7 | kick × p; T 0.15 | crack + pop; volume 0.6 | 30 ms @ 0.5 | grade |
| **Spike**, contact p ≥ 0.7 | kick 1.2° × p; T 0.2 + 0.25p; FOV +2°·p (40 ms out, 180 ms back) | crack + pop + **sub-thump (yours only)** + air-whoosh tail; −2 st at p = 1; volume to 1.0 | 30 ms @ 0.5 + 0.5p, then a 60 ms decay | grade; perfect + p > 0.9 → edge vignette pulse 0.15 s at α 0.25 |
| **Feint** | none | soft tap | 15 ms @ 0.15 | grade |
| **Block**, touch (soft) | T 0.15; kick 0.5° up | muffled double slap | 30 ms @ 0.4 | none |
| **Block**, stuff (ball back down) | T 0.35; kick 0.8° up (the ball comes at you) | double hand slap ("thup-thup", below the spike) + net rattle + crowd "oh" | 2 × 30 ms @ 0.8, 30 ms gap | "BLOCK" pop |
| **Dive** | T 0.15 on the floor hit; 0.5° pitch dip | forearm pop at contact (pancake: flat slap) + cloth scuff + body thud on landing | 80 ms ramp 0.5 → 0 | grade (if pressed) |
| **Serve**, float | none | toss whoosh; a clean flat pop at +1 st | 25 ms @ 0.35 | none |
| **Serve**, jump | the spike row × 0.8 | the spike layers × 0.8 | the spike row × 0.8 | none |
| **Kill lands** ≤ 8 studs from you | T 0.2 (either team) | floor boom by speed (exists) + crowd swell | none | point text |

**By viewer:**

| Viewer | Camera | Sound | Haptic | UI |
|---|---|---|---|---|
| Hitter | everything above | every layer; the sub-thump is non-positional, the rest positional | yes | grade and power |
| Teammate | none, except a kill landing ≤ 8 studs | positional; no sub-thump | none | none |
| Opponent | none; your dig is your own touch. An incoming spike passing ≤ 6 studs: pass-by whoosh + T 0.1 | positional, with the incoming spike's crack +2 dB (threat mix) | none | none |
| Spectator | none (free camera) | positional at the camera; crowd +3 dB | none | point text only |

Camera lag or lead: **none** on the aim camera. Smoothing the rotation adds input lag. A vertical focus spring for jump landings (half-life about 0.05 s) is optional (HUMAN).

## 4. Comfort rules and the settings design

**Hard caps** (in Config; no slider exceeds them):
- Shake is rotation only: ≤ 1.5° pitch and yaw and ≤ 0.8° roll at T = 1.
- Noise at 15–20 Hz; decay ≥ 3/s, so a full shake is gone in ≤ 0.35 s.
- FOV change ≤ 3° and ≤ 0.25 s.
- None of: camera translation, bob, motion blur, chromatic aberration or full-screen white flashes.
- Pulses cover ≤ 20 % of the screen (the edges only), at α ≤ 0.25, with no saturated red.

**Settings:**
- **Screen shake**: a slider from 0 to 100 % in steps of 5, on the Camera tab. It scales the kick, the shake and the FOV punch, and replaces `CameraKick` (true → 100, false → 0).
  - Default 100.
  - If `GuiService.ReducedMotionEnabled` is on and the player never touched the slider, the default is 0.
- **Flash effects**: a toggle covering the vignette and colour pulses. Default on; off under ReducedMotion.
- **Haptics**: on/off plus 0–100 % strength; hidden when no input reports `IsVibrationSupported`. Roblox's own player setting scales HapticService motors; for `HapticEffect`, UNVERIFIED.
- **Audio tab**: split `SoundVolume` into Effects, Crowd & ambience, and UI & grade. Every cue keeps its visual twin (the puff, the grade text).
- The grade text backplate × `PreferredTransparency`. Under ReducedMotion the UI pops become fades.

## 5. What's multiplayer-safe

- **Safe** (per client, render only): kick, shake, FOV, post effects, UI, audio, haptics, the body hit-stop (shipped). Every trigger comes from `BallTrajectory`: no new remotes.
- **Not safe:** slowing the workspace, physics or the **drawn ball** in a live rally. The ball is server-authoritative with prediction; a slowed ball is drawn where the server and others don't have it, and presses mistime. No "sticking" the drawn ball on the hand either.
- **Slow motion only in the replay** (`ReplayClock` owns time): a 0.5× kill-cam is safe.
- **Shake never moves the aim** (build item 1).
- Your own feedback plays from the prediction; others' on the echo, a latency late (unavoidable; dedupe exists).

## 6. Build list

Tags: **[V]** visual, **[A]** audio, **[H]** haptic, **[S]** settings, **[G]** gameplay-adjacent (touches aim or input).

1. **[G]** `GetAim` casts the cursor ray from the *unshaken* camera CFrame and the base FOV. This must land before 4–6. Rows: the aim is identical with shake on and off.
2. **[A]** Add `Serve` to `Feedback.Kinds`: one Config line, fixes a silent serve.
3. **[A]** `FeedbackMath.touchSound(kind, power, incoming, grade)` returns volume and pitch tiers plus the random ±0.5 st. Rows: monotone in power; the spread is bounded.
4. **[V]** `CameraMath.shake(trauma, t)`: 3-axis Perlin rotation with trauma². Pure, with rows at 30 / 60 / 144 fps.
5. **[V]** A `CameraFeel` table in Config holding the §3 trauma and kick sources (receive, block, dive, serve, kill nearby).
6. **[V]** FOV punch, additive on the setting's FOV and capped.
7. **[S]** The Screen shake slider (migrating `CameraKick`), Flash effects, Haptics, the Audio tab and the ReducedMotion defaults.
8. **[H]** `HapticController`: Custom `HapticEffect` waveforms per §3, a support gate, and nothing when the setting is off.
9. **[V]** T-165 part 2 grade text: a scale pop from 1.25 to 1 over 0.12 s, with a colour and a symbol per grade (not colour alone).
10. **[V]** Vignette and colour pulse on a perfect power spike and on a stuff block (behind Flash effects).
11. **[A]** Layered sounds per kind, the wind-up and pass-by whooshes, whistle, ambience, crowd by rally length; SoundGroups Effects / Crowd / UI; a sidechain `CompressorSoundEffect` ducks the crowd under hits [V]. **Own or licensed assets only; HUMAN picks; upload via T-178.**
12. **[V/A]** Sync: put the spike hand's contact key on the ball's departure (T-184/185), then measure the offset in Studio (≤ 1 frame).
13. **[V]** Optional: a slow-motion kill-cam in the between-points replay.

## 7. Unverified, and what the human must tune

- **Ear:** every asset, the pitch and volume ladders, and the ducking depth.
- **Eye:** the shake caps; the FOV punch sign (out, as proposed, versus in, as an A/B test); the vignette alpha.
- **Hand:** haptic strengths on a phone and on a gamepad.

UNVERIFIED: `HapticEffect` Position/Radius meaning and preset scaling; mobile haptic latency; the iPhone voice-chat haptic bug and unsupported gamepads-on-mobile (DevForum, Sep 2025); the silent serve and the 81 ms lead in Studio; no native motion blur or chromatic aberration in Roblox (believed true).

## Sources

- Swink, *Game Feel*, ch. 1: [PDF](https://puccjogos.github.io/balanceamento-2017-1s/materiais/GameFeel_Chap1.pdf)
- Eiserloh, GDC 2016: [GDC Vault](https://gdcvault.com/play/1023146/Math-for-Game-Programmers-Juicing), [Bevy example](https://bevy.org/examples/camera/2d-screen-shake/), [Unity Perlin shake](https://github.com/baratgabor/Unity3D-PerlinCameraShake)
- Vlambeer, *The Art of Screenshake*: [recreation breakdown](https://dkliao.itch.io/the-art-of-screenshake-recreation/devlog/451576/quick-breakdown-of-all-the-effects)
- Overwatch, "Play by Sound" (GDC 2016): [GDC Vault](https://gdcvault.com/play/1023010/Overwatch-The-Elusive-Goal-Play), [PC Gamer](https://pcgamer.com/how-overwatch-uses-sound-to-pinpoint-threats-you-cant-see)
- Fighting-game audio: [Mortal Kombat 1](https://www.asoundeffect.com/mortal-kombat-1-game-audio/), [Killer Instinct](https://attackofthefanboy.com/news/killer-instincts-killer-audio/), [impact layering](https://violetrecording.com/how-to-make-impact-sounds/)
- Sync: [Audio-to-video synchronization (ITU-R BT.1359)](https://en.wikipedia.org/wiki/Audio-to-video_synchronization)
- Accessibility: [XAG 117](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/117), [XAG 118](https://learn.microsoft.com/en-ie/gaming/accessibility/xbox-accessibility-guidelines/118), [Celeste](https://www.familygamingdatabase.com/accessibility/Celeste), [Hades](https://www.familygamingdatabase.com/accessibility/Hades)
- Roblox:
  - [HapticService](https://create.roblox.com/docs/reference/engine/classes/HapticService.md), [HapticEffect](https://create.roblox.com/docs/reference/engine/classes/HapticEffect.md), [HapticEffectType](https://create.roblox.com/docs/reference/engine/enums/HapticEffectType.md), [haptics full release](https://devforum.roblox.com/t/full-release-you-can-now-publish-haptic-effects-in-your-experience/3660577)
  - [Sound](https://create.roblox.com/docs/reference/engine/classes/Sound.md), [Sound groups and ducking](https://create.roblox.com/docs/en-us/sound/groups.md), [Camera](https://create.roblox.com/docs/reference/engine/classes/Camera.md)
  - [Accessibility](https://create.roblox.com/docs/production/publishing/accessibility.md), [Accessibility settings](https://devforum.roblox.com/t/introducing-accessibility-settings/2723187)
- In the repo: `docs/research/library/ANIMATION_AND_FEEL.md` §4, `MOTION_STAGING_CAMERA.md`, `VFX_ART.md`
