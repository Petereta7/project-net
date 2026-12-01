# Coder C claims (PROTOCOL.md → "Two Coders"; T-123 part 1)

> Append-only, **Coder C only**. Read all three CLAIMS-<lane>.md before picking. Before starting a task, append
> one line, commit and push **just that line**; if the push is rejected, `git pull --rebase`, re-read the three files
> and pick again. A claim is released by the task's STATUS entry (DONE / BLOCKED) or after 90 min without a commit
> from that Coder.
>
> Format: `T-### claimed by C @ YYYY-MM-DD HH:MM PST`. History: `coord/coder/archive/CLAIMS-to-2026-11-30.md` (grep only).

T-097 part 2 real-spike re-auction (a fresh read against the defenders now on the real spike's trajectory, same rule, the third plan point; behind Bot.IntentBoard 1, default 0 bit-identical; rows + mutation; retasks max <= 3) claimed by C @ 2026-11-30 13:53 local
T-123 part 2 (affected tests pre-commit: tests/TestImpact require graph + smoke set + full-run fallbacks, check_all affected / --full, CI full suite + failing-spec summary, CLAUDE.md block; no Studio) claimed by C @ 2026-11-30 15:14 local
T-123 part 2 amendment (A 3:45 PM: content-hash result cache with dynamic deps recorded by tests/run — require / fs.readFile / readDir / process.exec — shared cache dir outside the clones, atomic writes, nocache rows, require graph as fallback; --full and CI ignore the cache; no Studio) claimed by C @ 2026-11-30 15:43 local
T-123 part 3 slice 0a (CRN in sweeps: match_record crn= + header/replay, sim_sweep --crn, per-seed arm r + paired SD in the --against report, 60 seeds x 4 phases on/off confirmation, default on if confirmed with a crn-mismatch refusal; no Studio) claimed by C @ 2026-11-30 16:13 local
T-123 part 3 slice 0b (smoke-run hash checks: sim_sweep --same <baseline> compares every seed x phase log's events to the baseline's, 8 seeds x 4 phases default, stops at the first differing phase, names the set; rows + mutation; no Studio) claimed by C @ 2026-11-30 18:00 local
T-123 part 3 slice 0c (baseline cache by input hash: key = hash of sim inputs (src/shared modules MatchSim reaches, Config, params, seeds, phases, length, fps, crn); unrelated commit = cache hit, verified by re-running one seed; rows + mutation; no Studio) claimed by C @ 2026-11-30 18:13 local
T-123 part 3 slice 0d (--metrics-only: match_record computes the phase metrics while the match runs and skips the full log; sim_sweep --metrics-only; same summary / --against numbers as from logs; re-record only seeds a report needs; rows + mutation; no Studio) claimed by C @ 2026-11-30 18:27 local
T-123 part 3 stopping rule (sim_sweep --early-stop <metric>:<margin> in looks of 10 sets, pure tests/SeqTest O'Brien-Fleming + equivalence stop, hash checks fail fast, null / power / prefix / constants rows, replay check on 5 real comparisons; no Studio) claimed by C @ 2026-11-30 19:05 local
T-127 (apply the human's Block hitbox export with tools/tune_apply: BoxUp 0.2 / Height 6.8 / Width 5.8; re-pin rows; new default hash + 60 x set block / kill / side-out vs 02c4fe16; HUMAN.md republish line; no Studio) claimed by C @ 2026-11-30 19:00 local
T-130 (Stillpoint must not bypass blocks: rows (a) blocker in the air before the freeze, (b) rising during it, (c) landing during it, (d) straight path misses / real path crosses; bot spike + normal spike controls; coverage map blue-behind-box check; fix + mutation if a bypass; 60 x set Stillpoint vs normal block share; no Studio) claimed by C @ 2026-11-30 21:11 local
T-131 (best of 3 sets 25/25/15 win by 2, side swap every set, SetBreak banner, scoreboard sets; Config Rules.*; pure Rules rows; MatchSim length match, length set hash unchanged; owner set-score debug; Studio row owed (lane A)) claimed by C @ 2026-11-30 21:40 local
T-131 slice 2a (live match flow: BotService scores through Rules.matchPoint, sets + SetBreak pause + Set n banner attributes, match end -> MatchEndDuration -> new match, scoreboard Workspace attributes + HUD line, owner set-score debug; physical side swap of humans = slice 2b; rows; Studio owed (lane A)) claimed by C @ 2026-11-30 22:04 local
