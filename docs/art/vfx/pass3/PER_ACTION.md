# Each action gets its own effect (T-251)

**Human, 10:3x PM PST Dec 7 (master prompt):** "afterwards adjust the visual effect for the action a receive and a set and a spike all have the same effect and it over reacts for sets for example why the burst for just setting the ball? think about the impact of each action and how it looks from other players perspective"

## Why every touch looks the same today (measured)

`SpikeFxModel.touchView` keeps the **ImpactBurst** layer (the star) whenever `FeedbackMath` says `burst`, which it does for
**every** kind. The tier rows only scale and recolour it: Set perfect 1.8/4, Receive 1.6/4, and so on. The rows' shape flags
(`Ring`, `Flat`) add a ring on top, but they never remove the star. So a set plays a smaller pink-less copy of the spike's
star burst. That is the over-reaction the human means.

## The rule

**An effect's size follows how much the touch changes the ball, and how much it matters to the rally.**

| | Touch time | Ball out (real) | What an onlooker notices | Source |
|---|---|---|---|---|
| Set | 54–74 ms; the ball sinks 3–7 cm into the fingers | 2.9–7.4 m/s | the hands and the arc; a good set is *quiet* | [CPA study](https://ojs.ub.uni-konstanz.de/cpa/article/view/1508/1363), [coaching](https://volleyexpert.com/how-to-set-a-volleyball-without-noise) |
| Forearm pass | rebound off a still, angled platform ("does not swing arms") | ≈ the ball's own speed, redirected | a flat thump; the body under the ball | [UGA](https://open.online.uga.edu/volleyball/chapter/passing), [USAV](https://usavolleyball.org/resource/five-keys-to-better-passing/) |
| Dig / dive | the platform under the ball, the body to the floor | absorbs a hard ball | the body hitting the floor | [AOCV](https://www.theartofcoachingvolleyball.com/floor-work-for-defenders-the-collapse-dig/) |
| Spike | 16–27 ms, ≈ 416 N | 13.4 m/s (high school; elite much faster) | the whip and the crack | [PMC10499142](https://pmc.ncbi.nlm.nih.gov/articles/PMC10499142) |
| Stuff block | a wall; the ball goes straight down on the hitter's side | the spike, reversed | decisive for both teams | [jargon](https://en.wikipedia.org/wiki/Volleyball_jargon) |
| Float serve | short, stiff hand, no spin | 15–18 m/s | the wobble in flight, not the contact | [PMC7739636](https://pmc.ncbi.nlm.nih.gov/articles/PMC7739636) |

How other games and studios apply the same idea:

- **Smash:** a hit that does no damage gets 0 hitlag ([wiki](https://www.ssbwiki.com/Hitlag)).
- **Riot:** "the amount of attention an ability grabs should match its level of importance", and basic hits never look like ultimates ([Riot](https://www.leagueoflegends.com/en-us/news/dev/clarity-in-league/)).
- **Valorant:** characters always read clearly ([Riot tech](https://technology.riotgames.com/node/110)).
- **Mario Tennis:** tells shots apart by colour and trail, not by burst size ([wiki](https://mariowiki.com/Chance_Shot)).
- **Volleyball Legends:** saves its loud effects for special spikes.

**So only the spike, the jump serve and the stuff block burst.** Sets, receives and floats get small effects shaped like what
really happens, and the sound plus the animation carry the rest.

## Per action

"Own" is the toucher's screen. "Others" is every other player (teammates and opponents). Others never get a white core (R5).
Sizes are peak studs for the perfect / top tier; the lower tiers scale down by the row's `Size`.

| Action | Own view | Others | White | Particles |
|---|---|---|---|---|
| **Set** | **No burst, no ring.** **Perfect:** 2 tiny glints at the fingertips (0.3 studs, 0.12 s, set mint) + a thin set-colour **ribbon** on the outgoing ball for 0.25 s (the Trail, set palette, width 0.35). **Good:** the ribbon only (0.2 s). **Late:** nothing (the sound and the hands do it). | Perfect: the ribbon at 0.6 width (it replaces the public perfect sparkle). Good / late: nothing. | no | ≤ 2 + 1 trail |
| **Receive** (forearm pass) | One **flat ring in the platform's plane** (oriented by the outgoing direction), 1.2 → 2.0 studs by incoming speed, 0.16 s; + 2 **sideways puffs** off the forearms (`puff_2x2`, 0.8 studs, receive orange, alpha 0.6). **No star, no sparks.** Late: the ring only, alpha 0.5. | The ring only, × 0.6, 0.14 s. | no | 3 |
| **Dig** (a hard ball, top incoming tier) | The receive ring at 2.0–2.5 + 3 short streaks pointing **back along the incoming direction** (the energy absorbed). | The ring, × 0.6. | no | ≤ 6 |
| **Dive** | The ring as for its incoming speed + **floor dust** at the landing (3–5 puffs, 1–1.5 studs, 0.35 s, a neutral beige, low on the floor). | The ring + 3 dust puffs. | no | ≤ 8 |
| **Spike** | T-250's needle burst (5.5 studs, 0.22 s, aimed along the ball) + white core. Perfect: + the thin ring and the floor ring. Good: needles + sparks, no ring. Late: the needles at × 0.6, no sparks, no ring. | The needles × 0.55, ≤ 5 particles, 0.18 s; never lingering on the ball's path. | own only | ≤ 12 |
| **Jump serve** | Spike class at × 0.8 (needles ≈ 4.4 studs), no floor ring. | × 0.55. | own only | ≤ 10 |
| **Float serve** | A small sharp pop at the hand: the needle sheet's first drawing at 0.9 studs, 0.1 s, serve blue-grey. **No trail** (the float has to stay readable). | The pop × 0.6. | no | 1 |
| **Stuff block** | The band in the net plane (T-188's Band, 3.5 × 1.2) + 4–6 streaks back toward the attacker; white core. | **The same at × 0.6:** a stuff is decisive for both teams. | own only | ≤ 10 |
| **Soft block touch** | A small band 1.5 × 0.6, 0.12 s. | The same at × 0.7: both teams need to know a touch happened. | no | 1–2 |
| **Feint / tip** | Treated like a set: nothing but the hands and the sound. | Nothing. | no | 0 |

**The clutter rule:** in a rally (3 touches a side, 12 players), only the attack bursts. If a set and a receive burst
as well, the spike stops standing out.
