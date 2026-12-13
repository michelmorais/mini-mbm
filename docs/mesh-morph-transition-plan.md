# Mesh Morph Transition Plan

Status: **The editor and paired runtime contract are implemented. The WorkTree has Source, Destination, Texture atlas, Compare poses, and Morph stages, with 3D lighting available in every stage. Version-7 `.mmtp` projects save authoring state, both runtime output paths, atlas paths, and language; only the current project version is accepted, with no migration for older editor projects. Mappings and editor previews are rebuilt when reopened. The editor exports two runtime-ready MSH files, each with its endpoint geometry/rig and one directional morph target. Suggested filenames use each input mesh name with `-origin.msh` and `-destination.msh` suffixes. Each output can explicitly overwrite its matching input MSH; the chosen paths are saved back into an existing project. Run at F5 opens an interactive preview that waits for Play; Save Preview As writes a Lua script that starts playback immediately without ImGui. Section 52 version 2 stores the matching pair metadata on both files; no third runtime carrier MSH is required. The Lua runtime module loads the pair, exposes a stable mesh-like `current` proxy, and uses the scheduler plugin so `play()` advances without a per-frame Lua update. It supports a completion callback and destination handoff. Visual verification of the two preview flows and validation on additional render backends remain pending. A prior Linux/OpenGL ES benchmark ran on Intel UHD 630: 1, 2, 4, and 8 instances stayed around 6.94 ms / 144 FPS in the measured phases. The results appear capped near 144 FPS, so they show no observed slowdown at this load but do not establish uncapped headroom or separate CPU/GPU cost.**

This document records the product behavior and technical direction for transitioning between two MSH meshes with different topology and potentially different skeletons. Editor candidates are temporary; runtime uses two endpoint MSH copies with directional morph targets. The destination copy remains the final asset.

## 1. Goal

Provide an offline workflow to author a visual transition from an origin MSH to a destination MSH. The directional morph targets may approximate the opposite endpoint. At the end of the transition, runtime renders the destination MSH copy with its native rig and animations.

The feature must not require the source and destination to share topology, vertex order, or skeleton. It must support authoring a transition on selected surface regions.

## 2. Product behavior

The latest design direction is:

- At transition weight 0, render the origin endpoint exactly.
- Between 0 and 0.5, render the origin MSH copy with its forward morph target and texture blend.
- At progress 0.5, the origin and destination endpoints should represent similar intermediate shapes and appearances; switch the visible endpoint.
- Between 0.5 and 1, render the destination MSH copy with its reverse morph target and texture blend.
- At weight 1, render the destination endpoint exactly, with its native rig and animations.
- The destination keeps its original geometry, indices, UVs, material, textures, skeletal weights, skeleton, and animation clips.
- The origin rig drives the first half and the destination rig drives the second half. The destination rig also drives the final destination endpoint.
- The MVP pairs source and destination clips by identical name, but their durations may differ. The editor selects the source time to hold at the 0.5 handoff and the destination clip time to start from, independently. Each defaults to 50% of its own clip duration.
- Morphing is transition-only. At the endpoints each directional target has weight zero, so ordinary skeletal rendering applies.
- The editor exports two modified MSH files, origin and destination, with paired section-52 metadata. By default they are separate files named from the input mesh stems. The author may explicitly choose to overwrite the matching input MSH; each output cannot overwrite the opposite endpoint, a carrier, or a texture. Runtime does not require a third carrier MSH.
- The author can restrict the transition to selected surface regions. Here, a region is a morph-authoring mask, not an MSH render/material subset.
- Several characters may be transitioning in one frame. Draw calls may execute sequentially; this is an instance-count workload, not parallel rendering.

This supersedes the earlier plan to use one canonical source skeleton for both states and transfer destination weights onto it. Destination weight transfer is not required for the final product endpoint.

## 3. Engine capabilities and current findings

MSH V11 sections 45 and 46 already store morph targets and their weight clips. Target deltas are tied to the frame-zero vertex count and order of the mesh that carries them. This lets each endpoint copy carry its directional target without changing its topology.

Section 48 stores alternate skeletal weight profiles for the same skeleton and vertex count. It does not blend rigs or transfer weights between meshes, so it is not part of this handoff design.

