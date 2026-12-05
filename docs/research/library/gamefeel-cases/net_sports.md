# Net and ball-volley games: how each contact is made to feel impactful

Research for Project NET (Roblox, anime-style volleyball, SPIKED-like mechanics, no copied assets).
Date: 2026-12-05. Focus: spike/attack, receive (forearm pass, dig, dive), block, set/pass.

## How to read this file

Evidence tags on every claim:

- **[S-A]**: primary source fetched this session: developer interview, developer post, official site or patch notes, or a formula
  wiki that documents data-mined values. Strongest.
- **[S-B]**: secondary source fetched this session: review, guide, fan wiki, forum post by a player. Usable, but it can be wrong.
- **[I]**: my inference from the cited sources. Not a fact about the game.
- **[K]**: my background knowledge, *not* verified this session. Treat as a lead to check, not as evidence.
- **GAP**: I searched and found nothing solid.

Method and limits (be aware before relying on this):

- I could not watch videos, so I did **no frame-by-frame counting myself**. Every frame number below comes from a developer, a
  data-mined wiki or a reviewer. Where no number exists I say so.
- Two key wikis were unreachable: the Lethal League system page on Mizuumi / wiki.gbl.gg is behind bot protection (Anubis), and
  the Lethal League fandom patch list errored. So the **exact Lethal League hitpause formula was not found**. What is known is below.
- Most coverage of Haikyu!! FLY HIGH, SPIKED and Volleyball Legends is guides and reviews, not developer talks. None of the
  three studios has published a feel breakdown that I could find.
- Earlier in-house research covers general game feel (Sakurai, Vlambeer, *Juice It or Lose It*, Overwatch audio, haptics,
  photosensitivity): see the files in `scratchpad/gamefeel/` (`G-impact-vfx.md`, `G-camera-audio-haptics.md`,
  `G-responsiveness.md`). This file adds the net- and ball-game evidence and does not repeat those in full.

---

## 1. Per-game sections

### 1.1 Lethal League and Lethal League Blaze (Team Reptile): the reference for "freeze scales with ball speed"

The game is a 2D ball-hitting fighter. The ball speeds up with every hit, and the pause after each hit grows with the speed.

**Hit-stop ("hitpause" / "hitlag"), the core technique**

- The developer added hitpause "without a thought to the prototype", and when the ball sped up "it made sense to increase this
  pause along with it". Because speed grows exponentially, "you would be hanging there for multiple seconds", and "This upped
  the hype by a ton so it felt like it was the right direction." [S-A, developer, [Game Developer](https://www.gamedeveloper.com/design/developing-the-stylish-indie-hit-fighting-game-i-lethal-league-blaze-i-)]
