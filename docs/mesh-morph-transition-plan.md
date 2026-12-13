# Mesh Morph Transition Plan

Status: **The editor and first runtime contract are implemented. The WorkTree has Source, Destination, Texture atlas, Compare poses, and Morph stages, with 3D lighting available in every stage. It saves authoring choices, language, preview state, carrier paths, runtime output path, and atlas paths in an `.mmtp` project, then recomputes mappings and carrier previews when reopened. The optional MSH V11 section 52 stores external paths and animation handoff values; the editor can export a source-MSH copy with that descriptor, and `modules/mesh_morph_transition_runtime.lua` preloads the source, both carriers, and exact destination, then coordinates progress, clip playback, texture atlases, and visibility. At progress 1 it pauses on the destination's final clip sample and can transfer destination ownership to the game. The timeline and runtime default to the authored transition duration. Visual verification of the exported MSH handoff and performance measurements remain pending.**

This document records the product behavior and technical direction for transitioning between two MSH meshes with different topology and potentially different skeletons. The source-topology carrier is temporary. The destination MSH remains the final asset.

## 1. Goal

Provide an offline workflow to author a visual transition from a source MSH to a destination MSH. The temporary morph carrier may approximate the destination. At the end of the transition, runtime hands rendering and animation over to the original destination MSH.

The feature must not require the source and destination to share topology, vertex order, or skeleton. It must support authoring a transition on selected surface regions.

## 2. Product behavior

The latest design direction is:

- At transition weight 0, render the source state exactly.
- For weights strictly between 0 and 1, render a temporary carrier with morph deformation and the transition texture blend. Use a source-topology carrier before progress 0.5 and a destination-topology carrier after 0.5.
- At progress 0.5, both carriers should represent a similar intermediate shape and appearance before the runtime switches between them.
- At weight 1, stop rendering the carrier and activate the original destination MSH.
- The destination keeps its original geometry, indices, UVs, material, textures, skeletal weights, skeleton, and animation clips.
- The source rig drives the first half and the destination rig drives the second half. The destination rig also drives the final destination MSH.
- The MVP pairs source and destination clips by identical name, but their durations may differ. The editor selects the source time to hold at the 0.5 handoff and the destination clip time to start from, independently. Each defaults to 50% of its own clip duration.
- Morphing is transition-only. Steady source and destination states use ordinary skeletal rendering.
- A transition MSH should describe which destination MSH receives the handoff. It should reference that asset rather than embed a duplicate destination mesh.
- The author can restrict the transition to selected surface regions. Here, a region is a morph-authoring mask, not an MSH render/material subset.
- Several characters may be transitioning in one frame. Draw calls may execute sequentially; this is an instance-count workload, not parallel rendering.

This supersedes the earlier plan to use one canonical source skeleton for both states and transfer destination weights onto it. Destination weight transfer is not required for the final product endpoint.

## 3. Engine capabilities and current findings

MSH V11 sections 45 and 46 already store morph targets and their weight clips. Target deltas are tied to the frame-zero vertex count and order of the mesh that carries them. This supports the temporary carrier but cannot turn its topology into the destination topology.

Section 48 stores alternate skeletal weight profiles for the same skeleton and vertex count. It does not blend rigs or transfer weights between meshes, so it is not part of this handoff design.

Morph evaluation adds work compared with ordinary skeletal rendering. The amount depends on the backend, the selected GPU or CPU path, vertex count, and active targets. The carrier should leave the render path at handoff so the destination does not pay morph costs.

The supplied pair has different native rigs: Rat-to-be-saved has 34 bones and Rat-cyclops has 28. The runtime's skeletal pose-sharing check requires compatible skeletons and bind transforms, so it cannot pass the source pose palette directly to the original Cyclops mesh. The destination must use its own rig after handoff; animation continuity needs an explicit policy.

The Lua mesh API already exposes skeletal clip names, durations, current time, play, and seek. The first pairing and midpoint synchronization can use these calls; the new work is the transition coordinator and its asset metadata, not a new skeletal playback primitive.

Binary inspection of the current Downloads files explains the two endpoint results:

- Rat-cyclops.msh has 11,567 vertices, 10,405 triangles, and 28 bones.
- mesh_morph_transition_endpoint.msh has 5,768 vertices, 5,204 triangles, and 34 bones. It is the source-topology approximation.
- mesh_morph_transition_exact_destination.msh has the destination's vertex positions, indices, and UVs, but carries the 34-bone source rig and algorithmically transferred weights. It is not the original destination rig. Its awkward arm deformation is consistent with those transferred weights.

The exact-destination export was useful to prove that destination geometry and UVs can be copied into an MSH, but it is no longer the desired product endpoint. Do not continue improving destination-to-source weight transfer for this design.

The runtime morph texture association is currently per mesh instance. The editor can bake a destination-color atlas into carrier UV space and blend it during the transition. At handoff, the destination MSH uses its own original texture and UV mapping.

MSH V11 content readers reject unknown section types. Section 52 now has explicit support in the runtime and Mesh Debug readers and writer, so transition metadata remains optional for files without it.

## 4. Chosen MVP design

### 4.1 Two topology-specific carriers

Use a bidirectional carrier approach. The forward carrier uses source topology, UVs, weights, and rig; its morph target projects selected source vertices toward the destination. The reverse carrier uses destination topology, UVs, weights, and rig; its morph target projects selected destination vertices toward the source. Neither carrier needs weights transferred to the other rig.

Let p be the overall transition progress from 0 to 1. For the default crossover at 0.5:

- At p=0, show the source state with forward morph weight 0.
- For 0<p<0.5, show the forward carrier with morph weight p.
- At p=0.5, both carriers are at morph weight 0.5. Switch from the forward carrier to the reverse carrier here.
- For 0.5<p<1, show the reverse carrier with morph weight 1-p. This plays the destination-to-source target backward, returning the destination-based carrier toward its original shape.
- At p=1, show the original destination MSH and retire the reverse carrier.

The MVP crossover is p=0.5. The forward carrier's local morph weight is p on [0, 0.5]; the reverse carrier's local morph weight is 1-p on [0.5, 1]. Thus global progress 1 corresponds to reverse-carrier weight 0, where its base geometry matches the destination shape; runtime then switches to the exact destination MSH. The midpoint should represent approximately the same surface from both carrier directions. This is not guaranteed by nearest-surface mapping: the maps are not necessarily reciprocal, one-to-one, or anatomically correct. Inspect and correct both maps. A short crossfade around p=0.5 is a fallback if a direct carrier switch is visible.

For this asset pair, the destination-based carrier has about twice as many vertices as the source-based carrier (11,567 versus 5,768). Only one carrier needs to render at a time except during an optional midpoint crossfade, but the second half may have higher morph cost and both carriers increase memory if preloaded.

The source state at p=0 and destination state at p=1 must use their original geometry and ordinary skeletal paths. The temporary carriers must match those baseline frames exactly at morph weight 0.

### 4.2 Transition metadata in MSH

The selected design is an optional section-52 transition descriptor on a copy of the source MSH. It references external assets rather than embedding their geometry or rigs, and identifies the forward carrier, reverse carrier, and original destination MSH.

A descriptor identifies:

- A named transition and the morph clip/target on each carrier.
- The original destination MSH and reverse-carrier asset references.
- The texture atlas for each direction: destination appearance in source UV space and source appearance in destination UV space.
- The crossover progress, normally 0.5, and the weight curves for both carriers.
- The paired source/destination animation name.
- The source clip's handoff time and destination clip's start time. These may differ and default independently to 50% of their clip durations.

A MSH-level descriptor makes the transition self-describing, but a runtime coordinator still has to own the source, both carriers, and destination mesh instances, switch visibility at the crossover and endpoints, and release resources. The MSH file alone cannot switch a live renderable to a different asset. The first implementation uses a Lua controller around existing mesh objects; consider a native engine API only if the Lua version proves the contract.

Do not serialize the correspondence recipe or embed both complete MSH files. Keep the destination as an ordinary external asset and include it in the packaged dependencies.

Section 52 version 1 is implemented. It stores a transition name; relative forward/reverse carrier and destination MSH paths; carrier target names; optional forward/reverse atlas paths; optional paired animation names; then crossover progress, default duration, source handoff time, and destination start time. Paths are relative to the descriptor MSH. It does not embed mesh data or the correspondence recipe. The runtime mesh getter exposes this metadata, while asset loading and mesh switching stay in the Lua coordinator.

