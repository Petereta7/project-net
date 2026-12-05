# Loudness, levels and file format

Tags: [V] read in a source this session; [M] measured by us with these scripts (Dec 5 2026);
**(rec)** our rule; UNVERIFIED.

## 1. Targets

| What | Target | Why |
|---|---|---|
| **One-shot master** (≤ 3 s) | **−18 LUFS momentary-max ±1 LU**. Below the window is allowed only when peak-limited (TP within 0.5 dB of −2 dBTP) | (rec) One reference level for every asset, so `Config` Volume is the whole mix and swapping an asset doesn't shift the balance. −18 matches PlayStation's mobile/portable programme target [V]; most Roblox play is on phones (UNVERIFIED share). |
| **Bed / loop master** | **−18 LUFS integrated ±1 LU** | the same reference; Config sets the bed lower (Crowd Volume ~0.25) |
| **True peak, lossless master** (WAV/FLAC upload) | **≤ −2 dBTP** | Roblox transcodes uploads [V]. EBU Tech 3344 puts the encoder input at ≤ −2 dBTP because codecs overshoot [V]. We measured up to +0.53 dB of overshoot through Vorbis q6 [M]. |
| **True peak, decoded lossy file** (OGG) | ≤ −1 dBTP | EBU R128 production maximum, −1 dBTP [V] |
| **Whole-game mix** (capture of play) | −18 LUFS-I ±2 on mobile, −24 ±2 on console-like PC (if we ever split) | PlayStation [V, via Audiokinetic 2024]: console −24, mobile −18, max −1 dBTP, LRA ≤ 20, measured over ≥ 30 min of representative play. The 2015 IESD doc: console −24 ±2, mobile −16 ±2, −1 dBTP [V]. Measuring the Roblox mix needs an OS loopback capture: HUMAN, UNVERIFIED. |
| Sample peak | < −0.01 dBFS; never ≥ 3 samples at full scale | no clipping |
| DC | median ≤ 0.002 (−54 dBFS); 20 Hz high-pass | an offset wastes headroom and clicks at start and stop |

**Why momentary-max for one-shots.** BS.1770 integrated loudness gates 400 ms blocks and needs whole blocks [V]: a 150 ms hit has no complete block. R128 meters were built for programmes; short samples need workarounds such as looping or RMS (Steinberg forum [V2]).
- Our rule: the **maximum momentary loudness** (400 ms window, 10 ms hop; a file shorter than 400 ms is zero-padded to one window).
- This is what a meter's "M max" reads when the sound plays once.
- It matches ffmpeg's `ebur128` integrated value on the padded file to ≤ 0.15 LU [M].
- It under-reads very short clicks (energy averaged over 400 ms), which is why short UI ticks land at about −25 LUFS-M while peak-limited at −2 dBTP [M]. That is fine: they are as loud as they can be.

**Category spread is set in Config, not baked in.** An alternative is per-category asset references, as an Audiokinetic case study did: in-game SFX, UI, music and ambience at about −16 dB RMS, peaks below −3 dB, ±3 dB in game [V]. We keep one reference because our Volume numbers already encode the categories (repo T-043).

## 2. Our meter (scripts/sfx_common.py)

- **K-weighting:** a high shelf (1681.97 Hz, +4.0 dB, Q 0.7072) and an RLB high-pass (38.135 Hz, Q 0.5003). Coefficients are computed for any rate; at 48 kHz they equal BS.1770 Tables 1–2 to the 8th decimal [V, M].
- **Gating:** 400 ms blocks with 75 % overlap; absolute gate −70 LUFS, relative gate −10 LU; L = −0.691 + 10·log10(Σ Gᵢ·zᵢ); channel weights L/R/C 1.0, surrounds 1.41 [V BS.1770-5].
- **True peak:** 4× polyphase oversampling (Annex 2) [V].
- **Cross-check [M]:**
  - integrated equals `ffmpeg -af ebur128` to ±0.0–0.16 LU (sub-second files differ in end-block handling);
  - pyloudnorm reads a constant 0.04 LU lower;
  - a 1 kHz sine at −20 dBFS reads −23.00 LUFS, as theory says;
  - true peak equals ffmpeg's to ±0.05 dB.

## 3. Format and channels

