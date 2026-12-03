# Native Reverse Animation Playback - Technical Plan

Status: **Proposal for a separate implementation PR**

This document defines a bounded plan for adding native reverse playback to the
skeletal, facial, and articulated animation runtimes. It is a design proposal,
not an API contract and not an implementation checklist for the current PR.

The main future consumer is the Interaction Animation Runtime, which currently
plays every interaction forward from time zero. Depending on the decision made
when the feature is needed, the runtime may consume native playback controls or
resolve an interaction to an offline-generated reverse clip. Neither strategy
should simulate reverse playback by repeatedly seeking an object.

## 1. Goals

The implementation PR should:

- play skeletal, facial, and articulated clips in either temporal direction;
- preserve the current forward-playback behavior and asset compatibility;
- use native time advancement rather than per-frame seek calls;
- keep pose evaluation, blending, root motion, CPU/GPU skinning, and facial
  uploads deterministic in both directions;
- expose enough state to let a future interaction runtime start a clip at the
  correct boundary;
- define completion, looping, pause, zero-rate, seek, and direction-switch
  behavior explicitly;
- validate the result through the existing CPU, GPU, backend, Lua, and smoke
  test paths.

## 2. Non-goals

The implementation PR should not:

- change the static/frame animation format or add a second reverse mechanism;
- change mesh asset formats or require re-exporting existing assets;
- modify the Interaction Animation Runtime or its editor to add direction
  fields;
- add arbitrary skeletal layers or replace the current one-base-plus-one-layer
  model;
- move temporal logic into OpenGL ES, DirectX, Metal, or other render backends;
- add facial end callbacks that do not exist today unless that is approved as a
  separate API decision;
- emulate reverse playback with a `seek` call on every frame.

## 3. Current state audit

### 3.1 Static/frame animations already support decreasing playback

The frame animation state machine already contains `DECREASING` and
`DECREASING_LOOP` modes. Restart selects the final frame for decreasing modes,
and the animation update code decrements, wraps, or finishes according to the
mode. The Lua constants are documented in `docs/lua-api.md`.

No new static animation API or asset work is required for this proposal. The
implementation PR should add regression coverage so the new native time model
does not accidentally change this existing behavior.

### 3.2 Skeletal playback is forward-only at the temporal layer

The canonical skeletal player stores one base clip and one optional transient
layer. It currently stores a nonnegative per-instance playback speed, advances
time with a positive delta, detects non-looping completion at the clip
duration, and treats time decreasing as a loop-wrap signal. Root-motion
history and skeletal layer fades also assume forward progression.

The relevant implementation is split between:

- `include/core_mbm/mesh-manager.h` and `include/render/mesh.h` for the public
  playback API;
- `src/core_mbm/private/mesh-manager-impl.h` for player state;
- `src/core_mbm/private/skeletal-animation-foundation.*` for sampling and time
  advancement;
- `src/core_mbm/mesh-manager.cpp` for runtime updates, callbacks, fades, and
  root motion;
- `src/lua-wrap/render-table/mesh-lua.cpp` for Lua exposure.

### 3.3 Facial playback is forward-only at the temporal layer

Facial clips have one active clip time and a per-instance nonnegative clip
speed. Sampling rejects negative time, and update logic adds positive time,
wraps loops, and clamps non-looping clips at their duration. Facial playback
does not currently expose an end callback through the mesh animation callback
contract.

The implementation is split between `src/core_mbm/private/facial-animation.*`,
`src/core_mbm/private/facial-render-state.h`, `src/core_mbm/mesh-manager.cpp`,
and the mesh/Lua wrappers.

### 3.4 Articulated playback has multiple independent active clips

An articulated mesh can have several active clips. Each active clip stores its
own time, pause state, blend state, and ended state. Authored clip speed is
currently clamped to zero when negative, and runtime advancement only accepts
positive frame deltas. Multiple active clips and their priority/composition
rules must remain unchanged.

Because there can be several active clips, articulated playback needs a
per-active-clip rate or direction rather than a single mesh-wide setting. The
existing name-based API is the likely compatibility surface unless a stable
clip handle is introduced separately.

### 3.5 Rendering backends should remain consumers of final pose data

