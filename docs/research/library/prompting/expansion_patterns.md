# Expanding a short request into an excellent Claude prompt — field-tested patterns

Research date: 2026-12-05. Every claim carries a source tag like [S3]; the sources are listed at the end.
Tags: **[Claude]** means Anthropic guidance for current Claude models. **[X-model]** means a lesson from OpenAI or Google
guidance, or from independent research, that carries over to Claude; it is labelled so that it can be weighed. **[Heuristic]**
means my own synthesis, with no single source behind it.

---

## 0. The rewrite in one screen

A good expansion adds **only what the model cannot see or infer**: the goal behind the request, the audience, scope,
the facts the user already gave, a definition of done, and a check to run. It does **not** add tricks (personas, threats, caps,
"think step by step") or invented requirements. [Claude S1, S2; X-model S8, S12, S13, S14]

Rewrite algorithm (to apply in order):

1. **Classify** the request: code-fix, build, research, writing, visual, data or plan (section 5).
2. **Extract the user's facts verbatim**: names, numbers, files, audience, tone words, deadlines. These are untouchable (section 3).
3. **Find the gaps that change the output**: who it is for, what "done" means, scope, format, constraints. For each gap,
   decide whether to *ask*, *assume and label*, or *leave open* (section 2).
4. **Add the missing slots** from the task template, filling each one only from the user's facts, the visible context
   (repo, files, conversation) or an explicitly labelled assumption.
5. **Add a quality bar**: concrete acceptance criteria plus a check the model can run or apply. Use ambition language
   only when the user wants the fuller version (section 4).
6. **Prune.** Delete anything the model would already do or could find by itself, any duplicated instruction and any emphasis.
   Then apply the colleague test: *"Show your prompt to a colleague with minimal context on the task... If they'd be confused,
   Claude will be too."* [S1]
7. **Output** the rewritten prompt, plus a short *Assumptions* list the user can correct. Ask at most 1–3 questions, and
   only for gaps that block the work.

Universal skeleton (drop any slot that is empty; Markdown headings or XML tags both work, but use one style
consistently [S9]):

```
<goal>   What to produce, and why (the purpose behind it). </goal>
<context> Facts from the user, verbatim; pointers to files and data; what has been tried. </context>
<scope>  In scope / out of scope; what must not change. </scope>
<done>   Acceptance criteria, plus the check to run and the evidence to report back. </done>
<format> Output shape, length and audience. </format>
<assumptions> Labelled guesses the user can correct (or "open: no constraint"). </assumptions>
```

This is essentially Brockman/Hylak's *goal → return format → warnings → context dump* brief [S15, S16], with two changes:
"warnings" becomes positive scope statements, and a *done/check* slot is added, which Anthropic's Claude Code guidance
treats as the single highest-leverage addition [S2].

---

## 1. What the sources agree on (the evidence base)

