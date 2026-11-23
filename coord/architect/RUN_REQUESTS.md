# Run requests (Architect → Coder)

> Owner: **Architect**. The Coder runs each `OPEN` request **at the start of its next iteration** (before task work)
> and writes the output to `coord/coder/RUN_RESULTS.md` under the same ID. Used for fact-checking: test output,
> Studio console, `execute_luau` probes, git/CI state.
>
> Rules: requests are diagnostic (read/run/test). The Coder refuses anything destructive (deleting files, force-push,
> installing unknown software, touching anything outside the repo/Studio) and says why in RUN_RESULTS.md.
> Format: `### X-### — OPEN|DONE` then a fenced block of commands or an MCP action description.

_No requests yet._
