# Physics and render data roadmap

This document lists open work for legacy physics, render bounds, and rig physics. It excludes
completed milestones and discussion history. Current behavior is described in [Physics and render
data architecture](physics-and-render-data.md).

## 1. Migrate persisted `INFO_PHYSICS`

### Agreed direction and compatibility boundary

Make `INFO_PHYSICS` private and read-only. It may remain as a temporary representation inside the
legacy section reader, but no public API, new authoring flow, or mutable runtime storage should
expose it. When an old asset is read, convert its `SECTION_DETAIL_PHYSICS` payload immediately into
the new collider representation. Keep the old section readable; never write it again.

Compatibility is required for old mesh assets, not for old engine binaries. The runtime loader,
authoring loader, editor, and exporters that write the new section must be updated together. No
fallback format is needed for old engines reading assets containing the new section.

### Destination data model

Keep these responsibilities separate:

| Data | Section | Responsibility |
|---|---:|---|
| Render bounds | `SECTION_RENDER_BOUNDS` (49) | Local-space visual envelope for AABB, frustum culling, selection, and picking. |
| Rig colliders | `SECTION_PHYSICS_RIG` (50) | Colliders bound to bones, articulated parts, or sockets. |
| Unbound asset colliders | New `SECTION_PHYSICS_COLLIDERS` (working name; ID 51 is available) | Local-space collider definitions without a rig target. |

Use one backend-neutral shape vocabulary for unbound and rig colliders where their shape semantics
match. Keep body type, solver authority, density, friction, restitution, and other runtime/body
settings in the physics API unless a separate requirement assigns them to asset data. Do not expose a
mutable public container of collider records; keep storage behind the existing PIMPL boundary and
provide validated authoring operations and immutable runtime access.

Finalize the section name, ID, payload version, shape fields, and public API names before coding the
format writer. The proposed section is optional and is emitted only when collider definitions exist.

### Load and save contract

1. If the new collider section is present, it is authoritative for unbound colliders, including when
   its collider list is empty. Otherwise, convert `SECTION_DETAIL_PHYSICS` into the same in-memory
   collider representation. `SECTION_PHYSICS_RIG` remains independent.
2. Map legacy cubes, spheres, triangles, fixed eight-point convex polyhedra, and variable convex
   polyhedra without changing their local coordinates or points. Preserve unsupported-by-backend
   shapes in asset data and report backend incompatibility when a world tries to instantiate them.
3. Prefer `SECTION_RENDER_BOUNDS` for visual bounds. A mesh loaded from the legacy section without
   render bounds may keep the current read-only physics-bounds fallback for compatibility. On save,
   persist that fallback as render bounds when safe geometry bounds cannot be calculated, so removing
   section 20 does not unexpectedly remove the old visual envelope. New collider data must never be
   used as a render-bounds fallback.
4. New saves never emit `SECTION_DETAIL_PHYSICS` and never synthesize a physics cube from geometry.
   A legacy collider list is converted and saved to the new collider section; a newly authored mesh
   with no colliders omits the physics section. The Blender exporter must emit geometry bounds in
   section 49 instead of encoding them as a section-20 cube.

Old files do not record whether a legacy shape was authored as a collider or synthesized by an old
save. Preserve all shapes when converting old files; new files do not synthesize shapes.

### Surface migration inventory

| Surface | Required migration |
|---|---|
| MSH runtime and authoring readers | Keep the section-20 decoder read-only and convert on load in both `parse_v11_intermediate` and `MESH_MBM_DEBUG::loadV11`. Add section-51 read/validation to both paths before any writer emits it. |
| MSH writer and mesh C++ API | Replace section-20 serialization with the new section. Remove both public `getPhysicsInfo()` overloads, `resetPhysicsInfo()`, and `appendPhysics*` APIs; expose validated operations for new collider data on the authoring mesh. |
| Renderable interface and bounds | Replace `RENDERIZABLE::getInfoPhysics()` with separate immutable collider access and render-bounds access. Move `getSize`, `getAABB`, frustum tests, `isOver`, and bounding-box `collide` to render bounds; retain only the legacy-file fallback described above. |
| Box2D and Bullet | Build bodies from the new collider view, which also receives converted data from old meshes. Preserve backend-specific validation instead of silently dropping shapes. |
| Box2D fluids and helper parsers | Parse Lua shape tables into the new collider value/model instead of mutating `INFO_PHYSICS`; update fluid creation paths that currently pass `INFO_PHYSICS`. |
| Procedural and transient renderables | Separate visual bounds from collision definitions in `SHAPE_MESH`, `LINE_MESH`, text, background, tile, texture/GIF, render-to-texture, and steered-particle paths. Keep runtime-only shapes transient and independent from MSH persistence. |
| Lua API | Replace `meshDebug:setPhysics()` with an explicitly named authoring API for unbound colliders. Keep read-only `obj:getPhysics()`/debug reads only if needed as compatibility aliases over the converted representation. Replace `line:setPhysics()` with a runtime-only shape API. |
| Editors and tools | Migrate Physics Editor, Mesh Debug, Mesh Frame Editor/boundaries, scene mesh tools, mesh CGAL, Sprite Maker, and articulated-sprite import/export from the old setter to the new authoring API. Update localized status text that refers to `INFO_PHYSICS`. |
| Blender exporter | Write render bounds to section 49. Do not write section 20 or turn geometry bounds into physics colliders. |
| Tests and documentation | Add old-section read/conversion fixtures, section-51 persistence coverage, backend creation checks, visual-bounds independence checks, and Lua API coverage. Update `mesh-v11-format.md`, `physics-and-render-data.md`, `lua-api.md`, and this roadmap. |

### Implementation sequence

1. Finalize the collider schema and API contract, including legacy bounds behavior and the new
   section ID/version.
2. Add the normalized internal collider model and section-51 reader/writer. Keep the section-20
   decoder and convert its output automatically in runtime and authoring loads.
3. Migrate core render bounds, renderable queries, Box2D, Bullet, fluids, and transient/procedural
   shapes to the new split interfaces.
4. Migrate Lua APIs, plugin helpers, editors, Blender export, and all in-repository callers.
5. Remove public and internal write paths for `INFO_PHYSICS`, remove section-20 writing and the
   geometry-generated cube, and retain only the private read-only compatibility decoder.
6. Verify the acceptance criteria below and update API, format, and architecture documentation.

### Acceptance criteria

- Existing MSH v11 assets with section 20 load in both runtime and authoring paths and produce the
  same collider definitions through the new read-only representation.
- Saving a legacy asset writes the new collider section and any required render bounds, never section
  20. New assets without collider definitions do not gain a synthesized physics shape.
- New assets use render bounds for visual queries; changing collider definitions does not change
  their AABB or frustum bounds.
- No public header or plugin API exposes the `INFO_PHYSICS` type; no setter or helper writes to it.
- Box2D, Bullet, editor tooling, fluids, and runtime-only line/particle shapes use the new model.
- Both readers and the writer handle the new section's versioned payload, and regression fixtures
  cover old reads, automatic conversion, save migration, and both-section precedence.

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
