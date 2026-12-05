# How ball-sports games make contact feel strong: case studies for Project NET

Research date: 2026-12-05. Scope: how other games make a ball contact feel strong, and how that maps onto our four contacts.
- **Spike:** a powerful attack.
- **Receive / dig:** absorbing a hard ball.
- **Block:** stopping a shot at the net.
- **Set:** a precise soft touch.

**How to read this.** Every claim about a game carries a source URL. Text marked **[Inference]** is my reasoning, not a sourced fact.
"(secondary)" marks a fan guide, review or wiki rather than a developer, patch note or official page. Our current numbers come
from `src/shared/Config.luau` at the time of writing. The sibling audit
`/tmp/claude-0/-home-claude-project-net/2387ce08-0144-5f9d-a0c5-19c0186e6ea0/scratchpad/cases/our_build.md` lists what is built.

**Main gap in the evidence.** No source gives developer-side millisecond numbers for hit feedback in a sports game. The exact
numbers are Smash Bros. hitlag (a fighting game) and a few meter and stamina values. All "starting numbers" below are therefore
proposals built from those anchors and from our current Config, and each one is labelled.

---

## 1. Per-game findings

### 1.1 Rocket League (Psyonix)

**Ball touch (physics tuned for feel)**
- Jared Cone's GDC 2018 talk, "It IS Rocket Science! The Physics of Rocket League Detailed", covers the design decisions and
  networked physics behind "why the game feels so good to play". https://www.gdcvault.com/play/1024972/
- A summary of the talk says the physics runs at **120 Hz (~8 ms)** because smaller steps "reduce variation in collision
  penetration". As a result, repeated similar hits give similar trajectories, and the summary says the game "is designed around
  responsive control rather than realistic vehicle simulation". https://glasp.co/youtube/ueEmiDM94IE (secondary summary of the talk)
- Reverse-engineering by Samuel Mish shows that Psyonix adds a **second impulse to the ball on every car touch**, on top of the
  physics engine's impulse. It exists "to tune the feel and control of the collisions". It depends only on the positions and
  velocities of the car and ball, so it is more predictable.
  - Its direction is the car-to-ball vector with the vertical part scaled by **0.35** and part of the forward component removed.
  - It is not physically correct: the ball gets the impulse and the car does not, so momentum is not conserved.
  - Source: https://www.smish.dev/rocket_league/ball_simulation_3/
  - **[Inference]** The lesson is that a contact "feels" strong first because the outgoing ball is **predictable and
    authored**. Our model is already like this: a touch sets an aim and a launch speed (GDD §3), so no change is needed.

**Audio**
- HDR audio (2019) brings important sounds forward by turning others down, not by making them louder. Sound designer
  Stephen Lichota: "It doesn't make sound louder. Instead, it makes other sounds quieter so there's an emphasis on specific
  sounds." Crowd and ambience step out of the way for cars and the ball's position. Mike Ault: "The whole goal is for you to hear
  what you want to hear the most." 20–30 sounds can play at once. That mix was the first built mainly for headphones.
  https://www.rocketleague.com/news/under-the-hood--an-inside-look-at-hdr-audio-coming-to-rocket-league?lang=de
- The crowd was "one of the most challenging things". "For the longest time it just wasn't exciting." It took about **1,000
  assets** to get there. https://gamesided.com/2015/08/17/sound-rocket-league-interview-psyonixs-mike-ault/2
- **Near-miss cue (Season 18, 2025).** A new crossbar and goal-post "ping", and **"The ping will change pitch based on the speed of
  the ball"**. https://www.rocketleague.com/en/news/rocket-league-patch-notes-season-18-live
- An audible ping was added when an opponent demolishes a teammate. Its volume is tied to the Gameplay slider.
  https://www.si.com/esports/rocket-league/season-15-patch-notes
- Ault's GDC talk on the game's audio history: https://gdcvault.com/play/1025265/The-Audio-Journey-of-Rocket
- A fan guide says that ball hits from different parts of the car sound different, so you can hear shot power.
  https://www.ludo.guide/guide/rocket-league/the-ultimate-guide/advanced-settings-optimization/9-4-audio-settings-sound-cues
  (secondary, low confidence: no developer source found.)

**Goal explosions (VFX)**
- Goal explosions are cosmetic: "a cluster of animations, shiny particle effects, sounds". They play at the goal after the
  score is settled. https://www.esports.net/wiki/rocket-league-goal-explosions (secondary)
- Some explosions affect nearby cars: one "sucks in the cars", another "will demolish players near the goal".
  https://rocketleague.fandom.com/wiki/Goal_Explosion (secondary)
- **[Inference]** The big celebration effect fires only **after** the outcome is decided, so it never tells anyone the result
  early. The live touch itself gets a light treatment.

**Camera and accessibility**
- Camera Shake is an On/Off setting, next to Ball Cam, Ball Arrow and similar options.
  https://liquipedia.net/rocketleague/Settings (secondary)

### 1.2 EA Sports FIFA / FC

**Timed finishing: the full arc from added to removed**
- **FIFA 19.** A second tap of shoot, timed to "the green zone", gives a more accurate and powerful shot; an early or late tap
  makes it "a little bit worse". With the Trainer on, a bar appears over the player and the game shows "Great Timing!". Even with
  the Trainer off, **the player-indicator outline glows green** on success. https://www.ea.com/news/fifa-19-gameplay-timed-finishing
- Mistimed shots were marked yellow or red. https://insider-gaming.com/is-timed-finishing-in-ea-fc-26/ (secondary)
- **FC 26 removed it.** EA said it "didn't add meaningful skill depth and proved difficult to balance". It "disproportionately
  rewarded long-range shots and felt inconsistent in high-pressure moments".
  https://www.ea.com/id/games/ea-sports-fc/fc-26/news/pitch-notes-fc26-gameplay-deep-dive
  - **[Inference]** This is a warning for our timing grades. A grade that gives a large outcome bonus becomes a balance problem
    and feels random under latency. Keep the grade mostly informational, with a small effect. That fits GDD's "only a fully
    charged receive is clean", where charge decides the result and timing only adds flavour.

