---
name: master-prompt
description: Turns a short or vague request into a complete, high-quality prompt (a full spec) for Claude (or for another agent), then either carries it out or hands back the prompt. Use it whenever the user types /master-prompt, says "master prompt", "make this a better prompt", "improve / expand / rewrite my prompt", "write a prompt for the coder / agent / subagent", or gives a one-line task that will clearly need a fuller spec to come out well (a bug fix, a feature, research, a design or VFX pass, writing, data work, a plan). Also use it when writing a delegation brief for a subagent. It adds only what the model can't see (goal and why, the user's facts verbatim, scope, a pass/fail definition of done, the output format) and never invents requirements.
argument-hint: "[short request]  (add 'prompt only' to get the prompt without running it)"
---

# Master prompt

Short prompts fail for one reason: the model can't see the goal, the scope, what "done" means or how to prove it.
The evidence (see `references/evidence.md`) is consistent: the gain from rewriting comes almost entirely from
**adding missing information**, not from clever phrasing. Personas, "think step by step", ALL-CAPS, tips and threats
add nothing on current models, and some of them now hurt.

So this skill does one thing: it fills the gaps a capable stranger would need filled, in the user's own words, and
nothing else.

## Two modes

- **Run** (default when the user gives a task): build the full prompt (call it "the prompt" or "the plan", never "a
  brief": users read "brief" as "short"), show it, then do the work against it **in full**. The expansion never shrinks
  the job: research means complete research, a build means the complete build. Show the prompt **unabridged**, never a summary
  of it. Use the maximum resources the task allows: parallel agents for research, every facet covered, verification
  run rather than skipped.
  If a blocking question exists (see "Ask or assume"), ask it first and stop.
- **Prompt only** (the user says "prompt only", "just the prompt", "write a prompt for…", or the prompt is for another
  agent, a coder lane or a subagent): output the finished prompt in one code block, then the assumptions list.
  Don't execute it.

The request is: $ARGUMENTS

## The procedure

1. **Classify** the request: code fix · build · tuning / balance · research · writing · visual / VFX / game art · data ·
   plan. Open `references/templates.md` and read the slots for that type (only that section).
2. **Gather what's knowable before writing.** Pull the user's facts from the whole conversation, not just this message
   (requirements given piecemeal across turns cost ~39 %). If the task is in a repo or files you can read, look up what
   you need (paths, conventions, the check command, prior decisions) instead of guessing or asking. **Check routing too:**
   is this already planned, decided, in progress or out of scope (task lists, decision logs, roadmap)? If so, say so in
   Context and point at it rather than writing a parallel spec. Facts you only remember (limits, prices, API behaviour)
   are assumptions until checked: label them.
3. **Copy the user's facts verbatim**: names, numbers, files, quotes, tone words, deadlines. Keep the original request
   sentence in the prompt; add around it, don't paraphrase it.
4. **Fill the slots** below. Each line must trace to one of: *the user*, *observed context* (say where), a *labelled
   assumption*, or the *quality bar*. Delete any line with no origin.
5. **Set the quality bar**: concrete acceptance criteria plus one check that comes back pass / fail, and the evidence to
   report (the command and its output, a screenshot, a file:line, a URL).
6. **Prune** with the anti-pattern list. Then the colleague test: could a capable stranger do this without asking you
   anything? If not, what's missing?
7. **Lint** (prompt-only mode, optional): see `scripts/lint_prompt.py` under Files.

## The slots (drop any that would be empty)

```
Goal:     what to produce, and why it matters (who it's for, what it feeds into).
          If the why isn't given or observable, write "Why: open" or ask; never invent one.
Context:  the user's facts, verbatim · observed facts with their source · what's been tried
Scope:    in / out / must not change · act, or advise only?
Done:     acceptance criteria · the check to run · the evidence to report back
Format:   output shape, length, audience
Assumptions: labelled guesses the user can veto · "open: no constraint" for unstated preferences
```

Markdown headings or XML tags both work; use one style. Put long pasted material (logs, data, documents) **first**,
the instructions after it. Target length: 60–250 words of instructions for a typical task, up to ~400 for a build or an
agent spec (the Assumptions and Questions lines don't count). Anything bigger goes in a file the prompt points to.
For research, writing and plans, the Format slot (the deliverable's shape and how to judge it) is the definition of done.

## Ask or assume

| Situation | Do |
|---|---|
| The repo, files or conversation can answer it | Look it up. Never ask the user. |
| Different readings lead to materially different or costly work (audience, which system, irreversible actions) | Ask: at most 3 one-line questions, each with options and a recommended default. Then stop until answered. |
| It matters but a sensible default exists and a wrong guess is cheap | Assume, and list it under Assumptions. |
| An unstated preference that doesn't block the work | Write "open: no specific constraint". Don't invent a value. |
| The user is only exploring ("what would you improve?") | Don't expand. Answer it. |
| The user doesn't yet know what they want | Offer to interview them first, then write the spec. |

## What raises quality (use these)

- **The reason behind each rule.** Claude generalises from the why ("no ellipses, because a text-to-speech engine reads
  this").
- **Positive instructions.** Say what to do ("flowing prose paragraphs"), not only what to avoid.
- **A pass/fail definition of done plus evidence.** This is the single highest-leverage line in an agent prompt.
- **Scope in both directions.** Current Claude reads requests literally *and* can widen them. Say what's in, what's out,
  and whether to act or only suggest. Valuable extras go under "Optional: mention at the end".
- **Ambition, when the user wants the fuller version**: "Be ambitious:" followed by a concrete list (empty and error
  states, mobile, keyboard…), or "Go beyond the basics" for open builds. Never for a narrow fix.
- **Named exclusions for taste work** ("no cream backgrounds, no numbered 01/02 labels"). These beat "avoid a generic
  look", which only swaps one default for another.
- **Examples only from the user's own material**, only to fix format or voice, varied, in tags.
- **Read before editing; plan only when the change is more than a sentence long.**
- **For visual work:** a screenshot or capture compared against a reference, from the views that matter.

## Never add (anti-patterns)

1. Invented specifics: file names, numbers, colours, libraries, deadlines, stakeholders the user didn't give. Use a
   pointer ("find it in the repo") or a labelled assumption.
2. Personas ("You are a world-class…"). One line of situational context at most, when tone matters.
3. ALL-CAPS, CRITICAL, MUST stacks, or a "never" without its exception. Current Claude over-applies them.
4. "Think step by step", "think hard", "be thorough". Effort settings control depth, not these words.
5. Generic "double-check your work" or "use a subagent to verify". They cause over-verification. Name one specific
   check instead.
6. "Keep going, don't stop, don't be lazy" boosters. They cause over-work. Give a done-check instead.
7. Tips, threats, "my job depends on it".
8. Requests for visible reasoning (`<thinking>` or `<scratchpad>` sections, a "reasoning" field). Current models may
   refuse them. Ask for a short explanation or the evidence instead.
9. Prefilled assistant turns (a 400 error on current models).
10. Restating what the model can read for itself (the repo layout, CLAUDE.md conventions).
11. Contradictions ("be brief" plus "cover everything"), and scope creep (features, docs or refactors nobody asked for).
12. Framework theatre: CO-STAR or RISEN headings filled with filler because a slot existed.
13. Rewording the user's voice into corporate register.

## Output

**Run mode:** the full prompt (the filled slots), then "Assumptions: …", then do the work in full. At the end,
report against the done-criteria: what passed, with evidence, and what was not checked and why.

**Prompt-only mode:**

````
```
<the finished prompt, in the first person as the user>
```
Assumptions (delete any that are wrong): …
Questions (only if blocking): …
````

If a question is blocking in prompt-only mode, still finish the prompt on the recommended defaults (marked
`[assumption]`) and list the questions after it, so the user can either answer or send it as is.

## Delegation briefs (subagents, coder lanes, other sessions)

A subagent sees none of this conversation. Use the brief template in `references/agent-briefs.md`:
GOAL + WHY · BACKGROUND IT CAN'T SEE · SCOPE (and what others cover) · START HERE · TOOLS / approval points ·
EFFORT / when to stop · DONE WHEN · RETURN (format, length, evidence, what's unverified).

## Files

- `references/templates.md`: the seven task templates with before / after examples. Read only the section you need.
- `references/agent-briefs.md`: agent and delegation prompting, failure modes and fixes, the brief template.
- `references/evidence.md`: what the research and Anthropic's guidance say, with sources. Read it when a choice is
  disputed.
- `scripts/lint_prompt.py`: run it (from any folder, by its full path), don't read it. It flags anti-patterns, the word
  budget and specifics that are neither in the request nor in the repo, and exits 1 on a blocking finding.
  `python3 <skill>/scripts/lint_prompt.py out.txt --original request.txt --repo <repo root> --kind task|build|doc`
