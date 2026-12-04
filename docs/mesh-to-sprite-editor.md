# Mesh to Sprite

**Mesh to Sprite** converts 3D mesh animations into 2D `.spt` sprites together
with PNG images. It is available from the desktop launcher menus.

Example invocation from the repository root on Linux:

```sh
bin/debug/linux_x86/mini-mbm --scene editor/mesh_to_sprite_editor.lua \
  --disable_select_monitor --nosplash -w 1400 -h 1000
```

The editor requires Lua and ImGui (`-DUSE_ALL=1`). On Windows and macOS, use
the launcher or the platform executable with the same script.

## Usage

1. Under **Load / replace mesh**, choose an `.msh` or `.mbm` file.
2. Select the static animation, its mode and the frame interval. In paused mode,
   choose the base frame. Under **Combine with**, choose None, Articulated or
   Skeletal and the corresponding clip. When Skeletal is selected, choose the
   weight profile used for the captured deformation; `default` is the canonical
   profile. Choose `Base` to play that clip as the main skeletal animation, or
   `Additive` to layer it over a separate **Base skeletal clip**. For ChompBot, choose **bite**, the
   second articulated animation. When an animation is selected, the output name
   uses the combined clip name, or the static animation name when there is no
   combination. The suggestion is limited to 31 bytes without cutting UTF-8
   characters and can be edited before capture. Reopening the project preserves
   the custom name.
3. Adjust the capture interval and frame count. **Loop** is initialized from the
   repeat mode of the selected animation, for example disabled for ChompBot/
   bite, but can be changed manually and is preserved when reopening. It
   controls repetition of the preview and exported sprite. When enabled, the
   final endpoint is excluded; when disabled, both endpoints are included when
   there is more than one frame. Each sprite frame's display duration can be
   edited separately.
4. Adjust mesh position, rotation in degrees and scale. **Animate mesh
   transform** enables final position, rotation and scale values interpolated
   during preview and capture. The two right-side panels independently control
   camera orbit and lighting. The camera provides position, focus, distance,
   roll and clipping planes; the light provides direction, ambient color,
   directional color and point-light position, radius and color.
5. Under **Image options**, adjust PNG width and height in pixels, frame size in
   engine units, pivot and RGBA background. **Frame follows image** starts
   enabled; disabling it allows frame width/height to be edited independently of
   image resolution. **Keep image aspect ratio** also starts enabled and adjusts
   the other frame dimension. Disabling it allows stretching, indicated by a
   warning when the proportions differ. Alpha zero produces a transparent
   background.
6. **Show pivot** draws a yellow point in previews without writing it to the
   images. The default `(0.5, 0.5)` is the center; X grows from left to right
   and Y from top to bottom, between 0 and 1. The checkerboard and point belong
   only to the interface.
7. Use the timeline to inspect the pose and **Capture frames** to generate the
   sequence. Capture can be cancelled. Changes that affect the image invalidate
   the previous capture.
8. Review frames with the selector and use **Export sprite**. The dialog
   suggests the mesh name with the `.spt` extension and reuses the chosen
   destination until the mesh is replaced. The validated `.spt` is accompanied
   by uniquely named PNGs in the same directory. Keep this set together when
   moving the sprite to the game. The second preview plays the effectively
   reloaded sprite.

The preview occupies the available central area and adapts to the window size.
The live image preserves the PNG aspect ratio; the captured frame is shown at
the frame aspect ratio so stretching is visible. The exported-sprite preview
represents the latest export.

Changing frame size or pivot does not require recapture: the new values are used
on the next export. Changing image resolution requires a new capture.

**Project** is a top menu with New, Open, Save and Save As, including Ctrl+N,
Ctrl+O and Ctrl+S. These commands confirm before discarding changes. The
Language menu switches between Portuguese and English.

## Project and dependencies

The project schema is version 5. The `.mesh2sprite` file contains a versioned
Lua recipe with animation selection, sampling, transform, camera, lighting,
skinning, skeletal weight profile and base/additive playback mode, resolution, background, pivot and output options. It does not contain
captured images or the original mesh. It can be saved before capture.

When saving, references inside the project directory are relative; other paths
remain absolute. When reopening, relative paths are resolved from the project.
The mesh and its textures remain required. A mesh signature can warn when the
source content changes; external textures have no independent signature. If the
source cannot be loaded, the recipe remains open and the replace-mesh button
can locate another source. Review the selections after replacing the source.

Intermediate PNGs are temporary and are removed when recapturing, changing
projects or exiting normally. Final PNGs are permanent `.spt` dependencies.
Re-exports use new names to preserve the previous export until the new file is
published; images from old exports are not deleted automatically.

## Animation and rendering

Static animation selects a mesh frame. The editor freezes that frame with
`setIndexFrame` and positions the articulated/skeletal player at the matching
time. In Additive mode, the selected base skeletal clip and overlay clip are
sampled at the same capture time. Combination follows the engine renderer, including asset and backend
constraints. Static modes are Paused, Growing, Growing Loop, Decreasing,
Decreasing Loop, Recursive and Recursive Loop.

