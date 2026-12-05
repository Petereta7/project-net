# Sources (read Dec 5 2026 unless noted)

## Roblox, official (create.roblox.com, source at github.com/Roblox/creator-docs)
- ParticleEmitter class: https://create.roblox.com/docs/reference/engine/classes/ParticleEmitter
- Particle emitters guide (Rate 400 / 100 mobile, fill-rate, overdraw, flipbooks, low-memory): https://create.roblox.com/docs/effects/particle-emitters
- ParticleFlipbookLayout / ParticleFlipbookMode / ParticleFlipbookTextureCompatible (1024×1024 requirement):
  https://create.roblox.com/docs/reference/engine/enums/ParticleFlipbookLayout ,
  https://create.roblox.com/docs/reference/engine/enums/ParticleFlipbookMode ,
  https://create.roblox.com/docs/reference/engine/enums/ParticleFlipbookTextureCompatible
- ParticleOrientation, TextureMode, HighlightDepthMode, ResamplerMode enums (same reference tree)
- Beam: https://create.roblox.com/docs/reference/engine/classes/Beam and https://create.roblox.com/docs/effects/beams
- Trail: https://create.roblox.com/docs/reference/engine/classes/Trail and https://create.roblox.com/docs/effects/trails
- Highlight (255 limit, ~1 ms first-highlight GPU on mobile, rebuild on add/remove): https://create.roblox.com/docs/effects/highlighting ,
  https://create.roblox.com/docs/reference/engine/classes/Highlight
- ImageLabel (ImageRectOffset/Size, ScaleType note on black transparent pixels): https://create.roblox.com/docs/reference/engine/classes/ImageLabel
- Open Cloud assets guide (formats, 20 MB, < 8000×8000, Image vs Decal ids): https://create.roblox.com/docs/cloud/guides/usage-assets
- Importer (image formats): https://create.roblox.com/docs/studio/importer
- Performance, improve (draw calls, particle property changes, overdraw, texture memory 4×, transcoding, sprite sheets): https://create.roblox.com/docs/performance-optimization/improve
- Performance, design (avoid partial transparency, beams keep segments at all quality levels): https://create.roblox.com/docs/performance-optimization/design
- Roblox's sample flipbook `8x8-Explosion.png` (creator-docs assets/lighting-and-effects/particle-emitter): we measured
  it as row-major, 128 px cells, padding 4–53 px, black RGB under alpha 0.

## Roblox DevForum (community unless marked staff)
- Particle flipbooks beta announcement (staff, Mar 18 2022): https://devforum.roblox.com/t/animated-particles-with-the-particle-flipbooks-beta/1718023
- Max image resolution 1024 (community): https://devforum.roblox.com/t/why-is-the-max-image-resolution-1024x1024/1679078
- Transparent pixels turned black on upload (2019 report, re-reported 2023/2024): https://devforum.roblox.com/t/uploading-a-decal-converts-the-color-of-all-transparent-pixels-to-black/348995
- Black fringing on rescaled images; staff reply Dec 12 2023 ("Color Bleeding tools", "exploring Pre-multiplied Alpha Textures"): https://devforum.roblox.com/t/black-fringing-artifacts-around-rescaled-images-with-transparent-backgrounds/2723676
- Alpha Bleeder (2024): https://devforum.roblox.com/t/alpha-bleeder-discord-bot-fix-your-images-for-free/2798249 ;
  Automated PixelFix (Aug 2026): https://devforum.roblox.com/t/automated-pixelfix-for-ui-run-and-forget/4812286
- Graphics level scaling of particles (conflicting claims about Emit): https://devforum.roblox.com/t/allow-us-to-disable-vfx-scaling-with-graphics-level/2301568 ,
  https://devforum.roblox.com/t/how-to-optimize-vfx-and-retain-quality-at-low-graphics/2804870

## Accessibility
- Xbox Accessibility Guideline 118, photosensitivity: https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/118
- WCAG 2.2 Understanding 2.3.1, three flashes or below threshold: https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html
- WCAG 2.2 Understanding 1.4.11, non-text contrast 3:1: https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html

## Effects art
- League of Legends VFX style guide (via VFX Apprentice): https://www.vfxapprentice.com/blog/10-league-of-legends-vfx-design-tips ;
  original PDF: https://nexus.leagueoflegends.com/wp-content/uploads/2017/10/VFX_Styleguide_final_public_hidpjqwx7lqyx0pjj3ss.pdf
- Riot, Clarity in League: https://www.leagueoflegends.com/en-us/news/dev/clarity-in-league/
- The repo's art sources (smears, slashes, alpha erosion, comic-book VFX, Kenney particle sprites): listed in
  Project NET `docs/research/library/VFX_ART.md` § Sources.

## Project NET (repo)
- `docs/research/library/VFX_ART.md`: flipbook specs, smear principles, PIL recipes, per-effect sheets.
- `docs/research/library/GAMEFEEL_IMPACT_VFX.md`: tiers, rules R1–R9, mobile budget, build list.
- `docs/research/library/MOTION_STAGING_CAMERA.md`: camera (FOV 70, f = 771 px at 1080p), px-per-stud table.
- `docs/art/vfx/`: `run_smear_2x2.png` (draft 2), `test_frame_order_2x2.png`, generator `src/run_smear.py`.
