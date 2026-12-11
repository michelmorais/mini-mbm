# Mesh Morph Transition Plan

Status: **Paired regions, animated morph preview, and skeletal-only geometry bake added; runtime validation and Cyclops texture transition pending**

This document records the requirements, technical direction, and current implementation state for
authoring a continuous transformation between two MSH meshes with different topology. The first
editor workflow is implemented; runtime handoff and final visual quality remain open.

## 1. Goal

Provide an offline editor workflow for shaping and texturing a runtime mesh from a source MSH
toward an approximation of a destination MSH. Source and destination may have different vertex counts,
indices, and render subsets. The transformation may affect selected surface regions rather than
the entire character. One canonical skeleton is shared and continues to deform the runtime mesh.

The working example is a character body transformation. The workflow should remain useful for
other MSH-backed objects and should not depend on manual retopology of both input assets.

## 2. Agreed requirements

- The source and destination input meshes do not need matching topology or vertex order.
- A visually useful approximation of the destination is acceptable at the end of the transform.
- The authoring tool is offline and may perform expensive correspondence, transfer, and baking.
- A single canonical skeleton is shared by the source and destination transformation states.
- The runtime mesh remains deformable by that skeleton during and after the transform.
- The destination appearance, including its diffuse texture, fades in during the transformation.
- A frame may contain multiple mesh instances with an active morph transition. “Concurrent” here
  means active in the same frame, not rendered in parallel; draw calls may remain sequential. The
  expected maximum number of active instances is still to be measured or specified.
- The author can limit a transformation to one or more selected regions.
- The current meaning of “subset” is a surface region for morph authoring. It should not be
  conflated with an MSH render/material subset, whose descriptors partition vertex and index data.

## 3. Existing engine capabilities and limits

The generic [Morph Editor](morph-editor.md) authors targets on one opened mesh. MSH V11 sections
45 and 46 store per-vertex position/normal deltas and sampled target weights. The runtime applies
the morph to frame-zero geometry before skeletal skinning. The target data must match the output
mesh's frame-zero geometry signature and vertex order. See [Mesh V11 format](mesh-v11-format.md)
and the [Lua API](lua-api.md).

This suggests that the runtime can consume a baked result without requiring the two *input* meshes
to share topology: the editor can map the destination surface onto an output mesh, then serialize
deltas that match that output mesh. The current Morph Editor does not load a second mesh as a
destination or compute that mapping.

Canonical skeletal weights in section 42 also belong to frame-zero vertices. The output mesh must
therefore have valid weights for the shared skeleton. The editor may transfer or generate those
weights, or use an already weighted output mesh; acceptable authoring effort and quality need to
be established with a real asset pair.

Section 48 stores named alternate skeletal weight profiles for the same skeleton and frame-zero
vertex count, with up to four influences per vertex. It changes skinning weights, not geometry.
The current runtime switches profiles immediately and rejects a non-default profile while morph
data is active. Profile blending alongside morphing is a possible later extension, not an
MVP capability. See [Realtime skeletal animation](realtime-skeletal-animation.md).

Morphing adds work to the skeletal-only path. The GPU morph path supplies morph weights and
indexed morph data to a specialized render shader alongside the skeletal palette. When the CPU
reference path is selected, changing morph weights evaluates per-vertex deltas and updates the
deformed buffer; CPU skeletal skinning adds its own per-vertex work. Actual cost depends on backend,
execution path, vertex count, and the number of active targets, so “slightly slower” is a hypothesis
to measure on representative devices. This supports using morph only during the transition and
switching to a skeletal-only endpoint mesh afterward. The endpoint can be baked offline: apply the
full-weight mapped positions to a clone of the carrier, set its endpoint normals, remove any morph
clips/targets, and save the resulting MSH with the carrier's skeleton and weights. `meshDebug`
already exposes geometry reads/writes, morph removal, and MSH saving; this bake workflow still needs
to be implemented and validated in the editor.

