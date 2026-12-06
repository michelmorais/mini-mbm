# Mini MBM Interaction Animation Runtime

Interaction animation coordinates a sequence involving two or more actors. It
is useful for authored reactions such as a character using an object, a hit
reaction, or a synchronized exchange between meshes.

The workflow has two parts:

1. Create and export a definition with the Interaction Animation Editor.
2. Load that definition in the game and bind its mesh actors to live `mesh`
   objects with the `interaction_animation_runtime` plugin.

The runtime is included whenever the Lua build is enabled. On platforms where
plugins are embedded, the engine resolves the same module through its embedded
`require` loader.

## Basic usage

```lua
local definition = require "my_interaction"
local runtime = require "interaction_animation_runtime"

local interaction = runtime.start {
    definition = definition,
    conditions = {
        defended = false,
    },
    actors = {
        actor1 = machineMesh,
        actor2 = characterMesh,
    },
    callbacks = {
        onStart = function(instance) end,
        onEvent = function(instance, event, index) end,
        onFinish = function(instance) end,
        onUpdate = function(instance, delta)
            -- Optional synchronization of objects outside the actor list.
        end,
    },
}
```

`runtime.start(config)` creates and starts an interaction instance. The engine
advances it automatically through the plugin loop; the game must not call an
`update` method every frame.

Every mesh actor required by the definition must be supplied in `actors`. The
keys may use the exported slot name, such as `actor1`, or its underscore alias,
such as `actor_1`. Placeholders used by the editor are virtual and do not need a
runtime mesh object.

When an actor has a non-default skeletal weight profile, the exported definition
stores its stable profile name in `actor.weightProfile`. `runtime.start` resolves
that name on the bound mesh and selects it before starting the base clip. A mesh
without skeletal profiles keeps the `default` behavior. The selection is still
per mesh instance, so a second actor using the same asset can select another
profile independently.

The runtime retains Lua references to all bound actor tables while the instance
is active. This is intentional: an active interaction keeps its actor meshes
alive for the lifetime of the instance. Stop and discard the interaction before
destroying one of its actors:

```lua
interaction:stop()
interaction = nil
collectgarbage("collect") -- only when immediate release is required
mesh:destroy()
```

The runtime validates that each bound mesh is still alive before using it. If an
actor is destroyed unexpectedly while the interaction is running, the instance
stops safely and no longer accesses that actor, but the game remains responsible
for releasing the interaction instance. Do not call `interaction:stop()` after
destroying an actor, because `stop()` restores the captured transforms.

Conditions are instance-local booleans. Gameplay can set them before the
interaction reaches a conditional event:

```lua
interaction:setCondition("defended", true)
local defended = interaction:getCondition("defended")
```

If a condition is absent, its value is `false`. The runtime samples a condition
once at its event and does not revisit that decision until `restart()`.

A skeletal `play` event may also contain `weightProfile`. When present, the
runtime selects that named profile on the target mesh immediately before
starting the clip. When absent, the current profile is preserved. This allows a
base locomotion profile and a different profile for a later detached-part
animation in the same interaction.

## Playback direction

The runtime plays interactions forward from time zero. The interaction
definition does not expose a playback direction field or API, and reverse
playback is not supported.

## Instance control

```lua
interaction:restart()       -- restore the captured base state and replay
interaction:stop()          -- stop, restore the base state and finish
interaction:setCondition("defended", true)
local defended = interaction:getCondition("defended")
local done = interaction:isFinished()
local pose = interaction:getActorPose("actor1")
interaction:rebaseToAnchor() -- optional transform rebasing
```

The `onEvent` callback receives the instance, the exported event table and its
one-based event index. Every event table includes `timeline` and `branchPath`.
`branchPath` is an array beginning with `"main"` and containing the selected
nested branch timelines. A `conditional` event additionally includes
`condition`, `conditionValue` and `selectedTimeline`. Events are dispatched at
lifecycle or event boundaries, not once per interpolation step.

At equal global times, conditional events are processed before ordinary events;
conditionals at the same time preserve authored order. The runtime supports
nested branches without an artificial branch-count limit, but the current
format rejects cycles and reconvergence.

## Authoring reference

The project format, actor slots, global timeline, conditional/
transform/bezier/play/notify/visibility events and the editor workflow are documented in
`interaction-animation-editor.md`. The complete Lua API contract is also in
the Interaction Animation Runtime section of `lua-api.md`.

This feature is independent of Box2D and Bullet. It changes the transforms and
animation state of bound meshes; collision and gameplay rules remain the
responsibility of the game.
