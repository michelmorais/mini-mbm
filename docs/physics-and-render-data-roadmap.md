# Physics and render data roadmap

This document lists open work for legacy physics, render bounds, and rig physics. It excludes
completed milestones and discussion history. Current behavior is described in [Physics and render
data architecture](physics-and-render-data.md).

## 1. Migrate persisted `INFO_PHYSICS`

The agreed direction is to keep reading `SECTION_DETAIL_PHYSICS` from old assets and stop writing
that section in new MSH saves. Render bounds should be derived from rendered geometry only during
an explicit save or recalculation; loading an asset must not scan its geometry to create bounds.
`SECTION_RENDER_BOUNDS` is the destination for render envelopes.

The current writer still emits `SECTION_DETAIL_PHYSICS` and synthesizes a legacy cube when no
legacy shapes exist. This synthesis scans mesh vertices during save. Remove this behavior as part
of the migration.

Before changing the writer, settle the remaining API and editor contracts:

| Surface | Current dependency to address |
|---|---|
| `meshDebug:getPhysics()` / `setPhysics()` and `obj:getPhysics()` | Read or author shapes persisted in `INFO_PHYSICS`. |
| `obj:getSize()` and `obj:collide(other, false)` | Use legacy dimensions instead of the rendered AABB. |
| `getAABB()`, `isOnScreen()`, `isOver()`, and default `collide()` | May depend on the `INFO_PHYSICS` fallback when `SECTION_RENDER_BOUNDS` is absent. |
| Box2D `world:addBody`, `addStaticBody`, `addDynamicBody`, and `addKinematicBody` | Create legacy shapes from `INFO_PHYSICS`. |
| Bullet `world:addStaticBody`, `addDynamicBody`, `addKinematicBody`, and `addDynamicCharacterBody` | Create Bullet shapes from `INFO_PHYSICS`. |
| `Edit Physics` worktree | Authors unbound static colliders; decide the destination for this editing workflow. |
| `line:setPhysics()` and procedural/in-memory uses | Assess separately from MSH persistence; do not assume these uses should be removed. |
| `world:attachRigPhysics()` | Uses `PHYSICS_RIG` and does not depend on `INFO_PHYSICS`. |

Update the Lua API documentation when the persistence and return-value contracts are final.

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
