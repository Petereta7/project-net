# Prompt rewriting: what the research literature says (compiled 2026-12-05)

Purpose: evidence base for a "master prompt" rewriting skill that turns short or underspecified prompts into better
ones for Claude (frontier and reasoning models, 2024-2026).

## How to read this

- **Status** = effect on current frontier / reasoning models: **helps**, **neutral**, **hurts**, **mixed**, or
  **unknown** (no good modern data).
- **Evidence grade**: **A** = several peer-reviewed or large-sample studies that agree, including on 2024+ models.
  **B** = one solid study or several smaller studies that agree. **C** = vendor guidance, a single small study, a blog,
  or results only on older or small models.
- Effect sizes are the authors' numbers. Most were measured on older models (GPT-3.5/4, PaLM 2, Llama 2/3). Unless a
  model is named, do not assume the effect carries over to Claude 4.x-class or reasoning models.
- A pattern runs through every section: **the stronger the model, the smaller the gain from prompt tricks, and the
  more of the remaining gain comes from supplying information the model cannot infer.**

---

## 1. Automatic prompt optimization and prompt rewriting

### 1.1 Search-based optimizers (APE, OPRO, ProTeGi, PromptBreeder, PE2)

| Method | Paper | Models | Reported effect |
|---|---|---|---|
| APE | Zhou et al., ICLR 2023 ([arXiv 2211.01910](https://arxiv.org/abs/2211.01910)) | InstructGPT / GPT-3 era | Matched or beat human-written instructions on most Instruction Induction tasks. Found a better zero-shot CoT trigger ("Let's work this out in a step by step way to be sure we have the right answer"). |
| OPRO | Yang et al., ICLR 2024 ([arXiv 2309.03409](https://arxiv.org/abs/2309.03409)) | PaLM 2-L, text-bison, GPT-3.5/4 as optimizers | Optimized instructions beat human-written ones by up to 8% on GSM8K and up to 50% on Big-Bench Hard tasks. Produced the well-known "Take a deep breath and work on this problem step-by-step." |
| ProTeGi ("textual gradients") | Pryzant et al., EMNLP 2023 ([arXiv 2305.03495](https://arxiv.org/abs/2305.03495)) | GPT-3.5 | The model critiques its own failures in natural language, then edits the prompt; up to 31% over the initial prompt on classification-style tasks. |
| Promptbreeder | Fernando et al., ICML 2024 ([arXiv 2309.16797](https://arxiv.org/abs/2309.16797)) | PaLM 2 | Evolves both the task prompts and the "mutation prompts"; beat CoT and Plan-and-Solve on arithmetic and commonsense benchmarks. |
| PE2 | Ye et al., Findings ACL 2024 ([arXiv 2311.05661](https://arxiv.org/abs/2311.05661)) | GPT-4 as optimizer | A meta-prompt with a detailed task description, context specification and a step-by-step reasoning template beat "let's think step by step" by 6.3% on MultiArith and 3.1% on GSM8K. |

**Claim:** an LLM can search the prompt space and find better wording than a human.

**Status on frontier models: mixed, and largely the wrong tool for this job.** All of these need a labelled dev set and
a scoring function, and they optimize one task-level prompt over many examples. A rewriter for a single user request
has neither. The famous "magic phrases" (deep breath, step-by-step variants) were tuned for specific older models.
Section 3.1 shows CoT triggers add little on current models.

**Practical rule:** borrow the *structure* of the winning meta-prompts (PE2: state the task, the context and the output
format explicitly) rather than the phrases they found. Never insert "take a deep breath" or similar incantations.

### 1.2 Program-level optimizers (DSPy / MIPRO, PromptWizard, GEPA)

- **DSPy** (Khattab et al., ICLR 2024, [arXiv 2310.03714](https://arxiv.org/abs/2310.03714)) treats prompts as
  parameters of a pipeline and compiles them against a metric.
- **MIPRO** (Opsahl-Ong et al., EMNLP 2024, [arXiv 2406.11695](https://arxiv.org/abs/2406.11695)) jointly optimizes
  instructions and few-shot demonstrations. It beat baseline optimizers on 5 of 7 multi-stage programs, by up to 13%
  accuracy, using Llama-3-8B.
- **PromptWizard** (Microsoft, Findings ACL 2025, [arXiv 2405.18369](https://arxiv.org/abs/2405.18369),
  [blog](https://www.microsoft.com/en-us/research/blog/promptwizard-the-future-of-prompt-optimization-through-feedback-driven-self-evolving-prompts/))
  uses critique-and-synthesize loops over instructions and examples. The authors claim gains on 45 tasks at lower API
  cost than earlier optimizers.
- **GEPA** (Agrawal et al., ICLR 2026 oral, [arXiv 2507.19457](https://arxiv.org/abs/2507.19457)) uses reflective,
  natural-language critique of execution traces plus Pareto-front selection. It beat GRPO reinforcement learning by 6% on
  average (up to 20%) with up to 35x fewer rollouts, and beat MIPROv2 by over 10% (+12% on AIME-2025).

**Status: helps, when there is a metric and data.** GEPA is the strongest recent evidence that prompt optimization
still matters for capable models. Its gains come from writing *task-specific knowledge and failure lessons* into the
prompt, not from generic phrasing. The same holds for reasoning models: Revisiting Prompt Optimization with Large
Reasoning Models ([arXiv 2504.07357](https://arxiv.org/abs/2504.07357), 2025) found that prompt optimization still
helped DeepSeek-R1 / o1-class models on event extraction, and that reasoning models made better optimizers.

**Practical rule for a rewriter:** the transferable lesson is "put domain constraints, edge cases and known failure
modes into the prompt." A one-shot rewriter can only do this when the user or the context supplies them, or when it
asks.

### 1.3 Rewriting user queries for another model (BPO, Prompt Expansion, MePO, TAPR, real-chat studies)

- **BPO, Black-Box Prompt Optimization** (Cheng et al., ACL 2024, [arXiv 2311.04155](https://arxiv.org/abs/2311.04155),
  [code](https://github.com/thu-coai/BPO)) trains a small seq2seq rewriter on human preference data to rewrite user
  queries. It raised ChatGPT's win rate against its own unrewritten output by 22% and GPT-4's by 10%, beat PPO/DPO
  alignment on the same base models, and stacked with them. Judged mainly by GPT-4 and humans on open-ended helpfulness.
  Typical BPO edits: add an explicit request for detail and structure, state the implied sub-questions, and name the
  output form.
- **Prompt Expansion** (Datta et al., ACL 2024, [arXiv 2312.16720](https://arxiv.org/abs/2312.16720)), for text-to-image:
  expanding a short query into several detailed variants gave images humans rated more aesthetic and more diverse.
  Lesson: for creative work, offering *several* expansions beats committing to one guess.
- **MePO / "Rethinking Prompt Optimizers"** (Zhu et al., 2025, [arXiv 2505.09930](https://arxiv.org/abs/2505.09930))
  identifies four merits of a good rewritten prompt: **clarity, precision, concise chain-of-thought, and preservation of
  the original information.** Rewrites helped 1B-13B models a lot (e.g. Llama-3-8B 48.8 → 57.1 average). On
  Llama-3.3-70B gains shrank, and accuracy *fell* on ARC-Easy (95.0 → 92.3) and ARC-Challenge (92.2 → 91.0). Verbose,
  instruction-heavy rewrites caused off-topic or excessive reasoning in small models.
- **TAPR** (2026, [arXiv 2607.28657](https://arxiv.org/pdf/2607.28657)) trains a 3-4B rewriter with GRPO. Helpful
  rewrite operations were: add explicit length/format constraints, ask for a clearly stated final answer, and ask for
  brief justification. Harmful ones: **rewriting the user's question text itself** (NQ fell from 53.9 to 44.4 with one
  rewriter), over-specified formats, and untrained rewriters that changed the task (one turned GSM8K into "write a
  Python function"; accuracy 11.9). On GPT-4o-mini, GSM8K rose from 77.6 to 86.4, but NQ gains were about 1.5 points.
  The authors say the gains are not yet consistent enough to justify the cost.
- **Conversational User-AI Intervention** (Sarkar et al., 2025, [arXiv 2503.16789](https://arxiv.org/abs/2503.16789))
  rewrote real chatbot prompts with an LLM. Responses improved while preserving intent, and **more so in longer
  conversations, where context lets the rewriter infer the need.** The authors note that rewrites depend on plausible
  assumptions about intent, which can be wrong.
- **Meta-prompting** (Suzgun & Kalai, 2024, [arXiv 2401.12954](https://arxiv.org/abs/2401.12954)): one GPT-4 instance
  acts as a conductor that breaks the task down and calls "expert" instances of itself, plus a Python tool. It beat
  standard prompting by 17.1%, expert prompting by 17.3% and multi-persona prompting by 15.2%, averaged over Game of 24,
  Checkmate-in-One and Python puzzles. This is an inference-time *scaffold*, not a rewrite, and the tasks are
  tool-friendly puzzles. Weak evidence for general prompts.

**Status of single-shot rewriting on frontier models: mixed.** Large gains on small or old models; small gains, and
occasional losses, on strong ones. The gain that survives is in **open-ended tasks where the rewrite adds missing
requirements** (format, length, audience, scope), not in closed QA, where strong models already do well.

**Practical rules:**
1. Keep the user's original text verbatim and add to it. Never paraphrase their question (TAPR, MePO's "preserve
   original information").
2. Add explicit output requirements (format, length, deliverable) only where the user's goal implies them.
3. Keep additions concise. Verbosity is a measured harm.
4. Do not change the task type.
5. Use conversation context when it exists. That is where rewriting helps most.

---

## 2. Underspecification: ask, assume, or specify

### 2.1 How much does specifying requirements help?

- **What Prompts Don't Say** (CMU, Findings ACL 2026, [arXiv 2505.13360](https://arxiv.org/abs/2505.13360);
  models gpt-4o-2024-08-06, Llama-3.3-70B, o3-mini):
  - Models infer unstated requirements surprisingly often: an unspecified requirement is met at ≥98% accuracy in 41.1%
    of cases. Format requirements are guessed 70.7% of the time, content 39.9%, style 32.0%. Conditional requirements
    are guessed only 22.9% of the time.
  - When a requirement is left unstated, accuracy on it drops by 22.6% on average (up to 93.1%). Behavior is twice as
    variable across prompts, and **unstated behavior is about twice as likely to regress when the model is updated**.
    Example: gpt-4o 05-13 → 08-06 became 48% less likely to produce skimmable output.
  - **Specifying everything has a cost too:** single specified requirements are followed 98.7% of the time, but with
    19 requirements in one prompt accuracy falls to 85.0% (gpt-4o) / 79.7% (Llama-3.3-70B).
  - Choosing *which* requirements to state (Bayesian selection) gained 3.8% while cutting prompt tokens 41-45%.
- **AM-Bench** (2026 preprint, [arXiv 2610.18090](https://arxiv.org/pdf/2610.18090); agentic coding and terminal tasks,
  5 models x 4 harnesses, 20,160 runs): fully specified tasks succeeded 76.5% of the time. Missing **constraints** gave
  0% success, missing goal 12.5%, missing context 19.4%. *Missing* information hurt more than *ambiguous* information.
  Agents rarely asked when constraints were unclear. The authors' advice to users: state goals and constraints first,
  then supply the inputs.
- **LLMs Get Lost in Multi-Turn Conversation** (Laban et al., ICLR 2026, [arXiv 2505.06120](https://arxiv.org/abs/2505.06120)):
  when the same fully specified task is revealed piece by piece across turns, top open and closed models lose 39% on
  average over 200k+ simulated conversations. They make early assumptions, attempt a final answer too soon, and do not
  recover. **Implication: consolidate requirements up front rather than letting them trickle in.**

**Status: helps, grade A.** Stating the requirements the model would otherwise guess is the best-supported way to
improve a short prompt. It is also the only one that protects against model-version drift.

**Practical rule:** add the requirements that are (a) conditional or non-obvious, (b) about content or style rather
than plain format, or (c) hard constraints that would make the output unusable if missed. Do not dump a long checklist
of things the model would do anyway. Adherence falls as the number of requirements grows (see also §3.7, IFScale).

### 2.2 Clarifying questions: ask vs assume

- **CLAMBER** (Zhang et al., ACL 2024, [arXiv 2405.12063](https://arxiv.org/abs/2405.12063)): about 12k queries,
  ChatGPT-era models. Models are poor at noticing ambiguity and write weak clarifying questions. CoT and few-shot
  prompting add little and can make models overconfident.
- **Clarify When Necessary** (Zhang & Choi, Findings NAACL 2025, [arXiv 2311.09469](https://arxiv.org/abs/2311.09469)):
  clarification helps most when it is targeted at inputs that are actually ambiguous. Asking about everything costs user
  effort for little gain.
- **Modeling Future Conversation Turns** (Zhang, Knox & Choi, ICLR 2025, [arXiv 2410.13788](https://arxiv.org/abs/2410.13788)):
  training a model to judge whether to ask by simulating the answers it would get produces more useful clarifying
  questions and better final answers than standard preference training.
- **QuestBench** (Li, Kim & Wang, Google DeepMind 2025, [arXiv 2503.22674](https://arxiv.org/pdf/2503.22674)): GPT-4o,
  o1-preview, Claude 3.5 Sonnet and Gemini models pick the right missing variable well in math, but only about 40-50% of
  the time in logic and planning. They often fail to notice a problem is underspecified, even when they can solve the
  fully specified version.
- AM-Bench (above) estimates that asking would recover about 15 points of success for missing goals and about 8 points
  for missing context, but only about 3 for missing constraints. These are estimates assuming the answer fully restores
  the information.

**Status: mixed.** Asking helps when the missing piece is high-stakes and cannot be inferred: the goal, the audience, a
hard constraint. It costs a turn and annoys users when the model could reasonably have assumed. Models are not reliable
judges of when to ask.

**Practical rule for a rewriter:** sort each gap into one of three bins.
1. **Inferable** from context or convention: fill it silently.
2. **Uncertain but low-cost if wrong**: state the assumption explicitly in the rewritten prompt ("Assume X unless told
   otherwise") so it is visible and correctable.
3. **Unresolvable and high-cost** (deliverable type, audience, a hard constraint, a destructive action): ask, at most
   1-3 targeted questions, each with a proposed default.

Never ask about things the rewriter could look up in the available context.

---

## 3. Technique efficacy on modern models

### 3.1 Chain-of-thought ("think step by step")

- **To CoT or not to CoT** (Sprague et al., ICLR 2025, [arXiv 2409.12183](https://arxiv.org/abs/2409.12183)): a
  meta-analysis of 100+ papers plus 14 models on 20 datasets. CoT's gains are concentrated in math and symbolic logic.
  On MMLU, CoT matched direct answering unless the question or answer contained "=".
- **Prompting Science Report 2** (Meincke, Mollick et al., Wharton, June 2025, [arXiv 2506.07142](https://arxiv.org/pdf/2506.07142)):
  GPQA Diamond, 25 runs per question.
  - Non-reasoning models (Sonnet 3.5, GPT-4o, Gemini 2.0 Flash and others): CoT vs. the model's *default* behavior was
    small or null. Sonnet 3.5 changed by -0.019 (not significant); GPT-4o gained +0.069. CoT also added variance and
    broke some questions the model got right without it.
  - Reasoning models (o3-mini, o4-mini, Gemini 2.5 Flash): +0.029, +0.031 and **-0.033**, at 20-80% more time.
- **Mind Your Step (by Step)** (Liu et al., ICML 2025, [arXiv 2410.21333](https://arxiv.org/abs/2410.21333)): CoT
  *hurts* on tasks where verbal deliberation hurts humans.
  - Implicit grammar learning: o1-preview was 36.3 points below zero-shot GPT-4o; GPT-4o itself dropped 23.1 points.
  - Face recognition: all six models dropped, Claude 3 Opus by 14.4.
  - Learning labels with exceptions: up to 331% more rounds needed.
- Replication study (Vaugrante et al., 2024, [arXiv 2409.20303](https://arxiv.org/pdf/2409.20303)): on GPT-4o, Claude 3
  Opus and Llama 3, CoT had no significant overall effect, and a significant -11.3% for Llama-3-70B on StrategyQA.
- Vendor guidance: OpenAI's [reasoning best practices](https://developers.openai.com/api/docs/guides/reasoning-best-practices)
  say to avoid "think step by step" prompts with reasoning models.

**Status: neutral on reasoning and extended-thinking models; small or neutral on modern non-reasoning models; hurts on
intuitive, perceptual and pattern tasks.** Grade A.

**Practical rule:** do not add "think step by step." If the target has extended thinking, leave reasoning to it. If the
task is multi-step math or logic and thinking is off, a short request to reason before answering may help. Prefer
"verify the answer against X" (a concrete check) over a generic CoT trigger.

### 3.2 Few-shot examples

- **From Medprompt to o1** (Nori et al., Microsoft, Nov 2024, [arXiv 2411.03590](https://arxiv.org/abs/2411.03590)):
  few-shot prompting *hurt* o1-preview on medical benchmarks. o1-preview without special prompting beat GPT-4 with
  Medprompt.
- The DeepSeek-R1 report (Jan 2025, arXiv 2501.12948) likewise says few-shot degrades R1 and recommends zero-shot with a clear output
  format. This is the authors' observation, not a controlled study.
- **Revisiting CoT: zero-shot vs few-shot** (2025, [arXiv 2506.14641](https://arxiv.org/html/2506.14641v3)): for strong
  models (Qwen2.5-72B), CoT exemplars do not beat zero-shot once answer extraction is fixed (GSM8K: 8-shot 95.75 vs
  corrected zero-shot 95.83). Exemplars mostly align *format*. Replacing exemplar tokens with "xxx" barely mattered.
  Exemplars still helped weak models (Llama-3.2-1B, Llama-2-7B).
- Anthropic's [prompting guide](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/long-context-tips)
  calls examples "one of the most reliable ways to steer Claude's output format, tone, and structure." It recommends 3-5
  relevant, diverse examples in `<example>` tags.

**Status: mixed. Neutral to harmful for accuracy on reasoning tasks; helpful for format, style and tone.** Grade B.

**Practical rule:** add examples only when the user's goal is a specific format or voice, and only from the user's own
material. A rewriter should not invent examples. They anchor the output (the "unintended patterns" problem), and
invented examples carry the rewriter's guesses.

### 3.3 Role / persona prompting ("You are an expert X")

- **When "A Helpful Assistant" Is Not Really Helpful** (Zheng et al., Findings EMNLP 2024, [arXiv 2311.10054](https://arxiv.org/abs/2311.10054)):
  162 personas, 2,410 MMLU questions, 9 open models (Llama-3, Qwen2.5, Mistral, FLAN-T5). No persona was statistically
  better than no persona. Automatically picking the best persona per question was about as good as random.
- **Prompting Science Report 4: Playing Pretend** (Wharton, Dec 2025, [arXiv 2512.05858](https://arxiv.org/abs/2512.05858)):
  six models on GPQA Diamond and MMLU-Pro. In-domain expert personas had no significant effect, except on Gemini 2.0
  Flash. Off-domain experts made marginal or negative differences, and low-knowledge personas ("toddler") hurt.
- Vaugrante et al. 2024 ([arXiv 2409.20303](https://arxiv.org/pdf/2409.20303)): ExpertPrompting gave about +1%, not
  significant, on GPT-4o / Claude 3 Opus / Llama 3.
- Counter-evidence (older): Role-Play Prompting (Kong et al., NAACL 2024, [arXiv 2308.07702](https://arxiv.org/abs/2308.07702))
  reported gains on ChatGPT-era reasoning benchmarks, but these did not replicate on later models.

**Status: neutral for accuracy (grade A). Plausibly useful for tone, register, audience and scope (grade C, untested
rigorously).**

**Practical rule:** do not add "You are a world-class expert" to raise quality. Describe the *audience and context*
instead ("the reader is a junior engineer new to Roblox networking"). That tells the model what level, vocabulary and
assumptions to use, which is the useful part of a persona.

### 3.4 Emotional, stakes, tipping and threat prompts

- **EmotionPrompt** (Li et al., 2023, [arXiv 2307.11760](https://arxiv.org/abs/2307.11760)): "This is very important to
  my career." Reported +8% relative on Instruction Induction, +115% relative on BIG-Bench, and +10.9% in a 106-person
  human study, on Flan-T5, Vicuna, Llama 2, BLOOM, ChatGPT and GPT-4.
- **Replication** (Vaugrante et al., 2024, [arXiv 2409.20303](https://arxiv.org/pdf/2409.20303); GPT-4o, Claude 3 Opus,
  Llama 3; 750 tasks, June 2024): EmotionPrompt gave about +1% overall (p = .74), not significant for any model or
  benchmark.
- **Prompting Science Report 3** (Wharton, Aug 2025, [arXiv 2508.00614](https://arxiv.org/abs/2508.00614)): tips and
  threats had no significant effect on GPQA or MMLU-Pro. Effects on individual questions were large but unpredictable in
  direction.
- **Principled Instructions / 26 principles** (Bsharat et al., 2023, [arXiv 2312.16171](https://arxiv.org/abs/2312.16171))
  includes "I'm going to tip $xxx" and "You will be penalized." It reported +57.7% quality and +36.4% correctness on
  GPT-4. But evaluation was 20 hand-picked questions per principle, one response each, judged by humans with no stated
  blinding or counts. **Weak methodology; treat as anecdote.**

**Status: neutral on modern models (grade A for the null result).**

**Practical rule:** never add stakes, tips, threats or "this is very important." Real *reasons* are different: explain
why a constraint exists. Anthropic recommends this ("Claude can generalize from the explanation"), and it is
information, not pressure.

### 3.5 Politeness and tone

- Yin et al. 2024 (*Should We Respect LLMs?*, cross-lingual; not re-verified for this report) found rude prompts often
  hurt older models, and excessive flattery did not help.
- **Mind Your Tone** (2025, [arXiv 2510.04950](https://arxiv.org/abs/2510.04950)): ChatGPT-4o only,
  50 questions x 5 tones. Very rude scored 84.8% vs very polite 80.8%. Tiny sample, one model.
- **Prompting Science Report 1** (Wharton, Mar 2025, [arXiv 2503.04818](https://arxiv.org/abs/2503.04818)): "please"
  vs "I order you" helped some questions and hurt others, with no consistent aggregate effect.

**Status: neutral (grade B).** Headlines claiming "rudeness improves accuracy" rest on one tiny study.

**Practical rule:** neither add nor remove politeness. Write in a plain, direct register. Drop filler, but do not
rewrite tone for performance reasons.

### 3.6 Instruction position and long context

- **Lost in the Middle** (Liu et al., TACL 2024, [arXiv 2307.03172](https://arxiv.org/abs/2307.03172)): retrieval
  accuracy is U-shaped, best at the start or end of the context and worst in the middle. Newer long-context models have
  flattened this but not removed it.
- **IFScale** (Distyl AI, 2025, [arXiv 2507.11538](https://arxiv.org/abs/2507.11538)): 20
  frontier models show a **primacy bias**, following earlier instructions over later ones as instruction count grows.
- Anthropic's long-context guidance ([docs](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/long-context-tips)):
  put long documents at the top and the query and instructions at the end, which gave "up to 30%" better quality on
  20k+ token, multi-document inputs. Vendor-internal test with no published method: grade C, but consistent with the
  above.

**Status: helps for long inputs (grade B); irrelevant for short prompts.**

**Practical rule:** if the prompt contains long material, put the material first in tagged blocks, then the task, then
the output requirements. Put the most important constraint early in the instruction block, not buried in the middle.

### 3.7 Prompt length, verbosity and instruction count

- **Same Task, More Tokens** (Levy, Jacoby & Goldberg, ACL 2024, [arXiv 2402.14848](https://arxiv.org/abs/2402.14848)):
  reasoning accuracy drops as irrelevant padding is added, starting far below the context limit (noticeable by about 3k
  tokens in their setup).
- **IFScale** ([arXiv 2507.11538](https://arxiv.org/abs/2507.11538)): the best frontier models reach only about 68%
  when given 500 simultaneous instructions. Different models degrade in different patterns: some hold until a
  threshold, others decline linearly.
- What Prompts Don't Say (§2.1): 19 requirements → 85% adherence on gpt-4o vs 98.7% for single requirements.
- MePO (§1.3): verbose rewrites caused off-topic and excessive reasoning in smaller models.

**Status: longer prompts hurt when the extra content is redundant or irrelevant (grade A); they help when the extra
content is necessary information (grade A, §2).**

**Practical rule:** every added sentence must carry information the model lacks. Target a rewritten prompt a few times
longer than the original, not 20x. Cut generic boilerplate ("be accurate", "be thorough", "be helpful"), because the
model already does it.

### 3.8 Formatting and structure (XML vs Markdown vs JSON)

- **Does Prompt Formatting Have Any Impact?** (He et al., Microsoft, Nov 2024, [arXiv 2411.10541](https://arxiv.org/abs/2411.10541)):
  the same content as plain text, Markdown, JSON or YAML moved GPT-3.5-turbo by up to 40% on code translation. GPT-4
  was much more robust.
- **Sclar et al.** (ICLR 2024, [arXiv 2310.11324](https://arxiv.org/abs/2310.11324)): spurious formatting changes such
  as separators, casing and spacing moved few-shot accuracy by up to 76 points on Llama-2-13B. Sensitivity persists with
  scale and instruction tuning, but this is measured on older open models.
- **Flaw or Artifact?** (EMNLP 2025, [arXiv 2509.01790](https://arxiv.org/abs/2509.01790)): 7 models
  including GPT and Gemini, 12 templates. Much reported "prompt sensitivity" is an artifact of rigid answer matching.
  With an LLM judge, variance across templates shrinks and rankings stabilise. **Modern models are more robust to
  templates than older papers suggest.**
- Practitioner test (Systima blog, 2026, [link](https://systima.ai/blog/delimiter-hypothesis); grade C): GPT-5.2,
  Claude Opus 4.6 and Kimi K2.5 showed no measurable difference across XML, Markdown and JSON delimiters on
  boundary/synthesis tasks. Only MiniMax M2.5 was worse with Markdown on a "trojan delimiter" task.
- Anthropic recommends XML tags to separate instructions, context, examples and inputs, "especially when your prompt
  mixes" them.

**Status: neutral between formats on frontier models (grade B). Structure that separates *kinds* of content helps when
the prompt mixes instructions with data (grade C-B; strong practitioner consensus, thin controlled evidence).**

**Practical rule:** use tags or headings to separate user-supplied data, documents or code from instructions. This also
reduces prompt-injection-style confusion. Do not wrap a two-sentence prompt in elaborate XML; it adds tokens without
benefit. Pick one convention and use it consistently (XML for Claude).

### 3.9 Self-critique, Reflexion, Self-Refine

- **Self-Refine** (Madaan et al., NeurIPS 2023, [arXiv 2303.17651](https://arxiv.org/abs/2303.17651)): about 20%
  average improvement across 7 tasks with GPT-3.5/4, mostly on open-ended and stylistic tasks.
- **Reflexion** (Shinn et al., NeurIPS 2023, [arXiv 2303.11366](https://arxiv.org/abs/2303.11366)): gains on code (HumanEval) driven by **unit-test feedback**, which is
  external, not intrinsic.
- **LLMs Cannot Self-Correct Reasoning Yet** (Huang et al., ICLR 2024, [arXiv 2310.01798](https://arxiv.org/abs/2310.01798)):
  without external feedback, self-correction does not improve reasoning and sometimes makes it worse.
- **Kamoi et al.** survey (TACL 2024, [arXiv 2406.01297](https://arxiv.org/abs/2406.01297)): no evidence that prompted
  self-correction works on general tasks. It works with reliable external feedback (tests, tools, retrieval) or with
  large-scale fine-tuning. Many positive results came from unfair setups.
- **TICK / STICK** (Cook et al., 2024, [arXiv 2410.03608](https://arxiv.org/abs/2410.03608)): self-refinement against
  an LLM-generated **checklist** gave +7.8 points absolute on LiveBench reasoning and +6.3 on WildBench best-of-N.
  Checklists also raised LLM-human agreement from 46.4% to 52.2%.

**Status: mixed.** Generic "review your answer" helps little on reasoning models, which already self-verify while
thinking. Checking against *concrete* criteria or external signals (tests, a checklist derived from the requirements)
helps (grade B).

**Practical rule:** when the task has verifiable requirements, end the prompt with "Before finishing, check the output
against: [the specific requirements]". For code, ask the model to run the tests. Do not add vague "double-check your
work."

### 3.10 Rubric- and checklist-guided generation

The TICK/STICK results (above) and the rubric-based grading in HealthBench and "Rubrics as Rewards"-style work agree:
making success criteria explicit improves both generation and evaluation. What Prompts Don't Say adds the caveat that
long checklists lose adherence.

**Status: helps when the rubric is short, specific and task-derived (grade B).**

**Practical rule:** translate the user's implicit success criteria into 3-7 concrete "done when" bullets. These double
as the self-check list in §3.9.

### 3.11 "Principled instructions" (26 principles)

Bsharat et al. 2023 ([arXiv 2312.16171](https://arxiv.org/abs/2312.16171)) used a small, hand-picked, human-judged
evaluation on LLaMA-1/2 and GPT-3.5/4. I found no rigorous independent replication on 2024+ models.

- Several of its principles have since been tested individually and come out null: tipping, "you will be penalized",
  role assignment, removing politeness (see §3.3-3.5).
- Those that survive are the ones about *information*: state the audience, break complex tasks into steps, use
  delimiters, give examples for format, state requirements explicitly.

**Status: do not use as a source.** Keep only the principles independently supported elsewhere.

### 3.12 Sensitivity to minor prompt changes

- Older models were highly sensitive (Sclar et al., up to 76 points).
- Modern models are much less so once evaluation is fair (Flaw or Artifact?, 2025).
- Wharton Reports 1 and 3 still find large *per-question* swings from trivial changes that cancel out in aggregate.

**Implication:** a single before/after comparison of a rewritten prompt proves nothing. Gains must be measured over many
items and several samples (§4).

### 3.13 Vendor guidance specific to recent Claude models (grade C, but directly relevant)

From Anthropic's [prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/long-context-tips):

- **Be explicit.** Claude 4.x follows instructions precisely and will not infer "go above and beyond." Request it if you
  want it.
- **Give context and motivation** for constraints.
- **Say what to do, not what not to do.**
- **Remove aggressive emphasis.** "CRITICAL: You MUST" now causes over-triggering on Opus 4.5/4.6; plain "Use this
  tool when..." works better.
- **The colleague test:** would a smart colleague with no context understand the prompt?

These match the research pattern: information helps, pressure does not.

---

## 4. Evaluating prompts (how to A/B a rewriter)

### 4.1 LLM-as-judge pitfalls

- **MT-Bench / Chatbot Arena** (Zheng et al., NeurIPS 2023, [arXiv 2306.05685](https://arxiv.org/abs/2306.05685)):
  GPT-4 agreed with human preferences more than 80% of the time, about the same as human-human agreement. The paper
  documents **position bias, verbosity bias and self-enhancement bias**.
- **LLMs Are Not Fair Evaluators** (Wang et al., ACL 2024, [arXiv 2305.17926](https://arxiv.org/abs/2305.17926)): just
  swapping answer order let Vicuna-13B "beat" ChatGPT on 66 of 80 queries with ChatGPT as judge. Fixes: evaluate both
  orders, and have the judge give evidence before the score.
- **Self-preference** (Panickssery et al., NeurIPS 2024, [arXiv 2404.13076](https://arxiv.org/abs/2404.13076)): models
  recognize their own outputs and rate them higher, and self-recognition correlates linearly with self-preference.
  **Directly relevant: a Claude rewriter judged by Claude is biased toward Claude-styled outputs.**
- **Length bias** (Dubois et al., 2024, [arXiv 2404.04475](https://arxiv.org/abs/2404.04475)): controlling for length
  raised AlpacaEval's correlation with Chatbot Arena from 0.94 to 0.98. A rewriter that makes outputs longer will "win"
  under naive judging even when it adds nothing.
- **Flaw or Artifact?** (above): conversely, LLM judges reduce false sensitivity caused by exact-match scoring.
- TAPR (§1.3) itself reports judge position bias inflating its win rates.

### 4.2 How to A/B prompts properly

1. **Fixed eval set of realistic short prompts**, stratified by task type (code, writing, analysis, factual,
   creative). At least 50-100 items. Per-question variance is large (Wharton reports), so small sets mislead.
2. **Paired design:** the same items under baseline and rewritten prompts. Report the mean paired difference with a
   standard error, clustered by item if there are several samples per item, plus a power analysis (Miller, *Adding Error
   Bars to Evals*, 2024, [arXiv 2411.00640](https://arxiv.org/abs/2411.00640); [Anthropic summary](https://www.anthropic.com/engineering/statistical-approach-to-model-evals)).
   Sample each condition several times at the production temperature.
3. **Prefer verifiable checks where possible:** tests pass, required elements present, constraints met. Use
   requirement-level validators as in What Prompts Don't Say.
4. **When using a judge:** pairwise comparison in both orders, a rubric with specific criteria (checklist judging per
   TICK), length-controlled or length-blind instructions, and a judge from a different model family than the generator
   where possible. Spot-check against human labels.
5. **Measure the failure modes specific to rewriting:**
   - **intent drift:** does the rewritten prompt still ask for what the user meant? Judge against the original.
   - **assumption error rate:** how often a stated assumption is wrong.
   - **over-asking rate:** questions asked that context could answer.
   - **token cost** of the rewrite.
6. **Re-run on model updates.** Unstated behaviors regress about twice as often across versions (§2.1).

---

## 5. Synthesis for the rewriter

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