The temporal changes belong in the core animation update and sampling code.
OpenGL ES, DirectX 9, DirectX 11, Metal, CPU skinning, GPU LBS/DQS, and facial
GPU upload paths consume the resulting palettes, transforms, and morph weights.
They should not implement independent reverse-time logic.

### 3.6 Alternative: offline-generated reverse clips

For the limited cases currently expected, a simpler solution may be preferable:
the skeletal or articulated editor can create a derived reverse clip from the
selected clip and save both clips in the `.msh`. The Interaction Animation
Runtime then receives a direction/reverse attribute and plays the derived clip
forward through the existing runtime API.

This is not native reverse playback. It is an authoring-time transformation
that turns a reverse request into ordinary forward playback of a different
clip. It has several useful properties:

- no change to the MSH binary layout is required because skeletal and
  articulated clips already use persisted tracks and keys;
- no signed time, reverse completion, reverse loop, or reverse root-motion
  logic is required in the core runtime;
- no render backend changes are required;
- skeletal and articulated composition continues to use the existing playback
  paths;
- only assets that actually need reverse behavior pay the storage and runtime
  memory cost of the additional clip.

The current mesh-debug authoring APIs already expose the operations needed to
read and create skeletal and articulated clips, tracks, and keys. A high-level
editor action should still perform the operation transactionally from the
user's perspective, participate in undo/redo, and be safe to repeat by
regenerating the derived clip.

#### Reverse-clip transformation

For a source clip with duration `D`, each key at time `t` becomes a key at
`D - t`. The resulting keys must be sorted in ascending time while preserving
their transforms. The transformation must also reverse the timing curve for
each segment:

- `EASE_IN` becomes `EASE_OUT`;
- `EASE_OUT` becomes `EASE_IN`;
- symmetric easing modes retain their mode;
- cubic Bezier control points are mirrored so the reversed segment has the
  same timing viewed from the opposite direction.

The generated clip should preserve duration, loop state, track targets,
channel masks, and the authored articulated metadata such as priority, blend
mode, and speed. Its correctness should be tested
with the invariant that sampling the generated clip at `t` produces the same
pose as sampling the source clip at `D - t`.

This operation should be available directly in the skeletal and articulated
editors when the corresponding asset is being authored. There is no requirement
to hide derived clips from the editor's animation selectors. Showing them is
useful for inspection, manual playback, comparison, and debugging. A naming
convention such as `Original__reverse` may still be useful for recognizing or
regenerating a pair, but visibility in the normal clip list is intentional.

#### Plugin integration

The interaction event can remain explicit, for example:

```lua
{
    action = "play",
    clipKey = "skeletal:OpenDoor",
    direction = "reverse"
}
```

The plugin resolves the logical clip to the derived clip and calls the normal
forward `play` API. It must retain the resolved physical clip name for later
`stop`, `pause`, `resume`, and `seek` operations. The interaction editor can
also expose the derived clip as an ordinary selectable clip; the `direction`
field is only needed when the project wants to express a logical forward/reverse
pair.

This alternative does not reverse the interaction timeline itself. Event
ordering, conditions, callbacks, and actor restoration remain forward-facing.
It is appropriate for cases such as an `OpenDoor` action followed by a
`CloseDoor`/reverse action, or a known skeletal reaction that must play back
to its starting pose. It is not sufficient when arbitrary runtime direction
switching or full interaction-timeline reversal is required.

Facial clips could use the same offline approach later, while static/frame
animations already have decreasing playback modes and do not need a duplicate
clip for this purpose.

#### Decision rule

Prefer the offline-generated approach when reverse use is rare, known during
authoring, and limited to complete clip traversals. Reconsider native signed
playback when the product requires arbitrary clips to reverse at runtime,
mid-clip direction switches, reverse interaction timelines, or avoiding
duplicated asset data becomes more important than implementation simplicity.

## 4. Recommended temporal model

Use one signed per-instance playback rate:

| Rate | Meaning |
|---:|---|
| `> 0` | advance toward the clip duration |
| `< 0` | advance toward time zero |
| `= 0` | freeze clip time without changing the explicit paused state |

