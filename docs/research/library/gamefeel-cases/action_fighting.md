# Case study: how action and fighting games make contact feel impactful, mapped onto volleyball touches

Scope: hit-stop (hitlag), shake, slowdown, flashes, impact frames, sound layering, rumble and hit confirmation in
fighting and action games, plus photosensitivity limits. Each technique is mapped onto Project NET's four contact
families: **spike** (attack), **receive/dig** (absorbing a hard hit, like a parry or guard), **block** (a clash at the
net), and **set** (a precise soft touch, like a just-frame).

Conventions
- **Frames are at 60 fps**: 1 f = 16.7 ms, 6 f = 100 ms, 12 f = 200 ms, 15 f = 250 ms.
- **[S]** means the claim comes from the cited URL. **[I]** means it is my inference, design proposal or arithmetic, not
  something a source states.
- "Who freezes" uses these terms: attacker, defender, both, world (global time), and object (a projectile or ball).
- Where I could not verify a number, the text says so. Gaps are listed in section 7.
- Current Project NET values cited for comparison are from `/home/claude/project-net/src/shared/Config.luau`
  (Feedback.Tiers.Impact.Rows, CameraFeel) and `/home/claude/project-net/src/shared/HitStop.luau`. The hold there is
  body-only. The ball, sim, server and hitboxes keep running.

---

## 0. Cross-game numbers at a glance

