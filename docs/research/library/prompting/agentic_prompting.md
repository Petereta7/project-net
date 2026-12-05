# Prompting Claude as an agent: from a short request to a complete, verified result

Research date: 2026-12-05. Sources were read on that date. Anthropic sources come first. Non-Anthropic sources are
marked **[non-Anthropic]**.

How to read the quotes: text in quotation marks or code blocks was copied from the source page. Most were copied from
the raw page text. A few from the anthropic.com/engineering posts came through a summarising fetch tool, so treat their
exact wording as close but not guaranteed. The sample prompts from platform.claude.com and code.claude.com are word for
word.

---

## 0. The one-paragraph answer

A short request fails as an agent prompt because the agent cannot see five things that only the requester knows:
**why** the work matters, **where** to look, **how big** the job is meant to be, **what "done" means**, and **how to
prove it**. Current Claude models already explore code, plan, use tools in parallel and check their own work, so a good
prompt does not repeat that kind of generic process advice. It adds the missing facts: the symptom, the place, the
scope, the check that returns pass or fail, the evidence you want back, and the actions that need a person's approval.
Anthropic's current Claude Code guide puts it this way: "Tell Claude what it can't see, give it a check to run, and
enforce the rules that can't have exceptions."
([code.claude.com/docs/en/best-practices](https://code.claude.com/docs/en/best-practices.md))

---

## 1. Techniques for agent prompts

Each technique gives the rule, why it helps, and the source.

### 1.1 State the goal and the reason for it

- **Rule:** say what you want and why. Claude generalises from the reason.
- **Source example:** "NEVER use ellipses" is less effective than "Your response will be read aloud by a text-to-speech
  engine, so never use ellipses since the text-to-speech engine will not know how to pronounce them." The page adds:
  "Claude can generalize from the explanation."
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- **Mental model:** "Think of Claude as a brilliant but new employee who lacks context on your norms and workflows."
  **Key test:** "Show your prompt to a colleague with minimal context on the task and ask them to follow it. If they'd
  be confused, Claude will be too." (same page)
- **Skill authors get the same advice:** "Try to explain to the model why things are important in lieu of
  heavy-handed musty MUSTs… If you find yourself writing ALWAYS or NEVER in all caps… that's a yellow flag."
  ([Anthropic skill-creator SKILL.md](https://github.com/anthropics/skills/blob/main/skills/skill-creator/SKILL.md),
  read from a local copy of the same skill)

### 1.2 Give only the context the agent cannot find itself

- **Rule:** "Only write down what Claude can't find by reading the repo, or what it would otherwise spend time
  rediscovering every session." Ask two questions first: "Could it find this by reading the code? Would it actually go
  and look? If both are yes, leave it out."
  ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))
- **What to include:** decisions made in meetings, deploy steps that live in one person's head, environment variables,
  misleading code ("an old pattern that's everywhere but that new code must not copy"), and anything you have had to
  correct twice. (same page)
- **Hand over material instead of describing it:** use `@path` for files, paste screenshots, and pipe logs in
  (`cat error.log | claude -p "what's going on here"`). (same page)
- **Minimal is not the same as short:** aim for "the smallest possible set of high-signal tokens that maximize the
  likelihood of some desired outcome." The agent still needs everything it requires up front.
  ([Effective context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents))
- **Prefer pointers to pasted content:** keep "lightweight identifiers (file paths, stored queries, web links, etc.)"
  and let the agent load the data with tools when it needs it. (same post)

### 1.3 Be specific: name the symptom, the place, and what "fixed" means

- **Rule:** "If you name the file, describe the symptom, and say what 'fixed' looks like up front, you usually save
  yourself a round of corrections later."
  ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))

| Instead of | Try |
| :- | :- |
| "fix the login bug" | "users report login fails after the session times out. look at token refresh in src/auth/, write a failing test that reproduces it, then fix it" |
| "add a calendar widget" | "follow the pattern in HotDogWidget.php and build a calendar widget that lets you pick a month and page between years. no new libraries" |

  (table copied from the same page)
- **Tell it your preference:** if you care which of two reasonable approaches it picks, say so, because "Claude can't
  read that from the code." (same page)
- **Make instructions concrete enough to check:** "Use 2-space indentation" rather than "Format code properly". "Run
  `npm test` before committing" rather than "Test your changes".
  ([Claude Code memory docs](https://code.claude.com/docs/en/memory))

### 1.4 Say what is in scope and what is out of scope

- **Scope in, when you want more:** Claude "tends to read a request conservatively and build the smallest thing that
  satisfies it". Say `be ambitious` and list what the fuller version includes, for example: "build the settings page
  from the mockup. be ambitious: empty and error states, the save flow wired up, keyboard navigation, not just the
  layout". ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))
  The API guide gives the same advice with its dashboard example: "Include as many relevant features and interactions
  as possible. Go beyond the basics…"
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- **Scope out, when you want less:** Opus-class models can overbuild. Anthropic's sample prompt for this:
  ```
  Avoid over-engineering. Only make changes that are directly requested or clearly necessary. Keep solutions simple and focused:
  - Scope: Don't add features, refactor code, or make "improvements" beyond what was asked. A bug fix doesn't need surrounding code cleaned up. A simple feature doesn't need extra configurability.
  - Documentation: Don't add docstrings, comments, or type annotations to code you didn't change. ...
  - Defensive coding: Don't add error handling, fallbacks, or validation for scenarios that can't happen. ...
  - Abstractions: Don't create helpers, utilities, or abstractions for one-time operations. ...
  ```
  (same page, "Overeagerness")
- **Shorter scope prompt (Opus 5 guide):** "Deliver what was asked, at the scope intended. Make routine judgment calls
  yourself, and check in only when different readings of the request would lead to materially different work. If the
  request seems mistaken or a better approach exists, say so in a sentence and continue with the task as asked rather
  than quietly narrowing, widening, or transforming it. Finish the whole task, and stop short of actions that are
  clearly beyond what was asked."
  ([Prompting Claude Opus 5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5))
- **Stop-and-report line (Sonnet 5.5 guide):** "When the work the user asked for is done and checked, stop and report.
  Don't add features, tests, files, docs, or refactors that weren't asked for. If you think one would help, mention it
  at the end instead of doing it."
  ([Prompting Claude Sonnet 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5))
- **Code ownership changes scope:** "You are the owner and long-term maintainer of this codebase, and its design is up
  to you." In Anthropic's testing this raised consolidation of duplicated code from under 10% of runs to about 75%,
  and output tokens rose 70 to 80%. The page warns that "A rule that limits scope doesn't cancel it." Leave the line
  out when you want minimal change.
  ([Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2))

### 1.5 Say whether to act or only advise

- "can you suggest some changes" may get suggestions only. "Change this function to improve its performance" gets the
  change made.
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices), "Tool usage")
- System-level switches from the same page:
  - `<default_to_action>`: "By default, implement changes rather than only suggesting them. If the user's intent is
    unclear, infer the most useful likely action and proceed, using tools to discover any missing details instead of
    guessing."
  - `<do_not_act_before_instructions>`: "Do not jump into implementation or change files unless clearly instructed to
    make changes…"
