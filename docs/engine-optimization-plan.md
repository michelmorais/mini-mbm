# Engine Optimization Investigation Plan

This document is a plan for investigating CPU usage in the current mini-mbm
engine. It does not authorize or implement performance changes. Every
optimization should be preceded by a measurement that identifies the relevant
hot path and followed by a behavior and regression check.

## Current signal

While running `/home/michel/tower-defense` on Linux, CPU usage was noticeably
higher than in the earlier baseline. The game is primarily 2D, does not use
complex shaders or sprite instancing, and can display approximately 100 enemies
at once.

The increase was also observed with a build based on the commit before the weak
Lua-reference correction. It was therefore not attributed to the
`ref_MeAsTable`/callback lifecycle correction. A separate test with asynchronous
loading pumps disabled still showed the increase, so `pumpAsyncLoads()` and
`pumpDeferredAddPathScripts()` are not currently established as the cause.

An older pre-async binary aborted with a glibc allocator assertion. That binary
is not a valid performance baseline because it predates several unrelated engine
changes and the crash indicates memory corruption or an incompatible runtime
state. It must not be used for comparison.

## Current frame pipeline

The main update path in `src/core_mbm/core-manager-common.cpp` currently runs in
this order:

```text
scene/game logic, including Lua onLoop
  -> mesh async completion and deferred path work
  -> physics
  -> audio
  -> PLUGIN::onLoop(delta)
  -> render
```

`PLUGIN::onLoop` is therefore a post-simulation, pre-render phase. This ordering
is part of the current behavior and should not be changed as an unmeasured
optimization. A timing study should first establish which phase consumes the
CPU time.

## Investigation questions

The first pass should answer these questions with measurements:

1. Is the increase CPU-bound, GPU-bound, or caused by frame pacing/vsync?
2. Which phase of `CORE_MANAGER::update()` is responsible?
3. Inside that phase, is the cost proportional to enemies, renderables,
   physics bodies, Lua work, callbacks, or allocations?
4. Is the cost present while the game is idle, during spawning, during combat,
   or only after a scene transition?
5. Does the cost grow over time, indicating retained work, a queue that is not
   drained, or an object-lifecycle problem?

## Baseline protocol

Use the same current engine revision, game revision, build type, display size,
monitor, scene, save state, wave and frame cap for every comparison. Warm up the
game before measuring and record at least 30-60 seconds for each case.

Record:

- process CPU percentage and per-thread CPU time;
- frame time and its distribution, not only average FPS;
- GPU utilization when available;
- number of active meshes/sprites, physics bodies and contacts;
- Lua memory and garbage-collection activity;
- number of active plugins and active objects processed by each plugin;
- whether asynchronous work is actually in flight.

The first profiling pass should use sampling tools such as `perf record` and
`perf report` on Linux. A short, aggregated phase timer in
`CORE_MANAGER::update()` is also useful. It should collect counters or
percentiles and report them at a low cadence; logging every frame would distort
the result.

Suggested comparison matrix:

| Case | Purpose |
|---|---|
| Current game, normal play | Reproduce the reported symptom |
| Same scene with enemy spawning paused | Separate steady-state cost from spawn cost |
| Same enemy count with AI/update disabled | Separate rendering/physics from game logic |
| Same scene with rendering reduced or hidden | Determine whether draw submission is dominant |
| Same scene with physics simulation disabled, only if behavior can be isolated safely | Estimate physics contribution |
| Same engine build with no async jobs in flight | Confirm that async completion is not contributing |
| Current build with optional plugins inactive, one at a time | Attribute plugin overhead without changing unrelated phases |

Feature toggles in this matrix are diagnostic only. They must not become
production changes without confirming that the feature was responsible and that
the comparison preserves the workload being measured.

## Priority hypotheses

### 1. Game-side Lua and per-enemy work

The tower-defense workload can reach roughly 100 enemies without sprite
instancing. The first audit should inspect the game's per-frame loops for:

- repeated table traversal or object discovery;
- per-frame allocations and temporary tables;
- repeated pathfinding, targeting, collision checks or string operations;
- redundant transform, animation or visibility writes;
- Lua callbacks that run once per enemy and then cause additional engine work.

This is a leading hypothesis because the workload scales with the number of
enemies and may be independent of the recent plugin-reference changes.

### 2. Physics and gameplay queries

Measure `updatePhysis()` separately from Lua logic. Count active bodies, contacts,
queries and callbacks. Check whether the game performs repeated raycasts,
overlap tests or body updates that can be cached or reduced without changing
gameplay behavior.

The investigation must distinguish the cost of the physics solver from the cost
of Lua callbacks invoked by physics.

### 3. Render submission and object count

The absence of sprite instancing makes draw-call and renderable traversal cost a
credible hypothesis even for simple 2D shaders. Measure:

- visible renderables by list and type;
- draw calls and texture/material changes, where the backend exposes them;
- time spent preparing render lists and sorting;
- time spent uploading dynamic buffers or changing per-object state.