**Power Shot (a powerful attack with a wind-up cost)**
- Power Shots trade "time and a higher degree of input precision" for power and accuracy, and each one "requires a significant
  wind up". https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive
- FIFA 23 added PS5 haptics for Power Shots. https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive
- On a Power Shot, "the game camera pans inwards slightly, zooming in on the player". That narrows the view, which hurts if the
  shot misses and play goes on. A setting called **"Power Shot Zoom"** turns it off. https://www.gfinityesports.com/guides/fifa-23-power-shot
  (secondary). The toggle is confirmed on EA's FC 26 accessibility page: https://www.ea.com/games/ea-sports-fc/fc-26/accessibility

**Goalkeeper saves (our receive / dig analogue)**
- FIFA 23 added reflex and knee saves.
- **"Ball impacts push goalkeepers' arms, hands, and fingers after deflections and saves. This is visual only and does not change
  the save's outcome."** https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive
- FIFA 23 also added "post-save animations, new conceded reactions, near miss shot reactions".
  https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive
- FC 25 refreshed leg, kick, diving and punch saves. https://www.ea.com/en/games/ea-sports-fc/fc-25/news/pitch-notes-fc-25-gameplay-deep-dive
- FC 26 added "more physics-based GK rebounds, blocks, and bounces", and deflections now steer away from danger.
  https://www.ea.com/id/games/ea-sports-fc/fc-26/news/pitch-notes-fc26-gameplay-deep-dive
- FC 26 also gave close-range shots "more reactive animations with minimal wind-up", because "when you ask your player to shoot, it
  happens quickly and as expected". https://www.ea.com/id/games/ea-sports-fc/fc-26/news/pitch-notes-fc26-gameplay-deep-dive

**Audio (FIFA audio director Jeff Macpherson)**
- The crowd is built in layers: a murmur bed, then "Ohhs", "Awws", cheers and goal reactions. "You need to have your troughs and
  valleys if you're going to have your peaks."
- Commentary is gated by crowd intensity.
- The audio code is fed parameters such as shot velocity.
- Source: https://designingsound.org/2013/02/spectral-analysis-interview-with-jeff-macpherson/

**Accessibility (FC 26)**
- High Contrast Mode, with separate colours for the teams, keepers, **ball** and referee.
- Pitch saturation slider.
- Player indicator size.
- "Precision Pass and Shot Visuals" toggle.
- Power Shot Zoom toggle.
- Colourblind filters for three types, with intensity 0–10.
- **Reaction Time Calibration** (on by default) "accounts for input delay".
- Save Assistance: Semi, Assisted or Manual.
- Separate commentary and ambience sliders.
- Source: https://www.ea.com/games/ea-sports-fc/fc-26/accessibility

### 1.3 NBA 2K (Visual Concepts)

**Shot meter and green release (our timing grade analogue)**
- Mike Wang (gameplay director) on why the meter exists: "a better way to visualize what was [already] happening". He also asks,
  "What's the best way to construct it so that it's a visual aid, and you don't have to stare at it?" and says "The best players
  are the ones who don't stare at the meter."
- On animation tells: "Some animations are inherently easier to time, because they might have a little tell, a little hitch."
- Source for both bullets: https://www.complex.com/sports/2016/02/perfect-2k16-jumper
- 2K22's meter "dynamically expand[s]" for good shots by good shooters, and shrinks when the shot is contested, the shooter is
  low-rated, or the shooter is tired. https://newsroom.2k.com/news/nbar-2k22-unveils-new-gameplay-innovations
- The green release "lets you know a shot is going in before it lands". Shot Feedback is a HUD option you can turn off.
  https://www.operationsports.com/how-to-turn-on-shot-feedback-in-nba-2k25 (secondary)
- 2K24 details:
  - **"Your opponents and teammates won't see your shot meter online."**
  - **"Turning off the Shot Meter increases your green window size by 20%."**
  - Higher modes use "Green or Miss" timing.
  - Source: https://hoopsgamers.com/nba-2k24-gameplay-details-news-info-all-offense-defense-animations-shooting-dribbling-takeover-more-updated (secondary compile of 2K statements)
- 2K25 details:
  - A "Simple" feedback option, on by default, displays "your timing feedback immediately once you release your shot".
  - Online meters now account for latency, "so you no longer need to compensate for latency".
  - The ideal release is "the exact frame the meter disappears".
  - Source: https://www.nba2klab.com/nba-2k25-mike-wang-faqs (secondary compile of Wang's posts)
- 2K25 also has Low or High risk-reward timing profiles, and players can place the visual cue anywhere in the animation.
  https://nba.2k.com/2k25/courtside-report/gameplay/
- **2K26:**
  - "Green or Miss Shot Timing will be universal". Timing windows "scale by difficulty".
  - **"a green meter will flash beneath your player's feet to indicate a well-timed rebound attempt."**
  - Source: https://nba.2k.com/2k26/courtside-report/gameplay/

**Blocks and dunks**
- 2K25 added "550 blocks" and "434 dunks" as new animations. https://www.nba2klab.com/nba-2k25-mike-wang-faqs
- ProPLAY turns NBA footage into animation, so "blocks ... feel different ... because they're from authentic moments".
  https://developer.microsoft.com/en-us/games/articles/2024/09/closer-look-at-nba-2k25-proplay-system/
- 2K22: "Completely rebuilt shot contest and blocking systems". https://newsroom.2k.com/news/nbar-2k22-unveils-new-gameplay-innovations
- 2K24 blocking:
  - Jumping too early, biting on fakes, or a late close-out leads to fouls and and-ones.
  - Block attempts cost adrenaline.
  - Contests weigh body position more heavily.
  - Source: https://hoopsgamers.com/nba-2k24-gameplay-details-news-info-all-offense-defense-animations-shooting-dribbling-takeover-more-updated (secondary)
- The dunk meter keeps updating during the dunk, so the green window can shrink after take-off if a defender arrives. An early
  or late release "can miss the finish". https://nerdschalk.com/nba-2k27-dunk-meter-timing/ (secondary)