- Scaling (player guide): "The slower the ball, the shorter the hitlag. The faster the ball, the longer the hitlag." At high
  speeds it becomes roughly constant. Slow balls still have some hitlag. [S-B, [0re0's guide, Steam](https://steamcommunity.com/sharedfiles/filedetails/?id=470545280)]
- At extreme speeds (30,000) "the ball will take several seconds to actually launch after being hit", per a player answer. The
  same thread quotes the developer YinYin on the bunt as the parry. [S-B, [Steam thread](https://steamcommunity.com/app/261180/discussions/0/35222218634888068/)]
- **Who freezes:** in Lethal League the *ball itself* waits in place (gameplay freeze, the same for every player). The ball is
  invulnerable during the pause, and hitting it then makes a parry or a clash. [S-B, [slickaria blog](https://slickaria.blog/2020/08/24/the-most-interesting-thing-about-lethal-league-blaze-making-yomi-easy/); [Steam thread](https://steamcommunity.com/app/261180/discussions/0/35222218634888068/)]
- **The hitter still has agency during the freeze.** For neutral hits, "hold a direction during hitlag to aim. The last
  direction pressed during hitlag is used." [S-B, [0re0's guide](https://steamcommunity.com/sharedfiles/filedetails/?id=470545280)]
- **Ways to shorten it:** a fully charged swing doubles the speed *and shortens the delay before launch*. Neutral hits and
  charged neutral hits reduce hitlag; smashes don't. Hitting a bunted ball reduces it. [S-B, [TV Tropes](https://tvtropes.org/pmwiki/pmwiki.php/VideoGame/LethalLeague); [0re0's guide](https://steamcommunity.com/sharedfiles/filedetails/?id=470545280)]
  A developer post confirms that faster balls take longer to release and that a bunted ball's release time is "drastically
  shorter". [S-B citing developer, [Steam thread](https://steamcommunity.com/app/553310/discussions/0/1736594593601848834/)]
- **Speed scaling numbers (Blaze):** a smash or charged hit about doubles the speed. Each further smash by the same player
  gains 25 % less, compounding (100, 75, 56, 42, 31, 23, 17, 13, then 10 % floor). Example: speed 16 → 28, not 32. A spike
  (down aerial) or losing control resets the modifier. [S-B, [Steam guide](https://steamcommunity.com/sharedfiles/filedetails/?id=1549779970); [gameplay.tips](https://gameplay.tips/guides/3271-lethal-league-blaze.html)]
  The developer corrected a player: "The spike does not double ball speed, but it resets the diminishing returns". [S-B citing developer, [Steam thread](https://steamcommunity.com/app/553310/discussions/0/1736594593601848834/)]
- **Exact formula: GAP.** The frame formula for hitpause versus speed was not found (wiki blocked). A fan remake added a "Ball
  Timer Display" for time until the ball moves again, which suggests the timer matters to players. [S-B, [fan devlog](https://itsybitsy-yt.itch.io/fake-lethal-league/devlog/427149/version-12)]

**Readability during the freeze**

- The HUD's boombox bars show when the hitstop will end. [S-B, [TV Tropes](https://tvtropes.org/pmwiki/pmwiki.php/VideoGame/LethalLeague); [0re0](https://steamcommunity.com/sharedfiles/filedetails/?id=470545280)]
- The ball turns blue during its grab window, and a meter at the bottom shows the hit window. At high speed the ball itself
  can be hard to see. [S-B, [slickaria](https://slickaria.blog/2020/08/24/the-most-interesting-thing-about-lethal-league-blaze-making-yomi-easy/)]

**VFX, camera, sound**

- At high speeds the stage colours invert *while the ball regains momentum* (during the pause). Near 1,000,000 mph the stage
  blacks out, leaving only the players and the ball. [S-B, [TV Tropes](https://tvtropes.org/pmwiki/pmwiki.php/VideoGame/LethalLeague)]
  Reviewers describe "the screen is flashing and colors are inverted like you've just punched a hole in reality". [S-B, [PC Gamer](https://www.pcgamer.com/lethal-league-blaze-is-all-about-high-speed-murder-pong-and-absolutely-no-weak-shit)]
- The colour-inverting "eclipse" got a tournament crowd screaming the first time it was shown. [S-B, [GamesRadar](https://www.gamesradar.com/how-lethal-league-blaze-became-the-futures-best-ball-game)]
- Sound: "resounding BINK! of an aluminum bat", plus "thundering sonic booms as the ball breaks through the sound barrier" at
  high speed. [S-B, [GamesRadar](https://www.gamesradar.com/how-lethal-league-blaze-became-the-futures-best-ball-game)]
- Camera: the team "tried a few camera movements" and found "it didn't take much to look dope". The K.O. camera turns the
  background into "a big red canvas". [S-A, [Game Developer](https://www.gamedeveloper.com/design/developing-the-stylish-indie-hit-fighting-game-i-lethal-league-blaze-i-)]
  Dramatic camera angles fire when a particularly powerful attack lands. [S-B, [TV Tropes](https://tvtropes.org/pmwiki/pmwiki.php/VideoGame/LethalLeague)]
- Animation: they "switched to limited animation instead of 60fps full animation for the characters for better readability",
  and "almost all animation frames are handpicked poses". [S-A, [Game Developer](https://www.gamedeveloper.com/design/developing-the-stylish-indie-hit-fighting-game-i-lethal-league-blaze-i-)]
- Effects were hand-drawn in Adobe Animate in a "traditional japanese effects" style. Particles are used only for the
  background eclipse. [S-A, artist post, [RealtimeVFX](https://realtimevfx.com/t/lethal-league-blaze-2d-fx/6304)]

**Power shown before contact (forbidden for us):** charging a swing is visible as a held animation, and the charged swing changes
the outcome. [I from the charge mechanics in [TV Tropes](https://tvtropes.org/pmwiki/pmwiki.php/VideoGame/LethalLeague)] The
hitpause itself reveals the ball's speed only *after* contact, which is allowed under our rule.

**Accessibility:** no assessment found ([Family Gaming Database](https://www.familygamingdatabase.com/accessibility/Lethal+League+Blaze)
lists 0 features). Full-screen colour inversion is a photosensitivity risk under XAG 118 if repeated (≥ 10 % luminance change,
> 3 per second, ≥ 20 % of the screen). [S-A, [XAG 118](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/118)] [I: rallies at high speed can produce several inversions close together.]

**Takeaways for us [I]:** (1) Scaling the pause with power is the single most praised feel device in this genre. (2) Their
freeze is *gameplay*, the same on every client, in a 1v1 to 4-player game. On Roblox with server-authoritative ball physics, a
gameplay freeze of the ball adds delay to every spike for everyone. We should keep the ball running and freeze *bodies* only,
as our Config already does. (3) Show the *remaining* pause or the speed tier on the ball so the receiver can read it.

### 1.2 Super Smash Bros. and Sakurai's hit-stop rules (not a net game: the numeric anchor for scaling)

- Ultimate's formula: hitlag = ⌊(d × 0.65 + 6) × h × e × s⌋ × p × c frames, capped at **30 frames**. Melee: ⌊d/3 + 3⌋, cap 20.
  Electric hits × 1.5. A player-count factor shrinks long hitlag in free-for-alls (6 players → 0.775). [S-A data-mined, [SmashWiki](https://ssbwiki.com/Hitlag)]
- Who freezes: the attacker freezes on the frame the hit lands. The victim freezes in the first flinch frame and visibly
  shakes. Other objects, including particle effects, keep running. [S-A, [SmashWiki](https://ssbwiki.com/Hitlag)]
- Sakurai: "the more damage an attack inflicts, the longer the hitstop period", with a hard cap. Both fighters freeze for the
  same time. The attacker also vibrates slightly and drifts at a tiny speed, "like slow motion". He holds hitstop back because a
  frozen pair invites a third player to strike. [S-A, [Source Gaming translation of Famitsu column](https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/)]
- Sakurai's 8 enhancements: shake the victim more strongly, keep the hitbox in place, shake horizontally on the ground and
  vertically in the air, decay the shake, control the length, blend in-betweens into the damage pose, let the attacker move
  slightly, vary the shake with camera distance. [S-B summary, [Nintendo Wire](https://nintendowire.com/news/2022/12/12/this-week-in-sakurai-12-5-12-11-fine-tuning-hit-stop-and-cheating-the-system/)]
- Other references: Street Fighter V uses 8 / 12 / 15 frames for light / medium / heavy; Bayonetta's Witch Time slows about
  0.25 s. [S-B, designer thread by Jason de Heras, [Thread Reader](https://threadreaderapp.com/scrolly/1385104062157254660)]

**Takeaway [I]:** Smash's 6 + 0.65 × damage with a cap, and its *shrink factor for crowds*, map directly onto spike power and 6v6.
Fighting-game lengths (8 to 30 frames) are too long for a sport where the ball keeps moving; see §4.

### 1.3 Mario Tennis Aces (2018) and Mario Tennis Fever (2026), Camelot / Nintendo

**Attack shots (Zone Shot, Special Shot, charge shots)**

- Charge: holding the shot button before contact raises power, and a **Max Charge pushes the opponent back** (the receiver's body
  reacts). Charging also earns energy. [S-B, [Super Mario Wiki](https://www.mariowiki.com/Mario_Tennis_Aces)]
- Zone Shot: the player aims in first person, and "While aiming, movement of all characters and objects is stopped." Zone Shots
  "darken the screen and cause red confetti effects to appear across the screen", fading after the return or bounce. [S-B, [Super Mario Wiki: Zone Shot](https://mariowiki.com/Zone_Shot)]
- Special Shot: "a short animation which shows how the character is going to perform the shot", then first-person aiming. It can
  break a racket in one hit. Each character's special has its own trail colours (e.g. Mario: "Red and magenta with spiral
  trails"). [S-B, [Super Mario Wiki: Special Shot](https://www.mariowiki.com/Special_Shot_(Mario_Tennis_Aces))]
- Chance Shots: coloured court areas map to shot types and trails: red = flaming topspin, blue = sparkling blue slice trail,
  purple = star smash, yellow = lob, grey = drop. [S-B, [Super Mario Wiki: Chance Shot](https://mariowiki.com/Chance_Shot)]
- Fever (2026): a Fever Shot makes time "briefly slow down so the shot can be aimed". Shot-type Fever Shots act at the first
  bounce and can be countered by returning before the bounce. [S-B, [Super Mario Wiki: Fever Shot](https://www.mariowiki.com/Fever_Shot)]
  The Fire Racket turns the ball into a fireball that leaves embers on the court. A cactus obstacle can block the view. [S-B, [Engadget](https://www.engadget.com/gaming/nintendo/mario-tennis-fever-preview-a-racket-smashing-blast-140000408.html)]

**Receive / block of a power shot**

- A correctly timed block saves the racket and earns energy. A mistimed block on a Zone Shot costs a third of the racket; three
  break it. [S-B, [Super Mario Wiki](https://www.mariowiki.com/Mario_Tennis_Aces); [HyperX guide](https://blog.hyperx.com/article/5884/how-to-block-zone-and-special-shots-in-mario-tennis-aces)]
- **Receiver timing cue:** against a Special Shot, "the glowing light" reaching your character marks when to strike. Zone Speed
  (a player-held slow motion that costs energy) makes the timing easier. [S-B, [HyperX](https://blog.hyperx.com/article/5884/how-to-block-zone-and-special-shots-in-mario-tennis-aces); [Super Mario Wiki: Zone Speed](https://mariowiki.com/Zone_Speed)]
- Trick Shots: correct timing raises energy "significantly"; wrong timing can lower it. [S-B, [Super Mario Wiki](https://www.mariowiki.com/Trick_Shot)]

**Developer statements (Famitsu, 2018)** [S-A, [Famitsu](https://www.famitsu.com/news/201806/28160050.html), translated]

- Presentation must make clear "who is doing what" and "how impressive it was to return the shot" (誰が何をやっているのかや、
  ショットをうまく返したスゴさがわかりやすく伝わるような表現).
- The racket damage gauge "appears near the character only at the moment damage is taken" (ダメージを受けた瞬間だけ近くに表示される),
  a balance of visibility and clutter.
- HD rumble was built from the frequencies of real racket hits recorded by Nintendo's tennis club. Players can feel "the
  difference between a clean hit and a mistimed one" through vibration.
- Racket break was made "strong enough to create bluffing and risk-taking" (そんな駆け引きが生じるくらい強烈なものにしたかった).

**Power shown before contact (forbidden for us):** Zone Shots need the player on a rotating star point that turns turquoise, and
the world freezes while they aim. The opponent sees it coming. [S-B, [Super Mario Wiki](https://mariowiki.com/Zone_Shot)]
Special Shots play an announce animation first. [S-B, [Super Mario Wiki](https://www.mariowiki.com/Special_Shot_(Mario_Tennis_Aces))]
These are deliberate telegraphs, the opposite of our rule.

**Accessibility:** simple-rules mode without the special shots; a toggle for gyro aiming; handedness; mutable commentary; audio
cues for visual events; per the database notes, a larger ball option. [S-B, [Super Mario Wiki](https://www.mariowiki.com/Mario_Tennis_Aces); [Family Gaming Database](https://www.familygamingdatabase.com/accessibility/Mario+Tennis+Aces)]

### 1.4 TopSpin 2K25 (Hangar 13 / 2K, 2024)

- Timing meter: release inside the green zone for a perfect shot; too early or too late risks the net or out. "minimalist design
  for maximum readability". [S-A, [2K Centre Court Report](https://2k.com/games/topspin-2k/topspin-2k25/centre-court-report/gameplay/)]
- After each shot an indicator labels it **perfect, good, too soon or too late**. This makes mishits understandable, "so the timing
  window doesn't feel unfair". [S-B, [Shacknews](https://shacknews.com/article/139582/topspin-2k25-review-top-spin); [Tom's Guide](https://www.tomsguide.com/gaming/topspin-2k25-review)]
- **Incoming power makes the receive harder:** the meter line moves faster on difficult returns, when chasing the ball, or after
  a powerful hit. [S-B, [Shacknews](https://shacknews.com/article/139582/topspin-2k25-review-top-spin)]
- Low stats can still cause a miss with good timing. [S-B, [Shacknews](https://shacknews.com/article/139582/topspin-2k25-review-top-spin)]
- Haptics, sound of a perfect shot, camera: GAP in the sources read.

**Takeaway [I]:** the post-shot grade is what makes a strict window feel fair. The incoming ball's power shows up as a harder
receive, not as a pre-contact tell.

### 1.5 Windjammers 2 (Dotemu, 2022)

- Super charging starts automatically when you stand under the landing reticle after a toss or lob. Charge time differs per
  character. A perfect toss lands right on the player and charges at once. [S-B, [Windjammers France wiki](https://sites.google.com/view/windjammersfrance/wiki/wiki-en/the-basics)]
- Timed contact: a Slap Shot pressed just before the disc arrives is weak if early and "supersonic" on time. The supersonic window
  **widens when you are behind on points**. Supersonic shots leave a distinctive trail. [S-B, [Windjammers France wiki](https://sites.google.com/view/windjammersfrance/wiki/wj2-buttons-and-moves); [basics](https://sites.google.com/view/windjammersfrance/wiki/wiki-en/the-basics)]
- Holding the disc longer makes the throw slower. [S-B, [basics](https://sites.google.com/view/windjammersfrance/wiki/wiki-en/the-basics)]
- The ground reticle for a lob is visible to both players. [S-B, [basics](https://sites.google.com/view/windjammersfrance/wiki/wiki-en/the-basics); [Shacknews](https://shacknews.com/article/128449/how-to-do-a-charged-shot-windjammers-2)]
- Developers: they copied the original's disc speed and "every movement, every disc direction, every angle", including
  "micro-features that change a lot of the game". The art is "fully hand drawn with traditional animation". [S-A, [Siliconera](https://www.siliconera.com/windjammers-2-interview-dotemus-stephane-perez-on-making-a-faithful-sequel/); [Siliconera](https://www.siliconera.com/dotemu-talk-about-the-challenges-of-making-a-sequel-to-a-cult-classic-with-windjammers-2/)]
  Target 1080p at 60 fps. [S-A, [GamingBolt](https://gamingbolt.com/windjammer-2-interview-characters-courts-and-more)]
- Hit-stop, flash, camera, sound: GAP (no source with details).

**Power shown before contact (forbidden for us):** the charging stance under the reticle shows a super is coming. [S-B, [basics](https://sites.google.com/view/windjammersfrance/wiki/wiki-en/the-basics)]

### 1.6 Nintendo Switch Sports: Volleyball (Nintendo, 2022)

- A **"Nice"** text appears when a serve, bump, block or spike is hit at the right moment. Blue arrows on your side show when you
  can move to receive, bump or block. [S-B, [Samurai Gamers](https://samurai-gamers.com/nintendo-switch-sports/volleyball-guide/)]
- Action instructions appear at the top of the screen, so players only have to time the move. Early spikes are weak; late ones
  miss. Jumping before the set gives a quick spike. [S-B, [GGRecon](https://www.ggrecon.com/guides/nintendo-switch-sports-volleyball-tips/)]
- Bump, set and spike "with perfect timing" build toward a stronger final spike (a quality chain). [S-A, [Nintendo official page](https://www.nintendo.com/sg/switch/as8s/volleyball/)]
- A "Nice" bump is the quality needed for a strong bump-set-spike sequence; a weaker bump denies that combo. A dive gives a few
  extra inches of reach but a weaker bump. [S-B, [GameSpot](https://gamespot.com/articles/everyone-is-playing-switch-sports-volleyball-wrong-and-i-hate-it/1100-6503080/)]
- Developers: the volleyball programmer was an experienced player, and the original bump asked players to keep their hands
  still, like the real sport. In tests "everyone swung up their hands", so they changed detection to accept the swing. There is a
  "trade-off between aiming for accurate detection and satisfactory response". [S-A, [Ask the Developer](https://www.nintendo.com/sg/interview/as8s/02.html)]
  "Motion controls feel good because your actions are immediately reflected on the screen." [S-A, [Ask the Developer part 4](https://nintendo.com/sg/interview/as8s/04.html)]

**Takeaway [I]:** match the input to what newcomers expect the action to feel like, and respond immediately, even at some cost in
precision.

### 1.7 Beach Spikers (Sega AM2, arcade 2001 / GameCube 2002)

- **Quality chain:** spike strength depends on the bump. A poor bump fills the spike meter only about a third; a perfectly placed
  bump allows a full-strength spike. [S-B, [GameSpot hands-on](https://www.gamespot.com/articles/hands-onbeach-spikers/1100-2875014/)]
  "Determined by how successfully you've set up the return and toss." [S-B, [Nintendo World Report](https://www.nintendoworldreport.com/review/3938/beach-spikers-gamecube)]
- **Receive animation shows quality:** stand in the centre of the landing circle for a perfect pass. Arrive late and the player
  makes a full dig or "a desperate one-armed reach", which weakens the next touch. [S-B, [GameSpot hands-on](https://www.gamespot.com/articles/hands-onbeach-spikers/1100-2875014/)]
- A circle on the court shows where the ball will land. Blocking needs "pretty precise" timing. Sand deforms under the feet.
  [S-B, [GameSpot hands-on](https://www.gamespot.com/articles/hands-onbeach-spikers/1100-2875014/)]
- Moves are charged by holding; the move fires on release. [S-B, [Wikipedia](https://en.wikipedia.org/wiki/Beach_Spikers)]
- **Criticisms to avoid:** strong spikes and blocks have a "hollow" sound. The announcer comments on nearly every shot and can
  only be muted by turning off all sound effects. [S-B, [GameSpot review](https://www.gamespot.com/reviews/beach-spikers-review/1900-2877546/)]
  A "swerving camera" often hides your own side, so blocking is "a frustrating proposition" and players rely on a minimap.
  [S-B, [Nintendo World Report](https://www.nintendoworldreport.com/review/3938/beach-spikers-gamecube)]

### 1.8 Spike Volleyball (Kylotonn / Bigben, 2019): what goes wrong

- "the animations are never synced to the ball": players swing one way while the ball goes another, and replays show "players
  swinging at air while the ball connects well away from their hands". Online lag makes the ball judder. [S-B, [Push Square](https://www.pushsquare.com/reviews/ps4/spike_volleyball)]
- "you don't really know how hard you're hitting the ball because it's not clear." Blocks seem broken. [S-B, [GameGrin](https://gamegrin.com/reviews/spike-volleyball-review)]
- Spikes often look like they come off the wrist, and bodies don't adjust to the hit direction. The serve animations, by contrast,
  convey the jump serve's explosiveness. [S-B, [Operation Sports](https://operationsports.com/spike-volleyball-review)]

**Takeaway [I]:** contact must happen at the hand, at the moment of the sound, and power must be legible after contact. All
three failures above are readability failures, not missing effects.

### 1.9 Super Volley Blast (2019, arcade)

- Each shot shows a circle where the ball will land. [S-B, [TheXboxHub](https://www.thexboxhub.com/super-volley-blast-review/)]
- Hit-stop, VFX, sound: GAP.

### 1.10 just volleyball (temkosoft, indie, PC)

- Hold the mouse button to charge swing speed; release "as close to the peak of your jump as possible" for maximum velocity.
  [S-B, [RealSport101 guide](https://realsport101.com/article/just-volleyball-spiking-guide-how-to-hit-the-sweet-spot)]
- **The jump bar flashes white** at the moment to release for a big vertical boost (a self-only timing cue). A setter dump turns the
  set gauge purple. Third-touch spikes get "a noticeable power bonus". [S-B, same]
- Criticism: the tutorial is too basic and deeper mechanics are obscure. [S-B, [RealSport101 review](https://realsport101.com/article/just-volleyball-review-breakout-indie-game-serves-an-ace)]

### 1.11 Spikair Volleyball (indie, Haikyu!!-inspired, pixel art)

- Hitting slightly early or late changes the ball's speed; a bigger mistime gives "a bad pass or weak attack"; worse misses
  the ball. [S-B, [GameSpot](https://www.gamespot.com/articles/spikair-volleyball-is-a-great-haikyu-inspired-volleyball-game-for-steam-deck/1100-6506690/)]
- The full spike animation is a side view modelled on an anime ace's attack. [S-B, same]
- Grades, VFX, sound: GAP.

### 1.12 Haikyu!! licensed games, and the Haikyu!! film's production notes

**Haikyu!! FLY HIGH (Garena / Prophet Games, mobile, 2025)**

- Matches play "similar to a turn-based combat game": you choose who blocks and who spikes; characters move on their own; serve
  timing is a tap (目押し). [S-B, [The Geekiary](https://thegeekiary.com/?p=133562); [kamigame closed-beta report](https://kamigame.jp/news/137091/); [Gaming on Phone](https://gamingonphone.com/reviews/haikyu-fly-high-game-review)]
- "pretty much every spike uses a scene from the anime interspersed with actual game footage", and the reviewer wrote "in a long
  rally, I found myself wishing I could just see the game". [S-B, [The Geekiary](https://thegeekiary.com/?p=133562)]
- Japanese store reviews say manual play gives "the same result as auto-play" (自動操作と同じ結果), while praising the "splendid
  skill presentation" (華麗なスキル演出). [S-B, [AppMatch](https://appmatch.jp/6446477311-4?ianis_open=5cf1f87e.5)]
- Matching the setter's team style gives a 1.3× power bonus. [S-B, [kamigame](https://kamigame.jp/news/137091/)]
- Hit-stop, timing grades, camera details: GAP.

**Haikyu!! TOUCH THE DREAM (mobile, 2021)** chooses moves rock-paper-scissors style with auto mode. [S-B, [QooApp](https://news.qoo-app.com/en/post/154931)]
**Haikyu!! Cross Team Match (3DS, 2016)**: a "threat level" per player feeds a tension gauge that unlocks skills. [S-B, [4Gamer](https://www.4gamer.net/games/320/G032076/20160226036/)]

**The Haikyu!! film's continuous rally shot (CGWorld, 2024)** [S-A, production article, [CGWorld](https://cgworld.jp/article/2408-haikyumovie02.html), translated]

- Real-time motion was hard to read, so they "exaggerate time so it's clear what's happening" (時間を誇張し何をしているかがわかるようにする).
- They added anticipation before jumps and other actions (ジャンプ前などアクションの予備動作を入れる).
- They held pauses when the ball went up so viewers could follow the play.
- While the ball and players are on screen, trajectories and positions stay accurate; off screen they can be cheated, and jump
  heights can be exaggerated.
- Camera "breath" and shake were added in compositing, not in the 3D layout.

**Takeaway [I]:** the licensed games put the impact into cut-ins and voice, and reviewers felt the cut-ins interrupt play and that
the input barely matters. The film's rules (exaggerate time around contact, add anticipation, pause at the apex, keep the ball's
path honest) suit a real-time game better.

### 1.13 Volleyball Legends (Roblox, formerly Haikyuu Legends)

- Controls: click to bump on the ground and spike in the air; Q to set on the ground and block in the air; Ctrl to dive. A serve
  uses a power gauge: click to start, click to stop. [S-A, [Roblox page](https://www.roblox.com/games/73956553001240); [Pro Game Guides](https://progameguides.com/roblox/haikyuu-legends-beginners-guide/)]
- Spikes go where the character and camera face. Hitting below the waist triggers a **"TOO LOW"** error. [S-B, [Escapist](https://www.escapistmagazine.com/how-to-spike-haikyuu-legends/); [rblxguide wiki](https://rblxguide.com/games/volleyball-legends/updates/beginners-guide)]
- **Power at contact:** one style's spike gets **purple lightning at ≥ 85 %** of the spike meter; another's full-meter charged spike
  also shows purple lightning; a left-side style shows red lightning. [S-B, [rblxguide special moves](https://rblxguide.com/games/volleyball-legends/updates/special-moves-guide)]
- **Receiver's body reaction:** a "Rainbow Serve" from a small zone of the serve meter stuns the receiver on the ground for about
  2 s. A blocking style's "Perfect Parry" with a "tighter timing window sends the ball back with more impact and launches opponents
  farther". [S-B, [rblxguide special moves](https://rblxguide.com/games/volleyball-legends/updates/special-moves-guide); [rblxguide update log](https://rblxguide.com/games/volleyball-legends/update-log)]
- **Readability updates (official log via wiki):** Ball Drop Indicator (Update 1); "Easier-to-see tilts" (Update 20); "Hit indicator
  and training bot improvements" (Update 73); a ranked location ping with a yellow beacon and off-screen arrow (Update 88);
  instant replays with a cinematic camera and an end-of-game highlight reel (Update 91). [S-B, [rblxguide update log](https://rblxguide.com/games/volleyball-legends/update-log)]
- **Power tell fixed after release:** Update 87 lets a Mastery 3 upgrade "hide Charged Spike when the Blade Meter is full". [S-B, same]
  [I: the full charge was visible to opponents and gave the spike away, so the developers added a way to hide it. This is
  direct evidence for our rule.]
- "Desync spiking": inputs timed so closely that the spike "looks normal to you but unnatural to opponents", worse at low FPS.
  [S-B, [Roonby guide](https://roonby.com/2026/01/22/how-to-spike-like-a-pro-in-volleyball-legends-spiking-guide/amp/)] [I: the
  animation the opponent sees does not match the ball; a readability and netcode problem.]
- Camera shake, sound, hit-stop: GAP; the log has no such entries.

### 1.14 SPIKED (Roblox, MOMENTXM): mechanics only

- Controls: right-click for the bump stance; left-click in the stance to receive; left-click in the air to spike; right-click in
  the air to block; F / R to set forward / back; Q to dive; hold Space to charge the jump; T for The Zone. [S-A, [Roblox page](https://roblox.com/games/17435076424)]
- "Hold M1 whilst in the air to charge your hit." A receive must be charged to the max. Starting a charge and clicking M2 turns it
  into a feint that drops quickly. Sets, hits and receives follow the camera; a level camera sends a receive farther. [S-B, [iFanzine](https://www.ifanzine.com/spiked-game-mechanics/)]
- Each touch earns 1 Zone point; 100 points enters The Zone, which boosts buffs. [S-B, [DroidGamers](https://www.droidgamers.com/guides/spiked-receiving/)]
- **Receiver's body reaction as a weapon:** "Receive Break": a fully charged hit ragdolls the opponent's receiver (80 s cooldown).
  "Block Breaker": aim at a blocker's hands to force through. [S-B, [Of Zen and Computing](https://www.ofzenandcomputing.com/every-spiked-weapon-effect/)]
- Hit-stop, VFX, sound, camera: GAP in written sources.
- **Power shown before contact:** [I] a held in-air charge is visible to the blocker if the arm wind-up depends on the charge;
  sources do not say whether SPIKED shows it. Our rule forbids it, so our wind-up must look the same at every charge.

### 1.15 Volleyball 4.2 (Roblox): changelog evidence [S-A, developer changelog, [DevForum](https://devforum.roblox.com/t/829696)]

- 2/27/2024: in ranked, "any spiking animation that isn't Tommy RH/LH is now automatically replaced by Tommy RH", to make spikes
  easier to read. **Cosmetic animation variety was removed from competitive play for readability.**
- 3/26/2023: "New sound effects for hitting the ball".
- 11/23/2024: shoe squeaks with a chance to play when sprinting or jumping, plus a setting to disable them.
- 8/1/2024: a field-of-view setting. 7/2020: "separate options for enabling/disabling ball models and 'bam' effects".
- Hitbox tuning in many patches (spike hitbox duration, block hitbox thinner, receive hitbox lowered), and spikes can't be set within
  0.5 s of a previous spike.

### 1.16 Blade Ball (Roblox, ball parry): a juicy pong-like on Roblox

- The ball turns red when it targets you, and your character gets a red outline. [S-B, [Pixel Twelve](https://pixeltwelve.com/guides/blade-ball-how-to-block-parry); [AllThings.How](https://allthings.how/roblox-blade-ball-how-to-play-full-guide/)]
- Each deflection speeds the ball up; rallies get "noticeably tighter by the fourth or fifth". [S-B, [AllThings.How](https://allthings.how/roblox-blade-ball-how-to-play-full-guide/)]
- The guide suggests **lowering particle effects** because they are heavy. [S-B, same] [I: effect overload is a real Roblox risk,
  for performance and for reading the ball.]

### 1.17 Knockout City (Velan Studios, dodgeball): networking a catch

- They **predict the local player's own catch** "and make the game feel very responsive". For other players' hits "we don't predict,
  precisely because a wrong prediction feels so bad"; they wait for the server. "What the server says happened is what happened."
  [S-A, [Velan Studios engineering blog](https://medium.com/velan-studios/catch-this-the-magic-behind-knockout-citys-satisfying-gameplay-9b3965717f7d)]
- A red frame fills your screen when an enemy targets you, and the charging ball shows on it. The ball speeds up with each throw in
  a rally. A started catch animation can't be cancelled. [S-B, [GameSpot](https://gamespot.com/articles/knockout-city-tips-for-new-players-league-play-and-more/1100-6504765/)]
- The impact "thwack" was recorded from a real dodgeball and then processed. [S-B, [Game Rant](https://gamerant.com/knockout-city-soundtrack-sound-design/)]

### 1.18 Rocket League (Psyonix): audio priority for the ball

- HDR audio "doesn't make sound louder. Instead, it makes other sounds quieter so there's an emphasis on specific sounds"; crowd and
  ambience "move out of the way" so players hear "where the ball is". [S-A, [rocketleague.com](https://www.rocketleague.com/news/under-the-hood--an-inside-look-at-hdr-audio-coming-to-rocket-league?lang=de)]

### 1.19 Gaps: Sports Story, roundnet, other Haikyu games, juicy Pong-likes

- **Sports Story:** the reviews I read have nothing on volleyball contact feel; tennis is called sluggish. [S-B, [Pocket Tactics](https://www.pockettactics.com/sports-story/review)] GAP.
- **Spikeball Smash (The Munky, Xbox, 2025):** the store copy mentions dives and smashes but nothing on timing or effects. [S-A, [Xbox Wire](https://news.xbox.com/en-us/2025/11/21/spikeball-smash-brings-the-party-to-xbox-today/)] GAP.
- **Juicy Pong-likes:** student devlogs add sound plus particles on paddle hits with no numbers ([itch.io](https://matthew-arritt.itch.io/godot-mobile-pong-game/devlog/743363/some-juice)).
  The real reference is *Juice It or Lose It* (GDC Europe 2012), already covered in `G-impact-vfx.md`. Lethal League (§1.1) is
  the best documented juicy Pong-like.
- **Roblox impact frames:** a DevForum breakdown gives the order speed lines → dark ColorCorrection → white Highlight on the player
  → particles, with no timings. [S-B, [DevForum](https://devforum.roblox.com/t/advanced-impact-frames/2468478)]
- **Roblox volleyball netcode:** a developer saw visible block delay with server ball physics. Suggestions: apply the block locally
  at once and replicate; a poster claims default replication is about 20 Hz with about 0.5 s buffering (unverified); bigger block
  hitboxes "mostly fixed" it. [S-B, [DevForum](https://devforum.roblox.com/t/visible-delay-in-volleyball-system/3273644)]

---

## 2. Cross-game table: contact × technique × games × evidence

Evidence quality: **A** = developer or official source, or data-mined numbers; **B** = reviews, guides, fan wikis; **C** = my inference
or a single weak source.

| Contact | Technique | Games (section) | Evidence |
|---|---|---|---|
| Spike / attack | Pause after contact grows with power or speed, with a cap | Lethal League (1.1), Smash formula (1.2), SFV tiers (1.2) | A (LL dev quote, Smash data; no LL formula) |
| Spike | The *ball* freezes as gameplay during the pause; hitter aims during it | Lethal League (1.1) | B |
| Spike | Bodies freeze, other objects keep running; attacker drifts / shakes slightly | Smash (1.2) | A |
| Spike | Shorter pause for crowded scenes | Smash player-count factor, Sakurai (1.2) | A |
| Spike | Power tier shown on the ball *after* contact (lightning, flame, trail colour) | Volleyball Legends ≥85 % (1.13), Mario Tennis trails (1.3), Windjammers supersonic trail (1.5), LL inversion (1.1) | B |
| Spike | Full-screen colour inversion / blackout at extreme power | Lethal League (1.1) | B (photosensitivity risk, A via XAG 118) |
| Spike | Sound grows with power: "BINK" plus sonic boom at high speed | Lethal League (1.1) | B |
| Spike | Hollow strong-spike sound criticised | Beach Spikers (1.7) | B |
| Spike | Contact must match the hand and the ball path; otherwise "swinging at air" | Spike Volleyball (1.8) negative | B |
| Spike | Power unclear to the hitter = bad | Spike Volleyball (1.8) negative | B |
| Spike | Uniform spike animation in competitive play for readability | Volleyball 4.2 (1.15) | A |
| Spike | Charge visible before contact, later made hideable | Volleyball Legends Update 87 (1.13) | B (plus C inference) |
| Spike | Pre-contact telegraphs by design (star point, freeze while aiming, announce animation, charge stance) | Mario Tennis (1.3), Windjammers (1.5), Knockout City red frame (1.17) | B. **Forbidden for us** |
| Spike | Cut-in on every spike interrupts play | Haikyu!! FLY HIGH (1.12) | B |
| Spike | Dramatic camera only for decisive moments (K.O., replays) | Lethal League (1.1), Volleyball Legends replays (1.13) | A / B |
| Spike | Exaggerate time around contact, anticipation pose, keep the ball path honest | Haikyu!! film (1.12) | A |
| Receive / dig | Receive animation varies with quality (clean, full dig, one-armed reach) | Beach Spikers (1.7) | B |
| Receive | Incoming power makes the receive window harder (meter moves faster) | TopSpin 2K25 (1.4) | B |
| Receive | Receiver pushed back or stunned by a max-power hit | Mario Tennis Max Charge (1.3), VL Rainbow Serve 2 s (1.13), SPIKED Receive Break ragdoll (1.14) | B |
| Receive | Landing circle / ball drop indicator | Beach Spikers, Super Volley Blast, Volleyball Legends Update 1, Windjammers reticle | B |
| Receive | "You are the target" cue (red ball / red frame) | Blade Ball (1.16), Knockout City (1.17) | B |
| Receive | Receiver's timing light at the strike moment | Mario Tennis Special Shot (1.3) | B |
| Receive | Swing-up bump input because that is what players expect | Switch Sports (1.6) | A |
| Block | Timing-graded block: perfect gives more impact and launches opponents | VL Perfect Parry (1.13), Mario Tennis block (1.3) | B |
| Block | Block sound "hollow" criticised | Beach Spikers (1.7) | B |
| Block | Camera must show your own side to block | Beach Spikers (1.7) negative | B |
| Block | Block applied on the blocker's client first, then replicated | Roblox DevForum (1.19) | B |
| Set / pass | Quality chain: bump → set → spike power | Beach Spikers ⅓ meter (1.7), Switch Sports (1.6), just volleyball third-touch bonus (1.10) | A / B |
| Set | Set type and colour state (purple set gauge for a dump) | just volleyball (1.10) | B |
| All | Post-contact timing grade text (perfect / good / too soon / too late; "Nice"; "TOO LOW") | TopSpin (1.4), Switch Sports (1.6), Volleyball Legends (1.13) | B |
| All | Feedback near the character, only at the moment | Mario Tennis racket gauge (1.3) | A |
| All | Haptics that differ for clean and mistimed contact | Mario Tennis HD rumble (1.3) | A |
| All | Duck crowd and ambience under key ball sounds | Rocket League (1.18) | A |
| All | Predict your own contact locally; confirm others from the server | Knockout City (1.17) | A |
| All | Toggles: effects, ball models, squeaks, FOV, gyro, commentary; separate volume sliders | Volleyball 4.2 (1.15), Mario Tennis (1.3); Beach Spikers negative (1.7) | A / B |
| All | Lower particles for performance and clarity | Blade Ball (1.16) | B |
| All | Wider timing window when behind (comeback) | Windjammers 2 (1.5) | B |

---

## 3. Pre-contact power reveals (our rule forbids them)

Found in sources:

1. **Mario Tennis Aces:** rotating star point, a turquoise ring, everyone frozen while the shooter aims, and the Special Shot
   announce animation ([Super Mario Wiki](https://mariowiki.com/Zone_Shot)). A deliberate telegraph so the receiver can block.
2. **Mario Tennis Fever:** time slows while aiming a Fever Shot ([Super Mario Wiki](https://www.mariowiki.com/Fever_Shot)).
3. **Windjammers 2:** the charging stance under the reticle ([basics](https://sites.google.com/view/windjammersfrance/wiki/wiki-en/the-basics)).
4. **Knockout City:** the red target frame shows the charging ball ([GameSpot](https://gamespot.com/articles/knockout-city-tips-for-new-players-league-play-and-more/1100-6504765/)).
5. **Volleyball Legends:** the Charged Spike state was visible until an upgrade allowed hiding it ([update log](https://rblxguide.com/games/volleyball-legends/update-log)). [C]
6. **Lethal League, SPIKED, Beach Spikers:** hold-to-charge; whether the hold animation shows the charge level is not documented. [C]

What fits our rule [I]: one wind-up animation for every charge level (Volleyball 4.2 shows a uniform animation helps reading);
power appears only in the contact frame and after it (hit-stop length, trail tier, sound, receiver's reaction), as in Volleyball
Legends' lightning at contact and Lethal League's post-hit pause.

---

## 4. Techniques most applicable to a Roblox volleyball game (ranked)

Ranking is by (evidence strength × fit with a server-authoritative Roblox ball × cost). "Now" is the current value in
`src/shared/Config.luau` where one exists, for comparison. Numbers marked [I] are my starting proposals, not sourced values.

1. **Grade the contact and say so at the contact (all touches).** TopSpin's perfect / good / too soon / too late, Switch Sports'
   "Nice", Volleyball Legends' "TOO LOW"; place it near the character, only at that moment (Mario Tennis). Start [I]: show
   within 1 frame of the local touch, hold 0.45 s, fade 0.15 s, one word, never over the ball's path. Now: `Settings.TouchCallouts`
   exists. Evidence B/A.
2. **Power-scaled body hit-stop with a cap; the ball never stops (spike, block, serve).** Anchors: Smash 6 + 0.65 × damage, cap 30
   frames, shrink in crowds; SFV 8 / 12 / 15; Lethal League scales with speed. For a sport where the ball keeps flying, shorter [I]:
   spike = 2 + 3 × power frames at 60 fps (2 to 5), +1 for a perfect, cap 6 (100 ms); block stuff 4 frames, both bodies; jump serve
   = spike × 0.8; set 0 to 1; receive 0 (soft) to 2 on the digger (hard). In 6v6, scale × 0.8 (Smash's 6-player factor is 0.775).
   Add Sakurai's touches: the hitter drifts slightly, the struck body shakes on the axis of travel, the shake decays. Now: spike
   perfect / good / late = 4 / 3 / 2, block stuff 3 both, set 1 / 1 / 0 (`Feedback.Impact.Rows`; `Animation.HitStopFrames = 3`).
   These sit inside the evidence range. Evidence A.
3. **Show power after contact, on the ball (spike, serve).** Volleyball Legends uses a distinct effect at ≥ 85 % of the meter;
   Mario Tennis gives each shot type its own trail colour. Start [I]: three tiers by power: < 0.5 thin streak, 0.5 to 0.85 streak plus
   sparks, ≥ 0.85 heavy streak plus crackle; trail life about the flight time, colour by team or touch type, never by charge before
   contact. Evidence B.
4. **Identical wind-up for every charge; power hidden until contact (spike, serve).** Volleyball 4.2 normalised spike animations for
   readability; Volleyball Legends had to add a way to hide a visible charge. The Haikyu!! film adds anticipation and exaggerates time
   around contact. Start [I]: one approach / arm-cock pose sequence; charge shown only in the local player's own HUD. Evidence A/B.
5. **Make the receive react to the incoming power (receive, dig, block).** Beach Spikers' clean / full dig / one-armed reach,
   Mario Tennis' push-back, TopSpin's faster meter on hard returns. Cosmetic only [I]: digging a heavy spike slides the digger back
   0.3 to 0.6 studs over 0.12 s, arms jolt down 10 to 15°, 2 hit-stop frames on the digger, lower thud. No gameplay stun (the stun
   and ragdoll in SPIKED and Volleyball Legends are paid or ability effects). Now: `Feedback.Tiers.Incoming` already uses −3 st and
   +3 dB for hard incoming. Evidence B.
6. **Quality chain from pass to set to spike, and make it visible (receive, set).** Beach Spikers (a poor bump gives about ⅓ of the
   spike meter), Switch Sports, just volleyball. If the GDD already scales the set by pass quality, add the visible part: the set's
   effect tier follows the pass grade. GDD decision; evidence A/B.
7. **Landing marker and ball shadow on by default (receive).** Beach Spikers, Super Volley Blast, Volleyball Legends Update 1,
   Windjammers. Now: `Settings.LandingMarker` and `BallShadow` are on. Evidence B.
8. **Audio: layered impacts, a solid low end, ducking (all).** Lethal League's "BINK" plus a sonic boom at high speed; Beach
   Spikers' "hollow" spikes as the failure; Rocket League quiets crowd and ambience instead of making the ball louder. Start [I]: duck
   crowd and ambience 4 to 6 dB for 150 to 250 ms on a heavy spike or stuff block; separate sliders for effects, voice and crowd (the
   Beach Spikers announcer lesson). Pitch versus power: no game source gives numbers (GAP); keep the current −3 st heavy-dig rule as
   a proposal. Evidence A/B.
9. **Camera: small and local during play, cinematic only between rallies (all).** Beach Spikers' swerving camera hid the blocker's
   side; Haikyu!! FLY HIGH's cut-ins on every spike made a reviewer want to "just see the game"; Lethal League and Volleyball Legends
   save the drama for K.O.s and replays. Now: trauma shake caps 1.5° / 1.5° / 0.8°, FOV +2° × power, cap 3°, 40 ms out / 180 ms back
   (`CameraFeel`). Keep; add replay cut-ins only after the point. Evidence A/B.
10. **Local-first feedback, server-confirmed result (all).** Knockout City predicts its own catches and never predicts other players'
    hits. Roblox volleyball developers report visible block delay with server physics. Start [I]: play your own touch's sound, VFX and
    hit-stop on the input frame; play other players' touches when the server event arrives; never roll back a played effect, only
    its outcome. Evidence A.
11. **Haptics that tell clean from mistimed (all).** Mario Tennis' HD rumble. Roblox `HapticService` can do this on supported pads
    and phones. Start [I]: perfect = one short strong pulse (about 40 ms); late = a weaker, longer buzz (about 80 ms). Evidence A
    (concept), C (numbers).
12. **Accessibility and comfort (all).** Volleyball 4.2's toggles (effects, ball models, squeaks, FOV); Mario Tennis' simple rules,
    commentary toggle and larger ball; XAG 118: no flashes above about 3 per second over ≥ 20 % of the screen, and saturated red
    flashes count. Avoid Lethal League-style full-screen inversion in live play, or keep it to under 3 per second and allow it to be
    turned off. Now: `ImpactEffects`, `FlashEffects`, `CameraKick`, `TouchCallouts`, `FieldOfView` exist. Evidence A.

Not recommended for live play [I]: gameplay freezes of the ball (Lethal League) and world slow motion (Mario Tennis Zone Speed,
Fever's aim slowdown). Both change timing for everyone, and on Roblox they would need the server to pause the ball for all clients.
Use them, if at all, only in replays.

---

## 5. Open gaps worth a follow-up

- The exact Lethal League hitpause formula (try the wiki in a normal browser, or ask on the game's Discord).
- Frame counts from video for Haikyu!! FLY HIGH, SPIKED and Volleyball Legends contacts (needs a human with the games, or frame
  stepping of recorded clips).
- Any source tying hit-sound pitch to ball speed in a net game. None found.
- Whether SPIKED or Lethal League show the charge level in the wind-up animation.
