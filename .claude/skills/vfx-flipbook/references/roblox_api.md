# Roblox VFX instances: the properties that matter

Tags: **[V]** from the Roblox creator-docs source (github.com/Roblox/creator-docs, read Dec 5 2026), **[F]** DevForum
(community, not staff, unless marked), **[U]** unverified or our recommendation. Links are in `sources.md`.

## Contents
1. ParticleEmitter
2. Flipbook enums
3. Beam
4. Trail
5. Highlight
6. ImageLabel sprite sheets (screen-space effects)
7. What to set for our effects

## 1. ParticleEmitter [V]

| Property | Type | What it does / numbers |
|---|---|---|
| `Texture` / `TextureContent` | ContentId / Content | The image. `rbxassetid://<IMAGE id>`. Tinted by `Color`, faded by `Transparency`. |
| `Color` | ColorSequence | Multiplies the texture over lifetime. **With `LightEmission` > 0, darker colours look more transparent.** Author white/grey art and tint here to reuse one sheet. |
| `Transparency` | NumberSequence | 0 opaque, 1 invisible, over lifetime. |
| `Size` | NumberSequence | World size in studs of the square quad (the whole cell, padding included). |
| `Squash` | NumberSequence | > 0 narrows horizontally and stretches vertically; < 0 the reverse. |
| `Lifetime` | NumberRange | Seconds, min..max per particle. Values above 20 are capped at 20; 0 emits nothing. |
| `Rate` | number | Particles per second while `Enabled`. Max **400/s on desktop, 100/s on mobile** (per emitter). |
| `Emit(n)` | method | Emits n particles now. Default n = 16. Works on a disabled emitter (docs: Clear, then Emit). |
| `Clear()` | method | Removes every live particle. |
| `Enabled` | bool | Stops new spawns; live particles finish. |
| `Speed`, `SpreadAngle`, `EmissionDirection` | | Launch velocity (studs/s), random cone (deg, X/Z), face of the parent part. |
| `Acceleration`, `Drag`, `VelocityInheritance` | | Studs/s²; half-life of speed (s); share of the parent's velocity (0..1). |
| `Rotation`, `RotSpeed` | NumberRange | Start angle (deg, **clockwise positive**) and deg/s. Very high RotSpeed aliases. |
| `Orientation` | enum | `FacingCamera` (default billboard), `FacingCameraWorldUp` (yaw only), `VelocityParallel`, `VelocityPerpendicular`. |
| `LightEmission` | 0..1 | **0 = normal alpha blend, 1 = additive.** Does not light the world. |
| `LightInfluence` | 0..1 | 0 = ignores world light (full brightness), 1 = fully lit (black in darkness). **Default 1 when inserted in Studio, 0 from `Instance.new`.** |
| `Brightness` | number | Scales emitted light; only while `LightInfluence` = 0. |
| `ZOffset` | studs | Moves the render toward (+) or away from (−) the camera **without changing on-screen size**. Fractional allowed. Very negative values can go inside the parent part. |
| `LockedToPart` | bool | Live particles move with the parent (attachment or part). |
| `TimeScale` | 0..1 | Slows (0.5) or freezes (0) this emitter's particles. A cosmetic hit-stop tool. |
| `LocalTransparencyModifier` | 0..1 | Client-only extra transparency; not replicated. |
| `Shape`, `ShapeStyle`, `ShapeInOut`, `ShapePartial` | | Box / Sphere / Cylinder / Disc; volume or surface; in/out; disc inner radius, cone top, hemisphere angle. Sphere and Cylinder misbehave under an Attachment. |
| `WindAffectsDrag` | bool | Follows `Workspace.GlobalWind` when Drag > 0. |

Performance facts [V]:
- Bigger particles cost **fill-rate** (more screen pixels); overlapping transparent particles cost **overdraw**.
- Particles don't batch well and add draw calls; **"property changes to ParticleEmitters can have a dramatic impact on
  performance"**. Build and configure emitters once, then only `:Emit()`.
- Test at the lowest and highest Editor Quality Level.
- Graphics quality lowers `Rate`-driven emission [F, several threads]. Whether `:Emit(n)` is also reduced is
  **disputed** [F: one post says yes, one says no]. One flipbook quad per touch is unlikely to matter. Check in Studio at
  quality 1.

## 2. Flipbook properties and enums [V]

| Item | Fact |
|---|---|
| `FlipbookLayout` | `None`, `Grid2x2` (4 frames), `Grid4x4` (16), `Grid8x8` (64), `Custom` (`FlipbookSizeX` columns × `FlipbookSizeY` rows). |
| Texture size | **Flipbook playback requires a 1024×1024 texture.** `FlipbookIncompatible` / `ParticleFlipbookTextureCompatible.NotCompatible` otherwise: the size must be an exact multiple of the layout. |
| `FlipbookMode` | `Loop`; `OneShot` (once per lifetime; **frame time = Lifetime ÷ frames; `FlipbookFramerate` is ignored**); `PingPong`; `Random` (random order, cross-fades). |
| `FlipbookFramerate` | NumberRange, **max 30 fps**, for Loop / PingPong / Random. |
| `FlipbookStartRandom` | Start each particle on a random frame. With framerate 0 each particle is a random static frame (variety from one sheet). |
| `FlipbookBlendFrames` | Linear cross-fade between frames instead of an instant swap. **Leave it off for the anime look** [U]. |
| Padding | Docs: leave transparent spacing between frames; mip filtering may need more. |
| Memory | Flipbooks cost memory. **Low-memory clients deactivate flipbooks** (older phones). Reuse sheets. |
| Frame order | Not stated in the docs. Roblox's own 8×8 sample (`8x8-Explosion.png`) plays **row-major** (left to right, then top to bottom); we checked the image. Our `test_frame_order_2x2.png` confirms it in Studio. |