- **[Inference]** No source documents a dedicated "block slow-mo" or camera move in live play. A 2K block is sold by authentic
  animation and the crowd, not by a camera effect, because live play cannot stop.

### 1.4 MLB The Show (San Diego Studio)

**Bat contact: the PCI and "perfect-perfect"**
- The PCI has three zones:
  - an outer vision cone (poor or foul contact),
  - a "contact zone" ("line drives and hard ground balls"),
  - a tiny **perfect-perfect** zone, shown by three stacked dots whose layout tells you the hitter type.
- The cones can be customised like a crosshair.
- In the beta, perfect-perfect gave a hit 86% of the time, with an average exit speed of about 104 mph.
- Source: https://operationsports.com/mlb-the-show-20-hitting-engine-stream-recap-the-highlights (secondary report of a dev stream)
- The post-swing **Swing Analysis** window shows:
  - a **swing timing bar**,
  - a contact result rated from mph and launch angle, with the labels **Good / Okay / Weak** (plus "Perfect" variants, Jammed,
    Rolled Over, Out in Front and others).
  - Source: https://operationsports.com/mlb-the-show-20-update-1-13-includes-expanded-hitting-feedback-system
- A perfect-perfect swing can still be an out: "A 108 MPH line drive at a fielder is an out". The feedback screen says "Perfect"
  anyway, which can make players expect a hit.
  https://www.operationsports.com/mlb-the-show-26-will-likely-not-eliminate-perfect-perfect-outs-and-here-is-why-that-is-ok/ (opinion piece)
  - **[Inference]** Grade **your execution**, not the outcome. Say "PERFECT" about the touch and let the rally decide the point.

**Contact sound and the catcher's mitt pop**
- The team recorded hits, catches and slides at a minor-league park. They went after "quality-sounding hits" and "thwacky, meaty
  catches", with the extra velocity of a fastball in mind. https://kotaku.com/the-sounds-of-the-show-come-from-the-minor-leagues-5862237
- MLB The Show 23 added new bat cracks and new **glove pops** ("the sound of a line drive caught or stopped with a thick glove"),
  a separate foul-tip-caught sound, and crowd reactions to big hits.
  https://primagames.com/tips/mlb-the-show-23-presentation-audio-improvements (secondary)

**Fielding meters and reaction quality**
- In the throwing meter, landing in green means "you know that throw will be on the money". Yellow tests the receiver. The sweet
  spot moves with the difficulty of the throw. https://primagames.com/tips/new-throw-accuracy-metre-mlb-the-show-23 (secondary)
- MLB The Show 25:
  - The throw meter has green / yellow / red zones, plus a riskier **blue** zone that can give a perfect throw.
  - A home-run-robbery meter replaces the old arrows.
  - Infielder **reaction quality is shown by arrow colour: blue = great, green = average, red = poor**.
  - Source: https://www.operationsports.com/a-look-at-the-new-fielding-mechanics-in-mlb-the-show-25 (secondary)
- **Ambush hitting.** A correct guess grows the PCI and widens the timing window, but **"the game doesn't show the exact pitch or
  location"**, so the feedback reveals nothing extra. https://operationsports.com/ambush-hitting-in-mlb-the-show-25-explained (secondary)
- **Showtime** (MLB The Show 16, Road to the Show) is a **slow-motion resource** with a draining meter, for batting, pitching and
  fielding. https://primagames.com/tips/how-use-showtime-mlb-show-16 (secondary)

**Accessibility**
- Swing feedback and catch indicators can be toggled.
- Swing timing is shown **in words as well as colour**.
- There are no colourblind filters.
- The throwing meter can be set to automatic.
- Source: https://caniplaythat.com/2023/04/11/mlb-the-show-23-accessibility-review/

### 1.5 Super Mega Baseball (Metalhead / EA)

- A reviewer says "Hitting feels really good and the way the ball comes off feels unusually realistic". Weak swings give
  dribblers; sweet-spot hits "scream outta the park". With no commentary, games can feel "eerily quiet", carried by crowd ambience
  alone. https://wccftech.com/review/super-mega-baseball-2-solid-contact/ (review)
- SMB4 accessibility:
  - A **Reticle Focal Point** "will widen and narrow as the ball comes closer to you", which gives a visual sense of timing on
    approach.
  - Rumble on catching and hitting.
  - Separate sliders for Master, Music, Effects, UI, Umpire and Announcer.
  - **Ego** difficulty from 0 to 99, set separately for batting, pitching, running and catching.
  - Source: https://ea.com/able/resources/super-mega-baseball/super-mega-baseball-4
- **[Inference]** The focal point is a good model for receive timing. Show the ball's closeness with a shrinking ring, not a
  separate meter you have to look away to read.

### 1.6 Golf: PGA Tour 2K and EA Sports PGA Tour

- **PGA Tour 2K25 EvoSwing.** Separate targets for swing path, transition, contact and rhythm. Post-shot feedback is **split into
  two axes: direction (path, contact) and distance (transition, rhythm)**. Swinging too fast adds power but harsher miss-hit
  penalties; swinging too slow reduces power, spin and distance.
  https://2k.com/games/pgatour-2k/pgatour-2k25/up-your-game/how-to-swing/
- **EA Sports PGA Tour "Pure Strike".**
  - "there's no artificial meter you have to hit": the swing is read from the golfer's animation.
  - Feedback comes **after every shot** (over- or under-swing, power, apex, carry), with a white flight arc.
  - Source: https://www.ea.com/games/ea-sports-pga-tour/news/ea-sports-pga-tour-gameplay-deep-dive
- **PGA Tour 2K21** had "no in-game meter" for downswing timing; mistiming showed up as a push or a pull.
  https://www.gamerevolution.com/guides/656948-pga-tour-2k21-how-to-get-perfect-swing-timing (secondary)
- **[Inference]** For the **set**, the precision feedback should be a two-part readout ("direction" and "tempo or height") after
  the touch, shown in training and drills. A live match should show only a short grade.

### 1.7 Tennis: TopSpin 2K25 (Hangar 13)

- "release any shot button within the green zone of the Timing Meter to hit a perfect shot". An early or late release "risks ...
  sending your shot into the net or out of play". The meter is "a minimalist design for maximum readability".
  https://2k.com/games/topspin-2k/topspin-2k25/centre-court-report/gameplay/