### 4.3 Runtime state and baton handoff

The Lua coordinator switches visible meshes at three boundaries: source at 0, forward-to-reverse carrier at the crossover, and original destination at 1. It copies the source renderable's transform to the active carrier or destination and uses each mesh's own rig. The original destination never follows the source pose palette. The current implementation preloads all four meshes and optional atlases when creating a controller, favoring a smooth handoff at the cost of peak resident memory.

Preloading both carrier assets and the destination reduces load hitches but increases peak memory. Loading assets on demand reduces resident memory but may hitch at the midpoint or final handoff.

The first delivery targets a one-way source-to-destination transformation. The controller supports scrubbing and forward playback; reverse playback is not implemented.

### 4.4 Different rigs and animation continuity

The forward carrier uses source skeletal animation; the reverse carrier and final mesh use destination skeletal animation. The rigs cannot share an evaluated pose for this asset pair. The 0.5 switch is therefore both a topology switch and an animation-pose switch.

**Recommended low-cost MVP:** pair source and destination clips by identical name, while allowing their durations to differ. Independently select the source time to reach at progress 0.5 and the destination time to seek to at that handoff. Default both values to 50% of their own clip durations, but let the author adjust them to find a better visual fit. Continue the destination clip from that point on the reverse carrier and then the original destination MSH at progress 1. Do not add general runtime retargeting. Matching clip names alone do not guarantee matching motion, so review both poses and carrier shapes at the midpoint.

Each carrier is exported from its matching endpoint asset, so its paired clip must have the same duration as that endpoint's clip. The runtime loader validates each endpoint/carrier duration pair within 0.0001 seconds and rejects missing clips or out-of-range handoff times.

The source handoff time and destination start time are independent authored values in seconds; they do not need to match. Each defaults to half of its own clip duration. The controller must make progress 0.5 land on those selected animation samples. After the switch, the destination clip advances normally and continues across the final handoff into the original destination MSH.

If a hard midpoint switch still pops, evaluate a short crossfade between carriers. That overlap costs extra rendering briefly and may show ghosting when the geometry or poses differ. General pose retargeting is a larger feature and should be measured against this authored-pose approach.

The editor's preview and runtime coordinator now represent the intended native-destination handoff. Runtime visual continuity at the midpoint and exact destination handoff still require in-engine review.

### 4.5 Destination texture transition

For the forward carrier, blend destination appearance transferred into source UV space. For the reverse carrier, blend source appearance transferred into destination UV space. Their blend weights must follow the same curves as their geometry so the two carriers show approximately the same appearance at the midpoint. At weight 1, switch to the destination MSH and its original texture/UVs. No texture-transition shader work is needed after handoff.

The atlas bake projects covered carrier texels to the filtered destination surface and samples the destination triangle's UV. It avoids interpolating UVs across unrelated atlas islands. It remains an authoring diagnostic and needs inspection for mapped regions, seams, padding, and color bleeding.

## 5. Implementation stages

1. **Asset feasibility:** the supplied pair has different topology and rigs. Rat-to-be-saved has 5,768 vertices, 5,204 triangles, and 34 bones; Rat-cyclops has 11,567 vertices, 10,405 triangles, and 28 bones. Both have one render subset, so render-subset controls cannot isolate arms or face. The editor's paired surface masks can do this by region. Existing correspondence statistics are geometric proximity only and do not prove semantic matches.
   The additional Deamon pair is smaller and has matching clip names with different rigs: Deamon-3a has 2,117 vertices, 2,636 triangles, and 42 bones; Deamon-3b has 2,194 vertices, 2,752 triangles, and 51 bones. Both have one render subset and the same four clip names/durations (Running ACTION 0.5833 sec, Walking ACTION 0.9583 sec, Running NLA 0.625 sec, Walking NLA 1 sec). In bind pose, nearest-surface distance is mean 2.520 / P95 5.237 / max 6.841 for 3a-to-3b, and mean 3.886 / P95 7.242 / max 8.068 for 3b-to-3a. At a 2.375-unit cutoff (5% of their 47.5-unit height), 48.8% and 75.2% of carrier vertices exceed the cutoff respectively. The paired halfway surfaces are closer (mean 0.852 and 1.426 in the two directions), but this geometric diagnostic does not establish anatomical correspondence.