Morph evaluation adds work compared with ordinary skeletal rendering. The amount depends on the backend, the selected GPU or CPU path, vertex count, and active targets. At progress 1 the destination target weight is zero, so steady destination rendering follows its ordinary skeletal path.

The supplied pair has different native rigs: Rat-to-be-saved has 34 bones and Rat-cyclops has 28. The runtime's skeletal pose-sharing check requires compatible skeletons and bind transforms, so it cannot pass the source pose palette directly to the original Cyclops mesh. The destination must use its own rig after handoff; animation continuity needs an explicit policy.

The Lua mesh API already exposes skeletal clip names, durations, current time, play, and seek. The first pairing and midpoint synchronization can use these calls; the new work is the transition coordinator and its asset metadata, not a new skeletal playback primitive.

Binary inspection of the current Downloads files explains the two endpoint results:

- Rat-cyclops.msh has 11,567 vertices, 10,405 triangles, and 28 bones.
- mesh_morph_transition_endpoint.msh has 5,768 vertices, 5,204 triangles, and 34 bones. It is the source-topology approximation.
- mesh_morph_transition_exact_destination.msh has the destination's vertex positions, indices, and UVs, but carries the 34-bone source rig and algorithmically transferred weights. It is not the original destination rig. Its awkward arm deformation is consistent with those transferred weights.

The exact-destination export was useful to prove that destination geometry and UVs can be copied into an MSH, but it is no longer the desired product endpoint. Do not continue improving destination-to-source weight transfer for this design.

The runtime morph texture association is per mesh instance. The editor can bake a destination-color atlas into origin UV space and an origin-color atlas into destination UV space, then blend each during its half of the transition. At handoff, the destination MSH copy uses its own original texture and UV mapping.

MSH V11 content readers reject unknown section types. Section 52 now has explicit support in the runtime and Mesh Debug readers and writer, so transition metadata remains optional for files without it.

## 4. Chosen MVP design

### 4.1 Directional targets and runtime endpoint pair

The editor computes two directional approximations. Its forward candidate starts with source topology,
UVs, weights, and rig, and carries a target toward the destination. Its reverse candidate starts with
destination topology, UVs, weights, and rig, and carries a target toward the source. These candidates
are useful during authoring and are baked into two runtime endpoint MSH copies; the game does not
need separate carrier MSH files.

Let p be the overall transition progress from 0 to 1. For the default crossover at 0.5:

- At p=0, show the origin endpoint with forward morph weight 0.
- For 0<p<0.5, show the origin endpoint with forward morph weight p.
- At p=0.5, both endpoints represent their halfway shape at morph weight 0.5. Switch the visible MSH.
- For 0.5<p<1, show the destination endpoint with reverse morph weight 1-p.
- At p=1, show the exact destination endpoint with reverse morph weight 0.

The midpoint should represent approximately the same surface from both directions. This is not
guaranteed by nearest-surface mapping: the maps are not necessarily reciprocal, one-to-one, or
anatomically correct. Inspect and correct both maps. A short crossfade around p=0.5 is a fallback if
a direct endpoint switch is visible.

The endpoint MSH files each retain their native topology and rig. Their added target has default
weight zero, so each file can also be loaded and used as an ordinary standalone mesh. By default,
export writes separate files and leaves the inputs unchanged. If the author selects the matching
input path, that MSH is replaced with the endpoint plus its runtime morph data. During a transition
only the active endpoint renders; after handoff, the exact destination endpoint remains with its
native skeleton and animations.

### 4.2 Paired endpoint metadata in MSH

Section 52 version 2 is stored in both runtime endpoint MSH copies. It records the same transition
name, target names, optional texture atlases, paired clip names, crossover, duration, and animation
handoff times. The origin MSH contains the forward target and the destination MSH contains the
reverse target. Each file stores atlas paths relative to itself. Carrier and destination path fields
are empty in paired mode. The version-1 descriptor that references external carriers remains readable
for older exports.

Do not serialize the correspondence recipe or embed both complete MSH files. The pair's existing
morph targets contain the runtime geometry deltas; the original diffuse textures and optional atlas
PNGs remain external package assets.

### 4.3 Runtime state and baton handoff