| Game | Light / low | Heavy / high | Special case | Who freezes | Source |
|---|---|---|---|---|---|
| Street Fighter 6 | 9 f (light normals) | 11 f medium, 13 f heavy | Drive Impact 25 f; 2MK uses 9 f to stop confirms | both (standard FG hitstop) | [shoryu.site Lily](https://shoryu.site/character/lily), [shoryu.site Ken](https://shoryu.site/character/ken), [scrapbox SF6 mechanics](https://scrapbox.io/1cc/%E9%81%8A%E6%88%B2%E6%A9%9F%E5%88%B6(%E5%BF%AB%E6%89%93%E6%97%8B%E9%A2%A86)) |
| Street Fighter V (per a combat designer's thread) | 8 f | 12 f medium, 15 f heavy | consistent tiers "teach players how to time their next attack" | attacker + victim | [Jason de Heras thread](https://threadreaderapp.com/thread/1385104062157254660.html) |
| Guilty Gear Strive | Lv0 11 f | Lv4 15 f | Counter: Mid 21 f + 25 F slowdown; Large 31 f + 35 F slowdown + camera zoom | both; slowdown on the receiver | [Dustloop GGST Attack Attributes](https://dustloop.com/w/GGST/Attack_Attributes) |
| Smash Ultimate | `floor((0.65·dmg + 6)·mults)` | cap 30 f | electric ×1.5; Marth tipper ×1.25 / blade ×0.7; shield ×0.67; perfect-shield attacker +14 f | attacker + victim; projectiles keep moving | [SmashWiki Hitlag](https://ssbwiki.com/Hitlag), [SmashWiki Perfect shield](https://www.ssbwiki.com/Perfect_shield) |
| SF3: 3rd Strike parry | parrier 16 f | attacker 16 f + 2 to 4 f | parry window 10 f (ground), red parry 2 to 3 f | both, loser longer | [SRK archive parry thread](https://archive.supercombo.gg/t/the-system-mechanics-thread/14872?page=2) |
| Monster Hunter (Switch Axe overhead) | World ≈ 1/5 s (≈12 f) | GU and Rise ≈ 1/4 s (≈15 f) | Wilds beta: none (players complained) | not stated | [GamesRadar MH measured](https://gamesradar.com/games/monster-hunter/monster-hunter-wilds-player-uses-the-power-of-math-to-prove-why-the-beta-left-some-weapons-feeling-worse-compared-to-monster-hunter-world-or-rise) |
| Sekiro deflect window | 12 f default | shrinks to 4 f or 0 when spammed; resets after 30 f | n/a | n/a | [Fextralife Deflection](https://sekiroshadowsdietwice.wiki.fextralife.com/Deflection) |
| Project NET today | set/receive perfect 1 f | spike perfect 4 f; block stuff 3 f (both hold) | shake caps 1.5° pitch/yaw, 0.8° roll, decay 3/s | hitter's body only | `src/shared/Config.luau` |

**[I]** In fighting games both fighters freeze inside a closed 1v1 exchange, so 9 to 15 f is affordable. In our game
the ball and nine other players keep moving, so our holds must stay shorter (see section 5).

---

## 1. Per-game sections

### 1.1 Street Fighter 6 (Capcom, 2023)

**Hit-stop per strength [S]**
- Lights 9 f, mediums 11 f, heavies 13 f. 2MK was deliberately given light-level 9 f to make it harder to hit-confirm
  ([scrapbox SF6 mechanics](https://scrapbox.io/1cc/%E9%81%8A%E6%88%B2%E6%A9%9F%E5%88%B6(%E5%BF%AB%E6%89%93%E6%97%8B%E9%A2%A86));
  per-move values match [shoryu.site Lily](https://shoryu.site/character/lily) and [shoryu.site Ken](https://shoryu.site/character/ken)).
- Drive Impact has 25 f of hitstop. Specials vary per hit: Ken's HP Shoryuken is 12,6,6 and his supers mix 2 to 15 f
  hits ([shoryu.site Ken](https://shoryu.site/character/ken)).
- **[I]** Hit-stop is a design lever, not a by-product. Capcom changed one move's hitstop to change how easy it is to
  react to. Our hold length therefore affects how readable a contact is, not only how it looks.

**Counter and Punish Counter [S]**
- Counter Hit: 120% damage, +2 f advantage. Punish Counter: 120% damage, +4 f advantage. Punish-countered throws do
  170% and drain Drive gauge
  ([scrapbox](https://scrapbox.io/1cc/%E9%81%8A%E6%88%B2%E6%A9%9F%E5%88%B6(%E5%BF%AB%E6%89%93%E6%97%8B%E9%A2%A86))).
- A guide notes the punished character "flash[es] white briefly"
  ([Twinfinite](https://twinfinite.net/guides/how-to-punish-counter-in-street-fighter-6/)).
- I could not verify whether SF6 counter hits add hitstop frames (see section 7).

**Drive Impact [S]**
- 26 f startup, armored, absorbs 2 hits, costs 1 bar
  ([scrapbox](https://scrapbox.io/1cc/%E9%81%8A%E6%88%B2%E6%A9%9F%E5%88%B6(%E5%BF%AB%E6%89%93%E6%97%8B%E9%A2%A86))).
- Infil describes "a huge visceral explosion and possible slow-motion effect" when the armor absorbs a hit
  ([Infil SF6 beta p2](https://words.infil.net/w03-sf6beta-p2.html)). A Drive Impact that beats another Drive Impact
  produces a "slow motion beatdown" ([Infil SF6 review p2](https://words.infil.net/w04-sf6review-p2.html)).
- It "explodes with a splash of paint" in character-specific colors
  ([Game Informer cover story](https://www.gameinformer.com/feature/2022/12/16/the-dawn-of-a-new-era)).

**Color language for readability [S]**
- Drive Parry is blue, Drive Rush has a green aura, and Drive Impact uses character colors. Art director Kaname Fujioka
  says the colors help people who are only watching follow the action
  ([Game Informer](https://www.gameinformer.com/feature/2022/12/16/the-dawn-of-a-new-era)).

**Drive Parry and Perfect Parry, from Capcom's own VFX column [S]**
([EventHubs on Capcom's "Behind the Effects" #003](https://www.eventhubs.com/news/2023/jul/18/capcom-early-sf6-drive-parry/);
series index at [streetfighter.com column #000](https://www.streetfighter.com/6/en-us/column/detail/effects01))
- **Three outcomes, three looks.** A hit visibly goes into the opponent, a block stops in front of them, and a parry
  was designed to read as a distinct third result.
- **Blue for parry**, because SF6 already tied blue to blocking.
- **Perfect parry differs from a normal parry in five ways:**
  - a larger silhouette behind the character;
  - ink splashes coming from the parry itself, for an "I got you" feel;
  - a screen flash timed slightly later;
  - an X-shaped light, where a hit effect is O-shaped;
  - a slowed animation that gives the player time to choose a punish.
- The early version used sweat and smoke ("a level above blocking"). It was reworked into paint splashes to match
  Drive Impact.

**Perfect Parry numbers [S]**
- Window: 2 f ([scrapbox](https://scrapbox.io/1cc/%E9%81%8A%E6%88%B2%E6%A9%9F%E5%88%B6(%E5%BF%AB%E6%89%93%E6%97%8B%E9%A2%A86));
  [Infil SF6 beta p3](https://words.infil.net/w03-sf6beta-p3.html)).
- The follow-up combo is scaled to 50% ([Infil p3](https://words.infil.net/w03-sf6beta-p3.html);
  [Destructoid](https://www.destructoid.com/street-fighter-6-guide-drive-parry-and-how-to-use-it/)).
- "A special effect plays and the action pauses for just a beat"
  ([Destructoid](https://www.destructoid.com/street-fighter-6-guide-drive-parry-and-how-to-use-it/)), and
  "the gameplay will slow down" ([eXputer](https://exputer.com/guides/street-fighter-6-perfect-parry/)).
- The freeze duration is not published in anything I could fetch.

**Sound and accessibility [S]**
- SF6 ships sound-accessibility cues built with three blind players through ePARA:
  - a distance tone whose pitch and beep interval change with range;
  - high, mid and low attack-height sounds;
  - a cross-up sound;
  - gauge notifications.
  ([Automaton](https://automaton-media.com/en/?p=18743))
- Players report separate audio for hit versus block
  ([Destructoid](https://www.destructoid.com/street-fighter-6-accessibility-options-for-visually-impaired-players-capcom/)).

**Mapping to Project NET [I]**
- The hit/block/parry three-way readability is the model for spike, block-stuff and dig.
- The X-versus-O shape split matches our existing Star (spike), Band (block) and Ring/Flat (receive) shape flags.
- Blue already means block in our palette (`Palette.Block` #3FD0FF / #1E6BFF), as it does in SF6.

### 1.2 Guilty Gear Strive (Arc System Works, 2021)

**Hitstop by attack level [S]**
- Lv0 to Lv4: 11, 12, 13, 14, 15 f.
- Hitstun rises from 12 to 21 f standing; ground blockstun from 9 to 18 f.
  ([Dustloop GGST Attack Attributes](https://dustloop.com/w/GGST/Attack_Attributes))
- **[I]** The steps are only 1 f per level. Strive separates strengths mainly by stun and by counter tier, not by large
  hitstop jumps.

**Counter-hit tiers, the signature effect [S]** ([Dustloop](https://dustloop.com/w/GGST/Attack_Attributes))

| Counter tier | Hitstop | Slowdown | Advantage | Used on |
|---|---|---|---|---|
| Small | base | 11 F, applied immediately | +6 | P and K normals |
| Mid | 21 f (fixed) | 25 F, after hitstop | +13 | S normals, 6P, 5D, air H |
| Large | 31 f (fixed) | 35 F, after hitstop | +18 | grounded H, 2D |

- Larger tiers "have more dramatic visuals and louder audio", and Large counters also zoom the camera.
- Mid and Large freeze the receiver 1 extra frame after the attacker leaves hitstop.
- Note: Dustloop's table is missing one value per row, and the column mapping above is the fetch tool's inference.

**Who slows [S]**
- The slowdown slows the opponent's fall while the attacker keeps full movement. This signals a combo opportunity and
  makes the game "clear and readable" ([Games of Trobo](https://gamesoftrobo.substack.com/p/what-does-guilty-gear-strive-do-right)).
- May's Hi-Slash "slows the world and displays a large 'COUNTER!'" (same source).

**Instant Block, Strive's just-frame defence [S]** ([Dustloop GGST Defense](https://dustloop.com/w/GGST/Defense))
- 2 f window.
- The defender **flashes white and "JUST" appears**.
- It prevents chip damage, zeroes pushback, gives double Tension, and cuts air landing recovery from 19 f to 5 f.
- A failed attempt locks out retries until the player holds neutral, up or forward for 5 f (anti-mash).

**Wall Break [S]**
- Repeated hits in the corner break the wall and move the fight to a new area, granting **Positive Bonus**: more attack
  power, Tension regeneration and Burst gain ([official battle system](https://www.guiltygear.com/ggst/en/battle/systems/)).
- Players disagree with it: some skip the wall break to keep the opponent cornered
  ([Games of Trobo](https://gamesoftrobo.substack.com/p/what-does-guilty-gear-strive-do-right)).

**Criticism [S]**
- The first beta "felt a bit like fighting in molasses" (same source). **[I]** Too much slowdown reads as sluggish.

**Mapping to Project NET [I]**
- Tiered counters map well to **kill quality**: a spike that is blocked back (stuff), a spike that tools the block, and
  a clean kill.
- Strive slows only the victim. In a real-time 6v6 we cannot slow anyone during live play, so we keep the idea only for
  dead-ball moments (section 5).

### 1.3 Super Smash Bros. Ultimate (Sora / Bandai Namco, 2018) and Masahiro Sakurai's columns

**Hitlag formula [S]** ([SmashWiki Hitlag](https://ssbwiki.com/Hitlag))
- Ultimate: `floor(floor(floor((d × 0.65 + 6) × h × e × s) × p) × c)`.
- d is damage in %. Each variable:

| Variable | Meaning | Value |
|---|---|---|
| h | per-hitbox multiplier | Marth tipper 1.25 on hit, 0.7 otherwise; Ryu and Ken ≈1.5; Kazuya 0.2 to 0.6 |
| e | electric | 1.5 |
| s | shield | 0.67 |
| c | crouch-cancel | 0.67 |
| p | player count | 1.0 at 2 players, 0.862 at 4, 0.75 at 8 (only above 10 f) |

- Caps: 30 f from Brawl onward (20 f when crouch-cancelling).
- Worked example: 15% damage gives 15 f in Ultimate, 8 f in Melee, 10 f in Brawl and Smash 4.

**Who freezes [S]** ([SmashWiki Hitlag](https://ssbwiki.com/Hitlag))
- The attacker freezes on the contact frame. The victim freezes on the first frame of its flinch and **shakes**.
- Only the object dealing damage freezes. Projectiles and everything else keep moving.
- Clashes have exaggerated hitlag.
- No knockback or no damage means no hitlag.

**Perfect shield (parry) [S]** ([SmashWiki Perfect shield](https://www.ssbwiki.com/Perfect_shield))
- Window: release shield within the first 5 frames of shield-drop (shield must be up 3 f first).
- The attacker gets **+14 f hitlag**. The defender becomes intangible and acts 3 f earlier than on a normal shield.
- Visuals: a much brighter flash and **eyes glow yellow** (Meta Knight's glow red). Sound: louder than earlier games.

**Knockback presentation [S]** ([SmashWiki Knockback](https://www.ssbwiki.com/KB); [SmashWiki Launch](https://www.ssbwiki.com/Launch))
- The screen commonly flashes white at knockback ≥160 units. Elemental hits flash their element color instead (red
  for flame, blue for electric).
- "Deadly Blow" red and black lightning marks a hit that will KO.
- Smoke trails show launch angle after heavy damage. Smash 4 added thick light trails in the attacker's color.
- Launches above 32 f of hitstun speed up ("balloon knockback").

**Finish Zoom and Special Zoom [S]**
- Finish Zoom fires when the game predicts a game-winning KO from knockback and angle only (ignoring DI). It adds:
  - a red background;
  - a zoom on the hit point;
  - a brief slowdown;
  - a fixed sound blending a ping hit and clashing swords;
  - a shocked face on the victim.
  ([SmashWiki Finish Zoom](https://www.ssbwiki.com/Finish_Zoom))
- Special Zoom uses a blue background and slows time "substantially" on slow, hard-to-land moves. It is disabled with
  invincibility, in the last 5 s of timed matches and in several other cases. It is nearly absent with more than 2
  players ([SmashWiki Special Zoom](https://www.ssbwiki.com/Special_Zoom)).
- Neither page gives durations.

**Sakurai on hitstop (Famitsu column vol. 490, 2015) [S]** ([Source Gaming translation](https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/))
- Both fighters stop for the same time, but the attacker is not frozen dead. It keeps moving at a tiny speed.
- Hit characters vibrate, and in Smash the attacker vibrates slightly too.
- **Hurtboxes stay static while the sprite shakes**, so shake never causes missed hits.
- Grounded characters shake side to side and airborne characters shake up and down. Amplitude is adjusted for camera
  distance, starts large and shrinks.
- Projectiles get less hitstop and electric hits get more. A hard cap exists, which matters for the Hammer and Final
  Smashes.
- He avoids extending hitstop in free-for-alls, because a frozen fighter can be hit by a third player.

**Sakurai, "Creating Games" video on 8 hit-stop techniques [S]**
([Nintendo Wire summary](https://nintendowire.com/news/2022/12/12/this-week-in-sakurai-12-5-12-11-fine-tuning-hit-stop-and-cheating-the-system/);
[GoNintendo](https://www.gonintendo.com/contents/13581-sakurai-s-latest-game-dev-video-features-8-hit-stop-techniques))
1. Shake the character who is hit more.
2. Keep the hitbox in place.
3. Shake horizontally on the ground and vertically in the air.
4. Reduce the shake gradually.
5. Control the length.
6. Interpolate frames into the damage pose.
7. Keep the attacker moving slightly.
8. Vary shake by camera distance.

**Other Sakurai material [S]**
- "Stop at the Important Parts" coins **"boss stop"**, a long stop on defeating a boss, used since Kirby's Adventure
  ([note.com summary](https://note.com/matchima2/n/n435a2b0f151f?hl=en)).
- His attack-animation episode says to snap to a big pose on the first frame so the player knows the input registered,
  and that the attack pose "freezes" on contact through hitstop
  ([notes, ep. 036](https://github.com/flossbud/sakurai-game-design/blob/main/episodes/notes/036-breaking-down-attack-animations.md)).
- His motion-sickness episode recommends camera-shake settings and static screen elements players can anchor to
  ([Siliconera](https://siliconera.com/?p=973235)).
- Each Smash fighter has small, moderate and heavy hit-reaction animations, at least 12 per character
  ([Gameranx](https://gameranx.com/updates/id/474375/article/masahiro-sakurai-reveals-insane-details-put-into-hit-animations-for-smash-bros/)).

**Mapping to Project NET [I]**
- Smash is the closest analogue to our game: many players, a moving object (the ball, like a projectile) that does not
  freeze, and a camera pulled far back.
- Copy these:
  - linear scaling with "damage" (our ball speed or power), plus a cap;
  - the sweet-spot multiplier (tipper 1.25 / sour 0.7), which maps directly to perfect / late;
  - the player-count reduction, applied to remote viewers;
  - static hitboxes under the shake;
  - horizontal shake for grounded contacts (receive, set) and vertical shake for airborne ones (spike, block).
- `HitStop.luau` already holds only the hitter's body, which matches "only the object dealing damage freezes".

### 1.4 Tekken 7 and Tekken 8 (Bandai Namco)

**Presentation [S]**
- **Super Slow Motion** (Tekken 7): when both players are nearly out of health and attack at the same moment, the game
  slows into a cinematic beat where the outcome is uncertain. A follow-up hit can trigger it again. Harada's intent was
  drama ([Siliconera](https://www.siliconera.com/tekken-7-producer-shows-super-slow-motion-lucky-chloe/)).
  A famously close round needed two slow-mo cams ([Kotaku](https://kotaku.com/a-tekken-7-round-so-close-it-needs-two-slow-mo-cams-1797576157)).
- Tekken 7 uses extreme camera zooms over a few frames near the impact to startle the player into feeling the hit. The
  health bar shakes and glows for about the length of the hit reaction, and the lost chunk stays visible for about 1 s
  ([de Heras thread](https://threadreaderapp.com/thread/1385104062157254660.html)).
- Just-frame moves such as the Electric Wind God Fist are marked by **blue sparks** when the bonus triggers
  ([TV Tropes, Just Frame Bonus](https://www.tvtropes.org/pmwiki/pmwiki.php/Main/JustFrameBonus)).
- Tekken 8 haptics are built around "All-Out Force × Destruction". Heat activation, Rage Arts and stage destruction
  all rumble ([PlayStation Blog](https://blog.playstation.com/?p=383719)).
- No Tekken hitstop frame table was found (see section 7).

**What players called overdone [S]**
- A player said Tekken 8's flashy effects were hard to look at. Harada said an **effect-brightness option** was under
  discussion ([Siliconera](https://www.siliconera.com/harada-says-effect-brightness-tekken-8-accessibility-option-being-discussed/)).
- Tekken 8's demo colour-blind filters produced black-and-white striped characters on a near-white background.
  Accessibility specialist Ian Hamilton warned they "may hospitalise players". Bandai Namco changed them before launch
  ([PC Gamer](https://www.pcgamer.com/tekken-8-promises-to-change-accessibility-options-after-potentially-dangerous-filters-that-may-hospitalise-players-were-discovered);
  [VGC](https://videogameschronicle.com/news/tekken-8s-potentially-harmful-accessibility-options-have-been-updated-before-release)).

**Mapping to Project NET [I]**
- Super Slow Motion maps to a **joust at the net** (spiker and blocker contacting together). Show it only in replays or
  the kill-cam, never live, because slowing time in a networked rally is unfair.
- The health-bar shake with a lingering chunk maps to a score-tile pulse.

### 1.5 Hi-Fi Rush (Tango Gameworks, 2023)

**Beat-synced impacts [S]**
- Player actions are **interpolated to land on the beat whatever the input timing**. Animations with a lead-in are
  re-timed so their finishing point lands on the beat. Jumps, dashes, parries and movement are exempt because snapping
  them felt too restrictive.
- Director John Johanas: "The inputs on rhythm would reward the player rather than penalize them." The team tested
  delays of an eighth note and a quarter note.
  ([Unreal Engine developer interview](https://www.unrealengine.com/en-US/developer-interviews/hi-fi-rush-was-inspired-by-shaun-of-the-dead-and-futurama))
- CEDEC 2023 talk [S] ([Game*Spark](https://www.gamespark.jp/article/2023/08/30/133508.html)):
  - an on-beat press starts the attack 1 to 2 beats later, always landing on a beat;
  - a mistimed press has its animation sped up or slowed down to the nearest beat;
  - off-beat inputs never fail;
  - the moment an attack lands is the cue for the next press.
- Enemy attacks telegraph one beat ahead: the Samurai raises its sword, the blade glows, and a sound plays on the strike
  ([GAME Watch, CEDEC 2023](https://game.watch.impress.co.jp/docs/news/1526392.html)).

**Success and failure feedback [S]**
- On-beat hits are rewarded with shouted callouts, vibration, and UI and score that build up.
- Failure was kept low-key: "success visibly changes effects, while failure produces nothing"
  ([GAME Watch](https://game.watch.impress.co.jp/docs/news/1526392.html)).
- On-beat hits show "Perfect!" in a lively font, and off-beat hits deal less damage
  ([TechRaptor](https://techraptor.net/gaming/reviews/hi-fi-rush-review)).

**Comic-book onomatopoeia [S]**
- The style is "colourful, sharp and clean", which Johanas describes as a Japanese team drawing an American comic book
  ([GamesRadar](https://gamesradar.com/how-hi-fi-rush-came-together-to-deliver-kinectic-action-comedy-inspired-by-edgar-wright-and-shaun-of-the-dead)).
- Big attacks get comic-style explosions, and Chai's idle has a small comic "SNAP"
  ([TechRaptor](https://techraptor.net/gaming/reviews/hi-fi-rush-review)).
- I found no developer source on how the onomatopoeia was designed.

**Accessibility [S]**
- 808, the cat companion, pulses to the beat as a **rhythm visualizer**, with 3 pulse styles
  ([Kotaku](https://kotaku.com/hi-fi-rush-game-pass-rhythm-game-visual-options-1850053933)).
- Auto-Action mode and a single-key rhythm game option are available
  ([KRAFTON support](https://support.krafton.com/hc/en-us/articles/52371575035801-Hi-Fi-RUSH-Accessibility-Settings)).
- Critique: the visual cues only help if you watch them, and Auto-action is limited to Easy and Normal
  ([Kotaku](https://kotaku.com/hi-fi-rush-game-pass-rhythm-game-visual-options-1850053933)).

**Mapping to Project NET [I]**
- **Set**: a late set press should still play a clean animation snapped to the contact. Grade only the outcome, never
  shame the player.
- "Failure produces nothing" means a late touch gets no sparks, no flash and a plain thud. That is already roughly our
  `late` rows.
- An optional rhythm-visualizer equivalent would be a faint shrinking ring on the ball that closes at the perfect
  instant.

### 1.6 Sekiro: Shadows Die Twice (FromSoftware, 2019)

**Deflect versus block [S]**
- Deflect window: **12 f (≈0.2 s)** by default. Each recent guard press shrinks it, down to 4 f or even 0 when spammed.
  The penalty clears after 30 f or immediately after a successful deflect. A too-early press simply guards
  ([Fextralife Deflection](https://sekiroshadowsdietwice.wiki.fextralife.com/Deflection)).
- A deflect negates damage, builds the enemy's posture substantially (more for consecutive deflects) and briefly
  staggers most enemies (same source).
- A deflect makes a distinct clang and sparks, while a block sounds like a dull thud. Your own posture recovers much
  faster after a deflect than after a block ([Ludo guide](https://www.ludo.guide/guide/sekiro-shadows-die-twice/core-mechanics/deflection)).
- Players describe the deflect as "CLANG" versus the block's "ding", always higher-pitched, with more sparks, a visible
  shockwave and a brighter spark on the sword. Deflecting punches or kicks gives a duller sound and color
  ([Steam thread](https://steamcommunity.com/app/814380/discussions/0/1652169858542412174)).
- A golden flash after your deflect signals an opening for a counter slash. A red flash means the enemy is about to
  counter you ([Reddit via redlib](https://lr.sudovanilla.org/r/Sekiro/comments/b9hlhu/lesser_known_aspect_of_the_deflect_system)).
- Deflect timing is "quite generous", and a missed deflect "seamlessly turns into a guard"
  ([SUPERJUMP](https://www.superjumpmagazine.com/the-art-and-science-of-sekiros-combat/)).

**Mapping to Project NET [I]**
- This is the template for **receive/dig**:
  - perfect dig = bright metallic "ping" layer, sparks and a small flat shockwave ring;
  - good dig = plain "thud";
  - late dig = muffled thud, and the ball pops off-target.
- Material matters: Sekiro gives blade-on-blade a bright sound and fist-on-blade a dull one. A forearm platform should
  sound warmer than a block's hand slap.
- Sekiro's posture split (a block costs you, a deflect costs them) argues for giving a perfect dig a mechanical reward
  as well as a cosmetic one.

### 1.7 God of War (2018) and God of War Ragnarök (Santa Monica Studio)

**Hit-stop and the axe [S]**
- When the axe connects there is a brief pause while it is wedged in the enemy. Lead gameplay designer Jason McDonald:
  "You can kind of feel that as you play." The team built "an actual specialized system" for the axe sticking
  ([GamesRadar](https://www.gamesradar.com/uk/how-god-of-wars-combat-team-made-kratos-new-axe-feel-so-good)).
- Naughty Dog's description of GoW's hit stop: on a hit the target snaps into its hit pose, and **Kratos and the target
  both freeze in that first frame** for a moment. It is unrealistic, but it sells the connection and "can simulate
  resistance during the follow-through" ([PlayStation Blog](https://blog.playstation.com/?p=370399)).
- Jason de Heras: GoW uses hit pause on every attack, and slowdown on every parry "adds weight to the shield hitting the
  enemy" ([de Heras thread](https://threadreaderapp.com/thread/1385104062157254660.html)).

**Axe recall: rumble, sound and camera [S]**
([Game Developer, "Recalling the Leviathan Axe"](https://gamedeveloper.com/design/recalling-the-leviathan-axe))
- **Three separate rumbles**: trigger, flight, catch.
- The audio emitter is on the axe and tied to its spin speed, so you hear it approach.
- "A little camera shake always helps things feel strong."
- The catch frames have zero tween time.
- The 0.1 s pull-out wiggle was originally much longer and made the recall feel laggy. Speeding up the flight did not
  fix it, because the delay before the flight was the problem.
- Return time is capped at 1.5 s.

**Sound [S]**
- The axe sounds like "a brute force slam" with heavy low-end effort ending in a high-frequency slash
  ([PlayStation Blog](https://blog.playstation.com/?p=370399)).

**Readability trade-off [S]**
- Camera shake is significantly reduced, which "can weaken impact perception but improves target legibility" with the
  close camera ([PlayStation Blog](https://blog.playstation.com/?p=370399)).

**Accessibility in Ragnarök [S]** ([PlayStation accessibility page](https://www.playstation.com/en-us/games/god-of-war-ragnarok/accessibility/))
- Camera shake slider 0 to 10.
- Motion blur slider 0 to 10.
- **Reduce flashing** toggle for full-screen flashes.
- Controller vibration slider 0 to 10.
- Audio cues on or off.
- High-contrast presets.

**Mapping to Project NET [I]**
- Spike sound: a low "slam" body plus a high "crack" tail.
- Gamepad rumble in up to three stages for a spike: a light tick on take-off, a strong hit on contact, then nothing.
  Rumble on the receiving player's dig, not on the spiker's flight.
- **Lesson from the wiggle: never delay the response to an input for the sake of weight.** Hold after contact, never
  before it.

### 1.8 Monster Hunter (Capcom), hit-stop per weapon

**Numbers [S]**
- Measured hitstop for the Switch Axe overhead chop: ≈1/4 s (≈15 f) in Generations Ultimate and Rise, ≈1/5 s (≈12 f)
  in World, and none in the Wilds beta
  ([GamesRadar](https://gamesradar.com/games/monster-hunter/monster-hunter-wilds-player-uses-the-power-of-math-to-prove-why-the-beta-left-some-weapons-feeling-worse-compared-to-monster-hunter-world-or-rise)).
- Hitstop is felt most on Great Sword and Hammer, and on Charge Blade, Switch Axe and Hunting Horn power moves. It
  applies to charged attacks of level 2 and up and to regular combos, and varies by the body part hit
  ([Deltia's Gaming](https://deltiasgaming.com/hitstop-in-monster-hunter-wilds-explained/)).
- Slow, heavy weapons have fewer, heavier hits. In the Wilds beta most of their attacks lost hitstop except the
  heaviest (offsets, focus strikes). A player said that without sound or damage numbers "you literally cannot tell if
  your attacks are hitting the monster"
  ([PC Gamer](https://pcgamer.com/games/rpg/capcom-if-youre-listening-monster-hunter-wilds-needs-its-hitstop-back)).

**Developer statements [S]**
- Director Yuya Tokuda said the cuts were partly intentional: "many of the users from overseas commented that the
  hitstop was way too [intense]... It made it difficult for them to play."
- Beta feedback that players missed it was "very positive", and finishing moves would get their own hitstop
  adjustments.
  ([PC Gamer](https://pcgamer.com/games/rpg/monster-hunter-wilds-game-director-says-the-betas-missing-hitstop-has-already-been-tweaked-thanks-to-very-positive-feedback-from-hitstop-hungry-veteran-hunters);
  [GamesRadar](https://gamesradar.com/games/monster-hunter/monster-hunter-wilds-hitstop-feels-way-better-in-the-non-beta-build-and-the-games-director-was-happy-to-juice-it-back-up-after-overseas-players-apparently-hated-it-in-world))

**Mapping to Project NET [I]**
- Monster Hunter shows both failure modes:
  - too much hitstop: World players called it too intense and hard to play;
  - none: Wilds beta players could not tell whether attacks connected.
- Scale hold by the weight of the touch: the heavy spike gets the most, the set the least. Expose a "hit-stop
  strength" slider (0, 50% and 100%) rather than one fixed value.

### 1.9 DOOM (2016) and DOOM Eternal (id Software)

**Glory kills and state feedback [S]**
- Staggered enemies get a **blue highlight** and move unsteadily. Up close the highlight turns **orange**, meaning a
  glory kill is available ([Twinfinite](https://twinfinite.net/guides/doom-how-to-glory-kills/)).
- In 2016 the player is invulnerable at the start of most glory kills. In Eternal the invulnerability covers the whole
  animation. Glory kills raise health drops ([Doom Wiki](https://doomwiki.org/wiki/Glory_kill)).

**Destructible demons [S]**
- Hugo Martin called the system "purely visual flair" with "tremendous impact on the feel of the game". After it,
  DOOM 2016 felt "really hard to play"
  ([PC Gamer](https://www.pcgamer.com/hugo-martin-doom-eternals-destructible-demon-system-makes-such-an-impact-2016s-doom-is-now-hard-to-play/)).

**Readability over immersion [S]**
- Eternal's neon UI was "controversial". Martin: "Doom is not trying to be an immersive game"; loud signals make
  "death... a result of the player making a mistake"
  ([Game Informer](https://gameinformer.com/preview/2019/06/14/id-talks-mod-support-integrating-more-traversal-and-the-controversial-neon-ui)).

**Mapping to Project NET [I]**
- Use a two-state colour signal for "attackable": for example, a good set could put a faint glow on the ball for the
  hitter only, that brightens at the hitter's ideal contact window.
- Permanence, meaning visible damage, maps to a floor scuff or dust mark where a kill lands, kept until the next serve.

### 1.10 Devil May Cry 5 (Capcom, 2019)

**Itsuno on impact [S]** ([Kotaku interview](https://kotaku.com/devil-may-cry-5s-director-tells-us-how-they-made-combat-1833642299))
- The sense of impact came from the Famista home-run hit-stop, applied to punches.
- Hit-stop means holding part of an attack animation longer. For heavy hits, it stresses impact even when the attack
  animation lasts only a few frames.
- "When you press a button, there should be a clear result on the screen."
- **Nero's MAX-Act**: pressing exactly as the attack lands gives a large burst. Unlike DMC4's all-or-nothing, DMC5
  "still grants some charge if the press is mistimed." This is graded timing.

**Hit pause and HUD [S]** ([de Heras thread](https://threadreaderapp.com/thread/1385104062157254660.html))
- DMC5 applies hit pause **only to heavy attacks**, so the feel of slicing through flesh is preserved, and the pause
  doubles as a tell that the heavy connected.
- The Stylish Rank gauge adds layers and particles as performance improves. Each new grade letter scales from big to
  normal to catch peripheral vision.
- Royal Guard has just-frame versions (Royal Block, Royal Release) with distinct visual and audio cues
  ([TV Tropes, Just Frame Bonus](https://www.tvtropes.org/pmwiki/pmwiki.php/Main/JustFrameBonus)).

**Mapping to Project NET [I]**
- **Spike** is our heavy, so it gets the hold.
- **Receive/set** are our "slicing" touches: little or no hold, so play stays fluid. That matches our 0 to 1 f
  receive/set rows.
- MAX-Act's partial credit matches our perfect / good / late grading.
- Use a scale-in for the grade callout, from about 1.3× to 1.0× over about 120 ms.

### 1.11 Overwatch and Valorant: hit confirmation

**Overwatch [S]**
- The hit-pip sound came from a reversed beer-bottle opening. It was designed to cut through the mix without sounding
  like any hero ([PC Gamer](https://www.pcgamer.com/overwatchs-hit-sound-effect-is-apparently-powered-by-beer/)).
- The mix system prioritises "the biggest threat on the battlefield" (Scott Lawlor)
  ([Tom's Guide](https://www.tomsguide.com/us/overwatch-sound,news-22801.html);
  [Audiokinetic blog](https://audiokinetic.com/en/blog/overwatch-game-audio-using-wwise-1)).
- **Overdone, per players**: the always-on hit-marker X adds clutter and cannot be turned off even with the crosshair
  off, which hurts players with sight issues
  ([Blizzard forums](https://us.forums.blizzard.com/en/overwatch/t/why-the-can-we-still-not-turn-off-hitmarkers/602036)).
- Overwatch 2 screen shake drew motion-sickness reports ("an earthquake every team fight"). Blizzard said it would
  "adjust and tone down" the shake
  ([Blizzard forums](https://us.forums.blizzard.com/en/overwatch/t/overwatch-2-accessibility-and-screen-shake/671231)).

**Valorant [S]**
- After a patch, a **small client-side spark** appears instantly where shots land but does not confirm a hit. The
  larger hit effect, attached to the body part, is the server-confirmed one ("the server is the arbiter of truth").
- The headshot effect was made smaller so players can track the target through it.
  ([PC Gamer](https://www.pcgamer.com/heres-how-to-read-valorants-hit-effects-following-the-latest-patch))
- A higher, harsher headshot sound was reverted within a day after players compared it to "scraping a knife across a
  metal plate" ([Kotaku](https://kotaku.com/players-disliked-valorants-new-headshot-sound-so-much-t-1843183562)).

**Mapping to Project NET [I]**
- This is directly relevant to our networking model, where the grade arrives with the server echo:
  - an **instant local layer** (thump + small burst) on the predicted contact;
  - a **confirmed layer** (grade colour, callout, perfect sparkle) when the echo arrives;
  - never a "perfect" effect before the server confirms it.
- Keep the perfect "ping" bright but not shrill. Valorant shows that a harsh high tone repeated every rally becomes a
  complaint.

### 1.12 Vlambeer, "The Art of Screenshake" (Jan Willem Nijman, 2013), and the trauma model

**The talk [S]**
- About 45 minutes at Control Conference. A dull side-scroller is improved with 30 small tweaks, including shake "in
  the opposite direction of the player's gunfire" and a 33% chance of enemies exploding harmlessly
  ([Game Developer](https://gamedeveloper.com/design/vlambeer-co-founder-shares-advice-on-building-better-action-games)).
- The 30 steps in order ([Uni Bayreuth lecture slides](https://medienwissenschaft.uni-bayreuth.de/wp-content/uploads/GxD-10-Game-Feel.pdf)):

| # | Step | # | Step | # | Step |
|---|---|---|---|---|---|
| 1 | basic animation and sound | 11 | permanence (corpses) | 21 | super machinegun |
| 2 | lower enemy HP | 12 | camera lerp | 22 | random explosions |
| 3 | more shooting and enemies | 13 | camera position | 23 | faster enemies |
| 4 | bigger bullets | 14 | screen shake | 24 | more enemies |
| 5 | muzzle flash (first frame a circle) | 15 | player knockback | 25 | even higher rate of fire |
| 6 | faster bullets | 16 | **sleep (pause game on hit)** | 26 | camera kick opposite to shooting |
| 7 | less accuracy | 17 | gun delay | 27 | bigger explosions |
| 8 | impact effect | 18 | strafe | 28 | even more permanence (smoke) |
| 9 | hit animation | 19 | more permanence (shells) | 29 | meaning (game-over screen) |
| 10 | enemy knockback | 20 | **more bass to SFX** | 30 | slow motion |

- No published numbers for sleep or shake were found in text sources (see section 7).

**Trauma model [S]**
- Squirrel Eiserloh's GDC talk "Math for Game Programmers: Juicing Your Cameras With Math"
  ([GDC Vault](https://gdcvault.com/play/1023146/Math-for-Game-Programmers-Juicing)) is the source of
  shake = trauma^2 (or ^3) × max, driven by noise.
- Bevy's reference implementation uses:
  - trauma +0.4 per event, clamped 0 to 1;
  - max 10° angle and 20 px offset;
  - decay 0.5/s;
  - exponent 2;
  - noise speed 20.
  ([Bevy example](https://bevy.org/examples/camera/2d-screen-shake/))
- A Godot recipe uses decay 0.8, max offset (100, 75) px, max roll 0.1 rad and power 2, and advises using rotation
  sparingly ([KidsCanCode](https://kidscancode.org/godot_recipes/3.x/2d/screen_shake/)).

**Mapping to Project NET [I]**
- Our `CameraFeel` already uses trauma², rotation only, a 17 Hz noise and decay 3/s. That is far tighter than the
  generic examples (1.5° versus 10°), which suits a 3D camera and motion comfort.
- Nijman's "more bass" step supports adding a low-end layer to the spike and dig thump.
- His "permanence" step supports the floor scuff idea.

### 1.13 Dragon Ball FighterZ, Guilty Gear Xrd and anime fighters: impact frames, smears, super flash

**Arc System Works [S]**
- In the Xrd GDC 2015 talk by Junya Motomura, the team stopped interpolating between keys: "Every frame now is a key
  frame". Characters average about 500 bones. Animators use heavy scale animation (squash and stretch, exaggerated
  limbs) and avoid simulation. The camera moves freely in 3D for supers and finishes
  ([GDC talk transcript PDF](https://www.ggxrd.com/Motomura_Junya_GuiltyGearXrd.pdf);
  [GDC Vault](https://gdcvault.com/play/1022031/GuiltyGearXrd-s-Art-Style-The)).
- DBFZ adds Dramatic Finishes, scripted anime-recreation finishers triggered by specific character pairings
  ([PC Gamer](https://pcgamer.com/dragon-ball-fighterzs-best-dramatic-finishes-look-as-good-as-the-anime)).

**Impact frames [S]**
- "Special frames drawn by animators that appear for a split second, often added to make an impact more pronounced."
  Yutaka Nakamura is credited as an early mainstream user
  ([Know Your Meme](https://knowyourmeme.com/memes/cultures/impact-frames)).
- A Demon Slayer shot breakdown ([jbsiraudin](https://jbsiraudin.github.io/blog/demon-slayer-visual-grammar)) gives:
  - the strike is often a **single frame** with a sharp pose change;
  - the rhythm is prepare (long), strike (short), relax (long);
  - the camera bumps in the strike direction;
  - colours carry meaning (blue sword, purple enemy, gold sparks);
  - action runs on twos (12 fps), with camera shake animated at 24 fps;
  - impact frames are "particularly contrasted" frames, made with darkening or silhouettes.

**Super flash [S]**
- A freeze at the start of a special or super adds excitement and time to plan (de Heras, on SF V)
  ([thread](https://threadreaderapp.com/thread/1385104062157254660.html)).
- In SF3's Evo Moment 37, the super flash was the timing reference Daigo used to parry
  ([critpoints](https://critpoints.net/2016/04/25/mtm-evo-moment-37/)).

**Mapping to Project NET [I]**
- On a perfect spike, show one frame (≈16 ms) of a high-contrast silhouette or inverted rim on the hitter's body only,
  never full screen. Prepare long, strike short, relax long already matches the spike's wind-up, contact and
  follow-through.
- A brief swing-start flash on a charged jump-serve or spike also helps blockers read the attack, as the super flash
  does.
- Photosensitivity rules in section 1.16 apply.

### 1.14 Street Fighter III: 3rd Strike parry, the ancestor of graded defence

**Numbers [S]** ([SRK archive](https://archive.supercombo.gg/t/the-system-mechanics-thread/14872?page=2))
- Ground parry freezes the parrier for **16 f**. The attacker freezes for 16 f plus 4 (jab/short), 3 (strong/forward)
  or 2 (fierce/roundhouse).
- On a fireball parry only the parrier and the fireball freeze.
- Windows: blue ground parry 10 f against ground moves, 5 f against air moves; air parry 7 f; red parry 3 f against
  normals and 2 f against specials.
- One attempt is allowed per 24 f (an anti-mash lockout).
- critpoints gives 7 f (≈116 ms) and 3 f for red parry ([critpoints](https://critpoints.net/2016/04/25/mtm-evo-moment-37/)).
  The sources disagree, probably over version or how the window is counted.

**Mapping to Project NET [I]**
- **The side that loses the exchange freezes longer.** Use this for block stuffs: the spiker holds longer than the
  blocker.

### 1.15 Two extra references for graded timing

**Super Mario RPG timed hits [S]** ([MarioWiki Action command](https://www.mariowiki.com/Action_command))
- Physical attacks: a "close" hit does +50% damage and a "perfect" hit does 2×.
- Specials: +25% and +50%.
- In the Switch remake a perfect normal attack sends a **shockwave hitting all enemies**, and a perfect block shows a
  hexagonal barrier and negates damage.
- The "!" prompt appears often at first, stops once you succeed consistently and returns if you start failing
  ([Sportskeeda](https://www.sportskeeda.com/esports/how-timed-hits-work-super-mario-rpg-remake)).

**Clair Obscur: Expedition 33 [S]** (GDC 2026, sound designer Olivier Penchenier)
- Parry timing was fixed with sound. A first "sweep" cue embedded in the attack audio was inconsistent across moves.
- The "Glissant Rush", a fast pitch slide anchored to a kick-drum-like reference hit, gave a precise, predictable cue
  without a "clear beep or alarm"
  ([GamesRadar](https://www.gamesradar.com/games/rpg/parrying-was-not-easy-clair-obscur-expedition-33-devs-had-to-turn-to-sound-to-fix-an-integral-part-of-the-jrpgs-combat/)).

### 1.16 Photosensitivity: hard limits for every flash we add

**WCAG 2.x SC 2.3.1 (Level A) [S]** ([W3C Understanding 2.3.1](https://www.w3.org/WAI/WCAG22/Understanding/three-flashes-or-below-threshold.html))
- Pass if there are **no more than 3 general and/or 3 red flashes in any 1 s**, or if the combined flashing area is
  ≤0.006 sr within any 10° field (25% of it; about a 341×256 px area on a 1024×768 screen).
- A general flash is an opposing pair of relative-luminance changes of ≥10% of maximum, where the darker state is below
  0.80.
- Saturated red means R/(R+G+B) ≥ 0.8.

**WCAG 3 (draft) [S]** ([W3C WCAG 3 "No flashing over threshold"](https://www.w3.org/WAI/WCAG3/informative/animation-and-movement/avoid-physical-harm/no-flashing-over-threshold/))
- Same thresholds so far. It adds that an honoured user preference to prevent flashing can count. The values are
  "likely to change" and size and frequency research is ongoing (last updated 28 Aug 2026).

**Xbox Accessibility Guideline 118 [S]** ([Microsoft XAG 118](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/118))
- A flash is a 10% luminance change with the darker value below 0.8.
- It fails at more than about 3 per second **and** about 20% or more of the screen. Long, lower-intensity flashing can
  also fail.
- Red flash: R/(R+G+B) ≥ 0.8, and the change in (R−G−B)×320 is greater than 20.
- High-contrast stripes covering about 20% or more of the screen also fail.
- About 1 in 4,000 people are susceptible. Prefer removing triggers over adding warnings. Test with the Harding FPA.

**XAG 117 [S]** ([Microsoft XAG 117](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/117))
- Avoid camera shake, bob and blur, or provide off switches and intensity sliders. Halo Infinite has 0 to 100% sliders
  for screen shake, radial blur, full-screen effects and speed lines.

**Ofcom broadcast guidance (what the Harding test enforces) [S]** ([Ofcom PDF](https://www.ofcom.org.uk/__data/assets/pdf_file/0021/16248/gn_flash.pdf); [Wikipedia: Harding test](https://en.wikipedia.org/wiki/Harding_test))
- No more than 3 flashes per second where the flashing covers more than 25% of the screen.
- A flash means opposing luminance changes of 20 cd/m² or more, with the darker image below 160 cd/m².
- Saturated red transitions are harmful regardless of luminance.
- Flashes 9 or more frames apart are acceptable.
- Sequences longer than 5 s may be risky even within the limits.

**History [S]**
- The 1997 "Dennō Senshi Porygon" episode alternated red and blue at about 12 Hz for up to 4 s. 685 viewers were taken
  to hospital. Japanese broadcasters' rules that followed include red flashing ≤3/s, other flashing ≤5/s and ≤2 s total
  ([Wikipedia](https://en.wikipedia.org/wiki/Denn%C5%8D_Senshi_Porygon)).
- Nintendo's Wii U and Switch re-releases of Kirby & the Amazing Mirror **darkened flash palettes and reduced boss-defeat
  flashes** ([TCRF](https://tcrf.net/Kirby_%26_the_Amazing_Mirror/Revisional_Differences)).
- GoW Ragnarök ships a "Reduce flashing" toggle
  ([PlayStation](https://www.playstation.com/en-us/games/god-of-war-ragnarok/accessibility/)).

**Check of our palettes [I, computed]**
- R/(R+G+B) per palette colour: Spike Mid (255,95,200) = 0.46; Receive Outer (210,69,42) = 0.65; Receive Mid
  (255,154,60) = 0.54. None is "saturated red" (≥0.8), so the risk is general luminance flashes, not red flashes.
- The white `FlashFill` highlight on the hitter is the one to budget. The risk is many touches in one second (a joust,
  a block and a dig) producing more than 3 flashes, but only if the flashing area exceeds about 20 to 25% of the screen.
  A body-sized highlight at normal camera distance is far below that.
- Rule: **no full-screen white or inverted frames**; at most one flash per player per touch; a global limiter of ≤3
  flash onsets per second; and a "Reduce flashing" setting that turns flashes into a rim glow.

---

## 2. Who freezes: patterns across games

| Pattern | Examples | Fit for Project NET [I] |
|---|---|---|
| Both freeze equally | SF6, GGST normal hits; GoW's Kratos and target on the first frame | Only between the two bodies in a contact (block stuff, joust). Never the ball. |
| Attacker freezes, projectile flies on | Smash: "only the object dealing damage freezes" | **Our default**: the hitter's body holds and the ball keeps flying (HitStop.luau). |
| Loser freezes longer | SF3 parry (attacker +2 to 4 f); Smash parry (attacker +14 f, defender acts 3 f early) | Block stuff: spiker holds about 2 to 3 f longer than the blocker. |
| Victim slowed, attacker free | GGST counter slowdown 11 / 25 / 35 F | Only in dead-ball time (kill-cam or replay), never live. |
| World slows | Smash Finish and Special Zoom; Tekken Super Slow Motion; GoW parry slowdown | Match or set point kill-cam only, after the ball is dead. |
| Attacker keeps creeping | Sakurai: attacker moves at "tiny speed" | Optional: let the hitter's arm advance 5 to 10% of its follow-through during the hold so it doesn't look like a stall. |

---

## 3. How power and quality are communicated

1. **Duration scales with power.** SF6 steps lights to heavies 9 → 11 → 13 f
   ([shoryu.site](https://shoryu.site/character/ken)), Smash scales hitlag linearly with damage
   ([SmashWiki](https://ssbwiki.com/Hitlag)), and Strive's counter tiers go base → 21 → 31 f
   ([Dustloop](https://dustloop.com/w/GGST/Attack_Attributes)).
2. **Quality is a multiplier on the same scale.** Smash uses tipper ×1.25 / sour ×0.7 and electric ×1.5
   ([SmashWiki](https://ssbwiki.com/Hitlag)); SMRPG uses close ×1.5 / perfect ×2 damage
   ([MarioWiki](https://www.mariowiki.com/Action_command)).
3. **Shape and colour class per outcome.** SF6 uses X for parry and O for hit, blue for parry and green for rush
   ([EventHubs](https://www.eventhubs.com/news/2023/jul/18/capcom-early-sf6-drive-parry/);
   [Game Informer](https://www.gameinformer.com/feature/2022/12/16/the-dawn-of-a-new-era)). Smash flashes white, red
   or blue by element ([SmashWiki KB](https://www.ssbwiki.com/KB)). Tekken just-frames get blue sparks
   ([TV Tropes](https://www.tvtropes.org/pmwiki/pmwiki.php/Main/JustFrameBonus)).
4. **Sound class per outcome.** Sekiro's clang versus ding/thud
   ([Ludo](https://www.ludo.guide/guide/sekiro-shadows-die-twice/core-mechanics/deflection)), Smash's louder
   perfect-shield sound ([SmashWiki](https://www.ssbwiki.com/Perfect_shield)), and Strive's louder audio for bigger
   counters ([Dustloop](https://dustloop.com/w/GGST/Attack_Attributes)).
5. **Text callouts.** GGST shows "COUNTER" and "JUST" ([Dustloop Defense](https://dustloop.com/w/GGST/Defense)),
   Hi-Fi Rush shows "Perfect!" ([TechRaptor](https://techraptor.net/gaming/reviews/hi-fi-rush-review)), and DMC5's
   grade letter scales in ([de Heras](https://threadreaderapp.com/thread/1385104062157254660.html)).
6. **Camera.** Strive zooms on Large counters, Smash zooms on finishes, Tekken uses extreme short zooms, and GoW adds
   "a little camera shake" ([Game Developer](https://gamedeveloper.com/design/recalling-the-leviathan-axe)).

**Sound layering takeaways**
- GoW axe: low-end slam into a high-frequency slash ([PlayStation Blog](https://blog.playstation.com/?p=370399)).
- Mortal Kombat 1 uses separate impact categories ("body impacts have more crunch, face hits have more squish"), sizes
  impacts to the damage taken, and relies on ducking and side-chain so "each hit punches through the mix"
  ([A Sound Effect](https://www.asoundeffect.com/mortal-kombat-1-game-audio/)).
- Overwatch's hit pip must cut through the mix and belong to no hero
  ([PC Gamer](https://www.pcgamer.com/overwatchs-hit-sound-effect-is-apparently-powered-by-beer/)).
- Nijman adds "more bass to SFX" ([Bayreuth slides](https://medienwissenschaft.uni-bayreuth.de/wp-content/uploads/GxD-10-Game-Feel.pdf)).

---

## 4. What players and critics call overdone

| Complaint | Where | Source |
|---|---|---|
| Hitstop "way too intense", hard to play | Monster Hunter: World (Western players) | [PC Gamer](https://pcgamer.com/games/rpg/monster-hunter-wilds-game-director-says-the-betas-missing-hitstop-has-already-been-tweaked-thanks-to-very-positive-feedback-from-hitstop-hungry-veteran-hunters) |
| The opposite: no hitstop, can't tell if hits connect | Monster Hunter Wilds beta | [PC Gamer](https://pcgamer.com/games/rpg/capcom-if-youre-listening-monster-hunter-wilds-needs-its-hitstop-back) |
| Slow-feeling ("fighting in molasses") | Strive first beta | [Games of Trobo](https://gamesoftrobo.substack.com/p/what-does-guilty-gear-strive-do-right) |
| Effects too bright or flashy to watch | Tekken 8 trailers | [Siliconera](https://www.siliconera.com/harada-says-effect-brightness-tekken-8-accessibility-option-being-discussed/) |
| Striped high-contrast filter: seizure and migraine risk | Tekken 8 demo | [PC Gamer](https://www.pcgamer.com/tekken-8-promises-to-change-accessibility-options-after-potentially-dangerous-filters-that-may-hospitalise-players-were-discovered) |
| Screen shake causing nausea and headaches | Overwatch 2 | [Blizzard forums](https://us.forums.blizzard.com/en/overwatch/t/overwatch-2-accessibility-and-screen-shake/671231) |
| Always-on hit markers as clutter | Overwatch | [Blizzard forums](https://us.forums.blizzard.com/en/overwatch/t/why-the-can-we-still-not-turn-off-hitmarkers/602036) |
| Shrill confirm sound | Valorant headshot (reverted) | [Kotaku](https://kotaku.com/players-disliked-valorants-new-headshot-sound-so-much-t-1843183562) |
| Laggy-feeling pre-action "weight" | GoW axe wiggle (shortened to 0.1 s) | [Game Developer](https://gamedeveloper.com/design/recalling-the-leviathan-axe) |
| Shake hurting target legibility | GoW (reduced shake on purpose) | [PlayStation Blog](https://blog.playstation.com/?p=370399) |
| Loud UI "controversial" (defended as readability) | DOOM Eternal | [Game Informer](https://gameinformer.com/preview/2019/06/14/id-talks-mod-support-integrating-more-traversal-and-the-controversial-neon-ui) |
| Hard-to-read big moments for non-experts | Evo Moment 37 parries | [critpoints](https://critpoints.net/2016/04/25/mtm-evo-moment-37/) |

**[I] Lessons:**
- Cap the hold and give it a slider.
- Put strong effects only on the rarest, heaviest moments. A set happens every rally and a kill happens once.
- Keep confirm sounds warm and not shrill.
- Never add delay before the player's action resolves.
- Keep a public, readable layer for spectators.

---

## 5. Mapping table: technique → volleyball contact → why → starting numbers

Starting numbers are **[I] proposals** for the human to tune by eye. Frames are 60 fps body-hold frames in
`Feedback.Tiers.Impact.Rows.*.HoldFrames`. Current values are in brackets.

| # | Technique (source) | Contact | Why it fits | Starting numbers [I] |
|---|---|---|---|---|
| 1 | Power-scaled hitlag, attacker freezes, projectile flies on (Smash formula; SF6 9/11/13) | **Spike**, jump serve | The spike is our "damage". The ball must keep flying (fairness, server sim), as Smash projectiles do. | `hold = floor((2 + 3·p) × g)`, p = power 0..1. Cap 6 f (100 ms). Gives perfect 4 to 6 f [now 4], good 3 to 5 [3], late 1 to 3 [2]. Shorter than fighting games because a full freeze is impossible. |
| 2 | Sweet-spot multiplier (Marth tipper 1.25 / sour 0.7; electric 1.5) | **All touches** (grade g) | One scale for every touch, with grade as the multiplier. Readable and consistent, as SF6 tiers are ([de Heras](https://threadreaderapp.com/thread/1385104062157254660.html)). | g = perfect 1.5, good 1.0, late 0.7 on hold, burst size and shake trauma. Floor to whole frames. |
| 3 | Grounded horizontal / airborne vertical shake, decaying, static hitbox (Sakurai) | Receive and set (ground): horizontal. Spike and block (air): vertical. | Tells the eye the body absorbed force. The hitbox never moves. | Body-sprite shake amplitude 0.15 studs × g on frame 1, decaying linearly to 0 over the hold. Visual only. |
| 4 | Victim shakes more than attacker (Sakurai) | **Dig** of a hard spike | The digger is the "victim" of the spike. Their arms shake; the spiker barely does. | Digger hold 1 to 3 f scaled by incoming speed (0 below 50 studs/s, 3 at ≥120) × g. Spiker gets none on the dig event. |
| 5 | Deflect vs block audio and sparks (Sekiro) | **Receive/dig** grades | Perfect dig = "deflect": bright, higher, with sparks. Good = "block": warm thud. Late = muted. | Perfect: +4 to +6 semitone metallic or glassy "ping" layer at −6 dB under the thump, plus 3 to 4 sparks and a flat shockwave ring. Late: low-pass the thump (≈2 kHz) and −3 dB. |
| 6 | Loser freezes longer (SF3 parry 16 vs 18 to 20 f; Smash parry attacker +14 f) | **Block stuff** | The spiker who got stuffed should visibly eat the moment. The blocker recovers first. | Blocker hold 3 f [3]. Spiker hold 5 f (+2). Both on the stuff only. A soft block touch: blocker 1 to 2 f, spiker 0. |
| 7 | Clash = exaggerated hitlag (Smash) / Super Slow Motion (Tekken 7) | **Joust** (simultaneous hands above the net) | The rarest, most dramatic contact. | Live: both bodies hold 4 f. Kill-cam or replay only: 0.35× time for 0.4 s around the joust. Never slow live time. |
| 8 | Counter-hit tiers with escalating audio, zoom and text (GGST Small/Mid/Large) | **Spike outcome**: tooled block, clean kill, kill off a perfect set | Escalation tells the player how good the result was, not just the touch. | Three tiers on the result event: Small (callout only), Mid (+callout +2 dB), Large (+0.25 s FOV punch ≤3° [cap 3°]). Shown after landing. |
| 9 | Finish Zoom (Smash): red backdrop, zoom, unique sound, game-winning only | **Set point or match point kill** | A once-per-set moment. Smash skips it with more than 2 players because it is costly live. | Fires only after the ball is dead: 0.4 s camera push on the landing spot, team-colour vignette ≤20% screen area, one unique sting. Skip in public servers if it is distracting. |
| 10 | Two-layer hit confirmation (Valorant client spark vs server-confirmed effect) | **All touches** (grades come with the server echo) | Instant feedback on the press, honest grade later. Never show "perfect" before the server says so. | Local: thump + neutral burst at predicted contact (0 ms). Confirmed: grade colour, callout and sparkle when the echo arrives (≈RTT). If the echo is later than 150 ms, skip the sparkle and keep the callout. |
| 11 | Trauma shake, trauma² × caps (Eiserloh; Nijman) | Spike (own), dig (hard), block stuff, kill near you | Big moments only. Never on a set or soft receive. | Keep current caps: 1.5° pitch/yaw, 0.8° roll, decay 3/s. Multiply trauma by g. Slider 0 to 100% with an Off position (XAG 117; Ragnarök 0 to 10). |
| 12 | Camera bump in the strike direction (anime grammar) / camera kick (Nijman) | Spike (own camera) | Sells direction of force. | 0.3° nudge along the ball's travel, 40 ms out and 120 ms back. Under 0.6° total with shake. |
| 13 | Heavy-only hit pause (DMC5) | Set and receive stay fluid | Continuous play feels "slicing", not stuttery. | Set: perfect 1 f [1], good 0 to 1 [1], late 0 [0]. Receive: perfect 1 [1], else 0 [0]. Keep. |
| 14 | Low-end layering and "more bass" (GoW slam+slash; Nijman; MK1 categories) | Spike, dig, block | Weight lives in the low end. Category sounds keep touches distinguishable. | Spike: sub thump (60 to 90 Hz) + palm slap + high crack. Dig: low thump (−3 st already for hard). Block: hard slap + short "ring". Set: soft high tick (+2 st on perfect already). |
| 15 | Rumble per phase (GoW three rumbles; Hi-Fi Rush rumble on impact beats) | Spike, dig, block, gamepad only | Haptics confirm contact for the person who touched. | Contact rumble: spike 100 ms at large-motor 0.8 × g; dig 80 ms at 0.6; block 80 ms at 0.7; set 30 ms small-motor 0.3. Slider 0 to 100%. |
| 16 | Snap animation to the contact moment (Hi-Fi Rush beat interpolation) | **Set** (and receive) | A slightly off press still looks clean. The grade, not the animation, says it was off. | Re-time the hand's approach so contact lands on the server contact time. Speed-up/slow-down limit 0.75× to 1.33× [I]. |
| 17 | One-frame impact frame / contrasted silhouette (anime) | **Spike perfect** only | Anime signature, at our "heavy" only. | 1 frame (16 ms) high-contrast rim or silhouette on the hitter's body. Never full screen. Off under "Reduce flashing". |
| 18 | Coloured, speed-gated trail (Smash 4 light trails, smoke trails) | Spike and serve ball | Shows power and direction for everyone, including spectators. | Trail on when ball speed ≥ 98 studs/s (current gate), width ∝ speed, team-coloured, life 0.15 to 0.25 s. |
| 19 | Two-state colour cue (DOOM blue → orange; Sekiro gold/red flash) | Set → attacker handoff | Tells the hitter "this ball is attackable now". | Hitter-only faint ball glow from 0.3 s before the ideal contact window, brightening at the window. Off by default; assist option. |
| 20 | Permanence (Nijman; DOOM destructible) | Kill landing | The court remembers the hit. | Floor scuff or dust decal at the landing point until the next serve. Max 1 per rally. |
| 21 | HUD flourish (DMC style letter scale-in; Tekken bar shake) | Grade callout, score | Catches peripheral vision without blocking play. | Callout scales 1.3× → 1.0× over 120 ms, holds 0.5 s, fades 0.2 s. Score tile pulses 1.1× on a point. |
| 22 | Player-count hitlag reduction (Smash p factor) | Remote viewers of any touch | Many players means many moments. Don't freeze other people's bodies on your screen. | Remote body hold = HoldFrames × 0.5, floored (so ≤2 f). Teammates × 0.75. Mirrors Remote 0.6 / Teammate 0.8 size scaling. |

---

## 6. Perfect-timing feedback patterns (parry and just-frame success)

Project NET grades pressed touches perfect, good, or early/late (`Config.Feedback` Grade and TouchCallout; colours
Perfect mint, Good white, Off orange). The patterns below come from the games above. Each is followed by the concrete
application [I].

### P1. Graded, not binary: partial credit
- DMC5 MAX-Act grants some charge when mistimed, where DMC4 gave all-or-nothing
  ([Kotaku](https://kotaku.com/devil-may-cry-5s-director-tells-us-how-they-made-combat-1833642299)).
- Super Mario RPG: close = ×1.5, perfect = ×2; perfect adds a shockwave on all enemies; close block = half damage,
  perfect block = none ([MarioWiki](https://www.mariowiki.com/Action_command)).
- Hi-Fi Rush: off-beat hits still work but deal less damage
  ([TechRaptor](https://techraptor.net/gaming/reviews/hi-fi-rush-review)).
- **Apply:** perfect, good and late all succeed. The difference shows in ball quality (the set's cleanliness, the dig's
  accuracy) and in embellishment. Use g = 1.5 / 1.0 / 0.7 (section 5, row 2).

### P2. Each grade gets its own sound, shape and colour
- Sekiro: deflect is a higher clang with more sparks and a shockwave; block is a dull ding or thud
  ([Steam](https://steamcommunity.com/app/814380/discussions/0/1652169858542412174);
  [Ludo](https://www.ludo.guide/guide/sekiro-shadows-die-twice/core-mechanics/deflection)).
- SF6: perfect parry has an X-shaped light against the hit's O, a bigger silhouette and ink from the parry itself
  ([EventHubs](https://www.eventhubs.com/news/2023/jul/18/capcom-early-sf6-drive-parry/)).
- Smash perfect shield: brighter flash, yellow eye glow, louder sound
  ([SmashWiki](https://www.ssbwiki.com/Perfect_shield)).
- Tekken: blue sparks on just-frames ([TV Tropes](https://www.tvtropes.org/pmwiki/pmwiki.php/Main/JustFrameBonus)).
- GGST Instant Block: white flash plus "JUST" ([Dustloop](https://dustloop.com/w/GGST/Defense)).
- **Apply:** perfect adds one exclusive layer that good never has:
  - a sparkle shape, such as a 4-point glint on the set and on the receive;
  - a +4 to +6 semitone "ping" layer;
  - the mint colour.
  Late removes layers rather than adding a "bad" one. Never reuse the perfect sound at a lower volume for good; give
  good a different timbre.

### P3. Time the reward slightly after contact, and give room to read it
- SF6 timed the perfect parry's flash slightly later and slowed the perfect-parry animation so players have time to
  choose ([EventHubs](https://www.eventhubs.com/news/2023/jul/18/capcom-early-sf6-drive-parry/)).
- Strive's slowdown gives time to confirm ([Games of Trobo](https://gamesoftrobo.substack.com/p/what-does-guilty-gear-strive-do-right)).
- **Apply:** the contact thump fires at contact (0 ms). The perfect sparkle and callout can land 1 to 3 frames later,
  which naturally matches the server echo arrival (P8). We cannot slow live time, so the "decision time" reward becomes
  a mechanical gift instead: a perfect set gives a cleaner, slightly more hittable ball (already: "perfect +2 st and
  cleaner" on the set).

### P4. The side that lost the exchange freezes longer
- SF3: the parried attacker freezes 2 to 4 f longer than the parrier
  ([SRK](https://archive.supercombo.gg/t/the-system-mechanics-thread/14872?page=2)).
- Smash parry: attacker +14 f, defender acts 3 f earlier ([SmashWiki](https://www.ssbwiki.com/Perfect_shield)).
- Sekiro: a deflect staggers the enemy ([Fextralife](https://sekiroshadowsdietwice.wiki.fextralife.com/Deflection)).
- **Apply:** on a **perfect dig of a hard spike**, give the digger's body a 1 to 2 f hold, and play a small recoil
  "reaction" on the spiker's landing (cosmetic). On a block stuff, the spiker holds 2 f longer than the blocker.

### P5. Tight windows need anti-mash rules
- SF6 perfect parry 2 f ([Infil](https://words.infil.net/w03-sf6beta-p3.html)); GGST Instant Block 2 f with a
  lockout ([Dustloop](https://dustloop.com/w/GGST/Defense)).
- Smash parry 5 f, and only after 3 f of shield ([SmashWiki](https://www.ssbwiki.com/Perfect_shield)).
- SF3 one parry attempt per 24 f ([SRK](https://archive.supercombo.gg/t/the-system-mechanics-thread/14872?page=2)).
- Sekiro 12 f, shrinking with spam to 4 or 0, reset after 30 f
  ([Fextralife](https://sekiroshadowsdietwice.wiki.fextralife.com/Deflection)).
- **Apply:** our perfect is spatial (ball within 0.35 of hitbox reach from centre), not temporal, but mashing can still
  farm it if repeated presses re-roll the contact. Keep one graded press per approach, as `OwnRetouchGuard` 0.15 s
  already does for double presses. A spammed press within, say, 0.25 s of the previous one should cap at "good".

### P6. Failure is quiet, never shamed
- Hi-Fi Rush: "success visibly changes effects, while failure produces nothing"
  ([GAME Watch](https://game.watch.impress.co.jp/docs/news/1526392.html)); Johanas: inputs "reward the player rather
  than penalize them" ([Unreal](https://www.unrealengine.com/en-US/developer-interviews/hi-fi-rush-was-inspired-by-shaun-of-the-dead-and-futurama)).
- **Apply:** "LATE" and "EARLY" callouts stay neutral (orange, small, no sound sting). The whiff readout "late 40 ms"
  stays informational. No red for off-timing; red belongs to danger or out.

### P7. A telegraph or assist that teaches the window, and fades away
- Clair Obscur's Glissant Rush pitch slide is anchored to the hit
  ([GamesRadar](https://www.gamesradar.com/games/rpg/parrying-was-not-easy-clair-obscur-expedition-33-devs-had-to-turn-to-sound-to-fix-an-integral-part-of-the-jrpgs-combat/)).
- Hi-Fi Rush's 808 visualizer ([Kotaku](https://kotaku.com/hi-fi-rush-game-pass-rhythm-game-visual-options-1850053933)).
- Super Mario RPG's "!" that disappears once you're consistent and returns on failure
  ([Sportskeeda](https://www.sportskeeda.com/esports/how-timed-hits-work-super-mario-rpg-remake)).
- Hi-Fi Rush enemy telegraphs one beat ahead ([GAME Watch](https://game.watch.impress.co.jp/docs/news/1526392.html)).
- **Apply:** an optional shrinking ring on the ball for the player assigned to it, closing at the perfect zone, and an
  incoming-spike whoosh whose pitch rises into the contact. The ring auto-hides after about 5 perfect or good touches
  in a row and returns after 3 lates, with a setting to keep it always on or off.

### P8. Confirm honestly under latency
- Valorant separates an instant client spark from the server-confirmed hit effect
  ([PC Gamer](https://www.pcgamer.com/heres-how-to-read-valorants-hit-effects-following-the-latest-patch)).
- **Apply:** our grade is sent with the server echo, so the perfect layer is always the confirmed layer. The predicted
  layer is only the neutral thump and burst.

### P9. A mechanical reward, not just a cosmetic one
- SF6 perfect parry gives a free punish, scaled to 50% ([Infil](https://words.infil.net/w03-sf6beta-p3.html)).
- Sekiro: posture damage and faster own-posture recovery ([Ludo](https://www.ludo.guide/guide/sekiro-shadows-die-twice/core-mechanics/deflection)).
- GGST IB: double Tension and zero pushback ([Dustloop](https://dustloop.com/w/GGST/Defense)).
- DOOM: glory kills drop health ([Doom Wiki](https://doomwiki.org/wiki/Glory_kill)).
- **Apply:** the cosmetic layer must match a real gameplay delta, or players learn to ignore it:
  - perfect set: more hittable ball;
  - perfect dig: on-target pass;
  - perfect spike: speed or angle bonus.
  This is a design question for the Architect. The research only says the matching pattern is universal.

### P10. Keep a public, spectator-readable layer
- SF6 colour language exists partly for viewers ([Game Informer](https://www.gameinformer.com/feature/2022/12/16/the-dawn-of-a-new-era)).
- Evo 37's parries were hard for non-experts to parse ([critpoints](https://critpoints.net/2016/04/25/mtm-evo-moment-37/)).
- **Apply:** today the grade is private and remote viewers see a speed tier (R5). Consider a minimal public perfect
  marker: one small sparkle, no sound, at remote scale. A perfect set or dig is then visible to teammates and
  spectators without turning the remote view into clutter.

### Perfect / good / late starting recipe per contact [I]

| Contact | Perfect | Good | Late or early |
|---|---|---|---|
| Spike | hold 5 to 6 f; 1-frame rim impact frame; star + ring; 6 to 8 sparks; +ping crack layer; trauma × 1.5; callout "PERFECT" mint scale-in | hold 3 to 4 f; star; 3 to 5 sparks; standard slap + crack | hold 1 to 2 f; ring only, alpha 0.5; no sparks; thump −3 dB |
| Receive / dig | hold 1 to 2 f (hard incoming); flat shockwave ring; 3 to 4 sparks; metallic "deflect ping" +5 st; spiker landing recoil (cosmetic) | 0 to 1 f; flat ring; warm thud | 0 f; small ring; muffled thud (low-pass); ball pops off-line (gameplay) |
| Block | stuff: blocker 3 f, spiker 5 f; band + white core; hard slap + ring | soft touch: blocker 1 to 2 f; band; slap | late or tooled: no hold; small band; dull tap |
| Set | 1 f; 4-point mint glint; soft high tick +2 st; ball gets "clean" spin cue | 0 to 1 f; ring; tick | 0 f; small ring; tick −2 dB; no glint |

---

## 7. Gaps and unverified items

- **SF6 counter-hit or punish-counter hitstop additions**: not found. SuperCombo wiki pages were blocked by bot
  protection; only damage and advantage (+2 / +4) were verified.
- **SF6 perfect-parry freeze and slow-motion duration**: not published in fetched sources, which describe it only
  qualitatively. Capcom's Drive Impact and Drive Parry VFX columns at streetfighter.com returned errors; Drive Parry
  content came via EventHubs' summary.
- **Exact frame values in Sakurai's hit-stop video**: not in any text summary found. The flossbud/sakurai-game-design
  GitHub repository (episode notes and transcripts) could not be listed. The `gh` API refused it because the
  repository is not enabled for this session, and the web page is robots-blocked. A future run with that repository
  added could pull the hitstop and screen-shake episode transcripts.
- **Nijman's numeric values** (sleep ms, shake px): not in any text source found; only the ordered list. The video
  itself would be needed.
- **Tekken hitstop frames, and Hi-Fi Rush timing windows in ms**: not found.
- **Monster Hunter per-weapon frames**: only one measured move (Switch Axe overhead) was found.
- **Smash Finish and Special Zoom durations and slow factors**: SmashWiki gives none.
- **GGST counter table**: Dustloop's table is missing a column; the mapping in 1.2 is reconstructed.
- **SF3 parry window**: sources disagree (10 f ground per SRK archive versus 7 f per critpoints).
- **Sekiro audio and visual differences**: these come from player observation (Steam, Reddit) and guides, not
  FromSoftware.
- **Community frame aggregators**: shoryu.site and scrapbox are community-maintained; SF6 values agree across them.