2. **Correspondence:** the editor loads both MSH files, selects source and destination subsets, builds a destination triangle BVH on demand, maps carrier vertices in batches, reports distances/unmatched counts, and can limit projection distance. This is a seed map. Coordinate alignment, bone constraints, mask visualization, and manual map correction remain future work.
3. **Morph authoring:** the editor can bake a target onto the source carrier, recompute normals when available, preview weights 0 to 1, and export without overwriting the source. Polygon regions can limit affected source vertices and destination triangles. Paired oriented boxes provide a local correspondence override: vertices inside a source box search only the paired destination box, while vertices outside every source box keep the global surface mapping. The reverse carrier uses the paired boxes in the opposite direction, and texture transfer follows the same local mapping. Boxes use each mesh's rest-pose coordinates; when placing them, show the mesh in its rest pose. The active box can be moved along world axes, rotated around world-axis rings, and resized symmetrically along its local axes in the viewport. Numeric center, size, and rotation controls remain available. When source boxes overlap, the smallest containing box wins. Box authoring and mapping still need visual review; their boundaries are currently hard switches, so place them where a correspondence seam will not cut across a visible surface. Manual per-vertex map correction remains future work.
4. **Bidirectional carrier validation:** the editor builds a destination-to-source geometric mapping and reverse morph carrier. The WorkTree has five ordered stages: Source, Destination, Texture atlas, Compare poses, and Morph. Source and Destination expose their direction-specific mapping, subset/region, animation sample, and half-transition scrubber. Texture atlas groups both atlas bake, preview, and export controls away from the mesh mapping controls. Compare poses displays both meshes side by side at independently selected times in a same-named skeletal clip. Atlas baking is optional. Morph is enabled after both directional mappings have at least one match; selecting it builds any missing carrier previews automatically. The bottom Timeline plays or scrubs global progress from 0 to 1, showing exact meshes at the endpoints and the corresponding carrier between them. A pose selector chooses each mesh's saved rest pose or its same-name skeletal animation pose. Newly created carriers immediately receive the selected pose mode, so scrubbing does not switch between rest and animation pose. Same-name clips use independently selected source handoff and destination start times, defaulting to half of each clip's duration. Animation-pose mode holds those sampled poses by default; an optional Timeline control advances the source clip to its handoff by progress 0.5, then advances the destination clip from its selected start time to its end. Scrubbing seeks the clips to the corresponding times. The resizable left panel keeps input widgets at a fixed width. Inspect both carriers around progress 0.5 for geometry, texture, seams, and rig-pose continuity; correct poor mappings before production use.
5. **Native destination handoff:** the editor exports a source-MSH copy with optional section 52 metadata that references both carriers and the original destination. The Lua runtime module loads the four assets, applies optional atlases, switches the visible mesh at the endpoints and crossover, synchronizes paired clips using independent handoff/start times, and preserves the source renderable transform. Verify exact source appearance at 0 and exact destination appearance at 1 in the engine. The existing exact-destination geometry export remains diagnostic and is not the final native-rig endpoint.
6. **Runtime texture and backend validation:** the atlas preview/export and per-instance texture blend now cover both carrier directions. Confirm each transferred atlas is used only by its carrier and the destination's original material appears at progress 1.
7. **Performance:** compare source-only, each morph-plus-skeletal carrier, and destination-only rendering in Release mode. Record backend, execution paths, vertex/target counts, setup/load and handoff latency, CPU/GPU frame cost, peak memory, and package size. Increase active transitions in one frame by steps, including 1, 2, 4, and 8. Record the cost of the midpoint overlap too if a crossfade is needed. No restrictive target device has been selected. A Linux Release build with OpenGL ES succeeded locally on 2026-12-11, but the runtime benchmark could not start because the process could not connect to X11 display :1. No frame-time or memory measurements were collected.
8. **Evaluate extensions:** consider reversible playback across the full transition, staged morph targets, or separate meshes for topology-changing parts only after visual review.

