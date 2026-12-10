# Physics and render data roadmap

This document lists open work for legacy physics, render bounds, and rig physics. It excludes
completed milestones and discussion history. Current behavior is described in [Physics and render
data architecture](physics-and-render-data.md).

## 1. Migrate persisted section-20 physics data

### Decision and compatibility boundary

`SECTION_DETAIL_PHYSICS` (20) remains only as a private, read-only compatibility decoder. Loading an
old mesh converts its cubes, spheres, triangles, fixed eight-point polyhedra and variable convex
polyhedra into `PHYSICS_COLLIDERS`. The old representation and all public write paths for it are
removed. New saves never emit section 20 and never synthesize a collider from render geometry.

Distribution does not support older engine binaries reading assets with new sections. The current
engine reads old meshes; it is not required to provide a fallback for old engines reading section 51.

### Final collider model and section

| Data | Section | Responsibility |
|---|---:|---|
| Render bounds | `SECTION_RENDER_BOUNDS` (49) | Local-space visual envelope for AABB, frustum culling, selection and picking. |
| Rig colliders | `SECTION_PHYSICS_RIG` (50) | Colliders bound to bones, articulated parts or sockets. |
| Unbound colliders | `SECTION_PHYSICS_COLLIDERS` (51), version 1 | Local-space collider definitions without a rig target. |

`PHYSICS_COLLIDERS` stores value records behind a PIMPL and offers validated additions plus an
immutable indexed read view. Section 51 is optional and carries cubes, spheres, fixed eight-point
convex polyhedra, variable convex polyhedra and triangles. Runtime body settings stay in physics
APIs.

### Load and save contract

1. If section 51 is present, it supplies the unbound collider session, including when its count is
   zero. Otherwise, the section-20 reader converts all supported old shapes into that session.
   Section 50 is independent.
2. Prefer section 49 for render bounds. A legacy mesh without section 49 may use the converted
   section-20 shape bounds only as a read-time visual fallback. Saving moves that fallback to
   section 49. Section-51 colliders never supply render bounds.
3. New saves omit section 20. They omit section 51 when no collider session was authored; an
   explicitly cleared session may be saved as an empty section 51 so it remains authoritative over
   any legacy section 20 data. Saves never create a default cube from mesh geometry. The Blender
   exporter writes section 49 bounds instead of encoding geometry as a collider.

Old files do not record whether section-20 shapes were authored or synthesized by an older writer.
Preserve every shape during conversion; do not infer its origin.

### Surface migration status

| Surface | Status |
|---|---|
| Runtime and authoring MSH readers | Section-20 decoding converts into `PHYSICS_COLLIDERS`; section 51 is read and validated in both paths. Section 51 takes precedence when both are present. |
| MSH writer and C++ API | Section 51 is written from the authoring model. Section-20 serialization helpers and the geometry-generated cube path are removed. `MESH_MBM_DEBUG` exposes collider-specific getter/setter/clear operations. |
| Renderable bounds | Visual queries and culling use explicit render bounds. Only old files can derive a render envelope from section 20 during loading. |
| Box2D and Bullet | Body creation reads the indexed collider model, including converted old data. Box2D fluids and the Lua parser use the new model. |
| Procedural and transient renderables | Texture/GIF, render-to-texture, text, background, tile, shape, line and steered-particle paths keep visual bounds separate from collider data. Line colliders remain runtime-only. |
| Lua API | Mesh authoring uses `meshDebug:setPhysicsColliders()`. Runtime reads use `getPhysicsColliders()`; `getPhysics()` remains read-only. Line meshes use `setPhysicsColliders()` for transient shapes. |
| Editors and tools | Physics Editor, Mesh Debug, Mesh Frame Editor/boundaries, scene mesh tools, mesh CGAL, Sprite Maker and articulated-sprite import/export call the new setter. Localized status text refers to physics colliders. |
| Blender exporter | Writes section 49 render bounds and no longer emits section 20. |
| Documentation and in-repository callers | Format, API and architecture docs describe sections 20/49/50/51; C++ and Lua call sites use the collider API. |

### Implementation and verification status

The section-20 migration, section-51 model and codec, API and backend migration, editor updates and
format documentation are implemented. Verification remains pending; no build or automated tests
were run during this implementation pass.

Before closing this migration, verify that old section-20 fixtures load through both readers, that a
save converts legacy shapes and render bounds without writing section 20, that section-51 data wins
when both physics sections exist, and that changing colliders leaves visual bounds unchanged. Run
backend and Lua coverage for the new API during the verification pass.

## 2. Make render-bound calculation explicit in the editor

The Physics Editor currently scans every frame, subset, and vertex when its `Render Bounds`
worktree opens an asset without persisted bounds. Change this workflow to report that bounds are
missing and calculate them only after an explicit user action or save option. Ordinary asset
loading must remain free of geometry scans.

Review save controls in editors that can change rendered geometry. The `Recalculate render bounds
on save` option is optional and off by default; preserve explicit bounds when geometry has not
changed and allow recalculation on demand.

## 3. Decide dynamic authority and mesh writeback

The data model and Box2D plugin can create solver-authoritative dynamic colliders. The plugin leaves
these bodies under Box2D control and does not write their transforms back to the complete skeletal
or articulated mesh pose.

The product contract for dynamic rig colliders remains open: decide whether v1 includes collider-only
dynamic behavior, requires mesh-transform writeback, or should be developed as a separate ragdoll
feature. The current body-creation path is not a complete ragdoll or mesh-writeback system.

## 4. Per-collider filters and materials

`attachRigPhysics` currently accepts global density, friction, and restitution options. The rig
definition has no per-collider category/mask bits, collision group, or material values. Decide
whether these properties belong in the serialized rig, are supplied as runtime options, or remain
outside the initial scope.

## 5. Bullet 3D simulation worktree

The Physics Editor contains a Bullet 3D simulation entry, but it is disabled. Scene setup, primitive
creation, mesh collision policy, and editor interactions need to be designed and implemented
before enabling it.

## 6. Integration and persistence validation

- Add Box2D integration fixtures for supported rig targets and shapes before merging the feature
  into master. The editor preview exercises the native plugin, but it does not replace a repeatable
  fixture suite.
- Validate the API in a real game scene such as TitanWork when that integration is scheduled in the
  game roadmap.
- Test whether Blender FBX export/import workflows preserve or intentionally discard the embedded
  `PHYSICS_RIG`; define how target IDs are restored if the MSH is rebuilt.
