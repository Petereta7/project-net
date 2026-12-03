# Roblox Game Design: Knowledge File for Project NET

> Research snapshot: **2026-12-03**. Roblox changes its platform quickly, so re-check any rule before acting on it.
> Scope: discovery, onboarding, progression, matchmaking, monetization, policy, live ops and launch readiness for a
> competitive 6v6 volleyball game. **Mechanics and design lessons only.** Do not copy any other game's names, assets,
> UI art, ability names or branding.
>
> **How to read the tags:**
> - **[Doc]**: official Roblox Creator Hub, Roblox newsroom or a Roblox staff DevForum post.
> - **[3P]**: a third-party source (trackers, wikis, press, blogs). These are usually reliable on facts, less so on numbers.
> - **[Unverified]**: only one weak source, sources disagree, or I could not read the page.
>
> Source numbers like `[S12]` refer to the list at the end.

---

## TL;DR

1. **Home recommendations bring most new players.** Roblox says "over 90% of platform traffic begins" on Home
   [S3]. The Recommended-for-You sort ranks games on **per-user averages, not totals**. The signals come only from
   players who found the game organically on Home. The most important ones are: play-through rate, first-play bounce
   (<60 s and 61–180 s), play days per user (D1, D2–7, D8–28) and playtime per user (capped at 60 min per user per day)
   [S1][S2]. Co-play with friends, qualified sessions and spending also count [S1]. A small game can rank well if its
   players stay.
2. **The first 60 seconds decide the bounce signal.** Get a new player to a real ball touch within seconds and into
   a rally within about a minute. Roblox's own target is fun "within 5 minutes" [S17], which is too slow for a
   sports game.
3. **A multiplayer-only game needs bots for empty servers.** With 12 bots already built, Project NET has an
   advantage here. Bots should fill matches and give up their slots to joining humans [S31].
4. **Keep friends together and make co-play easy.** Co-play days are a ranking signal [S1]. The Party API
   (`Player.PartyId`, `SocialService:GetPartyAsync`) keeps a party on the same server and team [S27]. Free or cheap
   private servers help teams practise. Roblox warns that expensive private servers discourage groups [S18].
5. **Rank players only once there are enough of them.** Use a Glicko-2 or OpenSkill-style rating, a few placement
   games, leaver penalties, a separate rating per mode, and gate Ranked behind a modest level. An unfilled ranked
   queue is worse than having no ranked mode.
6. **Sell expression, convenience and access, never power.** Good fits: cosmetics, effects, emotes, a season pass,
   a VIP pass with social perks, subscriptions, private servers, and rewarded video ads that grant *existing* shop
   products [S40]. Ranked must not sell power. Our GDD's stat-giving technique rolls are the biggest pay-to-win and
   policy risk (see §4.3).
7. **Randomized items paid for with Robux trigger the paid-random-items policy.** That includes items bought with
   currency that Robux can buy. The policy requires full odds summing to 100% before purchase, plus per-user
   `PolicyService` checks for players who can't buy random items or trade paid items [S42][S43].
8. **A new game may not reach players under 16 by default.** Since 2026, Kids (5–8) and Select (9–15) accounts see a
   game only after it passes an evaluation: creator ID check, 2-step verification, a fee or a 2-month-old Plus/Premium
   subscription, and **100 unique plays from highly engaged, age-checked players in 60 days** [S46][S47][S48]. A game
   with no content rating has restricted playability for everyone [S45]. **This is the biggest structural change to
   plan for.**
9. **Measure from day one.** Log onboarding funnel steps and economy events with `AnalyticsService` [S51][S52]. Put
   tunables in **Configs** so they can change live [S8]. Run **Experiments** (A/B tests, 14–60 days) once daily active
   users exceed about 1,000 [S7].
10. **Live ops cadence on Roblox is fast.** Roblox suggests minor updates every 1–2 weeks and major ones every 2–3
    months [S16]. The leading volleyball game shipped about one update a week for nearly two years [S56].

---

## 1. How Roblox discovery works (2025–2026)

### 1.1 Surfaces

| Surface | What decides it | Notes |
|---|---|---|
| **Home: Recommended for You (RFY)** | A personalized algorithm, retrieval then ranking [S1] | The main source of organic traffic. Each user sees about 100 games picked from all eligible games [S2]. |
| Home: Continue Playing, Friends, Sponsored, Curated, Standout, Live Events | History, friends, ads, hand curation [S1] | Return visits through *Continue* don't count as RFY impressions [S2]. |
| **Search** | Relevance to the query and metadata, now semantic ("food games") [S1] | Search ads exist [S11]. |
| **Charts (Discover)** | Several sorts. "Top Playing Now" ranks by live concurrent users (CCU), global since 2025-04-29 [S6]. | The exact criteria for other charts (Top Trending, Up-and-Coming) are not public. A commenter says Up-and-Coming holds games of about 10K–200K CCU [S6] **[Unverified]**. A *Trending Events* chart needs a public event with ≥1,000 RSVPs that started within 7 days [S12]. |
| **Roblox Moments** | A short-form clip feed (beta, 13+) with a "Join" button on each clip [S10] | The Captures API lets a game prompt players to clip its peak moments [S10]. A big spike or a block-out is a natural fit. |
| Off-platform featuring | Roblox picks events or updates to feature, based on DAU growth, playtime, retention and monetization [S12] | Submit at least 7 days before the event [S12]. |

### 1.2 What the RFY algorithm rewards [Doc]

Roblox publishes the signals [S1][S2]. Each is measured **only on users who joined organically from RFY**. Users
first acquired through ads are excluded for good, even if they later return through Home [S2].

**Most important:**
- **Play-through rate (PTR):** the share of people who play after seeing the game in RFY.
- **First-play bounce rate** (negative): averaged over two windows, under 60 s and 61–180 s.
- **Play days per user:** over Day 1, Days 2–7 (out of 6 possible days) and Days 8–28.
- **Playtime per user:** capped at **60 minutes per user, per game, per day**.

**Important:**
- Intentional co-play days per user (joins, invites, private servers).
- Qualified play sessions per user (filters out accidental clicks).
- Spend days per user, and Robux spent per user.

