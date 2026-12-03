# Roblox Engineering Guide: Project NET Knowledge Base

> Compiled 2026-12-03 from create.roblox.com docs, the Roblox/creator-docs GitHub repo, DevForum announcements and
> selected community threads. Gameplay numbers still belong in `src/shared/Config.luau`. This file is reference only.
>
> **Confidence tags** used throughout:
> - **[Docs]**: stated on a create.roblox.com page or in an official Roblox announcement, read in Dec 2026.
> - **[Staff]**: a Roblox staff reply on the DevForum.
> - **[Community]**: a DevForum user measurement or report. Useful, but not guaranteed.
> - **[Unverified]**: from memory or inference, not re-checked this pass. Treat as possibly outdated.
> - **[Moving]**: the platform is mid-rollout and the default or limit has a published change date.

---

## TL;DR: the ten things that matter most for Project NET

1. **The Avatar Joint Upgrade (AJU) becomes mandatory on 18 Feb 2027 [Docs, Moving].** On that date every engine-built
   R15 character gets `AnimationConstraint` + `BallSocketConstraint` joints instead of `Motor6D`, and the
   `StarterPlayer.AvatarJointUpgrade` opt-out is removed. `BodyAnimator` already handles both classes and writes
   `Transform` in `PreSimulation`, which is the pattern Roblox recommends. Retest before February anyway: look for
   `IsA("Motor6D")` checks, `C0`/`C1` writes, and code that animates attachments.
2. **`UseFixedSimulation` is opt-in today and will become default-on (opt-out), then forced [Docs, Moving].** No date
   has been announced. Community reports say Motor6D/AnimationConstraint `Transform` writes stop applying, or error
   inside `BindToSimulation`, when it is on. Our procedural pose pipeline is the system most at risk. Add a Studio test
   with the setting enabled before Roblox flips the default.
3. **Server Authority (prediction and rollback) has been fully released since 10 Jul 2026 [Docs].** Turning it on
   also forces `NextGenerationReplication`, deferred signals, `StreamingEnabled`, `UseFixedSimulation` and the Input
   Action System. Other limits: 8 active animation tracks per Animator, 64 attributes per instance, and RemoteEvents
   that are not on the simulation timeline. Our analytic-ball model already gives us authority without it. Do **not**
   migrate now. Re-evaluate in 2027.
4. **The UnreliableRemoteEvent payload limit is 1,000 bytes, not 900 [Docs].** Roblox raised it in March 2025. A
   larger message is silently dropped, and so is a message sent above the throttle. Our `Config.Net.UnreliableMaxBytes
   = 900` is a safe, conservative margin, but its comment ("docs: ~900") is out of date.
5. **DataStore budgets were unified on 29 Jul 2026 [Docs].** In-game and Open Cloud calls now share one
   per-experience budget per minute: `300 + CCU×40` reads, `300 + CCU×20` writes and `300 + CCU×2` lists. Our CI
   recording pulls therefore spend the same budget that live servers use. Each key also has a throughput cap of
   25 MB/min read and 4 MB/min write.
6. **Open Cloud Luau Execution is still beta [Docs].** Limits: 5-minute timeout, 10 incomplete tasks per place,
   create-task rate of 5/min per API key owner, 4 MB script and return, and 450 KB of logs. **No physics runs, and
   Scripts/LocalScripts do not start on their own.** Our `engine-test` workflow already uploads a Saved (never
   Published) version and runs one task per scenario. This is still the right design.
7. **Publishing has gated audiences now [Docs, Moving].** A new game is first shown only to age-checked 16+ users.
   Reaching ages 5–15 (Roblox Kids/Select) needs a Minimal/Mild/Moderate maturity label, an ID-verified creator with
   2SV, a fee or Plus/Premium subscription, and a highly-engaged-player threshold that keeps changing (250 → 100). Fill
   in the Maturity & Compliance Questionnaire before any public test, or the game is restricted for everyone.
8. **The Input Action System (IAS) has been fully released since 11 Jun 2026 [Docs, Moving].**
   `PlayerScriptsUseInputActionSystem` becomes default-on in early 2027, and the old PlayerModule is removed around mid
   2027. Our `InputController` uses ContextActionService (CAS) and UserInputService (UIS), which is fine today; neither
   is deprecated. Plan a migration to IAS before mid 2027, mainly so touch and gamepad bindings come for free.
9. **Native code generation runs only on servers and Android clients [Docs].** It does nothing for iOS or PC clients.
   On a shared module, `--!native` helps the server (ball sampling, 12 bots, validation) but not most clients. Annotate
   `Vector3` parameters so the compiler emits vector-specialised code.
10. **New tooling worth adopting [Docs]:** Studio CLI `--task RunScript --quitAfterExecution` (Windows and Mac only),
    the Studio MCP server with `list_roblox_studios`/`studio_id` and playtest video capture, Rojo 7.7 (WebSockets and
    `rojo syncback`), and a Client CPU Time breakdown in Creator Analytics.

---

## 1. Client/server architecture and security

### 1.1 Remote limits and semantics

| Remote | Delivery | Ordering | Size limit | Rate behaviour |
|---|---|---|---|---|
| `RemoteEvent` | Reliable; retransmitted while the peer is connected | Ordered per connection and direction (by *handler start*, not finish) | No documented per-message cap | Client→server events above the throttle are **delayed**, not dropped [Docs] |
| `UnreliableRemoteEvent` | Fire-and-forget | Unordered; no ordering relative to RemoteEvents or RemoteFunctions | **1,000 bytes** per payload since March 2025; 900 before that [Docs] | Above the throttle, events are **dropped** [Docs] |
| `RemoteFunction` | Request/response | Responses can come back out of order if the callback yields | n/a | Same queue as RemoteEvent |

Key facts [Docs, "Remote events and callbacks"]:
- Client→server messages share **one rate limit across all instances of each remote type**. Roblox publishes no
  number. Community testing puts the unreliable spam warning at about **60 packets/s per client** [Community]. A
  "500 req/s server" figure circulates but is not official [Community].
- If no handler is connected, RemoteEvent messages are queued; when that queue fills, messages are discarded and an
  error is logged ("invocation queue exhausted"). Since 2025, **unreliable events with no listener are discarded at
  once and not queued** [Docs].
- Argument rules: functions become `nil`; metatables are stripped; non-string keys are converted to strings; tables
  that mix array and dictionary keys are unsafe; `nil` holes are unsafe; instances the receiver cannot see arrive as
  `nil`; tables are copied, never shared.
- `RemoteFunction:InvokeClient` is dangerous. The server throws if the client errors or disconnects, and **yields
  forever if the client never returns**. Use RemoteEvents for server→client traffic.
- Remotes of different types have no relative ordering. If order matters, put a sequence number in the payload.
- Wire overhead [Community, Wireshark]: about 1 type-tag byte per value; a number costs about 9 bytes; strings and
  buffers cost about 1 byte per byte plus 2–3 bytes of framing. Packing a hot stream into a `buffer` is the main lever
  for shrinking it.
- UnreliableRemoteEvents "aren't prioritised over other traffic" and may be dropped "to prioritise bandwidth or CPU",
  on top of ordinary packet loss [Staff].

### 1.2 Server authority, anti-exploit and validation

