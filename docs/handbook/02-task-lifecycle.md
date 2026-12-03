# 02 · Task lifecycle and template

## IDs

- `T-###` task, `R-###` review, `Q-###` question (coder), `A-###` answer (Architect), `X-###` run request.
- IDs are never reused. **Before writing a new ID, re-read `STATE.md` *after* `git pull`.** The hourly run and the live session share
  the counter, and a duplicate T-158 already happened once.
- Sub-units: `T-###.n` (a part), `T-###.Sn` (a Studio row unit), `T-###.D` (decide and delete a flag).

## States

- **Task:** OPEN → (coder: DONE @ sha in STATUS) → **ACCEPTED** (Architect, after CI is green and the acceptance criteria are met), or CANCELLED.
- **"Accepted in code"** = code and offline rows are done, but Studio rows or decisions are still owed.
- **Review:** OPEN → coder `R-### FIXED @ sha` → Architect verifies → CLOSED and archived.
- **Done means decided and cleaned up**, not just built. A flag task isn't done until it's flipped or deleted ([07](07-feature-flags.md)).

## Claiming (Rule M1, adopted)

1. The claim line's first token is the **exact ID** (`T-153`, `T-148.S2`, `R-185`). One unit per claim.
2. Push the claim commit alone. **Edit `src/` only after that push succeeded.** If the push was rejected: pull, re-read all CLAIMS
   files, pick again.
3. A claim lapses after **90 minutes without a commit** from that coder. A long unit posts a one-line progress note in STATUS
   every 45 minutes, so it never looks lapsed (lesson from T-153).
4. A takeover line names the lapsed claim's sha. The original owner, on return, **stashes its work and doesn't push it**,
   unless the Architect says otherwise (A-149 precedent).

## Size

- A unit must be able to **end green within one iteration**. If it can't, propose a split in a Q before claiming.
- Rough sizes: S ≤ 1 iteration. M = 2–3 parts, each its own claim. L = split it.

## Task template (Architect)

```markdown
### T-### — <short imperative title>   [lane A|B|C]
- **Status:** OPEN — <lane, order>
- **Why:** <the problem; the human's words quoted when they're his>
- **Goal / non-goals:** <what changes> / <what must NOT change or be added>
- **Depends on:** <IDs done in code first>   **Blocks:** <IDs waiting on this>
- **Files (owner):** <files this task may edit>; **must not touch:** <other lanes' files>
- **Baseline:** default hash <H> (coder fills base sha at claim)
- **Parts:** T-###.1 pure helper + rows · T-###.2 wiring at flag 0, hash IDENTICAL · T-###.3 measure · T-###.S1 Studio (offline proxy: …) · T-###.D decide + delete
- **Flag (if any):** `Config.<path>`, kind experiment|release, legacy 0, decision rule <metrics + margins, declared now>
- **Acceptance (machine-checkable):** rows + mutation rows; numeric bands; hash expectation
- **Studio rows:** IDs, one batched session, input lock yes/no
- **Park if:** <conditions to stop and write a Q>
```

## Questions (coders)

- Stuck after **2 real attempts**, or the spec seems to add structure the human didn't ask for: write a `Q-###` with a **proposed answer**,
  then do other work. Never wait.
