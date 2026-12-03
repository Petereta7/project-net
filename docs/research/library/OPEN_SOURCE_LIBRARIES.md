# Open-source Roblox / Luau libraries: what is useful for Project NET

_Researched 2026-12-03. Only libraries, tools and plugins whose page we fetched are listed._

## Intro

This survey covers open-source Roblox/Luau libraries, tools and Studio plugins for a game built like Project NET. The game
has a server-authoritative analytic ball with client prediction and lag-compensated hit checks. A code-driven
BodyAnimator writes `Motor6D`/`AnimationConstraint.Transform` every frame. There are 12 bots and owner-only tuning
menus. The whole codebase runs headless under Lune with **no framework dependency** (ARCHITECTURE section 2).

That zero-dependency policy shapes most verdicts. A big framework is almost always **skip**. A small MIT module is
**study**: read it, and copy an idea or a short function with attribution if it helps. Code generators that emit plain
Luau (Blink, Zap) fit the policy, because nothing extra ships at runtime.

**Verdicts:** **adopt** means use it, or start using it. **study** means read it for design ideas or a small piece to
reimplement. **skip** means not worth our time, or deprecated.

**How dates were checked.** This session could not reach the GitHub API. Last-commit and release months come from
shields.io badges, and exact dates come from CHANGELOGs, npm or crates.io. A badge that shows only a month (for example
"Oct 2026") means that month of this year. Licenses were read from each repo's LICENSE file unless the table says
otherwise.

---

## Recommendations for Project NET

1. **Study Roblox Server Authority, our closest "framework" match (official).** It gives client prediction with rollback and
   resimulation (`RunService:BindToSimulation`), rollback-aware `time()`, predicted attributes, and a soccer template
   with ball-render smoothing. It went from a Studio beta (2025-12-09) to an announced full release (DevForum thread
   "[Full Release] Ship Fair And Competitive Games with Server Authority" and a Roblox newsroom post on 2026-07-09). It
   requires `UseFixedSimulation`, which T-157 found is not scriptable. Our closed-form ball does not need it. The open
   question is whether **characters, touches and hit checks** could move onto the engine's rollback instead of our own
   reconcile. Read the docs and techniques pages and open the Soccer template before any big netcode change.
2. **Adopt Iris for the owner-only tuning menus.** It is an immediate-mode debug GUI (a Dear ImGui port) with sliders,
   trees, tables and windows, one dependency-free module, MIT, active. It cuts the hand-built UI code in tuning panels.
   Owner gating stays on the server. Vendor the `.rbxm`/source so we don't need Wally.
3. **Adopt LibMP (Roblox's MicroProfiler Luau API) for perf work.** It is official and MIT. It reads frame and scope
   timings from scripts on live clients and servers. Measure BodyAnimator and bot-brain cost on real servers, not only
   in Lune benches. The DevForum post says it was enabled in all live games by October 2026.
4. **Study IKControl (engine IK)** for arm reach and look-at, for example hands to the ball on a dig or set, and head
   tracking. It supports hinge and ball-socket joint limits. It cannot run in Lune, and it has no documented ordering
   against code that writes `.Transform`. Prototype it in Studio only, behind a flag, and keep our own leg IK.
5. **Study SecureCast and Rewind** (both now archived) for lag-compensated hit validation. They show a position-history
   rewind, a voxel/AABB broadphase followed by an OBB narrowphase, interpolation-aware rewind time, and rate or distance
   sanity checks. Compare them with our hit checks; don't take them as dependencies. Rewind has no license, so read it
   but don't copy code.
6. **Study the only open sports ball systems we found.** Ulldren's server-authoritative soccer system (MIT,
   Chickynoid-style, goalkeeper lag compensation, predicted ball claim) and Chickynoid itself (MIT, prediction plus
   rollback character controller). `thaalish/ball-physics` (MIT) has Magnus and knuckleball drift models, a useful
   reference for float serves. No open-source volleyball or basketball system on Roblox turned up.
7. **If bandwidth ever matters, try Blink (or Zap)** before writing more serializers by hand. Both compile a small
   schema into plain Luau buffer code with validation of client data, so nothing ships at runtime. Squash (MIT) is a
   good reference for quantising floats, vectors and CFrames into buffers.