- Treat every `OnServerEvent` argument as hostile. Type-check first (`typeof`), then range-check: clamp numbers, check
  `x == x` to reject NaN, reject `math.huge`, normalise vectors, and cap string length.
- Rate-limit per player and per remote with a token bucket kept in server state. Drop and count excess requests;
  never error on them.
- Never trust client-reported positions for scoring. The documented pattern is to rewind server history to the
  client's timestamp (lag compensation) with a maximum rewind window. `workspace:GetServerTimeNow()` is the synced
  clock. `Player:GetNetworkPing()` exists, but its reference page does not say whether it is RTT or one-way
  [Docs]; measure it before relying on it.
- Client-owned physics (the character) is exploitable. Speed and teleport checks must stay on the server unless
  Server Authority is enabled.
- Teleport data (`TeleportOptions:SetTeleportData`) is **visible to the client and unsigned** [Docs]. Never put
  rewards or secrets in it.

### 1.3 Server Authority (prediction and rollback): full release

Timeline [Docs]: Studio Beta (late 2025) → Client Beta **30 Apr 2026** → **Full Release 10 Jul 2026**.

How to enable it: set `Workspace.AuthorityMode = Server`. That also sets:
`NextGenerationReplication = Enabled`, `PlayerScriptsUseInputActionSystem = Enabled`, `SignalBehavior = Deferred`,
`UseFixedSimulation = Enabled` and `StreamingEnabled = true`.

Model:
- Clients send **only inputs**, as InputActions read inside `BindToSimulation` on both sides. The server is the
  single source of truth. The client predicts a few frames ahead, and on a misprediction it rolls back to the server
  state and resimulates.
- Prediction applies to whole assemblies near the local character. You can force it with
  `RunService:SetPredictionMode()` and inspect it with `GetPredictionStatus()` (client only).
- Inside bound functions you may only use members tagged **Simulation Access**. Use `time()`, never `os.clock()`,
  `tick()` or `os.time()`, because only `time()` rolls back. You cannot `Destroy()` or re-parent; instead set a flag
  attribute and destroy in `PostSimulation`. New instances are "stitched" to the server copy by a deterministic GUID.
- Attributes are the rollback-safe state store. Only the first 64 attributes on an instance replicate, and names and
  string values are capped at 50 characters [Docs, Moving: Roblox plans to relax this].
- Animation: Animator and AnimationTrack members have Simulation Access. **Do not cache AnimationTracks**; call
  `Animator:GetTrackByAnimationId()` every step. Only **8 tracks may be actively playing per Animator** [Staff].
  Rig animation on this path appears to run at about 60 FPS even at 240 FPS render [Community].
- Effects belong in `RenderStepped`/`PreRender` and must be undoable.
- Debugging: Ctrl+Shift+F6 opens the authority visualiser; Alt+S shows the simulation radius. A server heartbeat
  below 59 FPS means the server cannot keep up.
- Known limits [Docs/Staff]: ProximityPrompt, ClickDetector and DragDetector stay client-authoritative. RemoteEvents
  are **not synced to the simulation timeline**, and Roblox does not plan to fix that. Server Authority raises CPU
  load on both client and server. Shift-lock is only partly supported. Users have also reported rollbacks caused by
  client CPU load alone, costing 15–31 ms each [Community].
- Ball techniques from the docs: render a massless, anchored visual clone that trails the simulated ball with
  `TweenService:SmoothDamp` (smoothTime ≈ 0.07 s), and snap it only on large corrections. The Soccer template does
  this.

### 1.4 `BindToSimulation` and `UseFixedSimulation`

- `RunService:BindToSimulation(fn(dt), frequency?: Enum.StepFrequency, priority?: number = 2000) →
  RBXScriptConnection` [Docs]. Frequencies are Hz1, Hz5, Hz10, Hz15, Hz30 (**the default**) and Hz60. There is no
  120 Hz option. Lower priority numbers run first. It requires `UseFixedSimulation`. Touching an unsynchronised
  property inside the callback **errors**.
- `BindToAnimation` is the fixed-rate counterpart of `PreAnimation`.
- The `UseFixedSimulation` rollout (announced 29 Apr 2026) has three stages: **1. Opt-in (current, default
  Disabled)** → 2. Opt-out (default Enabled; no date yet, with advance notice promised) → 3. Enabled everywhere. It
  fixes the rate of animation tracks, Humanoid logic, ControllerManagers and physics sensors.
- Reported side-effects [Community]: animations look choppy on 120–240 Hz displays because they are locked to 60 Hz;
  one game fell from 240 to 110 FPS; **writes to Motor6D `Transform` stopped applying**; setting a Motor6D or
  AnimationConstraint inside `BindToSimulation` errors.
- Frame order without fixed simulation [Docs, RunService]: `PreRender` → render, then `PreAnimation` → animation step
  writes joint `Transform` → `PreSimulation` → physics (possibly several substeps) → `PostSimulation` → `Heartbeat`
  → replication send.

### 1.5 Physics replication changes in 2026

- `Workspace.ImprovedPhysicsReplication` (Default/Enabled/Disabled) began rolling out 15 Jun 2026 with "eventual
  consistency", so a part at rest receives its final update. Once it is on, physics network stats read 0; use the
  Instance State Replication (ISR) stats instead [Docs].
- `Workspace.NextGenerationReplication` is the more advanced, potentially breaking replication path. Server Authority
  requires it [Docs].

**What this means for Project NET**
- Keep the analytic-trajectory design (ARCHITECTURE §3). It already gives server authority over the ball with zero
  per-frame replication. Native Server Authority would force IAS, Next Generation Replication, fixed simulation and an
  8-track Animator cap onto our procedural animation. Revisit once fixed simulation is default-on and the animation
  issues have settled.
- The `Config.Net.UnreliableMaxBytes` comment should say "docs: 1,000 bytes since 2025-03; 900 kept as margin". A
  Coder-owned edit can change the comment; the number can stay.
- Add one Studio smoke scenario that runs with `UseFixedSimulation = Enabled` and checks that `BodyAnimator` poses
  still apply. This gives early warning before the opt-out stage.

---

## 2. Data

### 2.1 DataStores (limits as of the 29 Jul 2026 unification) [Docs]

**Experience-wide budget, per minute, shared by game servers and Open Cloud:**

| Request type | Standard and ordered |
|---|---|
| Read (`GetAsync`, Open Cloud get) | `300 + CCU × 40` |
| Write (`SetAsync`, `IncrementAsync`) | `300 + CCU × 20` |
| List (`ListKeysAsync`, Open Cloud list) | `300 + CCU × 2` |
| Remove | `300 + CCU × 40` |

`UpdateAsync` spends both read and write budget.

**Per-server default budget, per minute** (can be lowered with `SetRateLimitForRequestType()`):
- Read: `60 + players × 40`.
- Write: `60 + players × 40` standard, `30 + players × 5` ordered.
- List: `5 + players × 2`.
- Each server also gets a one-time startup burst.

**Per key:** 25 MB/min read and 4 MB/min write, rolling 60 s, with each request rounded up to 1 KB.

**Queues:** 4 request queues of 30 requests each. A full queue returns errors 301–306.