**Mechanics of ranking:**
- "There is no single signal that determines ranking" [S2].
- Signals are **per-user averages**, so smaller games aren't penalized for size [S1].
- New games don't wait 28 days. Early signals apply immediately. Retrieval needs only "a very low minimum number of
  plays from any source", and ranking tests the game daily on a small set of users [S2].
- There is **no penalty for a weak start**: a moving window recalibrates [S2].
- The engine explores, then expands: it tests new user cohorts and widens distribution if they engage, retain and
  spend [S1].
- Roblox says it is tuning RFY toward **long-term retention**, and return visits are a strong signal [S3].

**Deprioritized** [S1][S2]: leading with giveaways or metadata implying monetary rewards; metadata that doesn't
match the game; games that "closely resemble existing games"; policy violations. The Creator Dashboard shows a
daily banner when exposure is reduced [S2].

> **For Project NET:** "closely resemble existing games" applies to us. We replicate a known game's mechanics, so
> the name, art, thumbnails and presentation must be clearly our own. The game should also have its own hook, such
> as the coverage-map technique or the replay system.

### 1.3 Qualified play-through rate (qPTR)

- **Definition [Doc]:** "qualified plays divided by impressions from home page recommendations" [S4].
- It is the metric used to judge thumbnails. It differs from raw PTR because a click that bounces immediately is not
  a qualified play.
- A temporary dip after a burst of homepage traffic is normal [S3].

### 1.4 Thumbnails, icons and A/B testing

**Required:** a custom thumbnail. Default-only thumbnails are **not eligible** for homepage impressions [S1].

**Thumbnail specs [S4]:**
- 16:9, ideally 1920×1080. Other ratios are stretched.
- Up to 10 images or videos per detail page.
- Video thumbnails (3 uploads per month) must show authentic gameplay, with no voice-overs or claims. They don't play
  on Xbox, PlayStation or VR.
- Keep text away from the bottom edge, where player-count metadata covers it.

**Thumbnail personalization (the built-in A/B test) [S4]:**
- Activate **2–5** thumbnails. Each is shown to random users, then the winner per user segment gets more impressions.
- Roblox reports an **average +8.5% qPTR**, and up to +50% for some games.
- Keep several active rather than picking one winner.
- Upload a new set with each major update, then leave it alone until the next update.
- Roblox staff advise keeping variants for **at least 7 days** between changes [S3].
- The performance table shows impressions, qualified plays, average playtime and PTR per thumbnail.

**Icons [S5]:**
- Square, at least 512×512.
- Check legibility at about 150×150, where it is often shown.
- One icon per locale. No icon A/B testing is documented.

**In-game A/B tests (Experiments) [S7][S8]:**
- Test config values or matchmaking settings, with up to 2 variants plus a control.
- Each test runs **14–60 days**.
- Default metrics: D1/D7 retention, playtime, ARPU (average revenue per user), payer conversion and session time.
  Custom metrics can come from your own analytics events.
- Games under about **1,000 DAU** "might struggle to get useful data"; staff advise that games under about 500 DAU
  grow first.
- APIs: `ConfigService:GetConfigForPlayerAsync(player)` then `snapshot:GetValue(key)`. The `GetValue` call is what
  enrolls a player, so call it only where the feature is used.
- Experiments starting after 2026-11-17 keep a player's assignment across sessions [S7].

**Ads [S11]:**
- Ads Manager runs Sponsored tiles on Home and in search, with auto-bidding and cost-per-play reporting.
- Ad-acquired users don't change RFY ranking, but a *Plays* campaign "can help a game get considered" for RFY.
- Roblox recommends spending **earned** Robux, not purchased Robux, on ads, because the exchange rate is better [S16].

---

## 2. First-time user experience (FTUE) for a fast competitive game

### 2.1 What Roblox recommends [Doc]

- Onboarding is judged by **D1 retention** and onboarding-goal completion. Its goals are:
  - teach the controls and the core loop;
  - get to the fun quickly;
  - end on a "moment of joy" [S13].
- Keep early XP thresholds **low** so players level up quickly [S13].
- Get users "to the fun within 5 minutes", and keep the FTUE short [S17].
- Don't gate fun behind progression. Keep tutorials short and interactive [S16].
- Three techniques [S14]:
  - **Visual cues:** arrows, glow, trails.
  - **Contextual (just-in-time) tutorials:** triggered by the first occurrence of a situation.
  - **Timed hints:** shown only to players who are stuck. One example highlighted a button at 11 s because most
    players found it within 10 s.
- Most Roblox users play on **mobile**. Design UI mobile-first, prefer icons over text, and lean on familiar
  conventions [S18].
- The audience includes "tourists" who hop between games and "locals" who stick to a few. Most engaged players are
  locals who started as tourists [S18].

### 2.2 What competitors do [3P]

- **The leading volleyball game** added a **tutorial lobby** that new players are teleported to (its Update 71)
  [S57].
  - **Ranked, pro servers, codes and the top rarity tiers are gated behind reaching level 15**; a reviewer
    explains the gate as making sure players "know the rules" [S57][S71].
  - An **AFK lobby** pays soft currency every 2 minutes [S57].
  - It offers many small modes (1v1, 2v2, 3v3, 4v4, 6v6, "mini 1v1") [S57][S56].
  - A reviewer praised "comprehensive" tutorials and "simple controls" on every device [S64].
- **The mechanics-reference game (SPIKED)** recommends keyboard and mouse and calls mobile support a work in
  progress [S58]. Its peak was about 3K CCU, against several hundred thousand for the leader (§5.1). Mobile reach is
  one plausible factor, but this is **not proven**.

### 2.3 Recommendations for Project NET (time-to-first-fun budget)