- Earlier Top Spin games only said whether a shot was early or late; the new meter shows the exact timing result.
- Game director Remi Ercolani: "there's also a chance of errors if you mistime it", and "Players hit really, really hard."
- Source for both bullets: https://www.gameinformer.com/preview/2024/03/12/stepping-back-onto-the-court
- Serves work like the timing system for groundstrokes.
  https://clutchpoints.com/gaming/topspin-2k25-gameplay-features-48-courts-new-timing-meter (secondary)
- **[Inference]** Tennis is our closest analogue for a fast back-and-forth: one small meter, read without looking away from the
  ball, with errors that come from timing. We already show an EARLY/LATE callout under the screen centre (Config `Callout.Y` 0.72).

### 1.8 NHL (EA Vancouver)

- **NHL 25 skill-based one-timer.**
  - "The timing window ... is dynamic". It depends on pass speed and the shooter.
  - Timing it right gives a shot that is "more powerful and accurate"; otherwise "the shot's accuracy drops".
  - A **visual indicator marks a teammate as a one-timer target**.
  - Goalies get merged desperation poses and "post-goal emotional reactions".
  - Get-up time scales with fatigue and how hard the hit was.
  - Source: https://www.ea.com/games/nhl/nhl-25/news/gameplay-blog
- **NHL 26.**
  - "over 80 brand-new save animations".
  - Goalies can "break out of one animation and immediately respond to a new threat".
  - Recovery saves.
  - **"Each X-Factor now has visual cues to show when it's triggered."**
  - Source: https://www.ea.com/en-us/news/nhl-26-gameplay-iceq2-deep-dive
- **NHL 24.** Goalie fatigue builds with sustained pressure and brings "highlight reel save animations"; crowds respond to dramatic
  moments. https://thehockeynews.com/gaming/news/nhl-24-revamped-gameplay and
  https://thehockeynews.com/gaming/latest-news/nhl-24-profound-presentation-upgrades
- **NHL 22 audio (audio director Eric Paul).**
  - X-Factor shots get **"a sweetener layer to augment the sharpness, stereo width, and resonance of the shot"**.
  - The crowd runs on a context system made of "beds, major events (cheers, boos, ohs, ahs, applause)".
  - Hits and shots also play through the PS5 controller speaker.
  - In replays, "the music pitches down, the crowd is filtered out, and a bass sweep matches the player's motion".
  - Source: https://www.sportsvideo.org/2021/10/28/svg-sit-down-ea-sports-audio-director-eric-paul-talks-sound-for-nhl-22/

### 1.9 Anime football: Captain Tsubasa: Rise of New Champions (Tamsoft / Bandai Namco)

- A charged "Shot Move" needs a full Shot Gauge **without being tackled**. Some characters can fill **two stages** for a "Super
  Shot Move".
- Keepers have an energy gauge that each shot drains.
- Some defenders trigger an automatic **"Block Move"** when they stand between the shot and the goal. A block stops the shot and
  slows the drain on the keeper.
- A full V-Zone allows a "Super Save".
- Source: https://en.bandainamcoent.eu/captain-tsubasa/news/captain-tsubasa-rise-of-new-champions-gameplay-description
- **Producer Katsuaki Tsuzuki:** "we didn't want the super shots to take place on a still screen, but in real time", and "we
  dialed-up the action game feel". https://en.bandainamcoent.eu/captain-tsubasa/news/producer-katsuaki-tsuzuki-shares-highlights-of-the-game-captain-tsubasa-rise
- Reviewers on the special moves:
  - They are "animated sequences" that "can be jarring". https://godisageek.com/reviews/captain-tsubasa-rise-of-new-champions-review/
  - Wearing the keeper down over several saves felt like "a battle of attrition" that "robs the game of a sense of spontaneity".
    https://www.pushsquare.com/reviews/ps4/captain_tsubasa_rise_of_new_champions
- **Captain Tsubasa 2: World Fighters (2026).** "Cel-shaded art pops during super moves", and "dynamic camera work carries the
  impact of every tackle". The shot-versus-keeper duels are "the real highlight". Story interludes "drag the pacing down".
  https://butwhytho.net/2026/08/captain-tsubasa-2-world-fighters-review/ (review)
- No source gives cut-in length or a skip option.

### 1.10 Inazuma Eleven: Victory Road (Level-5)

- Level-5's dev blog:
  - "we want to change skills into specialized tools to use at just the right moments".
  - "Special moves should feel, well, special. That said, you'll still be firing them off way more often than in any other game!"
  - Near goal: **"Time slows when you get close to the goal, giving you the perfect chance to input specific commands."**
  - Source: https://www.level5.co.jp/blog_inazuma/en/230831/
- Moves draw on a shared Tension gauge. A full per-player "Hype" gauge triggers "the most powerful version of the move" with a
  flashier animation. Elemental match-ups decide clashes.
  https://www.inkl.com/news/how-special-moves-work-in-inazuma-eleven-victory-road (secondary)
- A reviewer praises "incredible animations", but notes screens crowded with "skill gauges, health meters, and numbers flashing
  up". https://www.gamegrin.com/reviews/inazuma-eleven-victory-road-review (review)

### 1.11 Arcade football with a cut-in: Mario Strikers: Battle League (Next Level Games), added for its cut-in structure

- A **Hyper Strike** slows the surroundings and brings up a **two-stop timing meter**: teal = full power, orange = a little less,
  black = weaker.
- The visuals switch to cel-shaded, then show **three freeze-frames of the character's face**, the last with flaming eyes and a
  shout. Then comes the character's own shot animation.
- If the timing is imperfect, the keeper gets a **mash-to-save meter**. A weak shot is caught; a strong one is deflected and
  stuns the keeper.
- Source: https://mariowiki.com/Hyper_Strike (secondary wiki)

### 1.12 Knockout City (Velan Studios): the closest analogue for our receive