**Sizes:**
- Names for keys, stores and scopes: 50 characters.
- Value: **4,194,304 characters** (about 4 MiB) of serialised JSON.
- Metadata: 300 characters in total.
- JSON nesting depth: 400.

**Storage:** `500 MB + 1 MB × lifetime users`, measured on the compressed latest versions. The base was raised from
100 MB on 29 Jul 2026.

**Versioning:**
- At most one backup per key per UTC hour, made on the first write of that hour.
- An overwritten version expires **30 days** after it is overwritten. The latest version never expires.
- The Snapshot API can capture everything once a day.

**Caching:** `GetAsync` caches for **4 s**. Bypass it with `DataStoreGetOptions.UseCache = false`. Version and list
calls are never cached.

**Extended Services** (paid) raises limits for both in-game and Open Cloud use.

### 2.2 Open Cloud DataStores (v2) [Docs]

- Base URL: `https://apis.roblox.com/cloud/v2/universes/{universe}/data-stores/{dataStore}/entries`. Paging uses
  `maxPageSize` and `pageToken`.
- Scopes:

  | Operation | Scope |
  |---|---|
  | List standard entries | `universe-datastores.objects:list` |
  | Read standard entries | `universe-datastores.objects:read` |
  | Update standard entries | `universe-datastores.objects:update` |
  | List data stores | `universe-datastores.control:list` |
  | Read ordered entries | `universe.ordered-data-store.scope.entry:read` |
  | Write ordered entries | `universe.ordered-data-store.scope.entry:write` |

  Create and delete scopes are listed on each endpoint's reference page. Older keys may also carry
  `universe-datastores.objects:create`, `:delete`, `universe-datastores.versions:list` and
  `universe-datastores.versions:read` [Unverified].
- API keys can be limited to specific data stores, to an IP allow-list, and given an expiry. Use all three for the CI
  key.
- Legacy v1 limits (per universe, independent of CCU): 300 requests/min per category, 20 MB/min read and 10 MB/min
  write throughput. More keys do **not** raise these limits. A breach returns HTTP 429 [Docs].
- Non-finite numbers come back tagged, for example `{"t":"numeric","v":"inf"}`.

### 2.3 MemoryStore (matchmaking, queues) [Docs]

| Limit | Value |
|---|---|
| Memory quota | `64 KB + 1.2 KB × users` per experience; stays high for 8 days after users leave |
| Request units (RU) | `1000 + 120 × CCU` per minute, per experience |
| Per partition (queue or sorted map) | Throttling starts at about 30,000 RU/min; one structure lives on one partition |
| Per structure | 100,000 RU/min; 1,000,000 items; 100 MB |
| Item value | 32 KB |
| Expiry | Maximum 45 days (3,888,000 s); also the default |
| Costs | `GetRangeAsync` = 1 RU per item (1 RU if empty); `ReadAsync` = 1 RU per item plus 1 RU per 2 s of blocking |

Patterns: a lobby pushes to a `MemoryStoreQueue`; one matchmaker server reads with `ReadAsync` and removes the batch;
it reserves a server and teleports the players. Back off exponentially (2, 4, 8 s…). Shard hot sorted maps so they do
not hit the partition cap.

Built-in **Matchmaking** (configured in Creator Hub) scores *public* servers using weighted signals plus custom
attributes. It **excludes reserved servers**, so it only matters for public lobbies [Docs].

### 2.4 TeleportService and reserved servers [Docs]

- **New pattern:** generate a GUID with `HttpService:GenerateGUID(false)` and set `TeleportOptions.ReservedServerId`
  to it. The first teleport creates the server; reusing the ID routes later teleports to the same server. Store the ID
  in a DataStore to allow rejoins.
- `ReserveServerAsync`, `ShouldReserveServer` and access codes are **deprecated** (they still work, but avoid them in
  new code).
- Set only one of `ReservedServerId`, `VipServerId` or `ServerInstanceId`.
- Detect a reserved server on arrival with `game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0`.
- Call `TeleportAsync` from the server only. Wrap it in `pcall` and retry. `TeleportInitFailed` fires on asynchronous
  failure. The docs sample waits 15 s on a flood error and 1 s otherwise, with 5 attempts.
- Set place access control to "Secure within universe only".
- Studio testing: only `TeleportAsync` works, and only within the same universe. Teleports inside Studio playtests
  are planned for early 2027 (RDC26). The Studio MCP can already cross teleports in a playtest.

### 2.5 Session locking: ProfileStore (loleris)

- `ProfileStore.New(name, template)` → `:StartSessionAsync(key, {Cancel=fn})`. Kick the player if it returns `nil`.
  Mutate `Profile.Data` only while `Profile:IsActive()`. Call `:EndSession()` on PlayerRemoving.
- `:Reconcile()` fills missing template fields. `MessageAsync` delivers reliable cross-server messages, such as gifts.
- `ProfileStore.Mock` uses a throwaway store, which suits Studio and tests.
- `SetConstant()` tunes `AUTO_SAVE_PERIOD`, `SESSION_STEAL` and so on. The docs do not list the default values
  [Docs].
- It is built on `UpdateAsync` and spends that budget. Keep profiles small.

**What this means for Project NET**
- `tools/live_fetch` (list and get on `NetMatchRecordings`) now spends the **live game's** list/read budget. With
  `300 + 2×CCU` lists per minute, a CI burst at low CCU can throttle the live recorder's own list calls. Keep fetch
  pacing (`60 / rpm` delay or leaky bucket) and the 429 retry with `Retry-After`. Keep recordings well under
  25 MB/min per key by chunking, as we do now.
- The CI key needs only `universe-datastores.objects:list` and `universe-datastores.objects:read`. Scope it to the
  recordings store and add an IP restriction if GitHub runner IPs allow it (they rotate, so this may not be practical).
- For the Phase 7 DataService, use ProfileStore (or the same `UpdateAsync` lock pattern) for player data. Match
  recordings are not session data and should stay plain keys.

---

## 3. Performance

### 3.1 Budgets and targets [Docs]

- One frame at 60 FPS is **16.67 ms**. Spread heavy work, for example about 5 ms per frame across 20 frames.
- Roblox sets no official FPS or memory target. Its "test on hardware" page says Android is about **65% of players**,
  and of those about **60% have 2–4 GB RAM**. More than half of all players are on devices scoring 10k–20k Passmark.
  The example low-end set is Moto G05, Infinix Smart 9, Oppo A18 and Fire HD 10. Run a 10–15 min thermal test.
- The design page's example baseline is **under 1,000 draw calls and under 1 M triangles**. The minimum draw distance
  is 500 studs; it was raised from 200 at quality level 1 in late 2026.
- Textures: memory scales with pixels (1024² costs 4× as much as 512²). Most UI images should be at most 256².
- Server Heartbeat should hold 60 Hz; below 59 means the server is saturated.
- Creator Analytics → Monitoring → Performance → Client now breaks client CPU time into Scripts, Networking, Physics,
  Animation and Misc (July 2026).

### 3.2 Profiling tools

