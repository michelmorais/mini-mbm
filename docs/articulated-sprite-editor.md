# 2D Articulated Sprite Editor

First implementation: 7.203.0. This guide describes the delivered behavior,
limitations, validation and remaining items of the editor.

The editor uses rigid subsets, pivots and the engine's articulated hierarchy. It
does not use bones, weights or skinning. The exported `.spt` preserves
articulated clips and keys, played with `sprite:playArticulatedAnimation()`.

For 3D `.msh` meshes, use the [Mesh Maker (Articulated)](articulated-mesh-editor.md).

## Open

In the development launcher, select **Sprite Maker (Articulated)**. The entry
is available on Linux, macOS and Windows. The main script is
`editor/sprite_maker_articulated.lua`; CMake aliases and the Windows shortcut
use `sprite_maker_articulated`. After updating the repository, rebuild the
launcher so the menu uses the new path and reload the generated aliases.
Direct invocation from the repository root:

```sh
bin/debug/linux_x86/mini-mbm --scene editor/sprite_maker_articulated.lua --disable_select_monitor --nosplash -w 1280 -h 800
```

## Cut and assemble

1. Use **Add image** to select one or more files in the same window. Images are
   added together; the last one is selected for cutting. You can switch between
   them in the source list and undo the batch inclusion as one action.
2. Drag on the original image to select a rectangular region. X, Y, width and
   height fields also define the selection numerically. Use **Select entire
   image** to fit the yellow rectangle to the current image; this only changes
   the selection and does not create or replace pieces.
3. In **Cut shape**, choose rectangle, circle, capsule, torus or alpha contour.
   Without alpha, adjust the triangle budget. With alpha, use contour
   simplification tolerance.
4. To combine a shape with visible pixels, enable **Combine with alpha (PNG)**.
   **Preserve holes** and **One subset per region** start enabled. Disabling the
   second option groups regions into one subset. The initial alpha threshold is
   16 and can be adjusted to avoid tiny pieces made from nearly transparent
   pixels.
5. Click **Create pieces**. Each piece starts centered in the assembly.
6. Select a piece in the list or viewport and drag it into position. The initial
   pose also provides numeric position, depth, rotation, scale and pivot.
   **Drag pivot only** changes the pivot without moving the geometry. The
   magenta marker shows the selected pivot.
7. Choose the parent in the list and use the order controls to organize the
   subsets. Changing the parent preserves the initial pose stored in asset
   coordinates.

The middle mouse button moves the camera; the wheel controls zoom. Under
**Options**, the original image can be hidden, window movement can be enabled,
and the language can be changed.

The capsule has linked or independent ends and an option to preserve circularity.
Its height and radii define the central segment. The torus has adjustable inner
ratio and hole offset.

The triangle budget is approximate and appears only without alpha cutting. With
alpha, the final count depends on the contour, holes and simplification
tolerance; there is no automatic adjustment or hidden budget refinement. With
alpha, all shapes hide the budget. Circle, capsule and torus use fixed detail
for the intersection shape, independent of the non-alpha budget.

## Edit pieces

Enable **Edit contour points**, choose the contour and drag its points in the
original image. Buttons insert a point after the selected point or remove it.
Invalid contours do not replace the last valid geometry. Existing holes can also
be edited. Imported `.spt` geometry provides vertex and UV fields.

**Regenerate piece** applies the current parameters and replaces manual cut
adjustments. Pivot, assembly, identity and animations remain associated with the
piece. Undo restores the previous geometry.

The duplication actions are **Duplicate piece** and **Duplicate with animation**.
**Delete piece** keeps its children attached to the previous parent;
**Delete hierarchy** also removes descendants. These operations participate in
undo/redo history, available from the menu or Ctrl+Z / Ctrl+Y.

## Animate

Use **Add clip** and open **Clip properties** to set name, duration, speed,
priority, looping and additive mode when needed. To change the name, edit
**Clip name** and click **Rename** beside it. The field may be empty while
typing; the change is applied only by the button, with a non-empty name that
does not duplicate another clip. Switch between **Initial pose** and
**Animation**.

The Timeline identifies the **Selected piece**. When the piece or time changes,
the fields load the corresponding track transform interpolated at the current
time; pieces without a track start at position/rotation zero and scale one.

Adjust position, rotation, scale and key interpolation. With **Auto Key** off,
temporary preview data belongs to the piece and time being edited. Changing
pieces at the same time preserves previews from the other pieces without
transferring their values. **Add / update key** records only the selected piece
in one reversible action. The Timeline warns about unrecorded previews.
Changing time, clip or mode, or starting playback discards those previews and
restores recorded keys. Loading an existing key discards the preview for that
piece; previews from other pieces at the same time remain.

**Auto Key** starts disabled; when enabled, it records changes to the selected
piece at the current time. Editing a transform during playback pauses the
animation.

