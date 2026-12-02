# Interaction Animation Runtime - Plan Extension

## Status

This document records the design decisions for adding conditional branches to
the Interaction Animation Runtime and for reserving a future playback direction
field.

The decisions here were the implementation constraints for the conditional
extension. The conditional feature is now implemented in the editor and C++
runtime; this document remains the design record for the format and migration.

## Conditional events

`conditional` is an interaction event. When the runtime reaches the
event, it reads a boolean condition supplied by gameplay and selects one of two
event timelines.

The condition is sampled at the moment the conditional event is reached. A
later change to the gameplay flag does not change a decision that has already
been made. Restarting the interaction clears the previous decisions and allows
the conditions to be checked again.

The implemented gameplay API is:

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

The editor provides a checkbox to simulate condition values during preview.
Changing a simulated value should restart or rebuild the preview state so the
conditional event is evaluated deterministically.

## Global timeline

The interaction will continue to use one global timeline. This is the model
already used by the editor and runtime: every event has an absolute time in the
interaction timeline, and the master clock is not reset when a branch is
selected.

For example, if a conditional event is reached at `0.8` seconds, an event in
either selected branch at `1.2` seconds is executed at `1.2` seconds. The
branch selection changes which events are eligible; it does not create a new
local clock.

This preserves the current timeline editor behavior, keeps event comparison
and scrubbing predictable, and avoids having two meanings for the existing
`time` field.

## Explicit global duration in the editor

The plugin already consumes one global `definition.duration` and does not use
animation clip duration to define its interaction clock.

The editor currently has a compatibility fallback: before the user explicitly
edits the timeline duration, it derives a suggested duration from the selected
animation clips. This behavior is represented by the editor's implicit duration
state and is not part of the runtime contract.

For conditional projects, the duration must be explicit. The editor must not
derive or change the interaction duration from an animation clip after a
conditional graph exists. All branch events must fit within the single
user-defined global duration.

This change intentionally does not preserve compatibility with old interaction
project files. The interaction format and editor behavior may change as part
of the conditional implementation. Every existing interaction project must be
migrated before it is used with the new editor/runtime.

The known Ratworks projects that must be updated are:

- `/home/michel/Ratworks/raw/chomp_eat.iae.lua`;
- `/home/michel/Ratworks/raw/terminal-save-rat.iae.lua`.

Their exported runtime modules must be updated together with the source
projects:

- `/home/michel/Ratworks/logic/chomp_eat-interaction.lua`;
- `/home/michel/Ratworks/logic/terminal-save-rat-interaction.lua`.

## Branch model

Conditional branches are represented by named timelines. The serialized
definition keeps one global `events` list; each event identifies the timeline to
which it belongs. This keeps the existing global-time model while allowing
nested branches without introducing a second clock structure.

The concrete definition shape is:

```lua
{
    version = 16,
    duration = 2.0,
    events = {
        {
            id = "check_defense",
            timeline = "main",
            action = "conditional",
            time = 0.8,
            condition = "defended",
            onTrue = "defended",
            onFalse = "killed"
        },
        {
            id = "defended_hit",
            timeline = "defended",
            action = "notify",
            time = 1.2
        },
        {
            id = "killed_hit",
            timeline = "killed",
            action = "notify",
            time = 1.2
        }
    }
}
```

The implicit root timeline is always named `main`. A timeline name becomes
known when it appears in an event's `timeline`, `onTrue` or `onFalse` field.
Empty terminal timelines are valid and finish when the global duration is
reached.

The implementation supports any practical number and nesting depth
of branches. There should be no arbitrary limit on the number of conditional
events or levels of nested conditions.

The runtime and editor must still validate:

- referenced timelines exist;
- conditional destinations are valid;
- event times are valid in the global interaction timeline;
- a child branch is not used before its parent condition can select it;
- event identifiers remain unique across the complete definition.

Cycles are not part of the initial concept. A cycle would be a loop or jump in
control flow, not merely a nested condition, and would require separate rules
for repeated events and callbacks.

### Reconvergence

Reconvergence means that two different paths later return to one common path.
For example:

```text
main -> defended -> finish
     -> killed   -> finish
```

The implementation does not use reconvergence. Each selected branch must
continue to its own intended final state. The branch path ends when its final
timeline finishes.

Nested branches, however, are required from the beginning:

```text
main -> defended -> counter_attack -> finish
     -> killed   -> finish
```

The condition in `defended` may select another branch without changing the
global time.

Reconvergence may be considered in a future extension, but it is outside the
initial model.

## Condition defaults

Conditions are boolean. If gameplay has not set a condition, its value is
`false`. Therefore, the editor should make it natural to author the false path
as the default or safe path. A condition becomes true only after gameplay
explicitly supplies `true` through the runtime API or the initial condition
table.

This default must be deterministic in both the runtime and editor preview.

## Callback event context

The runtime is callback-driven, so every dispatched event must include the
branch context in its event table. The implemented payload identifies:

- the global event time;
- `timeline`, the event timeline;
- `branchPath`, the selected branch path, including nested branches;
- for a conditional event, `condition`, `conditionValue` and
  selected destination.

This gives ordinary events enough context for gameplay callbacks and makes a
conditional decision observable without requiring a separate callback type.

## Same-timestamp ordering

Events use the global timeline. When multiple events have the same timestamp,
the runtime must process a `conditional` event before ordinary events at that
timestamp. This allows the condition to select the active branch before any
branch event is considered.

When multiple conditional events share the same timestamp, they are processed
in the stable order authored by the editor. This order is part of the
serialized event sequence and must not depend on hash-map or filesystem order.

## Implementation status

- Format validation, forward-only branch execution and same-timestamp ordering
  are implemented.
- `setCondition`, `getCondition` and initial `conditions` are implemented.
- Editor branch editing, preview simulation, serialization and explicit global
  duration are implemented in project version 16.
- The two Ratworks source projects and their two exported modules were migrated
  to version 16 with explicit `timeline = "main"` event fields.
- Runtime and pure editor branch logic smoke checks cover the current workflow.

The callback fields are finalized as `timeline`, `branchPath`, `condition`,
`conditionValue` and `selectedTimeline`. No conditional branch decisions remain
open for this extension.

`direction` remains reserved only in `interaction-animation-runtime.md`. It is
not serialized, exposed by the editor or interpreted by the runtime. It will be
implemented separately after the engine supports native negative animation
playback.