| Time | What the player should experience |
|---|---|
| 0–10 s | Spawn on a practice court with a ball already coming at them. A single on-screen prompt says how to receive. Nothing to read first. |
| 10–45 s | Contextual prompts in this order: receive → set → charged jump → spike. Each appears when the situation first occurs (a ball comes to you, a teammate's ball is set to you). Timed hints appear only if a step stalls for about 8–10 s. |
| 45–90 s | Drop into a **bot match**, a short game to around 7 points, alongside other new players or bots. Celebrate the first point won: sound, camera, a level-up. |
| 2–5 min | First level-up. Show one short-term goal (a daily quest), one mid-term goal (the next unlock) and one long-term goal (Ranked at level N). |

Other recommendations:
- **Skip-able, never blocking.** Experienced players who know the genre should skip straight to a match. Use the
  `AnalyticsService` onboarding funnel to see where players drop off [S51].
- **Practice mode stays available.** A solo court with a ball machine and adjustable bots, a "serve receive" drill
  and a "spike vs block" drill. The roadmap already wants a practice mode, so this counts double.
- **Bots for empty servers.** Every match starts immediately and is filled with bots. A joining human replaces a bot
  at the next dead ball [S31]. Label bots honestly.
- **Input.** The mechanics are keyboard-and-mouse-heavy (charged actions, camera aim). Before a public launch we need
  a touch layout (charge buttons, aim assist on sets and receives) and gamepad bindings [S18]. The roadmap defers
  this. It is a launch blocker, not polish.
- **Readability for new players.** Show landing indicators on early serves. Consider simplifying hitboxes in the
  tutorial only.

---

## 3. Core loop, progression and retention

### 3.1 Loop structure (Roblox's three-part framing [S15])

| Layer | Project NET today | Missing piece |
|---|---|---|
| Minute-to-minute | Move, charge jump, receive / set / spike / block / dive, stamina | Done (feel-tuning ongoing) |
| Most repeated set | Rallies: 3–8 touches per point | Done |
| **Progression engine** | **None** | Levels and XP, unlocks, quests, a season pass, ranked. Roblox warns that a game without progression is "repetitive, boring, and shallow" [S15]. |

### 3.2 Progression building blocks

- **Account level and XP.** Earn XP per match, per win and per good play (a perfect receive, a kill, a block). Keep
  the early curve steep (levels 1–5 in the first session) [S13], then flatten it.
  - Use level to **gate complexity, not power**: unlock Ranked, techniques and harder modes gradually. The leading
    volleyball game gates Ranked at level 15 [S57].
- **Quests [S20].** Dailies are short tasks that fit in one session and give modest rewards. Weeklies are harder and
  pay more. Achievements (badges) are long-term goals.
  - Mix at least three mission categories, for example *receive 10 balls*, *win a 3v3*, *play with a party member* [S19].
  - The social category also feeds the co-play signal.
- **Daily login reward.** A small soft-currency drip. Roblox's analytics guidance ties dailies to habitual logins
  [S20]. Never make streak loss punishing.
- **Season pass [S19][S21]:**
  - About **1 month** long, about **10 tiers** to start, with a gap of a week or more between seasons.
  - A free track for all; the premium track is a superset of it.
  - Double XP in the final week as a catch-up.
  - Missions must **never require hard currency** [S19].
  - Retire the final reward after the season for exclusivity.
  - Subscriptions may require extra tasks after payment for battle passes, which is an explicit exemption [S35].
- **Cosmetic unlocks.** Ball trails, spike and serve effects, court celebrations, emotes, jersey colours, and a
  player card with a title. These are safe to earn *and* to sell.
- **Mastery tracks.** Per-position mastery (setter, spiker, libero, blocker) with cosmetic rewards. The leading
  volleyball game uses per-style mastery tracks [S55].

### 3.3 Ranked ladders and rating

Lessons from a long-running Roblox volleyball game's public changelog [S30] (a different game from SPIKED):
- It used a starting rating of 800, Elo-based.
- A **separate rating per format**: its 6v6 queue got "a separate 6v6 rating".
- **Leaver penalties.** A mid-match leave cost 40 Elo, later replaced by a stacking 10-minute queue lockout,
  extended to pre-game leaves.
- **Rage-quit compensation.** The leading team gets 75% or 50% of the win Elo when the other team quits.
- **Rejoin** support for ranked games.
- **Kicks for intentional losing.**
- **Duo queue.** Party members land on the same team; it once had a bug that split them.
- A **top-50 leaderboard**.
- **Normalized avatars and animations in ranked** for readability: default R15, oversized accessories removed,
  non-standard spike animations replaced. Our GDD already normalizes avatar size.

Ranked in the leading volleyball game [3P]:
- Queues for 1v1 through 6v6, with 5 placement games per mode [S57].
- Seasons start every 4–6 weeks (Season 1 on 2025-03-01, Season 20 on 2026-11-07) [S56].
- Ranked pays spins as tier rewards [S55].
- A **Champion League** adds tiers above the top rank [S56].

**Recommended design:**
- **Rating:** Glicko-2 or OpenSkill (TrueSkill-like, team-aware, handles 6v6 parties). Both have public Luau
  implementations on the DevForum [S28][S29] **[Unverified: I did not read those posts; review the code before use]**.
- **Display** a tier and division, mapped from a conservative skill estimate such as μ − 2σ. **Store** the raw rating
  separately.
- **Placements:** 5 matches with large uncertainty.
- **Soft reset each season:** compress toward the mean and raise the uncertainty.
- **Separate ratings** for solo, 2v2, 3v3 and 6v6.
- **Ranked readiness gate:** turn on a ranked queue only when the median wait at peak is under about 60 s. Otherwise
  run scheduled ranked windows (for example, evenings) or tournament events. **[My recommendation, not sourced]**
- **Bots never play in ranked.**

### 3.4 Matchmaking, parties and lobbies (technical patterns)

**Built-in matchmaking [S24][S9]:**
- Roblox scores eligible servers with weighted signals (latency, age group, language and others) and puts the player
  in the best one.
- **Custom attributes and signals**, such as a skill rating from your data store, can be added. Roblox announced at
  RDC 2025 that this is coming to every experience natively.
- Matchmaking configs can be A/B tested (one matchmaking experiment at a time) [S7].
- **Good for:** casual public servers. Keep friends together; weight by skill lightly.

**Cross-server queue (the classic pattern) [S25][S26]:**
- The lobby place pushes queue tickets into a `MemoryStoreService` queue or sorted map. Each ticket holds the party
  id, size, rating, region and enqueue time.
- A matcher, run on a lobby server holding a lease, pulls tickets, builds teams, then calls
  `TeleportService:TeleportAsync(matchPlaceId, players, options)` with `options.ReservedServerId` set.
- The first teleport with a new id creates the reserved server [S26].
- Wrap the teleport in `pcall` and retry. Also handle `TeleportInitFailed`, which can fire after a call that looked
  successful [S26].
- **Teleport data is visible to the client** [S26]. Pass only a match id; the match server reads the roster from
  MemoryStore.
- Set *Access Control for Places* to "Secure within universe only". Roblox calls this "the most critical setting for
  preventing teleport-based exploits" [S26].

MemoryStore limits [S25]:
- Memory: `64 KB + 1.2 KB × users`.
- Requests: `1000 + 120 × CCU` units per minute.
- Max 32 KB per value.
- Default expiry: 45 days.
- MemoryStore data is ephemeral. **Ratings belong in DataStores**, and MemoryStore only for the queue.

**Parties [S27]:**
- `Player.PartyId` (empty if not in a party), `SocialService:GetPlayersByPartyId`, `SocialService:GetPartyAsync`.
- `GetPartyAsync` returns members across *all* servers of the experience, so it can pull a scattered party together.
- The API works only in published games, not in Studio playtests [S27].
- There is no API to invite or kick party members.

**Lobby:**
- One place with queue pads (Casual 6v6, small-team modes, Ranked, Practice), cosmetics display and an in-world shop.
- It doubles as the pre-play purchase moment [S22].
- The AFK-reward lobby is a known retention trick in the leading volleyball game [S57]. But AFK playtime may inflate
  playtime without real engagement. Treat it with care **[Opinion]**.

### 3.5 Social features

- Design for group play and avoid anything that splits friends across servers [S16][S18].
- Co-play is a ranking signal [S1].
- Free private servers (or a low price) work for teams and scrims [S39].
- A "join friend" button and a party team lock (§3.4) keep groups together.
- Clubs or teams with a shared tag, if we ever build guilds. Roblox lists guilds and trading as typical "major
  updates" [S23].
- **Chat context (2026).** Age checks are required for chat worldwide since 2026-01-07. Users chat with their own
  age band and the bands next to it; under-16s can't chat with adults by default [S49]. Kids accounts have chat off
  by default [S46].
  - Do not rely on text chat for team coordination. Build **quick-chat or ping wheels**, for example "I've got it",
    "Set me", "Block left".

---

## 4. Monetization on Roblox

### 4.1 The instruments

| Instrument | What it is | Key facts |
|---|---|---|
| **Game passes** | One-time purchase of a permanent privilege [S33] | Creators get 70% of in-game purchases (implied by the Plus example: a 100-Robux item pays 70 [S38]). <br>Check `UserOwnsGamePassAsync` each time it matters; don't cache it in saves. <br>**Free trials** (one game session) became available to players on 2026-12-02 [S33]. <br>Cross-game sales end 2026-05-30 [S33]. |
| **Developer products** | Repeatable purchases (currency, consumables) [S34] | `ProcessReceipt` is set once, on the server. Return `PurchaseGranted` only after granting and saving; return `NotProcessedYet` otherwise, and Roblox retries. <br>Never grant on `PromptProductPurchaseFinished`. <br>Track purchase history yourself. |
| **Subscriptions** | Monthly in-experience benefit [S35] | Robux price ≥49, or local-currency tiers $2.99–$14.99. <br>Payout: 70% for Robux; for local currency, 70% in month 1 then 100% after. <br>Benefits must be identical across platforms. Up to 50 per game. |
| **Private servers** | Free or a monthly Robux fee [S39] | Plus subscribers get paid private servers free, and the creator earns up to 100 Robux per subscriber per month from their time in them [S38][S39]. |
| **Premium Payouts** | *Deprecated* 2025-07-24, replaced by **Creator Rewards** [S36] | Creator Rewards pays **5 Robux per day** when an "Active Spender" (≥$9.99 spent in 60 days) plays your game 10+ minutes as one of their first three games that day. <br>**Audience Expansion** pays 35% of a new or returning user's first $100 of spend in 60 days, if the game averages 100+ DAU [S37]. |
| **Roblox Plus** (platform subscription) | Players get discounts; creators get bonuses [S38] | Roblox funds the discount (10–20%). <br>Creators get 250 Robux per month for a subscriber's first 3 months when the subscription is bought through their game (`PromptRobloxSubscriptionPurchase`). <br>Creators get 10% of Robux transfers prompted in-game. |
| **Rewarded video ads** | Player opts in to watch an ad for a reward [S40] | The game must be public, average ≥2,000 unique visitors a month, and have an approved maturity questionnaire. <br>The publisher needs ID verification and 2-step verification. <br>**The reward must be an existing developer product** that is normally sold. It must be granted on completion and not randomized. Ads must never gate progress. |
| **Immersive ads** | Ad units placed in the 3D world [S32] | They fit court-side boards naturally. No revenue split is published. |
| **UGC / catalog** | Avatar items sold through the Marketplace [S32] | The game owner gets a commission on catalog items bought inside the experience. A route for team jerseys as avatar items. **[Rate not published on the page I read]** |
| **Paid access** | Pay to enter [S32] | Not suitable for a free-to-play sports game. Useful only for a closed beta. |
| **Managed pricing** | Price optimization plus regional pricing [S41] | Regional prices are bounded at 30–100% of the default. New items are enrolled by default. **Hard-coded prices block opt-in.** |
| **DevEx** | Cashing out Robux | +8.5% for all creators, announced 2025-09 [S9]. <br>A further **+42%** on qualifying spend by age-checked US players 18+ in eligible R15 games, from 2026-06-08 [S44]. Full eligibility is **[Unverified]**. |

### 4.2 What fits a competitive sports game without pay-to-win

**Do:**
- **Cosmetics:**
  - **Visible:** ball skins, spike / serve / block VFX trails, celebration emotes, jerseys and court themes for
    private servers.
  - **Account:** player-card frames and name colours.
- **A season pass** with a free track and a premium track. Rewards are cosmetics, soft currency and XP boosts. No
  power.
- **A VIP game pass:** cosmetic chat tag, extra loadout preset slots, private-server admin commands (scoreboard
  control, custom rules), a soft-currency or XP multiplier in **casual only**.
- **Subscriptions:** monthly cosmetic drop, a daily currency stipend, free private-server perks.
- **Private servers** for teams, cheap or free. Private-server owner tools: tournament rules, bots on or off, replay
  export.
- **Rewarded video ads:** watch to double the post-match soft currency, or get a free reroll *of a cosmetic*. Only
  where the reward is a product we already sell [S40].
- **Contextual offers** at natural breaks: between matches, in the lobby, on the loading screen. **Never mid-rally**
  [S22].
- **A starter pack** shown after the first session, not on the first load [S22].

**Don't:**
- **No stat-boosting items for Robux:** power, hitbox, stamina, or Zone build-up.
- **Don't sell technique rolls,** directly or through Robux-buyable currency, if techniques change outcomes in ranked.
- **Don't make Premium or Plus a paywall** for gameplay [S36].

**What players tolerate and resent, in this genre [3P]:**
- The leading volleyball game: a reviewer called purchases "purely aesthetic" and the core "completely accessible
  without spending any Robux" [S64].
  - Yet its main progression is a **gacha for styles and abilities with stat effects**. Odds run from 62.5% common
    down to 0.005% for top tiers, with pity at 50, 200 and 400 spins and weekend double-luck events [S55].
  - Gems, which buy lucky spins, come mainly from Robux packs, plus top-tier ranked rewards and occasional codes
    [S55].
  - A comparison blog says the game "can get expensive if you chase rebirths" and premium packs [S63].
- Community observations on a leading anime soccer game [S65] **[3P, unsourced community read]**:
  - players feel "locked out of the meta" when strong characters sit behind luck;
  - nerfs after a purchase feel like bait-and-switch;
  - there is a "pay-to-win perception" after some patches.
- In the dodgeball-style hit (Blade Ball), early **abilities cost about 300 coins at 7 coins per knockout**, i.e. 80+
  games. Analysts flagged this grind as friction [S61].
  - About **90% of its revenue** came from currency purchases and premium case rolls [S61].
  - Its benchmark: conversion above 0.5% and about 10 Robux ARPDAU (average revenue per daily active user) count as
    high on Roblox [S61].

### 4.3 Project NET-specific risk: techniques and rolls

GDD §3.12 defines **Techniques** as gacha rolls with rarities (94% common passives of +1–5% power, hitbox or receive)
that cost in-game currency. If that currency can ever be bought with Robux:

1. **Policy.** It becomes a *paid random item* [S42][S43]. We would need to:
   - show every outcome with numeric odds summing to exactly 100% before purchase;
   - use a labelled "Info" / "Details" button (a bare (i) icon is not enough);
   - show numeric effects of any luck boost;
   - handle each user's `ArePaidRandomItemsRestricted` and `IsPaidItemTradingAllowed`. Restricted users need an
     alternative: a free path, a fixed order, direct sale at expected value, hiding, or blocking.
2. **Fairness.** Stat passives plus outcome-changing techniques bought with money is pay-to-win in a skill game.

**Options:**

| Option | What it means | Assessment |
|---|---|---|
| **A** | Techniques are earned only: soft currency from play, never from Robux | Simplest. No policy burden. |
| **B** | Ranked uses a **standard loadout**: everyone picks from the same full technique list, and passives are disabled. Gacha stays casual-only. | The leading volleyball game *does* gate top rarities by level and runs a separate competitive tier, but it does not normalize loadouts. This would be our differentiator. |
| **C** | Sell technique *cosmetics* (a visual variant of the coverage map or freeze effect), not the techniques themselves | Keeps all revenue on the expression side. |

**Recommendation: B + C, with A for casual.**

---

## 5. Competitive sports-game lessons (public sources)

### 5.1 Reference numbers (trackers; snapshot dates matter)

| Game | Numbers | Source |
|---|---|---|
| Leading volleyball game (created 2024-12-17) | 4.2B visits, peak 435.8K CCU, about 37.5K CCU at snapshot, 95.09% likes, 6M favourites (snapshot 2026-12-03) | [S54] [3P] |
| Same game, earlier | 3.08B visits, about 87.3K CCU (late March 2026); about 62 major updates in about 15 months | [S62] [3P] |
| SPIKED (MOMENTXM, created 2024-05-09) | 20.6M visits, all-time peak 2,985 CCU (2025-01-25), about 110–150 recent daily peaks, 93.4% likes | [S58] [3P] |
| Blade Ball (2023) | 15K → 100K+ CCU in 3 days; peak 418K+; about 10-minute average session; 850M TikTok hashtag views | [S61] [3P, citing trackers] |
| Leading anime soccer game | "Peaked at 1M CCU, ~$5M/month, sold for over $3M" | [S62] **[Unverified: single source]** |
| Sports category | About 500M hours played in 2024 (+26% YoY); average sports player is about 18 | [S62] **[Unverified: secondary source]** |

### 5.2 What players liked

- **Simple controls with a high skill ceiling.** Readable spikes, blocks that need you to "read the opposing
  spiker's timing" [S63][S64].
- **Short, many modes.** From 1v1 up to 6v6, plus novelty and challenge modes (chaos, hardcore, mini 1v1,
  tournaments) [S56][S57].
- **Fast queues** at high CCU [S63].
- **Weekly updates.** The leading volleyball game ships every Saturday [S56]. Blade Ball's weekly content plus a
  500K-member Discord sustained it [S61].
- **Short duels and clip-able moments** that spread on TikTok and YouTube [S61][S70]. This is why the Captures API
  and replays matter for us.
- **Seasonal ranked resets** as a recurring goal [S63].

### 5.3 What players disliked or what hurt games

- **Gacha-locked meta and nerfs after purchases** [S65]; **grind walls** for abilities [S61].
- **Server instability at peak** [S64].
- **Mobile disadvantage** for advanced techniques [S64]. SPIKED's own page calls mobile a work in progress [S58].
- **Matchmaking quality at the extremes of the rating range,** and bugs splitting parties [S30].
- **IP takedowns:**
  - A big Roblox football game was removed after an NFL DMCA over team logos (2021). Its sequel was hit again in
    March 2025 [S66].
  - Anime games using franchise assets were removed after a rights-holder partnership [S67].
  - The leading volleyball game dropped an anime name from its title in Feb 2025. The stated reason was "broader
    vision" [S68]; an IP motive is **[Unverified]**.
- **Lesson:** names, logos, character likenesses and ability names from any franchise are a takedown risk. Our
  "mechanics only" rule is correct and should extend to thumbnails and descriptions (no "Haikyuu-inspired" keyword
  stuffing; metadata mismatch is also penalized [S1]).

### 5.4 Design patterns worth adopting (mechanics, not names)

- **Positions** with distinct toolkits and a pre-match role pick [S57][S62].
- **Level-gated access** to Ranked and complex systems [S57].
- **Pity systems,** if any randomness remains. They are a policy-covered "probability modifier", so disclose them
  [S42].
- **Ranked readability:** normalize avatars and replace non-standard animations [S30].
- **Separate ratings per format,** leaver penalties, rejoin [S30].
- **Event-limited cosmetics** and rotating limited items create urgency [S56][S23].

---

## 6. Live ops

### 6.1 Cadence

| Source | Cadence |
|---|---|
| Roblox [S16] | Minor updates every 1–2 weeks; major every 2–3 months; keep a 6–12-month roadmap |
| Roblox [S17] | Smaller updates every 2–4 weeks; bigger ones every 2–3 months |
| Roblox [S23] | "Weekly to monthly" content |
| Leading volleyball game [S56] | Weekly (Saturdays), about 95 updates in under 2 years. Limited styles run about 2 weeks; ranked seasons start every 4–6 weeks. |

**Proposed for Project NET after launch:**
- Weekly: a small update (cosmetic drop or balance tweak).
- Every 4–6 weeks: a ranked season plus a season pass.
- Quarterly: a system update (new mode, clubs, tournaments).
- Seasonal events tied to holidays.

### 6.2 Events and announcements [S12]

- Create **Experience Events**: up to 10 live or upcoming at once. Players get "Notify Me" alerts.
- A public event that reaches **≥1,000 RSVPs** within 7 days of starting can enter the Trending Events chart.
- **Update announcements:** 60 characters, at most once every 3 days. Make them specific; avoid "bug fixes".
- Submit big events for off-platform featuring ≥7 days ahead.
- Event ideas for us:
  - a weekend tournament bracket;
  - "double XP for parties", which also feeds the co-play signal;
  - a seasonal court theme;
  - a community-designed jersey contest, a UGC-style event [S23].

### 6.3 Community

- Run a Discord and a Roblox community (group). Roblox recommends a moderated chat server and listening for the
  *reasons* behind feedback [S16][S23].
- Codes are standard in this genre. The leading volleyball game gives codes about 10 spins each [S55].
  - Keep code rewards small. Codes "go public within minutes" [S65].
  - Codes gated at level N keep alt farming down [S57].
- Patch notes go in-game, on Discord and in update announcements.

### 6.4 Analytics [S51][S52]

All events are **server-only** and work only in published games [S51].

| Event type | API | Use for Project NET |
|---|---|---|
| Onboarding funnel | `AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name)` | Joined → first touch → first receive → first set → first spike → first bot match started → first point won → match finished → level 2 |
| Recurring funnels | `LogFunnelStepEvent(player, funnelName, sessionId, step, name)` | Queue funnel: pad → matched → teleported → match complete. Shop funnel: opened → viewed → bought. |
| Economy | `LogEconomyEvent` (log after success) | Coins sources (match, win, quest, ad) and sinks |
| Custom | Custom events, ≤100 names | Rally length, touches per rally, technique uses, leaver rate, queue wait, bot share per match |

**Limits [S52]:**
- `120 + 20 × CCU` requests per minute.
- 3 custom fields; values beyond 8,000 combined are grouped as "Other".
- 10 funnels, 100 steps each.
- 10 economy resource types.
- Data shows up after about 24 h.

**Tuning loop:**
1. Analytics shows a leak.
2. Change a **Config** value live; changes reach servers within about 5 minutes [S8].
3. Once DAU allows, confirm it with an **Experiment** [S7].

**Benchmarks (with caveats):** GameAnalytics' 2025 Roblox report covers only games using its SDK [S53]:
- Median D1 retention is about 8–11% for games averaging 7–24-minute sessions; top-quartile D1 is about 10–14%.
- Median daily playtime per user is about 16.8 min.
- Roblox's own dashboard has benchmark sets for similar games, but they don't affect recommendations [S2].
- Treat these as order-of-magnitude only.

---

## 7. Launch checklist: what Project NET needs before a public launch (ordered)

> The current roadmap is **prototype scope** (no meta, UI, currency or anti-exploit). This list is what comes after
> the human signs off on the prototype. Each item depends on the ones above it.

**A. Identity and compliance (blockers; nothing ships without these)**

1. **Original identity.** Our own name, logo, icon, thumbnails, ability names and copy. No franchise or competitor
   names in metadata. Accurate description [S1][S66][S67].
2. **Content maturity questionnaire** completed. Unrated games have restricted playability for everyone [S45].
   Aim for Minimal or Mild.
3. **Kids & Select plan** (under-16 audience):
   - the creator account is ID-verified with 2-step verification on;
   - a refundable fee or a 2-month-old Plus/Premium subscription;
   - track progress to 100 engaged plays in 60 days under Publish Settings → Manage Audience [S46].
   - No social-hangout features or free drawing, which are excluded by default [S47].
4. **Monetization compliance designed in.** Either no paid randomness (preferred), or full odds disclosure plus
   `PolicyService` handling [S42].
   - `ProcessReceipt` must be idempotent and saved before returning `PurchaseGranted` [S34].
   - No hard-coded prices, so managed pricing works [S41].

**B. Game quality (D1 drivers)**

5. **Stability and performance.** 60 fps with 12 players on a mid-range phone; no script errors; graceful
   reconnect. Ranked rejoin later [S30].
6. **Server-side validation for a competitive game.** The prototype skips anti-exploit, but a public competitive game
   can't. Evaluate Roblox **Server Authority** (client prediction plus rollback, built for competitive and
   ball-physics games) against our own validation [S50].