- **Prediction on your own client.** Velan predicts the result of **your own catch** on your own client and corrects it with
  rollback. They have "high confidence that a player will correctly catch a ball on their own client". For other players they
  wait for the server, because a wrong guess "can feel terrible". Waiting for the server alone "feels bad. It feels laggy." They
  note that choosing what to predict involves "designers, animators, VFX and SFX artists, and engineers".
  https://medium.com/velan-studios/catch-this-the-magic-behind-knockout-citys-satisfying-gameplay-9b3965717f7d
- They prototyped for 18 months to prove that throwing and catching was fun. https://medium.com/velan-studios/innovation-and-knockout-city-41a7e76ea763
- **The catch window.** The catch stance lasts "only a split second": press "just before the ball connects". Spamming leaves you
  "open for damage". https://gamepur.com/guides/how-to-catch-balls-in-knockout-city (secondary)
- **Commitment and telegraphs.**
  - Once a catch animation starts it "can't be stopped".
  - A **pump fake** baits early catches.
  - Being targeted fills your screen with a **red frame**, and the charging ball shows on the frame edge pointing toward the
    thrower.
  - You can't catch a ball that hits you from behind.
  - Source: https://gamespot.com/articles/knockout-city-tips-for-new-players-league-play-and-more/1100-6504765/
- **Escalation.** A late catch "will build energy" (Overcharge), and "the ball can speed up in this way numerous times".
  https://pushsquare.com/guides/knockout-city-tips-and-tricks-for-beginners (secondary)
- **Sound as a readable signal.**
  - The reviewer heard "the smack of someone catching a ball behind you" over the music and announcer.
  - Every important action "has its own distinct sound".
  - He played with his eyes closed and "was still able to time catches perfectly".
  - Late in a rally, "you have to start triggering your catch before your opponent even throws it".
  - Source: https://www.pcgamer.com/knockout-city-review
- The signature dodgeball "thwack" was recorded and then synthesised. https://gamerant.com/knockout-city-soundtrack-sound-design/

### 1.13 Other dodgeball and ball games

- **Dodgeball Academia (Pocket Trap).**
  - Counters are per character: some catch and hold, some reflect straight back, and one holds and releases as the ball gets
    close. https://progameguides.com/dodgeball-academia/how-to-catch-counter-in-dodgeball-academia/ (secondary)
  - A charged ball catches fire; charge-ups use "flashes of light" and screaming; "comic book interjections" pop up.
    https://www.pcgamer.com/dodgeball-academia-impressions
- **Lethal League Blaze (Team Reptile).**
  - The ball gains speed with every hit, and "The faster the ball is moving, the more damage it does".
  - In a fast exchange the screen flashes and **colours invert**.
  - Source: https://www.pcgamer.com/lethal-league-blaze-is-all-about-high-speed-murder-pong-and-absolutely-no-weak-shit
  - Speed scaling: the first smash doubles the ball's speed, then the gain shrinks with each smash (75%, 56%, 42% ... down to
    10%). https://gameplay.tips/guides/3271-lethal-league-blaze.html (secondary)

### 1.14 Mutant Football League (Digital Dreams): a counter-example

- "Many of the big hits feel like a whimper when paired up to somewhat low-key sound effects."
  https://www.destructoid.com/reviews/review-mutant-football-league/
- "the field is so busy that tracking your movement in crowded spaces can be hard."
  https://gameinformer.com/games/mutant_football_league/b/pc/archive/2017/11/03/game-informer-mutant-football-league-pc-review.aspx
- **[Inference]** Gore and spectacle did not make up for thin impact audio. And when everything is loud, nothing reads. The
  lesson for us: spend the budget on the sound of the contact, and keep the screen clear.

### 1.15 Cross-cutting craft sources (not sports, but they are where the numbers come from)

**Sakurai on hitstop (Famitsu column)**
- Both parties freeze "for the exact same amount of time".
- More damage gives a longer freeze; projectiles get less; electric attacks get more; there is a cap.
- He keeps hitstop short in Smash because **in a free-for-all a third player can move in and strike during the freeze**.
- The victim shakes: side to side on the ground, up and down in the air. The shake starts large and shrinks, and is scaled by
  camera distance.
- The attacker keeps moving very slightly. Hurtboxes stay still.
- The flinch pose blends in over 4 frames.
- Source: https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/

**Sakurai's video "8 hit-stop techniques"**
1. The victim shakes more.
2. Don't move the hitbox.
3. Shake along an axis that depends on the situation (ground or air).
4. Taper the shake.
5. Tune the duration.
6. Interpolate into the damage pose.
7. Keep the attacker moving a little.
8. Scale the shake by camera distance.

Source: https://nintendowire.com/news/2022/12/12/this-week-in-sakurai-12-5-12-11-fine-tuning-hit-stop-and-cheating-the-system/

**Smash hitlag formula (an exact number to anchor on)**
- Ultimate: frames = ⌊(0.65·damage + 6) × multipliers⌋, **capped at 30 frames**.
- A 15% move gives 15 frames; in Brawl the same move gave 10 frames.
- **Player-count multiplier:** 2 players 1.0, 6 players 0.775, 8 players 0.75. More players means a shorter freeze.
- Shielding gives 0.67×.
- Source: https://ssbwiki.com/Hitlag (secondary, data-mined)

**Vlambeer, "The Art of Screenshake"**
- 30 small tweaks, including screen shake "in the opposite direction of the player's gunfire".
  https://gamedeveloper.com/design/vlambeer-co-founder-shares-advice-on-building-better-action-games

**Anime impact frames**
- Ufotable inserts "a particularly contrasted frame at the moment of impact".
- Strikes are often 1 frame with "a brutal change of pose".
- The "camera is bumped in the direction of the strike".
- Colour coding gives "very clear signals about who is doing what and when".
- Source: https://jbsiraudin.github.io/blog/demon-slayer-visual-grammar
- Impact frames are "stylized shots, usually monochromatic", built on contrast, direction and expressionism.
  https://80.lv/articles/learn-how-to-add-accents-to-your-animations-with-impact-frames
- One Roblox example uses ColorCorrection plus a Highlight for a 2-frame impact frame.
  https://devforum.roblox.com/t/advanced-impact-frames/2468478 (community)