Do not infer GPU cost from CPU fan noise alone; capture GPU and frame-pacing data
alongside CPU samples.

### 4. Plugin callback work

Every subscribed plugin receives `PLUGIN::onLoop(delta)` every frame. Candidate
areas include:

- `plugins/attachments/attachments-lua.cpp`: active relations are resolved,
  dependency order is rebuilt, and temporary vectors are created. The current
  ordering path contains nested scans and `std::find` calls, making it a
  candidate for measurement when many attachments are active. This is not a
  confirmed problem and may be irrelevant to Tower Defense.
- `plugins/interaction-animation-runtime/interaction-animation-runtime-lua.cpp`:
  active interaction instances update every frame. Measure instance and actor
  counts before considering changes.
- `plugins/box2d` and `plugins/bullet3d`: physics callbacks and wrapper updates
  should be attributed separately from the core physics phase.
- `plugins/imGui`: editor-only work should be excluded from a game runtime
  baseline unless the game actually subscribes to it.
- `plugins/steam`: callback polling and pending-request cleanup should be
  measured only when Steam is active.

The plugin callback order must remain unchanged during the first investigation.

### 5. Async completion and deferred path work

`MESH_MANAGER::pumpAsyncLoads()` and
`util::pumpDeferredAddPathScripts()` are designed to be no-ops when their queues
are empty, but completion work can be expensive when jobs finish. Measure queue
depth, completion count and main-thread completion time rather than assuming
that the presence of the functions creates a steady-state cost.

### 6. Allocation and Lua garbage collection

Use allocation-aware profiling only after phase attribution. Look for short-lived
vectors, tables, strings and callback arguments created in hot loops. The recent
weak-reference work should not be reverted or replaced based on CPU suspicion:
the lifecycle audit found no evidence that it caused the reported increase.
Any allocation optimization must preserve weak callback references and the
intentional strong lifetime of active attachments and interactions.

## Proposed execution phases

### Phase A - Reproduce and instrument

1. Build one named Debug or Release profile from the current revision.
2. Add temporary aggregated phase counters, guarded so normal runs are not
   affected.
3. Capture a fixed Tower Defense scenario and a small synthetic scene with a
   controlled number of renderables.
4. Capture `perf` samples and frame-time data for idle, spawning and combat.

### Phase B - Attribute the dominant phase

Compare logic, async completion, physics, audio, plugins and render preparation.
If the dominant phase is Lua or gameplay, continue in the game repository. If it
is engine/plugin work, add counters at the narrowest relevant boundary before
editing the hot path.

### Phase C - Test one hypothesis at a time

For each candidate, record:

- the measured baseline;
- the smallest proposed change;
- functional behavior that must remain unchanged;
- CPU/frame-time result over the same scenario;
- memory and allocation result, when relevant;
- platform/backend scope.

Do not combine batching, cache changes, callback changes and loop reordering in
one experiment; that would make attribution difficult and could reintroduce the
lifecycle bug that motivated the recent audit.

### Phase D - Regression verification

Before accepting an optimization, verify scene transitions, Lua GC, explicit
mesh destruction, active attachment/interactions, physics callbacks, async load
completion and plugin teardown. Run the relevant engine tests and the fixed game
scenario on the affected backend.

## Candidate optimizations after measurement

These are investigation candidates, not approved changes:

- cache or reuse attachment dependency order while the attachment graph is
  unchanged, instead of rebuilding temporary ordering data every frame;
- reuse per-plugin scratch vectors after measuring allocation and capacity
  churn;
- reduce redundant per-enemy Lua-to-engine property writes through dirty flags
  or change detection;
- reduce repeated physics queries or callback crossings by caching results for a
  frame when the gameplay contract allows it;
- reduce render submissions through batching or instancing only after draw-call
  and backend timings show that submission is the bottleneck;
- skip work for inactive plugins or empty queues, preserving the existing
  lifecycle and callback ordering;
- improve instrumentation and counters so future regressions can be attributed
  without frame-by-frame logging.

## Constraints and success criteria

Any future optimization must preserve:

- the current `logic -> async completion -> physics/audio -> plugins -> render`
  lifecycle unless a separate compatibility decision approves a reorder;
- weak self references for callbacks;
- main-Lua-state ownership for persistent asynchronous plugin state;
- strong lifetime ownership for active attachments and interactions;
- explicit teardown behavior before destroying meshes used by those features;
- behavior across Linux, Windows, macOS, Android and iOS where the changed path
  is shared.

Success is not simply a lower CPU percentage. A change is acceptable only when
the dominant measured cost decreases for the representative workload without
introducing frame-time spikes, memory growth, lifecycle regressions or backend
behavior changes.

## Related references

- [Async loading and threading](async-loading-and-threading.md)
- [Attachments constraints](attachments-constraints.md)
- [Interaction animation runtime](interaction-animation-runtime.md)
- [Lua API reference](lua-api.md)
- [Core PIMPL status](core-pimpl-status.md)