| Pattern | Evidence / source |
|---|---|
| Be explicit about the output and about the scope you want. Claude will not infer "do more" from a vague prompt. | "If you want Claude to do more than the task strictly requires, explicitly request it" [Claude S1]. Claude "tends to read a request conservatively and build the smallest thing that satisfies it" [Claude S2]. |
| Give the reason behind each rule. | "Claude can generalize from the explanation." Example: the TTS reason for "no ellipses" [Claude S1]. |
| Tell the model what to do, not what to avoid. | Use "smoothly flowing prose paragraphs" rather than "Do not use markdown" [Claude S1]. "Instructions over constraints" [X-model S10]. Weng: "specify what to do" [X-model S20]. Semantic negatives in image prompts [X-model S24]. |
| Name the file, describe the symptom and say what "fixed" looks like. | Claude Code's table of "instead of / try" examples [Claude S2]. |
| Give the model a pass/fail check, and ask for evidence. | "Give Claude something it can run that comes back pass or fail"; ask for "the command it ran and its output" [Claude S2]. |
| Only write down what the model can't see. | "Could it find this by reading the code? Would it actually go and look? If both are yes, leave it out." [Claude S2] |
| Context beats tricks. | Hylak: "Give a ton of context… 10x that"; "I don't instruct it on the *how* — only the *what*" [X-model S16]. Willison: "context is king" [X-model S18]. |
| Emphasis (CAPS/CRITICAL) now hurts more than it helps. | "Soften any aggressive language… 'Use this tool when...'" [Claude S1]. "Piling on emphasis mostly makes Claude over-apply the rule" [Claude S2]. GPT-4.1: avoid all-caps and incentives [X-model S6]. |
| Personas do not raise accuracy. | Expert personas give "no consistent accuracy boost", tested on 6 models [X-model S13]. They still help tone and presentation. |
| Threats and tips do nothing. | "Threatening or tipping a model generally has no significant effect" [X-model S14]. |
| "Think step by step" gives little on reasoning models. | CoT gives "only marginal, if any, gains" for reasoning models and costs time [X-model S12]. On Claude, "think hard/be thorough" are "ordinary prompt text"; effort is the real control [Claude S2]. |
| Contradictions are costly. | GPT-5 "spends reasoning tokens trying to reconcile conflicts" [X-model S7]. GPT-4.1 follows the later instruction [X-model S6]. |
| More instructions means lower adherence. | The best frontier models reach only 68% at 500 instructions, with a bias toward earlier instructions [X-model S25]. Reasoning degrades well below the maximum context length [X-model S26]. |
| Prompts that are too short are the common failure. | Workspace's most successful prompts "average around 21 words", while user prompts are "usually less than nine words" [X-model S11]. |
| Structured enhancement measurably helps, on real tasks. | Anthropic's prompt improver: +30% accuracy on multilabel classification and 100% word-count adherence on summarisation [Claude S4]. v0: specific prompts were ~30–40% faster, produced fewer lines of code and needed fewer follow-up prompts [X-model S22]. |
| Prompting effects are contingent. | Politeness and format constraints help on some tasks and hurt on others [X-model S27]. Test the rewrite rules, don't assume them. |

---

## 2. Ask a clarifying question, or state an assumption?

The research shows a real trade-off: models that ask often "over-clarify and prolong interactions", while models that assume
are "more prone to misaligning with user intent". The best results came from tuning prompts against three signals:
**incorrect assumptions, repeated questions and irrelevant questions** [X-model S28]. Claude guidance for current models leans
toward proceeding: "Make routine judgment calls yourself, and check in only when different readings of the request would
lead to materially different work" [Claude S3, Opus 5].

**Decision rule** [Heuristic, built from S2, S3, S5, S17, S28]:

| Situation | Action |
|---|---|
| The gap can be filled by reading the repo, the files or the conversation | **Neither.** Tell the model to discover it ("read X first"). Never ask the user for something the model can look up. Claude's default: "using tools to discover any missing details instead of guessing" [S1]. |
| Different reasonable answers lead to **materially different work** (who the audience is, which of two architectures, which dataset) and a wrong guess is expensive | **Ask.** 1–3 questions, each multiple-choice with a recommended default. The OpenAI deep-research clarifier asks 2–3 [S17]; severity1 caps at 1–6, "only when genuinely vague" [S5]. |
| The gap matters, but a sensible default exists and a wrong guess is cheap to fix | **Assume, and label it** in an *Assumptions* list at the end of the rewritten prompt, so the user can veto it. |
| The gap is a preference the user hasn't stated (budget, length, style) and it doesn't block the work | **Leave it open.** Write "no specific constraint" / "open-ended" rather than inventing a value [S17]. |
| The user doesn't yet know what they want (a spec-shaped problem) | **Ask for an interview instead of a rewrite.** "Interview me until you could write the spec, then write it to SPEC.md" [S2]. Lovable: end with "Ask me any questions you need…" [S21]. |
| The action is irreversible or touches risky surfaces (payments, deploy, deletes) | **Ask**, or add a confirmation gate. Claude guidance keeps confirmation for "risky or destructive actions" even in autonomous prompts [S3, Opus 5.5]. |
| The user is exploring ("what would you improve here?") | **Don't over-expand.** A vague exploratory prompt "is completely fine" [S2]. |

