# Physics and render data architecture

This document describes the current MSH v11 storage, runtime behavior and editor workflow for
local-space colliders, render bounds and rig-bound colliders.

## Data persisted in assets

The MSH v11 format keeps visual bounds and physics definitions in separate sections:

| Data | MSH v11 section | Current role |
|---|---:|---|
| Legacy unbound shapes | `SECTION_DETAIL_PHYSICS` (20) | Read-only input for old assets. Both readers convert it to the current collider model. Never written. |
| Render bounds | `SECTION_RENDER_BOUNDS` (49) | Local-space min/max envelope used for AABB, frustum culling, selection and picking. |
| Rig physics | `SECTION_PHYSICS_RIG` (50) | Collider definitions bound to bones, articulated parts or sockets. |
| Unbound colliders | `SECTION_PHYSICS_COLLIDERS` (51) | Local-space collider definitions without a rig target. Optional; explicit empty sessions can be saved. |

Section 51 supports cubes, spheres, fixed eight-point convex polyhedra, variable convex polyhedra
and triangles. It stores shape geometry only. Runtime/body settings such as density, friction,
restitution, solver authority and body identifiers remain in the physics API. Section 50 remains
independent and stores rig targets and rig collider settings.

The writer stores an unbound collider session in section 51 when one is present. It does not write
section 20 or synthesize a collision cube from render geometry. If an asset has section 20 but no
section 49, its legacy shape bounds can supply the visual envelope for that load; saving writes that
fallback as section 49. Section 51 colliders do not affect render bounds.

### Collider APIs and conversion

`PHYSICS_COLLIDERS` is the in-memory model for unbound collider shapes. Authoring code adds
validated shape values; runtime code reads them through an immutable indexed view.

The mesh authoring API `MESH_MBM_DEBUG::setPhysicsColliders()` writes section 51. The Lua API is
`meshDebug:setPhysicsColliders(shapeTable)`. An empty table clears the collider values and saves an
empty section 51, preserving that choice if an old section 20 is also present. Renderable Lua
objects expose `getPhysicsColliders()` for reads; `getPhysics()` remains a read-only alias. A line
mesh can use `line:setPhysicsColliders(shapeTable, drawOutline?)` for transient runtime-only
colliders; those shapes are not persisted to MSH assets.

When section 51 is present, it is authoritative even if it contains no colliders. Otherwise, the
section-20 reader converts every supported old shape into `PHYSICS_COLLIDERS`. Section 20 is decoded
in both runtime and authoring load paths, then discarded as an independent representation. When
both sections exist, section 51 supplies the collider session, while section 20 may still provide a
render-bounds fallback only if section 49 is absent.

### Render bounds and frustum culling

`RENDERIZABLE::updateAABB()` uses explicit local-space render bounds and no longer derives visual
bounds from physics shapes. The frustum tests the resulting AABB. The frustum does not inspect
unbound colliders or `PHYSICS_RIG` colliders.

Render bounds can represent an offset mesh center independently of its collision shapes. Saving can
calculate bounds when requested; the writer also generates them on save for non-animated assets that
do not have them yet. Skeletal animation sampling is controlled by the explicit
`calculateRenderBounds` save option, which is off by default in the editors' general save controls.

The Physics Editor's `Render Bounds` worktree reads persisted bounds without scanning mesh geometry.
If an asset has no stored bounds, the worktree reports that state. Its `Calculate from geometry`
action explicitly scans frames, subsets, and vertices and makes the result available for editing and
saving. Mesh Debug, Mesh Frame Editor, Image Mesh Editor, Font Maker, Sprite Maker and Particle
Editor offer an optional `Recalculate render bounds on save` setting; Skeletal Animation Editor has
the equivalent setting. They are off by default. Unmodified assets preserve stored bounds. Modified
assets do not preserve potentially stale explicit bounds; the writer can still generate
static-geometry bounds when none are preserved. Enabling the option requests supported bound
calculation during save, including skeletal sampling.

### Rig physics

`PHYSICS_RIG` stores collider definitions, not live physics bodies. Each collider has a stable ID,
one target and an optional end target, a shape and dimensions, offset/rotation/scale, sensor and
enabled flags, and motion/authority/body-type settings. Supported target kinds are bone, articulated
part, and socket. Authoring shapes are cube, sphere, capsule, cylinder, convex polyhedron, and
triangle. The format does not persist an XY/XZ/ZY projection choice.

