# Sourcing and licensing

Tags: [V] read in the source this session; [V2] a third-party summary or mirror; UNVERIFIED; **(rec)**.
This is not legal advice: when a licence is unclear, ask the human and don't use the sound.

## 1. Hard rules

1. **No ripped audio, ever.** Nothing recorded, extracted or downloaded from another game (SPIKED included), a stream, YouTube, a film or another Roblox experience. Project NET copies SPIKED's *mechanics* only, never its assets, names, UI or sounds (CLAUDE.md). "Sounds like SPIKED" is never a spec; describe the physical event instead ("a sharp leather crack").
2. **Every file has a provenance row before it is uploaded:**
   - `file`, `source` (URL or `synth_sfx.py <args>`), `author`, `licence` (exact name and version), `date`, `edits`;
   - `process_sfx.py --licence --origin --author` writes these into `manifest.json`;
   - CC-BY sounds also go into a credits list.
3. **Allowed licences (rec):** our own synthesis or recordings; CC0; Sonniss GDC bundles; Kenney (CC0); Splice (subscriber, in-game use only); Roblox Creator Store audio (inside Roblox).
   - CC-BY only with a credit line, after the human agrees.
   - **Never** CC-BY-NC or Sampling+ (non-commercial, and the game may earn Robux), "free for personal use", or unknown licences.
4. **Never put a third-party-derived sound on the Creator Store** (public distribution). Sonniss and Splice forbid passing their sounds on as standalone SFX; only our own synthesis may ever be distributed, and only if the human asks.
5. Upload and publishing are the human's call (T-178 uploads from `docs\art` only). Agents don't publish the game.

## 2. Licence facts

| Source | Terms | Tag |
|---|---|---|
| **CC0 1.0** (Freesound "Creative Commons 0", Kenney) | You "can copy, modify, distribute and perform the work, even for commercial purposes, all without asking permission". Patent, trademark, publicity and privacy rights of others are unaffected; no warranties. | [V] CC deed |
| **Freesound** licences | CC0 ("you can do pretty much what you want"); CC BY 4.0 (credit the creators; commercial use OK); CC BY-NC 4.0 ("you can't earn any money"); Sampling+ (retired; NC-like) | [V] Freesound FAQ |
| **Kenney** (Interface Sounds, UI Audio, and other packs) | "Creative Commons CC0" on the Interface Sounds page (100 files). Check that each other pack's page says CC0 too. | [V] kenney.nl (Interface Sounds only) |
| **Sonniss #GameAudioGDC bundles** | Use "for personal and commercial projects without attribution", on "an unlimited number of projects for the entirety of their life time", in games. Individual sounds can't be resold or redistributed as standalone SFX or in competing libraries; they may only travel embedded in a project such as a game. | [V2] the licence text read from an unofficial mirror (2023 bundle) plus LicenseOrg's summary. **Read the License.pdf inside the bundle you download.** AI-training terms aren't covered. |
| **Splice Sounds** | Royalty-free, commercial and non-commercial. Allowed "in ... video games", including "in isolation as sound effects" inside a Creative Work. Forbidden: distributing sounds "as royalty-free samples or loops", sublicensing them "in isolation as sound effects ... (even if you modify the original sample)", competitive use, and AI training. The licence to downloads is perpetual after you cancel. Disclosure may be required; Content ID flags aren't guaranteed against. | [V] Splice licensing FAQ |
| **Roblox Creator Store audio** | "Creator Store audio is free to use". Roblox's licensed catalogue (APM, Pro Sound Effects, ...) stayed public after the 2022 privacy change. Use inside Roblox experiences only (rec: don't export it). | [V] audio assets page; 2022 DevForum post |

**The Roblox upload wrinkle (rec).** Uploading a Splice or Sonniss sound to Roblox puts the file on Roblox's servers as an asset. Keep such assets **private** (the default), grant only our experience, and never distribute them. This keeps them "embedded in a project" rather than "distributed in isolation".
- Prefer layering or processing third-party sounds into our own composite. That is better sound design as well (impact layering).
- Whether a private Roblox asset counts as redistribution isn't settled by either licence: UNVERIFIED; ask the human if in doubt.

