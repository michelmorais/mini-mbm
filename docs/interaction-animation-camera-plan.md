# Interaction Animation Camera Design

## Status

The design direction and editor-facing behavior are agreed; implementation has
not started. This document records the intended behavior for implementation
planning. The runtime and editor guides remain the source of truth for currently
implemented behavior until the feature ships. Open implementation decisions are
listed at the end.

## Goal and scope

Add optional 3D camera choreography to an interaction animation. The editor can
author camera motion alongside mesh animation and transforms. The runtime applies
those camera events to the scene's main 3D camera.

The feature is 3D-only. The editor does not render the scene through the authored
interaction camera while editing. It keeps its navigation view, shows the camera
rig and its motion, and uses `F5` to run the interaction through the runtime.

## Camera rig in the editor

- A project can have zero or one camera rig. Adding a second camera is disabled.
- The camera appears as a selectable, actor-like entry in the editor. It is a
  special camera rig with its own data and requires no runtime mesh binding.
- The viewport draws an editor-only camera marker: a small cube, a spot, and
  frustum lines pointing from the camera position toward its focus.
- Selecting the camera shows camera-specific events and properties. Mesh actor
  events remain available when a mesh actor is selected.
- Scrubbing and playing the editor timeline update the camera marker and
  frustum. The editor's navigation camera remains available for orbiting and
  inspecting the interaction.

## Event model

Camera events share the interaction's global timeline and conditional flow
system. A proposed representation is one `camera` action with an operation:

| Operation | Behavior |
|---|---|
| `capture` | Save the current runtime camera state under a unique snapshot name. |
| `transform` | Move the camera rig toward an actor-relative pose. |
| `restore` | Restore the automatic initial state or a named snapshot. |
| `effect` | Apply a timed camera effect such as shake, orbit, or spin. |

The exact Lua field names are not frozen by this design note.

### Initial and named snapshots

`runtime.start` captures the initial main-camera state automatically. A `capture`
event is optional and records a named checkpoint at the time the event executes.
Snapshot names are unique within the interaction. `restore` selects either the
automatic `initial` snapshot or a named checkpoint.

An immediate restore applies the destination at the event time. A smooth restore
interpolates from the camera pose at `transitionStart` to the selected snapshot
at `transitionEnd`. Manual snapshots are reset when an instance restarts, then
captured again when their events execute.

Capture and restore apply only to a camera rig present in the project. A restore
to a manual snapshot must be reachable only after that snapshot was captured on
the active branch. The editor and runtime must reject missing or unreachable
snapshot references.

### Actor-relative transforms

Camera transforms are authored relative to actor poses. A transform identifies:

- an actor that anchors the camera position;
- an actor that supplies the camera focus point;
- a position offset and a focus offset;
- the coordinate space used by those offsets;
- a transition interval and easing mode.

The editor preview applies offsets to the authored actor poses. The runtime
recomputes positions from the actors' current poses while the event is active,
so the same interaction works when gameplay starts the actors elsewhere in the
world.

Supported coordinate-space choices are planned as:

- local to the position actor;
- local to the interaction's `anchorActor`;
- world axes, with the offset origin still following the selected actor.

The first choice is the proposed default. Camera state used by capture, restore,
and transforms includes position, focus, up vector, and field of view. Other
camera properties need an explicit decision before they become editable event
fields.

### Effects

Effects are timed camera events with their own parameters. They are evaluated
from interaction time so playback and timeline scrubbing produce repeatable
results.

- `shake` applies a bounded, temporary offset over the underlying camera pose.
- `orbit360` moves the camera around a selected focus or actor while keeping the
  camera aimed at the orbit center.
- `spin360` rotates the camera in place. The event needs an axis selection so a
  pan around the up axis and a roll around the viewing axis can be distinguished.

The editor should expose effect parameters such as duration, intensity, and
frequency for shake, and center, axis, and direction for orbit or spin.

## Runtime ownership

The engine camera is global to the scene, and the runtime plugin permits more
than one interaction instance. Camera control therefore needs exclusive
ownership while a camera event is active. Gameplay camera code must yield while
the interaction owns the camera. The policy for a second interaction that
requests camera ownership is still to be decided (for example, reject the
request or defer it until the current owner releases the camera).

Proposed cleanup behavior: stopping or restarting an interaction releases
camera ownership and restores the initial camera state so an interrupted camera
move cannot leak into later gameplay. An explicit `restore` event controls
normal authored returns during the timeline. Confirm this cleanup behavior
when implementation begins.

## Preview behavior

The editor's existing orbit camera stays an editing tool. Camera events move the
authored camera marker and frustum in the editor viewport. `F5` launches the
runtime preview and shows the resulting scene view through the interaction
camera. The camera rig marker itself is not required to render in that runtime
preview.

## Implementation impact

The current interaction definition format is version 16. The runtime parser
accepts only version 16 and recognizes the existing mesh-oriented event actions.
The editor event selector, validation, seeking, serialization, and preview
driver also assume the existing actions and a 3D preview camera. Implementation
will need coordinated changes to:

- the interaction definition format and runtime parser;
- runtime camera snapshot, ownership, interpolation, and effect evaluation;
- editor camera-rig authoring, drawing, event controls, validation, and seeking;
- the F5 preview driver and runtime/editor documentation.

When implemented, the project format version and `MBM_VERSION` must be updated.
Compatibility for existing version-16 interaction files should be preserved
when they contain no camera data.

## Remaining decisions

1. Define the up-axis and roll conventions for `spin360` and the available axis
   choices for all effects.
2. Choose the camera-ownership conflict policy for simultaneous interaction
   instances and specify how the runtime reports a rejected request.
3. Decide which camera properties beyond position, focus, up, and field of view
   can be authored in the first implementation.
4. Confirm whether `stop()` and `restart()` always restore the initial camera
   state, including when no authored `restore` event was reached.

## Current implementation boundary

This proposal is not implemented. At present, interaction files use format
version 16; the runtime parser does not accept camera events; the editor event
selector has no camera action; and `F5` creates a 3D runtime preview using the
editor orbit camera's current position and focus.