Since 7.210.0, the Timeline provides a ruler and tracks per piece, following the
3D Skeletal Animation Editor controls. Piece/key properties are on the right in
wide windows and below the tracks in narrow windows. The clip list is a combo;
**Clip properties** collapses less frequent settings.

- Click magenta markers to select the piece and load the key. Selected keys turn
  yellow; the active piece line is highlighted.
- Ctrl-click toggles a key selection. Drag an empty region to select multiple
  keys; Ctrl adds to the selection. Drag a selected marker to move the group
  while preserving intervals. The change is recorded only when the mouse is
  released.
- Click/drag the ruler to set the current time (red line). Ctrl+wheel zooms at
  the cursor; middle drag navigates horizontally. The wheel alone scrolls the
  tracks. **Fit clip** restores the full-duration view.
- **Copy keys** / **Paste here** preserve pieces, channels, transforms,
  interpolation and relative intervals; the first copied key aligns to the
  current time. **Duplicate here** does the same with the current selection.
  Ctrl+C / Ctrl+V work when the Timeline is focused and no field is being
  edited. **Delete keys** (or Delete) removes the selection.
- Under **Time and snap operations**, **Insert copied segment** copies the
  selected segment, shifts later keys on all tracks and increases clip duration.
  It includes a small boundary margin so the last copied key does not overlap
  the first shifted key and requires selection at distinct times.
- **Insert empty time** shifts keys from the playhead without creating new
  poses. The removal preview shows the region and the number of affected keys;
  **Remove interval** deletes keys in that region, shifts later keys and
  reduces duration. The start belongs to the removed interval and the end is
  preserved.
- **Time snap** starts disabled and offers an editable interval and
  24/25/30/50/60 FPS presets for positioning time and dragging keys.

Pasting/duplicating requires existing pieces in the current frame and compatible
channels. Pasting or moving outside the duration, or over an existing key on the
same track, is rejected without replacing data. Editing operations participate
in Ctrl+Z / Ctrl+Y. The clipboard remains available when changing clips but is
cleared when loading another project. Unrecorded previews are discarded when
keys are changed by these operations.

The numeric key list also allows selecting an existing pose, deleting it or
moving it to another time. The **Interpolation** combo provides the engine's
existing modes: linear, ease-in, ease-out, ease-in/out, smooth (smoothstep) and
Bezier with controls. Property and key fields use compact widths. Ruler and
marker geometry is rebuilt only when data, selection or view changes; moving the
playhead alone does not rebuild it.

**Onion skin** starts disabled. When enabled, it shows transparent silhouettes
1/12 of a second before and after the current position. During playback,
silhouettes update at 12 Hz; the main animation is executed by the engine.

## Import Spriter animations (SCML)

Since 7.206.0, **File > Import SCML (Spriter)** opens the `.scml` file and
resolves referenced images in its subfolders. Import replaces the current
project; save changes before importing. A composite image or atlas is not
required as input. The traditional Sprite Maker retains its static import.

Each animation receives a base frame with rigid subsets and an articulated clip.
Selecting the clip in the Timeline also selects its frame. The editor opens in
**Animation** mode; use **Play** or the time bar and edit piece keys. The source
image starts hidden for this import and can be shown under Options.

The importer resolves pivots, inherited transforms, mirrored scales, rotation
direction, duration and looping. Mainline and timeline curves (linear, stepped,
quadratic, cubic, quartic, quintic and Bezier) are evaluated during import. The
resulting transforms are sampled at 60 Hz into TRS keys with linear runtime
interpolation, including original key boundaries. This is a temporal
approximation of Spriter curves; SCML is not evaluated every engine frame. The
bone hierarchy becomes independent piece tracks without importing bones or
skinning. The base preserves unrotated cutouts at pivot positions; rotated
assembly is applied by the clip keys.

Image and order changes create subset variants. The inactive variant uses zero
scale; keys near the transition prevent it from gradually appearing between
samples. This transition has a small interpolation window, normally 0.05 ms,
within the engine time tolerance. In Initial pose mode, variants remain visible
for editing. SPT continues to use 16-bit indices.

Animated partial opacity cannot be represented by TRS tracks and prevents
import with a message; zero opacity is treated as a hidden piece. Object types
other than sprite/bone are unsupported. Character maps, audio, events and
Spriter metadata are not converted. The `.asprite` keeps cutouts and source
references for continued authoring; SCML export is not provided.

For `FW_Hero_1.scml`, the result is **8 clips, 8 base frames and 27 images**:
Walking, Running, Jumping, Crouching, Attack, Attack_No_Weapon, Hit and Die.
Die does not loop. The traditional importer generates the same 62 static frames.

To reproduce the exported SPT in the game, select the base frame and clip:

```lua
hero:setAnim('Walking')
hero:playArticulatedAnimation('Walking')
```

Frame animations named after the clips select only their base frame. This
association is recovered when the SPT is reimported into the editor.

