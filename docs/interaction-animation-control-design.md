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

`instance:useClones()` is called from `onStart`. In the current runtime, `resetInstance()` runs before `onStart`: it applies the initial interaction pose, starts base clips and processes time-zero events. `useClones()` should copy that interaction state, rather than the gameplay animation that existed before `runtime.start`.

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

The snapshot needs to cover the runtime state used by the interaction:

- Legacy/frame animation: selected animation, current frame, direction, frame interval and elapsed time within the interval, ended/paused state and any visual animation effect state that must remain visible.
- Skeletal animation: active base clip and time, playback speed, pause state, selected weight profile, and active layers with their clip times, weights and masks.
- Articulated animation: all active clips and their current times, priorities, blend settings, weights and pause state.
- Morph animation: active clip and time, playback speed, weight and pause state when present.
- Animation-end callbacks: copied callbacks run with the clone as the `RENDERIZABLE` argument. The original mesh does not receive interaction animation callbacks while the clone is in use.

`ANIMATION_BACKUP` already captures legacy animation state, but its `backup()` releases animations from the source manager. It cannot be used as-is for a non-destructive clone. `MESH::enableSkeletalPoseSharing()` is also not a complete substitute: it follows a live source pose rather than giving an independent player snapshot.

The state-copy implementation should keep player storage private and follow the existing PIMPL direction. The supported snapshot scope must be decided before the API is documented as complete.

## Transform handoff and lifecycle

The plugin does not automatically commit clone transforms to the original mesh. The game may call a method such as `instance:copyCloneTransformsToActors()` during `onFinish`; that method copies position, rotation and scale only. It does not choose the next gameplay animation or synchronize Box2D.

Clones remain alive during the `onFinish` callback so the game can read or commit their final pose. After the callback returns, the plugin destroys the clones and restores the originals' prior render visibility. If the game does not call the transfer method, the clone pose is discarded.

Calling `instance:stop()` discards the clones and restores original visibility without committing the partial clone pose. The original meshes remain in whatever state the scene or physics gave them while they were hidden.

`stop()` currently invokes `onFinish` as well. The clone API needs a way for the callback to distinguish natural completion from an explicit stop, so it can avoid transferring a partial pose on cancellation. A completion reason passed to `onFinish` or an instance getter are possible forms.

If creation of one clone fails after others were created, the plugin must destroy every partial clone and restore visibility. It must not leave one actor original and another cloned. The fallback remains to be decided: continue the interaction with all originals and report that clones were not enabled, or abort the interaction after cleanup. Continuing with originals is the recommended default only if that fallback is acceptable for the game.

Clones must also be cleaned up when the actor is invalidated or the scene ends. If an initial-distance check fails, `onStart` is not called and no clones are created.

## Box2D handoff

Clone meshes have no Box2D bodies in this design. Physics remains attached to the original meshes.

If the game wants to pause an original body in `onStart`, use the current `world:setActive(body, false)` behavior. It queues the body state change until the end of the physics update, so the body can still complete the current step. This latency is accepted for the first clone mode. `world:setEnable(body, false)` only changes the fixture collision mask; it does not pause body simulation or gravity. Repeating `setEnable` in `onUpdate` is not a substitute for pausing a body.

If the game chooses to commit the final clone pose in `onFinish`, the order is:

1. Call the interaction instance's clone-transform transfer method.
2. Call `world:setTransform(body)` for each original body. This Lua binding uses the renderizable's transform and calls the Box2D `PHYSICS_BOX2D::interference` path.
3. Call `world:setActive(body, true)` if the body was paused.

The game decides whether to preserve or clear the body's velocity when it resumes. If the body remains active throughout the interaction, it continues simulating the hidden original; the clone remains visually separate, and the optional final transfer overwrites the original transform at handoff. A frame-by-frame physics follow mode is outside this first clone design.

## Attachments

The `attachments` plugin stores relations from a source mesh to a target renderizable. For an existing prop attached to an interaction actor, the first design should keep the prop target and retarget the relation's source to the corresponding actor clone. Before destroying clones, the relation source must be restored to the original mesh.

The attachment API currently has no method to replace the source of an active relation. The clone feature therefore needs one of these capabilities:

- expose an operation such as `relation:setSource(mesh)` so the game can retarget and restore each relation; or
- provide a batch operation that accepts the original-to-clone mapping from `useClones()` and restores the sources automatically.

`useClones()` should give the game a way to retrieve the clone for each interaction actor. Cloning attachment targets is not required when an existing prop only needs to follow the clone. It can remain outside the first scope unless a prop needs independent animation or visual state.

## Implementation plan

1. Add a non-destructive runtime animation-state copy path for frame, skeletal, articulated and morph animation, including the callback behavior above.
2. Add `instance:useClones()` in `onStart`. Clone all bound mesh actors, copy their current interaction state, hide originals and redirect all plugin actor operations to clones.
3. Add the explicit clone-transform-to-original method. Define clone cleanup for natural finish, stop, failed startup, invalid actors and scene teardown.
4. Define how `onFinish` distinguishes natural completion from `stop()` before a pose transfer can occur.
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
- Optional Box2D suspension and resumption use the documented `setActive` and `setTransform` sequence.

## Decisions still open

1. On clone creation failure, should the interaction continue with all originals or abort after cleaning up every partial clone?
2. What reason or getter distinguishes natural completion from `instance:stop()` inside `onFinish`?
3. On Box2D resume, should the game preserve the old velocity, clear it or set a new value?
4. Should attachment retargeting be a per-relation `setSource()` operation or a batch operation over an original-to-clone map?
5. Does the first snapshot cover every current player feature, including morph clips, all layers and animation callbacks, or define a narrower supported state?
6. Do any attachment targets need their own clones for independent animation or visual state?