Make questions cheap to answer: one line each, numbered, options listed, the default marked, and only questions whose
answers would change the output. Never send a question and a rewrite that depends on the answer in the same message;
either ask, or rewrite under labelled assumptions.

---

## 3. Keeping the user's voice and facts (fidelity rules)

What the sources say: "If the user has not provided a particular detail, do not invent one" and "state that they are open-ended or
default to 'no specific constraint'" [S17]. Bolt's enhancer must "preserve the core intent" [S19]. Claude's
"Never speculate about code you have not opened" [S1].

Rules [Heuristic, grounded in the sources above]:

1. **Verbatim carry-over.** Copy every name, number, file path, quote, audience and tone word from the request exactly. Don't
   normalise "kinda punchy" into "energetic"; quote it.
2. **No invented specifics.** Don't invent file names, function names, metrics, word counts, colours, deadlines, libraries or
   stakeholders. Where a slot needs one, write a *pointer* ("the auth module; find it by reading the repo") or a
   *placeholder* (`[audience?]`), or mark it open.
3. **Use the first person.** Write the rewrite as the user speaking ("I need…"), not as a third party describing the user [S17].
   This keeps their register.
4. **Keep their scope.** Don't add features, sections or deliverables the user didn't ask for. If an addition is clearly
   valuable, put it under *Optional / suggest at end*, not in the requirements. Claude's own guidance: "If you think one would
   help, mention it at the end instead of doing it" [S3, Sonnet 5.5].
5. **Label inferences.** Anything inferred from context (for example, "this repo uses Luau with selene") goes in the
   context block as *observed*, with its source. Anything guessed goes under *Assumptions*.
6. **Match the language.** Respond in the user's language unless they asked for another one [S17].
7. **Diff test.** After rewriting, list each requirement in the new prompt and point to its origin: user / visible context /
   labelled assumption / quality bar. Delete anything with no origin.

---

## 4. Length (diminishing returns) and quality-bar language

### How long should the rewrite be?

