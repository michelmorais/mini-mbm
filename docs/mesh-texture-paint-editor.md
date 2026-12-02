# 3D Mesh Texture Paint Editor

This document describes the implemented behavior of
`editor/mesh_texture_paint_editor.lua`.

## Purpose and scope

The editor paints a UV texture for a 3D mesh without changing the original
geometry. The source texture remains read-only during the session. Changes are
kept in a transparent RGBA layer, shown in a private preview and merged into a
new texture during export.

The editor works with frame 1, UV channel 0 and the file-based primary texture
of each material. The mesh must have valid UVs and at least one editable primary
texture.

The editor is available in the Linux, macOS and Windows Lua development launcher
and can also be opened directly with the Lua script.

## Opening and target selection

When an MSH is opened, the editor:

- validates the mesh and its frame-1 subsets;
- extracts positions, indices, UVs and triangles from each subset;
- groups subsets by normalized primary texture;
- makes texture selection available in the controls panel;
- keeps the list of subsets using the selected texture;
- builds UV islands, island borders and the UV-overlap count;
- creates a private mesh copy for the preview;
- loads the selected texture without changing the original file.

The panel can limit picking, painting and UV overlay to the selected subset and
can also limit those operations to a selected UV island. `Ctrl` + right-click
selects the UV island below the cursor without starting a paint stroke.

## Paint modes

### Paint

Paints the configured RGBA color over the transparent layer using UV
coordinates. Radius, hardness and opacity are configurable. The dab can be
circular or square.

For a square dab, coverage is sampled in the footprint projected onto the view
and then converted to UV. The mask removes areas that do not belong to geometry,
preventing one triangulation diagonal from producing an irregular polygon or
gaps inside the square.

### Erase

Removes only the paint-layer contribution. The base texture reappears in the
preview and remains unchanged in the source file.

### Pick color

Right-clicking a visible surface captures the composited color at that point for
later use in `Paint` mode.

### Project/Stencil

Projects the configured color from the camera onto the visible surface. It uses
the selected circular or square shape, respects occlusion and supports `Paint
through` to apply the contribution to every surface reached by the camera ray.

### Surface 3D

Queries triangles near the hit point in world space and builds UV samples using
a surface tangent basis. The method follows curvature and can cross UV seams
when triangles belong to the same spatial region. Circular shape uses radial
distance; square shape uses the square metric in the tangent basis.

### Stamp

`Stamp` has two sources:

- a region captured from the current composited texture with right-click;
- an external raster image loaded through the panel.

For an external image, the editor opens a centered window containing the image
and controls. While it is open, mouse, zoom and keyboard input are not forwarded
to the 3D view.

External selection provides:

- square or circular shape;
- drag selection over the image;
- editable X, Y, width and height fields;
- selection preview over checkerboard and alpha;
- confirmation with `Use selection`;
- cancellation with `Cancel` or `Esc`.

The selection is copied to a private RGBA buffer. The external image is not
changed. The stamp preserves alpha, aspect ratio and orientation. Scale and
rotation are applied around the crop center and are independent of the target
dab radius. External images preserve native crop pixels. For view-captured
stamps, the default limit is 257 samples per side and the configurable limit is
513 samples per side; dimensions are also limited by brush diameter.

## Authoring controls

The controls panel provides:

- target texture;
- subset and UV island;
- paint mode;
- circular or square shape;
- radius;
- hardness;
- opacity;
- RGBA color;
- view-stamp capture resolution;
- stamp scale and rotation;
- `Paint through`;
- subset filter;
- UV-island filter;
- seam padding;
- undo and redo.

Seam padding uses deferred editing. During a drag, only the pending value
changes. Dilation, composition and preview rebuild occur when the slider is
released after editing.

## Viewport and 2D preview

The 3D viewport supports orbit with the left button, movement with the middle
button and zoom. The right button selects the stamp source or starts painting,
depending on the active mode.

The texture panel displays the current texture composition and can draw:

- selected UV triangles;
- UV-island borders;
- bounds of filtered islands;
- indicators for overlapping UVs.

