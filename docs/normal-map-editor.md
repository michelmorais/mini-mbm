# Normal Map Generator

This independent editor shares Lua modules with Image Mesh and MeshDebug. Image
Mesh can preserve geometric relief while adding a normal map and provides
**Residual detail (front)**, an approximation based on the difference between
processed height and the final mesh surface.

The reusable modules `normal_map_residual.generate` and
`normal_map_baker.generate` rasterize triangles, preserve signed float
differences and return RGBA results. Their domains contain image dimensions,
crop origin, physical dimensions and normalized-height scale. Vertices contain
UVs and, for tangent baking, normals and tangent data. These modules are pure
Lua, yield through `tick` and do not depend on ImGui or the engine.

Image Mesh also provides **Automatic triangle target** and **Detail separation
(px)**. Automatic targeting can enable QEM simplification and searches
separation radii of 0/1/2/4/8/16/32 px when residual and compensation are
active. The manual radius, method and ratio remain preserved. See the
[Image Mesh](image-mesh-editor.md#normal-map-relief) limitations.

## Usage

Select **Normal Map Generator** in the desktop launcher, or run:

```sh
./bin/debug/linux_x86/mini-mbm --scene editor/normal_map_editor.lua \
  --disable_select_monitor --nosplash -w 1180 -h 800
```

1. Open an image; luminance or one channel is interpreted as height.
2. Adjust levels, curve, inversion, smoothing and strength.
3. Select the `+Y/-Y` convention and edge handling.
4. Compare original, height, normals and lit surface. Azimuth and elevation
   move the light; the normal-map option compares against a flat surface.
5. Export a PNG at source resolution or save a `.normalmap` project containing
   source and parameters.

Dialogs suggest `stone_normal.png` and `stone.normalmap` for `stone.png`.
Export remains PNG regardless of source extension. Existing project paths are
used as the next suggestion and names can be edited.

The preview is at most 384 pixels on its largest axis and uses nearest
center-of-pixel sampling. Details below that resolution may differ from export.
The project references rather than embeds the source image, so moving or
changing it can prevent reopening or change the result. Sources below the
project directory are stored with relative paths.

Preview lighting is a CPU reference on a flat surface with diffuse directional
and ambient light. It is not a complete simulation of the engine's 3D material.
No geometry, silhouette or collision changes. Dark source colors can produce
unwanted cavities; inspect height before exporting.

## Reusable modules

All modules are in `editor/`. They are independent of ImGui and scene globals.

| Module | Contract |
|---|---|
| `height_map_source` | Validates RGBA8 input, copies options and builds compact float height rows |
| `normal_map_generator` | Generates a result or starts a cooperative job |
| `normal_map_preview` | Lights existing normals and creates private GPU preview slots |
| `normal_map_panel` | Edits generator options and reports changes inside an ImGui window |
| `normal_map_project` | Saves and loads source/options with validation |
| `normal_map_editor` | Independent scene and engine callbacks |

Example generation without the interface:

```lua
local Height = require 'height_map_source'
local Generator = require 'normal_map_generator'
local bytes, w, h = mbm.readImagePixels('/absolute/source.png')
assert(bytes, w)
local image = Height.image(bytes, w, h)
local job = Generator.start(image, {strength=2, blur=3, convention='+Y'})

job:step(0.006)
if job.state == 'completed' then
    local result = job.result
    assert(mbm.writeImagePixels('/absolute/normal.png',
        result.bytes, result.width, result.height))
elseif job.state == 'failed' then
    error(job.error)
end
```

Results contain `bytes`, `heightBytes`, `diffuse`, `width`, `height` and an
`options` snapshot. Jobs expose `state`, `progress`, `result`, `error`,
`step(seconds)` and `cancel()`. States are `running`, `completed`, `failed` and
`cancelled`. These are cooperative coroutines, not threads. Cancellation
discards the coroutine and result. Treat input images as immutable.

## Conventions and filters

- Images use RGBA bytes from 0 to 255, top-to-bottom rows, a 16,777,216-pixel
  limit and a 16,384-pixel-per-axis generator limit. Missing alpha becomes 255.
- Luminance uses weights 0.2126 / 0.7152 / 0.0722 on encoded channels; no sRGB
  to linear-light conversion is applied.
- Height is normalized between black and white, clamped to `[0,1]`, raised to
  the curve and optionally inverted. White must be greater than black.
- Smoothing uses a separable alpha-weighted box filter. Radius is expressed in
  source pixels and scaled to preview resolution.
- Normals use central differences. Strength 1 represents height amplitude of
  `max(1,min(width,height)-1)/32` output pixels; this is not a world unit.
- The normal points toward `+Z`; `+Y` points up in the image. `-Y` inverts only
  green. Use the same convention in the material.
- Transparent pixels produce a neutral normal, while transparent neighbors of a
  visible pixel use their center height. Original alpha is preserved.
- `clamp` repeats the edge; `repeat` samples the opposite side. Repeat does not
  make a discontinuous source seamless automatically.
- Exported PNG contains encoded vectors without lighting or color correction;
  neutral is approximately `(128,128,255)`.

Accepted options are `channel` (`luminance/r/g/b/a`), `black` and `white`
(`0..1`), `curve` (`0.1..8`), `invert`, `blur` (`0..32`), `strength` (`0..16`),
`convention` (`+Y/-Y`) and `edge` (`clamp/repeat`).

## Persistence, resources and cost

The project is a versioned text format with a hexadecimal-encoded source path
and key/value pairs. `save` requires an absolute source path. Opening does not
execute Lua and rejects unsupported versions, invalid keys/values and files over
16 KiB. Caches, jobs and GPU handles are not persisted.

The editor waits 150 ms after changes before generation and cancels previous
jobs. Changing light reuses the generated normal. Four temporary slots (original,
height, normal and lit) are reloaded in place, avoiding cache growth. Changing
source or closing releases GPU images and removes temporary files.

Use `preview:clear()` when closing. `textureInfo:reload/release` affects shared
textures; only private temporary paths should be used in this flow. File
reading, final concatenation, PNG encoding and upload are synchronous, so large
images can still pause those stages.

## Validation

```sh
./bin/debug/linux_x86/lua-5.4.1.exe src/test-lib/normal_map_generator_test.lua
timeout -s KILL 15 ./bin/debug/linux_x86/mini-mbm \
  --scene src/test-lib/normal_map_launcher_smoke.lua \
  --disable_select_monitor --nosplash -w 1180 -h 800
timeout -s KILL 35 ./bin/debug/linux_x86/mini-mbm \
  --scene src/test-lib/normal_map_editor_smoke.lua \
  --disable_select_monitor --nosplash -w 1180 -h 800
```

The graphics test requires a display and `USE_MISSING_DIALOG_FOR_FILES=0`.
Check `NORMAL MAP LAUNCHER SMOKE PASS` and `NORMAL MAP EDITOR SMOKE PASS` and
inspect logs; engine exit code alone does not prove the absence of Lua errors.
Coverage includes ramps, inversion, transparency, repeat, 1x1 images,
independent jobs, cancellation, projects, lossless PNG, write failure, GPU
reload/release, rendered preview and no generation/upload during idle time.

Desktop validation covers Linux/GLES, Windows/OpenGL ES/DX9/DX11 and macOS/
Metal. Mobile platforms are outside editor coverage. Manual clicks, drags,
shortcuts and native dialogs are not automated by the smoke tests.

### Windows (MSVC Debug/Win32)

Coverage includes build, launcher, generator, Image Mesh and MeshDebug on all
three backends. The OpenGL ES build must link `libEGL.dll.lib` and
`libGLESv2.dll.lib` in `core_mbm`; copying DLLs to the output is insufficient.
Use a desktop session with device access for graphics tests and do not mix DLLs
from different backends.

The missing-file dialog can be disabled only in test builds with
`MbmMissingDialogForFiles=false`. Use the platform's Visual Studio solution and
run `normal_map_editor_smoke.lua`, `normal_map_launcher_smoke.lua`,
`image_mesh_normal_map_smoke.lua` and `mesh_debug_normal_generator_smoke.lua`.

### macOS (Metal Debug/arm64)

The verified configuration uses Apple M4, arm64, Retina 2x, Debug, normal
mapping enabled, four compiled lights and `MTL_DEBUG_LAYER=1`.

```sh
cmake -S . -B build/macos_debug -DPLAT=MacOs -DUSE_ALL=1 \
  -DUSE_MISSING_DIALOG_FOR_FILES=0 -DCMAKE_BUILD_TYPE=Debug
cmake --build build/macos_debug -j 8
```

Metal is the default backend. The editor, Image Mesh and MeshDebug smoke flows,
Metal resource validation and manual Retina UI flows are covered. The runtime
matrix does not include macOS/OpenGL ES, Intel or Release builds. Native reports,
logs and captures are written by `run-normal-map-tests.py` to its selected output
directory.

## Image Mesh integration

Image Mesh reuses `normal_map_generator` and `normal_map_panel` through
`image_mesh_normal_map.lua`. Height comes from Image Mesh's native rasterizer,
without duplicating channel and level controls. The result is applied to front
and sides by mesh strip or repeated texture, with per-surface tangents and
runtime lighting. See the
[flow, persistence and export](image-mesh-editor.md#normal-map-relief).

Integration test:

```sh
timeout -s KILL 135 ./bin/debug/linux_x86/mini-mbm \
  --scene src/test-lib/image_mesh_normal_map_smoke.lua \
  --disable_select_monitor --nosplash -w 1180 -h 800
```

Expected marker: `IMAGE MESH NORMAL PASS`. `ime_generation_cancelled` belongs to
the intentional cancellation case.

## MeshDebug generation

The **Generate normal map** tree complements the material and tangent
preparation panel. **Generate and apply** starts a cooperative job, keeps the
current mesh while processing a copy and publishes the result only when done.
Cancellation and failures do not apply the copy. Other editor operations are
held during the job; pixel reads, PNG saving and native tangent preparation have
synchronous stages.

For **`.imesh`** inputs, the editor uses the in-memory project and selected
region, reusing its configured source/height, enable, smoothing, strength,
convention, edge, residual, compensation and separation controls. Applying
updates region overrides in memory; loading or applying does not overwrite the
source `.imesh`. Unapplied drafts are not saved, and other regions remain
unchanged.

For **`.msh`** and other meshes without an Image Mesh project, select a height
image aligned to UVs and frames/subsets (`0` means all). Channel, levels, curve,
inversion, smoothing, strength, convention and edge handling are available.
The result is additive and does not provide Image Mesh residual/compensation for
arbitrary meshes. Positions, indices and UVs are preserved; selected materials
receive the normal texture and prepared tangents. Generated maps are private to
the entry and are released when the entry, list or scene is closed.

The existing undo restores the previous mesh and, for `.imesh`, the related
region overrides. Save/export textures separately, for example with **Save All
to Folder**, because the MSH references PNG files. Drawing the panel alone does
not trigger generation, source reads or writes.

`src/test-lib/mesh_debug_normal_generator_smoke.lua` exercises individual/all
selection, material strength 1, tangents, cancellation, read failure, undo,
separate `.imesh` projects, mesh reload, temporary cleanup and idle panels. It
is validated on Linux/GLES, Windows/OpenGL ES/DX9/DX11 and macOS/Metal.