7. **Mobile and gamepad controls** with charge and aim helpers. Most users are on mobile [S18].
8. **FTUE** as in §2.3: a real touch within 10 s, a bot match within about 90 s, a first level-up within 5 min,
   skippable. Onboarding funnel events in place [S51].
9. **Bots fill every match** and give way to joining humans. **Practice mode** with drills [S31].

**C. Retention systems**

10. **Persistence.** DataStore with session locking (already in the GDD) and data versioning; MemoryStore only for
    ephemeral state [S25].
11. **Progression v1.** Account level and XP with a fast early curve; daily and weekly quests; badges; cosmetic
    unlocks [S13][S19][S20].
12. **Social v1.** Party-aware team placement (`PartyId`) [S27]; join-a-friend; **free or cheap private servers**
    with owner tools [S39]; quick-chat pings (chat is age-gated [S49]).
13. **Casual matchmaking.** Built-in matchmaking with custom signals (party size, light skill weighting), or a
    MemoryStore queue → `ReservedServerId` teleport with retries and secure place access control [S24][S26].

**D. Store page and discovery**

14. **Icon:** 512×512 that reads at 150 px [S5].
15. **Thumbnails:** 3–5 for personalization (gameplay moments: a spike over the block, a diving save, the
    coverage-map freeze) [S4].