The current GPU morph texture layout is sized from the full carrier vertex count and stored target
count, even when most deltas are zero. The CPU evaluator can skip zero-delta vertices while adding
sparse targets, but it still copies the base arrays and processes normals across the mesh when
weights change. Therefore, a subset morph does not automatically make the current render/deform
cost proportional to the selected region. A sparse runtime section could reduce storage and GPU
data traffic, but only with corresponding renderer support; changing the MSH encoding alone would
not guarantee faster rendering.

The current render path remains morph-active while a manual weight override or clip is
selected, including a manual override whose value is zero. Merely setting a target to weight `1`
does not convert the asset into ordinary skeletal geometry. A transition-only design must hand off
to a skeletal-only endpoint MSH and retire the temporary morph instance. Where the original
destination rig is compatible, that can be the destination MSH; for the supplied pair, the
lower-cost candidate is a baked endpoint MSH carrying the source rig. See
`MESH::setSkeletalWeightProfile()` and
`hasActiveMorphPose()` in `src/render/mesh.cpp` for the current profile and dispatch rules.

## 4. Proposed MVP direction

### 4.1 Output mesh and correspondence

Use a fixed-topology **carrier mesh** as the runtime output. The initial implementation should try the
source mesh as the carrier so the transform begins at the exact source state. At full weight, the
carrier approximates the destination. If the source lacks enough vertices to represent the target
shape, evaluate a denser carrier before expanding the format or runtime.

The editor loads both inputs in the canonical skeleton's reference pose, lets the author identify
source and destination regions, and computes a surface correspondence. A candidate automatic seed
is projection from each selected carrier vertex to a point on a destination triangle, with
region and bone constraints to reduce incorrect matches. The editor must show the mapping and let
the author correct poor or ambiguous correspondences. Nearest-surface projection alone is not a
reliable semantic match when surfaces are close together, such as an arm beside a torso.

The mapped target positions become deltas on the carrier mesh. Vertices outside a selected region
keep zero delta. The current region mask is binary; boundary falloff and optional intermediate
targets can be added after the first character result is visually validated. The output remains one
weighted mesh driven by the canonical skeleton.

### 4.2 Authoring project and runtime MSH

Keep source/destination paths, asset signatures, region pairs, correspondence edits, transferred
texture output, and editor settings in an authoring project sidecar. Bake the resulting targets into
a derived runtime MSH.

For geometry, reuse MSH sections 45/46 for baked targets and weight clips. Their frame-zero topology
check remains useful because the baked deltas are authored against the carrier mesh. Do not add a
section solely to preserve the two original input meshes or the editor's correspondence recipe.
Texture transition data is a separate runtime need: the likely low-cost route is to bake the
destination diffuse texture into an image aligned with the carrier's UV atlas, then store its path,
geometry signature, and associated morph target in a new optional MSH section (candidate section 52;
sections 49-51 are already assigned). Runtime can blend source and transferred target samples using
the same morph weight. A second texture sample is paid only while morph rendering is active; the
skeletal-only baked endpoint uses the transferred texture as its ordinary diffuse texture.

Do not serialize the input meshes or correspondence recipe into the runtime MSH. Runtime consumes
baked geometry and optional texture-transition metadata; it does not rebuild correspondence.

### 4.3 Weight profiles

Start with one valid carrier weight profile. If testing shows that a single skinning weight set
causes artifacts as the body changes, investigate blending a source and destination profile using
the same transformation progress. That would require runtime support to blend profiles while
morphing; section 48 by itself cannot do it. Each stored profile currently has up to four
influences, so a blended profile must define how to combine, reduce, and normalize the influences.

### 4.4 Transition-only morph and endpoint handoff

Treat the morph carrier as a temporary transition asset. It may use the source topology and the
baked target produced by the offline editor. During the transition, render and deform this carrier
with the canonical skeleton. At completion, switch to a skeletal-only endpoint MSH, which uses
ordinary skeletal rendering, and retire the temporary morph instance when it is no longer needed.