UV overlay drawing has triangle and border limits to control ImGui cost. Preview
mesh and private textures are rebuilt only when a change requires an update.

## Paint data and performance

The rasterizer works in RGBA8 buffers and keeps dirty tiles for composition,
undo/redo and preview updates. Painting is processed in cooperative batches when
needed. A cancelled stroke restores tiles captured before the first changed
pixel.

History stores snapshots of the tiles touched by each stroke. Camera operations,
window selection and controls that do not change pixels are not added to paint
history.

## Projects and export

A `.meshpaint.lua` project is accompanied by a `.paint.png` layer. The versioned
project stores:

- source mesh;
- source texture;
- paint layer;
- exported texture, when applicable;
- frame, subset, texture role and UV channel;
- projection mode;
- seam padding;
- brush shape;
- subset and UV-island filters.

Paths stored in the project are absolute. Opening validates version, paths, layer
dimensions, mesh, texture, subset and UV island before replacing the open
session.

The external image, stamp crop, stamp scale and stamp rotation are not part of
the project file. The external source is released when changing mesh, texture or
project.

### Save texture

`Save texture` writes the composition of the base texture and paint layer to a
new PNG. The source file is protected from accidental overwrite.

### Save mesh as

`Save mesh as` creates an MSH copy and a PNG with the same base name. The copy
receives the new texture reference in subsets using the selected target. The
source mesh, vertices, indices, UVs, animations and other unedited references
remain preserved.

### Publishing files

Writes prepare temporary files in the destination directory, publish the files
and keep backups during the operation. Reported publishing failures restore the
previous files. If restoration also fails, the backup path is returned in the
error. This mechanism is not an atomic transaction against process or power
failure between multiple files.

## Lua modules

- `editor/mesh_texture_paint_editor.lua`: scene, callbacks, menus and windows;
- `editor/mesh_texture_paint_model.lua`: mesh, subset, island and UV-overlap
  snapshots;
- `editor/mesh_texture_paint_pick.lua`: rays, intersections, barycentric data,
  UVs, BVH and surface samples;
- `editor/mesh_texture_paint_raster.lua`: buffers, tiles, dabs, blending,
  composition, dilation, undo and stamps;
- `editor/mesh_texture_paint_stamp.lua`: selection, numeric fields and circular
  or square crops from external sources;
- `editor/mesh_texture_paint_layout.lua`: window and image layout using actual
  backbuffer dimensions;
- `editor/mesh_texture_paint_project.lua`: validation, reading and writing of
  `.meshpaint.lua`;
- `editor/mesh_texture_paint_io.lua`: publication, backups and file restoration.

## Editor limitations

The current implementation does not provide:

- vertex, normal or bone editing;
- UV creation, unwrapping or automatic correction;
- normal, roughness, specular, emissive or material-mask painting;
- multiple independent layers;
- clone, smudge, blur, fill or symmetry tools;
- tablet pressure or tilt;
- frames other than frame 1;
- UV channels other than channel 0;
- automatic restoration of an external image used as a stamp;
- guaranteed visual equivalence for materials or shaders not represented by the
  editor preview.

Meshes without a file-based primary texture or valid UVs are rejected. Shared
textures remain a common target, so a change affects every subset using the
selected texture.

## Available tests

Lua tests related to the editor are in `src/test-lib/`:

- `mesh_texture_paint_io_test.lua`;
- `mesh_texture_paint_layout_test.lua`;
- `mesh_texture_paint_model_test.lua`;
- `mesh_texture_paint_pick_test.lua`;
- `mesh_texture_paint_project_test.lua`;
- `mesh_texture_paint_raster_test.lua`;
- `mesh_texture_paint_stamp_test.lua`.

Preview, save and mesh smoke tests are:

- `mesh_texture_paint_preview_smoke.lua`;
- `mesh_texture_paint_save_checks.lua`;
- `mesh_texture_paint_mesh_smoke.lua`.

The rasterizer benchmark is `mesh_texture_paint_raster_benchmark.lua`.
