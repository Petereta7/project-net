# R-247 Studio rows: FxStage's staged Spike and JumpServe on a real flight (Coder A, 2026-12-09)

Test spike, Studio Play Solo on bbf3c6ca (Rojo synced: FxStageMath 17,591 / FxStageController 12,543 / BallSim 12,472 bytes = disk).
FxStage `touch` Spike / JumpServe perfect, cameras by FxStage presets (`floor`, `side30`), stepcap.py recue (Studio drew ~15 fps:
30 fps targets land in pairs; t_actual printed on each frame). A `--freeze` hook pins the drawn ball at its frozen position (a
RenderStep after BallRenderer), so the ball's place in each frame IS where it was at t; the ball's Trail is switched off for the
capture (its 0.15 s life is gone before a frozen picture is taken), so these strips show the ball and the effect layers, not the trail.

| File | View | Verdict |
|---|---|---|
| spike_floor_strip.jpg | floor (cam (21.73, 1.50, 3.59), on the path at eye height) | PASS (R-247 bar): the ball comes head-on above the tape and grows on the same screen spot f0-f5; at t 0.199 it is 0.65 studs PAST the lens (camera depth -0.65). Was: bounced back off the net. |
| js_floor_strip.jpg | floor (cam (49.20, 1.50, 0)) | PASS: crosses above the net, grows head-on, 6.8 studs past the lens at t 0.600. |
| spike_side30_strip.jpg | side 30 | PASS: post-contact layers on a real flight; the pinned ball runs on into the far court, no bounce back. qa.py net PASS (flash / rate / red / freeze; stats WARN peak early, advisory). |
| js_side30_strip.jpg | side 30 | PASS: the ball crosses above the net and flies on. qa.py net PASS (same). Look note: the stage's contact is y 18, so the burst draws ~15 studs above the standing toucher (accepted by R-247 item 2). |

Not filmed: the trail itself in real time (MCP video_capture refused: NoSpaceOnDevice, drive C: 3.3 GB free); owed.