Animated transformation is applied to the whole mesh and combined with the
existing static/articulated/skeletal animation. Interpolation is linear on each
axis: position and scale use their usual units, and rotation uses degrees
without choosing the shortest angular path. Thus 0 to 180 makes a half turn and
0 to 720 makes two turns. The first frame uses initial values and the last uses
final values. With **Loop**, the internal animation still excludes the final
instant, but the transform reaches its destination at the last sampled instant
and the preview keeps that value until restarting; initial/final poses should
match if a seamless return is desired. Captures with one frame or zero duration
use the initial transform. The two black/white passes of a frame share exactly
the same pose and transform.

The selected interval uses seconds from playback start. Articulated clips apply
their clip speed; skeletal animation uses its default speed. Recursive mode
traverses the sequence in both directions without repeating endpoints. A
single-action capture preserves the final clip pose instead of replacing it with
the first pose because of looping. Additional layers and automatic root-motion
application are disabled. The displacement present in the pose is preserved.

On OpenGL ES, the render target prefers 24-bit depth (GLES 3 or
`GL_OES_depth24`) to preserve occlusion of nearby surfaces such as the ChompBot
rod and gear. Devices without support or with an incompatible framebuffer keep
the 16-bit fallback. In that case, a very close clipping plane can cause depth
fighting; bringing the clipping planes closer to the mesh range improves
precision without changing culling.

The render target uses perspective and the same camera for the entire sequence.
Pivot and canvas do not change per frame. **Fit source bounds** uses bounds
provided by the asset with padding; these may be physics bounds and may not
cover every animated pose. Check the complete interval in the preview and adjust
focus/distance when necessary.

Meshes are loaded with default shaders capable of lighting, allowing light to be
enabled or disabled without losing shader classification. Changing the skinning
method recreates the instance because that choice is made at load time.
Materials and textures come from the original asset. Custom shaders remain
subject to their own lighting rules; time-advancing shader effects do not have
deterministic sampling in this editor.

Capture freezes the pose before rendering and reads pixels on the next logic
call, after the corresponding render pass. For backgrounds with alpha below 1,
it renders over black and white and reconstructs color/opacity into a
non-premultiplied-alpha PNG. This avoids darkening semitransparent edges when
the sprite is used. The reconstruction assumes standard alpha compositing;
additive or other blend modes require separate review. Capture does not depend
on editor FPS. When idle, the target is disabled: there is no continuous seek,
GPU readback or asset reconstruction. During playback and capture, only required
updates run.

## Limits

The editor works with one mesh and one direction per project, up to 4096 frames
and a resolution from 8 to 4096 pixels per axis, additionally limited to an
estimated 1 GiB of uncompressed RGBA data. Render-target creation depends on
actual GPU capability. Export uses a uniform rectangular canvas per frame. The
editor does not provide atlases, individual cropping, automatic framing from the
union of poses, shadows, post-processing, material editing or multiple
directions in one project.

## Tests

Automated tests cover:

| Test | Coverage |
| --- | --- |
| `src/test-lib/mesh_to_sprite_project_test.lua` | Project validation and compatibility, sampling, UTF-8 names, frame aspect ratio, transform interpolation and alpha reconstruction |
| `src/test-lib/mesh_to_sprite_smoke.lua` | ChompBot/bite, Lorekeeper, static animation, alpha, lighting, capture and export, frame navigation, pivot, frame size, transforms, persistence, cancellation and editor idle |
| `src/test-lib/sprite_maker_import_smoke.lua` | CCW sprite import, preview rendering, duplication and Sprite Maker save/reopen |
| `src/test-lib/mesh_to_sprite_depth_smoke.lua` | ChompBot occlusion at 512 x 512 and preview stopping without looping |

Run from the repository root. Linux examples:

```sh
bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/mesh_to_sprite_project_test.lua

timeout -s KILL 40 bin/debug/linux_x86/mini-mbm \
  --scene src/test-lib/mesh_to_sprite_smoke.lua \
  --disable_select_monitor --nosplash -w 1280 -h 1000

timeout -s KILL 25 bin/debug/linux_x86/mini-mbm \
  --scene src/test-lib/sprite_maker_import_smoke.lua \
  --disable_select_monitor --nosplash -w 1280 -h 1000

timeout -s KILL 20 bin/debug/linux_x86/mini-mbm \
  --scene src/test-lib/mesh_to_sprite_depth_smoke.lua \
  --disable_select_monitor --nosplash -w 1280 -h 1000
```

`mesh_to_sprite_depth_smoke.lua` uses ChompBot at 512 x 512 and compares the
same pose with near clipping planes 0.1 and 10, checking occlusion and stopping
the preview without looping. It requires a 24-bit-depth render target; the
16-bit fallback does not meet this precision test.

For automated execution, configure `-DUSE_MISSING_DIALOG_FOR_FILES=0`. Check
logs and success markers, as well as the exit code:
`MESH TO SPRITE PROJECT TEST OK`, `M2S SMOKE OK`, `SPRITE IMPORT OK` and
`M2S DEPTH OK`. Graphics tests also print `FAIL` markers on errors.

Final capture-test artifacts remain in a temporary directory for inspection,
with the path printed as `M2S ARTIFACT`. The tests use
`src/test-lib/test_temp_path.lua`: `MBM_TEST_TMPDIR` selects an existing,
writable directory. Without this override, the helper uses `TEMP`/`TMP` on
Windows or `TMPDIR` on Unix; if those variables are absent, it uses the current
directory on Windows and the directory returned by `os.tmpname()` on Unix.

On Windows, use the platform executables and a runner timeout instead of the
Unix `timeout` command. Graphics tests also have an internal time limit.
