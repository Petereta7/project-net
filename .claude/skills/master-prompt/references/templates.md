# Task templates (before → after)

Read only the section for your task type. Bold slots are required; the rest only when the user or the context supplies
them. Examples mark guesses `[assumption]` and open questions `[ask]`; they never invent facts. The examples use
Project NET (a Roblox volleyball game) but the slots are general.

Contents
1. Code change / bug fix in an existing repo (5.1)
2. New feature or app build (5.2)
3. Research / analysis (5.3)
4. Writing: docs, emails, copy (5.4)
5. Visual / design / game art / VFX (5.5)
6. Data / spreadsheet (5.6)
7. Planning / decision-making (5.7)
8. Tuning / balance: a behaviour that should change by a measurable amount (5.8)

Source tags like [S2] refer to the source list in `docs/research/library/prompting/expansion_patterns.md`.


Each template lists the slots to add to a one-line request. **Bold** slots are required; the rest are added only when the
user or the context supplies them. The examples show `[assumption]` and `[ask]` markers; never invented facts.

### 5.1 Code change / bug fix in an existing repo

Slots: **symptom (observed vs expected)** · **where to look** (a path the user named, or "find it") · reproduction ·
**definition of fixed + check to run** · scope lock (what mustn't change; no drive-by refactors) · constraints the repo
can't show (decisions, banned libraries) · evidence to report.
Sources: Claude Code's "fix the login bug" → "…look at token refresh in src/auth/, write a failing test that reproduces it,
then fix it" [S2]; overengineering guard [S1]; investigate before answering [S1]; GPT-4.1 "use your tools… do NOT guess" [S6].

**Before:** `the ball sometimes goes through the net`

**After:**
```
Bug: during play the ball sometimes passes through the net instead of being stopped by it. I haven't pinned
down when it happens. [ask: does it happen on fast spikes only, or also on slow balls?]

Investigate first: read the ball physics and net collision code before proposing anything; don't guess at the cause.
Find a reproduction (a failing test in the project's test setup, if the ball logic is testable outside Studio) before fixing.

Done when:
- a test reproduces the pass-through and now passes
- the project's full check command passes (see CLAUDE.md)
- no gameplay numbers change, apart from any added to the config file the docs designate for them

Scope: fix this bug only; no refactors or extra features. If the root cause needs a design decision, stop and describe
the options. Report the root cause in 2–3 sentences, the diff summary, and the check output.
```
(Note what is *not* there: no invented file names, no guessed tunneling cause. "Speed-related tunneling" would be a
hypothesis for the model to test, not a fact to state.)

### 5.2 New feature or app build

Slots: **product surface** (the screens, components, data and actions the user named) · **context of use** (who, when, why) ·
**constraints and taste** (stack, existing patterns to follow, named exclusions, "no new libraries") · **ambition level** ·
**definition of done + how to verify** (run it, screenshot it, tests) · out of scope.
Sources: v0's "Build [surface]. Used by [who], in [what moment], to [what outcome]" [S22]; Claude Code's "follow the pattern in
HotDogWidget.php… no new libraries" [S2]; "go beyond the basics" [S1]; "be ambitious: …" [S2]; Lovable's "Only change the
orders page…" [S21]; GPT-5's frontend rubric [S7].

**Before:** `make a settings menu`

**After:**
```
Build an in-game settings menu. [assumption: player-facing, opened from the HUD; correct me if it's a dev/debug menu]

Surface: [ask: which settings? Proposed default: audio volume and camera sensitivity, since those are the only
tunables I can see players needing] with save on change, a reset-to-defaults button, and close on Escape / back button.
Used by: players mid-session. [assumption: PC, mobile and console, so it must work with touch, gamepad and mouse]

Follow the project's existing UI patterns and architecture docs; read them before writing code. No new dependencies.
Be ambitious about states: empty/default, saving, and failure to save should each have a visible state.

Done when: the menu opens and closes on all three input types, settings persist across rejoin, and the project's
check command passes. Verify in a playtest if one is available; otherwise say exactly what was not verified.
Out of scope [assumption]: key rebinding, graphics settings.
```
(Every input type, platform and setting above is either the user's or bracketed. The user can delete a bracket
instead of having to discover a hidden invented requirement.)

### 5.3 Research / analysis

Slots: **decision the research serves** · **the question(s), broken into dimensions** · scope (time window, geography, source
types, what's already known) · **source standard** (primary over secondary, cite URLs, cross-check key claims) · **output
shape** (table for comparisons, length, headers) · confidence and uncertainty reporting · unstated dimensions marked open.
Sources: OpenAI deep-research rewriter: list "key attributes or dimensions", "do not invent", request tables explicitly,
headers, source priority [S17]; Claude: "Provide clear success criteria… verify information across multiple sources…
competing hypotheses… confidence levels" [S1]; Willison: ask for options first [S18].

**Before:** `research how other volleyball games handle spiking`

**After:**
```
I'm deciding how spiking should feel in our Roblox volleyball game, and I want to learn from how other volleyball
games handle it (mechanics only; we won't copy assets, names or UI).

Questions:
1. What inputs trigger a spike (timing windows, aim control, charge) in notable volleyball games, Roblox and
   non-Roblox? [assumption: 4–8 games is enough]
2. How do they balance spike power against blocks and digs?
3. What do players praise or complain about (reviews, forums, patch notes)?

Sources: prefer official docs, patch notes and gameplay footage descriptions over listicles; cite a URL for every claim;
flag anything supported by a single source. Platform, era and budget: no specific constraint.

Output: a comparison table (game × input, timing window, aim, counterplay), then 5 design takeaways with confidence
(high/med/low), then open questions. About 800–1200 words. [assumption: length; adjust if you want a short brief]
```

### 5.4 Writing (docs, emails, copy)

Slots: **audience and their prior knowledge** · **purpose / the one action or takeaway wanted** · **key facts to include (verbatim
from the user)** · voice (quote the user's tone words; offer a sample of their writing if one exists) · **length and format** ·
channel constraints (subject line, TTS, character limits) · what not to claim.
Sources: CO-STAR (Context, Objective, Style, Tone, Audience, Response) [S29]; the Workspace "Persona · Task · Context · Format"
template [S11]; Weng: name the audience [S20]; Claude: give the reason behind format rules (the TTS example) [S1];
Boonstra: "3-paragraph blog post about the top 5…" over "a blog post about…" [S10]; Opus 5: calibrate document length,
"do not pad" [S3].

**Before:** `write an email to the team about the playtest friday`

**After:**
```
Write an email from me to the team about the playtest on Friday.
Purpose: get people to show up and know what to test. Key facts: the playtest is Friday [ask: time and where/how to join?].
[ask: what should testers focus on? Leave a clearly marked placeholder if unknown]
Audience: the team, who know the game; no need to explain basics.
Voice: mine. [assumption: casual and direct, as in my message; paste one of my past team emails if you have one]
No corporate phrasing.
Format: a subject line plus a short body [assumption: under ~120 words]; the date/time and join info on their own
lines so they're easy to scan.
Don't add facts I haven't given (prizes, durations, attendees); use [brackets] for anything missing.
```

### 5.5 Visual / design / game-art work

Slots: **subject and intended use** (where it appears, at what size, on what platform) · **style described in words, not just
named** · composition/camera · palette and lighting · text in the image (quoted, with position) · **technical spec** (resolution,
aspect ratio, format, transparent background, frame grid, file budget) · **readability/consistency constraints** (silhouette at small
size, matches the existing set) · named exclusions · for edits: **what to preserve**.
Sources: Google, "Describe the scene, don't just list keywords"; templates; "provide context and intent"; semantic negatives [S24];
OpenAI image guide: "scene, subject, details, and constraints"; "Name the subject and intended use"; quote required text;
list "the details to preserve" for edits [S23b]; Claude Opus 5.5 named exclusions [S3]; Lovable: "bold, saturated colors" beats
"colorful" [S21].

**Before:** `make a cool spike effect`

**After:**
```
Create a VFX flipbook for the moment a player spikes the ball in our anime-style volleyball game
[observed: "anime-style" is from the project docs, not from the request].
Intended use: a Roblox ParticleEmitter flipbook played at the ball contact point, seen from a third-person camera
at mid distance, including on phone screens.

Look: a sharp, directional impact burst (a radial slash plus speed lines) that reads as "fast and heavy".
[assumption: palette follows the existing VFX set; if there is none, white core with one saturated accent]
Readability: the shape must read at small on-screen sizes; no thin detail that disappears on mobile; flash-safe
(no full-screen white frames).
Spec: [ask or use the project's VFX conventions: sheet size, frame grid, frame count, transparent background].
Avoid: generic soft glows, rainbow gradients, lens-flare clichés.
Deliver: the sheet plus the emitter settings, and check it against the project's VFX validator if one exists.
```

### 5.6 Data / spreadsheet work

Slots: **the data's location and shape** (file, sheet, ranges and columns, named exactly as the user gave them, or "inspect first") ·
**the question or transformation** · definitions (what counts as X; how to treat blanks, duplicates and outliers) · **output** (new
column, pivot, chart, summary; keep formulas live or not) · **checks** (row counts before and after, totals reconcile, spot-check
rows) · don't silently drop or alter source data.
Sources: Copilot in Excel: "Name the columns or ranges you want Copilot to work with" [S30]; Gemini: supply the source
data and answer from it [S9]; Boonstra: use structured output and schemas for extraction [S10]; Claude Code: give a check
with evidence [S2]; CO-STAR author: validate generated groups against the rows [S29].

**Before:** `clean up the playtest feedback sheet and tell me what people liked`

**After:**
```
Using the playtest feedback sheet I've attached: [observed after inspecting it, not assumed: list the columns]

1. Clean: trim whitespace, remove exact duplicate rows, and normalise obvious spelling variants of the same answer.
   Don't delete rows with blank fields; flag them. Keep the original sheet untouched and write the cleaned copy to a new sheet.
2. Analyse: group the free-text comments into themes (what players liked; what they disliked), with counts per theme and
   2 representative quotes each, copied verbatim.
3. Checks: report row counts before and after cleaning, and how many rows were flagged; make the theme counts sum to the
   number of comments classified.
Output: the cleaned sheet, plus a short summary table (theme, count, example quote) and 3 takeaways.
[assumption: one comment can count toward several themes; say so if you choose otherwise]
```

### 5.7 Planning / decision-making

Slots: **the decision, and when it must be made** · **options already on the table (the user's)** and whether new ones are welcome ·
**criteria and their weights (the user's)** or a request to propose criteria · constraints (time, budget, people, hard rules) ·
**output** (recommendation first, trade-off table, risks, what would change the call) · stop after the plan, without executing.
Sources: Willison: "options first" [S18]; Claude: "When the user asks for ideas, options, or a plan, give them that and stop" [S3,
Sonnet 5.5]; Claude Code: interview to spec [S2]; Mollick: ask for many options, iterate [S23]; Hylak's brief: "explain everything
that you've tried that didn't work" [S16]; metaprompt: justification before score [S31].

**Before:** `should we do ranked mode or tournaments next`

**After:**
```
Help me decide what to build next: a ranked mode or tournaments. [ask: when does this need deciding, and is
"neither, do X instead" acceptable?]

Context: [what the game currently has, from the design docs; read them]. Team size, time available: [ask].
Criteria: [assumption: player retention, build effort, risk to existing matchmaking, fit with the design doc;
tell me if the weights differ].

Output:
1. A recommendation in two sentences.
2. A trade-off table (option × criterion), with the reasoning given before each score.
3. The top 3 risks for the recommended option and how to de-risk them.
4. What new information would flip the decision.
Plan only: don't start implementing anything.
```

### 5.8 Tuning / balance (a behaviour that should change by a measurable amount)

Slots: **the behaviour and the direction** ("bots should block more") · **which metric means "more"** (ask if several
fit; propose the one the project already measures) · **what is already known** (flags or values that were tried and
parked; read the decision log first) · **the guard metrics that must not get worse** (and the margin, declared before the
run) · **how it is measured** (the project's sim / A-B method, the baseline it compares against) · scope (which side of
the system changes; what must stay fixed) · **whether it ships** (behind a flag at 0, the user decides on the flip).
Use `--kind task` for the linter. Source: the code-fix template plus the measurement rules in research (§5.1 items 1, 7).

**Before:** `bots should block more`

**After (abridged):**
```
bots should block more

Context: read the parked block flags and their results in the decision log first, so you don't retry a dead end.
Investigate first: show where blocks are lost today (no jump, late jump, wrong spot, too few blockers), with numbers.
Scope: the bots' block decisions only; the player's block mechanics stay as they are. Behind a new flag at 0.
Done when: the project's A/B run against the current default shows the block metric up (interval above 0), the guard
metrics (dig %, side-out %) are not worse beyond margins declared before the run, and the full check passes.
Report the before / after table; I decide whether the flag goes on.
Questions: 1. "More" = block touches (recommended), block jumps, or stuff blocks?
```