- **MicroProfiler** (Ctrl+Alt+F6; Ctrl+F6 in older builds). Key scopes: `RunService.PreRender`, `PreSimulation`,
  `PostSimulation`, `Heartbeat`, `worldStep`, `ProcessPackets`, `stepAnimation` and `updateInvalidatedFastClusters`
  (over 4 ms means too many avatar invalidations). Add custom tags with
  `debug.profilebegin("name")`/`debug.profileend()`. **Taking a snapshot stalls the frame and pauses replication**
  [Community].
- **Script Profiler** (Studio, client or server) shows `<native>` on functions that run as native code.
- **Luau Heap profiler**; native memory appears as `[native]`.
- **Developer Console** (F9) shows LuaHeap, InstanceCount, PlaceScriptMemory, the Network tab and Memory by tag.
  A steadily rising LuaHeap or InstanceCount means a leak. Servers are the usual culprit because they run for days.
- Render stats: Shift+F2.

### 3.3 Native code generation [Docs]

- Turn it on with `--!native` (whole script) or `@native` (one function).
- It **runs on servers and on Android clients only**. iOS, PC and console clients interpret.
- Limits: 64K instructions per block, 32K blocks per function, 1 M instructions per script, plus a total native
  memory cap per game. Check against the cap with `debug.dumpcodesize()` in the server command bar.
- It helps with numeric loops, `buffer` and `vector` maths, and functions called every frame. It helps little with
  code that mostly calls engine APIs or runs once.
- Annotate types (`v: Vector3`) to get specialised vector code; a wrong guess adds checks. It **deoptimises** on
  `getfenv`/`setfenv`, wrong argument types and breakpoints. It adds server start-up time and memory.

### 3.4 Parallel Luau [Docs]

- Scripts under different **Actors** can run in parallel. Scripts under the same Actor never do.
- Use `task.desynchronize()`/`task.synchronize()` or `Signal:ConnectParallel`.
- In a parallel phase you can read most of the DataModel, run raycasts and do maths. **Writes need the serial
  phase**, and **`require()` cannot be called while desynchronised**.
- Communicate with `Actor:SendMessage`/`BindToMessageParallel` or `SharedTable`, which has atomic updates.
- Use more Actors than cores; the docs examples use 32–64.

### 3.5 Network budget and streaming

- Roblox publishes no per-client bandwidth cap. The widely quoted "50 KB/s" figure is folklore from around 2019
  [Unverified]. Rules of thumb: send only changes, throttle input-driven remotes, never tween on the server (it
  replicates every frame), and batch into buffers.
- **StreamingEnabled** is on by default for new places.
  - Radii: `StreamingMinRadius` defaults to 64 and `StreamingTargetRadius` to 1024.
  - Recommended settings: `StreamOutBehavior = Opportunistic`, `ModelStreamingBehavior = Improved`,
    `StreamingIntegrityMode = PauseOutsideLoadedArea`.
  - Model modes are `Atomic`, `Persistent` and `PersistentPerPlayer`.
  - Prefetch with `Player:RequestStreamAroundAsync`.
  - Client-side physics runs only in streamed areas. A streamed-out instance is parented to `nil`, not destroyed.
- Keep ReplicatedStorage and ReplicatedFirst lean, because they load before play.

**What this means for Project NET**
- Put `--!native` on the server-hot pure modules (Trajectory sampling, Hitboxes, bot planners, TouchMath). It is free
  on servers and helps Android. Do not expect it to fix iOS or PC client frame time. Check `debug.dumpcodesize()`
  after adding it.
- The 12 bots are a natural fit for Parallel Luau: about 4 Actors, each planning several bots in a parallel phase,
  then applying the results serially. Do this only if MicroProfiler shows bot planning above about 2 ms of server
  Heartbeat.
- A volleyball court is small. Streaming is still useful as memory insurance on 2–4 GB Android devices. Mark the court
  and net `Persistent` or keep them inside `StreamingMinRadius` of every spawn, so the analytic ball never renders
  over missing geometry.

---

## 4. Animation

### 4.1 Animator and AnimationTrack basics

- An Animator lives under a Humanoid, or under an AnimationController for non-Humanoid rigs. Load tracks with
  `Animator:LoadAnimation()`, which works on the client or the server.
- Tracks played on the *owning client's* character Animator replicate to everyone [Unverified, long-standing
  behaviour].
- `Play(fadeTime = 0.1, weight = 1, speed = 1)`; `AdjustWeight(w, fade = 0.1)`; `AdjustSpeed`; `TimePosition`;
  `WeightCurrent`/`WeightTarget`; events `Stopped`, `Ended`, `DidLoop` and `GetMarkerReachedSignal(name)`.
  `KeyframeReached` is deprecated [Docs].
- Priorities (`Enum.AnimationPriority`), lowest to highest: Core, Idle, Movement, Action, Action2, Action3, Action4.
  A higher priority overrides a lower one per joint. Tracks of equal priority blend by weight [Unverified detail, but
  stable for years].
- An Animator warns after 256 loaded tracks [Unverified]. Under Server Authority the cap is **8 actively playing**
  [Staff].
- Animations must be owned by the experience owner (user or group) to play in a live game [Unverified, long-standing].

### 4.2 Procedural joints: Motor6D vs AnimationConstraint (Avatar Joint Upgrade)

Timeline [Docs]:
- AJU went live in 2025.
- **Phase 2 began 27 May 2026**: places with `StarterPlayer.AvatarJointUpgrade = Default` get AJU joints.
- **18 Feb 2027**: forced for all R15 games, and the property is removed (announced 1 Dec 2026).

What changes:
- Engine-generated R15 joints become an **`AnimationConstraint` plus a `BallSocketConstraint`** per joint, with
  `RigidConstraint` where needed. Rigid accessories use `AccessoryRigidConstraint`.
- Existing `Motor6D`s in your own rigs or NPCs are **not** converted. R6 is unaffected.
- `IsA("Motor6D")` no longer finds character joints. Setting `C0`, `C1`, `Part0` or `Part1` on an AnimationConstraint
  **throws**, because the parent-side frame is now `Attachment0`/`Attachment1`.
- `AnimationConstraint.IsKinematic` defaults to `true`, so there is no ragdoll unless you turn it on.
  `BallSocketConstraint` limits are human-like, and IKControl respects them; set `LimitsEnabled = false` to remove
  them.

Recommended procedural pattern:
- Phase 2 post: `joint.Transform = offset * joint.Transform` every **`PreSimulation`**, on the client. Skip the write
  when `animator.EvaluationThrottled` is true.
- 1 Dec 2026 post: shows the same write inside **`BindToSimulation`** at Hz60.
- `Transform` is reset every frame by the animation compositor, so a procedural offset layers on top of playing
  tracks.
- **Never animate `Attachment.CFrame`**; it breaks retargeting and performance.
- Replicate *intent* (aim direction and similar) through an attribute or an UnreliableRemoteEvent and compute the pose
  locally.
- Community reports: `Transform` writes conflict with IKControl, because IK solves before the write; and `Transform`
  is not applied when `UseFixedSimulation` is on [Community].

### 4.3 IKControl

`IKControl` types are Transform, Position, Rotation and LookAt. It solves a chain `ChainRoot → EndEffector` toward a
`Target`, with optional `Pole`, plus `Weight`, `SmoothTime`, `Priority`, `Offset` and `EndEffectorOffset`. Parent it
under the Humanoid or AnimationController. Its members have Simulation Access [Docs]. Use it for arm reach toward the
ball and for head look-at, and blend with `Weight`.