**Accessibility limits**
- WCAG 2.3.1: no more than **3 general or red flashes in any 1 s**. A flash is an opposing pair of luminance changes of 10% or
  more where the darker state is below 0.80, measured over an area larger than about 25% of a 10° field of view.
  https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html
- XAG 117: "Avoid the use of camera shake ... or provide an option to turn off these behaviors". Halo Infinite has 0–100%
  sliders for screen shake, radial blur, full-screen effects and speed lines.
  https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/117
- EA's crowd recordings are processed until "it sounds like 70,000 people are in a football stadium".
  https://www.ea.com/en-us/news/engineering-game-day-sounds-behind-ea-sports

---

## 2. Patterns across the games (with sources)

| Pattern | Evidence |
|---|---|
| **Strength scales with power, continuously** | Smash hitlag grows with damage and is capped (ssbwiki). RL's ping pitch follows ball speed (patch notes). The NHL sweetener layer is added only for X-Factor shots (SVG). FIFA haptics and zoom apply only to Power Shots (EA, gfinity). The 2K meter grows or shrinks with shot quality (2K22). |
| **A received hard ball reads through the receiver's body, not the camera** | FIFA 23 keeper arms are pushed by the ball, cosmetic only (EA). NHL 26 save animations can break out mid-save (EA). The Show's glove pops (Prima, Kotaku). |
| **Execution feedback goes to the actor, immediately and privately** | 2K "Simple" feedback appears on release; opponents can't see the meter (nba2klab, hoopsgamers). FIFA's green outline (EA). The Show's timing in words and colour (caniplaythat). |
| **Feedback must not leak information** | Ambush never reveals the pitch (Operation Sports). The 2K meter is hidden online. FIFA's Power Shot zoom *costs* the shooter view, and the game offers a toggle (gfinity, EA). |
| **Every key action has its own sound, and the mix makes room for it** | Knockout City playable with eyes closed (PC Gamer). RL HDR turns crowd and ambience down (Psyonix). FIFA crowd dynamics need troughs to have peaks (Macpherson). |
| **Online: predict your own touch, confirm everyone else's** | Knockout City rollback (Velan). 2K25 meter latency compensation (nba2klab). FC Reaction Time Calibration (EA). |
| **Spectacle stays in real time, or slows only the local view** | Tsubasa producer: real time, not a still screen. Inazuma time slows near goal (Level-5). Strikers slows the surroundings for a Hyper Strike (mariowiki). In multiplayer, Sakurai shortens hitstop. |
| **Rallies escalate** | Knockout City Overcharge (Push Square). Lethal League speed doubling (gameplay.tips). FIFA crowd troughs and peaks. |
| **Timing grades can backfire** | FC 26 removed Timed Finishing for balance and inconsistency (EA). "Perfect-perfect outs" frustrate players (Operation Sports). |
| **Weak audio sinks big hits** | Mutant Football League (Destructoid). |

---

## 3. Mapping to our four contacts

Notes for the table:
- "Now" means our current Config value.
- "Start" means my proposed starting point. Each proposal is labelled **[Proposal]** and gives its anchor.
- p = spike or serve power from 0 to 1. v_in = incoming ball speed.
- Hit-stop stays **cosmetic, body-only and per-client**, as it is now (Config `HitStop`): ball, sim and hitboxes keep running.
  Sakurai's multiplayer warning and Smash's player-count multiplier both support this.

### 3.1 Summary table