* The common failure is **too short**: the best Workspace prompts average ~21 words, while typical prompts run under 9 [S11]. Going
  from 1 line to a short paragraph is the biggest win (v0's A/B tests; the Claude Code before/after table) [S2, S22].
* The cost of **too long** is real: adherence falls as instruction count rises (68% at 500 instructions for the best model, with
  earlier instructions favoured) [S25]; reasoning degrades at lengths far below the context limit [S26]; on Opus 5,
  generic verification and thoroughness lines cause over-work [S3]; Gemini 3 wants prompts that are "direct", without
  "overly persuasive language" [S9].
* **Working budget** [Heuristic]:
  * Q&A or a quick edit: 1–3 sentences (often no rewrite at all; pass it through, like severity1's "most prompts pass through
    unchanged" [S5]).
  * Typical task: **60–200 words** of instructions.
  * Build or agentic spec: **200–400 words** of instructions. Anything bigger belongs in a file (SPEC.md, data, docs) that the
    prompt *points to*, not in the instructions.
  * Pasted context (logs, data, documents) doesn't count against the budget. Put it **first**, with instructions after it;
    "queries at the end can improve response quality by up to 30%" [S1]. Gemini says the same [S9]. GPT-4.1 does best with
    instructions both above and below long context [S6].
* Stop expanding once a slot would only restate a default the model already follows (see the "What you can stop doing" table [S2]).

### Quality-bar language that works

| Use | Example wording | Source / caveat |
|---|---|---|
| **Concrete acceptance criteria** (best) | "Done when: (1) the failing test passes, (2) the full suite is green, (3) no public API changes." | [S2] "say what 'fixed' looks like up front". |
| **A runnable check, plus evidence** | "Run `<check>` after the change and keep going until it passes; report the command and its output." | [S2] "ask Claude for evidence". |
| **Ambition plus a list** (when the user wants the fuller version) | "Be ambitious: empty and error states, the save flow wired up, keyboard navigation, not just the layout." | [S2] Claude Code: "One phrase that does still help is `be ambitious`". Name what "ambitious" includes. |
| **"Go beyond the basics"** (for open builds) | "Include as many relevant features and interactions as possible. Go beyond the basics to create a fully-featured implementation." | [S1] Anthropic's canonical before/after. Don't use it for narrow fixes. |
| **Scope lock** (narrow tasks) | "Deliver what was asked, at the scope intended… say so in a sentence and continue with the task as asked rather than quietly narrowing, widening, or transforming it." | [S3, Opus 5] |
| **Named exclusions** (taste/design) | "Do not use a cream or off-white background, italic accent words in headlines, numbered '01/02/03' section labels…" | [S3, Opus 5.5] says "avoid a generic AI look" "mostly swaps one default for another"; specific exclusions work. |
| **Self-check against stated criteria** | "Before you finish, verify your answer against [criteria]." | [S1] Helps most models; **drop it for Opus 5-class models**, which over-verify [S3]. Prefer a concrete check over a generic "double-check". |
| **General solution, not test-gaming** | "Implement a solution that works correctly for all valid inputs, not just the test cases… If any of the tests are incorrect, inform me." | [S1] |
| **Self-made rubric** (zero-to-one builds) | "First build a private 5–7 category rubric for an excellent result, then iterate until every category scores top marks." | [X-model S7] GPT-5 guide; untested on Claude, so use sparingly. |
| **Ask for volume, then select** (ideation) | "Give 30 options, then pick the 3 strongest and say why." | [X-model S23] Mollick: "Don't ask for 5 ideas, ask for 30." |

Language that **doesn't** reliably raise quality: "You are a world-class expert…" [S13], "this is very important to my
career / I'll tip $200" [S14], "think step by step / think harder / be thorough" on reasoning models (use effort instead) [S2, S12],
"keep going until done, don't be lazy" (causes over-work; give a check instead) [S2].

---

## 5. Expansion templates by task type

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

---

## 6. How existing prompt enhancers rewrite (what to borrow, what to avoid)

| Tool | What it does | Borrow | Avoid |
|---|---|---|---|
| **Anthropic Console prompt improver** (2024) [S4] | It ran 5 steps: (1) add a chain-of-thought section, (2) standardise examples into XML, (3) enrich examples with reasoning, (4) rewrite for clarity and fix grammar, (5) add prefill. It reported +30% accuracy and 100% word-count adherence. | Example standardisation; clear structure; iterate with feedback. | **Prefill is gone**: "Requests with prefilled assistant messages to these models return a 400 error" (Claude 4.6+) [S1]. A forced CoT section is redundant on reasoning models [S12]. The docs URL now redirects to the best-practices page. |
| **Anthropic metaprompt** [S31] | Plans the `<Inputs>` and `<Instructions Structure>` first; puts long variables BEFORE the instructions; puts variables in XML tags; asks for the justification before the score; adds a scratchpad only for complex tasks ("For simple tasks, omit this"). | All five rules. | Its very long few-shot style; rewrites should be shorter. |
| **bolt.new / bolt.diy enhancer** [S19] | The user prompt goes in `<original_prompt>`. Instructions: make it explicit, add relevant context and constraints, remove redundancy, preserve core intent, make it self-contained. Unclear prompts get guidance instead. The output is the enhanced prompt only. | Preserve intent; output only the prompt; handle invalid input separately. | "Senior principal architect" persona [S13]; "IMPORTANT… ONLY" caps; "add constraints" with no fidelity rule invites invented requirements. |
| **severity1 claude-code-prompt-improver** (UserPromptSubmit hook) [S5] | ~189 tokens per prompt to evaluate clarity. Clear prompts pass through; vague ones trigger research of the codebase first, then **1–6 grounded questions**, then execution. Bypass with the `*` prefix. | "Rarely intervene"; research before asking; questions grounded in the code; an escape hatch. | Asking things the repo could answer. |
| **OpenAI deep-research clarifier + rewriter** [S17] | The clarifier asks 2–3 concise questions. The rewriter maximises specificity, marks unstated dimensions as open, "do not invent", first person, asks explicitly for tables, headers and source priority, and keeps the language. | Nearly all of it; it's the best published fidelity spec. | Nothing notable. |
| **v0 guidance** [S22] | Surface + context of use + constraints/taste. A/B timings show fewer lines of code and fewer follow-ups. | The three-slot build template. | N/A |
| **Lovable** [S21] | Scope guardrails ("Only change the orders page…"), concrete UI vocabulary, one change at a time, a "ask me any questions" closer. | Scope lock; concrete taste words. | N/A |
| **Cursor (via the GPT-5 guide)** [S7] | Removed "maximize context understanding"-style prompts because they caused excess tool calls on small tasks; low verbosity for status and high verbosity for code; "act, then ask for acceptance". | Remove thoroughness boosters when the model already does it. | N/A |

---

## 7. Frameworks: what they are, and their actual evidence

| Framework | Slots | Evidence | Verdict |
|---|---|---|---|
| **CO-STAR** (Sheila Teo; GovTech Singapore GPT-4 competition winner, 2023) [S29] | Context, Objective, Style, Tone, Audience, Response | One competition win and single hand-judged examples; "no systematic testing or metrics". | A useful checklist for **writing** tasks. Style/Tone/Audience are the slots that short requests most often omit. |
| **CRISPE** (Matt Nigh, ChatGPT3-Free-Prompt-List) [S32] | Capacity/Role, Insight, Statement, Personality, Experiment | The author's personal framework; no data. | Drop the "Capacity/Role" persona [S13]. "Experiment" (ask for several variants) is the useful part. |
| **RISEN** [S33] | Role, Instructions, Steps, End goal, Narrowing | Origin unclear; no studies cited. | "End goal" and "Narrowing" map onto *done* and *scope*. Steps are useful only when order matters [S1]. |
| **RTF** | Role, Task, Format | Undocumented. | Too thin: it lacks context and done-criteria. |
| **Brockman/Hylak o1 brief** [S15, S16] | Goal, Return format, Warnings, Context dump | Practitioner report (Hylak, latent.space, Jan 2025), endorsed by Brockman; no benchmark. | **The closest match to current guidance**: the what over the how, heavy context. Recast warnings as positive scope. |
| **Workspace PTCF** [S11] | Persona, Task, Context, Format | Google's usage observation (~21 words for successful prompts vs <9 typical). | A fine floor for chat prompts. |
| **GPT-4.1 skeleton** [S6] | Role/Objective, Instructions, Reasoning steps, Output format, Examples, Context, Final instructions | Internal SWE-bench: the 3 agentic reminders gave ~+20%, planning +4%. These were measured on **non-reasoning GPT-4.1** [X-model]. | For Claude, keep the structure and drop "keep going, don't stop" boosters (they cause over-work on current Claude [S2]). |

The bottom line: no framework has controlled evidence of beating "explicit goal + context + done-criteria + format". Use
framework slots as a **checklist of things that might be missing**, never as headings to fill.

---

## 8. Anti-patterns (what the rewriter must never do)

1. **ALL-CAPS / CRITICAL / MUST stacks.** Current Claude over-applies them: "piling on emphasis mostly makes Claude over-apply
   the rule" [S2]; "soften any aggressive language" [S1]. Hard rules belong in hooks or config, not shouting [S2].
2. **Invented constraints and specifics**: made-up file paths, word counts, colours, libraries, deadlines or "best practice" rules the
   user never stated. "If the user has not provided a particular detail, do not invent one" [S17].
3. **Bloated role preambles** ("You are a world-class senior principal 10x engineer with 20 years…"). They give no
   accuracy gain [S13] and cost tokens and attention. At most, one line of *situational* role, when tone matters.
4. **Incentives and threats** ("I'll tip $200", "my job depends on this"). No significant effect [S14].
5. **Reasoning incantations** ("think step by step", "think harder", "be thorough") on reasoning models. Marginal gains and
   extra cost [S12]; on Claude, effort is the control [S2]. Exception: specific *structure* for the thinking (e.g., "list hypotheses,
   then test each") can still help.
6. **Generic verification boilerplate** ("double-check everything", "use a subagent to verify"). It causes over-verification on
   Opus 5-class models [S3]. Replace it with a *specific* check.
7. **"Keep going, don't be lazy, loop until done"** boosters, carried over from older-model prompts. "More likely to cause over-work
   than fix a stall" [S2]. Cursor removed a similar line [S7].
8. **Restating what the model can see** (the repo layout, the conventions in CLAUDE.md, framework basics). Fails the "Could it
   find this by reading the code?" test [S2].
9. **Negative-only instructions** ("don't be generic", "no markdown") with no positive target [S1, S10]; and vague design
   negatives like "avoid an AI look", which "mostly swaps one default for another" [S3].
10. **Contradictions** introduced while expanding (e.g., "be concise" plus "cover everything in depth"). These are expensive for reasoning
    models [S7]; GPT-4.1 silently follows the later one [S6].
11. **Scope creep in the rewrite**: adding features, tests, docs or refactors the user didn't ask for. Put them under "optional,
    suggest at end" [S3].
12. **Over-asking**: questions the repo or files could answer, or more than ~3 questions for an ordinary task [S5, S17, S28].
13. **Prefill or format-forcing tricks** carried over from old guides. Prefill returns a 400 on Claude 4.6+ [S1].
14. **Framework theatre**: CO-STAR/RISEN headings filled with filler because the template had a slot.
15. **Changing the user's voice**: replacing their words with marketing or corporate register, or translating them into
    jargon [S17, first-person rule].
16. **Mixed delimiter styles** (XML in one part and Markdown headings in another) [S9]; JSON-wrapped documents in long context performed
    poorly for GPT-4.1 [S6].
17. **Over-expanding exploratory prompts.** "what would you improve in this file?" is fine as is [S2].

---

## 9. Checklist for the rewriter (paste into the skill)

```
[ ] Task type identified; template slots reviewed (not all filled)
[ ] Every user fact carried over verbatim; nothing invented (each line traces to: user / context / labelled assumption / quality bar)
[ ] Goal + why stated in one or two sentences
[ ] Scope: in / out / must-not-change
[ ] Done = concrete criteria + a runnable or applicable check + the evidence to report
[ ] Format + length + audience
[ ] Long context placed before instructions; one delimiter style
[ ] 0–3 questions, only for gaps that change the work materially and that the model can't look up; others → labelled assumptions or "open"
[ ] No caps/CRITICAL, persona boilerplate, tips/threats, "think step by step", generic "double-check", "don't stop" boosters
[ ] Ambition language only if the user wants the fuller version, and paired with a concrete list
[ ] Length within budget (≈60–200 words typical; ≤400 for builds); facts too big for that go in files the prompt points to
[ ] Colleague test: a capable stranger could execute it without asking you anything
```

---

## Sources

- **S1** [Claude] Anthropic, *Prompting best practices* (current models): be clear and direct; colleague test; "Go beyond the basics"; context/motivation (TTS ellipses); 3–5 examples; XML tags; long documents first ("up to 30 percent"); soften aggressive language; overengineering guard; avoid test-gaming; `investigate_before_answering`; research structure; frontend aesthetics; "verify your answer against [test criteria]"; prefill 400 error. https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices (also .md variant: https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices.md)
- **S2** [Claude] Anthropic, *Best practices for Claude Code*: "Tell Claude what it can't see"; "Write a specific prompt" before/after table; `be ambitious`; interview → SPEC.md; "Give Claude a check to run"; ask for evidence; five questions for unattended runs; "What you can stop doing" table (caps, think hard, keep going). https://code.claude.com/docs/en/best-practices.md
- **S3** [Claude] Model-specific guides. Opus 5 (verbosity, deliverable length, over-verification, scope prompt): https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5 · Opus 5.5 (named exclusions for design, early stops, confirmation for risky actions): https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5-5 · Sonnet 5.5 (initiative/scope, "give them that and stop", real-check prompt): https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5
- **S4** [Claude] Anthropic, *Improve your prompts in the developer console* (prompt improver, 5 steps, +30% / 100%): https://claude.com/resources/articles/prompt-improver (redirect from https://www.anthropic.com/news/prompt-improver). The old docs page https://docs.claude.com/en/docs/build-with-claude/prompt-engineering/prompt-improver now redirects (302) to S1. The prompt-library entry URLs (e.g. https://platform.claude.com/docs/en/resources/prompt-library/pii-purifier) also served the S1 page when fetched, so the library is no longer available as separate entries.
- **S5** [Claude community] severity1, *claude-code-prompt-improver* (UserPromptSubmit hook; pass-through; research → 1–6 questions; ~189 tokens): https://github.com/severity1/claude-code-prompt-improver · README: https://cdn.jsdelivr.net/gh/severity1/claude-code-prompt-improver@main/README.md
- **S6** [X-model] OpenAI, *GPT-4.1 Prompting Guide* (persistence/tool/planning reminders, ~20% SWE-bench gain, +4% planning; literal following; caps/incentives; instructions at top and bottom; JSON poor for docs): https://developers.openai.com/cookbook/examples/gpt4-1_prompting_guide
- **S7** [X-model] OpenAI, *GPT-5 prompting guide* (agentic eagerness, contradictions example, self-reflection rubric, Cursor lessons, metaprompting): https://developers.openai.com/cookbook/examples/gpt-5/gpt-5_prompting_guide
- **S8** [X-model] OpenAI, *Prompt engineering guide*, six strategies (clear instructions, reference text, subtasks, time to think, tools, test systematically), summarised at https://www.infoq.com/news/2023/12/openai-prompt-engineering/
- **S9** [X-model] Google, *Gemini API: Prompt design strategies* (clear and specific; few-shot; context; break down; Gemini 3: direct, one delimiter style, context first then instructions at end, "Based on the information above…"): https://aistudio.google.com/docs/prompting-strategies.md (redirect from https://ai.google.dev/gemini-api/docs/prompting-strategies)
- **S10** [X-model] Lee Boonstra, *Prompt Engineering* whitepaper (Google, 2025): best practices (examples, simplicity, be specific about output, instructions over constraints, control length, variables, schemas, document attempts). https://services.google.com/fh/files/misc/promptengineeringwhitepaper.pdf (the fetch returned a Japanese translation; the content was mapped back to the English section names)
- **S11** [X-model] Google, *Gemini for Google Workspace Prompting Guide 101* (Persona/Task/Context/Format; ~21 words vs <9): https://services.google.com/fh/files/misc/gemini-for-google-workspace-prompting-guide-101.pdf
- **S12** [X-model] Meincke, Mollick et al., *Prompting Science Report 2: The Decreasing Value of Chain of Thought*: https://arxiv.org/abs/2506.07142v1
- **S13** [X-model] Wharton, *Prompting Science Report 4* (expert personas), via *Why you shouldn't ask chatbots to act like an expert*: https://knowledge.wharton.upenn.edu/article/why-you-shouldnt-ask-chatbots-to-act-like-an-expert/
- **S14** [X-model] Meincke, Mollick et al., *Prompting Science Report 3: I'll pay you or I'll kill you*: https://arxiv.org/abs/2508.00614v1
- **S15** [X-model] Greg Brockman's endorsement of the o1 prompt anatomy (goal, return format, warnings, context dump), covered at https://felloai.com/2025/02/openais-president-greg-brockman-reveals-how-to-write-the-perfect-prompt/
- **S16** [X-model] Ben Hylak, *o1 isn't a chat model (and that's the point)*, latent.space ("Don't Write Prompts; Write Briefs"; "10x" context; the what, not the how): https://www.latent.space/p/o1-skill-issue · Willison's note: https://www.simonwillison.net/2025/Jan/12/ben-hylak
- **S17** [X-model] OpenAI, *Deep Research API Agents cookbook* (clarifying agent: 2–3 questions; rewriter: specificity, open-ended dimensions, "do not invent", first person, tables, headers, language, sources): https://developers.openai.com/cookbook/examples/deep_research_api/introduction_to_deep_research_api_agents
- **S18** [X-model] Simon Willison, *Here's how I use LLMs to help me write code* (context is king; options first; "digital intern" detailed instructions; function-signature prompt; test what it writes): https://simonwillison.net/2025/Mar/11/using-llms-for-code/
- **S19** [X-model] bolt.diy / bolt.new enhancer prompt (`api.enhancer.ts`): https://huggingface.co/spaces/bitsnaps/bolt.diy/blob/main/app/routes/api.enhancer.ts · https://huggingface.co/spaces/GamerC0der/bolt.new/blob/main/app/routes/api.enhancer.ts
- **S20** [X-model] Lilian Weng, *Prompt Engineering* (Lil'Log, 2023-03-15): instruction prompting (say what to do; name the audience), few-shot order and selection bias. https://lilianweng.github.io/posts/2023-03-15-prompt-engineering/ (fetched via mirror https://prismix.dev/news/f9519c51d5d4)
- **S21** [X-model] Lovable, *Prompting 1.1* (scope guardrails, concrete UI language, one change at a time, "ask me any questions"): https://docs.lovable.dev/prompting/prompting-one.md
- **S22** [X-model] Vercel, *How to prompt v0* (product surface / context of use / constraints & taste; A/B timings): https://vercel.com/blog/how-to-prompt-v0
- **S23** [X-model] Ethan Mollick, *Getting started with AI: Good enough prompting* ("ask for 30", dialogue not an order, context, examples): https://www.oneusefulthing.org/p/getting-started-with-ai-good-enough · *Working with AI: Two paths to prompting*: https://www.oneusefulthing.org/p/working-with-ai-two-paths-to-prompting
- **S23b** [X-model] OpenAI, *Image prompting guide* (scene/subject/details/constraints; intended use; quoted text; preserve list for edits): https://developers.openai.com/api/docs/guides/image-prompting
- **S24** [X-model] Google Developers Blog, *How to prompt Gemini 2.5 Flash Image Generation* ("Describe the scene, don't just list keywords"; templates; context and intent; semantic negatives; camera language): https://developers.googleblog.com/en/how-to-prompt-gemini-2-5-flash-image-generation-for-the-best-results/
- **S25** [X-model] Jaroslawicz et al., *How Many Instructions Can LLMs Follow at Once?* (IFScale; 68% at 500 instructions; primacy bias): https://arxiv.org/abs/2507.11538
- **S26** [X-model] Levy, Jacoby, Goldberg, *Same Task, More Tokens* (ACL 2024; reasoning degrades well below max context): https://arxiv.org/abs/2402.14848v2
- **S27** [X-model] Meincke, Mollick et al., *Prompting Science Report 1: Prompt Engineering is Complicated and Contingent*: https://arxiv.org/abs/2503.04818v1
- **S28** [X-model] *Ask Precisely, Assume Wisely: Interactive Evaluation of Ambiguity Resolution in LLMs* (over-clarify vs mis-assume trade-off; tuning on dissatisfaction signals, up to −7.65% error): https://neurips.cc/virtual/2026/166922
- **S29** [X-model] Sheila Teo, *How I Won Singapore's GPT-4 Prompt Engineering Competition* (CO-STAR, delimiters, system prompts): https://towardsdatascience.com/how-i-won-singapores-gpt-4-prompt-engineering-competition-34c195a93d41
- **S30** [X-model] Microsoft, *Copilot in Excel tips* ("Name the columns or ranges…"; start broad, then refine): https://support.microsoft.com/en-us/excel/copilot/copilot-in-excel-tips
- **S31** [Claude] Anthropic cookbook, *Metaprompt* (Inputs, Instructions Structure, long variables first, justification before score, scratchpad only for complex tasks): https://platform.claude.com/cookbook/misc-metaprompt
- **S32** [X-model] Matt Nigh, *ChatGPT3 Free Prompt List* (CRISPE origin): https://github.com/DarkhorseOne/ChatGPT3-Free-Prompt-List
- **S33** [X-model] PromptQuorum, *RISEN framework* (components; no evidence cited): https://www.promptquorum.com/prompt-engineering/risen-framework
- Also consulted: Riley Goodside lessons (start with an instruction "MVP", add examples, angle-bracket placeholders, "what are the edge cases?"): https://www.antoinebuteau.com/lessons-from-riley-goodside/ · Interconnects interview: https://www.interconnects.ai/p/riley-goodside-on-science-of-prompting