Interpolation reference: [Spriter SCML](https://www.brashmonkey.com/ScmlDocs/ScmlReference.html).

## Project and binary

- **Save project** writes an `.asprite` with authoring data, shapes, contours,
  images, assembly and animations. By default, images are copied to a
  `<project>.asprite.assets` directory, preserving their names and using
  relative references. Duplicate names receive suffixes, such as
  `Hammer_2.png`, without overwriting another image. Existing copies of
  identical content are reused on subsequent saves. Older projects that already
  reference `image_1.png` remain compatible, but cannot recover the lost
  original name.
- **Import SPT** recovers available frames, geometry, textures and articulated
  data. The editor works on one frame at a time. Shape parameters that do not
  exist in the binary are not reconstructed as if they were the originals.
- **Export SPT** uses the existing v11 format. Frames must contain pieces. The
  export keeps references to the images used; distribute those images with the
  game as well. Saving the project with copied images helps organize and move
  resources, but does not embed images in the `.spt`.

## Current validation and limits

Geometry/model tests were run, including one hundred synthetic alpha masks;
engine tests covered export/reimport, two frames, hierarchy, pivots, equal image
names, project handling and independent playback; repeated preview rebuilds and
visual cut inspection were also performed with `boy-parts.png`.

Automated tests:

```sh
bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/articulated_sprite_editor_test.lua
bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/articulated_sprite_scml_test.lua
bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/articulated_sprite_pose_test.lua
timeout -s KILL 15 bin/debug/linux_x86/mini-mbm --scene src/test-lib/articulated_sprite_startup_smoke.lua --disable_select_monitor --nosplash -w 1280 -h 800
timeout -s KILL 20 bin/debug/linux_x86/mini-mbm --scene src/test-lib/articulated_sprite_editor_smoke.lua --disable_select_monitor --nosplash -w 1280 -h 800
```

The startup test uses the real launcher and checks initialization before opening
panels. The integration test separately exercises project and animation flows.

This version's alpha reading is specific to PNG. Other accepted texture formats
can be used with shapes without alpha extraction. Geometry import supports
triangles, triangle strips and triangle fans; line and point primitives are not
part of this cut flow.

The interface was run and inspected on Linux/OpenGL ES. The user also confirmed
manual operation on Windows and macOS after the required Windows adjustments.
Those validations are complete for the tested scenarios and do not represent
coverage of every backend and flow combination. `FW_Hero_1.scml` import was also
confirmed by the user.

Previews use `meshDebug:loadSpritePreview(sprite, path)` and private meshes,
without accumulating versions in the global mesh cache. Loading belongs to the
Mesh Debug tooling API; game sprites continue to use `load`. Cutting,
triangulation and export occur when requested or when their data changes.
Rebuilds during drags are limited to one every 80 ms; an idle editor does not
continuously rebuild assets or seek.

The pure SCML test uses a synthetic file and accepts an optional path to
`FW_Hero_1.scml` as its first argument. `articulated_sprite_scml_smoke.lua` uses
the local example in `/home/michel/Downloads/SpriterFile`, exports/reimports the
SPT and walks through its eight clips in the engine, checking that preview
geometry is not continuously rebuilt during playback. The example images are
not distributed with the repository.

## Remaining items

### Implementation

- [ ] Adjust the initial circle budget to **5 triangles**, as agreed. Currently,
  selecting circle starts the budget at **12**; the control already allows it to
  be reduced to 5. The budget remains approximate and is shown only when alpha
  cutting is disabled.
- [ ] Offer direct vertex editing for geometry created in the editor, including
  internal triangulation vertices. Currently, those pieces offer contour editing;
  vertex and UV fields are available only for geometry imported from SPT.

### Validation

- [ ] Complete a manual pass through the authoring flow: cutting, assembly,
  hierarchy, duplication/deletion/reordering, Auto Key, onion skin, undo/redo
  and export. Existing manual tests do not cover this entire sequence.
- [ ] Move a project together with its image directory and verify reopening via
  relative paths. The current automated test checks save/reopen and equal image
  names, but not moving the directory.
- [x] Validate operation on **Windows and macOS**. Manual tests were completed
  and confirmed by the user, including the required Windows adjustments. Local
  automated validation remains on **Linux/OpenGL ES**.

The `articulated_sprite_pose_smoke.lua` test exercises switching between Hammer
and Spin, separate previews, per-piece recording, Auto Key, undo and the absence
of continuous rebuilds while the Timeline is idle.

The pure `articulated_sprite_timeline_test.lua` test covers copying, group
movement, time insertion/removal and atomic collision rejection. In the engine,
`articulated_sprite_timeline_smoke.lua` simulates ImGui input returns to select
and drag markers and use Ctrl-click, checks undo, cross-piece clipboard,
SPT export/reimport and idle cache stability. This simulation does not replace
a manual mouse pass.