16. **A gameplay video thumbnail.** No claims or voice-over [S4].
17. **Localized title and description** for the top regions [S5].

**E. Instrumentation and tuning**

18. **Analytics:** economy, funnel and custom events (rally length, leavers, queue wait, bot share) [S52].
19. **Gameplay tunables** for live ops (rewards, XP curve, bot difficulty) moved behind **Configs** [S8]. They stay
    mirrored in `Config.luau` as defaults, per our standards.

**F. Monetization v1 (cosmetic-first)**

20. A cosmetic shop.
21. A VIP pass (no power).
22. A starter pack, offered after the first session [S22].
23. A season pass with a free track [S19].
24. Rewarded video ads once eligible, at ≥2,000 monthly visitors [S40].
25. Premium/Plus prompt where natural, never a paywall [S36][S38].

**G. Community and soft launch**

26. **Discord and a Roblox community group.** Codes system (level-gated, small rewards) [S57][S65].
27. **Closed playtest:** paid-access beta or private-server invites. Fix the onboarding leaks first [S32].
28. **Soft launch:**
    - a small *Plays* Ads Manager campaign paid with earned Robux, to seed RFY consideration [S11][S16];
    - watch qPTR, bounce under 60 s, D1 and playtime per user for 1–2 weeks [S1];
    - iterate on thumbnails and the FTUE.

