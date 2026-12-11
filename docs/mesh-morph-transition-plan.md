# Mesh Morph Transition Plan

Status: **Paired regions, animated carrier preview, exact-geometry endpoint bake, initial weight transfer, runtime texture blend, and editor handoff rehearsal added; visual/backend validation and performance pending**

This document records the requirements, technical direction, and current implementation state for
authoring a continuous transformation between two MSH meshes with different topology. The editor
workflow and a one-shot handoff rehearsal are implemented; final visual quality and backend
validation remain open.

## 1. Goal

Provide an offline editor workflow for transitioning from a source MSH toward a destination MSH
that may have different topology. The temporary morph carrier may approximate the destination during
the transition, but the final state must display the destination's exact geometry and UVs. The
transformation may affect selected surface regions rather than the entire character. The final mesh
uses the source's canonical skeleton, with destination-vertex weights transferred to that rig.

The working example is a character body transformation. The workflow should remain useful for
other MSH-backed objects and should not depend on manual retopology of both input assets.

## 2. Agreed requirements

- The source and destination input meshes do not need matching topology or vertex order.
- The temporary carrier may approximate the destination during the morph; after handoff, the final
  geometry and UVs must match the destination MSH exactly.
- The authoring tool is offline and may perform expensive correspondence, transfer, and baking.
- A single canonical skeleton is shared by the source and destination transformation states.
- Both the temporary transition mesh and final destination geometry remain deformable by the same
  canonical skeleton.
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
switching to a skeletal-only endpoint mesh afterward. An earlier carrier bake applies the mapped
positions to the source topology and removes morph data. It is a diagnostic approximation only: it
cannot preserve details absent from the source topology and does not copy destination UVs or texture.
The product endpoint must instead retain destination geometry and UVs, then use the canonical source
skeleton with weights transferred to destination vertices. The editor now implements this bake with
an initial nearest-triangle transfer; it still needs visual and animated validation.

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
to a skeletal-only endpoint MSH and retire the temporary morph instance. The exact destination MSH
cannot be used unchanged because its skeleton is not compatible with the source rig. The selected
route is to keep the destination geometry, UVs, and material while replacing its skeletal data with
the canonical source rig and transferred vertex weights. See
`MESH::setSkeletalWeightProfile()` and
`hasActiveMorphPose()` in `src/render/mesh.cpp` for the current profile and dispatch rules.

## 4. Proposed MVP direction

### 4.1 Output mesh and correspondence

Use a fixed-topology **carrier mesh** for the temporary runtime transition. The initial
implementation uses the source mesh as carrier so the transform begins at the exact source state.
At full weight, this transition carrier approximates the destination; it is not the final endpoint.
The final endpoint uses the destination's original geometry, indices, UVs, and material data. This
keeps destination detail even when the carrier has fewer vertices.

The editor loads both inputs in the canonical skeleton's reference pose, lets the author identify
source and destination regions, and computes a surface correspondence. A candidate automatic seed
is projection from each selected carrier vertex to a point on a destination triangle, with
region and bone constraints to reduce incorrect matches. The editor must show the mapping and let
the author correct poor or ambiguous correspondences. Nearest-surface projection alone is not a
reliable semantic match when surfaces are close together, such as an arm beside a torso.

The mapped target positions become deltas on the carrier mesh. Vertices outside a selected region
keep zero delta. The current region mask is binary; boundary falloff and optional intermediate
targets can be added after the first character result is visually validated. The carrier uses the
canonical skeleton during transition. A separate endpoint bake retains destination geometry and
uses transferred weights for that same skeleton.

### 4.2 Authoring project and runtime MSH

Keep source/destination paths, asset signatures, region pairs, correspondence edits, transferred
weight data, transferred texture output, and editor settings in an authoring project sidecar. Bake
the transition carrier and exact destination endpoint into derived runtime MSH assets.

For transition geometry, reuse MSH sections 45/46 for baked targets and weight clips. Their
frame-zero topology check remains useful because the baked deltas are authored against the carrier.
The exact endpoint is a separate skeletal-only MSH using destination geometry and UVs, with the
canonical source skeleton and transferred weights. Do not add a section solely to preserve the two
input meshes or the editor's correspondence recipe. Texture transition data is separate: the
likely low-cost route is to bake destination texture samples into an image aligned with the carrier's
UV atlas, then store its path, carrier geometry signature, and associated morph target in a new
optional MSH section (candidate section 52; sections 49-51 are already assigned). Runtime can blend
source and transferred texture samples using the same morph weight. The endpoint uses the original
destination texture and UVs, so the transfer atlas is needed only during the carrier transition.