The editor has five WorkTree stages: Source, Destination, Texture atlas, Compare poses, and Morph. Source scrubs progress from 0 to 0.5; Destination scrubs 0.5 to 1. The atlas stage groups the forward and reverse appearance-transfer bake, preview, and export controls. Compare poses shows the two meshes side by side at independently chosen times in a same-named animation. Morph stays disabled until both directional mappings have at least one matched vertex, and selecting it builds any missing carrier previews automatically. The bottom Timeline plays and scrubs global progress, showing the exact source at 0, the source-topology carrier through 0.5, the destination-topology carrier after 0.5, and the exact destination at 1. The pose selector switches the source, destination, and morph previews between each mesh's saved rest pose and animation pose. Paired clip playback is optional and available in animation-pose mode: by default the selected poses remain paused, while the animation option advances the source clip to its handoff time before 0.5 and the destination clip from its selected start time after 0.5. A 3D lighting window is available in every worktree; its enabled state and settings stay active when switching worktrees. For runtime, `mesh_morph_transition_runtime` loads and owns the source, carriers, and destination from section 52, then exposes play, pause, resume, seek, progress, active-mesh, destination-transfer, and destroy operations. The runtime coordinator is implemented; visual handoff verification remains pending.

The editor saves authoring state as a versioned `.mmtp` project. It stores the two MSH paths, carrier paths, runtime output path, subset selections, paired clip and handoff times, region points, projection options, carrier target names, preview pose and timeline options, selected workspace, preview progress, language, camera, 3D preview lighting (enabled state, ambient and directional colors, and directional vector), atlas bake state, and saved atlas paths. Preview lighting is available in every worktree, remains active when switching worktrees, and does not change exported MSH files or baked texture atlases. Surface mappings and carrier meshes are derived from those inputs; opening a project recomputes both mappings and rebuilds both carrier previews automatically. `Ctrl+O` opens a project and `Ctrl+S` saves it. The Texture atlas workspace has one action that bakes both directions: destination appearance in source UV space and source appearance in destination UV space. Saving a project writes any completed, current atlas PNGs beside the project and records their paths, whether or not bake-on-save is enabled. The Project menu option bakes only missing or outdated atlases when saving. On open, the editor attempts to load each recorded atlas; a missing or unreadable atlas is treated as discarded and regenerated, with the result saved beside the project if baking succeeds. This editor project is separate from MSH runtime transition metadata. Remaining implementation work is visual/runtime verification and performance measurement with representative assets and backends.

Before optimizing, define budgets for CPU time, GPU time, peak memory, asset load/handoff latency, and packaged asset size. Preloading the destination avoids a load at handoff but keeps both assets resident. Loading on demand reduces peak memory but may hitch.

Expensive mapping and baking should run only after inputs or authoring controls change. An idle editor must not continuously recompute correspondence, rebuild full meshes, or rewrite MSH data.

## 6. MVP acceptance criteria