The rate must be finite. Its magnitude controls playback speed and its sign
controls direction. This is preferable to a separate boolean direction flag
because it avoids contradictory states such as `direction = reverse` with a
positive speed, and it maps directly to the time equation:

```text
nextTime = currentTime + rate * frameDelta
```

The implementation must still handle looping, completion, root motion, and
blend progress explicitly; simply allowing a negative value through the
current forward-only code is not sufficient.

### 4.1 Proposed public API shape

Keep the existing skeletal and facial setter names for source compatibility,
but extend their accepted finite range from nonnegative values to signed
values:

- `setSkeletalAnimationPlaybackSpeed(float)` accepts negative values;
- `getSkeletalAnimationPlaybackSpeed()` returns the signed value;
- the equivalent facial playback-speed setter/getter follows the same rule.

The implementation may add explicit `PlaybackRate` aliases if API review finds
that the word `Speed` is too misleading, but aliases should not create two
independent pieces of state.

For articulated playback, add a per-active-clip runtime control, for example:

```text
setArticulatedAnimationPlaybackRate(name, rate)
getArticulatedAnimationPlaybackRate(name)
```

The exact name and return convention must follow the existing mesh and Lua
wrapper conventions. The setter must identify one active clip when duplicate
or restarted names are possible; if name lookup cannot do that reliably, the
implementation should introduce an opaque active-clip handle instead of
silently changing every matching clip.

The play/restart surface must also allow a caller to establish the rate before
the initial sample. A reverse clip started from time zero would finish
immediately, so one of these compatible designs is required:

1. play methods accept an optional signed rate and initialize at the matching
   boundary;
2. the rate is set before play, and play/restart reads it when selecting the
   initial boundary; or
3. a dedicated restart-at-boundary operation is added.

The recommended choice is the smallest API that lets the caller set the rate
before play and makes ordinary play/restart initialize at time zero for a
positive rate and at the clip duration for a negative rate. Existing callers
that never set a negative rate retain their current behavior.

## 5. Time and lifecycle semantics

All three runtime types should use a bounded clip time in `[0, duration]` for
non-looping playback. A shared direction-aware helper should centralize the
following rules where the data model permits it.

### 5.1 Start and restart

- Positive-rate start/restart begins at time zero.
- Negative-rate start/restart begins at the clip duration.
- Zero-rate start/restart selects the boundary implied by the last nonzero
  direction, or uses a documented default if no direction has been selected.
- Starting a clip clears its ended state and completion-notification guard.

The zero-rate default is an API decision that must be settled before coding;
the implementation must not infer it inconsistently between skeletal, facial,
and articulated playback.

### 5.2 Non-looping completion

- Forward playback completes when time reaches the duration.
- Reverse playback completes when time reaches zero.
- Completion is notified once per traversal, using the existing callback policy
  for the relevant animation type.
- A zero rate does not complete a clip.
- Changing direction on a completed clip does not implicitly restart it; an
  explicit play/restart operation clears the ended state. A direction switch on
  an active, non-ended clip continues from its current time.

The current completion booleans are forward-specific. They should become
direction-aware, or be replaced by a traversal/completion state that can
distinguish the lower and upper boundaries.

### 5.3 Looping

Looping must wrap across both boundaries:

- forward crossing of `duration` wraps toward zero;
- reverse crossing of zero wraps toward `duration`;
- looping does not emit the non-looping completion callback;
- a loop seam must not create a false root-motion teleport.

The exact representation of an exact boundary must be shared by sampling,
loop detection, callbacks, and root motion. In particular, the implementation
must decide whether a loop seek to exactly `duration` samples the last key or
normalizes immediately to zero.

### 5.4 Pause, zero rate, and seek

- Explicit pause/resume remains distinct from a zero rate.
- Zero rate freezes clip time and does not change the paused flag.
- Seek clamps or normalizes using the existing type-specific contract, then
  invalidates derived history that assumes continuous playback.
- Direction changes, explicit play/restart, and loop seams invalidate or rebase
  root-motion history as needed.

The implementation should preserve the current distinction between paused
state and a playback speed of zero rather than silently mapping one to the
other.

## 6. Type-specific implementation requirements

### 6.1 Skeletal animation

The skeletal update path should:

- advance base and transient-layer clip times with the signed rate;
- keep the current one-base-plus-one-layer ownership model;
- retain the existing relationship between base and layer playback unless an
  independent layer rate is explicitly approved;
- separate signed clip-time delta from nonnegative fade progress;
- make loop detection direction-aware instead of treating any time decrease as
  a forward loop;
- calculate root-motion deltas in temporal order, including negative motion for
  reverse playback;
- invalidate root-motion history on pause, seek, direction change, direct play,
  stop, and loop wrap where the current contract already requires it;
- preserve CPU/GPU LBS/DQS pose parity.

For the current shared base/layer speed state, a single signed rate is the
lowest-risk v1 design and is sufficient for a future interaction-level
direction. Independent base/layer rates should remain a separate design unless
the consumer requires them.

### 6.2 Facial animation

The facial update and sampling paths should:

- accept negative clip time during runtime normalization or map it through a
  shared direction-aware bounded-time helper;
- interpolate keys in reverse by sampling the same curve at decreasing time;
- wrap reverse loops at zero without changing key interpolation semantics;
- clamp non-looping reverse playback at zero;
- preserve the current one-active-clip model and manual-weight behavior;
- keep facial morph evaluation ordered before canonical skeletal evaluation;
- preserve the current absence of a facial `onEndAnim` callback unless that API
  is separately approved.

### 6.3 Articulated animation

The articulated player should:

- store a signed runtime rate for every active clip;
- preserve the authored clip speed as a nonnegative magnitude or multiplier;
- derive effective rate without reviving the old behavior where negative
  authored speed silently means reverse;
- advance each active clip independently;
- preserve priority, start-order tie breaking, Absolute/Additive composition,
  easing, Bezier interpolation, and quaternion interpolation;
- keep blend progress separate from signed clip time;
- make pause, disable, seek, and completion state local to the active clip.

The recommended compatibility rule is that authored negative speed remains
treated as zero, while the new runtime rate supplies direction. This avoids
changing the interpretation of existing assets. The exact behavior of an
authored zero speed combined with a negative runtime multiplier is an open
decision and must be specified before implementation.

## 7. Interaction Animation Runtime boundary

The current Interaction Animation Runtime remains forward-only in this PR. Its
documentation correctly states that reverse playback is unsupported today.

After native playback is available, a follow-up runtime change can:

- add a reserved direction or signed-rate field to interaction definitions;
- initialize each event's asset at the correct boundary;
- use native play/rate controls for skeletal, facial, articulated, and existing
  static/frame modes;
- preserve event ordering and conditions while traversing the timeline in the
  selected direction.

That follow-up must also address interaction-level event traversal. Reversing
the asset pose alone is not enough: event boundaries, conditions, callbacks,
stop, restart, and actor restoration need direction-aware rules of their own.

## 8. Implementation stages for the separate PR

### Stage 1 - Core temporal helpers and state

- Define signed-rate validation and boundary conventions.
- Extend private skeletal, facial, and articulated state without exposing
  implementation containers through public headers.
- Add direction-aware advancement, wrap, clamp, and completion helpers.
- Keep asset formats unchanged.

### Stage 2 - Skeletal runtime

- Update base/layer advancement and sampling.
- Separate clip delta, fade progress, and root-motion delta.
- Rework completion and loop-wrap detection.
- Add CPU and GPU pose-parity coverage.

### Stage 3 - Facial runtime

- Update facial normalization, key sampling, loop wrapping, and completion
  state.
- Verify facial-plus-skeletal composition in both directions.

### Stage 4 - Articulated runtime

- Add per-active-clip runtime rate storage and controls.
- Preserve multiple active clips and composition semantics.
- Verify reverse blending and independent clip progression.

### Stage 5 - Public and Lua API

- Expose the approved controls through the existing mesh API and Lua wrappers.
- Decide whether explicit `PlaybackRate` aliases are needed.
- Document signed values, boundary behavior, and the articulated clip identity
  model.

### Stage 6 - Regression and backend verification

- Run the existing static/frame animation tests.
- Run the skeletal, facial, articulated, Lua, and render smoke tests.
- Verify the supported backend matrix using the existing backend test targets.
- Update the implementation references and bump the engine version when the
  feature actually ships; this proposal alone does not change the version.