Do not serialize the input meshes or correspondence recipe into the runtime MSH. Runtime consumes
the baked transition carrier, exact endpoint MSH, and optional texture-transition metadata; it does
not rebuild correspondence or transfer weights.

### 4.3 Destination weights for the canonical rig

The exact destination endpoint keeps its geometry and UVs but replaces its incompatible rig with the
canonical source skeleton. Destination vertices need new weights; source vertex weights cannot be
copied by index because topology and vertex counts differ. The first transfer candidate is to map
each destination vertex to a source triangle in the shared bind/reference pose, interpolate that
triangle's source bone weights with barycentric coordinates, combine duplicate influences, retain
the four strongest, and normalize. Bone-aware regions and manual review/painting are needed where
nearest-surface transfer chooses the wrong anatomical part or where the destination adds new shapes.

The engine APIs remove canonical weights, import unskinned destination subsets, and set validated
per-vertex weight batches. The editor clones the source MSH to retain its exact skeleton and clips,
replaces its geometry with destination subsets/materials, then applies transferred weights in
destination vertex order. Validate vertex ordering, material/UV preservation, and animation
deformation. After copying subsets, the endpoint adopts the destination's normal and UV-presence
flags rather than retaining the source clone's flags. The existing automatic bone-weight generator
uses distances to the destination mesh's own bones; it does not transfer weights to another
skeleton.

The endpoint removes section-48 alternate weight profiles from the source clone because those
profiles are indexed by the source topology and vertex order. Preserving them requires a separate
transfer for each profile; this milestone transfers only the canonical section-42 weights.

Section 48 stores alternate weight profiles for the same skeleton and vertex count. It changes
skinning weights, not geometry, and cannot transfer destination weights or make incompatible rigs
compatible. Profile blending remains a possible later extension only if visual validation shows
that one canonical weight set causes artifacts during the morph.

### 4.4 Transition-only morph and endpoint handoff

Treat the morph carrier as a temporary transition asset. It may use the source topology and the
baked target produced by the offline editor. During the transition, render and deform this carrier
with the canonical skeleton. At completion, switch to a skeletal-only endpoint MSH with the exact
destination geometry and UVs, transferred to the canonical source rig, then retire the temporary
morph instance when it is no longer needed.

The handoff must preserve the visible skeleton pose. The endpoint build must copy the canonical
skeleton and clips from the source asset without changing stable bone IDs or bind transforms. The
endpoint has different geometry and transferred weights, but the same canonical skeleton. The
current Lua API also supports
`enableSkeletalPoseSharing()`: a skeletal-only endpoint can follow the transition mesh's evaluated
pose palette while both are loaded, subject to strict skeleton and execution-path compatibility.
The editor now offers a handoff rehearsal for a single active source clip: it checks that pose sharing
is active, starts the same clip on the endpoint at the source clip time, switches to the endpoint,
and retires the temporary morph preview. The endpoint then advances its own animation player. This
does not transfer layered or cross-faded animation state, and visual round-trip validation remains
pending, especially for the CPU morph fallback.

The supplied `Rat-to-be-saved.msh` -> `Rat-cyclops.msh` pair does not satisfy direct skeleton
compatibility: the source has 34 bones and the destination has 28. Their 28 common bone names and
stable IDs match, but the source has six additional end bones and the bind transforms differ. The
engine's strict sharing check rejects the pair at the bone-count check. The selected route is to
keep the source skeleton, weights as transfer references, and animation clips canonical while
preserving the exact destination geometry and UVs in the final endpoint. The destination's original
rig will not drive that endpoint. The bake already implemented from the source carrier remains a
diagnostic approximation and is not the product endpoint.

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
carrier's original UVs, rasterize its transformed triangles into that UV atlas, then project each
covered texel position onto the nearest point of the filtered destination surface. Sample the
destination triangle's UV at that point so the bake does not interpolate UV coordinates across
unrelated atlas islands. Keep the source appearance outside transformed regions. The runtime morph
path attaches this transferred atlas to one mesh instance and blends its samples with the source
texture using the active target weight. The editor preview uses this path while the morph weight
changes. This atlas is used only by the temporary carrier during transition; the exact endpoint uses
the destination's original texture and UV mapping.

The likely MSH representation is a new optional section (candidate section 52, since sections
49-51 are assigned) containing the carrier geometry signature, morph target ID, and transferred
texture path. This milestone does not add that section: the current Lua API association is transient
and per instance. During a transition the specialized shader adds one diffuse texture sample; meshes
without an attached target atlas retain the existing morph shader path. The skeletal-only endpoint
uses the destination's original texture and UVs, so steady-state rendering needs no morph or
texture-transition work. Backend shader paths have been added for OpenGL ES, DirectX 9, DirectX 11,
and Metal. Visual validation on those backends remains part of the runtime validation milestone. The
offline bake must preserve UV island seams and avoid color bleeding.