The handoff must preserve the visible skeleton pose. If the endpoint is derived from the same
carrier, it has the same canonical skeleton, weights, and clips. The current Lua API also supports
`enableSkeletalPoseSharing()`: a skeletal-only endpoint can follow the transition mesh's evaluated
pose palette while both are loaded, subject to strict skeleton and execution-path compatibility.
This is a candidate handoff that avoids advancing a second animation player; it needs a runtime
round-trip check, especially when the transition mesh uses the CPU morph fallback. If using the
original destination MSH instead, the runtime handoff must verify that its canonical bind data is
compatible and decide how its animation state is continued.

The supplied `Rat-to-be-saved.msh` -> `Rat-cyclops.msh` pair does not satisfy direct skeleton
compatibility: the source has 34 bones and the destination has 28. Their 28 common bone names and
stable IDs match, but the source has six additional end bones and the bind transforms differ. The
engine's strict sharing check rejects the pair at the bone-count check. The agreed lowest-cost route
is to treat the source skeleton, weights, and animation clips as canonical throughout, then
export a skeletal-only derived MSH by baking the full morph into the carrier's base geometry. The
original destination MSH would remain a geometric reference; using its rig or animation clips
would require skeleton normalization or retargeting before handoff. A direct bake of the mapped
endpoint to source-carrier geometry preserves the source topology and weights, but is not the same
as displaying the original destination MSH.

Using a new MSH section does not by itself reduce the cost of morph evaluation. Sections 45/46
already store the baked transition target and its weight clip, so no new geometry section is needed.
The proposed texture section exists to carry target appearance metadata, not to optimize geometry.
Whichever representation is chosen, the transition object should stop rendering after the handoff so
ordinary endpoint rendering no longer pays morph-specific work.
Precomputed transition samples are another possible tradeoff if profiling identifies morph
  evaluation as a bottleneck: they may reduce per-frame interpolation work, at the cost of larger
assets, more resident memory, and possible geometry-buffer updates. Defer this until measurements
show that the existing single-target GPU/CPU paths miss the chosen budget.

### 4.5 Destination texture transition

The Cyclops diffuse texture must fade in over the source texture during the transformation. Keep the
carrier's original UVs and project destination texture samples into the carrier's UV atlas using the
same triangle and barycentric correspondence as the geometry. Bake a final target atlas that keeps
the source appearance outside transformed regions and contains the transferred Cyclops appearance
inside them. A dedicated morph render path blends the source and target atlas samples using the
active target weight. This makes the endpoint atlas usable as an ordinary diffuse texture as well.

The likely MSH representation is a new optional section (candidate section 52, since sections
49-51 are assigned) containing the carrier geometry signature, morph target ID, and transferred
texture path. The runtime adds one texture sample during the transition. The skeletal-only endpoint
uses the transferred image and carrier UV atlas as its ordinary diffuse material, so steady-state
rendering needs no morph or texture-transition work. The offline bake must preserve UV island seams
and avoid color bleeding; the runtime shader must support the texture blend on every enabled backend.

## 5. Implementation stages

1. **Asset feasibility:** evaluated with the supplied local pair `Rat-to-be-saved.msh` ->
   `Rat-cyclops.msh` (the files are outside the repository). Both are V11 meshes with zero default
   object transforms and one render subset. The source has 5,768 vertices/5,204 triangles; the
   destination has 11,567 vertices/10,405 triangles. Their bounds share Y=0..20 and are broadly
   aligned, while the destination is wider and deeper. Using the source as carrier preserves its
   existing 34-bone skeleton and weights, so no weight transfer is needed for this route. The
   carrier has about half the destination's vertex density, so fine destination details may be
   lost. Both meshes have one render subset, so render-subset controls cannot isolate the arms or
   face; the newly added paired surface masks offer that control but still need visual validation.
   The current geometric correspondence module projected all source vertices to the
   destination surface with no distance limit: mean distance 0.477, RMS 0.608, p95 1.153, maximum
   2.124 in asset units. These distances measure proximity only; they do not prove semantic matches.
   Mapping destination vertices back to the source carrier gave mean 0.848, RMS 1.326, p95 3.606,
   maximum 5.328.