The `mesh_morph_transition` plugin embeds the Lua coordinator and loads the two endpoint
MSH copies and their optional atlases. It switches the visible endpoint at the crossover and at
progress 1, uses each mesh's own rig, and preserves transform
values across the switch. The stable `current` table forwards mesh methods and properties to the
active endpoint. The proxy also exposes the active native mesh reference so existing engine APIs
that accept a renderable can receive it. `getActiveMesh()` returns the actual active mesh table;
`getCurrentMesh()` returns the stable proxy.

`play()` starts automatic advancement through `mesh_morph_transition`; the game does not
need to call update code each frame. An optional completion callback receives the exact destination,
the current proxy, and the controller. `takeDestination()` transfers the native destination mesh
out of the controller so the game can retain it after `destroy()`. The runtime path keeps only two
mesh instances resident rather than four.

The first delivery targets a one-way source-to-destination transformation. The controller supports
scrubbing and forward playback; reverse playback is not implemented.

### 4.4 Different rigs and animation continuity

The origin endpoint uses the source skeletal animation; the destination endpoint uses the destination animation. The rigs cannot share an evaluated pose for this asset pair. The 0.5 switch is therefore both a topology switch and an animation-pose switch.

**Recommended low-cost MVP:** pair source and destination clips by identical name, while allowing their durations to differ. Independently select the source time to reach at progress 0.5 and the destination time to seek to at that handoff. Default both values to 50% of their own clip durations, but let the author adjust them to find a better visual fit. Continue the destination clip from that point on the destination endpoint, including after progress reaches 1. Do not add general runtime retargeting. Matching clip names alone do not guarantee matching motion, so review both poses and endpoint shapes at the midpoint.

Each paired runtime MSH retains the corresponding endpoint clip. The runtime validates that the selected clip exists on each endpoint and rejects out-of-range handoff times. Legacy section-52 descriptors still validate carrier clip durations against their referenced source or destination.

The source handoff time and destination start time are independent authored values in seconds; they do not need to match. Each defaults to half of its own clip duration. The controller must make progress 0.5 land on those selected animation samples. After the switch, the destination clip advances normally and continues into the exact destination endpoint at progress 1.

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
5. **Paired runtime endpoint export:** the editor writes two MSH files with directional morph targets and matching section-52 version-2 metadata. Suggested output names use the source and destination stems followed by `-origin.msh` and `-destination.msh`. Each can overwrite its matching input MSH, but not the opposite input or a texture/carrier. Once exported, the chosen paths are stored in an existing `.mmtp` project. The Lua runtime loads only these two files and their optional atlases, switches the visible endpoint around the crossover, synchronizes paired clips using independent handoff/start times, and preserves transform values. The engine scheduler advances `play()` and `resume()` automatically; manual timing remains available with `{autoUpdate = false}`. The user verified the paired runtime in T-Pose and animated playback. The standalone editor preview flow should be visually checked after implementation.
6. **Runtime texture and backend validation:** the atlas preview/export and per-instance texture blend cover both carrier directions. The user confirmed the texture transition with the Rat pair, including the original destination appearance at progress 1. Validation on additional render backends remains pending.
7. **Performance:** the user ran the Release benchmark with paired clips enabled on Linux/OpenGL ES 3.2 (Mesa 22.3.6, Intel UHD 630). The benchmark uses manual controller updates to control its samples, so it does not include the new automatic scheduler's per-frame callback cost. The 1, 2, 4, and 8-instance runs measured about 6.94 ms average frame time and 144 FPS for source, forward carrier, reverse carrier, and destination; at 8 instances the highest reported p95 was 7.092 ms. The near-constant 144 FPS suggests a display/loop cap, so the run supports the user's acceptable-performance judgment for this setup but cannot quantify uncapped morph overhead. The package dependency total was 23,489,014 bytes. Sampled process RSS reached 124,188 KiB at 8 instances, measured cumulatively in one process. The scene reports total frame time and does not separate CPU/GPU costs. Other backends and devices remain unmeasured; no restrictive target device has been selected.
8. **Evaluate extensions:** consider reversible playback across the full transition, staged morph targets, or separate meshes for topology-changing parts only after visual review.

