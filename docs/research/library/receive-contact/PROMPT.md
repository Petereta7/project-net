# The prompt master-prompt produced (human, 10:15 AM PST Dec 5 2026)

The human's words, verbatim: "when receiving the ball your arms should meet the ball in your hitbox rather than just
reflecting off research the arm movement and mechanics required to achieve this and have it synergize with our other
animations and the recoil of a spike"

---

when receiving the ball your arms should meet the ball in your hitbox rather than just reflecting off research the arm
movement and mechanics required to achieve this and have it synergize with our other animations and the recoil of a spike

**Goal.** On every receive (forearm pass, dig, and the dive's forearm contact), the ball should visibly arrive **on the
forearm platform**, the 2–6 inches above the wrists where real players contact it, and leave from there. That should hold
wherever in the receive hitbox the ball is touched: low, high, to either side, near or far. Today it can look as if the
ball bounces off the air near the player. Why: the receive is the most common touch in the game, and a contact that
visibly misses the arms breaks the "I hit that" feeling that all our feel work (T-187, T-198, T-188) is built on.

**Context, observed in the repo:**
- **`shared/ArmReach.luau`** (T-161, flag **ON**, Lean 10): for the last `Reach.Lead` 0.1 s before a predicted contact,
  our own Luau arm IK (Levenberg-Marquardt, inside the §8 joint limits) blends the arms toward the drawn ball. It
  releases over 0.15 s after the touch. Receive offsets: the hands sit `Side 0.9, Down 1.0, Back 0` around the ball
  centre, "just past the platform under the ball".
  - The solve moves **arms only** (shoulder pitch / roll / yaw + elbow), plus the Waist tipping up to 10°.
  - A target out of reach "ends on the nearest point it can", so it visibly misses.
  - Live captures had the touch firing **2–5.5 studs from the nearer shoulder**, while a straight arm is ~1.6 studs.
  - It deliberately doesn't use Roblox `IKControl`, because BodyAnimator writes every joint at full weight in
    PreSimulation.
- **The Receive one-shot** (T-198 part 1, 52f7034):
  - closed platform; contact key at 0.05 s, held to 0.10, end 0.28;
  - `ReceiveRecoil` by incoming speed (platform back and folded, trunk back, Root back 0.2 and a dip after the foot
    pin, knees +12..24);
  - `PinFeet` (T-181 part 3), so the feet stay planted;
  - the ReceiveHard Balance timeline passes.
- **The receive hitbox** (`HitboxBody` / the receive slab, `Config.Hitbox`) is much larger than the arms' reach. That
  generous box exists for gameplay. The research must **not** shrink it, and gameplay reach and timing must not change.
- **PERFECT is spatial:** the ball within 0.35 of hitbox reach from the centre. The new receive timing ring (T-201)
  closes on that moment.
- The human's earlier picks:
  - the ball sticks to **your own** hand for 1–2 frames on a spike, visual only, already planned;
  - "feet stay planted vs a small dig slide": build both and show him (T-198);
  - hit-stop on hard digs only, 1–2 frames.
- Related research already in the repo, to cite and not repeat: `ANIM_BALL_CONTROL.md` (the forearm-pass sheet, the
  platform keys, "contact keys land late"), `ANIMATION_AND_FEEL.md` (§7 reach, §8 joint limits), `ANIM_DEFENSE_ATHLETIC.md`
  (digs, dives), `GAMEFEEL_CASE_STUDIES.md` (receiver reaction, Sakurai's grounded horizontal shake), `MOTION_*.md`
  (weight, balance, foot pinning).

**Scope.**
- In:
  1. **Real volleyball mechanics of meeting the ball:**
     - forming the platform and its angle to the target;
     - where on the forearms contact happens;
     - how players get the platform to the ball: footwork first, then dropping the inside shoulder for off-body balls,
       then bending at the knees and hips (not the arms) for low balls;
     - overhead and high balls (overhead dig, "tomahawk", setting a free ball);
     - wide balls (a one-arm dig, the J-stroke);
     - hard-driven spikes: absorbing with a "give", the platform angle on a hard dig, "soft platform";
     - the follow-through that faces the target.

     Sources: coaching literature, biomechanics papers, USA Volleyball / FIVB / AVCA material, slow-motion analyses.
  2. **Game-animation techniques for "the limb meets the object where it really is":**
     - two-bone and full-body IK, and look-ahead contact prediction;
     - motion / contact warping (Unreal Motion Warping, warp targets) and procedural pose selection by contact zone (a
       blend space over height × side, as in sports games);
     - "contact snap": visually correcting the *ball* toward the limb for a frame or two (Hi-Fi Rush beat interpolation;
       ball-stick in sports games);
     - how EA FC keepers, NBA 2K, MLB The Show fielders, Mario Tennis, Top Spin and Roblox volleyball games (SPIKED,
       Volleyball Legends, Volleyball 4.2; mechanics only) solve this;
     - Roblox specifics: `IKControl` vs custom IK, Motor6D Transform layering order, PreSimulation.
  3. **An audit of our build:**
     - exactly where the ball is relative to the forearms at the contact frame across the hitbox (measure offline with
       `tests/RigFK` and the receive box, at low / mid / high × left / centre / right × near / far);
     - which layers move the arms and in what order (ArmReach, the Receive one-shot keys, ReceiveRecoil, PinFeet, the
       hit-stop, the T-187 press micro-pose);
     - where the ball is drawn at contact (the reconcile, the predicted path, the server contact point);
     - how these will combine with T-198's recoil and the T-188 / T-189 effects without fighting.
- Out: changing gameplay. The hitbox size, the touch timing, the PERFECT rule, the ball's real path and the server stay
  as they are. Everything proposed is cosmetic and client-side. No assets are copied from any game.

**Done when:**
- every claim cites a URL; sources are graded; my own inferences are tagged; gaps are named rather than filled;
- there's a contact-zone map of our receive box: where the platform can reach with arms only, with the torso and
  shoulders, and with a root shift, and where it can't;
- a recommended **design** with concrete numbers covers:
  - the poses per zone (height × side);
  - the IK targets: platform midpoint ≈ the ball's underside, platform normal toward the pass target;
  - the order of layers and how the recoil adds on top;
  - the timing relative to contact;
  - what to do when the ball is out of reach (move the body, or a small cosmetic ball "snap" capped in studs and frames,
    or both, with its limits);
  - how it looks for remote players;
- each part of the design maps to a task (an extension of T-198, or a new task), with rows / tests and Studio checks
  that prove it: the ball within X studs of the platform at contact on every zone, at 30 / 60 / 144 fps, no pop above
  12° per frame, feet pinned, Balance OK;
- anything that conflicts with our rules or the human's picks is flagged.

**Format.**
- `docs/research/library/RECEIVE_CONTACT.md`, plus the full reports in `docs/research/library/receive-contact/`.
- In chat: the full findings and the recommended design.

**Method.** Three parallel research agents (volleyball mechanics, game-animation techniques, an audit of our build with
offline measurements), then a synthesis.

Assumptions (delete any that are wrong):
- cosmetic only; gameplay reach stays the same;
- a small, capped visual ball snap is acceptable if the body can't reach (proposed, to be shown to the human with
  numbers);
- research and design first, with the build queued after the human sees it.

Questions: none blocking.
