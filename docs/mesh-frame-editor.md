# Mesh Frame Editor - current state

## Overview

The Mesh Frame Editor is an authoring tool for a 3D composition made of frames
and subsets. It can import existing meshes, add complete meshes or individual
subsets, create primitives, edit transforms, normals, UVs, textures, materials
and boundaries, and export the result to an MSH file.

The editable project is kept separate from the MSH file. Changes made in the
editor remain in the project until the user selects `Update Binary`.

MeshDebug remains the inspection and batch-processing editor. Its Bulk Window
continues to handle operations applied to multiple meshes, including transforms,
normals, materials, UVs, textures, shaders and physics.

This document describes only the currently available behavior. It does not
describe historical milestones, future plans or compatibility with older
project versions.

## Execution and integration

The editor can be started with:

```sh
mini-mbm --scene editor/mesh_frame_editor.lua --nosplash --name mesh_frame_editor
```

CMake generates the `mesh_frame_editor` shortcut for Linux and macOS. The
editor is also available in the application selector of the Linux, macOS and
Windows launchers.

The editor-specific Lua modules are:

- `mesh_frame_model.lua`: project model and validation;
- `mesh_frame_io.lua`: project loading and saving;
- `mesh_frame_history.lua`: undo/redo;
- `mesh_frame_primitives.lua`: primitive generation;
- `mesh_frame_operations.lua`: transforms and geometry operations;
- `mesh_frame_gizmo.lua`: transformation gizmos;
- `mesh_frame_normals.lua` and `mesh_frame_normal_visual.lua`: normal editing
  and visualization;
- `mesh_frame_uv.lua` and `mesh_frame_uv_preview.lua`: UV editing and shader
  preview;
- `mesh_frame_textures.lua`: texture overrides;
- `mesh_frame_material.lua`: material state;
- `mesh_frame_boundaries.lua`: physical boundaries;
- `mesh_frame_capture.lua`: subset capture.

There is no dedicated launcher entry for Android or iOS.

## Layout and windows

The editor follows the MeshDebug visual layout:

- main operations panel on the left;
- main 3D viewport on the left/center;
- camera window aligned to the upper-right;
- light window aligned to the lower-right.

The camera supports orbit, pan, zoom focused on the point under the cursor, and
`Reset View`, which fits the composition bounds. The light has a gizmo and
controls for direction, color and intensity.

Worktrees are exclusive: only one operation worktree is open at a time. The
Transform worktree gizmos are hidden while another worktree is active.

## Project and persistence

The project format uses:

```lua
schema = 'mini-mbm-mesh-frame'
version = 7
```

Loading validates the schema and version. Projects with older versions or with
the former `instance.frame`/`instance.subset` model are rejected.

The project supports:

- creating an empty project;
- opening a project;
- save and save as;
- undo and redo;
- adding a mesh, adding a subset and adding a primitive;
- updating the MSH binary.

A project may contain primitives only. In that case, `sourcePath` may remain
empty.

Each `instances` entry has an independent destination and origin:

```lua
instances = {
    {
        destination = {frame = 1, subset = 1},
        origin = {
            path = '/assets/ChompBot.msh',
            frame = 1,
            subset = 1,
            group = 'base',
        },
    },
}
```

`origin.frame` and `origin.subset` identify the geometry loaded from the source.
`destination.frame` and `destination.subset` identify where the instance
appears in the project. The destination subset may be stored as a number or as:

```lua
destination = {
    frame = 1,
    subset = {index = 7, desired_order = 2},
}
```

`desired_order` represents only the desired order when persisting the MSH.
Reordering the table does not change rendered geometry or the instance identity.

Instances have independent states:

- `visible`: controls rendering in the editor only;
- `removed`: marks the instance as removed from the project and the next MSH;
- `transform`: position, rotation, scale and per-axis inversion;
- `textures`, `mergeGroup`, `importMode` and other authoring data when
  applicable.

Clearing `visible` does not remove the instance. The `X` button logically
removes the subset and the `+` button restores it, preserving its transform.

`_mesh_frame_preview.msh` files in `/tmp` are internal preview caches and are
never written to the project.

## Preview and renderable instances

When a mesh is loaded, the editor creates a renderable instance for each frame
and subset combination participating in the project. Each Lua instance is
created with `mesh:new('3d')` and loaded through:

```lua
meshDebug:loadMeshPreview(mesh, path, index_frame, index_subset)
```

When the indices are provided, only the requested frame/subset is loaded as a
static representation. The form without indices continues to load the complete
mesh.

The specific preview contains the geometry, indices, UVs, normals, texture and
material required to draw the subset, but does not load skeletal, articulated or
morph animations. Those data remain in the authoritative asset used when the
MSH is updated.

Normal instance transforms use the renderable object's position, rotation and
scale. Temporary files may be created for caches that change geometry, material,
UVs, textures or winding, but they are not created for every gizmo movement and
are not used as project persistence.

