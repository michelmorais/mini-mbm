# Mini MBM Interaction Animation

Interaction animation coordinates a sequence involving two or more actors. It
is useful for authored reactions such as a character using an object, a hit
reaction, or a synchronized exchange between meshes.

The workflow has two parts:

1. Create and export a definition with the Interaction Animation Editor.
2. Load that definition in the game and bind its mesh actors to live `mesh`
   objects with the `interaction_animation` plugin.

The plugin is included whenever the Lua build is enabled. On platforms where
plugins are embedded, the engine resolves the module through its embedded
`require` loader.

The runtime accepts interaction definition versions 16, 17, 18, 19 and 20.
Version 17 adds the optional camera rig and camera events; version 18 adds the
optional `restoreOnFinish` field to camera effects; version 19 adds the `finish`
event action; version 20 adds the optional `initial_distance` event. Older
definitions remain valid and still finish at their global duration.

An `initial_distance` event is unique, belongs to `main`, and runs at time 0.
It measures the straight 3D distance between `actorA` and `actorB` before the
interaction starts or restarts. For each check, `onEvent` receives one event
with `action = "initial_distance"`, `conditionMet`, `actorA`, `actorB`,
`minDistance`, and `maxDistance`. A passing check reports
`conditionMet = true` before base clips and time-zero events start. A failed
check reports `conditionMet = false`, marks the instance finished and calls
`onFinish` immediately; the plugin does not change actor transforms or start,
stop, or seek their animations, and `onStart` is not called. When the runtime
can measure the actor positions, the event also includes `actualDistance` in
world units.

Editor-only fields such as `previewAttachments` and `lastExportPath` are not
part of this runtime definition. Equipped props remain separate attachments:
load their `*-attachment.lua` module and bind it to the same live actor mesh
used by the interaction. The `F5` editor preview applies configured attachments
with the independent `attachments` plugin.

An interaction export may also include `actors.<actorId>.alias_animation` as
game-side metadata. It maps authored `clipKey` strings to semantic animation
aliases for the bound actor's mesh variant. The `interaction_animation` plugin
ignores this field and continues to play the concrete clip names in `clipKey`;
the game may resolve aliases on a runtime copy of the definition before calling
`runtime.start`.

For example, an actor can map an authored skeletal clip to a semantic key:

```lua
actors = {
    actor1 = {
        alias_animation = {
            ["skeletal:Great Sword Casting"] = "attack_sword",
        },
    },
}
```

## Basic usage

```lua
local definition = require "my_interaction"
local runtime = require "interaction_animation"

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
        onFinish = function(instance)
            local flow = instance:getFlow()
        end,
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

## Camera rig and events

The editor and effect behavior are described in the
[camera behavior reference](interaction-animation-camera.md).

A version-17 definition can include one optional `cameraRig` table. Camera
events require that table, but the rig is not an actor and does not need an entry
in `actors`. The editor's `cameraRig.base` pose is for authoring and the `F5`
preview. In a game, `runtime.start` captures the main 3D camera's live position,
focus, up vector, field of view, near plane and far plane as the `initial`
snapshot. Set the scene camera before `runtime.start` when that pose should be
the interaction's return point.

Camera events use `action = "camera"` and an `operation`:

- `capture` saves the live camera state in a uniquely named `snapshot`; it does
  not move the camera. The `initial` snapshot is captured automatically.
  Manual snapshots are cleared when the instance restarts.
- `transform` (shown as `Move camera` in the editor) uses `positionActor` and
  `lookAtActor`, with optional
  `positionOffset` and `focusOffset` vectors. `offsetSpace` is `"actor"`
  (position actor rotation), `"anchor"` (interaction anchor rotation), or
  `"world"` (world axes). Offsets follow their selected actor origins, and the
  actor poses are evaluated as the interaction runs. `fieldOfView`, in degrees,
  is optional. `transition` can be `"instant"` or `"smooth"`; a smooth event
  starts from the camera pose evaluated at `transitionStart` and reaches its
  actor-relative destination at `transitionEnd`, with `time` equal to the
  arrival time. The destination continues following its actors after arrival.
  Smooth movement eases the position, focus and field of view between those two
  states; it does not define an arbitrary camera rail.
- `restore` selects `snapshot = "initial"` or a named capture, with the same
  transition choices as `transform`. The editor and runtime reject unknown or
  branch-unreachable snapshots.
- `effect` supports `shake`, `orbit360` and `spin360`, each with a positive
  `duration` that must finish within the interaction timeline. Shake uses
  `amplitude` in world units and `frequency` in cycles per second. Orbit requires
  `centerActor` and keeps focus on that actor. `axis = "up"` means world Y for
  orbit; `axis = "forward"` means the starting view direction. For spin,
  `"up"` turns the viewing direction around the camera up vector and `"forward"`
  rolls around the view direction. An orbit ends at its starting position while
  still focused on its center actor; a spin returns to its starting orientation.
  `restoreOnFinish` defaults to `true`, which resumes the
  underlying camera pose when the effect ends. Set it to `false` to hold the
  terminal pose until a later camera transform or restore starts.

Position, focus and field of view are the transform fields. Up, near plane and
far plane are preserved by transforms and are included in snapshots and
restores. At a camera event's trigger instant, the runtime samples the current
camera and actor poses at that exact timeline time, even if a frame advances
past it.

An interaction with a camera rig exclusively owns the scene's main 3D camera
from `runtime.start` until it stops, reaches a `finish` event on the selected
branch, or reaches the end of its global timeline. Starting
or restarting another camera-enabled interaction during that period raises a
Lua error. Calling `stop()` while the instance owns the camera restores the
captured initial state. `restart()` also resets to that state and reacquires
ownership when available. Natural completion releases ownership and leaves the
last camera pose in place, so the game's camera code can take over again. A
`finish` event can complete the interaction before the global duration; the
plugin calls `onFinish` and `instance:isFinished()` becomes true at that event.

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
local flow = interaction:getFlow() -- e.g. "main:attack_false:counter_attack_2_true"
local pose = interaction:getActorPose("actor1")
interaction:rebaseToAnchor() -- optional transform rebasing
```

