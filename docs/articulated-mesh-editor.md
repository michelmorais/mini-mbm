# 3D Articulated Mesh Editor

Available since **7.211.0**, in `editor/mesh_maker_articulated.lua`.
This editor works with rigid subset animations, pivots and the hierarchy of the
`.msh` format. It does not create bones or skinning weights. For skeletal
animation, use the Skeletal Animation Editor; for 2D sprites, use the
[Sprite Maker (Articulated)](articulated-sprite-editor.md).

## Open and save

In the development menu, select **Mesh Maker (Articulated)** or
**3D Articulated Mesh Editor**. Linux/macOS provide the
`mesh_maker_articulated` alias; the Windows shortcut script uses the same name.
Rebuild the launcher and reload the shortcuts after updating the repository.

```sh
bin/debug/linux_x86/mini-mbm --scene editor/mesh_maker_articulated.lua --disable_select_monitor --nosplash -w 1920 -h 1020
```

**File > Open mesh** loads an existing `.msh`. Changing files asks for
confirmation when there are unsaved changes. **Save mesh** writes to the open
file; **Save mesh as...** selects another destination. Ctrl+S saves to the
current destination. Pose previews that have not been recorded as keys are not
written to the file.

A temporary base copy preserves geometry, indices, UVs, normals, materials,
frame animations and other native data. Edits replace the articulated sections
of this copy. The editor does not convert to sprites or rebuild subsets from
Lua triangles. Textures found next to the mesh with the same file name resolve
to that path, including when the file came from another machine. Images are not
copied when saving.

## Parts and pivots

Select a frame and a part in the list. Its initial number identifies its subset.
You can also right-click in the scene; selection uses the transformed part
bounds, and the optional cyan box identifies the selected subset.
**Show selected subset** starts disabled; **Show pivot** remains enabled. For
overlapping parts, use the list to choose without ambiguity.

**Initialize missing parts** creates articulated links for subsets without a
part and places their pivots at the center of their bounds. Existing links and
clips are preserved. No new geometry is created.

Edit the pivot's XYZ position, XYZ orientation and parent, then press
**Apply part**. A small orange sphere shows the saved pivot. The orientation
defines the local axes used by articulated rotation. Invalid parents and cycles
are rejected. **Remove articulated part** removes its identity and associated
tracks, preserves the geometry and attaches its children to the previous
parent. These actions can be undone.

In the visualization panel, **Reset view** restores the initial mesh orientation,
position and zoom. The orbit gizmo also orients the camera. In the scene, left
button dragging orbits, middle button dragging moves the camera and the wheel
zooms. ImGui controls capture the mouse and do not move the camera. Rotation
uses movement events and the same sensitivity as Mesh Debug, keeping focus and
distance fixed during orbiting. During middle-button movement, vertical drag
changes only Y; horizontal drag moves X/Z according to the view orientation.
**3D Light** starts enabled in its own window, initially below Visualization.
It provides enable, ambient color, directional color, a direction gizmo with
XYZ values and a reset to engine defaults. Changes affect the preview only and
do not modify the mesh file. All panels can be closed and reopened from the
Options menu, which also provides English and Portuguese.

## Clips and keys

1. Select or add a clip in the Timeline.
2. In **Clip properties**, edit name, duration, speed, priority, looping and
   additive mode. **Apply clip properties** confirms the group; empty or
   duplicate names and durations shorter than existing keys are rejected.
3. Select the part and enable the desired channels: position, rotation and
   scale. Each channel has XYZ values. At least one channel must remain enabled.
4. Choose the time and adjust the values. **Add / update key** records the pose
   of the selected part. **Auto Key** starts disabled and, when enabled,
   records changes automatically.
5. Choose linear, ease-in, ease-out, ease-in/out, smooth or Bezier
   interpolation. Rotation uses XYZ degrees in the engine's articulated
   convention and preserves complete turns, including values greater than 360
   degrees.

Changing parts at the same time preserves drafts from the other parts. Changing
time, clip or mode, or starting playback discards unrecorded drafts.
**Initial pose** disables animation so the assembly and pivots can be inspected.
The preview plays one clip at a time; the engine still supports clip composition
through its runtime APIs.

