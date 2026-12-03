# Planning, Architecture and Order of Operations: Project NET Knowledge File

> Research snapshot: **2026-12-03**. Scope: how to plan features, shape a Roblox / Luau codebase, order work and
> coordinate a small team of AI agents (one Architect, Coders A / B / C) that talk only through files in this repo.
> Each section gives principles, concrete practices, and an **Apply to Project NET** block with rules we could add to
> `coord/PROTOCOL.md` or the task template. The rules are proposals. The Architect decides, and rules that change the loop
> need the human's OK.
>
> **How to read the tags:**
> - **[Fetched]**: I read the source page on Dec 3 2026 and the claim matches it.
> - **[Fetched: description]**: only the talk's abstract was readable (GDC Vault). Anything beyond the abstract is marked separately.
> - **[Secondary]**: from a summary or notes page, not the original work.
> - **[Memory]**: from memory, not re-checked this pass. Treat it as plausible, not confirmed.
> - **[Repo]**: a fact about this repo, read from the files on Dec 3 2026.
> - **[Inference]**: my reasoning from the sources, applied to our setup.
>
> Source numbers like `[S12]` refer to the list at the end.

---

## TL;DR

1. **Most of our pain is integration, not design.** Duplicate work, stale-baseline red mains and unflipped flags are all
   problems of work-in-progress that sits too long between "started" and "decided". The research on this is consistent
   ([S2], [S3], [S13], [S14]): integrate at least daily (we already do it every iteration), keep every commit green, and
   make "done" mean *decided and cleaned up*, not just *built*.
2. **A claim is a lock, and a successful push is the only way to take it** [Inference from S44]. Claude Code's own
   agent teams use file locking to claim tasks ([S44] [Fetched]). Our version is git: the claim commit wins only when
   its push succeeds. Then you start coding. Claims need a key that names exactly one unit of work, so a "part 2 step 3
   Studio row" can't collide with "part 2".
