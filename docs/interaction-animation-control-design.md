# Design: clone-backed interaction animation

**Status:** clone mode is the selected direction for the first implementation plan. The feature is not implemented and its API is not frozen.

## Goal and scope

When enabled, interaction animation should drive temporary visual clones of all mesh actors bound to the interaction. The game and physics may continue working with the original meshes. The plugin keeps the clones as its private render targets, so the scene loop does not need to stop.

The first version focuses on mesh animation and transform isolation. It does not create physics bodies for clones. If the game wants to pause a Box2D body on an original, it does so in its interaction callbacks and decides how to hand the final pose back.

## Current runtime behavior

The current frame order is:

```text
input -> scene logic -> physics and audio -> plugin onLoop -> rendering
```

`CORE_MANAGER::update()` calls the scene logic before `updatePhysis()` and plugin `onLoop()` ([`core-manager-common.cpp`](../src/core_mbm/core-manager-common.cpp), [`plugin-callback.h`](../include/core_mbm/plugin-callback.h)). The interaction plugin currently advances its timeline in `onLoop()` and writes transforms and animation commands to the bound meshes ([`interaction-animation-lua.cpp`](../plugins/interaction-animation/interaction-animation-lua.cpp)).

The existing renderizable clone helper reloads the asset and copies transform and the selected legacy animation index. It does not copy full current skeletal or articulated animation state ([`renderizable-clone.cpp`](../src/render/renderizable-clone.cpp)). The clone feature therefore needs an Engine operation that copies runtime animation state without stopping or changing the source mesh.

## Chosen interaction flow

`instance:useClones()` is called from `onStart`. In the current runtime, `resetInstance()` runs before `onStart`: it applies initial transforms, starts base clips and processes time-zero events. `useClones()` should copy that interaction state, rather than the gameplay animation that existed before `runtime.start`.

When enabled, every bound mesh actor in the interaction uses a clone. Placeholder actors are virtual and do not need a clone. The plugin keeps the originals for visibility and handoff, creates clones, hides the originals, and redirects its internal actor references to the clones before the next rendered frame.

The game loop continues to address the originals. The interaction timeline, clip commands, visibility events and actor pose writes address the clones. The interaction does not need a new pre-physics plugin phase for this visual-only path.

A conceptual usage shape is:

```lua
local interaction = runtime.start {
    definition = definition,
    actors = {
        actor1 = playerMesh,
        actor2 = opponentMesh,
    },
    callbacks = {
        onStart = function(instance)
            instance:useClones()
            -- Optional: suspend the original Box2D bodies here.
        end,
        onFinish = function(instance)
            -- Optional: copy the final clone transforms to the originals.
        end,
    },
}
```

These method names are illustrative until the API is implemented.

## Clone runtime state

The Engine copy operation must produce an independent animation player on the clone. Changing or advancing the clone must not advance or mutate the original player.

Proposed v1 snapshot boundary:

- Frame/static playback: selected animation, current frame, elapsed time within the frame interval, and loop/pause/end state.
- Skeletal playback: one base clip with current time, playback speed, pause state and selected weight profile. Skeletal absolute/additive layers are not supported in v1.
- Articulated playback: active clips with current time, priority, blend settings, weight and pause state.
- Animation callbacks: copy the `onEndAnim` registration and invoke it with the clone as the `RENDERIZABLE` argument.
- Render transform and visibility.

Morph playback and skeletal absolute/additive layer playback are outside the v1 snapshot. `useClones()` should fail with an explanatory error if the initial state or interaction definition requires either mode, instead of creating clones that silently diverge. This is an animation/render snapshot, not a copy of all per-object engine state.

Physics bodies, scene/game state, arbitrary Lua fields, and unrelated plugin relationships are not part of the snapshot. Attachments are handled separately below. Shader effects, `onEndFx`, and runtime material overrides such as `setTexture` are outside this first snapshot; games that rely on these overrides need to account for that limitation.

Interaction-triggered `onEndAnim` callbacks therefore belong to the clone. The hidden original still runs its own gameplay animation unless the game pauses it, so an already-active gameplay animation on the original can still finish and invoke its own callback.

`ANIMATION_BACKUP` already captures legacy animation state, but its `backup()` releases animations from the source manager. It cannot be used as-is for a non-destructive clone. `MESH::enableSkeletalPoseSharing()` is also not a complete substitute: it follows a live source pose rather than giving an independent player snapshot.

The state-copy implementation should keep player storage private and follow the existing PIMPL direction. The API should state this snapshot boundary and report failure if it cannot create all requested actor clones.

## Transform handoff and lifecycle

The plugin does not automatically commit clone transforms to the original mesh. The game may call a method such as `instance:copyCloneTransformsToActors()` during `onFinish`; that method copies position, rotation and scale only. It does not choose the next gameplay animation or synchronize Box2D.

Clones remain alive during the `onFinish` callback so the game can read or commit their final pose. After the callback returns, the plugin destroys the clones and restores the originals' prior render visibility. If the game does not call the transfer method, the clone pose is discarded.

Calling `instance:stop()` discards the clones and restores original visibility without committing the partial clone pose. The original meshes remain in whatever state the scene or physics gave them while they were hidden.

`stop()` currently invokes `onFinish` as well. The recommended API is `onFinish(instance, reason)`, with a second string argument such as `"completed"`, `"stopped"`, `"clone_failed"`, or `"initial_distance_failed"`. Existing callbacks that accept only `instance` remain valid in Lua. A reason argument lets game code commit the clone pose only after natural completion and makes clone creation failure visible through the same callback.

