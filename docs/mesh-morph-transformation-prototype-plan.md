# Mesh-to-Mesh Morph Transformation Prototype Plan

Status: **Prototype iteration 1 implemented; asset evaluation pending**

This document records the requirements, technical direction, and current prototype state for
authoring a continuous transformation between two MSH meshes with different topology. The first
editor slice is implemented; runtime handoff and production asset feasibility remain open.

## 1. Goal

Provide an offline editor workflow for shaping a runtime mesh from a source MSH toward an
approximation of a destination MSH. Source and destination may have different vertex counts,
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
The current runtime switches profiles immediately and rejects a non-default profile while facial
morph data is active. Profile blending alongside morphing is a possible later extension, not an
MVP capability. See [Realtime skeletal animation](realtime-skeletal-animation.md).

Morphing adds work to the skeletal-only path. The GPU morph path supplies morph weights and
indexed morph data to a specialized render shader alongside the skeletal palette. When the CPU
reference path is selected, changing morph weights evaluates per-vertex deltas and updates the
deformed buffer; CPU skeletal skinning adds its own per-vertex work. Actual cost depends on backend,
execution path, vertex count, and the number of active targets, so “slightly slower” is a hypothesis
to measure on representative devices.

The current GPU morph texture layout is sized from the full carrier vertex count and stored target
count, even when most deltas are zero. The CPU evaluator can skip zero-delta vertices while adding
sparse targets, but it still copies the base arrays and processes normals across the mesh when
weights change. Therefore, a subset morph does not automatically make the current render/deform
cost proportional to the selected region. A sparse runtime section could reduce storage and GPU
data traffic, but only with corresponding renderer support; changing the MSH encoding alone would
not guarantee faster rendering.

The current render path remains facial/morph-active while a manual weight override or clip is
selected, including a manual override whose value is zero. Merely setting a target to weight `1`
does not convert the asset into ordinary skeletal geometry. A transition-only design must hand off
to a destination skeletal MSH and retire the temporary morph instance, or otherwise bake a new
neutral destination asset. See `MESH::setSkeletalWeightProfile()` and
`hasActiveFacialPose()` in `src/render/mesh.cpp` for the current profile and dispatch rules.

## 4. Proposed MVP direction

### 4.1 Output mesh and correspondence

Use a fixed-topology **carrier mesh** as the runtime output. The initial prototype should try the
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
keep zero delta. Region falloff and optional intermediate targets can be used to control how the
change spreads and how it progresses. The output remains one weighted mesh driven by the canonical
skeleton.

### 4.2 Authoring project and runtime MSH

Keep source/destination paths, asset signatures, region pairs, correspondence edits, and editor
settings in an authoring project sidecar. Bake the resulting targets into a derived runtime MSH.

For the first prototype, reuse MSH sections 45/46 for the baked geometry targets and their weight
clips. Their frame-zero topology check remains useful because the baked deltas are authored against
the carrier mesh. Do not add a new MSH section solely to preserve the two original input meshes or
the editor's correspondence recipe.

Consider a new MSH section only if a later runtime requirement needs to evaluate correspondence or
rebuild the mapping from the two input meshes. The default runtime should consume baked data and
should not repeat editor work.

### 4.3 Weight profiles

Start with one valid carrier weight profile. If testing shows that a single skinning weight set
causes artifacts as the body changes, investigate blending a source and destination profile using
the same transformation progress. That would require runtime support to blend profiles while
morphing; section 48 by itself cannot do it. Each stored profile currently has up to four
influences, so a blended profile must define how to combine, reduce, and normalize the influences.

### 4.4 Transition-only morph and destination handoff

Treat the morph carrier as a temporary transition asset. It may use the source topology and the
baked target produced by the offline editor. During the transition, render and deform this carrier
with the canonical skeleton. At completion, switch to the destination MSH, which uses ordinary
skeletal rendering, and retire the temporary morph instance when it is no longer needed.

The handoff must preserve the visible skeleton pose and animation time. The prototype must verify
that source, carrier, and destination use compatible canonical bind data, and decide how the
current animation state is continued on the destination mesh. The destination asset may have its
own topology and vertex weights as long as they are authored for the same canonical skeleton.

Using a new MSH section does not by itself reduce the cost of morph evaluation. Sections 45/46
already store the baked transition target and its weight clip; a new section is only justified if
the prototype needs a different runtime representation, such as sampled transition geometry or
runtime correspondence data. Whichever representation is chosen, the transition object should stop
rendering after the handoff so ordinary destination rendering no longer pays morph-specific work.
Precomputed transition samples are another possible tradeoff if profiling identifies morph
evaluation as a bottleneck: they may reduce per-frame interpolation work, at the cost of larger
assets, more resident memory, and possible geometry-buffer updates. Defer this until measurements
show that the existing single-target GPU/CPU paths miss the chosen budget.

## 5. Prototype stages

1. **Asset feasibility:** pending. Choose one representative source/destination MSH pair and one canonical
   skeleton. Check alignment, output carrier density, and whether usable skin weights can be
   produced without manual retopology.