## Graphical Timeline

The controls and operations are shared with the 2D Timeline:

- Click magenta markers; the selection becomes yellow and the part line is
  highlighted.
- Ctrl-click toggles a key in the selection. Drag an empty region to select by
  rectangle; Ctrl adds to the existing selection.
- Drag a selected key to move the group while preserving intervals.
- Copy/paste with the buttons or Ctrl+C/Ctrl+V, or duplicate the selection at
  the current time. Pasting preserves part identities and all XYZ key
  components.
- Delete the selection with the button or Delete. Ctrl+Z/Ctrl+Y undo/redo
  operations.
- **Time and snap operations** provides empty-time insertion, insertion of the
  selected segment while shifting later keys, and interval removal with a
  preview. These operations affect every track in the clip, including other
  frames.
- Time snap starts disabled, with an editable interval and FPS presets.
- Ctrl+wheel zooms the ruler around the cursor; middle drag navigates
  horizontally; the wheel alone scrolls the tracks. **Fit clip** shows the
  entire duration.

Time collisions on the same track, destinations outside the clip and pastes to
incompatible parts or channels are rejected. When changing frames, the Timeline
shows the parts for that frame; keys from other parts remain in the file.

## Mesh Debug

The **Articulated Animation** section of Mesh Debug now only plays existing
clips. Selecting a clip in the combo starts its playback and disables the
previous one. Play restarts, Pause pauses and Stop disables articulated
animation. Authoring controls and the pivot window were removed from that
editor.

## Preview, performance and validation

`meshDebug:loadMeshPreview(mesh, path)` loads a private mesh outside the shared
cache. The tool keeps the temporary file while the preview exists and releases
its buffers when it is replaced. Game `mesh` objects do not receive a special
editor method.

Loading, serialization and preview reconstruction occur only when inputs change,
with rebuilds limited to one every 80 ms. The ruler and markers use cached
geometry; a stopped Timeline does not continuously seek. Subset bounds are read
when the file opens. During playback, markers evaluate only the required parts
and their parents.

The lighting test exercises enable, colors, direction, reset and the absence of
idle lighting updates without depending on external assets.

Available tests:

```sh
bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/articulated_mesh_pose_test.lua
bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/articulated_mesh_view_test.lua
timeout -s KILL 30 bin/debug/linux_x86/mini-mbm --scene src/test-lib/articulated_mesh_light_smoke.lua --disable_select_monitor --nosplash -w 1280 -h 800
timeout -s KILL 40 bin/debug/linux_x86/mini-mbm --scene src/test-lib/articulated_mesh_editor_smoke.lua --disable_select_monitor --nosplash -w 1920 -h 1020
timeout -s KILL 30 bin/debug/linux_x86/mini-mbm --scene src/test-lib/articulated_mesh_playback_smoke.lua --disable_select_monitor --nosplash -w 640 -h 480
```

The integration test uses the local example
`/home/michel/Downloads/Bocao.msh` (12 subsets/parts, `gears` and `bite` clips)
and its `bocao.png` texture. These assets are not distributed in the repository.
The test checks XYZ editing, complete turns, part initialization, hierarchy,
copy/paste, undo/redo, export/reload and geometry preservation. The pure test
covers quaternion convention, masks, hierarchy, per-part drafts and idle
stability. The playback test checks the Mesh Debug combo/controls, list caching
and disabled controls.

### Completed validation

| Platform | Evidence |
|---|---|
| Linux/OpenGL ES | Build, automated pose, camera, lighting, playback and integration tests with `Bocao.msh`, plus visual inspection. |
| Windows | Manual Mesh Maker (Articulated) testing completed by the user, with confirmed operation. |
| macOS | Manual Mesh Maker (Articulated) testing completed by the user, with confirmed operation. |

The Windows and macOS confirmation refers to the 3D editor with the final
camera, selection, pivot and lighting-window changes. The graphics backends used
in those manual tests were not specified; this does not represent a test matrix
of all available backends.

There are no known implementation or validation tasks recorded for this
delivery. Limitations described in this guide, such as subset-bounds selection
and one previewed clip at a time, remain part of the current scope.