8. **Keep the toolchain and bump two tools.** Rokit, Rojo 7.7.1, StyLua 2.6.0, luau-lsp 1.70.1 and CompeyDev/setup-rokit
   are current. **selene 0.33.0** (2026-11-30) and **Lune 0.11.2** (2026-11-30) are newer than our pins (0.32.0, 0.11.1).
   Read their changelogs, then bump. Watch **Lute** (Roblox's own Luau runtime, MIT, very active); LibMP uses it for
   offline analysis.
9. **For springs, borrow the math, not a package.** RbxUtil `Spring` (critically damped, tiny), Nevermore `Spring`
   (position/velocity/target) and `spr` (property animator) are all MIT. Copy the short closed-form step into
   `PoseMath` or a camera module if we need one.
10. **Skip deprecated or poor-fit stacks.** Knit (archived 2024-07-31), TestEZ (archived 2024-09-14), Roact (deprecated),
    ProfileService (unsupported; use ProfileStore if we ever persist data), the original Matter (unmaintained) and
    Aftman (unmaintained) are out. Flamework is roblox-ts only, and Jest-Lua runs only inside Roblox, not Lune.

---

## 1. Animation

### 1a. IK and procedural animation

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **IKControl** (engine) - [guide](https://create.roblox.com/docs/animation/inverse-kinematics), [API](https://create.roblox.com/docs/reference/engine/classes/IKControl) | Built-in IK solver that moves a ChainRoot-to-EndEffector chain toward a Target. Types include Position and Transform (`Enum.IKControlType`), with Pole, Weight, SmoothTime and Priority. Hinge or BallSocket constraints limit joints. | Roblox engine feature | Shipped. Some members are tagged Simulation Access, so it works with Server Authority. | study | Arm reach and look-at without our own solver. The docs say nothing on ordering against code that writes `.Transform`, and it can't be tested in Lune. |
| **Nevermore `@quenty/ik`** - [repo](https://github.com/Quenty/NevermoreEngine), [docs](https://quenty.github.io/NevermoreEngine/api/IKService) | IKService: character IK for Roblox (arm and torso aiming). | MIT | npm 15.78.0, 2026-12-01; monorepo very active | study | Good reference for aim and reach. It has 26 package dependencies, so read it but don't install it. |
| **Rbx-CCDIK** (dthecoolest) - [repo](https://github.com/datlass/Rbx-CCDIK), [DevForum](https://devforum.roblox.com/t/ccdikcontroller-alternate-inverse-kinematics-method-for-motor6d-rigs/968275) | CCD IK on Motor6D rigs, with hinge and ball-socket twist constraints and foot-to-floor orientation. | MIT (README) | Last commit Aug 2021 | study | Shows how to do constrained CCD on Motor6Ds. Unmaintained. |
| ~~FABRIK / IKPF DevForum modules~~ | Older community IK and foot-planting modules (e.g. "EZ Fabrik IK [Deprecated]", "[DISCONTINUED] R15 IKPF") | - | Titles say deprecated or discontinued | skip | Superseded by IKControl and by our own leg IK. |

### 1b. Springs and tweening

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **spr** - [repo](https://github.com/Fraktality/spr) | Spring animator for Instance properties, set by damping ratio and frequency. | MIT | v2.1.0; last commit Jul 2024 | study | Clean closed-form spring maths. It drives Instance properties, so it suits UI or camera, not our pose code. |
| **Nevermore `@quenty/spring`** - [repo](https://github.com/Quenty/NevermoreEngine) | Spring object (position, velocity, target, damper, speed) for numbers and vectors. | MIT | npm 10.14.0, 2026-11-25 | study | The classic Roblox spring. Copy the step function if needed. |
| **Nevermore `@quenty/acceltween`** | AccelTween: a tween with an acceleration limit; 0 dependencies. | MIT | npm 2.10.0, 2026-11-25 | study | Possible pattern for limiting root or arm acceleration in the shuffle. |
| **RbxUtil** (`Spring`, `Shake`, `Signal`, `Trove`, `Timer`) - [repo](https://github.com/Sleitnick/RbxUtil) | Small single-purpose modules. `Spring` is critically damped. | MIT | Last commit 2026-11-28 (active) | study | Tiny and dependency-free, easy to vendor if we need one. |
| **Ripple** - [repo](https://github.com/littensy/ripple) | Spring and tween motion values (modern successor in spirit to Flipper). | MIT | Last commit Mar 2026; npm 0.10.2 (2026-02-26) | study | Good API if HUD animation grows. Not needed for the body. |
| **BoatTween** - [repo](https://github.com/boatbomber/BoatTween) | TweenService alternative with extra easing styles. | MIT | Last commit Nov 2023 | skip | Stale, and TweenService covers it. |
| **Flipper** - [repo](https://github.com/Reselim/flipper) | Spring and linear motors for Roact. | MIT | Last commit Nov 2021 | skip | Abandoned. |
| **Otter** - [repo](https://github.com/jsdotlua/otter) | Roblox's motor library for React-lua. | MIT | Last commit Oct 2024 | skip | Tied to React-lua; we don't use it. |

### 1c. Pose and keyframe tooling (Moon Animator style)

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **Moonlite** - [repo](https://github.com/MaximumADHD/Moonlite) | Runtime player for Moon Animator 2 sequences. | No LICENSE file in repo | v0.9.0 (wally.toml); last commit Aug 2024 | skip | We don't author keyframe sequences. |
| **Moon Animator 2** (xsixx) - [plugin](https://www.roblox.com/library/4725618216/Moon-Animator-2) | The popular keyframe and pose editor plugin. | Free, **closed source** | Active plugin | skip | Not open source. It is only useful for blocking out a reference pose by hand. |
| **Apex Animator** - [DevForum](https://devforum.roblox.com/t/plugin-free-apex-animator-physicslive-recording-dynamic-rigparenting-face-animation-ikfk-many-more/4918289) | Free animation editor with IK/FK switching, foot and hand planting, pole targets and a graph editor. Bakes to normal keyframes. | Free, **no source or license given** | Posted 2026-10-06 | skip | Not open source. Its IK/FK posing UX is worth a look if the human wants reference poses. |

> No open-source, Moon-Animator-class pose editor was found. For pose work, our existing route stays the best one:
> Studio MCP `execute_luau` readouts plus `tools/pose_harness`/`pose_bench`.

---

## 2. Ball / projectile physics and netcode

### 2a. Authority, prediction and lag compensation

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **Roblox Server Authority** (engine) - [model](https://create.roblox.com/docs/projects/server-authority), [techniques](https://create.roblox.com/docs/projects/server-authority/techniques), [beta post](https://devforum.roblox.com/t/studio-beta-build-fair-responsive-games-with-server-authority/4139157) | Server is the source of truth. Clients predict their own inputs, then roll back and resimulate on misprediction. Uses `BindToSimulation`, `SetPredictionMode`, rollback-aware `time()` and predicted attributes. Needs `AuthorityMode=Server`, `UseFixedSimulation`, deferred signals, InputActions and streaming. | Roblox engine feature | Studio beta 2025-12-09; full-release DevForum thread exists (page was under maintenance when fetched); [newsroom 2026-07-09](https://about.roblox.com/newsroom/2026/07/creating-responsive-cheat-resistant-games-roblox-server-authority) | **study (high)** | Engine-level version of what we hand-built. Decide where it could replace our reconcile; the analytic ball can stay ours. |
| **Soccer Server Authority Template** - [place](https://www.roblox.com/games/110687099504272/Soccer-Server-Authority-Template) | Official sample. A visual-only ball tracks the simulated ball with `TweenService:SmoothDamp` and smooths only after a large correction. | Roblox template | Linked from current docs | study | Closest official sports-ball example, and the same render-smoothing problem as our BallRenderer. |
| **Chickynoid** - [repo](https://github.com/easy-games/chickynoid) | Server-authoritative character controller that replaces Humanoid. Client prediction with rollback and custom collision. | MIT | No releases; last commit Jan 2024 | study | Reference for input-command and rollback design. Too invasive to adopt, and quiet since 2024. |
| **Server-Authoritative Soccer System** (Ulldren) - [repo](https://github.com/Ulldren/server-authoritative-soccer-system), [DevForum](https://devforum.roblox.com/t/server-authoritative-soccer-system/3454547) | Soccer ball on a Chickynoid-style base, with ball curve and spin, goalkeeper lag compensation and predicted ball claiming. Rojo/Wally layout. | MIT | 2 commits; last Feb 2025; author calls it messy (uses Knit) | study | The only open sports ball with lag compensation we found. Read how it claims and compensates. |
| **SecureCast** - [repo](https://github.com/1Axen/Secure-Cast), [DevForum](https://devforum.roblox.com/t/securecast-server-authoritative-projectiles-with-lag-compensation-multi-threading-and-more/2546164) | Server-authoritative projectiles with lag compensation. Voxel-grid broadphase, then AABB, then OBB tests on hitboxes; interpolation-aware. | MIT | **Archived 2024-10-21** | study | Same problem as our hit checks; a useful algorithm comparison. |
| **Rewind** - [repo](https://github.com/text21/Rewind), [docs](https://text21.github.io/Rewind) | Server-side lag compensation: rewinds hitboxes to what the shooter saw. Raycast, projectile, capsule-sweep and melee validation, rate limiting, R6/R15. | **No license** | v1.2.1; **archived 2026-01-09** | study | Good design notes. With no license, don't copy code. |
| **FastCast** (original, EtiTheSpirit) - [DevForum](https://devforum.roblox.com/t/making-a-combat-game-with-ranged-weapons-fastcast-may-be-the-module-for-you/133474), [docs](https://etithespir.it/FastCastAPIDocs) | Raycast-stepped projectile simulation. | Not stated | v13.2.0 (2020-11-12); source repo not on GitHub (Roblox model only); called unmaintained by FastCast2 | skip | Old and unmaintained. We use closed-form trajectories anyway. |
| **FastCast2** - [repo](https://github.com/weenachuangkud/FastCast2), [DevForum](https://devforum.roblox.com/t/fastcast2-an-improved-version-of-fastcast-with-parallel-scripting-more-extensions-and-statically-typed-a-powerful-modern-projectile-library/4093890) | Typed continuation of FastCast: raycast, blockcast and spherecast casts, Parallel Luau, visualisation. | Code MIT per DevForum post (no LICENSE file in repo) | Last commit Sep 2026; CHANGELOG 0.1.0 (2026-05-07); 1.0.0 PR Sep 2026 | skip | Only useful if we need swept collision against arbitrary geometry, which we don't. |
| **BallPhysics** (thaalish) - [repo](https://github.com/thaalish/ball-physics), [DevForum](https://devforum.roblox.com/t/ballphysics-aerodynamic-ball-physics-for-roblox/4545480) | Adds Magnus curve, knuckleball drift, angular damping and anti-gravity to Roblox-physics balls. Simulates on the network owner. | MIT | v1.0.0; last commit Mar 2026 | study | Its drift and Magnus formulas are a reference for float or topspin serves. Its ownership model is the opposite of ours. |

### 2b. Networking and serialization

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **Blink** - [repo](https://github.com/1Axen/blink) | IDL compiler (written in Luau) that generates buffer-packed networking code and validates data from clients. | MIT | v0.18.9 and v1.0.0-pre.10, Sep 2026; last commit Sep 2026 | study, then adopt if bandwidth bites | Generated plain Luau means no runtime dependency, so it fits our policy. Worth it when a profile shows remote traffic matters. |
| **Zap** - [repo](https://github.com/red-blox/zap), [docs](https://zap.redblox.dev) | IDL compiler (Rust CLI) for buffer networking with validation. | MIT | v0.6.29, Jun 2026; 0.6.x maintained, rewrite in progress | study | Same idea as Blink. An extra binary for Rokit and a rewrite pending. |
| **ByteNet** - [repo](https://github.com/ffrostfall/ByteNet) | Runtime buffer serialization and networking library. | MIT | Last release v0.4.3 (Mar 2024, pre-release); last commit Aug 2025 | skip | Runtime dependency; releases stalled. |
| **BridgeNet2** - [repo](https://github.com/ffrostfall/BridgeNet2) | Older networking wrapper. | MIT | README: "I strongly recommend you use ByteNet over BridgeNet2" | skip | Superseded by its own author. |
| **Warp** - [repo](https://github.com/imezx/Warp) | Dynamic (schema-optional) buffer networking library. | MIT | 1.1.0-pre8; last commit Sep 2026 | skip | Runtime dependency, pre-release. |
| **Packet** (Suphi) - [DevForum](https://devforum.roblox.com/t/packet-networking-library/3573907) | Batched buffer networking with float16/24 types and UnreliableRemoteEvent support. | Permissive grant text in post | v1.7; posted 2025-03-26; Creator Store only, no Git repo; DevForum users reported security issues | skip | Not source-controlled, and has open security reports. |
| **Squash** - [repo](https://github.com/Data-Oriented-House/Squash) | Buffer serialization primitives (quantised numbers, vectors, CFrames and more). | MIT | Last commit Jan 2026 | study | Reference for compressing trajectories and touch packets in our `Net`. |

### 2c. Clock sync

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **`Workspace:GetServerTimeNow()`** (engine) - [API](https://create.roblox.com/docs/reference/engine/classes/Workspace#GetServerTimeNow) | Engine-synced server time on clients. | Engine | Shipped | adopt (already used in `GameClock`) | Keep it as the trajectory `t0` base. |
| **`time()` under Server Authority** - [model](https://create.roblox.com/docs/projects/server-authority) | Simulation time that rolls back; `tick()`/`os.clock()` are not synced. | Engine | With Server Authority | study | Only matters if we move simulation onto Server Authority. |
| **Nevermore `@quenty/timesyncservice`** - [repo](https://github.com/Quenty/NevermoreEngine) | Keeps time synchronised between clients and server (ping-based offset). | MIT | npm 13.49.0, 2026-11-25 | study | Shows smoothing and offset estimation if GetServerTimeNow jitter ever shows up in reconcile. |

---

## 3. Game architecture and tooling

### 3a. Frameworks and utilities

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **Knit** - [repo](https://github.com/Sleitnick/Knit) | Service/controller framework with networking bridge. | MIT | **Archived 2024-07-31**; README: "No Longer Maintained" | skip | Deprecated. Our `Init/Start` bootstrap is already the pattern its ARCHIVAL.md suggests. |
| **Flamework** - [repo](https://github.com/rbxts-flamework/core) | DI and networking framework built around a roblox-ts transformer. | MIT (LICENSE file; npm says ISC) | `@flamework/core` 1.3.2 (2025-09-04); last commit Sep 2025 | skip | TypeScript-only; we are pure Luau. |
| **Nevermore** (`ServiceBag` etc.) - [repo](https://github.com/Quenty/NevermoreEngine) | Large MIT monorepo of npm-distributed Roblox packages. | MIT | Very active (packages published 2026-11/12) | study | A treasure chest for individual algorithms, but a heavy dependency graph. |
| **Jecs** - [repo](https://github.com/Ukendio/jecs) | Fast Luau ECS. | MIT | Very active (last commit 2026-12-03; npm 1.0.15, 2026-12-02) | skip | No need for an ECS with 12 bots and 1 ball. |
| **Matter** - [original](https://github.com/evaera/matter), [community fork](https://github.com/matter-ecs/matter) | ECS with debugger. | MIT | Original: "no longer maintained"; fork's last commit Nov 2024 (0.9.0-beta.0) | skip | Unmaintained in practice. |

### 3b. State and UI

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **Iris** - [repo](https://github.com/SirMallard/Iris), [demo](https://rblx.games/7245022703) | Immediate-mode GUI (Dear ImGui port) for debug and tool UIs. No dependencies; works in PlayerGui and PluginGui. | MIT | v2.5.1, released Mar 2026; last commit Oct 2026 | **adopt** | Ideal for owner-only tuning menus and live readouts. Vendor it. |
| **Vide** - [repo](https://github.com/centau/vide) | Small reactive UI library (signals and effects). | MIT | 0.4.1 (CHANGELOG 2026-07-11); last commit Oct 2026 | study | Lightest declarative option if player-facing HUD grows. |
| **Fusion** - [repo](https://github.com/dphfox/Fusion) | Reactive state and UI library. | MIT | Latest release 0.3 (Aug 2024); main at 0.4.0-dev1, last commit Feb 2026 | skip | Fine library, but slow releases and more than we need. |
| **React-lua** - [repo](https://github.com/jsdotlua/react-lua) | Luau port of React 17 (Roblox's own UI stack). | MIT | Repo last commit Dec 2024; `@rbxts/react` 17.3.13-ts.1 (2026-10-11) | skip | Heavy for a HUD plus debug menus. |
| **Roact** - [repo](https://github.com/Roblox/roact) | Old Roblox React-like UI. | Apache-2.0 | README: "deprecated and no longer maintained" | skip | Deprecated. |
| **Charm** (+ `charm-sync`) - [repo](https://github.com/littensy/charm) | Atomic state with server-to-client sync of atoms. | MIT | npm 0.11.1 (2026-10-01); last commit Oct 2026 | study | Its sync pattern could inform how tuning values replicate. Not needed as a dependency. |
| **Reflex** - [repo](https://github.com/littensy/reflex) | Rodux-like state container. | MIT | npm 4.3.1 (2023-11-28); last commit Dec 2025 | skip | Same author's newer Charm is the active project. |

### 3c. Data

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **ProfileStore** - [repo](https://github.com/MadStudioRoblox/ProfileStore) | Session-locked DataStore profiles (successor to ProfileService). | Apache-2.0 | v1.0.3 (wally.toml); last commit Jul 2025 | adopt when we persist data | Standard answer for ranks, settings and stats. Not needed until we save anything. |
| **ProfileService** - [repo](https://github.com/MadStudioRoblox/ProfileService) | Older version. | Apache-2.0 | README: "no longer supported", points to ProfileStore; last commit Oct 2024 | skip | Superseded. |

### 3d. Testing

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **TestEZ** - [repo](https://github.com/Roblox/testez) | BDD test framework. | Apache-2.0 | **Archived 2024-09-14** | skip | Archived. |
| **Jest-Lua** - [repo](https://github.com/jsdotlua/jest-lua) | Jest 27 port for Luau. | MIT | 3.10.0 (2024-10-02); last commit Dec 2024; README: "can currently only run inside of Roblox" | skip | Our suite is headless Lune (318 files under `tests/`). |
| **frktest** - [pesde page](https://lukadev-pesde.pages.dev/packages/itsfrank/frktest) | Minimal standalone Luau test framework that runs under Lune. | MIT | 0.0.4; last commit Sep 2025 | skip | Our own `tests/run` and `check_all` already do more. |
| **Lune Luau Web Test Runner** - [repo](https://github.com/Kvil-git/Lune-Luau-Web-Test-Runner), [DevForum](https://devforum.roblox.com/t/lune-offline-unit-testing-framework-with-a-web-interface/4127221) | Lune test runner with a web dashboard, headless CI mode and mocks of Roblox datatypes and services. | LGPL-2.1 | Last commit Oct 2026 | skip | Copyleft license; we already have a runner. |
| **Lune** - [repo](https://github.com/lune-org/lune) | Standalone Luau runtime (our test and tool host). | MPL-2.0 | 0.11.2 (2026-11-30) | **adopt (in use; bump 0.11.1 to 0.11.2)** | Core of our CI. |
| **Lute** - [repo](https://github.com/luau-lang/lute) | Roblox's own standalone Luau runtime plus a `std` library meant to be shared with Roblox. | MIT | Very active (last commit 2026-12-03) | study | Possible future Lune alternative; LibMP uses it for offline profile analysis. |

### 3e. Toolchain, packages and CI

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **Rokit** - [repo](https://github.com/rojo-rbx/rokit) | Toolchain manager (`rokit.toml`). | MIT | 1.2.0 (2025-09-30); last commit 2026-11-29 | adopt (in use) | Current standard; replaces Aftman and Foreman. |
| **CompeyDev/setup-rokit** - [repo](https://github.com/CompeyDev/setup-rokit) | GitHub Action that installs Rokit tools. | MIT | Last commit May 2026; we pin v0.2.1 | adopt (in use) | Already in `ci.yml`. |
| **Rojo** - [repo](https://github.com/rojo-rbx/rojo) | File-system-to-Studio sync and builds. | MPL-2.0 | 7.7.1 (crates.io 2026-10-02) | adopt (in use; current) | - |
| **selene** - [repo](https://github.com/Kampfkarren/selene) | Luau linter. | MPL-2.0 | **0.33.0 (2026-11-30)** | adopt (in use; bump from 0.32.0) | New release; read the CHANGELOG for new lints first. |
| **StyLua** - [repo](https://github.com/JohnnyMorganz/StyLua) | Formatter. | MPL-2.0 | 2.6.0 (2026-10-10) | adopt (in use; current) | - |
| **luau-lsp** - [repo](https://github.com/JohnnyMorganz/luau-lsp) | Language server and `analyze` type checker. | MIT | 1.70.1 (2026-09-27) | adopt (in use; current) | - |
| **darklua** - [repo](https://github.com/seaofvoices/darklua) | Luau source transformer (bundling, require-path rewrites, minify). | MIT | 0.19.0 (crates.io 2026-06-10) | skip for now | Only needed if we bundle or use string requires that need rewriting. |
| **Wally** - [repo](https://github.com/UpliftGames/wally) | Package manager for Roblox. | MPL-2.0 | Stable 0.3.2 (2023-06-05); 0.4.0-alpha.1 on crates.io (2026-10-12); repo active | skip | Zero-dependency policy; vendor instead. |
| **pesde** - [repo](https://github.com/pesde-pkg/pesde) | Newer Luau package manager (Roblox, Lune, Luau targets). | MIT | Very active (last commit 2026-12-02) | skip | Same reason as Wally. |
| **Aftman** - [repo](https://github.com/LPGhatguy/aftman) | Old toolchain manager. | MIT | README: "Aftman is no longer maintained!" | skip | Replaced by Rokit. |
| **Foreman** - [repo](https://github.com/Roblox/foreman) | Roblox's older toolchain manager. | MIT | Last commit Nov 2026 | skip | Rokit already covers it. |

> **CI templates.** No maintained "Rojo project CI template" beats what `.github/workflows/ci.yml` already does
> (checkout, setup-rokit, `lune run tools/check_all`). The [Rojo page on Creator Docs](https://create.roblox.com/docs/projects/rojo)
> covers the official setup.

### 3f. Profiling

| Name | What it does | License | Status | Verdict | Why |
|---|---|---|---|---|---|
| **LibMP** - [repo](https://github.com/Roblox/libmp), [DevForum](https://devforum.roblox.com/t/studio-beta-introducing-libmp-the-microprofiler-api/4703136) | Official Luau API for MicroProfiler data: frame times, scope timelines, counters and snapshots from client and server scripts. Snapshots can be sent out over HttpService. | MIT | Announced 2026-06-25; post says it was enabled in all live games by Oct 2026; last commit Oct 2026 | **adopt** | Measure BodyAnimator and bot cost on real servers; feed results into our live-report tooling. |
| **MicroProfiler / Script Profiler** (engine) - [MicroProfiler](https://create.roblox.com/docs/performance-optimization/microprofiler), [Script Profiler](https://create.roblox.com/docs/studio/optimization/scriptprofiler) | Built-in frame and script profilers. | Engine | Shipped | adopt | Use `debug.profilebegin`/`profileend` labels in BodyAnimator and BotBrain so they show up. |
| **ScriptBench** - [repo](https://github.com/AsynchronousAI/scriptbench), [DevForum](https://devforum.roblox.com/t/scriptbench-v300-free-open-source-heavy-duty-graphing-benchmarker/3815286) | Studio plugin that graphs and compares function speed (roblox-ts + React). | MIT | Last commit Aug 2026 | skip | Our Lune benches (`perf_bench`, `pose_bench`) cover micro-benchmarks. |

---

## 4. Sports-game examples

| Name | Sport | What it is | License | Status | Verdict | Why |
|---|---|---|---|---|---|---|
| **Soccer Server Authority Template** (Roblox) - [place](https://www.roblox.com/games/110687099504272/Soccer-Server-Authority-Template) | Soccer | Official template; ball render-smoothing over a predicted simulated ball. | Roblox template | Current | study | Official answer to the "ball plus prediction" problem. |
| **Server-Authoritative Soccer System** (Ulldren) - [repo](https://github.com/Ulldren/server-authoritative-soccer-system) | Soccer | Chickynoid-style controller plus ball curve, keeper lag compensation and claim prediction. | MIT | Feb 2025, 2 commits | study | Only open-source sports netcode found. |
| **BallPhysics** (thaalish) - [repo](https://github.com/thaalish/ball-physics) | Any ball | Magnus, knuckleball and spin-decay layer over Roblox physics. | MIT | Mar 2026 | study | Aerodynamic formulas only. |

No open-source **volleyball** or **basketball** ball system for Roblox could be confirmed. Search results were games
(not source), paid BuiltByBit assets, or DevForum help threads. `preelshh/apexball` is a Python, ML-driven volleyball
game, not Roblox, so it is excluded.

---

## Sources

- Knit repo and `ARCHIVAL.md`: https://github.com/Sleitnick/Knit
- TestEZ: https://github.com/Roblox/testez
- Jest-Lua: https://github.com/jsdotlua/jest-lua
- Roact: https://github.com/Roblox/roact
- NevermoreEngine: https://github.com/Quenty/NevermoreEngine, npm `@quenty/ik`, `@quenty/spring`, `@quenty/timesyncservice`, `@quenty/acceltween`
- spr: https://github.com/Fraktality/spr and https://github.com/Fraktality/spr/releases
- RbxUtil: https://github.com/Sleitnick/RbxUtil
- Ripple: https://github.com/littensy/ripple
- BoatTween: https://github.com/boatbomber/BoatTween
- Flipper: https://github.com/Reselim/flipper
- Otter: https://github.com/jsdotlua/otter
- Moonlite: https://github.com/MaximumADHD/Moonlite
- Apex Animator: https://devforum.roblox.com/t/plugin-free-apex-animator-physicslive-recording-dynamic-rigparenting-face-animation-ikfk-many-more/4918289
- IKControl: https://create.roblox.com/docs/animation/inverse-kinematics and https://create.roblox.com/docs/reference/engine/classes/IKControl
- CCDIK: https://devforum.roblox.com/t/ccdikcontroller-alternate-inverse-kinematics-method-for-motor6d-rigs/968275 and https://github.com/datlass/Rbx-CCDIK
- Server Authority: https://create.roblox.com/docs/projects/server-authority, https://create.roblox.com/docs/projects/server-authority/techniques, https://devforum.roblox.com/t/studio-beta-build-fair-responsive-games-with-server-authority/4139157, https://about.roblox.com/newsroom/2026/07/creating-responsive-cheat-resistant-games-roblox-server-authority, full-release thread title https://devforum.roblox.com/t/full-release-ship-fair-and-competitive-games-with-server-authority/4727993 (page under maintenance when fetched)
- Chickynoid: https://github.com/easy-games/chickynoid and https://github.com/easy-games/chickynoid/releases
- Ulldren soccer: https://devforum.roblox.com/t/server-authoritative-soccer-system/3454547 and https://github.com/Ulldren/server-authoritative-soccer-system
- SecureCast: https://github.com/1Axen/Secure-Cast and https://devforum.roblox.com/t/securecast-server-authoritative-projectiles-with-lag-compensation-multi-threading-and-more/2546164
- Rewind: https://github.com/text21/Rewind and https://text21.github.io/Rewind
- FastCast: https://devforum.roblox.com/t/making-a-combat-game-with-ranged-weapons-fastcast-may-be-the-module-for-you/133474, https://etithespir.it/FastCastAPIDocs
- FastCast2: https://github.com/weenachuangkud/FastCast2 and https://devforum.roblox.com/t/fastcast2-an-improved-version-of-fastcast-with-parallel-scripting-more-extensions-and-statically-typed-a-powerful-modern-projectile-library/4093890
- BallPhysics: https://devforum.roblox.com/t/ballphysics-aerodynamic-ball-physics-for-roblox/4545480 and https://github.com/thaalish/ball-physics
- ByteNet: https://github.com/ffrostfall/ByteNet and /releases
- Zap: https://github.com/red-blox/zap and /releases
- Blink: https://github.com/1Axen/blink and /releases
- Packet: https://devforum.roblox.com/t/packet-networking-library/3573907
- Warp: https://github.com/imezx/Warp
- BridgeNet2: https://github.com/ffrostfall/BridgeNet2
- Squash: https://github.com/Data-Oriented-House/Squash
- Flamework: https://github.com/rbxts-flamework/core, npm `@flamework/core`
- Jecs: https://github.com/Ukendio/jecs
- Matter: https://github.com/evaera/matter and https://github.com/matter-ecs/matter
- Iris: https://github.com/SirMallard/Iris
- Vide: https://github.com/centau/vide
- Fusion: https://github.com/dphfox/Fusion and /releases
- React-lua: https://github.com/jsdotlua/react-lua
- Charm: https://github.com/littensy/charm; Reflex: https://github.com/littensy/reflex
- ProfileStore: https://github.com/MadStudioRoblox/ProfileStore; ProfileService: https://github.com/MadStudioRoblox/ProfileService
- frktest: https://lukadev-pesde.pages.dev/packages/itsfrank/frktest
- Lune Web Test Runner: https://devforum.roblox.com/t/lune-offline-unit-testing-framework-with-a-web-interface/4127221 and https://github.com/Kvil-git/Lune-Luau-Web-Test-Runner
- Lune: https://github.com/lune-org/lune (CHANGELOG); Lute: https://github.com/luau-lang/lute
- Rokit: https://github.com/rojo-rbx/rokit; setup-rokit: https://github.com/CompeyDev/setup-rokit
- Rojo: https://github.com/rojo-rbx/rojo; selene: https://github.com/Kampfkarren/selene; StyLua: https://github.com/JohnnyMorganz/StyLua; luau-lsp: https://github.com/JohnnyMorganz/luau-lsp; darklua: https://github.com/seaofvoices/darklua
- Wally: https://github.com/UpliftGames/wally; pesde: https://github.com/pesde-pkg/pesde; Aftman: https://github.com/LPGhatguy/aftman; Foreman: https://github.com/Roblox/foreman
- LibMP: https://github.com/Roblox/libmp and https://devforum.roblox.com/t/studio-beta-introducing-libmp-the-microprofiler-api/4703136
- MicroProfiler: https://create.roblox.com/docs/performance-optimization/microprofiler; Script Profiler: https://create.roblox.com/docs/studio/optimization/scriptprofiler
- ScriptBench: https://devforum.roblox.com/t/scriptbench-v300-free-open-source-heavy-duty-graphing-benchmarker/3815286 and https://github.com/AsynchronousAI/scriptbench
- Rojo docs: https://create.roblox.com/docs/projects/rojo
- Version and date lookups: crates.io (rojo, selene, stylua, darklua, lune, rokit, wally), registry.npmjs.org (`@rbxts/*`, `@quenty/*`, `@flamework/core`), shields.io GitHub last-commit and release-date badges (e.g. https://img.shields.io/github/last-commit/1Axen/blink.json), and repo CHANGELOG/LICENSE/README files via raw.githubusercontent.com
