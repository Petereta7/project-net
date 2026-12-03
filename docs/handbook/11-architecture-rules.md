# 11 · Architecture rules for the codebase

Full reasoning: `docs/research/library/PLANNING_AND_ARCHITECTURE.md` §2 and `docs/ARCHITECTURE.md`.

## Layering

- **`src/shared`** holds pure logic, Lune-testable, with no Instance access except an explicit allow-list. All decisions live here when
  possible: TouchMath, Trajectory, BallSim, BotBrain maths.
- **Server services** validate, own the state and call shared logic. **Client controllers** handle input, rendering, prediction
  and pose.
- **Dependencies point inward:** controllers and services → shared. Shared never requires a service or controller.
- **Config is the one source of numbers.** Live-tunable values are listed in `TuneList` and read through `Tune.get` at use time, never cached.

## Rules (adopted)

- **A1. Refactor commits are hash-IDENTICAL.**
  - A `refactor:` commit shows `sim_sweep --same` exit 0 and changes no spec expectations.
  - Never mix a refactor and a behaviour change in one commit.
- **A3. Determinism lint** for shared and sim code:
  - no `os.clock`, `tick`, `math.random` or `DateTime` outside `GameClock` and the seeded `Random` helpers;
  - no `game:` outside the allow-list;
  - no `pairs` over dictionaries unless the keys are sorted.

  T-160 item 4 builds the check.
- **A4. Ownership by file, not by call site.**
  - When two lanes keep editing the same big module, the task that causes it includes a structure-only split (A1), so each lane
    owns whole files.
  - `BotBrain.luau` (about 6,400 lines) and `BotService.luau` (about 3,400) are the known hot spots.
- **Engine-facing code follows Roblox's recommended pattern:**
  - pose writes in `PreSimulation`;
  - both joint classes handled (Motor6D and AnimationConstraint: the Avatar Joint Upgrade is mandatory from 18 Feb 2027);
  - the `--!native` attribute only where it helps (server and Android).
- **Networking:**
  - every remote validates its payload, with a malformed-payload row;
  - unreliable remotes stay under 900 bytes (Roblox's limit is 1,000);
  - server authority over the ball; clients predict only their own touches.
- **Bots see only visible state** (VisibleStateGuard). PERFECT BOTS: no handicaps; assists are player-only.