**H. Competitive layer (only when CCU supports it)**

29. **Ranked:**
    - turn on when queue times allow (§3.3);
    - Glicko-2 or OpenSkill; placements; per-format ratings;
    - leaver penalties; rejoin; a normalized ranked loadout;
    - a leaderboard; seasonal soft resets.
30. **Live-ops calendar:** a weekly patch, 4–6-week seasons, holiday events, and Experience Events with "Notify Me"
    [S12].
31. **Experiments:** A/B test the FTUE, rewards and matchmaking once DAU is ≥1,000 [S7].

---

## Sources

**Roblox official: discovery, promotion and analytics**
- [S1] Discovery: https://create.roblox.com/docs/discovery
- [S2] Discovery FAQ: https://create.roblox.com/docs/en-us/discovery-faq
- [S3] Roblox's 2025 Discovery Roadmap (DevForum, staff): https://devforum.roblox.com/t/roblox’s-2025-discovery-roadmap-and-ways-to-reach-and-engage-your-audience/3557533
- [S4] Thumbnails and personalization: https://create.roblox.com/docs/production/promotion/thumbnails
- [S5] Experience icons: https://create.roblox.com/docs/production/publishing/experience-icons
- [S6] "Top Playing Now" on Charts (DevForum, staff): https://devforum.roblox.com/t/introducing-top-playing-now-on-charts/3529809
- [S7] Experiments: https://create.roblox.com/docs/production/experiments
- [S8] Configs and experiments launch (DevForum, staff, 2025-11-06): https://devforum.roblox.com/t/live-now-use-configs-and-experiments-to-grow-your-game-faster/4051385
- [S9] RDC 2025 announcements: https://about.roblox.com/newsroom/2025/09/roblox-rdc-2025
- [S10] Roblox Moments: https://about.roblox.com/newsroom/2025/09/roblox-moments-user-generated-discovery
- [S11] Ads Manager: https://create.roblox.com/docs/production/promotion/ads-manager
- [S12] Experience events and updates: https://create.roblox.com/docs/production/promotion/experience-events
- [S17] Retention analytics: https://create.roblox.com/docs/production/analytics/retention
- [S51] Funnel events: https://create.roblox.com/docs/production/analytics/funnel-events
- [S52] Analytics event types and limits: https://create.roblox.com/docs/production/analytics/event-types