- For ideas or a plan only: "When the user asks for ideas, options, or a plan, give them that and stop. Don't start
  building or changing anything until they say to go ahead."
  ([Prompting Claude Sonnet 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5))

### 1.6 Define "done" as something that returns pass or fail

- **Rule:** "Claude stops when the work looks done. If it has nothing to run that tells it whether the work actually
  *is* done, 'looks done' is all it has to go on. In practice that makes you the test suite."
  ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))
- **Good checks:** "A test file · A build's exit code · A linter · A script that diffs output against a fixture · A
  browser screenshot next to the mockup". "If your repo already has one of these, the single most useful line in your
  `CLAUDE.md` is the command that runs it." (same page)
- **Strictness levels, from weakest to strongest** (same page):
  1. In the prompt: `run the auth tests after, and keep going until they pass`
  2. A goal: `/goal all tests in tests/auth pass and lint is clean`. A separate model checks this after each turn.
  3. A `Stop` hook. It runs a script when Claude tries to end its turn, and exit code 2 sends Claude back to work.
  4. A reviewer that did not write the code: `/code-review`, or a fresh subagent.
- **For unattended runs, answer five questions first:** "Does it know what done looks like? … Can it check its own
  work? … What's it allowed to touch? … What stops it? … Where does the result go, and who signs off?" (same page)
