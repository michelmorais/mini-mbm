# Interaction Animation Camera Design

## Status

Camera choreography was introduced in interaction definition version 17.
Version 18 adds the `restoreOnFinish` option for camera effects. The runtime and
editor guides are the user-facing reference; this file records the decisions and
boundaries for the feature.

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
- Selecting the camera shows camera-specific properties. Camera and mesh actor
  events stay together in the same event list, ordered on the shared timeline;
  selecting a row opens the editor for that event's action and selects the
  matching camera or actor context.
- Scrubbing and playing the editor timeline update the camera marker and
  frustum. The editor's navigation camera remains available for moving around
  and inspecting the interaction.
- In view-through mode, mouse and keyboard navigation is temporary. `Add current
  view as camera event` creates a new smooth camera movement that arrives at the
  adjusted pose at the current timeline time. The new movement initially uses
  the first actor for its position and focus origins; its actor fields can then
  be changed in the event editor.
- When a camera movement event is selected, `Capture camera transform` writes
  the adjusted position and focus into that event using its actor anchors and
  offset space. The button highlights while the temporary pose has uncaptured
  changes. This mirrors the actor transform capture workflow.

## Event model

Camera events share the interaction's global timeline and conditional flow
system. The implementation uses one `camera` action with an operation:

| Operation | Behavior |
|---|---|
| `capture` | Save the current runtime camera state under a unique snapshot name. |
| `transform` | Move the camera rig toward an actor-relative pose. |
| `restore` | Restore the automatic initial state or a named snapshot. |
| `effect` | Apply a timed camera effect such as shake, orbit, or spin. |

The Lua field names and behavior are defined in
`interaction-animation-editor.md`.

### Initial and named snapshots

`runtime.start` captures the initial main-camera state automatically. A `capture`
event is optional and records a named checkpoint at the time the event executes;
it does not move the camera. Snapshot names are unique within the interaction.
`restore` selects either the automatic `initial` snapshot or a named checkpoint.

An immediate restore applies the destination at the event time. A smooth restore
interpolates from the camera pose at `transitionStart` to the selected snapshot
at `transitionEnd`. Manual snapshots are reset when an instance restarts, then
captured again when their events execute.

Capture and restore apply only to a camera rig present in the project. A restore
to a manual snapshot must be reachable only after that snapshot was captured on
the active branch. The editor and runtime must reject missing or unreachable
snapshot references.

### Actor-relative transforms

Camera transforms are authored relative to actor poses and represent movement
to a destination pose. At `transitionStart`, the runtime samples the camera's
current evaluated pose. By `transitionEnd` it reaches the actor-relative target;
for smooth events, `time` is the arrival time. The position and focus targets
continue following their actors after arrival. This is an eased interpolation of
position, focus and field of view, not an arbitrary camera path.

A transform identifies:

- an actor that anchors the camera position;
- an actor that supplies the camera focus point;
- a position offset and a focus offset;
- the coordinate space used by those offsets;
- a transition interval and easing mode.

The editor preview applies offsets to the authored actor poses. The runtime
recomputes positions from the actors' current poses while the event is active,
so the same interaction works when gameplay starts the actors elsewhere in the
world.

Supported coordinate-space choices are:

- local to the position actor;
- local to the interaction's `anchorActor`;
- world axes, with the offset origin still following the selected actor.

`actor` is the default. Camera snapshots include position, focus, up vector,
field of view, near plane and far plane. Transform events can set position,
focus and field of view; the other values are preserved and restored from
snapshots.

### Effects

Effects are timed camera events with their own parameters. They are evaluated
from interaction time so playback and timeline scrubbing produce repeatable
results.

- `shake` applies a bounded, temporary offset over the underlying camera pose.
- `orbit360` moves the camera around a selected actor while keeping the camera
  aimed at the orbit center.
- `spin360` rotates the camera in place. The event needs an axis selection so a
  pan around the up axis and a roll around the viewing axis can be distinguished.

Effects are deterministic functions of the interaction timeline. `shake` uses
duration, amplitude and frequency. `orbit360` and `spin360` support `up` and
`forward` axes. Orbit's `up` is world Y; `forward` is the starting view
direction. Spin's `up` is the camera up vector; `forward` rolls around the
viewing direction. An orbit completes one turn and returns the camera to its
starting position around the center while keeping focus on that center. A spin
completes one turn and returns to its starting orientation. `restoreOnFinish`
defaults to `true`, which resumes the underlying camera pose at the end of an
effect. When it is `false`, the terminal pose is held until a later camera
transform or restore starts; that event starts from the held pose. The flag is
optional in version 18 definitions and defaults to `true` in older definitions.

Overlapping camera transitions and overlapping effects that include orbit or
spin are reported by the editor's event diagnostics. The warning explains that
the runtime applies transitions before effects and that orbit or spin may mask
another camera motion. Warnings do not prevent playback or export.

## Runtime ownership

The engine camera is global to the scene, and the runtime plugin permits more
than one interaction instance. A camera-enabled interaction exclusively owns
the camera from start through stop or timeline completion. A second
camera-enabled interaction is rejected with a Lua error while another owns the
camera.

The runtime captures the actual scene camera at `runtime.start`, regardless of
the authored rig base. Calling `stop()` while the instance owns the camera and
calling `restart()` restore that captured state. Natural completion releases
ownership while leaving the final camera pose in place. An explicit `restore`
event controls authored returns during normal playback.

## Preview behavior

The editor's existing navigation camera stays an editing tool. Camera events
move the authored camera marker, focus spot and frustum in the editor viewport.
`F5` initializes the runtime preview from the rig base pose and runs the camera
events through the plugin. The camera marker itself is editor-only.

## Implementation impact

The interaction definition format is version 18. The runtime and editor continue
to accept version 16 projects without camera data and version 17 projects with
camera data. Camera implementation spans:

- the interaction definition format and runtime parser;
- runtime camera snapshot, ownership, interpolation, and effect evaluation;
- editor camera-rig authoring, drawing, event controls, validation, and seeking;
- the F5 preview driver and runtime/editor documentation.

`MBM_VERSION` is updated with the feature, and version-16 definitions without
camera data remain supported. The `restoreOnFinish` field defaults to `true` for
version-17 definitions and version-18 events that omit it. The camera rig is
editor data; the runtime acquires the main scene camera and captures its live
initial state.