The editor has five WorkTree stages: Source, Destination, Texture atlas, Compare poses, and Morph. Source scrubs progress from 0 to 0.5; Destination scrubs 0.5 to 1. The atlas stage groups the forward and reverse appearance-transfer bake, preview, and export controls. Compare poses shows the two meshes side by side at independently chosen times in a same-named animation. Morph stays disabled until both directional mappings have at least one matched vertex, and selecting it builds any missing carrier previews automatically. The bottom Timeline plays and scrubs global progress, showing the exact origin at 0, the origin-topology approximation through 0.5, the destination-topology approximation after 0.5, and the exact destination at 1. The pose selector switches the source, destination, and morph previews between each mesh's saved rest pose and animation pose. Paired clip playback is optional and available in animation-pose mode: by default the selected poses remain paused, while the animation option advances the source clip to its handoff time before 0.5 and the destination clip from its selected start time after 0.5. A 3D lighting window is available in every worktree; its enabled state and settings stay active when switching worktrees. At runtime, `mesh_morph_transition` loads and owns the two paired endpoint MSHs from section 52, then exposes play, pause, resume, seek, progress, a stable current-mesh proxy, active-mesh inspection, completion callback, destination transfer, and destroy operations. The plugin embeds the Lua coordinator, so the game packages and requires only this plugin. The user has verified the runtime handoff and texture transition visually with the Rat-to-Cyclops pair in T-Pose and animated playback. The 1/2/4/8 benchmark showed about 144 FPS on the user's Intel UHD 630/OpenGL ES setup; other backends remain pending.

The editor saves authoring state as a versioned `.mmtp` project. It stores the two input MSH paths, editor carrier paths, both runtime output paths, subset selections, paired clip and handoff times, region points, projection options, carrier target names, preview pose and timeline options, selected workspace, preview progress, language, camera, 3D preview lighting (enabled state, ambient and directional colors, and directional vector), atlas bake state, and saved atlas paths. Only the current `.mmtp` version is accepted; older editor project versions are not migrated during development. Preview lighting is available in every worktree, remains active when switching worktrees, and does not change exported MSH files or baked texture atlases. Surface mappings and carrier meshes are derived from those inputs; opening a project recomputes both mappings and rebuilds both carrier previews automatically. `Ctrl+O` opens a project and `Ctrl+S` saves it. The Texture atlas workspace has one action that bakes both directions: destination appearance in source UV space and source appearance in destination UV space. Saving a project writes any completed, current atlas PNGs beside it and records their paths, whether or not bake-on-save is enabled. The Project menu option bakes only missing or outdated atlases when saving. On open, the editor attempts to load each recorded atlas; a missing or unreadable atlas is treated as discarded and regenerated, with the result saved beside the project if baking succeeds. After runtime export, the editor also saves the chosen endpoint output paths into an already-saved project; for a new project, save the project to retain them. Run -> Run runtime preview (F5) launches an isolated engine instance with a minimal ImGui window. The transition stays at the origin until the user clicks Play. Save preview as writes a separate Lua script with no ImGui UI; it calls `require 'mesh_morph_transition'` and starts playback immediately, with no separate Lua runtime module. It references the runtime MSH files at their exported paths. The `.mmtp` file and preview script are separate from MSH runtime transition metadata. Remaining work is to verify both preview flows visually, measure scheduler overhead if needed, and check additional render backends.

Before optimizing, define budgets for CPU time, GPU time, peak memory, asset load/handoff latency, and packaged asset size. Preloading the destination avoids a load at handoff but keeps both assets resident. Loading on demand reduces peak memory but may hitch.

Expensive mapping and baking should run only after inputs or authoring controls change. An idle editor must not continuously recompute correspondence, rebuild full meshes, or rewrite MSH data.

## Runtime files and game integration

The `.mmtp` file is the editor's authoring project and is not required by the game. Runtime Transition export writes two MSH files with section-52 version-2 pair metadata and one directional morph target per endpoint. By default the editor suggests `<source-stem>-origin.msh` and `<destination-stem>-destination.msh`; the author can select each matching input MSH to overwrite it. Keep both runtime files, their source diffuse textures, and the optional atlas PNGs at the paths recorded by their MSH metadata. Package the built `mesh_morph_transition` plugin; its embedded coordinator means no separate Lua runtime module is required. The Run menu's temporary preview and Save preview as use these same paths; a saved preview script does not copy the MSH or texture dependencies.

