# Interaction Animation Runtime - Plan Extension

## Status

This document records the design decisions for adding conditional branches to
the Interaction Animation Runtime and for reserving a future playback direction
field.

The decisions here are planning constraints. They do not implement the feature.

## Conditional events

`conditional` will be a new interaction event. When the runtime reaches the
event, it reads a boolean condition supplied by gameplay and selects one of two
event timelines.

The condition is sampled at the moment the conditional event is reached. A
later change to the gameplay flag does not change a decision that has already
been made. Restarting the interaction clears the previous decisions and allows
the conditions to be checked again.

The planned gameplay API is:

```lua
interaction:setCondition("defended", true)
local value = interaction:getCondition("defended")
```

Initial condition values may also be supplied when the interaction starts:

```lua
runtime.start {
    definition = definition,
    conditions = {
        defended = false
    }
}
```

The editor will provide a way to simulate condition values during preview.
Changing a simulated value should restart or rebuild the preview state so the
conditional event is evaluated deterministically.

## Planned branch model

Conditional branches should be represented by named timelines or segments,
rather than by adding a boolean field to every event. A conceptual definition
may look like this:

```lua
{
    timelines = {
        main = {
            events = {
                {
                    id = "check_defense",
                    action = "conditional",
                    time = 0.8,
                    condition = "defended",
                    onTrue = "defended",
                    onFalse = "killed"
                }
            }
        },
        defended = {
            events = {}
        },
        killed = {
            events = {}
        }
    }
}
```

The first implementation should keep the branch graph simple and validate:

- referenced timelines exist;
- conditional destinations are valid;
- event times are valid for their timeline;
- unreachable or cyclic branches are rejected unless explicitly supported;
- event identifiers remain unique across the complete definition.

Whether branches can reconverge is still an open design decision. The initial
implementation should prefer terminal branches if reconvergence would make the
runtime state model ambiguous.

## Direction is reserved, not implemented

The interaction definition should reserve the following future concept:

```lua
direction = "forward"
```

The intended future values are `forward` and `reverse`. At this stage,
`direction` must not change runtime behavior and the editor must not expose a
working reverse mode.

The current implementation remains forward-only:

- the runtime starts at time zero;
- events are consumed in ascending timeline order;
- animations are controlled by their normal engine playback;
- `conditional` decisions are evaluated while moving forward.

The reserved field may be ignored by older runtimes for compatibility. When
direction support is eventually implemented, an invalid value should be
reported during definition validation rather than silently selecting reverse
playback.

## Why reverse playback is deferred

The plugin should not emulate reverse animation by repeatedly seeking mesh
animations. That would make the interaction runtime responsible for details of
skeletal, facial, articulated and static animation playback, including clip
time, looping, layers and blending.

Direction will be implemented only after the engine provides native negative
animation playback. This keeps the responsibilities separated:

- the engine owns animation playback direction and interpolation;
- the interaction plugin owns event timing, branching and interaction poses;
- the editor authors the direction setting but does not reproduce animation
  internals itself.

When native negative playback exists, the runtime can derive the authored time
from elapsed time and direction, then use the same event scheduler for both
directions. The implementation must still define how conditional events are
sampled, how callbacks are ordered, and how `restart()` behaves in reverse.

## Implementation order

1. Define and validate the conditional timeline format.
2. Add conditional parsing and forward-only branch execution to the C++ plugin.
3. Add condition setters/getters and initial condition values to the Lua API.
4. Update the editor model, branch UI, preview simulation and serialization.
5. Preserve loading of existing linear project files.
6. Add runtime, editor and serialization regression tests.
7. Implement `direction` only after native negative animation playback is
   available in the engine.

## Decisions still open for conditional branches

The following items must be resolved before implementation:

1. Whether true and false timelines may reconverge.
2. Whether an unset condition defaults to `false` or is a runtime error.
3. Whether condition values are strictly boolean or may carry other gameplay
   values in a later extension.
4. Whether a conditional event should expose its selected timeline through the
   `onEvent` callback.