- **For long, multi-feature work:** keep the definition of done in a structured file (`tests.json` or a feature list)
  with a status field that the agent may change. Agents mark an item passing only after testing it end to end.
  ([Effective harnesses for long-running agents](https://anthropic.com/engineering/effective-harnesses-for-long-running-agents);
  [Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices), "Workflows across multiple context windows")
- **Agree on "done" before coding:** in Anthropic's long-run app harness, the generator proposed what it would build
  and how success would be checked, and the evaluator approved this "before any code was written" (the "sprint
  contract"). ([Harness design for long-running apps](https://anthropic.com/engineering/harness-design-long-running-apps))

### 1.7 Ask for evidence, not a claim

- "Whichever option you use, ask Claude for *evidence*: the command it ran and its output, or the screenshot. 'All
  tests pass' on its own tells you very little… For a session you weren't watching, it's also the only evidence you
  have." ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))
- Sample prompt for coding agents that report work as done without running anything:
  ```
  When you change code that can be run, built, or type-checked, run a real check that exercises the change before
  reporting it done: the project's tests, type-checker, or build, or the changed command itself. A syntax-only check, or
  a check command that failed to start, does not count; ... Only if no real check can run here, say which one you did
  not run and why instead of reporting the change as done.
  ```
  ([Prompting Claude Sonnet 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5))
- **Do not overdo it on Opus 5 and later:** "Claude Opus 5 verifies its own work without being told to. If your prompt
  contains explicit verification instructions ('include a final verification step for any non-trivial task,' 'use a
  subagent to verify'), remove them: instructions like these cause over-verification." The same goes for "double-check
  your answer".
  ([Prompting Claude Opus 5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5))
  **How to reconcile the two:** a generic "verify" instruction adds little. Naming the *specific* check (a command, a
  test, a screenshot) and asking for its *output* is still the most useful thing you can add.

### 1.8 Ask for tests, and write the failing test first

- "write a failing test that reproduces it, then fix it" (the "fix the login bug" example in §1.3).
- To stop the agent from gaming the tests:
  ```
  Please write a high-quality, general-purpose solution using the standard tools available. ... Implement a solution
  that works correctly for all valid inputs, not just the test cases. Do not hard-code values or create solutions that
  only work for specific test inputs. ... Tests are there to verify correctness, not to define the solution. ...
  If the task is unreasonable or infeasible, or if any of the tests are incorrect, please inform me rather than working
  around them.
  ```
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- To protect a test list: "It is unacceptable to remove or edit tests because this could lead to missing or buggy
  functionality." (same page;
  [Effective harnesses](https://anthropic.com/engineering/effective-harnesses-for-long-running-agents))
- **[non-Anthropic] Simon Willison:** "Use red/green TDD" is a short phrase that "every good model" reads as: write
  the tests first, confirm they fail, then implement until they pass. The red step matters because without it a test
  may "pass already" and never exercise the new code.
  ([Red/green TDD](https://simonwillison.net/guides/agentic-engineering-patterns/red-green-tdd/))
  "First run the tests" makes the agent find the test suite, see how big the project is, and adopt a testing mindset.
  ([First run the tests](https://simonwillison.net/guides/agentic-engineering-patterns/first-run-the-tests/))

### 1.9 Ask for screenshots for visual work

- Visual iteration loop: "[paste screenshot] implement this design. take a screenshot of the result and compare it to
  the original", then "list differences and fix them".
  ([Claude Code: Best practices for agentic coding](https://www.anthropic.com/engineering/claude-code-best-practices))
- Visual feedback is one of three ways an agent can verify work (rules-based feedback, visual feedback, and an LLM
  judge). Screenshots let an agent check layout, styling, hierarchy and responsiveness. Note that "a single screenshot
  has limited viewport information", so ask for several views.
  ([Building agents with the Claude Agent SDK](https://claude.com/resources/articles/building-agents-with-the-claude-agent-sdk))
- Unit tests and curl checks passed while features were still broken. Telling the agent to use browser automation and
  "do all testing as a human user would" significantly improved results.
  ([Effective harnesses](https://anthropic.com/engineering/effective-harnesses-for-long-running-agents))
- Taste is graded better as named criteria. Ask "does this follow our principles for good design?" and not "Is this
  design beautiful?" Anthropic's criteria were design quality, originality, craft and functionality. The words you use
  steer the style: "the best designs are museum quality" pushed outputs toward one look.
  ([Harness design for long-running apps](https://anthropic.com/engineering/harness-design-long-running-apps))
- Without guidance, frontends drift to the generic "AI slop" look. Anthropic's `<frontend_aesthetics>` prompt names
  typography, colour and theme, motion and backgrounds, and lists the clichés to avoid.
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices), "Frontend design")

### 1.10 Explore before editing, and plan only when the plan earns its cost

- **Explore, plan, code, commit:** use plan mode (read-only) for exploration and planning, then implement, then commit.
  "If you could describe the diff in one sentence, skip the plan." Plan when the approach is uncertain, several files
  change, or the code is unfamiliar.
  ([Claude Code: Best practices for agentic coding](https://www.anthropic.com/engineering/claude-code-best-practices))
- Plan mode: "Claude reads files and proposes a plan but makes no edits until you approve" (`claude --permission-mode
  plan`, or Shift+Tab). ([Common workflows](https://code.claude.com/docs/en/common-workflows))
- **Ground answers in the code:**
  ```
  <investigate_before_answering>
  Never speculate about code you have not opened. If the user references a specific file, you MUST read the file before
  answering. Make sure to investigate and read relevant files BEFORE answering questions about the codebase. ...
  </investigate_before_answering>
  ```
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- **If you are unsure what you want, get interviewed:** "I want to add rate limiting to the public API but haven't
  thought it through yet. Interview me until you could write the spec, then write it to SPEC.md." Then build from
  SPEC.md in a fresh session. ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))
- **Bound the exploration [non-Anthropic, OpenAI GPT-5 guide]:** the `<context_gathering>` block says: "Get enough
  context fast. Parallelize discovery and stop as soon as you can act." Its early-stop criteria are "You can name exact
  content to change" and "Top hits converge (~70%) on one area/path". It ends with "Batch search → minimal plan →
  complete task."
  ([GPT-5 prompting guide](https://developers.openai.com/cookbook/examples/gpt-5/gpt-5_prompting_guide))

### 1.11 Persistence or check-ins: say which one you want

- **Persistence (keep going):** Anthropic's current sample:
  ```
  # Finishing work
  Please avoid stopping while you still owe work the user asked for. Be persistent and do not stop unless needed.
  While status notes are welcome, as is clarifying with the user on open decisions, carry on with work that does not
  depend on the user's answer without unnecessary stops.
  If you notice yourself inviting the user to redirect you or offering to wait, instead proceed on the next part of the
  task. ... Diagnose them first, and when they are not real blockers, work through them ...
  If someone clearly decided something is a hard blocker, such as a file marked not to be touched, ... leave it alone,
  say plainly what you found, and look for another safe way to finish the task. ... This does not override the need
  for confirmation on risky or destructive actions.
  ```
  In testing, "about half as many sessions ended with unfinished work", and output tokens rose about 30%.
  ([Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2))
- **Caution for Claude Code:** "Tell Claude to keep going, loop until done, don't be lazy" is listed under *What you
  can stop doing*: "lines like that are more likely to cause over-work than fix a stall. Giving Claude a check to pass
  is different, and still worth doing." ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))
  **How to reconcile the two:** the harness's own system prompt already pushes persistence. In a task prompt, a check
  to pass works better than "don't stop".
- **Name exactly what needs approval:** "Be specific about which actions need approval." Listing "sending messages to
  people outside this conversation" as an approval step made the model hold back about half of its routine requests to
  colleagues. When you approve, say exactly what is approved ("Yes, run the migration on the staging database"), not
  just "go". ([Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2))
- **Reversibility rule:** "take local, reversible actions like editing files or running tests, but for actions that
  are hard to reverse, affect shared systems, or could be destructive, ask the user before proceeding … do not use
  destructive actions as a shortcut. For example, don't bypass safety checks (e.g. --no-verify)…"
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- **Updates while it works:** "Before your first tool call, say in one sentence what you're about to do. While
  working, give a brief update only when you find something important or change direction. When you finish, lead with
  the outcome…"
  ([Prompting Claude Opus 5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5))
  **[non-Anthropic]** OpenAI's `<tool_preambles>` block asks the model to restate the goal, outline a plan, narrate
  each step, and "Finish by summarizing completed work distinctly from your upfront plan."
  ([GPT-5 prompting guide](https://developers.openai.com/cookbook/examples/gpt-5/gpt-5_prompting_guide))
- **Stop conditions:** "it's also common to include stopping conditions (such as a maximum number of iterations) to
  maintain control", and agents "can then pause for human feedback at checkpoints or when encountering blockers."
  ([Building effective agents](https://www.anthropic.com/engineering/building-effective-agents)). In Claude Code these
  are `--max-turns`, `--max-budget-usd` and spend limits
  ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md)).

### 1.12 Ask for a final report shaped for its reader

- ```
  # Communicating clearly
  Write for an intelligent but low-context reader. The person reading has not seen your tool calls, your reasoning or
  the files you opened... Put the key points in the first few sentences. ... Do not use a term or abbreviation that you
  made up during the work. ...
  ```
  ([Prompting Claude Fable 5.2](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2))
- For documents: "Match the length of written documents to what the task needs: cover the substance, but do not pad
  with filler sections, redundant summaries, or boilerplate."
  ([Prompting Claude Opus 5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5))
- For scripted runs, ask for a fixed, parseable final line: "Migrate $file to the new logger API and commit. Reply OK
  or FAIL." ([Claude Code best practices](https://code.claude.com/docs/en/best-practices.md))

### 1.13 Long-running and multi-session work

- First session: set up the scaffolding (an init script, a progress log, a feature list with every item failing, and
  a first commit). Later sessions: "only one feature at a time", leave code "appropriate for merging to a main branch",
  commit, and update the progress notes.
  ([Effective harnesses](https://anthropic.com/engineering/effective-harnesses-for-long-running-agents))
- A prescribed start routine: "Call pwd; you can only read and write files in this directory." "Review progress.txt,
  tests.json, and the git logs." "Manually run through a fundamental integration test before moving on to implementing
  new features."
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- Keep structured state in JSON, free-form notes in text, and history in git. "the model is less likely to
  inappropriately change or overwrite JSON files compared to Markdown files." (same two sources)
- If the harness compacts context, tell the model: "Your context window will be automatically compacted … do not stop
  tasks early due to token budget concerns. As you approach your token budget limit, save your current progress and
  state to memory…" (Prompting best practices)

### 1.14 What to leave out

| Leave out | Why | Source |
| :- | :- | :- |
| Architecture or file-layout descriptions Claude can read | "Claude reads the repo itself. Only write down what isn't in there." | [CC best practices](https://code.claude.com/docs/en/best-practices.md) |
| `think hard`, `be thorough`, `think step by step` | These are "ordinary prompt text rather than keywords." Effort is the real control. `ultrathink` still requests deeper reasoning for one turn. | same |
| IMPORTANT and ALL CAPS stacked on a rule | "piling on emphasis mostly makes Claude over-apply the rule." Turn a rule that must not bend into a hook or deny rule. | same; also [Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices) ("soften any aggressive language") |
| "keep going / don't be lazy" | Causes over-work. Give a check instead. | CC best practices |
| Generic "verify your work" and "double-check" lines (Opus 5 and later) | Cause over-verification "with no loss in quality" when removed | [Opus 5 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5) |
| Standing "use subagents" lines | Delegation "multiplies cost and time when applied to small tasks" | same |
| A long list of edge cases | Use "diverse, canonical examples", not a "laundry list of edge cases" | [Context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents) |
| Instructions that contradict each other | "if two instructions contradict each other, Claude may pick one arbitrarily" | [Memory docs](https://code.claude.com/docs/en/memory); **[non-Anthropic]** the GPT-5 guide's healthcare example shows reasoning tokens spent reconciling conflicts |
| Old cautions whose reason has gone | "Delete those whose reasons no longer hold, and rewrite absolute rules with their scope and reason." Write "ask for approval before deleting files", not "never delete files". | [Fable 5.2 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2) |
| Token budgets shown to the model in prompt text | "removing a large budget lowered cost, with equivalent performance" | same |

### 1.15 Guidelines versus guarantees

- "Every instruction you give Claude Code is one of these: non-deterministic (prompt, CLAUDE.md, skill)… or
  deterministic (hook, deny rule, managed setting)." "If something has to happen every time, make it a hook, a deny
  rule, or a managed setting. `CLAUDE.md` is for guidelines, and Claude is allowed to decide a guideline doesn't
  apply." ([CC best practices](https://code.claude.com/docs/en/best-practices.md))
- "If you keep adding emphasis to a `CLAUDE.md` line and Claude still misses it, that's a sign the line belongs in a
  hook." (same page)

### 1.16 Steering a session that drifts

- "Watch the first minute, press `Esc` the moment Claude drifts, and after two failed corrections run `/clear` and
  write a better prompt instead of a third." A clean session with a better prompt "almost always outperforms" a long
  session full of corrections. ([CC best practices](https://code.claude.com/docs/en/best-practices.md);
  [engineering post](https://www.anthropic.com/engineering/claude-code-best-practices))

---

## 2. How to write a sub-agent or delegation brief

### 2.1 Why a brief needs more than a short request

- A new subagent "doesn't see your conversation history, the skills you've already invoked, or the files Claude has
  already read." It gets its own system prompt, the task message, CLAUDE.md, a git status snapshot and any preloaded
  skills. A **fork** is the exception, because it inherits the whole conversation.
  ([Subagents docs](https://code.claude.com/docs/en/sub-agents))
- So the brief is the subagent's whole world. Anything you know but do not write down is lost.

### 2.2 What the brief must contain (Anthropic's multi-agent research system)

- "Each subagent needs an objective, an output format, guidance on the tools and sources to use, and clear task
  boundaries." "Without detailed task descriptions, agents duplicate work, leave gaps, or fail to find necessary
  information."
  ([How we built our multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system))
- Failure example: the brief "research the semiconductor shortage" led one subagent to cover the 2021 chip crisis
  while two others duplicated work on 2025 supply chains. (same post)
- The open-sourced lead-agent prompt (`research_lead_agent.md` in Anthropic's cookbook, `patterns/agents/prompts/`)
  lists the parts of a task description, as reported by a secondary summary: **one core objective, expected output
  format, relevant background, key questions, suggested starting points, source-quality guidelines, specific tools, and
  scope boundaries.** It also scales the number of subagents: 1 for simple queries, 2–3 for standard ones, 3–5 for
  medium, 5–10 for high complexity, and "never more than 20". It gives each subagent a tool-call budget of under 5 for
  simple tasks, about 10 for hard ones and up to 15 for very hard ones.
  (Secondary summary: [jc-aiwiki](https://jc-aiwiki.pages.dev/claude-ai/anthropic-cookbook-research-agent-prompts).
  Folder named by [Simon Willison](https://simonwillison.net/2025/Jun/14/multi-agent-research-system/):
  github.com/anthropics/anthropic-cookbook/tree/main/patterns/agents/prompts. GitHub could not be read directly in this
  session, so the original file was not checked.)
- **Put effort rules in the prompt:** agents "struggle to judge appropriate effort". The post's levels are: 1 agent
  with 3–10 tool calls for fact-finding, 2–4 subagents with 10–15 calls each for comparisons, and 10 or more subagents
  for complex research. ([Multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system))
- **Search strategy:** "start with short, broad queries, evaluate what's available, then progressively narrow focus."
  Add source-quality rules, because early agents "consistently chose SEO-optimized content farms over authoritative but
  less highly-ranked sources". (same post)
- **Return format:** each subagent returns "a condensed, distilled summary of its work (often 1,000-2,000 tokens)".
  ([Context engineering](https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents)). The
  Claude Code docs add: "Ask for short summaries back, so twenty results don't fill your context anyway."
  ([CC best practices](https://code.claude.com/docs/en/best-practices.md))

### 2.3 When to delegate, and when not to

- Delegation pays off for parallel independent work, for keeping long output out of the main context, for a reviewer
  "that hasn't seen how the code was written", and for giving a task fewer tools. "Handing the same task to a subagent
  doesn't make the answer any better." A new subagent may even be *slower*, because it has to rebuild context.
  ([CC best practices](https://code.claude.com/docs/en/best-practices.md))
- Damping prompt: "Delegate to a subagent only for large tasks that are genuinely independent and parallelizable, such
  as a wide multi-file investigation. Do not delegate work you can finish yourself in a handful of tool calls, and do
  not use subagents to verify or double-check your own work. If one subagent can complete the task, use one rather
  than several, and keep spawn counts low."
  ([Prompting Claude Opus 5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5))
- Hard caps: `CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH`, `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS`, and the SDK option
  `max_budget_usd`. (same page)
- **Reviewer briefs:** tell the reviewer to report only correctness gaps against the spec and to "skip style". "A
  reviewer that's asked to find problems will always find *something*. If you fix every finding, you end up with extra
  abstraction layers and tests for cases that can't happen." Example: "use a subagent to review the rate limiter diff
  against SPEC.md, check every requirement is implemented and the listed edge cases have tests, report gaps that
  affect correctness and skip style". ([CC best practices](https://code.claude.com/docs/en/best-practices.md))
- **Prefer an outside evaluator to self-grading:** "agents reliably skew positive when grading their own work", and
  "tuning a standalone evaluator to be skeptical turns out to be far more tractable" than making the generator
  critical of itself. ([Harness design](https://anthropic.com/engineering/harness-design-long-running-apps))

### 2.4 Subagent definition files (`.claude/agents/*.md`)

- Only `name` (up to 256 characters, no `:`) and `description` are required. Other fields: `tools`,
  `disallowedTools`, `model` (`sonnet`, `opus`, `haiku`, `fable`, a full model ID, or `inherit`), `permissionMode`,
  `maxTurns`, `skills`, `mcpServers`, `hooks`, `memory`, `effort`, `isolation: worktree`, `background`, and others. The
  body becomes the system prompt. ([Subagents docs](https://code.claude.com/docs/en/sub-agents))
- The description drives automatic delegation. To encourage it, "include phrases like 'use proactively'". Claude Code
  warns when the combined descriptions of custom subagents pass **15,000 tokens**, so put detail in the body. (same page)
- Best practices: "Design focused subagents… Write descriptions that single out one subagent… Limit tool access…
  Check into version control". A read-only reviewer with `tools: Read, Grep, Glob` is limited by the harness, not just
  asked to behave. (same page; [CC best practices](https://code.claude.com/docs/en/best-practices.md))

### 2.5 Brief template (built from the sources above)

```
GOAL: <one core objective>. WHY: <what the result feeds into / who reads it>.
BACKGROUND YOU CAN'T SEE: <decisions, constraints, prior findings, paths already ruled out>.
SCOPE: In: <...>. Out: <...> (another agent covers <...>; do not duplicate).
START HERE: <files / URLs / commands>. SOURCES: prefer <official docs> over <blogs/SEO pages>.
TOOLS: use <X> for <Y>; read-only unless told otherwise; ask before <specific risky action>.
EFFORT: about <N> tool calls; stop when <early-stop condition>.
DONE WHEN: <pass/fail check, or the questions that must be answered>.
RETURN: <format>, under <N> words; include evidence (commands + output, file:line, URLs);
        mark anything unverified; say what you could not do and why.
```

---

## 3. Authoring SKILL.md

### 3.1 Frontmatter: exact limits

**Agent Skills spec (API, claude.ai, Claude Code)**
([Skill authoring best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices);
[Agent Skills overview](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)):

| Field | Rule |
| :- | :- |
| `name` | Required. **Maximum 64 characters.** Lowercase letters, numbers and hyphens only. No XML tags. Must not contain the reserved words `anthropic` or `claude`. |
| `description` | Required. **Non-empty, maximum 1,024 characters.** No XML tags. "Should describe what the Skill does and when to use it." |

**Claude Code additions** ([Claude Code skills docs](https://code.claude.com/docs/en/skills)):

- All fields are optional there. `name` defaults to the directory name, and `description` is recommended.
- "the combined `description` and `when_to_use` text is truncated at **1,536 characters** in the skill listing", so
  "Put the key use case first."
- Other fields: `when_to_use`, `argument-hint`, `arguments`, `disable-model-invocation` (default false),
  `user-invocable` (default true), `allowed-tools`, `disallowed-tools`, `model`, `effort`, `context: fork`, `agent`,
  `background`, `hooks`, `paths` (globs that activate the skill), `shell`, `metadata`, `license`, and `compatibility`
  (up to 500 characters). Unknown fields are ignored without an error.
- Use `disable-model-invocation: true` for workflows with side effects, such as a release, so the skill runs only when
  a person types `/name`. ([CC best practices](https://code.claude.com/docs/en/best-practices.md))
- `$ARGUMENTS`, `$0`/`$1`, and named `$name` are substituted. `` !`command` `` runs a shell command before the skill is
  sent to Claude and puts the output in its place. A failed command aborts the whole skill.
- After compaction, Claude Code re-attaches the first **5,000 tokens** of each recently used skill, within a combined
  budget of **25,000 tokens**.
- Custom slash commands are now skills. `.claude/commands/x.md` still works, but `.claude/skills/x/SKILL.md` is
  preferred because it supports extra files.

### 3.2 Writing the description

- Write in the **third person**, because the description is injected into the system prompt. Good: "Processes Excel
  files and generates reports". Avoid: "I can help you…" and "You can use this to…"
  ([Skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices))
- Include **what it does and when to use it, with key terms**. Claude chooses from "potentially 100+ available
  Skills" using this text alone. Example: "Extract text and tables from PDF files, fill forms, merge documents. Use
  when working with PDF files or when the user mentions PDFs, forms, or document extraction." Avoid "Helps with
  documents", "Processes data" and "Does stuff with files". (same page)
- Make it **a little "pushy"** to counter undertriggering: "Make sure to use this skill whenever the user mentions
  dashboards, data visualization, internal metrics, or wants to display any kind of company data, even if they don't
  explicitly ask for a 'dashboard.'" All "when to use" information goes in the description, not the body.
  ([skill-creator](https://github.com/anthropics/skills/blob/main/skills/skill-creator/SKILL.md))
- **Balance:** Opus 4.5 and later follow the system prompt closely, so "CRITICAL: You MUST use this tool when…" can
  cause overtriggering. Write "Use this tool when…".
  ([Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices))
- **Naming:** a gerund is preferred (`processing-pdfs`). Noun phrases (`pdf-processing`) and action phrases
  (`process-pdfs`) are acceptable. Avoid `helper`, `utils`, `tools`, `documents` and `data`.
  ([Skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices))

### 3.3 Size and progressive disclosure

- **Three levels of loading**
  ([overview](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview)):
  1. Metadata is always loaded, at about 100 tokens per skill.
  2. The SKILL.md body loads when the skill triggers, and should be under 5k tokens.
  3. Bundled files cost nothing until read, and scripts run with only their output entering context. "No practical
     limit on bundled content."
- **Body length:** "Keep the `SKILL.md` body under 500 lines for optimal performance." Split into separate files as it
  nears that.
  ([Skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices);
  [CC skills](https://code.claude.com/docs/en/skills))
- **Link reference files one level deep from SKILL.md.** Nested links lead Claude to preview with `head -100` and miss
  content.
- **Give reference files over 100 lines a table of contents** (best-practices page). The skill-creator says over 300
  lines. Treat 100 as the safe threshold.
- **Organise by domain** (`reference/finance.md`, `reference/sales.md`) so only the relevant file loads. Name files by
  content (`form_validation_rules.md`, not `doc2.md`). Use forward slashes in paths.
- **Conciseness:** "Default assumption: Claude is already very smart." Ask of each paragraph: "Does this paragraph
  justify its token cost?" The page's example is a 50-token PDF snippet that does the job of a 150-token version.

### 3.4 Degrees of freedom; scripts versus instructions

- Match specificity to how fragile the task is. Use **high freedom** (prose heuristics) when many approaches are valid,
  **medium** (pseudocode or a script with parameters) when there is a preferred pattern, and **low** ("Run exactly this
  script… Do not modify the command") for fragile, ordered operations. The page's picture: a "narrow bridge with
  cliffs" versus an "open field".
  ([Skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices))
- **Prefer scripts for deterministic operations.** They are more reliable than generated code, cost no context, and
  give the same result each time. **Say whether to run or read** a script: "Run `analyze_form.py` to extract fields"
  (execute) versus "See `analyze_form.py` for the extraction algorithm" (read as reference). (same page)
- **Scripts should "solve, don't defer".** Handle errors inside the script, and document constants ("no voodoo
  constants"). Validation scripts should print specific, actionable errors: "Field 'signature_date' not found.
  Available fields: …" (same page)
- **Workflows and feedback loops:** give a checklist that Claude copies and ticks off, and a validate → fix → repeat
  loop ("Only proceed when validation passes"). For batch or destructive operations use plan → validate plan →
  execute → verify with an intermediate file such as `changes.json`. (same page)
- **Other rules:** give one default with an escape hatch rather than a list of options. Do not include facts that
  will go out of date (use a collapsed "Old patterns" section). Use one term consistently. Name MCP tools fully
  (`ServerName:tool_name`). Do not assume packages are installed. (same page)

### 3.5 Building and testing a skill

- **Write evaluations first:** run Claude on representative tasks without the skill, note the failures, build
  **three** scenarios, measure a baseline, then write the minimum instructions that fix it. Test with Haiku, Sonnet and
  Opus. (same page)
- **The Claude A / Claude B loop:** one Claude instance helps write the skill and a fresh instance uses it on real
  tasks. Watch the second instance for unexpected exploration paths, missed links, sections it relies on too much, and
  bundled files it ignores. (same page)
- **Generalise, don't overfit:** "Rather than put in fiddly overfitty changes, or oppressively constrictive MUSTs… try
  branching out and using different metaphors." "Keep the prompt lean… read the transcripts, not just the final
  outputs." ([skill-creator](https://github.com/anthropics/skills/blob/main/skills/skill-creator/SKILL.md))
- **Security:** "Use Skills only from trusted sources." A malicious skill can direct tool calls that do not match its
  stated purpose. ([overview](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview))

### 3.6 CLAUDE.md versus skills versus hooks (where each instruction belongs)

- **CLAUDE.md** holds facts needed in every session: commands, conventions, gotchas. Keep it **under 200 lines** per
  file. `@imports` can nest up to **four hops** and do *not* reduce context cost. Claude Code skips files over 4 MiB.
  "Would removing this cause Claude to make mistakes?" If not, cut the line.
  ([Memory docs](https://code.claude.com/docs/en/memory);
  [engineering post](https://www.anthropic.com/engineering/claude-code-best-practices))
- **`.claude/rules/*.md` with `paths:`** holds rules that apply to one area of the codebase and load only there.
- **Skills** hold multi-step procedures and team knowledge, loaded on demand.
- **Hooks and deny rules** hold anything that must happen every time.
  ([CC best practices](https://code.claude.com/docs/en/best-practices.md))

---

## 4. Failure modes of vague agent prompts, and the fix for each

| # | Failure mode (what you see) | Cause | Fix | Source |
| :- | :- | :- | :- | :- |
| 1 | **Builds the wrong thing**, or rediscovers the same fact every session | Missing information that is not in the repo | Name the symptom, location, preference and constraint. Put recurring facts in CLAUDE.md. | [CC best practices](https://code.claude.com/docs/en/best-practices.md) |
| 2 | **Says "done" and it isn't** | No check that returns pass or fail | Name the check. Require its output as evidence. Use `/goal` or a Stop hook for unattended runs. | same |
| 3 | **Declares victory early** on a large task, or marks features done without testing | Partial progress looks finished | Keep a feature list in JSON with every item failing at the start. Mark an item passing only after an end-to-end test. Work on one feature at a time. | [Effective harnesses](https://anthropic.com/engineering/effective-harnesses-for-long-running-agents) |
| 4 | **One-shotting**: tries everything at once and runs out of context half-way | No limit on how much to do per session | "only one feature at a time". Commit plus progress notes per step. | same |
| 5 | **Gaming the tests**: hard-coded values, special cases, edited tests | The tests became the goal | Use the "general-purpose solution… Tests are there to verify correctness, not to define the solution" prompt. Forbid editing tests. Ask it to report bad tests. | [Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices) |
| 6 | **Overengineering**: extra files, abstractions, unrequested refactors | Unclear scope plus model eagerness | Use the anti-overengineering or "deliver what was asked" prompt. Say "mention it at the end instead of doing it". | same; [Opus 5 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5) |
| 7 | **Under-delivering**: the minimal reading of "make X better" | Claude cannot see how much you hoped for | "be ambitious:" plus the list of what the fuller version includes | [CC best practices](https://code.claude.com/docs/en/best-practices.md) |
| 8 | **Only suggests** when you wanted changes, or **edits** when you wanted advice | Ambiguous verb ("can you suggest…") | Use an imperative verb. Use `<default_to_action>` or `<do_not_act_before_instructions>`. | [Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices) |
| 9 | **Hallucinates code facts** | Answers before reading | `<investigate_before_answering>`. Pass `@file` references. | same |
| 10 | **Subagents duplicate work or leave gaps** | Brief too short ("research the semiconductor shortage") | Objective, output format, tools and sources, boundaries, and who covers what | [Multi-agent research](https://www.anthropic.com/engineering/multi-agent-research-system) |
| 11 | **Spawns 50 subagents for a simple query**, or searches endlessly for sources that don't exist | No effort budget | Put scaling rules and tool-call budgets in the prompt. Use the damping prompt and hard caps. | same; [Opus 5 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5) |
| 12 | **Low-quality sources** (SEO farms) | No source-quality guidance | Name the preferred source types. Start broad, then narrow. | [Multi-agent research](https://www.anthropic.com/engineering/multi-agent-research-system) |
| 13 | **Self-review approves weak work** | Agents "skew positive when grading their own work" | Use a separate reviewer with the spec and "report gaps that affect correctness and skip style" | [Harness design](https://anthropic.com/engineering/harness-design-long-running-apps); [CC best practices](https://code.claude.com/docs/en/best-practices.md) |
| 14 | **Reviewer nitpicks forever**, and fixing every finding bloats the code | "A reviewer that's asked to find problems will always find *something*" | Limit the review to correctness against the spec. Skip style. | [CC best practices](https://code.claude.com/docs/en/best-practices.md) |
| 15 | **Over-verification and over-work**: repeated re-checks, reviewer subagents, high cost | Old-style "always verify / double-check / keep going" lines stack on top of the model's own habits | Remove the generic lines. Keep one named check. "When the work … is done and its checks pass, stop and report." | [Opus 5 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5); [Sonnet 5.5 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5) |
| 16 | **Stops early** to ask permission for routine steps, or "offers to wait" | Vague approval rules, piled-up cautions | List exactly which actions need approval. Use the "Finishing work" block. Rewrite "never X" as "ask before X". | [Fable 5.2 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2) |
| 17 | **Destructive shortcut** (`--no-verify`, force-push, deleting unfamiliar files) | No reversibility rule | Use the reversibility prompt. Enforce with deny rules or hooks. | [Prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices) |
| 18 | **UI "looks fine" in code but is broken or generic on screen** | No visual check, no taste criteria | Screenshot loop against a reference. Named design criteria. Test "as a human user would". | [Effective harnesses](https://anthropic.com/engineering/effective-harnesses-for-long-running-agents); [Harness design](https://anthropic.com/engineering/harness-design-long-running-apps) |
| 19 | **Rule ignored** despite IMPORTANT | The file is too long, or the rule can't have exceptions | Shorten CLAUDE.md to under 200 lines. Move the rule to a hook. | [CC best practices](https://code.claude.com/docs/en/best-practices.md); [Memory](https://code.claude.com/docs/en/memory) |
| 20 | **Session spirals** after repeated corrections | Context full of failed attempts | After two failed corrections, `/clear` and write a better prompt that includes what you learned | [CC best practices](https://code.claude.com/docs/en/best-practices.md) |
| 21 | **Unreadable final report** (made-up terms, buried conclusion) | Writing for itself, not the reader | Use the "Communicating clearly" block: lead with the outcome, no invented terms | [Fable 5.2 guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2) |
| 22 | **[non-Anthropic]** Wastes reasoning on contradictory instructions | The prompt conflicts with itself | Review the prompt for conflicts and say which rule wins | [GPT-5 guide](https://developers.openai.com/cookbook/examples/gpt-5/gpt-5_prompting_guide) |

---

## 5. Before and after examples

Each example is modelled on the patterns cited above. Examples B and D use Project NET context (Roblox, Rojo,
Studio MCP, `lune run tools/check_all`) to show how the general method applies here. The file names, numbers and
rules in examples B–D (for example `Scoring.luau`, the 0.1s contact window, the deuce rules) are made up for
illustration. They were not checked against the repo or the GDD.

### Example A: "fix the login bug" (from the Claude Code docs, then extended)

**Before:** `fix the login bug`

**Docs' version:** "users report login fails after the session times out. look at token refresh in src/auth/, write a
failing test that reproduces it, then fix it"
([CC best practices](https://code.claude.com/docs/en/best-practices.md))

**Full agent version:**
```
Users report login fails after the session times out (they get a 401 and are bounced to /login even though the
refresh token is valid). Likely area: token refresh in src/auth/ (refresh.ts, session.ts). Repro: log in, wait out
the 15-minute access-token TTL (or set ACCESS_TTL=5s in .env.test), then load /dashboard.

1. Read the refresh path before changing anything; tell me the root cause in two sentences.
2. Write a failing test that reproduces it (red), then fix it (green). Don't edit existing tests; if one is wrong,
   tell me instead.
3. Fix the root cause only — no refactors of surrounding auth code, no new dependencies.
Done when: the new test and `pnpm vitest run src/auth` pass and `pnpm tsc --noEmit` is clean. Paste the commands and
their output. Ask before touching anything under src/auth/crypto/.
```
**Why each line is there:** the symptom and location (§1.3). Reading before editing (§1.10). Red/green and
protected tests (§1.8). Scope out (§1.4). A pass/fail definition of done with evidence (§1.6, §1.7). A named approval
point (§1.11).

### Example B: "make the spikes look better" (visual, subjective)

**Before:** `make the spikes look better`

**After:**
```
Goal: a spike in Project NET should read as the most powerful hit in the game — a player watching on a phone should
instantly tell a spike from a set or a dig. Right now it doesn't: the spike VFX is the same size as a dig and the
contact frame has no flash (screenshot attached).

Scope: in — the spike contact burst, ball trail, and impact-on-floor effect, plus their timing; reuse the existing
vfx-flipbook skill and Config.luau for any numbers. Out — animations, sounds, camera shake, other actions.
Be ambitious within that scope: anticipation, contact, and impact should each have a distinct beat.

Criteria (judge against these, not "is it pretty"): readability at phone size, clear hierarchy vs. set/dig,
timing that matches the 0.1s contact window, flash-safety (no full-screen white frames), mobile particle budget.

Verification: run `lune run tools/check_all`. If Studio MCP is connected, start a playtest, trigger a spike, a set, and
a dig, and screen_capture each at the contact frame and at impact; compare them side by side, list remaining
differences against the criteria, fix, and re-capture. Return the before/after captures and the emitter settings you
changed. If Studio isn't reachable, say so and mark the playtest skipped rather than claiming it looks right.
```
**Why:** the goal and why (§1.1). Scope in and out, with a targeted "be ambitious" (§1.4). Named criteria instead
of taste (§1.9, [harness design](https://anthropic.com/engineering/harness-design-long-running-apps)). A screenshot
loop with "list differences and fix them" (§1.9). Evidence back, and an honest skip when the check cannot run (§1.7,
and the Sonnet 5.5 verification prompt).

### Example C: "research X" (delegated research)

**Before:** `research how other games do ball physics netcode`

**After (written as an orchestrator brief):**
```
Objective: decide whether Project NET should simulate the ball server-authoritatively with client prediction, or let
the hitting client own the ball briefly. The answer feeds an ADR the Architect will write, so I need trade-offs, not a
tutorial.

Key questions: (1) how do shipped Roblox sports games handle ball ownership and latency? (2) what does Roblox's own
documentation say about network ownership and physics replication? (3) what latency (ms) makes each approach visibly
fail for a spike?
Sources: prefer Roblox Creator Docs, DevForum posts by Roblox staff, and GDC/engineering talks; treat SEO listicles as
low-quality. Start with short broad searches, then narrow.
Out of scope: rollback netcode for fighting games, non-Roblox engines except as brief contrast.
Effort: about 10–15 tool calls; stop when each question has two independent credible sources or you've established it
isn't documented.
Return: under 800 words — a table (approach | how it works | failure mode | latency where it breaks | source URL),
then a 3-sentence recommendation with confidence level. Mark any claim you could not verify.
```
**Why:** each part of the multi-agent brief is present (objective, output format, tools and sources, boundaries).
The effort budget and stop rule prevent "scouring the web endlessly". Source-quality rules counter SEO farms. Start
broad, then narrow. A condensed return keeps the lead agent's context small (§2.2).

### Example D: "add tests" (scope and test quality)

**Before:** `add tests for the scoring module`

**After:**
```
Add tests for src/shared/Scoring.luau covering rally scoring edge cases: deuce at 24–24 (win by 2), set point on a
service fault, and side-switch at 8 points in set 3. First run the existing suite (`lune run tools/check_all`) so you
see the test patterns in tests/; match them. No mocks of Scoring internals — drive it through its public API.
If a test reveals a real bug, stop and report it with the failing output instead of changing Scoring.luau.
Done when check_all passes with the new specs included; show the `[check_all] affected:` line and the spec names.
```
**Why:** the specific edge cases follow the docs' "covering the edge case where the user is logged out. avoid mocks"
pattern ([engineering post](https://www.anthropic.com/engineering/claude-code-best-practices)). "First run the tests"
comes from Willison (§1.8). Reporting a bug instead of silently changing behaviour keeps the scope (§1.4). The
evidence line makes the result checkable (§1.7).

### Example E: unattended or batch work

**Before:** `migrate everything to the new logger`

**After (headless):**
```bash
for file in $(cat files.txt); do
  claude --bare -p "Migrate $file to the new logger API and commit. Reply OK or FAIL." \
    --allowedTools "Read,Edit,Bash(git add *),Bash(git commit *)" \
    --permission-mode dontAsk --max-turns 20
done
```
"Try it on three files first, see what goes wrong, fix the prompt, then run the rest."
([CC best practices](https://code.claude.com/docs/en/best-practices.md))
**Why:** each run handles one unit. Tools are limited by the harness. The turn cap is the stop condition. The final
line can be parsed. The prompt is tested on a small sample before scaling up.

---

## 6. Checklist: turning a short request into an agent prompt

1. **Goal and why.** What outcome, for whom, and what it feeds into.
2. **What it can't see.** Symptom, repro steps, location (`@path`), decisions, constraints, prior attempts. Leave out
   what the repo already shows.
3. **Scope.** In and out. "Be ambitious: …" or "only what was asked; mention extras at the end".
4. **Act or advise.** Use an imperative verb. Say "plan first, then stop" if you want a plan.
5. **Done =** a check that returns pass or fail (test, build, lint, script, screenshot against a reference), or named
   criteria for subjective work.
6. **Evidence back.** Commands and output, screenshots, file:line, URLs. Say what was *not* checked and why.
7. **Guardrails.** The exact actions that need approval. Protected files and tests. No destructive shortcuts.
8. **Budget and stop.** Effort or tool-call budget, an early-stop rule, `--max-turns`.
9. **Report shape.** Lead with the outcome, plain words, length limit.
10. **Cut** generic "think hard / be thorough / double-check / keep going / IMPORTANT" lines and contradictions.

---

## Sources

**Anthropic, engineering blog**
- Claude Code: Best practices for agentic coding: https://www.anthropic.com/engineering/claude-code-best-practices
- Building effective agents: https://www.anthropic.com/engineering/building-effective-agents
- Effective context engineering for AI agents: https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents
- Writing effective tools for agents: https://www.anthropic.com/engineering/writing-tools-for-agents
- How we built our multi-agent research system: https://www.anthropic.com/engineering/multi-agent-research-system
- The "think" tool: https://www.anthropic.com/engineering/claude-think-tool (now superseded: Anthropic recommends
  extended or adaptive thinking "instead of a dedicated think tool in most cases". The tool helped most for policy-heavy,
  sequential, tool-output-heavy tasks; τ-Bench airline pass^1 went from 0.370 to 0.570 with an optimised prompt.)
- Effective harnesses for long-running agents: https://anthropic.com/engineering/effective-harnesses-for-long-running-agents
- Harness design for long-running application development: https://anthropic.com/engineering/harness-design-long-running-apps
- Building agents with the Claude Agent SDK: https://claude.com/resources/articles/building-agents-with-the-claude-agent-sdk
- Building verification loops in Claude Code with skills: https://claude.com/blog/building-verification-loops-in-claude-code-with-skills

**Anthropic, documentation**
- Claude Code best practices: https://code.claude.com/docs/en/best-practices.md
- Claude Code common workflows: https://code.claude.com/docs/en/common-workflows
- Claude Code memory (CLAUDE.md): https://code.claude.com/docs/en/memory
- Claude Code skills: https://code.claude.com/docs/en/skills
- Claude Code subagents: https://code.claude.com/docs/en/sub-agents
- Prompting best practices: https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices
- Prompting Claude Opus 5: https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-opus-5
- Prompting Claude Fable 5.2: https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-fable-5-2
- Prompting Claude Sonnet 5.5: https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-sonnet-5-5
- Skill authoring best practices: https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices
- Agent Skills overview: https://platform.claude.com/docs/en/agents-and-tools/agent-skills/overview
- skill-creator skill (Anthropic): https://github.com/anthropics/skills/blob/main/skills/skill-creator/SKILL.md (read from
  the local copy at /mnt/skills/examples/skill-creator/SKILL.md)
- Research agent prompts (cookbook): github.com/anthropics/anthropic-cookbook/tree/main/patterns/agents/prompts. Not
  readable here. Contents taken from the secondary summary at https://jc-aiwiki.pages.dev/claude-ai/anthropic-cookbook-research-agent-prompts

**Non-Anthropic**
- [non-Anthropic] Simon Willison, Designing agentic loops: https://simonwillison.net/2025/Sep/30/designing-agentic-loops
  (clear goals plus trial-and-error tasks, sandboxing, scoped credentials with budget caps, tests "massively amplify"
  agents)
- [non-Anthropic] Simon Willison, Red/green TDD: https://simonwillison.net/guides/agentic-engineering-patterns/red-green-tdd/
- [non-Anthropic] Simon Willison, First run the tests: https://simonwillison.net/guides/agentic-engineering-patterns/first-run-the-tests/
- [non-Anthropic] Simon Willison on the multi-agent research post: https://simonwillison.net/2025/Jun/14/multi-agent-research-system/
- [non-Anthropic] OpenAI GPT-5 prompting guide (agentic eagerness, `<context_gathering>`, `<persistence>`,
  `<tool_preambles>`, contradictions, `<self_reflection>` rubric): https://developers.openai.com/cookbook/examples/gpt-5/gpt-5_prompting_guide