### 4.4 Animation Graphs: full release, July 2026

- A visual node graph (`AnimationGraphDefinition`) built in Studio (Avatar tab → Graph Editor) and published as an
  asset. Play it through an ordinary `LoadAnimation` track.
- Nodes include Clip, Add (additive), Select, Priority Select, Sequence and Random Sequence. Drive it from Luau with
  **`AnimationTrack:SetParameter(name, value)`**; the last value set in a frame wins.
- Markers bubble up and are caught with `GetMarkerReachedSignal`. Graphs replicate automatically, and parameters reach
  other clients after a small delay.
- Server Authority mode is supported: the server simulates and the owner predicts. The Client Beta did not support
  graphs.
- **State Machine nodes and Luau Expressions** are in Studio Beta. RDC26 lists them for mid 2027. Do not ship state
  machines live yet [Community].

**What this means for Project NET**
- `BodyAnimator` already supports both joint classes, reads `Attachment0` for AnimationConstraints and writes
  `Transform` in `PreSimulation`. That matches Roblox's own recommendation. Before 18 Feb 2027:
  1. Grep `src/` for `IsA("Motor6D")`, `.C0`, `.C1` and `Part0`/`Part1` writes on character joints.
  2. Run a playtest with `StarterPlayer.AvatarJointUpgrade` at Default (AJU on).
  3. Confirm bots' rigs, which are not engine-generated, are handled whichever joint type they carry.
  4. Check `ReplayController`.
- Keep the procedural (sheet/PoseMath) approach. Animation Graphs are a possible later replacement for authored
  locomotion blending, not for spike/dig poses that depend on the ball.
- If we ever adopt Server Authority, the 8-active-track cap and the ban on cached tracks would apply to every
  character. Count our concurrent tracks first.

---

## 5. Input across devices

### 5.1 APIs

- **UserInputService (UIS)** and **ContextActionService (CAS)**: still supported and **not deprecated** [Docs].
  CAS `BindAction` with `createTouchButton` is the old way to get mobile buttons.
- **`UserInputService.PreferredInput`** has the values Touch, KeyboardAndMouse and Gamepad. It is the recommended way
  to adapt UI, and you can listen for changes to it. `TouchEnabled` is true on touch laptops, so it is *not* a mobile
  test [Docs].
- **Input Action System (IAS)**: **full release 11 Jun 2026** [Docs].
  - Classes: `InputContext` (with `Priority`, `Sink` and `Enabled`), `InputAction` and `InputBinding`.
  - Action types: Bool, Direction1D, Direction2D, Direction3D and ViewportPosition.
  - Events: `Pressed`/`Released` (Bool only) and `StateChanged`. `InputAction.PreferredBinding` reports the binding
    for the current device.
  - Bindings: `KeyCode` for keyboard and gamepad; `UIButton` for an on-screen touch button; `PressedThreshold` for
    analog triggers; `PrimaryModifier`.
  - Touch keycodes (June 2026): `TouchPosition`, `TouchPinch` and `TouchDelta`, plus a `UIModifier` property.
  - Tooling: the Input Action Manager (Studio Beta, can be published) and `InputActionLabel` (beta).
  - Reserved inputs you cannot override: Esc, F9, F11, F12, PrintScreen and the gamepad Start button.
  - Rollout of `Workspace.PlayerScriptsUseInputActionSystem`: opt-in now → **default Enabled, early 2027** →
    property removed and old PlayerModule gone, **mid 2027** [Moving].
- Mobile: most Roblox sessions are on mobile.
  - Orientation defaults to landscape (`StarterGui.ScreenOrientation`).
  - `HapticEffect` instances provide haptics.
  - Gamepad reserved functions: Select toggles UI selection mode, R2 activates UI, and the right stick scrolls UI.
- VR: supported through `VRService`, with no special guidance in the docs. Out of scope for us.

### 5.2 Camera for a sports game (recommendations)

- Use a custom `Scriptable` camera driven from `RunService:BindToRenderStep(name, Enum.RenderPriority.Camera.Value
  + 1, fn)`, or from `PreRender`. Update `Camera.Focus` every frame: the docs say "you should update this property
  every frame" for a scriptable camera, because detail and LOD depend on it.
- Default FOV is 70; the range is 1–120 [Docs]. Changing FOV with charge gives a sense of speed. Respect
  `GuiService.ReducedMotionEnabled` by disabling shake and FOV punches.
- A volleyball camera should keep both the ball's *predicted landing point* and the player in frame. Use a critically
  damped spring (or `TweenService:SmoothDamp`) on yaw and pitch. Avoid lerps tied to frame rate.
- An orthographic camera is a Studio beta and cannot be used in published games yet [Docs].

**What this means for Project NET**
- `InputController` (CAS sink + UIS) is fine until mid 2027. Plan a ticket to move actions to IAS contexts, such as
  `Court` and `Menu`. It gives gamepad, touch and keyboard bindings, `PreferredBinding` labels and remapping almost for
  free. It is also a prerequisite if Server Authority is ever adopted.
- Use `PreferredInput`, not `TouchEnabled`, to decide whether to show touch buttons and button-glyph prompts.

---

## 6. UI

### 6.1 Scaling and safe areas

- Size with **Scale**, then clamp with `UIAspectRatioConstraint` (default ratio 1; it overrides layouts) and
  `UISizeConstraint`. `UIScale` multiplies a subtree (including UIStroke and UICorner) and is good for "zoom" and
  hover tweens. Keep `UITextSizeConstraint.MinTextSize` at **9 or more** [Docs].
- `ScreenGui.ScreenInsets` [Docs]:

  | Value | Use |
  |---|---|
  | `CoreUISafeInsets` (default) | Avoids the top bar and notches. Use it for interactive UI. |
  | `DeviceSafeInsets` | Avoids notches only. |
  | `TopbarSafeInsets` | Fits content in line with the top bar. |
  | `None` | Backgrounds only. |

- `GuiService:GetGuiInset()` and `GuiService.TopbarInset` give the reserved top-bar area. Since the 2023 top-bar
  redesign it is about 58 px tall [Unverified]. Read it at runtime; never hard-code it.
- `ResetOnSpawn` defaults to `true`; set it `false` on HUD ScreenGuis. Rotated-element clipping
  (`ClipsDescendantsSupportsRotation`) became the default in August 2026.

### 6.2 Accessibility [Docs]

- `GuiService.PreferredTextSize`: Medium (default), Large, Larger or Largest. Honour it, within
  `UITextSizeConstraint` bounds.
- `GuiService.PreferredTransparency`: 0–1. Multiply your background transparency by it.
- `GuiService.ReducedMotionEnabled`: snap or fade instead of moving.
- More than 5% of people have some colour blindness. Pair colour with shape or icon, for example team colours plus
  pattern or letter.

### 6.3 Localisation [Docs]

- Automatic translation is on for every game. Players see names, descriptions and in-game text translated. Text is
  captured automatically, and manual entries in the localisation table always win. Set `AutoLocalize = false` on names
  and numbers. A game has one source language.
- For scripted strings, use `LocalizationService:GetTranslatorForPlayerAsync(player)` and
  `translator:FormatByKey(key, args)` with entries in the cloud table [Unverified signatures; stable API].