## 9. Test matrix

The implementation PR should include deterministic tests for:

| Area | Required cases |
|---|---|
| Static/frame | existing decreasing and decreasing-loop modes remain unchanged |
| Skeletal | forward/reverse start, seek, pause/resume, zero rate, non-loop end at both boundaries, loop seams, direction switch, callbacks |
| Skeletal layer | base plus transient layer, cross-fade, pause/seek, reverse pose parity, shared-rate behavior |
| Root motion | forward and reverse deltas, loop seam rebasing, seek/direction invalidation |
| Facial | key interpolation, reverse loop, reverse non-loop clamp, manual weights, facial plus skeletal composition |
| Articulated | multiple active clips, independent rates, Absolute/Additive composition, priority, easing, blend, pause, disable, completion |
| Lua | signed setters/getters, invalid non-finite values, articulated clip selection, backwards-compatible positive values |
| Backends | CPU, OpenGL ES, DirectX 9, DirectX 11, Metal where available; final pose data must match the core result |
| Runtime safety | culled-object updates, zero-duration clips, repeated play/restart/stop, destruction and reload |

Tests should use fixtures with visibly different first and last poses. A
palindromic clip can hide boundary and direction errors.

## 10. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Reverse is implemented as negative delta through forward-only code | Centralize signed advancement, wrapping, and completion before wiring each runtime |
| Reverse starts at zero and ends immediately | Make play/restart boundary selection rate-aware |
| Completion fires repeatedly or at the wrong boundary | Track traversal direction and reset notification state on explicit restart |
| Root motion jumps at a reverse loop seam | Rebase history at every discontinuous wrap and direction switch |
| Blend progress becomes negative | Keep blend/fade progress nonnegative and separate from signed clip time |
| Articulated name lookup changes multiple active clips | Define clip identity or introduce an opaque active-clip handle |
| CPU and GPU paths diverge | Keep time and pose evaluation in shared core code; compare final palettes/morph weights |
| Existing assets change meaning | Keep asset formats stable and preserve authored negative articulated speed as zero |
| Future interaction events remain forward-only | Keep interaction runtime out of this PR and define its own timeline traversal follow-up |

## 11. Open decisions before implementation

1. Should the public API keep only the existing `PlaybackSpeed` names with
   signed semantics, or also add `PlaybackRate` aliases?
2. How should zero-rate start/restart choose its initial boundary?
3. Should skeletal base and transient layer share one signed rate in v1, or is
   independent layer direction required immediately?
4. Should articulated runtime control identify clips by name, by most recently
   started instance, or by an opaque active-clip handle?
5. How should an authored articulated speed of zero interact with a negative
   runtime rate?
6. Does an exact loop boundary sample the endpoint key or normalize directly to
   the opposite boundary?
7. Should changing direction on an ended non-looping clip require explicit
   play/restart, or may the setter revive it automatically?
8. Is a facial completion callback intentionally out of scope, as it is today?
9. What direction and event semantics will the follow-up Interaction Animation
   Runtime use for timeline events and conditions?

## 12. Source-of-truth map

- Static/frame animation state machine: `include/core_mbm/shader.h` and
  `src/core_mbm/animation.cpp`
- Skeletal public API and player state: `include/render/mesh.h`,
  `include/core_mbm/mesh-manager.h`, and
  `src/core_mbm/mesh-manager-impl.h`
- Skeletal sampling and advancement:
  `src/core_mbm/private/skeletal-animation-foundation.*`
- Skeletal runtime update and root motion: `src/core_mbm/mesh-manager.cpp`
- Facial data and sampling: `src/core_mbm/private/facial-animation.*` and
  `src/core_mbm/private/facial-render-state.h`
- Articulated state and runtime: `src/core_mbm/mesh-manager-impl.h` and
  `src/core_mbm/mesh-manager.cpp`
- Lua mesh bindings: `src/lua-wrap/render-table/mesh-lua.cpp`
- Skeletal/facial API reference: `docs/realtime-skeletal-animation.md` and
  `docs/lua-api.md`
- Articulated API reference: `docs/articulated-animation.md` and
  `docs/lua-api.md`
- Current interaction direction boundary:
  `docs/interaction-animation-runtime.md`