The editor's first texture-transfer slice reads one diffuse texture per input (shared by its render
subsets), rasterizes transformed carrier triangles into the source UV atlas, and projects each
covered texel position onto the nearest point of the filtered destination surface. It samples the UV
of that destination triangle rather than interpolating UV coordinates across carrier vertices, which
could smear color across unrelated destination UV islands. Source-region weights blend the two
colors per texel, and source pixels remain outside fully mapped carrier triangles. The CPU rasterizer
processes about 4,096 atlas texels per editor frame (at least one row), caps each image at 4M pixels
and 16,384 pixels per side, and offers an ImGui preview plus PNG export. This is an authoring
diagnostic artifact; it is not yet stored in MSH. The editor can attach it to the runtime morph
preview, where the target weight controls texture blending. Triangles with incomplete vertex
mappings or no active source-region weight are skipped, so unmatched areas need inspection.
Overlapping source UVs use the first triangle in mesh order that writes each pixel. Nearest-point
projection can still select the wrong nearby or overlapping destination surface; inspect the 3D
preview for that case. Multiple independent diffuse textures per input and atlas padding/dilation are
not supported in this slice.

## 5. Implementation stages

1. **Asset feasibility:** evaluated with the supplied local pair `Rat-to-be-saved.msh` ->
   `Rat-cyclops.msh` (the files are outside the repository). Both are V11 meshes with zero default
   object transforms and one render subset. The source has 5,768 vertices/5,204 triangles; the
   destination has 11,567 vertices/10,405 triangles. Their bounds share Y=0..20 and are broadly
   aligned, while the destination is wider and deeper. Using the source as carrier preserves its
   existing 34-bone skeleton and weights for the transition carrier. The carrier has about half the
   destination's vertex density, so fine destination details may be lost in the temporary morph.
   The exact endpoint still needs destination weights transferred to the canonical source rig.
   Both meshes have one render subset, so render-subset controls cannot isolate the arms or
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
4. **Runtime and endpoint round trip:** the editor lists source skeletal clips and can play or stop
   one on the runtime morph preview while the morph weight changes. It can also build and export a
   approximation by baking mapped positions into a source clone and removing morph data. This is a
   diagnostic output only: the screenshots show that its detail is insufficient for the final
   Cyclops endpoint. A local binary inspection of `mesh_morph_transition_endpoint.msh` found
   5,768 vertices and 5,204 triangles, matching the source carrier's topology; the Cyclops
   destination has 11,567 vertices and 10,405 triangles. That file is therefore the diagnostic
   approximation, not the exact-destination endpoint. The editor now maps every destination vertex
   to the nearest source triangle,
   interpolates its three source weight records barycentrically, retains the four strongest
   influences, and normalizes them. It clones the source MSH for the canonical skeleton and clips,
   replaces its geometry with destination subsets/material data, applies those weights, and offers
   exact-endpoint preview/export controls. This first transfer is a geometric seed and has not been
   visually validated or corrected. Compare the morph preview at weight `1` and both baked outputs
   under the same pose and lighting to distinguish carrier/correspondence loss from a possible
   normal-bake issue. Compare destination geometry/UV signatures before and after; inspect the
   transferred weight heatmap and test source clips. Morph authoring and endpoint baking currently
   require one geometry frame and matching vertex strides. The texture blend on the temporary
   carrier can be inspected as an offline target atlas and exported as PNG; runtime texture blending
   is implemented for the morph preview but still needs visual and backend verification. Optional
   MSH metadata remains pending. The first rasterizer requires one shared diffuse texture per input,
   uses fully mapped carrier triangles, and needs inspection at region boundaries. The editor now
   offers a one-shot handoff rehearsal at morph weight `1` with one active source clip. It verifies
   live pose-sharing compatibility, starts the matching endpoint clip at the current source time,
   switches to the exact endpoint, and destroys the temporary carrier. Visually validate pose
   continuity, especially when the carrier uses the CPU morph fallback. Layered and cross-faded
   skeletal states are not transferred by this first handoff slice.