- Image translation is in beta for 7 languages.

**What this means for Project NET**
- HUD (stamina, charge, score): `ScreenInsets = CoreUISafeInsets`, `ResetOnSpawn = false`, and every number from
  `Config`. Put the charge meter where a thumb cannot cover it on phones, and test in the Studio device emulator at
  16:9, 19.5:9 and 4:3 (iPad).
- Give score text a contrast plate, and do not tell teams apart by colour alone.

---

## 7. Publishing and policy

### 7.1 What publishing does [Docs]

- **File → Publish** uploads the place as a new version and gives a new game its UniverseId. A new game is private:
  only you and editors can see it.
- **Live servers keep running the old version.** Use Creator Hub → Configurations → Server management →
  **Restart Servers**. Choose "only outdated" and optionally delay by 1–60 minutes ("bleed-off").
  `DataModel.ServerRestartScheduled` fires with `restartTime` and `source`. Open Cloud Observability (beta) can
  forecast and launch restarts and fetch server and client logs.
- One game (universe) has many places, and the start place is the join target. Add a place with "Publish As → Add as
  new place". The place file limit is **100 MB**.
- **Release gating (2026):**
  - Up to 5 new releases per day.
  - Account at least 2 days old.
  - Publishing fee of **1,000 Robux**, refundable once the game reaches 25 highly engaged players over 60 days without
    moderation. Two consecutive months of Plus or Premium substitutes for the fee.
  - Optional expedited review for 50,000 Robux (48 h).
  - Early testers: up to 10. RDC26 adds "invite up to 10 age-checked friends before publishing" (late 2026).
- **Experience Betas**: a separate opt-in test build for live games (DevForum, 2025). The thread was unreachable
  during this pass, so details are not verified [Unverified].
- **Open Cloud place upload**: `PATCH https://apis.roblox.com/assets/v1/assets/{placeId}`.
  - `published=false` saves a version and needs `universe-places:write`.
  - `published=true` needs **`universe:publish`**, and a group-owned key cannot be given it.
  - Places containing EditableImage, EditableMesh, PartOperation, SurfaceAppearance or BaseWrap cannot be uploaded
    this way.

### 7.2 Maturity, age checks and audiences [Docs, Moving]

- The **Maturity & Compliance Questionnaire** is in Creator Hub → Configure → Questionnaire. An unrated game is
  restricted for everyone. Labels are Minimal, Mild, Moderate and Restricted (18+, ID-verified players only).
- Audience tiers: **Roblox Kids** (5–8; Minimal or Mild), **Roblox Select** (9–15; up to Moderate), and **Roblox**
  (age-checked 16+).
- A new game is shown only to age-checked 16+ players until it passes evaluation. Requirements:
  - creator age-checked and verified (government ID if 18+);
  - 2SV;
  - a fee or Plus/Premium;
  - a highly-engaged-player (HEP) threshold. The docs say 250 unique plays in 60 days. RDC26 says it drops to 100
    from Nov 2026. The July recap set the maintenance threshold at 25. **Check Creator Hub → Audience Reach.**
- RDC26: a single age question replaces the full questionnaire for reaching 16+ players, except for restricted content
  (no date given).

### 7.3 Private servers [Docs]

- The game must be public. Enable them under Audience → Advanced Settings; they can be free or charge monthly Robux.
  Changing the price cancels all subscriptions.
- They cannot be combined with paid access.
- Roblox Plus members get paid private servers free, and the creator earns up to 100 Robux per subscriber per month.
  From 24 Sep 2026 Plus members get one free server per game.
- `MarketplaceService:PromptVIPServerPurchase` prompts in-game. Players under 13 may be blocked by parental controls.

### 7.4 Team Create and Rojo [Docs]

- Roblox's guidance is that Rojo is community-maintained and can break. It names two modes:
  - **partially managed**: code in Git, places and assets in the cloud with Team Create. Recommended for most teams.
  - **fully managed**: everything in Git, with CI building and publishing.
- Pin tools in `rokit.toml`. Use `servePlaceIds` to stop syncing into the wrong place. Set
  `$ignoreUnknownInstances` on shared services so Rojo does not delete what artists build.
- **Studio Script Sync** (beta) is Roblox's own two-way file sync. It works with Team Create, which Rojo does not
  [Docs]. Roblox says it has no plans to replace Rojo.
- **Branch and Merge** (place branches with property- and line-level merges) is coming in early 2027 (RDC26).

**What this means for Project NET**
- Complete the questionnaire (likely Minimal: sports, no violence) **before** any public playtest. Expect reach only
  to age-checked 16+ players at first. Getting the game to younger players means meeting the Kids/Select requirements
  above, which is the human's call. Add this to `coord/HUMAN.md` when we near a public test.
- CI must never hold `universe:publish`. The current engine-test design (Saved version + `universe-places:write`) is
  exactly right and keeps "never publish" structurally enforced.
- After a human publish, use "Restart only outdated servers" so live recordings never mix versions mid-match. Tag
  recordings with `game.PlaceVersion`.

---

## 8. Analytics

- **AnalyticsService** methods [Docs]:
  - `LogOnboardingFunnelStepEvent(player, step, stepName, customFields?)`
  - `LogFunnelStepEvent(player, funnelName, funnelSessionId, step?, stepName, customFields?)`
  - `LogEconomyEvent(player, flowType, currencyType, amount, endingBalance, transactionType, itemSku,
    customFields?)`
  - `LogProgressionStartEvent`/`CompleteEvent`/`FailEvent(player, pathName, level, levelName, customFields?)`
  - `LogCustomEvent(player, eventName, value?, customFields?)`
  - `LogJourneyEvent(player, journeyName, nodeName, journeySessionId, customFields?)`
  - `GetPlayerSegmentsAsync(player)` (server only)

  `FireEvent`, `FireCustomEvent` and the other `Fire*` methods are deprecated.
- Limits [Docs]:

  | Limit | Value |
  |---|---|
  | Request rate | **120 + 20 × CCU** per minute |
  | Funnels | 10 per game, 100 steps each |
  | Custom event names | 100 |
  | Custom fields | 3 (`CustomField01`–`03`), string values; 8,000 unique combinations, then the rest become "Other" |
  | Economy | 10 resource types; 20 transaction types and 100 SKUs before "Other" |

  Limits reset daily. Data stays visible for 90 days after the last event.
- Dashboards (Creator Hub → Analytics): Economy, Funnel, Journey, Custom, Retention/Engagement, and Performance (now
  with the client CPU breakdown). Charts take about **24 h**; "View Events" is near real time.
- RDC26 announced an **Observability Platform** (client session tracing and logs) for late 2026.

**What this means for Project NET**
- Use `LogOnboardingFunnelStepEvent` for the tutorial and `LogFunnelStepEvent` for match flow
  (Lobby → TeamSelect → first serve → first rally → MatchEnd). Use `LogCustomEvent` for gameplay signals such as rally
  length, touch accuracy and bot-fill ratio. Put the custom fields to work on `bots`, `platform` and `ping-bucket`, and
  keep the combinations under 8,000.
- Analytics complements our DataStore recordings; it does not replace them. Recordings stay the source for physics
  and feel debugging.