2. **Correspondence experiment:** the first editor slice is available in
   `editor/mesh_morph_transition.lua`. It loads both MSH files, lets the author select a
   source and destination render subset, builds a destination triangle BVH on demand, maps source
   vertices to closest destination-surface points in incremental batches, reports unmatched counts
   and distance statistics, and optionally limits projection distance. This is a geometric seed,
   not a semantic or anatomical correspondence. The editor currently has no coordinate alignment,
   bone constraints, mask visualization, or manual map-point correction UI.
   The supplied pair produced complete geometric projections, but those still need visual and
   semantic review before they can be accepted as authored correspondences.
3. **Morph authoring:** the editor can bake the current map as one target on the source carrier,
   recompute target normal deltas when source normals are available, preview runtime weights from 0
   to 1, and export a derived MSH without overwriting the source. The editor now supports one
   polygon region on each input mesh and uses their independent masks to limit the source vertices
   and destination triangles. It reuses `morph_surface_regions.lua`, `morph_surface_shapes.lua`, and
   `morph_surface_topology.lua`; point picking, region mask rebuild, and projection run on explicit
   authoring actions. The current shared region algorithm selects a binary patch around a planar
   polygon, so curved character regions and the selected vertices must be validated visually on the
   supplied pair. Multiple named region pairs, mask visualization, a saved authoring sidecar, and
   manual map-point correction remain future work. The editor still supports whole MSH render
   subsets as a second filter.
4. **Runtime round trip:** the editor lists source skeletal clips and can play or stop one on the
   runtime morph preview while the morph weight changes. It can also build a skeletal-only endpoint
   preview by applying the full-weight mapped geometry to a clone of the source carrier, recomputing
   endpoint normals, removing morph clips/targets, saving a temporary MSH, and loading it through the
   runtime mesh path. The endpoint retains the source rig, weights, skeletal clips, and currently the
   source texture. Morph authoring and endpoint baking require the source MSH to have one geometry
   frame. Compare the morph preview at weight `1` with the skeletal endpoint and play the
   same source clip on each. Verify visually that the endpoint MSH export reloads and both paths
   deform consistently. Transferring and blending the Cyclops texture remains pending. When both
   meshes are loaded, test whether pose sharing preserves the animated pose on the target backend.
5. **Handoff and performance:** compare skeletal-only rendering with morph-plus-skeletal rendering
   on representative devices for the platforms/backends intended for the first game. No single
   restrictive device has been identified, so report results per device and path rather than
   selecting an arbitrary universal worst case. Compare the same character, scene, skeleton, and
   camera in Release mode. Record CPU/GPU paths, carrier vertex count, affected vertex count, active
   target count, peak memory, and frame cost during transition. Increase the number of morph-active
   mesh instances in the same frame in steps to find the supported workload for each device/path.
   Draw calls may execute sequentially; record the total frame cost. Complete the handoff to the
   skeletal-only endpoint MSH and confirm that the temporary morph path is no longer rendered.
6. **Evaluate extensions:** decide whether the implementation needs multiple staged morph targets,
   blended section-48 profiles, or topology-changing secondary parts. The Cyclops texture transition
   is part of this delivery, not an optional extension.

The editor is registered in the Linux, macOS, and Windows developer launchers. It preserves the
source carrier MSH data when baking a morph target, including its existing skeletal data. The
endpoint export and runtime preview now bake mapped geometry and remove morph data, but keep the
source texture until texture transfer is implemented. The editor does not yet blend section-48
profiles or inspect whether the destination uses the same canonical bind pose. The viewport can
inspect source, destination, runtime morph preview, and skeletal-only endpoint preview separately;
both runtime previews have controls for playing source MSH skeletal clips. The supplied pair has
been inspected from its MSH data and through the geometric correspondence module; paired-region
mapping, endpoint round-trip, and visual consistency still need visual verification.

Before optimizing, define which costs have budgets: CPU time, GPU time, peak memory while both
transition and destination assets are available, asset load/handoff latency, and packaged asset
size. These costs trade off against one another, so “lowest cost” needs a target device and workload.
Also choose whether the destination is preloaded to avoid a handoff hitch or loaded on demand to
reduce peak memory.