## 3. Beam [V]

A textured strip between `Attachment0` and `Attachment1`, bent as a cubic Bézier: P1 = A0 + `CurveSize0` along A0's +X,
P2 = A1 − `CurveSize1` along A1's +X.

| Property | Numbers / notes |
|---|---|
| `Width0`, `Width1` | Studs at each end, linear between them. |
| `Segments` | Default 10. Needs at least n − 1 segments for n Color / Transparency keypoints. **Keeps its count at every quality level** (performance docs). |
| `FaceCamera` | Turn the strip to the camera (a 2D strip is invisible edge-on). |
| `Texture`, `TextureMode`, `TextureLength`, `TextureSpeed` | `Stretch`: the texture repeats `TextureLength` times over the beam. `Wrap`: repeats every `TextureLength` studs. `Static`: not supported for Beams. `TextureSpeed`: cycles per second, A0 → A1 (negative reverses; default 1; 0 = still). `SetTextureOffset(0)` restarts the scroll. |
| `Color`, `Transparency` | Sequences along the length. |
| `LightEmission`, `LightInfluence`, `Brightness` | As for particles. Brightness 0..10000, default 1, used when LightInfluence < 1. |
| `ZOffset` | Studs toward the camera; avoids z-fighting between beams on the same attachments. |

Our run-smear stand-in (`src/client/RunSmearView.luau`) uses white Beams with `LightEmission = 1`, `FaceCamera`,
`Segments = 12`. Additive white disappears on our bright sky and court (`colour_and_readability.md`), so expect that
stand-in to read weakly. Check it in Studio.

## 4. Trail [V]

Records `Attachment0` / `Attachment1` positions every frame and fills the ribbon between successive frames.

| Property | Numbers / notes |
|---|---|
| `Lifetime` | 0.01–20 s, default 2. Color and Transparency sequences run over this lifetime. |
| `WidthScale` | NumberSequence 0..1 × the attachment spacing, over lifetime: taper with 1 → 0. |
| `MinLength` / `MaxLength` | Studs moved before a new segment / longest trail (0 = unlimited). |
| `FaceCamera` | As Beam. |
| `TextureMode` | `Stretch` (stretches over the lifetime, shrinks when still), `Wrap` (tiles every `TextureLength` studs, fixed to the attachments), `Static` ("stamped", stays in place). |
| `Clear()` | Removes all segments. Also set `Enabled = false` to stop new ones. **Call it on every teleport or reset**, or the trail draws a streak across the court. |
| Attachments | Changing an attachment while drawing deletes the drawn segments. |

Texture direction along a Trail (does the texture's left edge sit at the newest end?) is not documented [U]. Upload an
arrow strip once and look.

## 5. Highlight [V]

| Property | Numbers / notes |
|---|---|
| `Adornee` | The model or part to highlight. |
| `FillColor`, `FillTransparency` | Interior overlay; transparency default 0 (opaque). |
| `OutlineColor`, `OutlineTransparency` | Silhouette outline. |
| `DepthMode` | `AlwaysOnTop` (seen through walls) or `Occluded`. |
| `Enabled` | Toggling costs nothing, but a disabled Highlight still takes a slot. |
| Limit | **255 Highlights** shown at once per client; extras are silently ignored. |
| Cost | **The first visible Highlight costs up to ~1 ms of GPU on mobile**; more add little. On mobile the cost grows with screen coverage. Hidden or fully transparent Highlights cost nothing. **Adding or removing one forces a geometry rebuild (spikes, draw calls)**: create one at Init and change properties. Low-end devices draw it more pixelated. |

Use: a 1–2-frame white body flash on your own character (`impact_tiers.md`). Keep one pooled instance.

## 6. ImageLabel sprite sheets [V]

For screen-space effects only (a hit marker, a UI flash):
- `ImageRectOffset` (px from the top-left) and `ImageRectSize` (px) show one cell. Step them from `RenderStepped` or
  `task.wait`. A 0 size shows the whole image. Roblox itself suggests sprite sheets this way to save memory.
- `ImageColor3` tints white art. `ImageTransparency` 0..1. `ResampleMode`: `Default` (bilinear) or `Pixelated`.
- `IsLoaded`: images declined by moderation never load.
- The ScaleType doc says "transparent pixels are set to black when uploading" and recommends alpha bleeding against
  dark outlines. See `texture_pipeline.md` §3.
- UI is not in the 3D scene, so it ignores ZOffset and depth. Use it for your own feedback only; world effects belong on
  particles.

## 7. What to set for our effects (summary)

`FlipbookMode = OneShot`, Lifetime min = max, `Rate = 0` and `:Emit(1)` from code, `LightEmission = 0`,
`LightInfluence = 0`, `Brightness = 1`, `Transparency = 0` (the sheet erodes itself), `FlipbookBlendFrames = false`,
`Speed = 0` unless it drifts, `ZOffset < 0` to sit behind the ball, `LockedToPart = true` for body-attached smears.
Pool everything at Init. `scripts/emitter_spec.py` prints exactly this.