Only the currently viewed destination frame is rendered. When the viewed frame
changes, subsets from the previous frame stop being displayed.

## Selection, picking and visual feedback

Subset picking uses AABBs computed from vertices and kept in a cache. The cache
is invalidated when relevant geometry or transforms change; the idle loop does
not perform a full vertex scan.

The subset under the cursor receives a translucent yellow cube. The selected
subset receives a translucent cyan cube. The highlight does not convert the
whole mesh to wireframe and disappears automatically after a few seconds.

Subset picking is disabled when the operation scope does not identify one
specific subset, for example:

- current frame with all subsets;
- all frames with all subsets.

While a transform is pending, picking selection is locked so another subset
cannot be selected before the operation is applied or cancelled.

## Transform worktree

The Transform worktree provides:

- position, rotation and scale;
- translation, rotation and scale gizmos;
- editing of one subset, all subsets of the current frame, or all frames;
- a pivot at the selected subset center;
- a combined pivot for frame operations;
- an independent pivot for each frame when all frames are edited;
- `Apply Transform` and cancellation of pending transforms;
- position, rotation and scale reset;
- independent X, Y and Z inversion with winding correction;
- centering in XYZ or on the base over the X axis;
- exact scale by width, height or depth;
- an option to preserve axis ratios.

When all frames are edited, the group rotates or scales around the pivot of the
viewed frame while preserving the relative positions of its subsets. An
isolated subset rotates around its own center.

For a canonical skeletal mesh, a common translation applied to every frame and
subset is baked together with the geometry. The editor moves root bind
translations, root animation translation keys, and physics colliders by the
same offset. A positive uniform whole-asset scale can also include translation.
Whole-asset rotation and non-uniform scale do not use this skeletal-safe path.

## Frame worktree

The Frame worktree displays a table with:

- destination frame;
- subset;
- vertex and index counts when available;
- visibility;
- action selection;
- `Up` reordering;
- remove/restore actions.

The frame combo changes `destination.frame` and places the subset at the end of
the destination frame. The origin does not change.

Two or more subsets can be selected for `Merge selected subsets`. They must all
belong to the same frame. The merge is queued in the project and shown in the
pending actions list, which can be saved and reopened. Each queued action can
be removed before `Update Binary`.

Subsets with Articulated Parts cannot be merged.

## Normals worktree

The Normals worktree provides:

- `Has normals` status;
- `Add normals` and `Remove normals`;
- a table paged in groups of 100 vertices;
- normal status for each row;
- an individual `F` flip action;
- an individual `Apply` action;
- flip and method application for the subset;
- application to the frame;
- application to all frames;
- normal visualization in the viewport.

Bulk operations process every vertex in the target, not only the visible GUI
page. Imported subsets and primitives participate as part of the project, with
no distinction from the base mesh.

MeshDebug no longer keeps the individual Normals worktree, but retains the
corresponding actions in its Bulk Window.

## UV worktree

The UV worktree can edit and apply:

- existing mapping;
- planar mapping;
- cylindrical mapping;
- spherical mapping;
- toroidal mapping;
- U/V scale;
- U/V offset;
- rotation in degrees;
- U/V flip.

Actions can target the current subset, the current frame or all frames.

`Preview only` uses a real-time pixel shader to transform the UVs of the preview
instance without generating a new mesh for every GUI change. The preview is
discarded when the worktree is closed or the mode is disabled. Applying the
mapping stores the change in the project and in the next exported MSH.

The `setPSall` and `setVSall` APIs are used when the shader must synchronize the
current value, minimum and maximum. The general API documentation is in
[`docs/lua-api.md`](lua-api.md).

## Texture worktree

The Texture worktree has a table organized by `Role` and the following controls:

- `Stage`;
- `Target Frame`;
- `Target Subset`;
- `Set Texture`;
- `Clear Texture`.

Supported roles are `primary`, `normal`, `specular`, `emissive` and `mask`.
Overrides can target the current subset, the current frame or all frames, and
are persisted per instance.

## Material worktree

The Material worktree edits:

- Diffuse;
- Ambient;
- Specular;
- Emissive;
- Power.

The default Power value is `1`. The editor's default Specular value is
`(60, 60, 60, 255)`.

When the first MSH mesh is loaded into an empty project, the project material is
initialized from that mesh. Meshes loaded later do not replace it. In a project
made only of primitives, the editor's default material remains active until the
user changes it in the Material worktree.

## Add Primitive worktree

The Add Primitive worktree lets the user choose whether the shape is added as a
frame or subset. The default mode is subset.

The selector provides:

- cube;
- sphere;
- cylinder;
- cone;
- pyramid;
- plane;
- torus;
- hemisphere/spherical cap;
- capsule;
- frustum;
- tube.

Parameters include dimensions, radii, segments, rings, sides, caps, bevels and
rounding when applicable. Inputs have fixed widths. The editor displays vertex
and triangle estimates and validates the format vertex limit.

