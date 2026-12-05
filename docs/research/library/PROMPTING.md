# Prompting Claude: getting an excellent result from a short request

Research for the human's request (7:46 AM PST Dec 5 2026): "complete research on prompting and the best ways to direct
Claude to give an amazing output from a little prompt". Four parallel research passes, each with full source lists, are in
[`prompting/`](prompting/):

| File | Covers |
|---|---|
| [`anthropic_guidance.md`](prompting/anthropic_guidance.md) | Anthropic's current guidance (Prompting best practices + per-model pages for Opus 5.5 / 5 / 4.8, Sonnet 5.5 / 5, Fable 5.2 / 5): 72 techniques, newest-model notes, 23 anti-patterns, prompt structure. |
| [`agentic_prompting.md`](prompting/agentic_prompting.md) | Prompting agents (Claude Code, subagents): goal / scope / done / evidence, delegation briefs, SKILL.md authoring rules, 22 failure modes with fixes, before / after examples. |
| [`research_literature.md`](prompting/research_literature.md) | Papers (2023–2026): prompt optimisers and rewriters, underspecification, CoT / personas / emotion / few-shot / formatting on modern models, self-critique, LLM-as-judge pitfalls, how to A/B a rewriter. Graded A / B / C. |
| [`expansion_patterns.md`](prompting/expansion_patterns.md) | Field-tested expansion: a 7-step rewrite, ask-vs-assume rules, fidelity rules, length budget, quality-bar wording, 7 task templates, how existing enhancers work, frameworks and their (lack of) evidence, 17 anti-patterns. |

The result is the [`master-prompt`](../../skills/master-prompt/SKILL.md) skill.

## The findings that matter

1. **A rewrite helps by adding information, not by phrasing.** This is the best-supported result.
   - Leaving a requirement unstated costs ~22.6 % accuracy on average and doubles the risk of regressing on a model
     update (*What Prompts Don't Say*, 2025).
   - Coding agents succeed 76.5 % of the time on fully specified tasks and 0–33 % when the goal, context or constraints
     are missing (AM-Bench, 2026 preprint).
   - Requirements given piecemeal across turns cost ~39 % (*LLMs Get Lost in Multi-Turn Conversation*, 2025).
2. **What to add, in order of evidence:**
   1. the missing goal, deliverable, constraints and success criteria;
   2. everything known, gathered into one prompt;
   3. the user's own words, kept verbatim;
   4. explicit assumptions, with at most 1–3 questions, and only for costly unknowns;
   5. context and audience, with the reason behind each constraint;
   6. the output format;
   7. a short concrete "done when" check;
   8. data separated from instructions, with long material first;
   9. examples only from the user's own material.
3. **What not to add:**
   - personas ("world-class expert");
   - tips, threats, stakes and politeness edits;
   - "think step by step" (neutral or negative on reasoning models, and 20–80 % slower);
   - generic "double-check", which causes over-verification on Opus 5-class models;
   - ALL-CAPS / CRITICAL / MUST, which current Claude over-applies;
   - "don't stop / don't be lazy" boosters;
   - requests for visible reasoning (`<thinking>` / scratchpad), which 5-series models may refuse as reasoning extraction;
   - prefill, which returns a 400 on 4.6+;
   - invented examples, invented specifics, and paraphrasing the user's question (measured losses).
4. **Current Claude reads requests literally, and can also widen them.** State scope in both directions (in / out / act or
   only advise). Ask explicitly for the fuller version ("Be ambitious: …" with a concrete list, or "Go beyond the basics"),
   and put optional extras at the end rather than doing them.
5. **The single highest-leverage line in an agent prompt is a pass/fail definition of done, plus the evidence to report**
   (the command and its output, a screenshot, file:line). Anthropic's Claude Code guidance: "Tell Claude what it can't see,
   give it a check to run."
6. **Give the reason behind each rule.** Claude generalises from it. Positive instructions beat negative-only ones. For taste
   work, named exclusions beat "avoid a generic look".
7. **Length:** short prompts are the usual failure (successful prompts are ~21 words vs a typical <9), but instruction
   adherence falls as instructions pile up (68 % at 500 instructions for the best model). The working budget is 60–250 words
   of instructions for a task and ≤ ~400 for a build; anything bigger goes in a file the prompt points to.
8. **Ask or assume:** look up whatever the repo or files can answer. Ask only when different readings lead to materially
   different or costly work: at most 3 questions, each with a recommended default. Otherwise state labelled assumptions.
   Models are poor at judging when to ask (CLAMBER, QuestBench), so the rule has to be explicit.
9. **Delegation briefs:** a subagent sees none of the conversation. Give it the goal and why, the background it can't
   see, scope (and what others cover), where to start, approval points, an effort / stop rule, a done-check and the
   return format.
10. **Testing a rewriter:** LLM judges favour the first answer, longer answers and their own style. A/B on 50–100+ paired
    prompts, judge in both orders, prefer checks that can be verified mechanically, and track intent drift and invented
    assumptions.

## Caveats

Most effect sizes were measured on models one or two generations behind Claude 4.x/5.x. The Claude-specific guidance is
Anthropic's documentation, not controlled studies. Several 2026 items are preprints. Rewriters help weak target models
much more than strong ones, so expect a Claude-to-Claude rewriter's gain to come from the added information.

## How it was checked here

A fresh Claude instance used the skill in prompt-only mode on five real Project NET requests (a dig animation, mobile
load research, patch notes, "bots should block more", a ranked-mode decision). It produced 150–225-word prompts with
0 lint blocks, with routing to existing tasks and parked flags, labelled assumptions and 0–3 questions. Its critique led
to these changes:
- a "Why: open" rule;
- a routing check;
- a tuning / balance template;
- a 250-word budget;
- facts from memory treated as assumptions;
- a repo-aware lint.

A real A/B on many prompts (section 4 of `research_literature.md`) has not been run.