5. **Handoff and performance:** compare skeletal-only rendering with morph-plus-skeletal rendering
   on representative devices for the platforms/backends intended for the first game. No single
   restrictive device has been identified, so report results per device and path rather than
   selecting an arbitrary universal worst case. Compare the same character, scene, skeleton, and
   camera in Release mode. Record CPU/GPU paths, carrier vertex count, affected vertex count, active
   target count, peak memory, and frame cost during transition. Increase the number of morph-active
   mesh instances in the same frame in steps to find the supported workload for each device/path.
   Draw calls may execute sequentially; record the total frame cost. Confirm the skeletal-only
   endpoint uses the ordinary render path and the destroyed carrier no longer renders. Performance
   measurements remain pending until representative devices are available. A Linux Release build
   with the OpenGL ES backend succeeded locally on 2026-12-11, but the runtime benchmark could not
   start because the process could not connect to X11 display `:1`. No frame-time, memory, or
   runtime execution-path measurements were collected in that attempt.
6. **Evaluate extensions:** decide whether the implementation needs multiple staged morph targets,
   blended section-48 profiles, or topology-changing secondary parts. The Cyclops texture transition
   is part of this delivery, not an optional extension.

The editor is registered in the Linux, macOS, and Windows developer launchers. It preserves the
source carrier MSH data when baking a morph target, including its existing skeletal data. Its
source-topology bake is explicitly a diagnostic approximation and retains source UVs, texture, rig,
weights, and clips. The editor now also builds an exact-destination-geometry endpoint with copied
destination subsets/material data, the canonical source rig/clips, and barycentrically transferred
weights. That transfer has no manual correction UI and needs visual and animated validation. The
editor can bake and preview/export a destination-color atlas projected onto the carrier UVs, then
attach it to the transient runtime morph preview so its diffuse sample follows the target weight. The
runtime association is not stored in MSH. The editor can rehearse handoff for one active source clip
by checking pose sharing, matching the endpoint clip time, switching views, and retiring the morph
preview. The editor does not blend section-48 profiles. The viewport
can inspect source, destination, morph preview, source-topology approximation, and exact endpoint
separately. Paired-region mapping, weight transfer, endpoint round-trip, runtime texture blend on each
backend, and visual continuity still need validation.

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
- The carrier preserves the exact source state at zero weight and provides a visually reviewed
  approximation during the transition.
- After handoff, the endpoint preserves the destination's exact geometry, indices, UVs, and texture.
- The endpoint carries the exact canonical source skeleton, stable bone identities/bind pose, and
  source skeletal clips, with valid transferred weights for every destination vertex.
- The morph continues to follow the canonical skeleton at intermediate weights.
- Poor or ambiguous correspondence is visible and correctable in the editor; it is not silently
  accepted as a valid map.
- The transition MSH can be saved, loaded, and previewed through the runtime morph and skeletal
  paths.
- A skeletal-only endpoint MSH renders through the ordinary skeletal path after handoff, contains no
  morph data, and visibly matches the exact destination geometry and UVs.
- The source texture is visible at weight `0`, the destination appearance is visible after handoff,
  and the temporary carrier blends between them during the transition.
- The transition and steady-state skeletal paths are measured separately on representative devices;
  the acceptable transition cost and duration remain a product decision.
- Expensive editor work is event-driven or explicitly requested, not repeated continuously while idle.

## 7. Risks and out-of-scope behavior

- **Correspondence quality:** geometric proximity can select the wrong anatomical surface. Bone
  constraints, paired regions, visual diagnostics, and manual corrections are planned parts of the
  authoring workflow. The current editor only provides geometric seed mapping and basic region
  contours; it does not yet expose those diagnostics or corrections.
- **Carrier resolution:** the carrier topology limits only the temporary morph's visual fidelity.
  The final endpoint keeps destination detail, but a large mismatch between carrier and endpoint can
  create a visible handoff; a short crossfade or denser transition carrier may be needed.
- **Rig weights:** destination geometry must be weighted for the canonical source skeleton. A
  nearest-surface barycentric transfer is only a seed; it can misassign limbs or novel anatomy and
  must be visualized, corrected, and tested through representative animations.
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
- What correction UI is needed for destination-to-canonical weight transfer: region constraints,
  bone-aware mapping, Paint Weights handoff, or all three?
- The first transition uses one linear source-to-destination target. Add staged targets only if the
  preview shows that a direct path through geometry is visually unacceptable.

## 9. References

- [Morph Editor](morph-editor.md)
- [Mesh V11 format](mesh-v11-format.md)
- [Realtime skeletal animation](realtime-skeletal-animation.md)
- [Mesh surface correspondence research](https://onlinelibrary.wiley.com/doi/full/10.1111/cgf.13624)
- [OpenVDB level-set morphing](https://www.openvdb.org/documentation/doxygen/classopenvdb_1_1v13__1_1_1tools_1_1LevelSetMorphing.html)