---

## 9. Testing and tooling

### 9.1 Open Cloud Luau Execution (beta) [Docs]

- Create a task with `POST /cloud/v2/universes/{u}/places/{p}[/versions/{v}]/luau-execution-session-tasks`. Poll
  `.../tasks/{id}` (QUEUED, PROCESSING, then COMPLETE, FAILED or CANCELLED). Fetch logs from `.../logs` with
  `view=FLAT|STRUCTURED`. Binary inputs go up through `.../luau-execution-session-task-binary-inputs`.
- Scopes: `universe.place.luau-execution-session:write` and `:read`.
- Limits:

  | Limit | Value |
  |---|---|
  | Script size | 4 MB |
  | Timeout | 5 min (default and maximum) |
  | Concurrency | **10 incomplete tasks per place** (HTTP 429 beyond that) |
  | Return value | 4 MB JSON |
  | Logs | 450 KB kept; task info and logs retained 24 h |
  | Binary input | 100 MiB, valid 15 min |
  | Binary output | 256 MiB |
  | Rate limits (per key owner) | create **5/min**, binary input 5/min, get 200/min, logs 45/min |

- Environment: full DataModel and engine API access at GameScript level. DataStores and HttpService are reachable,
  so live data can be touched; use a separate test universe. **No physics stepping. Server and local scripts do not
  run automatically**; `require` your modules and drive them yourself. DataModel changes are discarded;
  `SavePlaceAsync` is the exception.
- A community GitHub Action exists (`thegamerbay/roblox-luau-execution-action`). We already have our own
  (`tools/engine_cloud`).

### 9.2 Studio automation

- **Studio MCP server** (built in: Assistant → … → Manage MCP Servers) [Docs]. Tools:
  - scripts: `script_read`, `multi_edit`, `script_search`, `script_grep`;
  - instances: `search_game_tree`, `inspect_instance`;
  - code: `execute_luau` (Edit, Client or Server);
  - playtest: `start_stop_play`, `get_console_output`, `screen_capture`, plus video recording during a playtest;
  - input: `character_navigation`, `user_keyboard_input`, `user_mouse_input`;
  - place: `save_place` (never publishes);
  - several Studios: `list_roblox_studios` + `studio_id`;
  - also asset generation and `submit_feedback`, which the agent may send unprompted.

  Playtests can cross teleports. `save_place` needs the place to have been saved once by hand.
- **Studio CLI** [Docs; docs went live July 2026]:
  `RobloxStudio --task RunScript --localPlaceFile x.rbxl | --placeId/--universeId --runScriptFile s.luau
  --outputFile out.log --quitAfterExecution`. It runs at command-bar permission level after the place loads.
  Windows and Mac only. Headless operation and exit codes are not documented.
- `--api`, `--fullApi` and `--apiV2` dump the engine API JSON, which helps keep luau-lsp definitions current.

### 9.3 Test frameworks and toolchain

| Tool | Current | Notes |
|---|---|---|
| **Lune** | 0.11.x (we pin 0.11.1; the Roblox docs example uses 0.10.4) | Standalone Luau runtime with `@lune/roblox` for reading and writing place files. It has no engine simulation. |
| **Jest Lua** (`jsdotlua/jest-lua`) | 3.10.x via Wally | Port of Jest 27; used by Roblox internally. **Needs the Roblox engine**, so it does not run in Lune. Pair it with Luau Execution or Studio RunScript. |
| **Rojo** | **7.7.1** (2 Oct 2026); 7.7.0 on 2 Jul 2026 | 7.7: WebSockets + MessagePack sync, **`rojo syncback`** (place → files, one-shot, configured by `syncbackRules`; *not* live two-way sync), `.jsonc`, inf/nan, Host/Origin checks on `rojo serve`. |
| **Rokit** | 1.x | The toolchain manager Roblox recommends; `rokit.toml` plus `rokit install`. |
| **Wally / pesde** | Wally 0.3.2 in the docs example | pesde is the newer alternative and supports Lune [Unverified status]. |
| **Luau type solver** | New solver became default in **nocheck/nonstrict** on 20 Nov 2025 | `--!strict` scripts stay on the **old** solver unless `Workspace.UseNewLuauTypeSolver = Enabled`. The old solver is available "through 2026". |

**What this means for Project NET**
- Our three test levels fit the platform well:
  1. Lune for pure logic.
  2. Luau Execution for engine-level scenarios on a Saved version. Remember there is no physics and no
     auto-run scripts, so scenarios must drive services by hand.
  3. Studio MCP for playtests and input.

  Watch the 5 creates/min limit; that is why `EngineCloud.createAt` staggers them.
- Consider a Studio CLI `RunScript` smoke job on a self-hosted Windows runner, *only* if MCP availability becomes the
  bottleneck. It is not needed now.
- When the old type solver is retired (after 2026), `--!strict` code will meet the new solver. Run `luau-lsp` with the
  new solver in a CI matrix leg early, so we see breakage before Roblox forces it.

---

## 10. Quick reference: Workspace and StarterPlayer rollout properties (Dec 2026)

| Property | Type | State today | Next step |
|---|---|---|---|
| `Workspace.UseFixedSimulation` | RolloutState | Opt-in (Default = off) | Opt-out (default on), date TBA → forced |
| `Workspace.AuthorityMode` | AuthorityMode | Optional (Server = Server Authority) | No forced change announced |
| `Workspace.NextGenerationReplication` | RolloutState | Opt-in; required by Server Authority | n/a |
| `Workspace.ImprovedPhysicsReplication` | RolloutState | Rolling out since Jun 2026 | "Disabled" escape hatch to be removed |
| `Workspace.PlayerScriptsUseInputActionSystem` | RolloutState | Opt-in | Default on early 2027 → removed mid 2027 |
| `StarterPlayer.AvatarJointUpgrade` | Default/Disabled | Phase 2 (Default = AJU on) | **Removed 18 Feb 2027; AJU forced for R15** |
| `Workspace.UseNewLuauTypeSolver` | RolloutState | Default: new solver for non-strict scripts only | Old solver "through 2026" |
| `Workspace.SignalBehavior` | SignalBehavior | Deferred is default for new places [Unverified] | n/a |
| `StarterGui.ClipsDescendantsSupportsRotation` | RolloutState | Default since Aug 2026 | Property removed Nov 2026 |

---

## Sources