| | **Spike** (powerful attack) | **Receive / dig** (absorb a hard ball) | **Block** (stop it at the net) | **Set** (precise soft touch) |
|---|---|---|---|---|
| Closest analogues | FIFA/FC Power Shot; NHL X-Factor slapshot; Strikers Hyper Strike; Lethal League smash; Tsubasa Shot Move | FIFA keeper reflex save (arms pushed by the ball); The Show glove pop; Knockout City catch; NHL desperation save | NBA 2K block; Tsubasa automatic Block Move; NHL leg block; RL crossbar ping (stopped at the frame) | NBA 2K assist and pass timing; The Show "on the money" throw; golf direction and distance readout; TopSpin minimalist meter |
| **Animation** | Wind-up that shows charge (FIFA: power costs wind-up time), contact pose, follow-through. **[Proposal]** keep the "instant" spike (human pick), and sell power with the arm-whip speed and the landing (already built). | Body recoil driven by v_in, like FIFA 23's cosmetic arm push. **[Proposal]** T-198 as planned: 0 below 50, full at ≥90 studs/s; shoulders +30° back, trunk −10°, peak ~0.06 s, recovered by 0.3 s. | Press, then hands snap back on a stuff (2K: authentic block animations). **[Proposal]** T-186's 40% harder press plus recoil (0.22 s). The spiker also reacts on a stuff, since Sakurai freezes both parties. | A quiet, exact pose. FC 26: "minimal wind-up" for responsiveness. **[Proposal]** T-185 extend key at 0.06 s; no recoil; a follow-through that points along the set. |
| **Hit-stop (body only)** | Smash: longer with more damage, capped. **Now** 3 frames at 60 fps. **[Proposal]** `round(2 + 4p)` frames, i.e. 2→6 frames (33–100 ms). That is well under Smash's ~15 frames for a medium hit, because Smash cuts hitlag as player count rises (0.775 at 6 players) and Sakurai cuts it for the third-player risk. | **[Proposal]** 0 frames on a soft receive. Give a hard dig 2 frames, and only when v_in ≥ the hard threshold, because an absorb should read as a soft catch (inference from the FIFA and The Show glove-pop framing). | **Now** BlockPress holds 3 frames. **[Proposal]** soft touch 2, stuff 5, and freeze **both** the blocker's body and the spiker's body the same number of frames (Sakurai: "both parties ... same amount of time"). | 0 frames. A freeze on a soft touch reads as a stall. **[Inference]** from Sakurai: hitstop scales with damage. |
| **VFX** | Trail and burst scale with p. **[Proposal]** a burst ring only at p ≥ 0.7, matching NHL and FIFA, which add effects only to the power tier. A 1-frame monochrome impact frame only on a technique spike, with WCAG ≤3 flashes/s and a toggle. Lethal League inverts colours in fast exchanges. | A puff that spreads **sideways** off the forearms, not a burst out of the ball. **[Proposal]** puff size × (v_in / hard speed), capped at the spike puff. | A flat shockwave in the net plane at the hands. **[Proposal]** stuff only; size 1.5× the spike puff; 0.15 s. | **[Proposal]** no burst. On a PERFECT set, a small ring or glint on the ball, private to the setter (FIFA's green outline). |
| **Camera** (own touch only; toggle) | **Now** kick 1.2° pitch / 0.5° roll × charge, 0.12 s; trauma 0.2 + 0.25p; FOV +2°·p (max 3°, 0.04 s out / 0.18 s back). Fine as is; FIFA also zooms on power but gives a toggle, and the zoom costs view. **[Proposal]** never zoom *in*. FOV only widens and lasts under 0.25 s, so the court stays readable. | **Now** trauma 0.1 soft → 0.3 hard. Keep it. **[Proposal]** add a 0.5° pitch kick *backward* (toward the receiver) on hard digs: "bumped in the direction of the strike" (Demon Slayer article). | **Now** trauma 0.15 touch / 0.35 stuff. **[Proposal]** a stuff kick of 0.8° pitch, pushed back toward the blocker's own court. | **Now** none. Keep none. |
| **Audio** | Layers: body thump + crack transient + a **sweetener only at high p**, like NHL's sweetener for X-Factor shots. Volume and brightness rise with p. Crowd "ooh" gated by intensity (Macpherson). **[Proposal]** sweetener above p 0.7; volume 0.6 + 0.4p; ±3% random pitch so repeats don't sound identical (inference). | A "thwacky, meaty" absorb, like The Show's glove pops: a muffled low thump, louder with v_in. **[Proposal]** volume 0.45 → 0.8 over the soft-to-hard range; pitch 1.0 → 0.9 (deeper when harder); a crowd "ahh" on a hard dig. | Slam plus a crowd roar on a stuff. Sound on the net tape or antenna = RL's speed-pitched "ping". **[Proposal]** a stuff layer with volume 0.9; tape ping pitch 0.8 → 1.3 with ball speed (RL). | A short, high, clean "tock". **Now** Set 1.15 pitch, 0.5 volume, plus a grade blip at 1.6 for PERFECT. Keep it. No crowd reaction for the set itself; the crowd reacts to the *attack* it leads to. |
| **UI** | **Now** timing grade text under the centre (PERFECT green, GOOD white, EARLY/LATE amber), 0.8 s, sent to the toucher only. Keep it. **[Proposal]** never show spike power to opponents as a number. | Same grade callout. **[Proposal]** add SMB's "focal ring" as an optional assist: a ring on the ball that shrinks as it reaches the receive slab. | Blocks fire automatically, so there is no grade. **[Proposal]** a ground flash under the blocker's feet on a well-timed block, private, like 2K26's rebound flash. Optional. | Grade callout. **[Proposal]** a two-axis readout (direction / tempo) in drills only, like golf's post-shot feedback. |
| **Soft vs hard** | Soft spike or feint: no burst, no sweetener, 2 frames, trauma 0.15 (now). Hard: everything. | Soft receive: no freeze, small puff, trauma 0.1. Hard dig: recoil, 2 frames, trauma 0.3, crowd. | Soft touch (ball stays live): small. Stuff (ball goes back down): the full package. | Always soft. The "power" here is precision. |

### 3.2 Numbers I can anchor exactly (and how)

| Value | Source fact | Our use |
|---|---|---|
| Hitlag grows linearly with damage and is capped | Ultimate: (0.65d + 6) frames, cap 30 (https://ssbwiki.com/Hitlag) | Linear in p, with a low cap: 6 frames for us, because 12 players act at once |
| More players means shorter hitlag | Player-count multiplier ×0.775 at 6 players, ×0.75 at 8 (https://ssbwiki.com/Hitlag) | Supports a ~25% cut from 1v1 values in 6v6 |
| Shake tapers and follows the situation | Large then small; horizontal on the ground, vertical in the air (Sakurai, sourcegaming) | Our trauma² × noise decays at ≥3/s (Config `CameraFeel.Shake.Decay`) |
| Flash limit | ≤3 flashes/s (WCAG 2.3.1) | Impact frames: at most one per contact, and impact frames globally at least 0.34 s apart |
| Shake must be optional | XAG 117; RL Camera Shake toggle; FC Power Shot Zoom toggle | We already have the CameraKick setting; add a 0–100% "Screen effects" slider (Halo Infinite model) |
| Hiding the meter rewards skill | 2K24: meter off gives a green window +20% (hoopsgamers) | **[Proposal]** do not copy this. Our grade is informational. It is noted as an option only. |

---

## 4. Readability and not revealing information early

1. **Celebrate the outcome only after it is decided.** RL goal explosions play after the goal; NHL and FIFA crowds react to events
   (sources above). **[Proposal]** "kill" effects (crowd roar, floor shockwave) fire on the server-confirmed floor touch, never
   at spike contact. Contact effects describe the contact only.
2. **Grades are private.** Opponents can't see the 2K meter online (hoopsgamers), and The Show's ambush hides the pitch (Operation
   Sports). Our T-165 grade is already sent to the toucher only; keep it that way.
3. **Telegraph the threat, not the answer.** Knockout City shows the defender *that* they are targeted and from which direction,
   but a pump fake can still bait them, and a catch animation, once started, cannot be cancelled (GameSpot). **[Inference]**
   Show the spiker's charge in their pose (fair to read), but give the feint the same wind-up, so a blocker can't tell the two
   apart until contact. This already holds: Feint shares the SpikeCharge hold (our_build.md §1a).
4. **Never take the court away from the player.** FIFA's Power Shot zoom narrows the view and needed a toggle (gfinity). Mutant
   Football League's busy field hurt tracking (Game Informer). **[Proposal]** FOV changes only widen; impact frames last 1 frame
   and only on rare techniques; cut-ins never cover the ball or the court centre.
5. **Spectacle goes local or happens after the play.** Tsubasa runs super shots in real time (producer). Strikers and Inazuma slow
   time, but those are not 12-player live games. **[Inference]** In online 6v6 we cannot pause the world. A technique cut-in
   should be a ≤0.35 s overlay at the screen edge for the user only, and the full version belongs in replays.

## 5. Accessibility checklist (from the sources)

- Camera shake / kick on/off, and ideally a 0–100% slider (RL; XAG 117; Halo Infinite via XAG).
- FOV punch and zoom toggle (FC Power Shot Zoom).
- An impact-frame / flash toggle, with WCAG 2.3.1 compliance always on.
- Timing feedback in **words plus colour**, never colour alone (The Show uses words; FC has colourblind filters and a High Contrast
  ball).
- A high-contrast ball colour option (FC 26 High Contrast Mode includes the ball).
- Separate volume sliders for effects, crowd, announcer and UI (SMB4; FC 26).
- An optional timing assist ring (SMB4 Reticle Focal Point) and difficulty assists (FC Save Assistance; SMB Ego).
- Input-delay calibration (FC Reaction Time Calibration). **[Inference]** For us this is a client-side offset applied only to the
  *grade display*, never to authority.
- Distinct sounds per action, so play works by ear (Knockout City, PC Gamer).

---

## 6. Top techniques for a fast online volleyball game (ranked)

Ranked by how much feel they add per unit of cost and risk, for a Roblox 6v6 with server authority and client prediction. "Cost"
means dev effort. "Risk" means gameplay, readability, network or accessibility risk.

1. **Layered contact audio that scales with power and incoming speed.** Thump, plus transient, plus a power-tier sweetener; deeper
   absorb sounds; a speed-pitched tape and antenna ping. The mix ducks the crowd under contact sounds.
   - Evidence: NHL sweetener; RL ping pitch and HDR mix; The Show glove pops; Mutant Football League's weak audio as the failure case.
   - Cost: **low** (Config `Feedback.Kinds` already exists; the game-sfx skill can make placeholders).
   - Risk: **low**. Watch for masking: keep each kind distinct so play works by ear (Knockout City).
2. **Show your own touch on prediction; show other players' touches from the server echo.** Knockout City's model. Our R-146
   dedupe and the T-165 echo grade already follow it.
   - Cost: **done or low**.
   - Risk: a mispredicted thump. Mitigation: no grade until the echo (already the case).
3. **Receiver and blocker body reaction driven by ball speed** (cosmetic recoil and push-back). FIFA 23 arm push; NHL save
   animations that break out mid-save; T-198 and T-186 are planned.
   - Cost: **medium** (poses plus layers).
   - Risk: low, provided the hitboxes don't move (Sakurai: don't move the hurtbox).
4. **Private timing grade, words plus colour, kept small in effect.** 2K Simple feedback; The Show words and colour; the FC
   Timed Finishing removal is the warning.
   - Cost: **done** (T-165, T-187).
   - Risk: **medium design risk** if a grade ever gives a big outcome bonus. Keep it near-cosmetic.
5. **Body-only hit-stop scaled by power, and freeze both parties on a stuff block.** Sakurai; Smash formula and its player-count
   multiplier.
   - Cost: **low** (HitStop exists; add a p-scale and a second body).
   - Risk: low. It must never touch the ball or sim, and must stay ≤ about 6 frames.
6. **Power-tiered VFX and camera, with toggles.** A burst ring only at p ≥ 0.7; trauma and FOV as now; a directional kick on
   hard digs and stuffs. FIFA and NHL tier their effects; XAG 117; RL and FC toggles.
   - Cost: **low to medium** (math exists; T-189 wiring).
   - Risk: motion sickness, covered by the slider.
7. **Rally escalation in feedback, not physics.** Crowd intensity and the size of feedback grow with rally length or average
   ball speed, so the 8th touch sounds bigger than the 1st. Knockout City Overcharge; Lethal League; Macpherson's troughs and peaks.
   - Cost: **medium** (a rally-intensity value on the client, plus crowd layers).
   - Risk: low. **[Inference]** Keep physics untouched; GDD numbers stay human-tuned.
8. **Near-miss and event cues.** Tape and antenna ping, a "so close" crowd "ohh" on a ball that lands just out, and a let-cord
   sound. RL crossbar ping ("So close!"); FIFA 23 near-miss reactions.
   - Cost: **low**.
   - Risk: low.
9. **Monochrome impact frame (1–2 frames) for technique spikes and technique blocks only.** Ufotable / Demon Slayer article;
   Lethal League's colour invert; a Roblox ColorCorrection recipe.
   - Cost: **low** (ColorCorrection plus Highlight).
   - Risk: **medium to high** for photosensitivity and readability. Needs a WCAG rate limit, an off toggle, and should never
     happen on ordinary contacts.
10. **Technique cut-in (anime face panel), local and non-blocking, ≤0.35 s, at the edge of the screen.** Strikers' three-frame
    face cut-in; the Tsubasa producer's real-time rule; Inazuma's "special should feel special".
    - Cost: **medium to high** (art per technique; must not copy SPIKED art or names).
    - Risk: **high** in a live 6v6. Anything that covers the ball breaks play. Better suited to replays and the end-of-point
      highlight.
11. **Post-touch analysis readout** (direction / tempo / power) in drills and replays. The Show Swing Analysis; PGA's two-axis
    feedback.
    - Cost: medium.
    - Risk: none in matches if it stays in drills.
12. **Slow-mo** (Showtime, Inazuma's "time slows near goal"): **do not use in online matches**, since you cannot slow a shared
    simulation for 12 players [Inference]. Use it only in single-player drills or replays.

### Open questions for the Architect (proposed answers in brackets)

- Should a stuff block freeze the *spiker's* body as well as the blocker's? [Yes, the same number of frames, per Sakurai. Both are
  cosmetic.]
- Should the hard-dig threshold for feedback reuse `Feedback.Tiers.Incoming.HardSpeed`? [Yes, one threshold for audio, trauma,
  recoil and hit-stop.]
- Do we want a "rally intensity" value for the crowd and feedback size? [Yes, client-side only, from touch count and ball speed.
  It never feeds gameplay.]
