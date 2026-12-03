# Run cycle reference clip (human, 2:45 PM PST Dec 3)

The human sent a side-by-side showcase clip ("Original" vs a recreation, 19.5 s, 30 fps, a creator's own blocky-rig run with a
"2D VFX" smear). He wants it as **our running animation, as close to 1:1 as we can get**. We use it only as reference: we key our own
poses in `BodyAnimator` and draw our own smear. We don't take the creator's animation or texture. The clip isn't SPIKED.

Frame sheet: [`clips/runcycle-30fps.jpg`](clips/runcycle-30fps.jpg): one full cycle, f0–f16, with ms stamps, from the "Original" panel.

## Timing (measured)

- **One cycle = 16 frames at 30 fps = 0.533 s** (two steps). Smear frames at f0, f7, f16, f23, f32 → steps alternate 7 / 9 frames
  (average **0.267 s per step**). This is probably an 8-frame step resampled.
- **Pose-to-pose, not a sine cycle.** Each step is:
  1. 1 smear frame;
  2. 1 transition frame;
  3. a hold of about 5–6 frames that drifts slowly (the limbs keep rotating a little, so it never freezes);
  4. the trailing limb starts to streak 1 frame before the next smear.
- **Root:** barely bobs (head ≲ 3 % of body height). No visible push-off or flight. The shadow stays under the body, so it skims.

## Poses (approximate, ±10°)

The camera looks from a low front-left 3/4 angle, so these are **angles in the image**, not joint values. Fit the real joint values in
Studio with the camera matched (T-168.S1). The rig reads as R6: arms and legs are straight blocks, with no elbow or knee bend.

| | Step A, f1 → f6 (start → end of hold) | Step B, f9 → f13 |
|---|---|---|
| Torso | leans forward ~40° from vertical | same |
| Head | near upright (the neck takes back about −25° of the lean) | same |
| Back arm | swung back to about horizontal, slightly up (~100° behind hanging) | mirror |
| Front arm | forward, about horizontal, slightly low (~80°) | mirror |
| Front leg | down-forward, 25° → 40° from vertical (it keeps reaching) | mirror, ~25° → 35° |
| Back leg | trails behind, ~75° → ~55° (it sinks through the hold) | mirror, ~80° → ~65° |

- **Transition frame (f8):** the old back leg is ~45° down-back and the new front leg is near vertical. By f9 it has settled into step B.

## Smear VFX

- On each step switch there is one frame of white 2D brush streaks:
  - curved arcs around the hips and legs;
  - arcs at the feet;
  - the body partly see-through.
- One frame earlier, a streak starts on the trailing limb only (f6, f14).
- It reads as speed lines drawn on 2s, anime style.