At runtime, use `local mesh_morph = require 'mesh_morph_transition'` and call `mesh_morph.new(originMsh, destinationMsh, '3d')`; set the transform through `transition.current`, then call `transition:play()`. The engine advances it automatically. The game may pause, resume, seek, inspect progress, receive the completion callback, or transfer the destination after completion. For manual timing, pass `{autoUpdate = false}` as the fourth argument and call `update(delta)` from `onLoop`. Call `destroy()` when finished; after `takeDestination()`, the destination mesh remains alive and usable. The `.mmtp` file and editor-generated carrier previews are not runtime dependencies.

## 6. MVP acceptance criteria

- Source and destination meshes with different topology and rigs load without topology or rig normalization.
- Weight 0 renders the exact source state through the ordinary skeletal path.
- The origin MSH is visible from progress 0 to 0.5 at forward morph weights 0 to 0.5; the destination MSH is visible from 0.5 to 1 at reverse morph weights 0.5 to 0.
- The midpoint endpoint switch preserves approximately the same geometry, texture appearance, scene transform, and authored transition pose.
- Progress 1 renders the destination MSH copy with its exact base geometry, indices, UVs, texture, weights, native skeleton, and clips; its reverse target weight is zero.
- At progress 1 the destination target weight is zero, so ordinary destination skeletal rendering continues without morph evaluation.
- Both runtime endpoint MSHs contain matching section-52 version-2 pair metadata and identify their directional targets, atlases, and animation handoff. No third runtime carrier MSH is required.
- The endpoint switch preserves scene transforms and follows the chosen animation-entry policy without attempting incompatible pose sharing.
- The editor pairs same-named source/destination clips while allowing different durations.
- The editor independently selects the source handoff time and destination start time; both default to the midpoint of their respective clips.
- The editor WorkTree provides Source, Destination, Texture atlas, Compare poses, and Morph in that order; Morph is enabled after both directional mappings have at least one matched vertex, and it builds any missing carrier previews when selected.
- 3D lighting controls are available in every worktree, and the light settings remain active while switching worktrees.
- Saving and reopening an `.mmtp` project restores its MSH paths, authoring choices, selected workspace, preview progress, language, and 3D preview lighting; derived mappings and carrier previews are rebuilt automatically.
- One Texture atlas action generates both directional atlases. Saving a project persists completed, current atlases as PNGs beside it. The project menu can optionally generate missing or outdated atlases on save; opening a project regenerates recorded atlases that are missing or unreadable.
- Source and Destination each provide a slider to scrub their respective half of the transition.
- The pose selector consistently uses either each mesh's rest pose or its animation pose in the Source, Destination, and Morph workspaces and generated carrier previews.
- The editor's left panel can be resized while its input widgets keep a fixed width.
- The bottom Timeline can play, pause, restart, and scrub transition progress from 0 to 1, showing exact source/destination states at the endpoints and the corresponding approximation on each half.
- Animation-pose mode holds the source and destination rigs at their independently selected clip sample times by default, and offers optional clip playback synchronized to transition progress.
- Rest-pose mode keeps the entire transition in each mesh's saved rest pose and is not changed by scrubbing.
- The source clip reaches its selected handoff time at progress 0.5; the destination clip starts at its selected time there and advances to its end at progress 1.
- The Lua runtime coordinator preloads the two endpoint MSHs and optional atlases, exposes a stable `current` mesh proxy and progress/scrub/playback operations, calls the completion callback, and transfers visibility to the exact destination MSH at progress 1.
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
- **Memory and load cost:** preloading both endpoint MSHs costs peak memory but avoids loading the destination at handoff.
- **Texture appearance:** UV seams, atlas resolution, padding, and color bleeding can reduce transition quality. The destination's native texture is restored at handoff.
- **Topology changes:** one fixed carrier cannot create/remove holes or disconnected pieces. Use separate meshes/effects for the MVP, or evaluate another representation later.

## 8. Open decisions

- What source exit pose and destination entry pose should meet at the crossover?
- Does the two-endpoint preload fit the eventual memory budget on target devices?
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