2. **Correspondence experiment:** the first editor slice is available in
   `editor/mesh_morph_transition_prototype.lua`. It loads both MSH files, lets the author select a
   source and destination render subset, builds a destination triangle BVH on demand, maps source
   vertices to closest destination-surface points in incremental batches, reports unmatched counts
   and distance statistics, and optionally limits projection distance. This is a geometric seed,
   not a semantic or anatomical correspondence. The editor currently has no coordinate adjustment,
   bone constraints, arbitrary polygon masks, or manual correction UI. Evaluate it with a real pair
   before choosing the next correspondence method.
3. **Morph authoring:** the editor can bake the current map as one target on the source carrier,
   recompute target normal deltas when source normals are available, preview runtime weights from 0
   to 1, and export a derived MSH without overwriting the source. The current subset choice is an
   MSH render subset; arbitrary painted/landmark regions, feathering, intermediate targets, and a
   saved authoring sidecar remain future work.
4. **Runtime round trip:** export a derived MSH, reload it, apply the morph while playing a skeletal
   clip, and confirm that the carrier geometry and skeleton work together.
5. **Handoff and performance:** compare skeletal-only rendering with morph-plus-skeletal rendering
   on representative devices for the platforms/backends intended for the first game. No single
   restrictive device has been identified, so report results per device and path rather than
   selecting an arbitrary universal worst case. Compare the same character, scene, skeleton, and
   camera in Release mode. Record CPU/GPU paths, carrier vertex count, affected vertex count, active
   target count, peak memory, and frame cost during transition. Increase the number of morph-active
   mesh instances in the same frame in steps to find the supported workload for each device/path.
   Draw calls may execute sequentially; record the total frame cost. Complete the handoff to the
   destination MSH and confirm that the temporary morph path is no longer rendered.
6. **Evaluate extensions:** decide whether the prototype needs multiple staged morph targets,
   material/texture transitions, blended section-48 profiles, or topology-changing secondary parts.

The initial editor is registered in the Linux, macOS, and Windows developer launchers. It preserves
the source carrier MSH data when baking a target, including its existing skeletal data. It does not
blend section-48 profiles or inspect whether the destination uses the same canonical bind pose.
The viewport can inspect source, destination, and runtime morph preview separately. This first
iteration has not yet been exercised with the team's production asset pair.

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
- A selected region transforms while unselected regions remain unchanged, apart from intentional
  falloff.
- The output is an approximation of the destination at full weight and preserves the exact source
  state at zero weight when the source is the carrier.
- The morph continues to follow the canonical skeleton at intermediate weights.
- Poor or ambiguous correspondence is visible and correctable in the editor; it is not silently
  accepted as a valid map.
- The derived MSH can be saved, loaded, and previewed through the runtime morph and skeletal paths.
- The final destination MSH renders through the ordinary skeletal path after the transition handoff.
- The transition and steady-state skeletal paths are measured separately on representative devices;
  the acceptable transition cost and duration remain a product decision.
- Expensive editor work is event-driven or explicitly requested, not repeated continuously while idle.

## 7. Risks and out-of-scope behavior

- **Correspondence quality:** geometric proximity can select the wrong anatomical surface. Bone
  constraints, paired regions, visual diagnostics, and manual corrections are part of the proposed
  workflow, not optional polish.
- **Carrier resolution:** the carrier topology limits how closely the endpoint can match the target.
  A low-density or poor-quality source may require a denser carrier.
- **Rig weights:** sharing a skeleton does not automatically provide valid weights for an unrigged
  generated mesh. Weight generation/transfer quality is an early feasibility question.
- **Topology changes:** a fixed carrier cannot faithfully create or remove holes, disconnected
  pieces, or newly appearing geometry. Represent these as separate meshes/effects for the MVP, or
  evaluate an implicit/level-set approach as a separate project.
- **Appearance:** destination materials, UVs, and texture changes are not yet specified. The first
  prototype should record whether geometry-only results are sufficient.

## 8. Open decisions

- Which platform/backend/device matrix should the first performance pass cover? No single
  restrictive target has been identified so far.
- How many mesh instances may have an active morph transition in the same frame, and what carrier
  vertex/target counts represent the expected worst case? This is a frame workload count, not a
  parallel-rendering requirement; the cap has not been specified.
- What are the acceptable CPU/GPU time, peak-memory, asset-size, and handoff-latency budgets?
- Should the destination MSH be preloaded before transformation or loaded on demand?
- Does the measured morph cost justify switching to a skeletal-only destination MSH immediately
  after the transition?
- Should the carrier be fixed to the source for the MVP, or should the author choose between source,
  destination, or a separately prepared carrier?
- Are separate meshes/effects acceptable for tears, accessories, and other topology-changing parts?
- Must the editor generate/transfer skin weights for unrigged inputs, or may the prototype require a
  pre-weighted carrier?
- Should material and texture appearance change with the transformation, or is geometry plus the
  source material sufficient for the first proof of concept?
- Is one linear source-to-destination target enough initially, or are multiple authored stages
  required for acceptable intermediate shapes?

## 9. References

- [Morph Editor](morph-editor.md)
- [Mesh V11 format](mesh-v11-format.md)
- [Realtime skeletal animation](realtime-skeletal-animation.md)
- [Mesh surface correspondence research](https://onlinelibrary.wiley.com/doi/full/10.1111/cgf.13624)
- [OpenVDB level-set morphing](https://www.openvdb.org/documentation/doxygen/classopenvdb_1_1v13__1_1_1tools_1_1LevelSetMorphing.html)
