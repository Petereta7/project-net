# Film loop pass 7: T-270 part C slice 2 (C f1ecd6b1), N13 on today's spike layers (Coder A, 2026-12-09)

Test spike, Studio Play Solo on 0febb370 (Rojo synced: Config / FxMath / FeedbackMath / SpikeFxModel / SpikeFx bytes = disk).
FxStage `touch` / `remote` Spike, cameras by FxStage presets (`side30`, `floor`) and, for own, a RenderStep shoulder camera
built from Config.Camera (12 back, 1.75 right, focus root + 2, pitch -10) because FxStage `own` under the input lock is the
lock's free camera. stepcap.py recue, 0 .. 0.4 s at 15 fps (Studio drew ~60 fps, max |t_actual - t| 0.007 s), plate given.
Each strip: 7 frames, t = 0, 0.067, 0.133, 0.2, 0.267, 0.333, 0.4 s from the contact. The drawn ball is not frozen by
stepcap (it keeps real time), so ignore the ball's position in a frame. Every staged spike still flies into the net (R-247).

| File | View | Verdict |
|---|---|---|
| spike_perfect_side30_strip.jpg | own toucher, side 30 | PASS: white core on f0, magenta star 13 ahead along the hit on f1, dark ink thrown back f2-f4, gone by 0.4 s. qa.py net PASS (flash 3.28 %, 1 start). |
| spike_perfect_remote_side30_strip.jpg | remote, side 30 | PASS "same for every viewer": the same core / star / ink as own (magenta 2.00 vs 1.52 %, ink 1.02 vs 0.77 % of the screen above the plate; camera geometry differs slightly). qa.py net PASS (flash 4.28 %). |
| spike_perfect_floor_strip.jpg | floor (head-on, behind the net) | PASS radial head-on: f1 star rays go all round the contact, core visible on f0. qa.py net PASS (flash 9.71 %; ball 7 px, size not gated). |
| spike_perfect_own_strip.jpg | own shoulder camera | WARN (look, N8): the ink tongues fly back at the own camera and cover the contact f1-f3 (up to 6.3 % of the screen near-black, star mostly hidden behind it). qa.py net PASS with flash_area WARN 14.2 % (rule < 11.1 %). |
| spike_good_side30_strip.jpg | own toucher, side 30, grade good | PASS: star 13 x2 only, no core, no ink (per C's report). qa.py net PASS (flash 3.31 %). |
| stage_N13_own_reference_strip.jpg | the human's stage clip spike_N13_own.mp4, every 4th frame | Reference: ink is a small blob inside the star (peak 1.1 % near-black vs game own 6.3 %). Thorny rings / lens cross on the stage are slices 3-5 (not ported yet). |
