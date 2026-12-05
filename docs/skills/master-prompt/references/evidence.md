# Evidence: what works when expanding a prompt, and why

Two parts: (A) the research literature, ranked by strength of evidence; (B) Anthropic's notes on how the newest
Claude models differ. Full reports, with every source, are in `docs/research/library/prompting/`:
`research_literature.md`, `anthropic_guidance.md`, `agentic_prompting.md`, `expansion_patterns.md`. The abbreviations in part B
(BP, O5, O55, S5, S55, F5, F52, RF …) are defined at the top of `anthropic_guidance.md`.

Contents
A. Research synthesis (what to add, ranked · what not to add · caveats)
B. Newest-model notes (literal instruction following, scope, motivation, examples, verbosity, formatting, emphasis,
   thinking, no visible reasoning, no prefill, self-verification, subagents, retiring old scaffolding)

## A. Research synthesis

### 5.1 What a rewriter should add to a short prompt, ranked by strength of evidence

1. **Missing task-critical requirements: goal, deliverable, hard constraints, success criteria.**
   - Grade A. What Prompts Don't Say: -22.6% average when unstated, 2x regression risk across model versions.
   - AM-Bench: 76.5% → 0-33% success when goal, context or constraints are missing.
   - BPO: +10-22% win rate.
   - Prioritize conditional and content/style requirements. The model already guesses format well.
2. **Consolidate everything known up front into one complete prompt.** Grade A (Lost in Conversation: -39% when
   requirements arrive piecemeal). Pull relevant facts from earlier turns into the rewritten prompt.
3. **Preserve the user's original wording verbatim** and add around it. Never paraphrase the core request. Grade B (TAPR
   full-prompt rewriting losses; MePO's "preserve original information" merit; intent-drift risk).
4. **Make assumptions explicit, and ask only about high-cost unknowns** (1-3 targeted questions with proposed defaults).
   Grade B (CLAMBER, Clarify When Necessary, QuestBench, AM-Bench).
5. **Context and audience, including the reason behind constraints.** Grade B-C. The supported replacement for personas
   (Anthropic guidance; the persona null results show the *label* is not what helps).
6. **Output specification** (format, length, structure) where the goal implies one. Grade B (TAPR's helpful edits; What
   Prompts Don't Say on skimmability drift). Keep it proportionate.
7. **A short, concrete "done when" checklist, and a self-check against it** for verifiable tasks; tests for code. Grade B
   (TICK/STICK +6-8 points; Kamoi: only concrete or external feedback works).
8. **Separate data from instructions** with tags when the prompt includes documents, code or pasted material, and put
   long material before the question. Grade B-C (Lost in the Middle, IFScale primacy, Anthropic long-context guidance).
9. **Examples only for format or voice, and only from the user's material.** Grade B for format steering, neutral or
   negative for reasoning accuracy.

### 5.2 What a rewriter should NOT add (myths or harmful)

| Do not add | Why | Evidence |
|---|---|---|
| "You are a world-class expert in X" | No accuracy gain on 2024-2025 models; auto-picked personas no better than random; low-knowledge personas hurt. | Zheng 2024; Wharton PSR4 2025; Vaugrante 2024 |
| "This is very important to my career", tips, threats, "you will be penalized" | Original gains came from small or old models or weak methods; null on GPT-4o / Claude 3 Opus / Llama 3 and in PSR3. | Li 2023 vs Vaugrante 2024; PSR3 2025; Bsharat 2023 methods |
| "Think step by step", "take a deep breath" | Neutral or negative on reasoning models; costs 20-80% more time; hurts on intuitive tasks. | Sprague 2025; PSR2 2025; Liu 2025 |
| Generic "double-check your work / reflect" | Intrinsic self-correction does not reliably help and can hurt. | Huang 2024; Kamoi 2024 |
| ALL-CAPS, "CRITICAL", "MUST", repeated emphasis | Over-triggering on recent Claude models; does not add information. | Anthropic docs (grade C) |
| Politeness or rudeness edits | No consistent effect; "rude is better" comes from one 50-question study. | PSR1 2025; Mind Your Tone 2025 |
| Long boilerplate ("be accurate, thorough, helpful, unbiased...") or 15+ requirements | Adherence falls with instruction count; irrelevant tokens degrade reasoning. | IFScale 2025; Levy 2024; What Prompts Don't Say 2025 |
| Invented few-shot examples | Anchor outputs to the rewriter's guesses; no accuracy gain on strong models; can hurt reasoning models. | Nori 2024; 2506.14641 |
| Rewording or "improving" the user's question | Measured accuracy losses and intent drift. | TAPR 2026; Sarkar 2025 caveat |
| Elaborate XML scaffolding on a 1-2 sentence prompt | No format effect on frontier models; just tokens. | He 2024; Flaw or Artifact 2025; Systima 2026 (C) |
| Fabricated specifics (names, numbers, versions) the user never gave | Silent wrong assumptions are the failure mode; label them as assumptions or ask. | Sarkar 2025; Laban 2025 |

### 5.3 Honest caveats

- Most effect sizes come from models two or more generations behind Claude 4.x. Direct evidence on Claude 4.x-class or
  extended-thinking models is thin. Only Anthropic's own guidance and a few 2025-2026 preprints (PSR2-4, AM-Bench,
  Systima) touch them.
- Rewriter studies (BPO, MePO, TAPR) mostly report big gains on small target models and small or occasionally negative
  gains on strong ones. Expect a Claude-to-Claude rewriter's gain to come almost entirely from **added information and
  explicit requirements**, not from phrasing.
- Several 2026 items cited here are preprints (AM-Bench, TAPR) and a practitioner blog (Systima). Weight them
  accordingly.