| Item | Rule | Why |
|---|---|---|
| Upload master | **WAV 16-bit PCM (or FLAC), 48 kHz, mono** | Roblox accepts ≤ 48 kHz [V] and transcodes [V], so a lossless upload avoids a second generation of lossy coding. Keep 24-bit masters in the source folder if recorded. |
| Preview / lossy | **OGG Vorbis q6** (libvorbis) | gapless; "Vorbis and Speex feature gapless support through the Ogg layer" [V Wikipedia] |
| **Never MP3** | | MP3 "defines no way to record the amount of delay or padding" [V]. LAME delay is 576 samples plus 529 decoder samples, about 25 ms at 44.1 kHz [V compuphase], and frames pad the end. One-shots play late and loops click; the Roblox forum guide says MP3 "add[s] a few milliseconds of silence to the beginning" [V2]. |
| Sample rate | 48 kHz (44.1 accepted) | Roblox maximum 48 kHz [V]. Lower rates dull the transient (WARN). |
| Channels | **mono** for anything positional; stereo only for non-positional beds and UI | stereo on a 3D emitter is two sources or undefined (roblox_audio.md §8) |
| Bit depth | 16-bit with TPDF dither (the scripts) | ample for SFX; the scripts keep exact digital silence silent |

## 4. Editing rules

| Step | Rule | Script default |
|---|---|---|
| Trim head | Start at the first 0.5 ms block above (peak −40 dB). **Lead ≤ 5 ms** for contact sounds, ≤ 20 ms for whooshes. Audio more than 45 ms early or 125 ms late is detectable (ITU-R BT.1359 via the repo) [V2]. Every ms of dead air in the file is lag. | `--head-db -40 --pre-ms 0` |
| Trim tail | Cut at peak −60 dB, then fade. Trailing silence ≤ 150 ms (WARN): dead tail keeps a pooled voice busy. | `--tail-db -60` |
| Fade-in | **1 ms** raised cosine, so the first sample is 0 (no click). Keep it ≤ 2 ms or it softens the transient. | `--fade-in 1` |
| Fade-out | **15 ms** raised cosine (5–50 ms). Never cut a decaying sound mid-wave. | `--fade-out 15` |
| Loops | No fades: crossfade the tail onto the head (equal power, 0.5–1 s), and high-pass circularly so the seam is continuous. The check is the end→start jump and head/tail RMS within 3 dB. | `--profile loop --loop-xfade 1` |
| Normalise | Gain to the target. If TP > ceiling: lower the gain (impacts: keep the transient), or `--limit` (noise-based sounds; synth does this for whooshes by default). | |
| Variants | Distinct takes beat pitch-only copies; runtime PlaybackSpeed costs nothing. Bake only when needed. | `--pitch-variants=-1,1` |

**Measured codec effects [M]** (Vorbis q6 via ffmpeg, 78 one-shots, WAV vs its decoded OGG):
- True peak changed by **−0.75 to +0.53 dB**. That is why the master ceiling is −2 dBTP, not −1.
- Momentary-max moved by −0.4 to +0.07 LU.
- Decoded first samples reached up to −32 dBFS (pre-echo), where every WAV started at exact 0. So check_sfx only WARNs above −60 and FAILs above −30 dBFS on lossy files.

## 5. Sources

- ITU-R BS.1770-5 (2023): https://www.itu.int/dms_pubrec/itu-r/rec/bs/R-REC-BS.1770-5-202311-I!!PDF-E.pdf
- EBU R 128 (2020): https://tech.ebu.ch/docs/r/r128v4_0.pdf; R128 summary (M = 400 ms, S = 3 s): https://en.wikipedia.org/wiki/EBU_R_128
- EBU Tech 3344 (−2 dBTP encoder input): https://tech.ebu.ch/docs/tech/tech3344.pdf
- PlayStation targets via Audiokinetic, *Mastering a game with Wwise, part 1* (2024): https://audiokinetic.com/en/mastering-a-game-with-wwise-part1
- IESD mix reference levels v03.02 (2015): https://www.audiogang.org/wp-content/uploads/2015/04/IESD-Mix-Ref-Levels-v03.02.pdf
- Loudness range for console vs mobile: https://designingsound.org/2013/02/20/different-loudness-ranges-for-console-and-mobile-games
- Audiokinetic, scalable loudness processing (RMS references): https://blog.audiokinetic.com/loudness-processing-best-practice-chapter-3-scalable-loudness-processing-for-games/
- Short-file loudness (forum) [V2]: https://forums.steinberg.net/t/feature-request-loudness-meta-normalizer-solutions-for-short-files-samples/1025599
- K-weighting at any rate (constants from pyloudnorm): https://docs.rs/bs1770/1.0.0/src/bs1770/lib.rs.html
- MP3 delay: https://compuphase.com/mp3/mp3loops.htm; gapless: https://en.wikipedia.org/wiki/Gapless_playback
- Roblox loops guide [V2]: https://devforum.roblox.com/t/creating-perfect-audio-loops/2849057