Official docs (create.roblox.com):
- Remote events and callbacks: https://create.roblox.com/docs/scripting/events/remote
- UnreliableRemoteEvent: https://create.roblox.com/docs/reference/engine/classes/UnreliableRemoteEvent
- RemoteEvent: https://create.roblox.com/docs/reference/engine/classes/RemoteEvent
- Server authority model: https://create.roblox.com/docs/projects/server-authority
- Server authority techniques: https://create.roblox.com/docs/projects/server-authority/techniques
- RunService reference (creator-docs YAML): https://github.com/Roblox/creator-docs/blob/main/content/en-us/reference/engine/classes/RunService.yaml
- Workspace reference: https://create.roblox.com/docs/reference/engine/classes/Workspace
- Data store limits: https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits.md
- Data store versioning, listing and caching: https://create.roblox.com/docs/cloud-services/data-stores/versioning-listing-and-caching
- Open Cloud data stores guide: https://create.roblox.com/docs/en-us/cloud/guides/data-stores.md
- Open Cloud data store throttling (v1): https://create.roblox.com/docs/cloud/guides/data-stores/throttling
- Memory stores: https://create.roblox.com/docs/cloud-services/memory-stores
- Matchmaking: https://create.roblox.com/docs/matchmaking.md
- Teleport: https://create.roblox.com/docs/projects/teleport
- Teleport to private servers: https://create.roblox.com/docs/projects/teleport-private-servers.md
- Native code generation: https://create.roblox.com/docs/luau/native-code-gen
- Parallel Luau: https://create.roblox.com/docs/scripting/multithreading
- Improve performance: https://create.roblox.com/docs/performance-optimization/improve
- Design for performance: https://create.roblox.com/docs/performance-optimization/design.md
- Test on hardware: https://create.roblox.com/docs/performance-optimization/test-on-hardware
- Instance streaming: https://create.roblox.com/docs/workspace/streaming
- Using animations: https://create.roblox.com/docs/animation/using
- AnimationTrack: https://create.roblox.com/docs/reference/engine/classes/AnimationTrack
- IKControl: https://create.roblox.com/docs/reference/engine/classes/IKControl
- Animation Graph Editor: https://create.roblox.com/docs/animation/graph-editor.md
- Input overview: https://create.roblox.com/docs/input.md
- Input Action System: https://create.roblox.com/docs/input/input-action-system
- Mobile input: https://create.roblox.com/docs/input/mobile.md
- Camera: https://create.roblox.com/docs/workspace/camera
- Size modifiers (UIScale and constraints): https://create.roblox.com/docs/ui/size-modifiers
- On-screen containers (ScreenInsets): https://create.roblox.com/docs/ui/on-screen-containers.md
- Accessibility: https://create.roblox.com/docs/production/publishing/accessibility.md
- Localization: https://create.roblox.com/docs/production/localization
- Analytics event types: https://create.roblox.com/docs/production/analytics/event-types.md
- Analytics custom fields: https://create.roblox.com/docs/production/analytics/custom-fields.md
- AnalyticsService: https://create.roblox.com/docs/reference/engine/classes/AnalyticsService.md
- Publish games and places: https://create.roblox.com/docs/production/publishing/publish-experiences-and-places
- Release game updates (server restarts): https://create.roblox.com/docs/en-us/projects/update-experiences
- Place publishing (Open Cloud): https://create.roblox.com/docs/cloud/guides/usage-place-publishing.md
- Open Cloud observability: https://create.roblox.com/docs/cloud/reference/features/observability
- Private servers: https://create.roblox.com/docs/production/monetization/private-servers.md
- Content maturity (creator-docs): https://github.com/Roblox/creator-docs/blob/main/content/en-us/production/promotion/content-maturity.md
- Roblox Kids and Select (creator-docs): https://github.com/Roblox/creator-docs/blob/main/content/en-us/production/publishing/kids-and-select.md
- Rojo (Roblox docs): https://create.roblox.com/docs/projects/rojo
- Luau Execution (Open Cloud): https://create.roblox.com/docs/cloud/reference/features/luau-execution.md
- Studio MCP server: https://create.roblox.com/docs/studio/mcp.md
- Studio command-line interface: https://create.roblox.com/docs/studio/command-line-interface.md

DevForum announcements and threads:
- [Full Release] Server Authority (10 Jul 2026): https://devforum.roblox.com/t/full-release-ship-fair-and-competitive-games-with-server-authority/4727993
- [Client Beta] Server Authority (30 Apr 2026): https://devforum.roblox.com/t/client-beta-publish-test-your-server-authoritative-experiences/4606949
- [Full Release] BindToSimulation and UseFixedSimulation rollout (29 Apr 2026): https://devforum.roblox.com/t/full-release-bindtosimulation-rolling-out-usefixedsimulation/4605516
- Upcoming improvements to physics replication (Jun 2026): https://devforum.roblox.com/t/upcoming-improvements-to-physics-replication/4675512
- Introducing UnreliableRemoteEvents (+ Mar 2025 update to 1,000 B): https://devforum.roblox.com/t/introducing-unreliableremoteevents/2724155
- UnreliableRemoteEvent rate thread: https://devforum.roblox.com/t/unreliableremoteevent-documentation-doesn%E2%80%99t-mention-any-limit-to-packets-per-second/3959995
- UnreliableRemoteEvent size measurements: https://devforum.roblox.com/t/what-are-real-limits-of-data-being-sent-when-using-unreliableremoteevent/3038324
- RakNet FireServer byte analysis: https://devforum.roblox.com/t/raknet-remoteevent-fireserver-byte-length-analysis/3363799
- Unifying Data Stores limits (Jul 2026): https://devforum.roblox.com/t/unifying-data-stores-open-cloud-and-game-apis-and-increasing-storage-limits/4739240
- Weekly Recap 13–17 Jul 2026: https://devforum.roblox.com/t/weekly-recap-july-13-%E2%80%93-17-animation-graphs-go-live-5%C3%97-more-data-store-storage/4743286
- [Action Required] Avatar Joint Upgrade on February 18 (1 Dec 2026): https://devforum.roblox.com/t/action-required-avatar-joint-upgrade-on-february-18/5011479
- AJU Phase 2 rollout (27 May 2026): https://devforum.roblox.com/t/avatar-joint-upgrade-aju-phase-2-rollout-updated-migration-recommendations/4656414
- [Full Release] Animation Graphs: https://devforum.roblox.com/t/full-release-animation-graphs-create-complex-character-motion-visually/4739840
- [Full Release] Input Action System (11 Jun 2026): https://devforum.roblox.com/t/full-release-input-action-system-ias-newly-converted-player-scripts/4678416
- RDC26 announcements: https://devforum.roblox.com/t/rdc26-what-we-announced/4865880
- [Beta] Open Cloud Engine API for Executing Luau: https://devforum.roblox.com/t/beta-open-cloud-engine-api-for-executing-luau/3172185
- General release of the new Luau type solver (20 Nov 2025): https://devforum.roblox.com/t/general-release-luau%E2%80%99s-new-type-solver/4084991
- Studio Script Sync: https://devforum.roblox.com/t/early-preview-studio-script-sync/3257548
- Experience Betas (not readable during this pass): https://devforum.roblox.com/t/a-new-way-to-test-before-launch-experience-betas/4144485
- Roblox newsroom, Server Authority (9 Jul 2026): https://about.roblox.com/newsroom/2026/07/creating-responsive-cheat-resistant-games-roblox-server-authority

Tools:
- Rojo releases: https://github.com/rojo-rbx/rojo/releases
- Rojo 7.7.0 notes: https://newreleases.io/project/github/rojo-rbx/rojo/release/v7.7.0
- Rokit: https://github.com/rojo-rbx/rokit
- Lune: https://docs.rs/crate/lune/latest
- Jest Lua: https://github.com/jsdotlua/jest-lua
- ProfileStore API: https://madstudioroblox.github.io/ProfileStore/api
- Luau Execution GitHub Action (community): https://devops-actions.github.io/github-actions-marketplace-news/blog/2026/03/13/roblox-luau-execution-via-open-cloud