Cube, cylinder, frustum and tube support bevels with an external or internal
profile option. The plane supports rectangle and circle shapes. Rectangles have
X/Y segments and circles have radial segments.

With `Preview only`, the primitive appears directly in the viewport without
belonging to the project. It is rebuilt only when its parameters change and is
discarded when the worktree is closed or creation is confirmed/cancelled.

The plane has the following additional preview features:

- `Edit points`;
- `Extrusion`;
- `Revolution`.

## Plane extrusion and revolution

Extrusion and revolution are plane operations, not independent entries in the
main shape selector.

### Extrusion

Extrusion uses the plane profile and an XYZ endpoint editable in the GUI or with
a gizmo. The extrusion line starts at the plane origin. The final-section scale
works as follows:

- `0`: final points converge at the endpoint;
- `1`: the plane proportion is preserved;
- greater than `1`: the final section opens outward.

The plane provides caps and UVs for the generated faces and walls.

### Revolution

Revolution uses two profile points on the XY plane, editable in the GUI and with
gizmos. The user specifies an angle from 0 to 360 degrees and the segment
count.

The generated geometry handles inner and outer faces, caps and cut faces when
the angle is less than 360 degrees. Vertex and triangle counts are updated when
the preview is rebuilt.

## Boundaries worktree

The Boundaries worktree displays the mesh physical boundaries used to assist
frustum checks. The shapes are drawn in the viewport while the worktree is
open.

The boundaries of the first imported mesh are loaded into the project. Complete
meshes added later retain their boundaries by import group; individual subsets
do not copy the source mesh's global physics.

Boundary changes remain in the project and are written to the MSH only by
`Update Binary`.

## Capture worktree

The Capture worktree separates triangular faces from a subset of the base mesh.
Available volumes are:

- cube;
- sphere;
- cylinder aligned to the Z axis.

The volume has translucent faces, lines without `alwaysOnTop`, and a movement
gizmo with `alwaysOnTop`; the gizmo size follows the volume. Width, height and
depth cannot be less than or equal to zero.

The user can use manual capture or `AutoCapture`. Manual capture supports face
center, entire face, any vertex or intersection selection. The result reports
faces and vertices and displays the captured triangles with cyan wireframe.

`AutoCapture` analyzes connectivity islands and uses mesh metrics such as
diagonal, typical edge and shortest edge to suggest tolerance values.

Captures are persisted as project recipes and consolidated into the MSH only
during `Update Binary`.

Captures with skeletal weights are supported when performed on the asset's
supported canonical frame. Weights are remapped to the resulting subsets and
restored in batches.

The following captures are blocked with a message in the GUI and terminal:

- morph meshes, because morph targets depend on the original topology;
- articulated meshes, because parts and animation tracks require specialized
  remapping;
- imported subsets and primitives, because they do not yet have a compatible
  capture source in the project.

## Importing and skinning compatibility

`Add Mesh` creates a new complete instance even when the same source has already
been added.

`Add Subset` uses the selected frame and subset as the source selection. The
editor validates that the subset exists. If the selected frame does not exist
in the source mesh, frame 1 is used as the source while the selected project
frame remains the destination.

When updating the binary, external subsets with skinning may require a
resolution. The editor provides these compatibility modes:

- require compatible skeleton and weights;
- attach vertices to a destination bone;
- import without skinning.

If the selected choice is incompatible with the source, the update stops
without replacing the current project.

## Update Binary

`Update Binary` materializes the project state into a new MSH. The operation:

1. validates instances and real source files;
2. applies the desired subset order;
3. omits removed instances;
4. incorporates active meshes, subsets and primitives;
5. applies transforms and inversions;
6. applies queued merge operations;
7. applies normals, UVs, textures and material;
8. writes persisted boundaries;
9. preserves skinning data supported by the base asset;
10. rebuilds preview instances from the updated MSH.

Saving the project does not update the MSH. The suggested MSH path and name use
the source base name with the `-updated.msh` suffix, or the primitive type when
the project has no mesh source.

## Current limitations

- There is no backward compatibility with projects before schema 7.
- Capture does not remap morph targets or articulated parts.
- Capture does not operate on primitives or imported subsets.
- Direct point editing is available for preview planes; there is no generic
  vertex, edge or face editing for meshes.
- MeshDebug retains its inspection flows and Bulk Window, but no longer offers
  the individual Transform and Normals worktrees removed during the migration.
- Material and batch operations remain available in MeshDebug.
- The editor depends on Lua and ImGui.

## Implementation references

- Entry point: `editor/mesh_frame_editor.lua`;
- project model: `editor/mesh_frame_model.lua`;
- primitive generation: `editor/mesh_frame_primitives.lua`;
- capture: `editor/mesh_frame_capture.lua`;
- preview binding: `src/lua-wrap/render-table/mesh-debug-lua.cpp`;
- general Lua API documentation: [`docs/lua-api.md`](lua-api.md);
- editor inventory: [`docs/editors.md`](editors.md).