3. **Every flag needs a decision task when it is created, a decision rule written before the measurement, and a delete
   task after the decision** ([S1] [Fetched]: "Savvy teams view their Feature Toggles as inventory which comes with a
   carrying cost"; add a removal task when the toggle is created; cap the number of toggles). [Repo] Config has about
   a dozen 0 / 1 behaviour switches sitting at 0, and several are already decided "stays 0" with their code still in place.
4. **Pin the baseline and move one variable at a time.** Record the base sha and the default sim hash before you edit.
   Measure against that hash. If the default hash moved before your push, re-measure. Never flip two flags in one commit
   (Beck: "Baseline measurement", "One thing at a time" [S31] [Fetched]).
5. **Refactors keep the hash IDENTICAL, behaviour changes say how they move it.** Google [S9] and Beck [S31], [S32]
   both say to separate structure changes from behaviour changes. Our seeded sim hash gives a cheap, objective proof that
   a commit is a pure refactor [Inference]. Most teams don't have that. Use it.
6. **Vertical slices, but land them dark.** Plan features as thin end-to-end slices (input → server validation →
   trajectory → render → bot → sim) [S34], [S35]. Land each slice behind a flag at 0, with the hash IDENTICAL
   (branch by abstraction [S4], keystone interface [S2]). Main stays green, and the slice is still integrated.
7. **Pure shared logic is our biggest architectural asset. Studio is the scarcest resource.** Push every decision into
   pure, Lune-testable helpers. Make Studio rows a separate, claimable, batchable unit with a stated offline proxy.
   Order the work offline first, Studio second, human feel last. Nothing offline ever waits on Studio.
8. **Size a work unit as "one self-contained change that ends green inside one iteration".** Google's "one
   self-contained change", about 100 lines being reasonable and 1,000 too large [S9]; Anthropic's "one feature at a
   time" and "leave the environment in a clean state" [S39]. A unit that can't end green in one iteration is split
   before it is claimed.
9. **Write the task so a fresh agent can execute it cold.** Anthropic's multi-agent lessons [S41]: vague tasks make
   agents "duplicate work, leave gaps". Every task needs an objective, an output format, its boundaries (files and lane),
   dependencies, a baseline, pre-declared pass numbers and a definition of done.
10. **When blocked, park and switch. Never wait.** Two real attempts, then a `Q-###` with a proposed answer, then other
    work (we already do this). Add a per-lane **standby list** of small offline items (flag deletes, missing mutation
    rows, docs-comment fixes) so a usage-limited or Studio-blocked coder always has something useful to do.

---

## 1. Planning a feature

### 1.1 Design docs and RFCs

**Principles**
- A design doc exists to record **trade-offs**: "the place to write down the trade-offs you made in designing your
  software" ([S12] [Fetched]). Its sections are context and scope, goals and **non-goals**, the design, alternatives
  considered, and cross-cutting concerns.
- Skip it when the solution isn't ambiguous. A doc that only says "this is how we are going to implement it", with no
  alternatives, isn't worth the overhead ([S12] [Fetched]). For incremental work a **1–3 page mini design doc** is
  enough ([S12] [Fetched]).
- "Design it twice": sketch at least two radically different approaches before you pick one ([S16] [Secondary], from
  Ousterhout's *A Philosophy of Software Design*).
- Keep the doc alive. Update it when the build diverges from the plan ([S12] [Fetched]).

**Practices**
- A short RFC with a named decision owner, a review window and a recorded outcome (accepted, rejected or superseded).
- Non-goals written out in the doc. Our "describe-it-back" rule (PROTOCOL.md) already does this for the human's mechanic
  descriptions [Repo].

### 1.2 Vertical slices vs layers

**Principles**
- A **walking skeleton** is "a tiny implementation of the system that performs a small end-to-end function"; it should
  "link together the main architectural components", so that "the architecture and the functionality can then evolve
  in parallel" (Cockburn, [S34] [Fetched via mirror]).
- INVEST: a good story is Independent, Negotiable, Valuable (or *vertical*), Estimable, Small and Testable ([S35]
  [Fetched]).
- Google lists both ways to split a change. **Horizontal** splitting uses "shared code or stubs that help isolate changes
  between layers". **Vertical** splitting builds "smaller, full-stack, vertical features" ([S9] [Fetched]). Use both:
  draw a grid of layers against features, and make each cell its own change.
- Beck: "Take a big project, cut it into thin slices, and rearrange the slices to suit your context" ([S31] [Fetched]).

**For a game** [Inference]: a vertical slice of a mechanic is input → client prediction / animation → remote →
server validation → authoritative state (Trajectory) → replication → render → bot use → sim hash and stats. A slice
that stops at "pure helper + tests" is a **layer**. That is fine as one cell of the grid, but it is not the feature. Plan
the whole column so nobody forgets the bot path or the sim row.

### 1.3 Spikes and prototypes behind flags

**Principles**
- A spike is "a very simple program to explore potential solutions". It reduces technical risk or makes an estimate
  reliable, and "Most spikes are not good enough to keep" ([S33] [Fetched]).
- Nystrom: "If you write throwaway code, you *must* ensure you're able to throw it away" ([S17] [Fetched]).
  Prototypes that quietly ship become permanent debt.
- Fowler's YAGNI: code for a *presumptive* feature has a cost to build, a cost of delay, a **cost to carry** and a cost
  to repair. The cost to carry lasts until the code is removed ([S6] [Fetched]). A flag that holds dormant code pays the
  cost to carry the whole time [Inference from S6 and S1].

**Practices**
- Give a spike a timebox and a **question**, and make its output a **report** (numbers, a cause table), not merged
  behaviour. When a spike's code has to land so it can be measured in the sim, land it as a release / experiment toggle
  at 0 with the hash IDENTICAL, and create its decision task at the same time ([S1] [Fetched]).

### 1.4 Acceptance criteria and definition of done

**Principles**
- The Definition of Done is "a formal description of the state of the Increment when it meets the quality measures".
  Work that doesn't meet it "cannot be released or even presented" and goes back to the backlog ([S36] [Fetched]).
- Acceptance criteria must be **testable in principle** (the T in INVEST [S35]). The best ones are checkable by a
  machine.
- Anthropic, on agent harnesses: agents tend to declare victory early. The fix is a complete feature list in which each
  item is marked passing only after it is verified end to end ([S39] [Fetched]). "Claude stops when the work looks done",
  so give it a verification target ([S38] [Fetched]).
- Tests must fail when the code is broken: "Will the tests actually fail when the code is broken?" ([S10] [Fetched]).
  Our mutation rows already answer this question [Repo].

**Practices: layered DoD** [Inference, matching our real stages]
- **D1 In code:** check_all green, CI green, tests and mutation rows included, hash stated (IDENTICAL or the new value).
- **D2 Measured:** the pre-declared stats comparison has run against the current default hash.
- **D3 Studio:** the Studio rows have passed (lane A).
- **D4 Feel:** the human's feel note, when the task asks for one.
- **D5 Decided and clean:** the flag is flipped or killed, dead code and pins are removed, TuneList and comments are updated.
- A task is **ACCEPTED** only at the level it declares. Most gameplay tasks should declare D5, not D1.

### 1.5 Sizing a work unit for one agent iteration

**Principles**
- Google: "one self-contained change". "100 lines is usually a reasonable size for a CL, and 1000 lines is usually
  too large". Tests go in the same change. Refactorings go in a separate change. "make sure the whole system keeps
  working after each CL is submitted" ([S9] [Fetched]).
- Anthropic: one feature per session, called "critical", and leave the environment "in a clean state at the end of a
  session" ([S39] [Fetched]). Skip planning when "you could describe the diff in one sentence" ([S38] [Fetched]).
- Claude Code agent teams: too small and "coordination overhead exceeds the benefit"; too large and "teammates work too
  long without check-ins". Just right is a "self-contained unit that produce[s] a clear deliverable", with **5–6 tasks
  per teammate** queued ([S44] [Fetched]).
- Multi-agent research: agents "struggle to judge appropriate effort", so write explicit effort rules ([S41] [Fetched]).

**Practices** [Inference]
- A unit is right-sized when (a) the diff is roughly ≤ 400 changed lines of `src/` excluding tests, (b) it changes at
  most **one** behaviour variable (one flag, one tunable family, one rule), (c) it ends green, and (d) a cut-off
  iteration loses at most one slice. Anything bigger is split into numbered parts **before** anyone claims it.

### Apply to Project NET (planning)

- **P1. Mini design doc for cross-lane or hash-moving features.** A feature that crosses lanes, adds a remote, or moves
  the default hash for more than one mechanic gets a ≤ 1-page block in its task: goal, **non-goals**, two alternatives
  ("design it twice"), the chosen slice plan, and the decision rule for any flag. Everything else skips the doc.
- **P2. Plan the column, claim the cell.** Each feature task lists its vertical column (input / server / render / bot /
  sim / Studio / feel). Each cell that is a separate work unit gets its own ID (`T-160.1`, `T-160.2` …) and its own lane
  tag. Claims are made per ID, never per prose description.
- **P3. Declared DoD level.** Every task states its target level (D1–D5) and its pre-declared pass numbers (for example
  "dig ≥ −1.0 with CI not wholly below; side-out ≥ 0"). ACCEPTED means that level is reached. A task stopped at D1 or D2
  stays listed under **Open decisions** in the CURRENT ORDER block until it reaches D5.
- **P4. Split before claim.** If a coder estimates that a unit can't end green in one iteration, it doesn't start. It
  writes a `Q-###` with a proposed split (part IDs, which parts are hash IDENTICAL) and takes the next item.

---

## 2. Architecture for a Roblox / Luau game

### 2.1 Module boundaries and layering

**Principles**
- Good architecture minimises "the amount of knowledge you need to have in-cranium before you can make progress"; "the
  measure of a design is how easily it accommodates changes" ([S17] [Fetched]).
- Ousterhout: **deep modules**, with a small interface over a lot of functionality. Information hiding is "the single
  most important idea in software design". Watch for **information leakage**, where one design decision is spread
  across several modules, and **temporal decomposition**, where code is split by the order operations happen instead of
  by the knowledge each step needs. Classes of 200–2,000 lines are fine; "classitis" (many shallow classes) is the
  anti-pattern ([S15] [Fetched]).
- Fowler: presentation → domain → data layering works best **inside** a module. At the top level, "split your top level
  into domain oriented modules which are internally layered" ([S8] [Fetched]).
- The Component pattern splits a monolithic entity along domain lines (input, physics, graphics), and warns against
  over-engineering before the problem exists ([S18] [Fetched]).

**Our layers** [Repo + Inference]
1. **Pure shared** (`src/shared/*`, no Instances): Rules, Trajectory, TouchMath, BotBrain, BotTeam, Config and so on.
   This is the *functional core*: deterministic, tested by Lune, and run by the sim.
2. **Services / controllers** (`src/server/Services`, `src/client/Controllers`): the Instance-bound *shell*. It reads
   the engine, calls pure helpers, writes the engine and fires remotes. It should hold as few decisions as possible.
3. **Bootstrap** (`init.server` / `init.client`): wiring only.
- The useful question for any new code is *"could this decision be made by a pure function given a snapshot?"* If yes,
  it belongs in shared, with a table test. That is what keeps Studio-only checks rare.

### 2.2 Data-oriented vs OOP

**Principles**
- Data locality pays only where profiling shows cache misses, and it is "almost always more complex and less flexible"
  ([S19] [Fetched]). Flexibility costs speed, and "performance is all about assumptions" ([S17] [Fetched]).
- Overwatch's gameplay is built on an ECS used to "keep complexity manageable", and the networked simulation relies on
  determinism ([S25] [Fetched: description]). The commonly quoted rules from the talk are: systems hold no state,
  components hold no behaviour, singleton components for shared state, shared **utility functions** for logic used by
  several systems, and **deferring** side effects to a single point ([Memory]; one retrospective confirms the approach
  is "simple, light on template and metaprogramming bloat" but "won't work for many types of games" [S26] [Secondary]).

**For Luau** [Inference]
- Luau tables are hash-or-array objects, and Roblox gives no control over memory layout, so "data-oriented" in the
  C++ cache sense mostly doesn't apply. What does apply is the **discipline** of ECS: plain-data records (snapshots,
  views such as `BotViewOf`), stateless functions over them, and side effects applied in one place. Our pure shared
  modules already follow it.
- Don't adopt an ECS framework mid-project. The cost of changing paradigms is far higher than the benefit at 12 bots
  and one ball. Nystrom's rule applies: add abstraction only when "you're confident the code in question needs that
  flexibility" ([S17] [Fetched]).
- Use metatables and OOP only where an object really owns a lifecycle (a Signal, a recorder or replay track, a UI
  window). Gameplay rules stay as functions over records.

### 2.3 Dependency direction

**Principles**
- Dependencies point toward the stable, pure core. Presentation depends on domain, and domain depends on nothing
  above it ([S8] [Fetched]).
- Decouple a decision from the logic that uses it. Inject decision results as configuration (*inversion of decision*)
  so modules don't depend on the flag system ([S1] [Fetched]).
- Knit, the most popular Roblox service / controller framework, was archived on 31 Jul 2024 ([S46] [Fetched]). Our
  framework-free `Init` / `Start` pattern (ARCHITECTURE §2) avoids depending on it [Repo].

**Rules** [Inference]: `shared` never requires `server` or `client`. Services never require controllers. Only
`GameClock` and `Net` (plus an explicit allow-list) touch `game:GetService` from `shared` [Repo: today exactly those
two do]. A small spec can enforce this by scanning requires. I found none today in a quick grep, so verify before
building one.

### 2.4 Config and tuning in one place

**Principles**
- One source of truth for tunables (our rule: no magic numbers outside `Config.luau`) [Repo]. Fowler on toggles:
  centralise the decision so "changes to scope or reason happen in one place" ([S1] [Fetched]).
- Mixing three kinds of entries in one file without telling them apart is a form of information leakage [Inference from
  S15]: tunables (numbers a designer turns), **switches** (0 / 1 behaviour flags with a lifecycle) and constants (facts
  such as court size).

**Practices** [Inference]
- Keep `Config.luau` as the single entry point, but tag every switch in a parseable way. For example, the comment form
  `-- FLAG <id> owner=<lane> made=<T-###> decide=<T-###> rule=<A-###>` lets a tool list the switches. Or keep them in a
  `Config.Flags` sub-table that a tool can enumerate.
- Config is a merge hot spot (PROTOCOL names it, and it is 2,207 lines [Repo]). Add entries at the end of their section,
  and keep one entry per line, so rebases merge cleanly.

### 2.5 Determinism boundaries

**Principles**
- Determinism means "if you give it the same inputs, you get the exact same outputs back". A variable time step breaks
  it, so use a fixed update step with variable rendering ([S20] [Fetched]; [S21] [Fetched]).
- Floating point is deterministic on the same binary and machine, but reproducing it across machines or compilers takes
  work ([S22] [Fetched]). For us [Inference]: Lune locally, Lune in CI on Linux and the Roblox engine are different
  runtimes, so treat a hash match across them as something to verify, not assume.
- Riot logs state, diffs two runs and reasons that "only the first divergence really matters". Their divergences came
  from uninitialised values, pointer addresses leaking into state, and nondeterministic systems leaking into game state.
  They roll out replacements **in parallel with legacy systems** ([S24] [Fetched]). Determinism also "gives the team more
  confidence to take gameplay risks" ([S24] [Fetched]).
- Luau: `pairs` / generalized iteration over the non-sequence part of a table is in "unspecified order" ([S45]
  [Fetched]). Lua's `next` returns keys "in an arbitrary order" ([S47] [Fetched]).

**Our boundary** [Repo + Inference]
- Inside the boundary are the pure shared modules and the sim. Time comes only from `GameClock` (os.clock reads are
  concentrated there [Repo]). Randomness comes only from seeded `Random` objects passed in. No dictionary `pairs` feeds
  a decision unless its keys are sorted (BotBrain has no `pairs(` calls today [Repo]). No Instance reads.
- Outside the boundary are the engine, physics, replication timing and animation. These are verified by Studio rows,
  not hashes.
- The sim hash is the contract. When two runs differ, find the **first** divergent record, not the final score.

### 2.6 Feature flags: lifecycle and flag debt

**Principles**
- There are four toggle kinds ([S1] [Fetched]). **Release** toggles hide unfinished code and "should generally not stick
  around much longer than a week or two". **Experiment** toggles need a fixed configuration while measuring. **Ops**
  toggles include long-lived kill switches. **Permission** toggles can live for years. Most of ours are experiment
  toggles for bot behaviour [Repo].
- To keep toggle debt down: add a removal task when the toggle is created, set expiry dates, use "time bombs", and cap
  the total number of toggles, so a new one requires removing an old one ([S1] [Fetched]).
- Testing: test the production config, the fallback with the new toggles off, and sometimes all on. Use the convention
  **legacy = off, new = on** ([S1] [Fetched]).
- At Uber, stale flags became "technical debt, making it difficult for developers to work on the codebase". Piranha
  removed about 2,000 flags automatically. A flag unchanged for a set period (8 weeks in their example) counts as stale,
  and the cleanup diff goes to the flag's owner ([S37] [Fetched]). Developers don't prioritise cleanup without
  automation and reminders ([S37] [Fetched]).

**Lifecycle for us** [Inference]

| State | Meaning | Exit |
|---|---|---|
| BUILT | Code in, flag 0, hash IDENTICAL at 0 | Measurement task runs |
| MEASURED | Pre-declared comparison done vs the current default hash | Architect decides within 1 review |
| FLIPPED / KILLED | Default changed (new hash stated) or decided "stays 0" | Delete task queued the same day |
| DELETED | The losing branch, its pins and its TuneList / Config entries are removed; hash IDENTICAL to the flipped default | none |

[Repo] Config has a dozen-odd 0 / 1 switches at 0 (for example `ServeIntent`, `IntentBoard`, `IntentKeep`,
`ReadShadowKeep`, `SetByTempo`, `Ape`, `ReadMatch`, `QuickCommit`, `TakeoffJumpRead`, `QuickCharging`, `SealLine`,
`RunFullSpike`). Several carry "stays 0" or "measured best" notes, which makes them KILLED but not DELETED. A-126
(Dec 1) set a flip condition for `SetByTempo`. It is still 0 on Dec 3.

**Why flips stall here** [Inference]: a flip moves the default hash, which re-pins every spec that asserts exact sim
values (A-146's flip turned 7 bot specs red [Repo]). That makes a flip a *task*, not a one-liner. Budget it as one,
and prefer specs that assert **properties** (legal, within band, cause recorded) over exact hash-tied values when the
property is what matters. Exact-value pins are change detectors: they tell you *that* behaviour moved, not *whether*
it got worse ([Memory]: the term "change-detector test" comes from the Google Testing Blog).

**A note on time bombs** [Inference]: Hodgson's time bombs fail a test after a date ([S1]). In CI that makes main go
red because the calendar changed, which is exactly our worst pain point. Make expiry a check_all **warning** and an
Architect review item, not a failing spec.

### 2.7 When to refactor

**Principles**
- "For each hard change, make the change easy (warning, this may be hard), then make the easy change" ([S32] [Fetched];
  also in [S31]). Beck's related heuristics are **Concentration** ("rearrange the code so the change only needs to happen
  in one element") and **Isolation** ([S31] [Fetched]).
- Opportunistic refactoring follows the camp-site rule: "only refactor when your tests are green", don't go "down a
  rabbit hole", and come back the same day. Long-lived branches discourage refactoring ([S5] [Fetched]; [S3] [Fetched]).
- "Yagni is not a justification for neglecting the health of your code base" ([S6] [Fetched]). Good design keeps a
  project fast for longer, and the payoff line comes in "weeks not months" ([S7] [Fetched]).
- Complexity "is incremental, the result of thousands of choices". Working tactically ("get it working") makes good
  design nearly impossible; work strategically instead ([S16] [Secondary]). Ousterhout suggests spending about 10–20 %
  of time on design investment ([Memory]).
- Google's senior principle is to approve once a change "definitely improves the overall code health" ([S11] [Fetched]).

**Signals to refactor here** [Inference]
- The same decision is edited in two lanes' files in the same week (leakage).
- A module hits the local-headroom gate (T-138). That is a mechanical signal that it is too broad, not just too long.
- One file is the rebase-conflict site in two or more iterations a day. `BotBrain.luau` is 6,411 lines and
  `BotService.luau` 3,396 [Repo]. Both are shared by lanes B and C under special rules (PROTOCOL "REBALANCE"). Splitting
  them along domain seams, so each lane owns whole files, would replace the rules with structure (Conway's law
  [Memory]).

### Apply to Project NET (architecture)

- **A1. Refactor commits are hash-IDENTICAL, behaviour commits are labelled.** A commit titled `refactor:` (or a task
  part marked "structure") must show `--same` IDENTICAL on the default hash and change no spec expectations. Never mix a
  refactor and a behaviour change in one commit.
- **A2. Flag ledger with a WIP cap.** Every 0 / 1 switch carries a parseable tag (owner lane, made-by task, decide-by
  task, decision rule ID). A `tools/flags` report, or a check_all warning, lists BUILT / MEASURED / KILLED-not-deleted
  switches. At most **4 undecided experiment flags** may exist at once. Building a fifth requires deciding one first.
  Each decision queues its **delete task** the same day.
- **A3. Determinism lint.** Add a spec or selene rule for `src/shared`: no `os.clock` / `tick` / `math.random` /
  `DateTime` outside `GameClock` and seeded-`Random` helpers, no `game:` outside the allow-list, and no `pairs` over
  dictionaries in modules the sim runs unless the keys are sorted.
- **A4. Ownership by file, not by call site.** When two lanes need the same big module, the task that causes it
  includes a structure-only split (A1) so each lane owns whole files. Rules like "C may edit only these call sites in
  BotBrain" should be temporary.

---

## 3. Order of operations

### 3.1 Dependency ordering

- Work in topological order. Claude Code agent teams mark a task **blocked** until its dependencies complete, and
  teammates "don't self-claim a blocked task" ([S44] [Fetched]). PROTOCOL already says a task may start when its
  dependencies are reported DONE [Repo].
- Split along dependencies so that "integrating the separate solutions will be a smaller problem" ([S31] [Fetched]).
- **Stacking** lets you start the next change on top of one still in review, so you aren't blocked ([S9] [Fetched]).
  For us, that means a part may start on a dependency that is DONE in code but not yet ACCEPTED [Repo: allowed today].

### 3.2 Make it run, make it right, make it fast

- Beck's wording in "Mastering Programming" is "Make it run, make it right, make it fast", filed with "One Thing at a
  Time, Slicing, and Easy Changes" ([S31] [Fetched]). The common "make it **work**" form is a paraphrase.
- Nystrom: keep code flexible while the design settles, and optimise once it has settled ([S17] [Fetched]).
- **Our version** [Inference]: *run* = a pure helper plus table tests, behind flag 0. *Right* = the measured decision,
  then cleanup (D5). *Fast* = only with a perf number (PerfProbe or server_bench) showing a problem. Native or locality
  work needs a profile first ([S19] [Fetched]).

### 3.3 Baseline first (measure before you change)

- Beck: "Baseline measurement". Measure the current state before fixing anything ([S31] [Fetched]). "Concrete
  hypotheses" and "Call your shot": say what you expect before you run it ([S31] [Fetched]).
- Riot's divergence hunting works only because a recorded baseline exists to diff against ([S24] [Fetched]).
- **For us** [Inference]: before editing, write down the base sha, the default hash and the metric rows you will
  compare. Put your predicted direction in STATUS before the run. A surprise is then visible as a surprise, not
  rationalised afterwards.

### 3.4 One variable at a time

- Beck: "One thing at a time" ([S31] [Fetched]). Experiment toggles need fixed configuration "to generate
  statistically significant results" ([S1] [Fetched]).
- **For us** [Inference]: one flag flip or one tunable family per hash move. A comparison is "flag X 1 vs 0 on hash H
  with everything else at the default". When two candidate changes interact, measure each alone and then the pair: three
  runs, not one.

### 3.5 Integrate often (no stale baselines)

- "nobody has a higher priority task than fixing the build". "Usually the best way to fix the build is to revert the
  latest commit from the mainline" ([S2] [Fetched]).
- Semantic conflicts are the real danger: "often conflicts appear where the text merges without a problem, but the
  system still doesn't work". Only self-testing code catches them ([S3] [Fetched]). "Integration is both a pull and a
  push" ([S3] [Fetched]).
- Trunk-based development: branches last "no more than a few hours"; "merge branches to trunk at least once a day"; and
  "The longer a merge is delayed, the more likely it is to create merge conflicts" ([S14] [Fetched]). Run a full build
  before pushing ([S13] [Fetched]).
- Sea of Thieves: tests run on check-in, a failing change is pulled from the build and returned to its author, and "no
  further commits are permitted until a change is rolled back" ([S28] [Fetched]).
- **Our stale-baseline failure** [Repo + Inference]: a feature measured on hash H lands after another change has moved
  the default to H′. Textually it merges. Semantically its pins and its stats are about H. The Dec 1 order line already
  says "whoever commits second re-runs its phase standard against the then-current default". Make that a mechanical
  check (rule O2), not a remembered line.

### 3.6 Claim before work

- Agent teams: "Task claiming uses file locking to prevent race conditions when multiple teammates try to claim the
  same task simultaneously" ([S44] [Fetched]). Git push is our compare-and-swap [Inference].
- Vague task boundaries cause duplication: "Without detailed task descriptions, agents duplicate work, leave gaps"
  ([S41] [Fetched]).

### 3.7 Ordering Studio-dependent vs offline work

**Principles** [Inference, from S20, S27, S28 and our history]
- Rare tested gameplay automatically "from day one", with a framework that made writing tests easy. Unit tests were the
  majority; integration and multiplayer tests ran on build farms and overnight; human QA focused on what tests miss
  ([S27] [Fetched: description]; [S28] [Fetched]). That is the same pyramid as ours: Lune → sim → Studio → human.
- Scarce, flaky resources (Studio MCP, Rojo sync, the human's time) belong at the **end** of the pipeline, **batched**.
  Never put them on the critical path of work that could be verified another way.

**Order within a feature** [Inference]
1. Pure helper plus table tests (offline, any lane).
2. Sim wiring behind flag 0, hash IDENTICAL (offline).
3. Measurement (offline: sim_sweep, local, `--host` or `--gha`).
4. Studio rows (lane A, batched into one Play session, after Rojo sync is verified).
5. Human feel (asynchronous, in HUMAN.md).
6. Decide, flip and delete (offline).

Steps 4–5 must never block step 6 for *another* feature, and must never block offline work in any lane. A Studio row
that can't run is **parked** with its offline proxy result recorded. That is what the 12:25 PM Dec 1 order did by hand
[Repo]. Write it into the rules.

### Apply to Project NET (order of operations)

- **O1. Baseline line before the first edit.** Every STATUS entry for hash-relevant work opens with
  `Baseline: base <sha>, default <hash>, predicted <metric ↑/↓>`, captured **before** editing.
- **O2. Stale-hash gate before push.** If `git pull --rebase` changed the default hash (the sim's hash at HEAD ≠ the
  baseline line), the coder re-runs the hash and any pre-declared comparison on the new default before pushing, and
  states both hashes. check_all could print a `[check_all] default hash: <base> → <now>` line to make this impossible to
  miss.
- **O3. Red main: revert first, then fix.** If main is red and the author hasn't pushed a fix within one iteration, any
  coder may `git revert` (a new commit, never a history rewrite) the offending commit, note it in STATUS, and return the
  task to its author. This follows Fowler's "revert the latest commit" ([S2]) and Rare's rollback rule ([S28]).
- **O4. Studio is a separate claimable unit.** Studio rows get their own IDs (`T-###.S1`), always carry an offline
  proxy, and the parent task's D1 / D2 never waits on them. Lane A runs them as one batched session when Rojo sync is
  verified.

---

## 4. Multi-agent coordination

### 4.1 Task claiming

- File locking for claims, dependencies that block claiming, and a lead that can reassign ([S44] [Fetched]). The
  documented limitation is that "Task status can lag: teammates sometimes fail to mark tasks as completed, which blocks
  dependent tasks" ([S44] [Fetched]). That is the same failure as our 90-minute lapsed claim [Repo: A took over C's lapsed
  T-153 claim].
- The Anthropic harness lets coding agents edit the feature list only by flipping a `passes` field, and uses JSON
  because "the model is less likely to inappropriately change or overwrite JSON files compared to Markdown files"
  ([S39] [Fetched]). Narrow, structured state files are safer than free prose for anything a machine must parse
  [Inference].

### 4.2 Small PRs / commits

- Small changes are reviewed "faster and more thoroughly", are easier to roll back, and waste less work when rejected
  ([S9] [Fetched]). Heavy or slow review pushes developers toward large batches ([S14] [Fetched]). Pre-integration
  review adds latency, which "encourag[es] a lower integration frequency" ([S3] [Fetched]).
- Our model is post-commit review: the Architect reviews hourly, after the push [Repo]. That keeps integration fast,
  which suits a trunk-based team, provided CI and the self-tests are strong ([S3] [Fetched]).

### 4.3 Review checklists

Google's reviewer list ([S10] [Fetched]): design, functionality, complexity (including over-engineering), tests ("Will
the tests actually fail when the code is broken?"), naming, comments that explain *why*, style (nits marked "Nit:"),
consistency, documentation, every line, context ("Don't accept CLs that degrade the code health of the system"), and
good things.

Project-specific additions [Inference]:
- **Hash:** IDENTICAL for refactors and flag-0 slices; new hash stated and justified for behaviour changes.
- **Flags:** a ledger tag and a decision task exist. Legacy = 0.
- **Determinism:** nothing time-, random- or iteration-order-dependent enters shared or sim code.
- **Layering:** no Instance access in shared; services hold no decisions that could be pure.
- **Network:** the standing rule 5 checks (lag 0.1, two players, exits, malformed payload) [Repo].
- **Config:** no new magic numbers; TuneList updated.
- **Mutation row:** at least one row that a deliberate break turns red.

A fresh-context reviewer is better than self-review: "A fresh context improves code review since Claude won't be biased
toward code it just wrote" ([S38] [Fetched]).

### 4.4 Avoiding conflicting edits

- "Two teammates editing the same file leads to overwrites. Break the work so each teammate owns a different set of
  files" ([S44] [Fetched]). Agent teams suit independent work; for "same-file edits, or work with many dependencies, a
  single session or subagents are more effective" ([S44] [Fetched]).
- Worktrees isolate parallel sessions' files ([S43] [Fetched]). Our separate clones per lane are the same idea [Repo].
  Isolation removes simultaneous-edit collisions, but **not** semantic conflicts at integration. Only frequent
  integration and tests catch those ([S3] [Fetched]).
- Bungie built tooling for feature branches with "semantic content merging" and automated merge pipelines ([S29]
  [Fetched: description]). At AAA scale, conflicts are solved with tooling. At ours, structure (file ownership) is
  cheaper [Inference].

### 4.5 Handoffs and status notes

- Each session should start by reading the git log and progress notes, picking the top unfinished item, and running a
  basic end-to-end check to catch breakage left by an earlier session. Each should end in a clean state with a progress
  note ([S39] [Fetched]).
- Long-horizon agents should do structured note-taking outside the context window, such as a to-do list or NOTES.md
  ([S42] [Fetched]). Sub-agents should return "a condensed, distilled summary", and artifacts should be written to the
  filesystem and passed as references ([S41], [S42] [Fetched]).
- Resume from where an error happened instead of restarting ([S41] [Fetched]). Our "uncommitted changes means continue
  that work first" rule (coder-prompt 2c) is this practice [Repo].

### 4.6 When blocked (Studio down, a question pending, usage limits)

- Agents should "pause for human feedback at checkpoints or when encountering blockers", and stopping conditions keep
  control ([S40] [Fetched]).
- If you have corrected the same issue more than twice, start fresh with a better prompt ([S38] [Fetched]). That
  matches our "stuck after 2 real attempts → Q" rule [Repo].
- Teams of 3–5 agents with **5–6 tasks queued per agent** let the lead "reassign work if someone gets stuck" ([S44]
  [Fetched]). An IDLE iteration with work available elsewhere is a queue-design problem, not an agent problem
  [Inference].
- **Usage limits** [Inference]: these are an outage, the same as Rojo. The cure is the same too: small units that end
  green (a cut-off loses little), resumable WIP (2c), and a standby list so the iterations that *do* run are never spent
  idle.

### Apply to Project NET (coordination)

- **M1. Claim protocol v2.** (a) The claim key is an exact ID (`T-###`, `T-###.n`, `T-###.Sn`, `R-###`, `A-###`), and
  the first token of the claim line is that key. (b) You may edit `src/` only after the claim push **succeeded**.
  (c) A `commit-msg` hook refuses a `T-###:` / `R-###:` code commit whose ID isn't claimed in the committer's own CLAIMS
  file, or is claimed live in another lane's. (d) A takeover line names the lapsed claim's sha.
- **M2. Hot-file etiquette.** For `Config.luau`, `TuneList.luau` and other shared files: append within your section,
  one entry per line, never reformat or reorder others' lines. A rebase conflict there is resolved by keeping both sides
  and re-running check_all (already the rule [Repo]), plus O2's hash check.
- **M3. STATUS entry template.** Each entry has: Baseline (O1) · What changed (files) · Hash (IDENTICAL / new) ·
  Checks (check_all lines) · Measured (if any) · Owed (Studio IDs, decisions) · Next (one line). The Architect reads
  only "Owed" and "Next" to update the order.
- **M4. Standby list per lane.** The Architect keeps ≥ 2 claimable items per lane plus a **standby list** of
  small, offline, conflict-free items: flag deletes, missing mutation rows, stale comments, archive moves and lint. A
  coder with nothing claimable takes standby work instead of returning IDLE. IDLE is allowed only when the lane queue
  and the standby list are both empty, or the human has stopped the loop.

---

## 5. Proposed task template

```markdown
### T-### — <short imperative title>   [lane A|B|C]   DoD: D1|D2|D3|D4|D5
- **Why (one line):** <the problem or the human's words, quoted if from the human>
- **Goal / non-goals:** <what changes> / <what must NOT change or be added>
- **Depends on:** <IDs that must be DONE in code first>   **Blocks:** <IDs waiting on this>
- **Files (owner):** <files this task may edit>; **must not touch:** <files owned by another lane>
- **Baseline:** base sha <fill at claim> · default hash <H> · metric rows <names>
- **Design (if cross-lane or hash-moving):** two alternatives, the choice and why (≤ 10 lines)
- **Parts:** T-###.1 <pure helper + rows> · T-###.2 <wiring, flag 0, IDENTICAL> · T-###.3 <measure> ·
  T-###.S1 <Studio rows, offline proxy: …> · T-###.D <decide + delete>
- **Flag (if any):** `Config.<path>` kind=experiment|release · legacy = 0 · decision rule: <pre-declared thresholds,
  sweep size, early-stop margins> · decide-by: <date or review> · delete task: T-###.D
- **Acceptance (machine-checkable):** <rows + mutation rows; numeric bands; hash expectation>
- **Playtest / Studio rows:** <IDs, one batched session, input lock yes/no>
- **Effort:** <S ≤ 1 iteration | M = 2–3 parts | L → split before claiming>
- **Out of scope / park if:** <conditions under which the coder stops and writes a Q>
```

---

## 6. Coder checklists

### Before you start
- [ ] `coord/STOP` absent; `git pull --rebase` done; RUN_REQUESTS handled; no leftover uncommitted work (or finish it first).
- [ ] Main is green on CI. If it is red and your commit caused it, fixing it is your task. If someone else's commit
      caused it and they haven't fixed it within one iteration, O3 applies.
- [ ] The item is in **your lane**, its dependencies are DONE in code, and no live claim on the **exact ID** exists in
      any CLAIMS file.
- [ ] The unit can end green in this iteration. If not, write a split proposal in a Q and pick again.
- [ ] Claim committed **and pushed successfully** before any `src/` edit.
- [ ] Baseline recorded: base sha, default hash, metric rows and your predicted direction.
- [ ] You know which files you may touch and which belong to another lane (or another lane's call sites).
- [ ] Studio needed? If you are not lane A, mark it owed with an offline proxy. If you are lane A, verify Rojo sync
      first, batch the rows into one Play session, and turn the input lock on if the human's character is used.

### Before you push
- [ ] One behaviour variable changed, or none (refactor). No refactor mixed with a behaviour change.
- [ ] Hash: IDENTICAL for refactors and flag-0 slices; otherwise the new hash is stated, with the pre-declared
      comparison against the **current** default.
- [ ] New pure logic has table tests **and** at least one mutation row. Every new remote has a malformed-payload row.
- [ ] No new magic numbers; Config and TuneList updated; any new switch carries its ledger tag and decision task.
- [ ] No `os.clock` / `math.random` / unsorted `pairs` / Instance access in shared or sim code.
- [ ] `lune run tools/check_all` green; its result lines are quoted in STATUS.
- [ ] STATUS entry in the **same commit** (Baseline · Changed · Hash · Checks · Measured · Owed · Next).
- [ ] `git pull --rebase`. If code came in: re-run check_all. If the default hash moved: re-run the comparison (O2).
      Then push. Never force-push.
- [ ] After the push, check that CI on your sha goes green. If it is red, fixing it is your next iteration.

---

## 7. Pain point → rule map

| Pain point | Root cause (per the sources) | Rules |
|---|---|---|
| Two coders on one task | Claim key ambiguous; claim not enforced at commit time ([S41], [S44]) | M1, P2 |
| Feature on an old baseline turned main red | Semantic conflict at integration; stats measured on an old hash ([S3], [S2]) | O1, O2, O3 |
| Flags built, measured, not flipped | No decision or removal task created with the flag; no WIP cap; flips are expensive because specs pin exact values ([S1], [S37]) | A2, P3, §2.6 |
| Studio checks blocked by Rojo drops | Scarce resource on the critical path ([S27], [S28]) | O4, §3.7, A3 (more logic offline) |
| Usage limits made agents idle | Queue too shallow; units too big to finish in a short window ([S44], [S39]) | M4, P4, §1.5 |

---

## Sources

All fetched Dec 3 2026 unless marked otherwise.

| # | Source | URL | Status |
|---|---|---|---|
| S1 | Feature Toggles (aka Feature Flags), martinfowler.com (author Pete Hodgson [Memory]) | https://martinfowler.com/articles/feature-toggles.html | Fetched |
| S2 | Martin Fowler, Continuous Integration | https://martinfowler.com/articles/continuousIntegration.html | Fetched (first 100k chars) |
| S3 | Martin Fowler, Patterns for Managing Source Code Branches | https://martinfowler.com/articles/branching-patterns.html | Fetched (first 100k of 125k chars) |
| S4 | Martin Fowler, BranchByAbstraction | https://martinfowler.com/bliki/BranchByAbstraction.html | Fetched |
| S5 | Martin Fowler, OpportunisticRefactoring | https://martinfowler.com/bliki/OpportunisticRefactoring.html | Fetched |
| S6 | Martin Fowler, Yagni | https://martinfowler.com/bliki/Yagni.html | Fetched |
| S7 | Martin Fowler, DesignStaminaHypothesis | https://martinfowler.com/bliki/DesignStaminaHypothesis.html | Fetched |
| S8 | Martin Fowler, PresentationDomainDataLayering | https://martinfowler.com/bliki/PresentationDomainDataLayering.html | Fetched |
| S9 | Google Engineering Practices, Small CLs | https://google.github.io/eng-practices/review/developer/small-cls.html | Fetched |
| S10 | Google Engineering Practices, What to look for in a code review | https://google.github.io/eng-practices/review/reviewer/looking-for.html | Fetched |
| S11 | Google Engineering Practices, The Standard of Code Review | https://google.github.io/eng-practices/review/reviewer/standard.html | Fetched |
| S12 | Malte Ubl, Design Docs at Google | https://www.industrialempathy.com/posts/design-docs-at-google/ | Fetched |
| S13 | trunkbaseddevelopment.com | https://trunkbaseddevelopment.com/ | Fetched |
| S14 | DORA, Trunk-based development capability | https://dora.dev/capabilities/trunk-based-development/ | Fetched |
| S15 | John Ousterhout, CS190 lecture "Modular Design" (the course behind *A Philosophy of Software Design*) | https://web.stanford.edu/~ouster/cgi-bin/cs190-winter18/lecture.php?topic=modularDesign | Fetched |
| S16 | Will Larson, notes on *A Philosophy of Software Design* | https://lethain.com/notes-philosophy-software-design/ | Fetched [Secondary]. The book itself was not read; the "10–20 % investment" figure is [Memory] |
| S17 | Robert Nystrom, *Game Programming Patterns*: Architecture, Performance, and Games | https://gameprogrammingpatterns.com/architecture-performance-and-games.html | Fetched |
| S18 | Nystrom, Component | https://gameprogrammingpatterns.com/component.html | Fetched |
| S19 | Nystrom, Data Locality | https://gameprogrammingpatterns.com/data-locality.html | Fetched |
| S20 | Nystrom, Game Loop | https://gameprogrammingpatterns.com/game-loop.html | Fetched |
| S21 | Glenn Fiedler, Fix Your Timestep! | https://gafferongames.com/post/fix_your_timestep/ | Fetched |
| S22 | Glenn Fiedler, Floating Point Determinism | https://gafferongames.com/post/floating_point_determinism/ | Fetched |
| S23 | Riot Games, Determinism in League of Legends: Introduction | https://technology.riotgames.com/node/67 | Fetched |
| S24 | Riot Games, Determinism in League of Legends: Fixing Divergences | https://technology.riotgames.com/node/84 | Fetched |
| S25 | Tim Ford, "Overwatch Gameplay Architecture and Netcode", GDC 2017 | https://gdcvault.com/play/1024001 | Fetched: description only. The ECS rules in §2.2 are [Memory] |
| S26 | Sean Middleditch, GDC 17 talk retrospective (comments on the Overwatch talk) | https://seanmiddleditch.github.io/my-gdc-17-talk-retrospective | Fetched [Secondary] |
| S27 | Robert Masella, "Automated Testing of Gameplay Features in Sea of Thieves", GDC 2019 | https://gdcvault.com/play/1026366/Automated-Testing-of-Gameplay-Features | Fetched: description only |
| S28 | Game Developer, "How Rare automates testing for AI and more in Sea of Thieves (part 4 of 4)" | https://gamedeveloper.com/design/how-rare-automates-testing-for-ai-and-more-in-sea-of-thieves-part-4-of-4- | Fetched |
| S29 | Pete Kugler (Bungie), "Pipeline Support for Feature Branches in Destiny", GDC 2019 | https://gdcvault.com/play/1025992/Pipeline-Support-for-Feature-Branches | Fetched: description only |
| S30 | Mark Noseworthy (Bungie), "Evolving Bungie's Production Practices for a Brave New World", GDC 2014 | https://gdcvault.com/play/1020597/Evolving-Bungie-s-Production-Practices | Fetched: description only; content not used beyond context |
| S31 | Kent Beck, "Mastering Programming" (2016), as copied in a GitHub gist | https://gist.github.com/furey/52722325dfe3473ab0f8b653c157d374 | Fetched (a copy; Beck's original was a Facebook post) |
| S32 | Kent Beck, "Tidy First? example" | https://newsletter.kentbeck.com/p/tidy-first-example | Fetched (intro only, rest paywalled) |
| S33 | extremeprogramming.org, Spike Solution | http://www.extremeprogramming.org/rules/spike.html | Fetched |
| S34 | Alistair Cockburn, Walking Skeleton (c2 wiki) | https://wiki.c2.com/?WalkingSkeleton (read via the mirror https://c2wiki.gothdyke.mom/WalkingSkeleton.html, because the original needs JavaScript) | Fetched via mirror |
| S35 | Agile Alliance glossary, INVEST | https://agilealliance.org/glossary/invest | Fetched |
| S36 | The Scrum Guide, Definition of Done | https://scrumguides.org/scrum-guide.html | Fetched |
| S37 | Uber Engineering, Introducing Piranha | https://www.uber.com/blog/piranha/ | Fetched |
| S38 | Anthropic, Claude Code best practices | https://www.anthropic.com/engineering/claude-code-best-practices | Fetched |
| S39 | Anthropic, Effective harnesses for long-running agents | https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents | Fetched |
| S40 | Anthropic, Building effective agents | https://www.anthropic.com/engineering/building-effective-agents | Fetched |
| S41 | Anthropic, How we built our multi-agent research system | https://www.anthropic.com/engineering/multi-agent-research-system | Fetched |
| S42 | Anthropic, Effective context engineering for AI agents | https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents | Fetched |
| S43 | Claude Code docs, Run parallel sessions with worktrees | https://code.claude.com/docs/en/worktrees | Fetched |
| S44 | Claude Code docs, Orchestrate teams of Claude Code sessions (agent teams) | https://code.claude.com/docs/en/agent-teams | Fetched |
| S45 | Luau RFC, Generalized iteration | https://rfcs.luau.org/generalized-iteration.html | Fetched |
| S46 | Sleitnick/Knit README (archived 31 Jul 2024) | https://github.com/Sleitnick/Knit/blob/main/README.md | Fetched |
| S47 | *Programming in Lua* §7.3 | https://www.lua.org/pil/7.3.html | Fetched |

**Unverified items:** the Overwatch ECS rule list (§2.2); Pete Hodgson's authorship of S1; Ousterhout's 10–20 % figure;
"change-detector test" as a Google Testing Blog term; Conway's law (§2.7). Roblox `Random` seeding semantics were not
confirmed: the `Random` API page I fetched does not discuss determinism, so the "seeded `Random` objects" rule rests on
our own sim-hash tests, not on Roblox docs.