Expensive mapping and baking should run only after inputs or authoring controls change. Viewport
preview may update per frame, but an idle editor must not continuously recompute correspondence,
rebuild full meshes, or rewrite MSH data.

## 6. MVP acceptance criteria

- Source and destination fixtures with different vertex counts and index layouts can be loaded.
- The authoring pipeline makes no assumption that source vertex `i` corresponds to destination
  vertex `i`.
- The author can draw independent source and destination polygons and constrain mapping to their
  paired region masks.
- A selected region transforms while unselected regions remain unchanged; the current mask has a
  hard boundary.
- The output is an approximation of the destination at full weight and preserves the exact source
  state at zero weight when the source is the carrier.
- The morph continues to follow the canonical skeleton at intermediate weights.
- Poor or ambiguous correspondence is visible and correctable in the editor; it is not silently
  accepted as a valid map.
- The transition MSH can be saved, loaded, and previewed through the runtime morph and skeletal
  paths.
- A skeletal-only endpoint MSH renders through the ordinary skeletal path after the transition
  handoff. For the supplied pair it is derived from the source carrier and uses the transferred
  Cyclops texture.
- The source texture is visible at weight `0`, the transferred Cyclops appearance is visible at
  weight `1`, and intermediate weights blend continuously. The endpoint MSH has no morph data.
- The transition and steady-state skeletal paths are measured separately on representative devices;
  the acceptable transition cost and duration remain a product decision.
- Expensive editor work is event-driven or explicitly requested, not repeated continuously while idle.

## 7. Risks and out-of-scope behavior

- **Correspondence quality:** geometric proximity can select the wrong anatomical surface. Bone
  constraints, paired regions, visual diagnostics, and manual corrections are planned parts of the
  authoring workflow. The current editor only provides geometric seed mapping and basic region
  contours; it does not yet expose those diagnostics or corrections.
- **Carrier resolution:** the carrier topology limits how closely the endpoint can match the target.
  A low-density or poor-quality source may require a denser carrier.
- **Rig weights:** sharing a skeleton does not automatically provide valid weights for an unrigged
  generated mesh. Weight generation/transfer quality is an early feasibility question.
- **Topology changes:** a fixed carrier cannot faithfully create or remove holes, disconnected
  pieces, or newly appearing geometry. Represent these as separate meshes/effects for the MVP, or
  evaluate an implicit/level-set approach as a separate project.
- **Appearance:** UV seams, atlas resolution, and bake quality can make the transferred Cyclops
  texture look worse than on its original mesh. Validate the baked atlas before accepting the
  transition.

## 8. Open decisions

- Which available device/backend combinations should the first performance pass cover? No single
  restrictive target has been identified so far.
- How many mesh instances may have an active morph transition in the same frame, and what carrier
  vertex/target counts represent the expected worst case? This is a frame workload count, not a
  parallel-rendering requirement; the cap has not been specified.
- What are the acceptable CPU/GPU time, peak-memory, asset-size, and handoff-latency budgets?
- Should the destination MSH be preloaded before transformation or loaded on demand?
- Are separate meshes/effects acceptable for tears, accessories, and other topology-changing parts?
- Should future workflows support generating/transferring weights for carriers without the agreed
  canonical rig, or require a pre-weighted carrier?
- The first transition uses one linear source-to-destination target. Add staged targets only if the
  preview shows that a direct path through geometry is visually unacceptable.

## 9. References

- [Morph Editor](morph-editor.md)
- [Mesh V11 format](mesh-v11-format.md)
- [Realtime skeletal animation](realtime-skeletal-animation.md)
- [Mesh surface correspondence research](https://onlinelibrary.wiley.com/doi/full/10.1111/cgf.13624)
- [OpenVDB level-set morphing](https://www.openvdb.org/documentation/doxygen/classopenvdb_1_1v13__1_1_1tools_1_1LevelSetMorphing.html)