**Roblox official: game design guides**
- [S13] Onboarding: https://create.roblox.com/docs/production/game-design/onboarding
- [S14] Onboarding techniques: https://create.roblox.com/docs/en-us/production/game-design/onboarding-techniques
- [S15] Core loops: https://create.roblox.com/docs/en-us/production/game-design/core-loops
- [S16] Recommended strategies: https://create.roblox.com/docs/get-started/strategies
- [S18] Design for Roblox: https://create.roblox.com/docs/en-us/production/game-design/design-for-roblox
- [S19] Season pass design: https://create.roblox.com/docs/en-us/production/game-design/season-pass-design
- [S20] Quest design: https://create.roblox.com/docs/en-us/production/game-design/introduction-to-quest-design
- [S21] Monetization foundations: https://create.roblox.com/docs/en-us/production/game-design/monetization-foundations
- [S22] Contextual purchases: https://create.roblox.com/docs/en-us/production/game-design/contextual-purchases
- [S23] LiveOps essentials: https://create.roblox.com/docs/en-us/production/game-design/liveops-essentials

**Roblox official: engine and services**
- [S24] Matchmaking: https://create.roblox.com/docs/matchmaking
- [S25] Memory stores: https://create.roblox.com/docs/cloud-services/memorystores
- [S26] Teleport between places: https://create.roblox.com/docs/projects/teleport
- [S27] Party API (DevForum, staff, 2025-06-03; read through a mirror): https://devforum.roblox.com/t/party-api-is-here-enable-connected-player-experiences-and-drive-deeper-engagement/3676068
- [S50] Server Authority (2026-07-09): https://about.roblox.com/newsroom/2026/07/creating-responsive-cheat-resistant-games-roblox-server-authority