## 3. Synthesise or record?

| Category | Synth credible? | Evidence |
|---|---|---|
| Whooshes, swishes, wind-ups, pass-bys | **Yes** (often ship as-is) | Krotos: synthesised noise and filter sweeps are the standard whoosh source [V]. Moffat, Selfridge & Reiss: a physical swing model was rated "as plausible as real recordings" for a broom handle, bat, golf club and wooden sword. Listeners sometimes rated synthetic *more* realistic than recordings ("hyper-realism"). Only 7 of 94 texture-synthesis papers ran any perceptual test [V]. |
| UI blips, ticks, pops, confirms | **Yes** | synthetic by nature (rec) |
| Simple impacts (ball, hand, floor) | **Placeholder to decent**: tunable, readable tiers | Classical procedural models still "synthesize sounds of lower quality compared to using real samples" (Serrano & Cartwright 2023, citing Farnell and Böttcher) [V]. Layer synth transients or bodies with recorded material for the final. |
| Whistle | **Mostly**: tone, FM warble and breath | a recorded CC0 pea whistle is richer; A/B them |
| Crowd, voices, cheers | **No** (placeholder only) | Babble synthesis reads as a "distant murmur" at best. Speech-like content also triggers Roblox's rules for public SFX ("should not include music or speech") [V]. |
| Cloth, scuffs, body falls | **Partly** | noise bursts work in the mix; recorded Foley is better |

**Recording our own (rec).** A real volleyball and a phone in a quiet room give credible receive, set and block material: forearm, fingertips, two-hand slap, floor bounce. Record at 48 kHz, keep 24-bit masters, then run `process_sfx.py`. This is the cleanest licence of all.

## 4. Where to look (CC0 first)

- **Freesound:** filter the licence to *Creative Commons 0*. Search "volleyball hit", "ball bounce gym", "hand slap", "whistle referee", "crowd murmur gym", "whoosh". Download only what you can name the author and licence of.
- **Kenney:** Interface Sounds (CC0, verified), plus other audio packs (check each page for CC0).
- **Sonniss GDC bundles** (2015–2026, royalty-free; read the bundle licence).
- **Splice:** HUMAN.md suggests connecting Splice for the human's picks; only a subscriber's downloads are licensed.
- **Roblox Creator Store:** in-Roblox use only; check the asset is usable by our experience.

## 5. Sources

- CC0 deed: https://creativecommons.org/publicdomain/zero/1.0/
- Freesound FAQ (licences): https://freesound.org/help/faq
- Kenney Interface Sounds: https://kenney.nl/assets/interface-sounds
- Sonniss licence text (unofficial mirror, 2023 bundle) [V2]: https://scrubby.duckdns.org/Sonniss.com%20-%20GDC%202023%20-%20Game%20Audio%20Bundle/License.pdf; summary [V2]: https://licenseorg.com/guide/music-audio/sonniss; 2026 bundle: https://bedroomproducersblog.com/2026/03/16/sonniss-gdc-2026-bundle/
- Splice licensing FAQ: https://intercom.help/splice-b7a2d5b83f2e/en/articles/8652642-splice-sounds-licensing-faq
- Roblox audio assets: https://create.roblox.com/docs/audio/assets; public SFX rules: https://devforum.roblox.com/t/public-sound-effects-upload-are-now-available-for-creators/2980704
- Krotos whooshes: https://sound.krotosaudio.com/?p=1555
- Moffat, Selfridge & Reiss, *Sound Effect Synthesis* (2018): https://core.ac.uk/download/237088185.pdf
- Serrano & Cartwright (2023): https://arxiv.org/pdf/2303.02396
- Roblox forum on Freesound crediting [V2]: https://devforum.roblox.com/t/can-i-use-freesoundorg-sounds-in-my-game-how-do-i-credit-them/3326853