- The case for clarifying questions in *real* user studies (satisfaction vs. friction) is weaker than the case for
  specification. Most evidence is simulated users.
- The skill itself should be A/B tested with the protocol in §4.2 before claiming it helps.

## B. Newest-model notes (Anthropic guidance)

**Literal instruction following**
- Current models are "trained for precise instruction following".
  - Sonnet 5 "interprets prompts literally… does not infer requests you didn't make", especially at low effort.
  - Opus 4.8 behaves the same way.
- Fable 5 follows instructions well enough that "a brief instruction" steers it; you don't need to list every behaviour.
- Effects:
  - Broad scope must be stated.
  - "Suggest" gets suggestions, not edits.
  - Review prompts that set a quality bar ("only high-severity") reduce recall.
  - A "never" is absolute.
  - Strict style rules (e.g. "≤20 words per sentence") make Fable 5.2's prose choppy.
- Sources: BP, S5, O48, F5, F52

**"Above and beyond" must be requested**
- BP says to request it explicitly with phrases like "Go beyond the basics…".
- Higher-effort models tend the other way:
  - Opus 5 can "expand the scope of a task".
  - Fable 5.2 makes unasked-for changes when told it owns the code.
  - Sonnet 5.5 adds tests and docs.
- So the master prompt should state the scope it wants in both directions: what to do beyond the request, and what not to add.
- Sources: BP, O5, F52, S55

**Explaining motivation**
- BP: "Claude can generalize from the explanation."
- F5: the model "tends to perform better when the prompt states the intent behind a request".
- F52: write rules with "their scope and reason" so they don't build up as unexplained cautions.
- Sources: BP, F5, F52

**Sensitivity to examples**
- Examples steer format, tone and structure strongly.
- Examples must be varied, or Claude picks up "unintended patterns".
- Examples shape the *thinking* as well, not just the output.
- Examples that show reasoning in `<thinking>` tags can trigger `reasoning_extraction` refusals on Opus 5+, Sonnet 5.5, Haiku 5.5 and Fable 5+.
- Sources: BP, RF

**Verbosity varies by model**
- The general trend is "more concise and natural… less verbose", and Claude may skip summaries after tool calls.
- Exceptions:
  - Opus 5 replies run long, and lowering effort does not shorten them.
  - Opus 5 writes longer files and narrates heavily.
  - Sonnet 5 sizes length to the complexity of the task.
  - Fable 5.1 and 5.2 can go quiet during long tool runs.
- Effort controls thinking, not reply length ("Effort has little effect on the length of assistant turn responses").
- Sources: BP, O5, S5, F52

**Formatting control**
- Use positive instructions ("Your response should be composed of smoothly flowing prose paragraphs"), match your prompt's style to the output you want, and use XML format indicators.
- Fable 5.1 already formats lightly, so anti-markdown blocks over-suppress structure there.
- Sources: BP

**Aggressive language now overtriggers**
- "CRITICAL / MUST / If in doubt, use X" was needed for older models. It now causes tools to overtrigger.
- Advice to push for thoroughness (anti-laziness) should be toned down for 4.6+.
- Sources: BP

**Thinking**
- Adaptive thinking (`thinking: {type: "adaptive"}`) with `effort` replaces `budget_tokens`, which returns a 400 error on 4.7+.
- Thinking is always on for Opus 5.5 and Fable/Mythos 5–5.2. It is on by default for Opus 5, Sonnet 5/5.5 and Haiku 5.5.
- Effort level names don't map across models, so re-run an effort sweep:
  - Opus 5.5 defaults to `medium`.
  - Fable 5.2 and Opus 5 default to `high`.
- "Interleaved" thinking means reflecting after tool results ("After receiving tool results, carefully reflect…").
- Remove "think carefully" lines from chat system prompts on Opus 5.5. They slow the start of replies without improving quality.
- Sources: BP, O55, F52

**No reasoning in the visible output**
- Prompts that ask the model to write its reasoning in tags or fields (`<thinking>`, `<scratchpad>`, a JSON `reasoning` field, a "running log") may be refused as `reasoning_extraction`.
- Affected models: Opus 5 and 5.5, Sonnet 5.5, Haiku 5.5, Fable and Mythos 5–5.2.
- Ask instead for "a short explanation, the evidence behind a result, or a summary of the actions it took".
- This **reverses** older advice (metaprompt scratchpad, tutorial ch. 6 "precognition", the BIZ example).
- Sources: RF, O5, O55, F5

**Prefill removed**
- A prefilled last assistant turn returns a 400 error on 4.6+ models.
- Use instructions, XML output tags, structured outputs or tools instead.
- The older prompt improver added a prefill; this no longer applies.
- Sources: BP, PI

**Self-verification**
- Opus 5 checks its own work and fixes its own mistakes, so "double-check" instructions cause over-verification.
- At low effort, Sonnet 5.5 can skip checks; there, add the "run a real check" paragraph.
- Sources: O5, S55

**Subagents**
- Opus 4.6 and Opus 5 delegate readily, so damp it.
- Opus 4.8 spawns fewer subagents.
- Fable 5.2 depends on the harness.
- Sources: BP, O5, O48, F52

**Old scaffolding to retire**
- Skills written for earlier models are "often too prescriptive for Claude Fable 5 and can degrade output quality".
- Also remove: old delegation instructions, displayed token budgets, "think less" lines, strict style rules, and cautions that have piled up.
- Sources: F5, F52

**Give the full task up front**
- Opus 5 "performs best when given the complete task specification up front and left to run".
- When the prompt is underspecified and only clarified over several turns, the model uses tokens less efficiently and sometimes performs worse.
- Sources: O5, S5

---