**Roblox official: monetization**
- [S32] Monetization overview: https://create.roblox.com/docs/en-us/production/monetization
- [S33] Game passes: https://create.roblox.com/docs/production/monetization/game-passes
- [S34] Developer products: https://create.roblox.com/docs/production/monetization/developer-products
- [S35] Subscriptions: https://create.roblox.com/docs/production/monetization/subscriptions
- [S36] Engagement-based payouts (deprecated): https://create.roblox.com/docs/production/monetization/engagement-based-payouts
- [S37] Creator Rewards: https://create.roblox.com/docs/creator-rewards
- [S38] Roblox Plus: https://create.roblox.com/docs/en-us/production/monetization/roblox-plus
- [S39] Private servers: https://create.roblox.com/docs/production/monetization/private-servers
- [S40] Rewarded video ads: https://create.roblox.com/docs/production/promotion/rewarded-video-ads
- [S41] Managed pricing: https://create.roblox.com/docs/production/monetization/managed-pricing
- [S44] DevEx +42% for qualifying 18+ spend (2026-04-30): https://about.roblox.com/newsroom/2026/04/roblox-fuels-high-fidelity-games-over-18-players-increases-qualifying-devex-rate-42

**Roblox official: policy, age and safety**
- [S42] Paid random items guidelines: https://create.roblox.com/docs/production/monetization/paid-random-items
- [S43] Randomized virtual items policy: https://create.roblox.com/docs/production/monetization/randomized-virtual-items-policy
- [S45] Content maturity: https://create.roblox.com/docs/production/promotion/content-maturity
- [S46] Roblox Kids and Select (publishing requirements): https://create.roblox.com/docs/production/publishing/kids-and-select
- [S47] Kids and Select announcement (2026-04-13): https://about.roblox.com/newsroom/2026/04/introducing-roblox-kids-and-select-accounts
- [S48] Kids and Select global launch (2026-06-16): https://about.roblox.com/newsroom/2026/06/age-based-roblox-kids-and-select-accounts-now-globally-available
- [S49] Age checks required to chat (2026-01-07): https://about.roblox.com/newsroom/2026/01/roblox-age-checks-required-to-chat

**Community and developer posts**
- [S28] OpenSkill for Roblox (DevForum; not read): https://devforum.roblox.com/t/openskill-a-skill-based-rating-system-for-matchmaking/1571168
- [S29] Glicko-2 Lua implementation (DevForum; not read): https://devforum.roblox.com/t/a-lua-implementation-of-the-glicko-2-rating-algorithm-for-skill-based-matchmaking/1442673
- [S30] Volleyball 4.2 changelog (DevForum): https://devforum.roblox.com/t/volleyball-42-changelog/829696
- [S31] Initial fanbase for a multiplayer-only game (DevForum thread): https://devforum.roblox.com/t/how-to-build-an-initial-fanbase-for-a-multiplayer-dependent-game-stuck-at-zero-players/4779143

**Third-party data and analysis**
- [S53] GameAnalytics 2025 Roblox report: https://www.gameanalytics.com/cn/reports/2025-roblox-report
- [S54] Volleyball Legends stats (RoTrends): https://rotrends.com/game/6931042565
- [S55] Volleyball Legends spins and pity (fan guide): https://rblxguide.com/games/volleyball-legends/updates/lucky-spins-guide
- [S56] Volleyball Legends update log (fan guide): https://rblxguide.com/games/volleyball-legends/update-log
- [S57] Volleyball Legends beginner's guide (fan guide): https://rblxguide.com/games/volleyball-legends/updates/beginners-guide
- [S58] SPIKED stats (Rolimons): https://www.rolimons.com/game/17435076424
- [S59] SPIKED weapons tier list (its odds don't sum to 100%; treat as unverified): https://www.ofzenandcomputing.com/spiked-weapons-tier-list/
- [S60] SPIKED mechanics guide: https://www.ifanzine.com/spiked-game-mechanics/
- [S61] Naavik on Blade Ball: https://naavik.co/digest/blade-ball-ugc-success/
- [S62] RoWatcher on sports games: https://rowatcher.com/news/sports-games-on-roblox-a-billion-visit-opportunity-hiding-in-plain-sight
- [S63] Blue Lock Rivals vs Volleyball Legends (blog): https://earnaldo.com/blog/blue-lock-rivals-vs-volleyball-legends
- [S64] Volleyball Legends review (SUPERJUMP): https://www.superjumpmagazine.com/roblox-volleyball-legends-review/
- [S65] Blue Lock Rivals developer notes (Zelvorn Studios; community observations): https://zelvornstudios.com/blue-lock-rivals/
- [S66] Football Fusion and the NFL DMCA: https://www.distractify.com/p/what-happened-to-football-fusion
- [S67] Anime games and DMCA (Sportskeeda): https://www.sportskeeda.com/roblox-news/news-roblox-enforces-dmca-anime-games-face-danger
- [S68] Haikyuu Legends renamed (Noleep): https://noleep.com/en/?p=1991
- [S69] GameAnalytics, Anime Dimensions growth: https://www.gameanalytics.com/blog/making-the-leap-from-100-players-to-10-million
- [S70] GameAnalytics, Dead Rails and the hit makers formula: https://gameanalytics.com/blog/dead-rails-and-the-hit-makers-formula
- [S71] Haikyuu Legends ranked guide (Sportskeeda): https://www.sportskeeda.com/roblox-news/haikyuu-legends-ranked-mode-guide

**Found but not read** (DevForum was redirecting to a maintenance page during this research):
- 5 tips on thumbnail personalization: https://devforum.roblox.com/t/5-tips-from-roblox-staff-to-get-the-most-out-of-thumbnail-personalization/3471689
- New publishing requirements and evaluation process: https://devforum.roblox.com/t/new-publishing-requirements-evaluation-process-for-games/4573166
- Age check requirement to chat now live globally: https://devforum.roblox.com/t/age-check-requirement-to-chat-now-live-globally/4226101

### Unverified or open items
- The exact criteria for the Top Trending and Up-and-Coming charts (not published).
- Which viewers are eligible to *see* rewarded video ads (the page lists only publisher and game requirements).
- The UGC catalog commission rate for in-experience sales.
- The full eligibility rules for the +42% DevEx rate.
- Blue Lock Rivals revenue, CCU and sale figures (a single secondary source).
- Why Volleyball Legends was renamed (official: "broader vision").
- SPIKED's weapon odds and how rerolls are paid for.
- Any connection between mobile support and SPIKED's lower CCU.