- Source and destination meshes with different topology and rigs load without topology or rig normalization.
- Weight 0 renders the exact source state through the ordinary skeletal path.
- The forward carrier is visible from progress 0 to 0.5 at morph weights 0 to 0.5; the reverse carrier is visible from 0.5 to 1 at morph weights 0.5 to 0.
- The midpoint carrier switch preserves approximately the same geometry, texture appearance, scene transform, and authored transition pose.
- Weight 1 hands off to the original destination MSH with its exact geometry, indices, UVs, texture, weights, native skeleton, and clips.
- The carrier stops rendering and incurs no steady-state morph cost after handoff.
- The source-session MSH identifies the intended carriers, destination, targets, atlases, and animation handoff through section 52 metadata.
- The carrier switch and final handoff preserve the scene transform and follow the chosen animation-entry policy without attempting incompatible pose sharing.
- The editor pairs same-named source/destination clips while allowing different durations.
- The editor independently selects the source handoff time and destination start time; both default to the midpoint of their respective clips.
- The editor WorkTree provides Source, Destination, Texture atlas, Compare poses, and Morph in that order; Morph is enabled after both directional mappings have at least one matched vertex, and it builds any missing carrier previews when selected.
- 3D lighting controls are available in every worktree, and the light settings remain active while switching worktrees.
- Saving and reopening an `.mmtp` project restores its MSH paths, authoring choices, selected workspace, preview progress, language, and 3D preview lighting; derived mappings and carrier previews are rebuilt automatically.
- One Texture atlas action generates both directional atlases. Saving a project persists completed, current atlases as PNGs beside it. The project menu can optionally generate missing or outdated atlases on save; opening a project regenerates recorded atlases that are missing or unreadable.
- Source and Destination each provide a slider to scrub their respective half of the transition.
- The pose selector consistently uses either each mesh's rest pose or its animation pose in the Source, Destination, and Morph workspaces and generated carrier previews.
- The editor's left panel can be resized while its input widgets keep a fixed width.
- The bottom Timeline can play, pause, restart, and scrub transition progress from 0 to 1, showing exact source/destination meshes at the endpoints and the appropriate carrier on each half.
- Animation-pose mode holds the source and destination rigs at their independently selected clip sample times by default, and offers optional clip playback synchronized to transition progress.
- Rest-pose mode keeps the entire transition in each mesh's saved rest pose and is not changed by scrubbing.
- The source clip reaches its selected handoff time at progress 0.5; the destination clip starts at its selected time there and advances to its end at progress 1.
- The Lua runtime coordinator preloads all referenced assets, exposes progress/scrub/playback operations, and transfers visibility to the exact destination MSH at progress 1.
- Selected regions can morph while unselected regions remain unchanged.
- Paired oriented boxes are saved in the `.mmtp` project and constrain correspondence in both directions. Vertices outside every box use global correspondence; the smallest containing source box wins on overlap. Texture transfer follows the selected paired mapping.
- The active paired box can be moved and rotated in the viewport with selectable gizmo modes; numeric center, size, and rotation controls remain available.
- Poor or ambiguous surface correspondence is visible and correctable; it is not silently accepted as semantic correspondence.
- Multiple characters can perform transitions in the same frame, with cost measured on representative devices.
- Expensive editor work is event-driven or explicitly requested.

## 7. Risks and out-of-scope behavior

- **Correspondence quality:** nearest-surface projection can select the wrong anatomical surface. Bone constraints, paired regions, and manual corrections may be needed.
- **Carrier resolution:** neither carrier can represent details absent from its own topology. The midpoint maps can disagree even at equal morph weights, so a visible pop may require corrections, a different crossover point, or a short crossfade.
- **Rig and animation handoff:** pose sharing is unavailable for incompatible rigs. The midpoint changes rigs as well as topology. If authored entry poses do not look continuous, retargeting becomes a separate scope increase.
- **Memory and load cost:** preloading both MSH assets costs peak memory; loading the destination at handoff can cause a hitch.
- **Texture appearance:** UV seams, atlas resolution, padding, and color bleeding can reduce transition quality. The destination's native texture is restored at handoff.
- **Topology changes:** one fixed carrier cannot create/remove holes or disconnected pieces. Use separate meshes/effects for the MVP, or evaluate another representation later.

## 8. Open decisions

- What source exit pose and destination entry pose should meet at the crossover?
- Should the destination be preloaded before the transition, or loaded on demand at handoff?
- Is a short forward/reverse carrier crossfade acceptable if the two midpoint approximations or poses do not match closely enough?
- Should the first delivery be one-way only, or must it support reversing from destination back to source?
- How many active transitions and what carrier/target sizes represent the expected workload? The frame-count meaning of simultaneous transitions is established, but the cap is not.
- What are the acceptable CPU/GPU time, peak-memory, asset-size, and handoff-latency budgets?
- What correction UI is needed for poor surface correspondences?

## 9. References

- [Morph Editor](morph-editor.md)
- [Mesh V11 format](mesh-v11-format.md)
- [Realtime skeletal animation](realtime-skeletal-animation.md)
- [Mesh surface correspondence research](https://onlinelibrary.wiley.com/doi/full/10.1111/cgf.13624)
- [OpenVDB level-set morphing](https://www.openvdb.org/documentation/doxygen/classopenvdb_1_1v13__1_1_1tools_1_1LevelSetMorphing.html)
