# Film loop pass 8: A-279's ink bar on C 0744e76d (7 tongues + 9 flecks at a third), Coder A, 2026-12-09

Test spike, Studio Play Solo on 0f96f402 (Rojo synced: Config 335060 / SpikeFxModel 28872 / FeedbackMath 29623 / SpikeFx 34299 /
FxStageController 12543 / FxStageMath 17591 bytes = disk). FxStage `touch` Spike perfect (contact (-2.2, 13, 0), the R-247 layout).
Own = a RenderStep shoulder camera from Config.Camera (focus root + 2, 12 back, 1.75 right, pitch -10, yaw +X; 14.05 studs from
the contact), as in pass 7; plus one take pitched up 10 deg so the whole ink is in frame. side30 / floor = FxStage presets.
stepcap.py recue, 0 .. 0.4 s at 15 fps, Studio ~60 fps (max |t_actual - t| 0.006 s), plate given.

Near-black meter (`nearblack_meter.py`): % of the screen with max(R,G,B) < 50 where the plate (or the stage clip's first frame)
has max >= 80. It reproduces pass 7's stage numbers (own 1.2 vs 1.1 %, side30 0.18 vs 0.17 %, floor 0).

| File | View | Near-black f0..f6 (%) | Verdict vs A-279's bar |
|---|---|---|---|
| spike_perfect_own_strip.jpg | own shoulder, pitch -10 | 0.41 / **3.63** / 2.16 / 1.36 / 0.15 / 0.06 / 0.08 | FAIL f1 (bar <= 2.2; stage 1.2; pass 7 6.3). f2 / f3 pass. qa.py net flash_area WARN 12.1 % (rule < 11.1; pass 7 14.2). |
| spike_perfect_own_pitchup10_strip.jpg | own shoulder, pitch +10 | 0.55 / **4.27** / **3.90** / 1.36 / 0.51 / 0.03 / 0.04 | FAIL f1 / f2. flash_area WARN 12.5 %. |
| spike_perfect_own_f1_crop.jpg | own f1, full res | magenta 5.6 % of the screen | PASS: the magenta star reads all round the ink on f1 (the ink sits in its centre, not over it). |
| spike_perfect_side30_strip.jpg | side 30 | 0.12 / 0.10 / **0.75** / 0.45 / 0.11 / 0 / 0 | FAIL: 4.2x the stage's 0.18 (bar <= 2x). Same peak as pass 7 (0.77). flash_area PASS 4.1 %. |
| spike_perfect_floor_strip.jpg | floor (head-on) | 0.11 / 0.13 / **0.65** / 0.35 / 0.06 / 0.01 / 0.01 | FAIL: the stage shows no ink head-on (0). Pass 7 2.6. flash_area PASS 5.0 %; size FAIL 12.3 studs (incl. star). |

qa.py net otherwise: flash_rate / red / freeze / stats PASS on all four. duration FAIL on own / floor (visible ~0.47 s: the ink's
last wisps at 0.27-0.33 s; Lifetime 0.24-0.4 vs N13's tongues 0.26-0.36, which A-281 ports).