If creation of any clone fails, abort clone mode and the interaction. Destroy every partial clone and restore all original visibility. Do not continue against the originals. `useClones()` should return failure and an error string; after `onStart` returns, the runtime invokes `onFinish(instance, "clone_failed")` once in the same start path and skips the post-`onStart` time-zero processing pass. Time-zero events already processed by `resetInstance()` have already happened. Deferring the callback until `onStart` has returned avoids calling `onFinish` reentrantly from inside `useClones()`.

Clones must also be cleaned up when the actor is invalidated or the scene ends. If an initial-distance check fails, `onStart` is not called and no clones are created.

## Box2D handoff

Clone meshes have no Box2D bodies in this design. Physics remains attached to the original meshes.

If the game wants to pause an original body in `onStart`, use the current `world:setActive(body, false)` behavior. It queues the body state change until the end of the physics update, so the body can still complete the current step. This latency is accepted for the first clone mode. `world:setEnable(body, false)` only changes the fixture collision mask; it does not pause body simulation or gravity. Repeating `setEnable` in `onUpdate` is not a substitute for pausing a body.

Today, the Box2D wrapper's `setTransform` calls `b2Body::SetTransform`, which changes position/rotation without changing linear or angular velocity. `setActive(false)` is queued and later calls `b2Body::SetEnabled(false)`; Box2D leaves the body's stored velocities intact. Re-enabling it resumes those stored values unless the game explicitly sets new ones. This is existing Box2D behavior and is independent of the interaction-animation plugin.

For a natural handoff, the recommended policy is for the game to choose and set the body's new linear and angular velocities explicitly. If the game commits the final clone pose in `onFinish`, the order is:

1. Call the interaction instance's clone-transform transfer method.
2. Call `world:setTransform(body)` for each original body. This Lua binding uses the renderizable's transform and calls the Box2D `PHYSICS_BOX2D::interference` path.
3. Call `world:setLinearVelocity(body, x, y)` and `world:setAngularVelocity(body, radiansPerSecond)` with the velocity selected by the game.
4. Call `world:setActive(body, true)` if the body was paused.

If the body remains active throughout the interaction, it continues simulating the hidden original; the clone remains visually separate, and the optional final transfer overwrites the original transform at handoff. A frame-by-frame physics follow mode is outside this first clone design.

## Attachments

The `attachments` plugin stores relations from a source mesh to a target renderizable. For an existing prop attached to an interaction actor, the first design should keep the prop target and retarget the relation's source to the corresponding actor clone. Before destroying clones, the relation source must be restored to the original mesh.

The attachment API currently has no method to replace the source of an active relation. The recommended first-version API is a per-relation operation such as `relation:setSource(mesh)`. It should replace only the source reference while preserving the target, offset, blend, spring state, and source component settings (bone, socket, articulated part, or frame). It should validate that the new source can provide the configured component and that the relation remains valid.

The game can retarget each existing relation to the matching clone in `onStart`, then restore it to the original in `onFinish` before the clone is destroyed. Retargeting the existing relation preserves its attachment behavior; detaching and recreating it can reset spring/blend state or recalculate offsets and cause a visible jump.

`useClones()` should give the game a way to retrieve the clone for each interaction actor. Cloning attachment targets is not required when an existing prop only needs to follow the clone. It can remain outside the first scope unless a prop needs independent animation or visual state.

## Implementation plan

1. Add a non-destructive runtime animation-state copy path for frame/static, skeletal base and articulated playback, including the callback behavior above. Reject morph and skeletal-layer playback in v1.
2. Add `instance:useClones()` in `onStart`. Clone all bound mesh actors, copy their current interaction state, hide originals and redirect all plugin actor operations to clones.
3. Add the explicit clone-transform-to-original method. Define clone cleanup for natural finish, stop, failed startup, invalid actors and scene teardown.
4. Pass a finish reason to `onFinish` so callers can distinguish natural completion, explicit stop and clone setup failure before transferring a pose.
5. Add attachment source retargeting and restoration for relations attached to cloned actors.
6. Document the Box2D callback sequence and the velocity policy. The existing `setActive()` latency is accepted for this design.

## Acceptance criteria

- `useClones()` called from `onStart` clones every mesh actor and starts from the already-initialized interaction pose, including time-zero clips/events.
- The first rendered clone frame matches the interaction state from which it was created.
- Subsequent interaction transforms, clips and animation-end callbacks target clones; originals are hidden and do not receive those animation callbacks.
- The scene loop continues to operate on originals without writing into clones.
- The game can explicitly copy clone position, rotation and scale to originals during `onFinish`; no automatic pose commit occurs.
- Clones are destroyed after `onFinish`, on `stop()`, after failed creation and on scene teardown; original visibility is restored.
- Existing attachment props can follow clones and return to their original source before clones are destroyed.
- Optional Box2D suspension and resumption use the documented `setActive`, `setTransform` and explicit velocity sequence.

## Decisions and recommendations

1. **Clone creation failure - decided:** abort the interaction, clean up all partial clones, restore originals, and invoke `onFinish` with `"clone_failed"` after `onStart` returns.
2. **Finish reason - recommended:** pass a reason string as the second argument to `onFinish`, so natural completion and `instance:stop()` are distinguishable.
3. **Box2D velocity - recommended:** set an explicit game-chosen linear and angular velocity during handoff. The current API sequence otherwise preserves the old velocities.
4. **Attachments - recommended:** use `relation:setSource(mesh)` on existing relations and restore their original sources before clone cleanup.
5. **Snapshot - recommended:** copy frame/static playback, one skeletal base clip, articulated playback, `onEndAnim`, transform and visibility. Reject morph and skeletal-layer playback; exclude physics, arbitrary Lua object state, unrelated plugin relationships, shader effects and runtime material overrides from v1.
6. **Attachment targets:** whether any prop needs its own clone for independent animation or visual state remains open.
