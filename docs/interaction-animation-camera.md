# Interaction Animation Camera

This document describes camera authoring, preview and playback in the current
Interaction Animation Editor and `interaction_animation` plugin.

## Camera rig and editor

A project can contain zero or one camera rig. The rig is a selectable editor
entry, not a mesh actor, and does not need an entry in the runtime actor
bindings. The viewport shows its position, focus and frustum. Camera and actor
events share one ordered timeline and one event list.

The editor navigation camera remains available while authoring. View-through
mode lets the user navigate the selected camera with the keyboard and mouse.
`Add current view as camera event` creates a camera movement at the current
timeline time. `Capture camera transform` writes the view-through position and
focus into the selected camera transform event using its actor anchors and
offset space.

Scrubbing and playing the editor timeline update the camera marker and frustum.
`F5` runs the interaction through the plugin using the camera rig base pose as
the preview's initial scene camera.

## Camera events

Camera events use `action = "camera"` and share the interaction timeline and
conditional branches.

| Operation | Behavior |
|---|---|
| `capture` | Saves the current runtime camera state under a named snapshot. |
| `transform` | Moves the camera toward an actor-relative position and focus. |
| `restore` | Returns to the automatic `initial` state or a named snapshot. |
| `effect` | Applies `shake`, `orbit360` or `spin360` for a fixed duration. |

The runtime captures the live main scene camera as the `initial` snapshot when
`runtime.start` runs. A `capture` event records a named camera state and does not
move the camera. `restore` accepts `initial` or a named snapshot. The editor and
runtime validate that named snapshots exist and can be reached on the active
branch.

### Camera transforms

A transform identifies a position actor, a focus actor, position and focus
offsets, an offset space, a transition interval and an optional field of view.
The offset space is `actor` (position actor rotation), `anchor` (interaction
anchor rotation) or `world` (world axes). Offsets remain relative to the selected
actor origins.

Instant transforms apply at their event time. Smooth transforms sample the
current camera pose at `transitionStart` and reach their actor-relative target
at `transitionEnd`; the target continues following its actors after arrival.
Position, focus and field of view are interpolated. Snapshots also retain the up
vector, near plane and far plane.

### Camera effects

Effects are evaluated from interaction time. Scrubbing and playback therefore
produce the same pose at the same time.

- `shake` adds a bounded offset to camera position and focus. Its envelope
  returns the offset to zero at the effect boundaries.
- `orbit360` moves the camera around `centerActor` and points the focus at that
  actor's origin throughout the effect. It has no center offset; `focusOffset`
  fields on the effect event do not change this center. `axis = "up"` uses world
  Y and `axis = "forward"` uses the starting view direction. At the end of one
  turn, the camera returns to its starting position while still focused on the
  center.
- `spin360` rotates in place. `axis = "up"` turns the view around camera up;
  `axis = "forward"` rolls around the view direction. One turn returns to the
  starting orientation.

`restoreOnFinish` defaults to `true`. At effect completion, the camera resumes
the pose produced by other camera events. When set to `false`, the effect's
terminal pose remains until a later camera transform or restore starts; that
transition starts from the held pose.

Camera transitions and restores are evaluated before effects. Effects are then
applied in scheduled event order. `shake` can layer over a camera move, while an
overlapping `orbit360` or `spin360` can replace the camera pose. The editor's
`Diagnose events` command reports overlapping transitions and overlaps
involving orbit or spin as warnings.

## Runtime camera ownership

A camera-enabled interaction exclusively owns the scene's main camera from
`runtime.start` until it stops or reaches the end of its timeline. Starting a
second camera-enabled interaction during that period raises a Lua error.
`stop()` and `restart()` restore the live initial camera state. Natural
completion releases ownership and leaves the final camera pose in place.