The shared Rig Physics authoring UI in the Physics Editor and Skeletal Animation Editor can rename
a collider's ID. Renaming changes the ID stored in `PHYSICS_RIG`; update Lua/game references to that
collider, including values passed as `colliderId` to Box2D rig methods.

The editor-side model in [`rig_physics_model.lua`](../editor/rig_physics_model.lua) is
backend-neutral. The Skeletal Animation Editor and Physics Editor share the authoring UI for bones
and sockets. The Physics Editor also supports authoring articulated mesh parts and articulated
sprite parts. Definitions are saved to the asset's `PHYSICS_RIG` section. When a collider is
selected, both editors show a translation gizmo at the shape center; dragging it updates the
collider offset. The gizmo shows XYZ axes for 3D objects and XY for 2D sprites. The shared authoring
controls also expose a planar `Rotation Z (deg)` field. Editing it stores a Z-only quaternion;
other quaternion components on an existing collider remain intact until the planar field is edited.
The authoring outline and 2D viewport handles reflect the projected Z rotation. A single-target
socket collider uses the socket origin and transformed local +Y axis, extended by the collider's
configured length, when positioning its preview centerline to match Box2D's endpoint calculation.
The Skeletal Animation Editor refreshes the socket from the selected authoring pose, and the Physics
Editor refreshes it while a skeletal Rig Simulation animation is playing.
In the Bone Editor's socket viewport mode, a yellow arrow from the selected socket shows its
transformed local +Y direction.

## Box2D rig runtime

The Box2D plugin exposes `world:attachRigPhysics(meshOrSprite, options?)` and resolves bone, part,
and socket targets in native C++. Rig transforms use direct XY mapping: mesh position, scale, facing,
and supported rotations are applied before Z is discarded. Pose-authoritative colliders follow the
target's evaluated pose during plugin updates.

The plugin also exposes `detachRigPhysics`, `setRigColliderTransform`, and
`setRigColliderLinearVelocity`. The transform and velocity setters are for externally controlled
kinematic colliders. Solver-authoritative dynamic colliders remain under Box2D control after their
initial transform; their simulated transforms are not written back to the full mesh pose.

The existing Box2D contact listener identifies RigPhysics contacts with optional trailing
`infoA` and `infoB` tables. A rig side reports `source="rig"`, `rigId`, `colliderId`, and
`sensor`; an ordinary body side reports `nil`. The owning renderizable arguments remain
`bodyA` and `bodyB`, so existing callbacks that accept only those arguments continue to work.

Native Box2D accepts cube/rectangle, sphere/circle, triangle, capsule, and cylinder rig colliders.
Convex-polyhedron colliders are rejected. The articulated sprite editor exposes rectangle, circle,
triangle, and capsule. Global attach options include density, friction, restitution, facing,
rotation, replacement behavior, and a transient rig override used by editor previews. Per-collider
collision filters and material settings are not stored in the rig definition. Runtime filters can be
set on an attached collider with `world:setRigColliderFilter(meshOrSprite, colliderId, filter)`.

The Physics Editor has native Box2D simulation worktrees for skeletal or articulated 3D assets using
the 2.5D mapping, and for articulated sprites. Its native preview launches a separate mini-mbm
instance and uses the same C++ plugin API. The Bullet 3D simulation worktree is present in the
editor but disabled.

For the Lua API contract, see the [Box2D plugin section](lua-api.md#10-plugin-box2d). The editor
inventory is in [editors.md](editors.md).

## Related implementation

- [`header-mesh.h`](../include/core_mbm/header-mesh.h): section IDs and rig records.
- [`mesh-manager.cpp`](../src/core_mbm/mesh-manager.cpp): MSH v11 section loading and saving.
- [`renderizable.cpp`](../src/core_mbm/renderizable.cpp): render-bound-based AABB and frustum behavior.
- [`physic_editor.lua`](../editor/physic_editor.lua): physics, bounds, rig authoring, and simulation worktrees.
- [`box-2d-wrap.cpp`](../plugins/box2d/box-2d-wrap.cpp): native rig attachment and update loop.
