# Physics and render data architecture

This document describes the current asset format, runtime behavior, editor workflows, and known
limits for legacy physics, render bounds, and rig-bound colliders. Open work is tracked in the
[physics and render data roadmap](physics-and-render-data-roadmap.md).

## Data persisted in assets

The MSH v11 format stores three distinct kinds of data:

| Data | MSH v11 section | Current role |
|---|---:|---|
| `INFO_PHYSICS` | `SECTION_DETAIL_PHYSICS` (20) | Legacy unbound collision shapes; also a fallback for render AABBs and legacy physics APIs. |
| Render bounds | `SECTION_RENDER_BOUNDS` (49) | Local-space min/max envelope used to build the renderable AABB for selection and frustum culling. |
| Rig physics | `SECTION_PHYSICS_RIG` (50) | Collider definitions bound to bones, articulated parts, or sockets. |

`SECTION_RENDER_BOUNDS` and `SECTION_PHYSICS_RIG` are documented in the [MSH v11 format](mesh-v11-format.md).
Rig physics is embedded in the asset; `.msh.rigphysics.lua` files are not part of the current format
or editor workflow. The native rig API reads the embedded definition from `.msh` or `.spt` assets.

### Legacy `INFO_PHYSICS`

`SECTION_DETAIL_PHYSICS` is still read and written. The v11 writer currently emits this section on
every save. If the mesh has no legacy physics shapes, the save path creates a cube from the geometry
and stores it in `INFO_PHYSICS`. This behavior is still active; the migration is not complete.

Legacy data is still used by `meshDebug:getPhysics()` / `setPhysics()`, legacy Box2D and Bullet body
creation paths, and renderable queries such as `getPhysics()`. Procedural and in-memory uses of
`INFO_PHYSICS` also exist and should be evaluated separately from the asset migration.

### Render bounds and frustum culling

`RENDERIZABLE::updateAABB()` uses persisted render bounds when available. If they are missing or
cannot be used, it falls back to `INFO_PHYSICS`; the frustum tests the resulting AABB. The frustum
does not inspect `PHYSICS_RIG` colliders.

Render bounds are local-space min/max values. They are independent of collider dimensions and can
represent a mesh whose center is offset from the origin. Saving can calculate bounds when requested;
the writer also generates them on save for non-animated assets that do not have them yet. Skeletal
animation sampling is controlled by the explicit `calculateRenderBounds` save option, which is off
by default in the editors' general save controls.

There is one current exception to the intended explicit-cost workflow: entering the Physics
Editor's `Render Bounds` worktree loads the debug mesh and scans its frames, subsets, and vertices
if the asset has no persisted bounds. The worktree displays those derived bounds. This scan does not
occur during ordinary renderable loading, but opening the worktree can be slow for large assets. The
roadmap tracks the planned correction.

### Rig physics

`PHYSICS_RIG` stores collider definitions, not live physics bodies. Each collider has a stable ID,
one target and an optional end target, a shape and dimensions, offset/rotation/scale, sensor and
enabled flags, and motion/authority/body-type settings. Supported target kinds are bone, articulated
part, and socket. Authoring shapes are cube, sphere, capsule, cylinder, convex polyhedron, and
triangle. The format does not persist an XY/XZ/ZY projection choice.

The editor-side model in [`rig_physics_model.lua`](../editor/rig_physics_model.lua) is
backend-neutral. The Skeletal Animation Editor and Physics Editor share the authoring UI for bones
and sockets. The Physics Editor also supports authoring articulated mesh parts and articulated
sprite parts. Definitions are saved to the asset's `PHYSICS_RIG` section. When a collider is
selected, both editors show a translation gizmo at the shape center; dragging it updates the
collider offset. The gizmo shows XYZ axes for 3D objects and XY for 2D sprites.

## Box2D rig runtime

The Box2D plugin exposes `world:attachRigPhysics(meshOrSprite, options?)` and resolves bone, part,
and socket targets in native C++. Rig transforms use direct XY mapping: mesh position, scale, facing,
and supported rotations are applied before Z is discarded. Pose-authoritative colliders follow the
target's evaluated pose during plugin updates.

The plugin also exposes `detachRigPhysics`, `setRigColliderTransform`, and
`setRigColliderLinearVelocity`. The transform and velocity setters are for externally controlled
kinematic colliders. Solver-authoritative dynamic colliders remain under Box2D control after their
initial transform; their simulated transforms are not written back to the full mesh pose.

Native Box2D accepts cube/rectangle, sphere/circle, triangle, capsule, and cylinder rig colliders.
Convex-polyhedron colliders are rejected. The articulated sprite editor exposes rectangle, circle,
triangle, and capsule. Global attach options include density, friction, restitution, facing,
rotation, replacement behavior, and a transient rig override used by editor previews. Per-collider
collision filters and material settings are not part of the current rig definition.

The Physics Editor has native Box2D simulation worktrees for skeletal or articulated 3D assets using
the 2.5D mapping, and for articulated sprites. Its native preview launches a separate mini-mbm
instance and uses the same C++ plugin API. The Bullet 3D simulation worktree is present in the
editor but disabled.

For the Lua API contract, see the [Box2D plugin section](lua-api.md#10-plugin-box2d). The editor
inventory is in [editors.md](editors.md).

## Related implementation

- [`header-mesh.h`](../include/core_mbm/header-mesh.h): section IDs and rig records.
- [`mesh-manager.cpp`](../src/core_mbm/mesh-manager.cpp): MSH v11 section loading and saving.
- [`renderizable.cpp`](../src/core_mbm/renderizable.cpp): AABB selection between render bounds and legacy physics.
- [`physic_editor.lua`](../editor/physic_editor.lua): physics, bounds, rig authoring, and simulation worktrees.
- [`box-2d-wrap.cpp`](../plugins/box2d/box-2d-wrap.cpp): native rig attachment and update loop.