`instance:getFlow()` returns the timelines selected so far, joined by `:`.
The value is available inside `onFinish`, including when an `initial_distance`
condition fails; in that case it is `"main"` because no branch has run.

The `onEvent` callback receives the instance, the exported event table and its
one-based event index. Every event table includes `timeline` and `branchPath`.
`branchPath` is an array beginning with `"main"` and containing the selected
nested branch timelines. A `conditional` event additionally includes
`condition`, `conditionValue` and `selectedTimeline`. Events are dispatched at
lifecycle or event boundaries, not once per interpolation step. An
`initial_distance` event is dispatched once for each start or restart check,
before clips and time-zero events on a pass, or before `onFinish` on a failure.

A `finish` event has `action = "finish"` and runs only when its timeline is on
the selected branch. The plugin invokes `onEvent` for that event, then invokes
`onFinish` and sets `isFinished()` to true. Events later in the same timeline
are invalid. A finish event in an unselected branch does not end the active
interaction; if the selected branch has no finish event, the global duration
remains the fallback.

Camera event callback tables also include `operation`, `snapshot`, actor
references, offsets, transition values and effect parameters from the definition.
Effect events also include `restoreOnFinish`. For `orbit360`, `centerActor` is
included as the event's center actor.

At equal global times, conditional events are processed before ordinary events;
conditionals at the same time preserve authored order. The runtime supports
nested branches without an artificial branch-count limit, but the current
format rejects cycles and reconvergence.

Camera transitions and restores are applied before camera effects. Effects then
run in scheduled event order; events with the same trigger time preserve their
order in the project. `shake` adds an offset to the evaluated camera pose, while
`orbit360` and `spin360` set the camera pose for their active interval. Effects
restore the underlying camera pose at the end by default. With
`restoreOnFinish = false`, an effect's terminal pose remains in effect until a
later camera transform or restore starts; that transition begins from the held
pose. When pose-replacing effects overlap another camera motion or effect, event
order can mask that motion. The editor's `Diagnose events` command reports
overlapping transitions and overlaps involving orbit or spin as warnings.

## Authoring reference

The project format, actor slots, global timeline, conditional/
transform/bezier/play/notify/visibility/camera events and the editor workflow are documented in
`interaction-animation-editor.md`. The complete Lua API contract is also in
the Interaction Animation plugin section of `lua-api.md`.

This feature is independent of Box2D and Bullet. It changes the transforms and
animation state of bound meshes; collision and gameplay rules remain the
responsibility of the game.

An ownership design study for coordinating interaction animation with gameplay,
mesh animation and Box2D is available in
[`interaction-animation-control-design.md`](interaction-animation-control-design.md).
That document is a proposal and does not change the runtime contract described here.
