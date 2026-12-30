# Skeletal Animation Editor

## 1. Purpose

The Skeletal Animation Editor is the standalone Mini MBM tool for inspecting and editing skeletal
mesh data. Its implemented worktrees cover reusable armature application, bind diagnostics, direct
bone editing, canonical type-42 weight repair, runtime LBS/DQS preview, visual source-to-target bone
mapping, and local clip/track/key/timeline authoring with offline animation import.

For canonical skeletal meshes within the active backend's measured palette limit, the preview can
play the same per-instance GPU LBS or rigid-DQS deformation path used by the runtime. It can also
select the explicit CPU execution path for resolved LBS or rigid DQS. OpenGL ES, DirectX 9, and
Metal are supported. Their palette contracts and current capability boundaries are documented in
[Real-Time Skeletal Animation and Editor](realtime-skeletal-animation.md).
Paint Weights uses backend-native heatmap and brush shaders on all three delivered backends;
Metal keeps generated skeletal deformation active when a fragment-only editor shader is applied.

The editor is organized into nine mutually exclusive worktrees: **Armature Template**, **Bone Editor**, **Bind Pose Contract**,
**Runtime Skeletal Preview**, **Map Bones**, **Apply Catalog Animation**, **Create / Edit Animations**, **Articulated to Skeletal**, and **Paint Weights**. Map Bones,
Apply Catalog Animation, Create / Edit Animations, and direct brush-based weight authoring are active.
No worktree is selected initially. Loading or replacing an asset returns to this neutral state,
enables the ordinary textured mesh, and keeps skeletons, heatmaps, cursors, capture volumes, and
diagnostic overlays hidden until the user explicitly opens a worktree.

### Articulated to Skeletal worktree

**Articulated to Skeletal** converts one selected articulated clip into a canonical skeletal clip
inside the currently loaded MSH. The editor samples the already implemented runtime articulated
evaluator, so pivot transforms, parent-part hierarchy, channel masks, and articulated easing are
not reimplemented in the editor. The original articulated sections remain in the asset. When the
mesh already has canonical skeletal weights, only Parts whose sampled model transform changes in
the selected clip receive proxy child bones. Each original influence used by those moving Parts is
remapped to its corresponding proxy without rigidifying the vertices. Weak moving-Part
influences below 5% are dropped and the remaining weights are normalized to avoid creating
proxies for cross-part residue; static Parts keep their original palette entries and weights. The
converted clip animates each proxy in the original bone's local bind space, so old skeletal clips
keep targeting the original bones while the new clip reproduces the articulated motion through the
proxies. For meshes without existing weights, the fallback is one auxiliary root bone per Part
with a rigid subset weight.

The first slice requires unique Part names, one Part per subset, and Parts on frame 1. It rejects
zero or negative sampled scales instead of creating an ambiguous asset. If the mesh already has
skeletal weights, the worktree requires an explicit confirmation because the weight palette is
extended with proxy bones; the original influence layout is preserved and old skeletal clips keep
their original targets. The conversion is one Undo transaction and supports conversion from the
current in-memory asset, including unsaved edits.

### Socket authoring

The **Bone Editor** contains the socket authoring surface for canonical skeletal meshes. A socket
is a named local transform attached to a bone, stored in optional Mesh V11 section 47. It has its
own translation, quaternion rotation, and scale, but does not change skin weights, bind bone
transforms, or animation tracks.

After selecting a bone, the user can add, update, or remove sockets by name. **Edit sockets in
viewport** enables exclusive socket picking: bones are not selected, socket markers can be clicked,
and the translation gizmo moves the socket in the bone's local bind space. The rotation rings use
the same red/green/blue ring behavior as **Create / Edit Animations**. The marker also displays
colored local axes, making the socket orientation visible even when its center is spherical.

Socket records are saved with the `.msh`. Mesh Debug's FBX bridge serializes them as bone-parented
Blender Empty objects and reconstructs them on import. Socket names and transforms remain available
through that FBX round-trip. To use one in an attachment, select
**Socket transform** in the Attachment Editor and choose the socket from the source mesh catalog.

### Armature Template worktree

**Armature Template** starts a new rig directly in the same editor where it will be adjusted,
weighted, and animated. The user selects the built-in **No Fingers (23)** template or imports a
canonical Armature Lua file, then explicitly confirms
application. The editor recalculates the template skeleton's real vertical extent from every bone
head and oriented tail, then fits that measured height to the loaded mesh with one uniform scale and
bottom-center alignment. The adapted skeleton therefore has the target mesh height; the mesh
geometry is not stretched or otherwise changed.

Applying a template replaces all existing canonical skeletal data, including weights and clips, as
one Undoable transaction. Validation or API failure restores the complete pre-application snapshot,
so a partial hierarchy is never left behind. Application deliberately does not guess skin weights.
The worktree points to **Bone Editor**, where the user can adjust the fitted bones and explicitly run
the existing automatic initial-weight generator, then continue to **Create / Edit Animations**.
This is armature authoring for one target mesh, not animation retargeting between two live skeletons.
**Extract Armature...** writes a sandbox-loadable `mini-mbm-armature-1` Lua table from the current
canonical skeleton. It contains the parent-first hierarchy, parent-local bind TRS, explicit local
tail offsets, connection flags, radius, and length. It deliberately excludes geometry, materials,
textures, type-42 vertex weights, and type-43 animation clips. **Import Armature...** accepts only
that validated table schema, fits it through the same height/anchor rule, and uses the existing
confirmation, Undo, and rollback transaction. Lua files execute with an empty environment while
loading. Invalid, non-finite, duplicate-name, non-parent-first, or singular-scale data is rejected
before mutation.

The built-in **No Fingers (23)** template retains the imported local bind quaternion and explicit
`tailOffset` for each bone. For example, `upperarm.l` stores the endpoint that coincides with
`lowerarm.l` instead of reconstructing a local-`+Y` segment.
Additional armature presets can be authored with **Extract Armature...** and loaded with **Import
Armature...**.

Leaving **Runtime Skeletal Preview** automatically stops its base/layer playback and restores the
shared preview to bind pose. Consequently, entering Armature Template can show the useful static
bind skeleton without carrying an animated pose or advancing playback in the background.
The runtime and Runtime Skeletal Preview expose transient two-clip Absolute and Additive composition.
Its product boundaries and relationship to the canonical runtime are defined in
[Real-Time Skeletal Animation and Editor](realtime-skeletal-animation.md).

Paint Weights provides regional AABB, subset, and topology-ring masks, connected-surface painting,
rigid binding, smoothing, and weight repair. Canonical type-42 validation enforces normalized
one-to-four-influence coverage.

**Influence Distribution** is now available as an optional Repair / Diagnostics view. It maps a
normalized concentration score derived from each vertex's largest weight (`0.25 -> 0`, `1 -> 1`)
through the continuous heatmap: cooler colors mean influence is
more distributed, while warmer colors mean one bone dominates. The panel also reports dominant
minimum/average/maximum and vertex counts with one through four active influences. It can expose
unexpectedly rigid regions, unnecessary weak influences, and overly mixed areas, but it does not
judge deformation quality or replace pose-stress testing. Disabling it restores the unchanged
selected-bone heatmap.

**Weak Influence Contamination** is a second optional, mutually exclusive diagnostic. For each
vertex it sums positive influences strictly below the current Clean threshold and maps that sum
relative to the threshold through the heatmap. The panel reports affected vertices, weak influence
count, total weak weight, and maximum weak weight. Changing the threshold refreshes this view. It is
read-only; cleanup still requires an explicit **Clean Weak Influences** action using the same
threshold.

**Weight Health Summary** runs the principal weight checks over the complete mesh with one explicit
read-only action. It reports canonical contract validity, unweighted coverage, one-to-four active
influence counts, dominant-weight range, weak contamination at the current cleanup threshold,
abrupt triangle-edge transitions at the current classification threshold, and divergent connected
coincident seams. The summary does not assign a quality score: influence concentration is an
artistic choice, and abrupt transitions require inspection in representative poses. Mechanical
problems direct the user to the corresponding detailed diagnostic and explicit repair below.
The summary offers direct Undoable actions only for findings with deterministic mechanical repairs:
weak influences can be removed over the complete mesh at the reported threshold, and divergent
coincident-seam weights can be synchronized after explicit confirmation. It reruns the summary after
either action. It does not automatically reduce influence count, smooth abrupt transitions, create
missing weights, or repair an invalid skeleton because those operations require artistic intent or
a broader authoring decision.
All colored and disabled guidance in the summary uses the same width-aware wrapping path as ordinary
panel text, so resizing the editor panel reflows green, yellow, red, and gray messages consistently.

The ordinary Paint Weights surface keeps Weight Health, influence visualizations, contextual weight
tools, and brush authoring visible. The session-only **Options > Show
Advanced Diagnostics** toggle reveals the lower-frequency forensic tools without deleting their
state or changing the asset. Advanced controls are grouped by intent:

- viewport information and nearest-vertex pinning, followed by pinned geometry, bind topology,
  coincident-copy weights, and normals;
- whole-mesh coincident weight seams and their confirmed synchronization;
- whole-mesh incompatible-normal analysis/repair and coincident-normal smoothing;
- exact stored positions inside established source seam groups.

When enabled, a wrapped yellow notice marks the exact beginning of this advanced region in the
Paint Weights panel.
Disabling the option also hides advanced viewport overlays. It does not undo a repair already
committed; every mutating advanced action remains explicit, confirmed where applicable, and
Undoable.

Long disabled guidance around Bone Editor extension/selection and Paint Weights cached-geometry
feedback uses the same width-aware disabled wrapper as Weight Health. Runtime Preview lighting keeps
its panel text wrapped and uses explicit multiline tooltip formatting because tooltip windows have
no reliable automatic wrap width in the current ImGui binding.

The Paint Weights panel is contextual rather than showing every control at once. **Show Mesh** is
the first viewport control, immediately followed by **Show Skeleton**. Repair / Diagnostics follows because its radio selection
defines the rest of the panel in the same frame. Target Bone, Viewport Feedback, and History remain
contextual or visible as applicable. **Brush Operations** appears
only for Selected Bone Heatmap. Influence Distribution and Weak Influence Contamination are
read-only: the cursor is hidden and right-drag cannot start a stroke. Weak Contamination alone shows
its shared threshold and the contextual **Weight Tools / Clean Weak Influences** action below the
diagnostic statistics. Visualization is one explicit five-value radio group: Selected Bone Heatmap,
Influence Distribution, Weak Influence Contamination, Abrupt Weight Transitions, or Show Mask on
Original Mesh. The last mode restores the ordinary textured preview beneath the persistent orange
mask markers and builds no heatmap geometry, providing a read-only topology/material inspection view.

Target Bone and viewport bone picking are also contextual: they are exposed only in Selected Bone
Heatmap, where a particular bone actually drives visualization and brush edits. The three
whole-weight diagnostics hide Target Bone and leave left-drag exclusively to camera orbit; their
Skeleton section retains only the independent visibility control.
Hidden Paint Weights skeletons are also excluded from viewport hit testing. The current target bone
remains selected and can still be changed explicitly through the panel, but invisible joints and
segments cannot intercept a left click intended for orbiting or inspecting the mesh.
Likewise, a hidden mesh is excluded at the Paint Weights surface-picking boundary. Right-drag cannot
start or extend an invisible stroke, and hidden geometry does not feed the brush cursor, affected-
vertex preview, or nearest-vertex inspector. Re-enabling Show Mesh restores picking without changing
the selected bone or brush configuration.

**Abrupt Weight Transitions** is read-only and compares complete normalized weight vectors across
triangle-adjacent vertices using half their L1 distance, producing a bounded `0..1` value. Each
vertex displays its largest incident-edge difference. A configurable threshold classifies and
reports abrupt edges and unique affected vertices; the heatmap itself remains raw and unchanged
when only the threshold moves, so slider interaction updates cached statistics without rebuilding
geometry or rereading weights. The GUI therefore labels it as a classification threshold for
statistics only; it intentionally does not recolor the raw heatmap. Repair is a separate explicit
action described below; moving the classification threshold alone never mutates weights.
Distribution, Weak Influence Contamination, and Abrupt Weight Transitions are global or
mask-scoped diagnostics rather than target-bone views, so Paint Weights removes the cyan target
highlight while any of those modes is active. Returning to Selected Bone Heatmap restores it.

Abrupt Weight Transitions now exposes the contextual **Smooth Detected Transitions** repair. Only
vertices belonging to threshold-classified edges are editable. Configurable strength and 1-10
iterations blend their complete weight vectors toward triangle-neighbor averages; external
neighbors remain fixed boundaries during stable Jacobi passes. A separate maximum-change control
limits each final vertex by bounded half-L1 weight-vector distance. Candidate bone names are frozen
to the vertex's original one-ring neighborhood, preventing iterative propagation across multiple
topology rings in one repair. Every result deterministically normalizes and limits influences. The
final candidate commits through one canonical batch and one Undo entry, then the diagnostic rebuild
reports abrupt-edge counts and the maximum applied change.

When the selected runtime clip is available, repair also evaluates its start, quarter, midpoint,
three-quarter, and end poses through the canonical LBS palette. Every triangle incident to an edited
vertex is compared with its pre-repair posed area and orientation. If the full candidate would reduce
area below 25 percent or rotate the face normal by roughly 87 degrees or more, a deterministic binary
search reduces the complete batch until all sampled faces remain safe. The result reports the applied
pose-safety scale and how many unsafe face samples the unrestricted candidate would have produced.
The returned unsafe-triangle collection is retained for the safety overlay; an empty collection is
a valid result and does not interrupt the editor frame after a successful repair.

The repair also closes indexed topology seams without welding render data. Vertices are considered
seam copies only when their bind positions match within a mesh-extent-relative tolerance and their
separate triangle neighborhoods contain a matching geometric neighbor. This excludes merely
overlapping surfaces. Copies whose original weight vectors already agree receive one shared repair
candidate and are written atomically with identical weights. Pre-existing weight conflicts are left
unchanged and reported rather than silently forcing an ambiguous merge.

After a successful repair, **Show Last Repair Safety Overlay** visualizes the cached result without
reevaluating poses per frame. Translucent red filled faces identify unique triangles that failed at least one pose
sample for the unrestricted candidate and therefore contributed to safety scaling. Cyan crosses
identify coincident seam vertices written through a synchronized group. The report distinguishes
unique protected faces from total failed face/pose samples and states the seam vertex/group counts
on separate GUI lines.
The overlay is diagnostic only and is replaced by the next successful repair or cleared with the
loaded editor state. In Paint Weights, the shared **Show Mesh** control is the first viewport option,
immediately before **Show Skeleton**. Hiding the mesh does not hide the safety overlay, allowing the
protected faces and seam markers to be inspected in isolation.

Paint Weights now includes its first authoring slice. The user can select a target bone from the
panel or by clicking its joint/segment, inspect that bone's smoothly interpolated stored-weight
heatmap, hide or show the skeleton independently, adjust radius, strength, and linear/smooth
falloff, choose Paint/Add, Erase/Subtract, Smooth, or Rigid Bind through visible radio buttons, and drag the right mouse button over the mesh. Frame-zero vertices and
triangles are cached per loaded/restored mesh; separate local-space triangle and vertex BVHs narrow
surface ray intersection and radius queries. The heatmap rebuilds only when its target or canonical weights become
dirty. The heatmap stores each vertex's selected-bone weight in `UV.x`; the rasterizer interpolates
that value across each triangle and a dedicated pixel shader maps it through the continuous
blue-cyan-green-yellow-orange-red gradient. It retains normal depth testing, so hidden back faces
are not painted through the mesh. While this complete heatmap surface
exists, Paint Weights hides the ordinary textured preview instead of layering both copies; leaving
the worktree restores the shared preview normally. This visualization therefore exposes actual
stored interpolation rather than six clamped face-average buckets.

A Paint/Add stroke accumulates per-vertex alpha locally and normally samples between consecutive
surface hits at one quarter of the brush radius; an explicit per-event cap bounds pathological
cursor jumps. For each affected vertex, the selected bone
is blended toward weight one; other stored influences are reduced proportionally. Results are
sorted deterministically, limited to four influences, and normalized. The editor sends all changed
vertices through one atomic canonical type-42 batch only when the mouse is released. A successful
stroke creates one Undo entry and refreshes the heatmap; an empty, cancelled, or rejected stroke
does not mutate weights. `Esc` cancels the active stroke.

**Connected Surface Only** is enabled by default for Paint/Add, Erase/Subtract, and Smooth. Instead
of selecting every vertex inside a Euclidean sphere, each stamp runs a radius-bounded shortest-path
search over triangle edges seeded by the hit face. The brush therefore follows the mesh surface and
does not jump through empty space to the opposite side of a thin body part or another nearby limb.
Compatible coincident UV/material seam copies join the traversal through the same validated seam
groups used by repair. Disabling the option restores the original spatial-sphere behavior.

**Restrict to Hit Subset** is optional and applies to every brush operation, including Rigid Bind.
The first surface hit locks the material subset for the complete stroke. Vertices from other
subsets are excluded from both painting and **Show Affected Vertices**; leaving the locked subset
also breaks stroke interpolation so re-entering it cannot create a hidden bridge. A new stroke may
lock a different subset. This is useful for editing clothing near a body surface without changing
the body, while leaving the option disabled preserves cross-subset painting.

The session-only **Painted Mask** provides a persistent regional selection without changing stored
weights. **Add to Mask** and **Remove from Mask** use right-drag with the current radius, falloff,
connected-surface, and optional hit-subset scope; orange crosses show up to 500 sampled masked
vertices. **Limit Weight Brushes to Mask** constrains Paint/Add, Erase/Subtract, Smooth, and Rigid
Bind, and the exact affected-vertex diagnostic uses the same mask filter. **Clear Mask** removes the
selection. The mask is editor-session state, is reset when another mesh is loaded, and is never
written to the mesh file or added to Undo history because editing it does not mutate asset data.
Its persistent orange marker batch uses `alwaysRender` to bypass frustum rejection and
`alwaysOnTop` for overlay ordering, while ordinary workspace and mesh visibility still control it.

**Smooth Complete Weights in Mask** is the regional counterpart to the selected-bone Smooth brush.
For every masked vertex it averages the complete influence vector using only masked triangle and
compatible coincident-seam neighbors, then blends by the configured strength for the requested
iterations. Each iteration normalizes deterministically and retains at most four bones. Mask
boundaries therefore do not import weights from unmasked vertices. Before one atomic canonical
batch and Undo entry, the candidate passes the same sampled-pose face safety scaling used by
repairs; the status reports changed vertices, iterations, applied safety scale, and avoided unsafe
samples.

**Rigid Bind Complete Mask** applies the selected target bone regionally without repeated brush
strokes. With zero transition rings every masked vertex targets exclusive weight one. With one or
more rings, a topology breadth-first distance from the masked/unmasked boundary produces an
internal blend: boundary vertices receive `1 / (rings + 1)` of the rigid target, successive masked
rings increase linearly, and the deeper interior becomes rigid. Triangle and compatible coincident
seam adjacency share the distance field; unmasked vertices are never edited. Sampled-pose safety
may uniformly reduce the complete candidate before its single canonical batch and Undo entry.
After safety scaling, vertices whose final vector is numerically unchanged are excluded from the
batch. If the safe scale reaches zero, the operation reports that pose safety blocked it and creates
neither an asset mutation nor an Undo entry. Increasing transition rings is not guaranteed to raise
the safe scale: it changes more vertices and faces, and the shared global scale is limited by the
most sensitive sampled face in the complete region.

**Limit Diagnostics to Painted Mask** gives Influence Distribution, Weak Influence Contamination,
and Abrupt Weight Transitions a shared regional scope. Only masked vertices contribute to counts,
minimum/average/maximum values, weak mass, or abrupt edges; an abrupt edge requires both endpoints
inside the mask. Unmasked heatmap vertices use neutral gray rather than the diagnostic's zero-value
blue. The associated Weak Cleanup and Abrupt Repair actions consume the same scoped candidates, so
enabling the option cannot diagnose locally and then silently repair the complete mesh.

The first mask generator migrates material-subset selection into the visual workflow. After a
visible surface hit, **Replace Mask with Hit Subset**, **Add Hit Subset to Mask**, and **Remove Hit
Subset from Mask** operate on every frame-1 vertex belonging to that material subset. The editor
retains the last valid surface hit while the pointer moves into the GUI, so the buttons remain
usable without requiring an impossible simultaneous hover over mesh and panel. These commands
change only session mask membership and never mutate weights or create Undo history.

The painted mask can also **Grow** or **Shrink** by 1-10 topology rings on explicit button clicks.
Grow adds triangle-neighbor rings; Shrink removes selected vertices adjacent to an unselected
triangle neighbor, repeating from the updated boundary for each requested ring. **Cross Compatible
Seams** is enabled by default and treats the editor's already validated connected coincident copies
as one logical neighborhood, so selection does not stop merely at a UV or material split. Disabling
it follows stored triangle indices only. The operation uses cached adjacency, rebuilds mask markers
once after a real change, runs no analysis in idle frames, changes no weights, and creates no Undo
history because the mask remains transient session state.

**Start AABB Capture** follows Mesh Debug's Split capture boundary. Turning it on initializes a
quarter-size orange box at the mesh center, temporarily shows the original textured mesh even when
base-mesh visibility was off, and hides the heatmap, mask crosses, skeleton, brush cursor, and brush
feedback. Min X/Y/Z, Max X/Y/Z, and Size X/Y/Z rebuild only the visual box; Size preserves the
axis center, while Min/Max move one face. Left-dragging inside the volume translates it in the
camera plane, while dragging outside orbits the camera. The box uses `alwaysRender` to avoid
frustum loss but deliberately does not use `alwaysOnTop`, preserving front/behind depth cues
against the textured mesh. Painting and bone picking are blocked. No vertex query runs per frame
or per control edit.
**AABB sensitivity** controls every numeric drag step, defaults from the full mesh extent, and has
the same automatic-reset behavior as the rest of the editor. Hover feedback is prebuilt with the box rather
than allocated in the loop: X uses magenta, Y cyan, and Z lime; Min/Max highlights the corresponding
single face plus parallel axis edges, while Size highlights both opposing faces and those edges.
These transient feedback overlays use always-on-top only for legibility; the orange capture box
itself remains depth-tested.
Each hover-face triangle is emitted with both winding orders, making the overlay visible from
either camera side under GLES, DirectX 9, and Metal without changing shared culling state.
The capture box and hover overlays store centered local geometry plus a separate world position.
Viewport translation updates only their existing `setPos` values; it does not destroy or recreate
render objects on each mouse-move frame. Hover changes only visibility. Geometry is rebuilt solely
when Min, Max, or Size actually changes the volume dimensions.
Turning capture off performs one point-inside-box pass over the cached frame-1 vertices, destroys
the box, restores the previous editor visualization, retains the captured vertex set, and reports
its count plus the required apply step. Separate Replace/Add/Remove actions then apply that result
to the session mask without touching weights or Undo history.

Implementation trap: Lua's `condition and value_if_true or value_if_false` idiom cannot represent
`nil` as `value_if_true`. An expression such as `mode == "remove" and nil or true` always evaluates
to `true`, so a nominal removal silently adds the vertex back to the mask. Mask membership removal
must use an explicit branch that assigns `nil`; this rule applies to AABB, subset, brush, and mask
generators.

**Show Brush Influence** displays a translucent brush-like disk oriented by the hit face. Its radial
alpha previews `strength * falloff` independently of the mesh triangulation: green represents
Paint/Add, red represents Erase/Subtract, and cyan represents Smooth. The disk communicates radius
and falloff, not the exact topology-clipped result. **Show Affected Vertices (Diagnostic)** is the
default-off exact candidate view; it runs the same spatial or connected-surface query as painting and
draws at most 500 white filled crosses in the brush plane. The crosses are independent batched
quads, not one continuous line strip, so no diagonal segments join their arms or neighboring
vertices. Both previews update only through the changed-pointer 30 Hz cursor
refresh and perform no idle query. The disk and radius circle use always-on-top priority 0, so the
whole flat brush remains visible over curved surfaces. Skeleton joints and segments use priority 1
and therefore remain visible above the brush. The disk winding follows the camera-facing hit normal
even when the surface is viewed from below.

**Inspect Nearest Vertex** is a read-only local inspector in Viewport Feedback. From the triangle
already returned by the throttled surface raycast, it deterministically chooses the face vertex
nearest to the brush hit, marks it with a yellow two-stroke cross oriented in the brush plane, and
lists its exact canonical global index,
subset, and up to four bone weights in descending order. It performs no global spatial query and
does not update while the pointer is stationary. The panel permanently reserves its header and four
influence rows, filling absent data with placeholders so entering the scrollbar does not collapse
the window content and remove the scrollbar itself. This complements the interpolated heatmap when an
artist needs to explain one precise vertex without leaving the visual Paint Weights workflow.
It remains available in Selected Bone Heatmap, Influence Distribution, Weak Influence
Contamination, and Abrupt Weight Transitions. Diagnostic modes keep the nearest-vertex marker and
complete influence list without enabling the brush cursor or weight mutation. In a global
diagnostic, a stationary left click pins the current vertex, yellow marker, and complete influence
list while subsequent pointer movement resumes ordinary surface probing without replacing the
pinned result; left-drag remains camera orbit. The explicit clear action returns to live inspection.
Pinning also resolves the editor's existing connected coincident-seam group for that global index.
The read-only report lists every copy by global index and subset with its normalized influences,
shows the maximum pairwise half-L1 weight divergence from 0 (identical) to 1 (disjoint), and marks
multi-vertex groups in cyan. A singleton explicitly reports that no connected coincident copy was
found. This makes seam-weight disagreement reproducible before any repair is authorized.
For a multi-copy group with nonzero divergence, **Synchronize This Seam's Weights** is an explicit,
confirmed local repair. It averages each bone weight across only the listed copies, deterministically
keeps the four strongest combined influences, normalizes once, and atomically writes that identical
result to every copy. The operation creates one Undo entry and immediately recomputes the pinned
report; success therefore reads as zero divergence without requiring a new pick.

**Analyze All Coincident Seams** extends the same definition to the complete mesh on demand, rather
than adding work to the editor loop. Its impact preview reports divergent groups versus all connected
coincident groups, unique affected vertices, maximum divergence, and positional tolerance. The
separately confirmed global synchronization applies the same per-group average independently to every
divergent group in one canonical batch and one Undo entry. It does not reduce the mesh to two
influences. Any later committed edit invalidates the audit and its confirmation.

Successful Paint Weights mutations and diagnostic-mask applications render their latest status in
yellow, while failures remain red and informational/no-change messages remain neutral. This keeps a
new repair result visually distinct from the surrounding white diagnostic text without changing the
operation's transactional semantics.

After each successful Paint/Add, Erase/Subtract, or Smooth stroke, Paint Weights performs a
non-mutating pose-safety diagnostic over only the triangles incident to changed vertices. It
compares the pre-stroke and candidate weights at the start, quarter, midpoint, three-quarter, and
end of the selected clip using the canonical LBS palette. The report shows changed vertices,
checked faces and poses, unsafe unique faces and face/pose samples, minimum posed-area ratio, and
maximum absolute orientation change, and minimum alignment between the new geometric normal and the
bind-face normal transformed by the same LBS palette and candidate weights. A face is unsafe when
its area falls below 25 percent of its pre-stroke value or when the stroke introduces an actual
normal-alignment sign inversion. Large absolute rotation remains informative but is not itself a
failure: a face may legitimately follow a different bone after painting. Pre-existing negative
alignment is reported by the metric but is not attributed to the stroke.
**Show Last Stroke Safety Overlay** displays unsafe faces in translucent red. This first slice is
diagnostic only: it never rejects, scales, or rewrites the committed stroke. If no usable clip is
selected, painting remains available and no stale diagnostic is retained.

Every Paint/Add, Erase/Subtract, Smooth, Clean, and repair operation uses the shared atomic type-42
batch boundary. The canonical MSH save path preserves occupied and empty influence slots, bone
names, ordering, and weights.
Left-drag retains the editor-wide camera-orbit behavior; clicking a visible skeleton joint or
segment with the left button still selects its bone before an orbit begins.

Erase/Subtract uses the same sampling, transaction, and Undo boundary. It reduces only an existing
weight for the selected bone, then normalizes the remaining influences. Blue/zero-weight vertices
remain unchanged. If the selected bone is a vertex's sole influence, subtraction also leaves that
vertex unchanged because canonical type-42 data requires one to four positive influences summing
to one; the brush never fabricates a replacement bone.

Smooth uses triangle topology rather than spatial proximity to calculate the selected bone's
neighbor average for indexed meshes and ordinary non-indexed triangle lists. Strength and falloff interpolate the current selected-bone weight toward that
average; remaining influences are redistributed proportionally and the final record is normalized
and limited to four. The complete stroke still commits through one atomic batch and one Undo entry.
This is selected-bone weight smoothing, not geometry smoothing or an indiscriminate blur of every
bone channel. A configurable 1-10 iteration count repeats stable topology passes inside the painted
set, making the effect useful on dense meshes where one immediate-neighbor average is naturally
subtle. The default is three iterations.

Rigid Bind paints an exact selected-bone assignment inside a configurable `0..0.95` fraction of
the brush radius. Core vertices become `{selected bone: 1.0}`. The outer band blends from that
assignment back to the original normalized weights using Linear or Smooth falloff; brush strength
is intentionally hidden because it would make the core only approximately rigid. Repeated or
overlapping stamps retain the maximum spatial falloff rather than accumulating toward rigidity, so
sampling density does not shrink the transition band. The operation shares connected-surface
filtering, seam traversal, atomic commit, Undo, persistence, and last-stroke pose diagnostics with
the other brushes. Its preview color is yellow.

The first migrated **Weight Tools** operation is **Clean Weak Influences**. A configurable threshold
is applied to the complete mesh. Influences below it are removed, except that every vertex's
strongest influence is always preserved; the survivors are normalized and committed as one atomic
batch with one Undo entry. If no influence qualifies, the operation creates neither a snapshot nor
a mutation. Canonical weights are already normalized and limited to four influences, so a separate
Normalize All operation remains redundant.

Influence Distribution also exposes **Limit Maximum Influences** for an explicit `1..4` target.
Its impact preview counts vertices currently above the selected limit. After confirmation, the
operation keeps each affected vertex's strongest influences, removes the remainder, renormalizes,
and commits the complete mesh through one atomic batch and one Undo entry. A limit of four is a
no-op for valid canonical data. This tool does not claim that fewer influences are universally
better; the artist chooses the limit after inspecting the distribution and deformation.

The overlay reuses one vertex and UV per canonical frame-zero vertex through indexed geometry when
the complete mesh fits the shape API's 16-bit index limit. Larger meshes use an explicit
non-indexed fallback. Because the ordinary preview is hidden, no normal-offset duplicate is needed.
Surface picking remains event-driven through the cached BVH; cursor raycasts and cursor-object
rebuilds require a changed pointer position and are capped at 30 updates per second.

Paint Weights gives each visible segment the same mesh-independent identity used by Bone Editor:
a bone with an explicit canonical tail owns its own transformed `head -> tail` segment. Clicking that
segment therefore selects that bone, rather than the child whose head happens to end the segment.
The rule depends only on canonical skeleton data, never importer names or anatomical conventions.
Bones without an explicit tail remain selectable at their head joint and do not receive a guessed
segment.

## 2. Opening the editor

Choose **Skeletal Animation Editor** from the Mini MBM launcher, or start it directly:

```sh
./bin/debug/linux_x86/mini-mbm --scene editor/skeletal_animation_editor.lua
```

Use **File > Open Mesh** to load a `.msh` file. The mesh should contain a frame-1 skeleton and
canonical vertex skin weights for all bone-dependent workflows. Meshes without bones or weights may
still be inspected through AABB and material-subset selection.

The main menu places **Tutorial** between **File** and **Edit**. **Tutorial 1** opens a persistent
standalone guide that remains visible while the user changes
worktrees. Its data lives in `editor/skeletal_animation_tutorials.lua`: each registered tutorial has
a stable ID, localized menu/window keys, and an ordered list of localized steps with an optional
target worktree and focus anchor. Clicking a step selects its instructions; **Open the required
worktree** switches the editor through the ordinary workspace boundary, repeats the guidance in
status feedback, and on the following frame scrolls to the declared section. Collapsible anchored
sections open automatically.
Steps that require an asset disable navigation until a mesh is loaded. File-only steps remain
instructions rather than opening native dialogs implicitly. The module exposes `register()` so
tutorials can use the same menu, window, navigation, Previous/Next controls, and lifecycle without
adding tutorial-specific rendering branches to the main editor. A step may also declare an
optional `checkKey`; the window renders this after Previous/Next as a distinct expected-result and
diagnostic checklist rather than repeating the primary instruction.
The tutorial window initially opens at the top-right edge of the screen, independently from the
left worktree panel and even when that places it over the camera gizmo. `ImGuiCond_Once` preserves
ordinary user dragging afterward instead of forcing the position every frame.

The **About** menu follows Mesh Debug's desktop pattern. **Skeletal Animation Editor** opens the
prepared `editors.html#skeletal-animation-editor` documentation anchor, **Mbm Engine** opens the
documentation root, and the **Version** submenu reports both the running engine version and ImGui
version. Browser launching uses `start` on Windows, `sensible-browser` on Linux, and `open` on
macOS, and occurs only when the corresponding menu item is clicked.

**Tutorial 2 - Bending Cylinder** is an asset-backed exercise. Selecting it creates a capped,
vertical cylinder with 12 height divisions and a checker texture built from two hexadecimal RGBA
colors, saves both the `.msh` and `.png` through `tUtil.getTemporaryFilePath()`, and immediately
loads the generated mesh. The same path helper uses the configured temporary directory on Windows
and `os.tmpname()` storage on POSIX platforms, so the tutorial does not write generated assets into
the repository. The guide then covers a centered four-bone chain, automatic smooth weights,
weight-transition inspection, and a looping side-to-side S bend. Clip/rotation-track setup and
Auto Key pose authoring at explicit playhead times are separate steps, bringing Tutorial 2 to nine
steps. Generated files are disposable;
**Save As** preserves the MSH, but a portable project copy must replace or retain the separately
generated temporary PNG.

Asset-backed tutorials declare `assetFactory` in the same data record as their steps. Menu
activation is returned to the editor once, where the named factory in
`editor/skeletal_animation_tutorial_assets.lua` performs generation and the ordinary `loadMesh()`
boundary resets editor state. No geometry, texture generation, loading, or serialization runs from
the per-frame tutorial window path.

In Bone Editor, the X/Y/Z creation fields are explicitly labeled as the new independent bone's
head position and are consumed when **Add Bone** is clicked; they are not a post-creation move
command. Selecting an existing bone reports its global bind head and explicit-tail positions beside
the existing local direction, visual rotation, and visual length. This readout reuses the already
resolved skeleton endpoints and performs no mesh scan, buffer rebuild, or serialization.

After loading a skeleton, open **Bind Pose Contract** to inspect the canonical conversion without
editing the source asset. The panel reports global-to-local TRS reconstruction error, bind-identity
error, fatal/warning diagnostics, stable bone IDs, local quaternion TRS, and the local, global, and
inverse-global bind matrices. Root parent indices are displayed as `0`; stable IDs are hexadecimal
strings so their full 64-bit identity is preserved through Lua.

Bones are navigated as their actual parent/child hierarchy rather than as a flat source-order list.
Multiple roots are shown as separate top-level nodes, and nodes with diagnostics are marked in
orange. **Keep expanded** is persistent while checked and forces every hierarchy TreeNode open on
each frame. Unchecking it does not collapse the tree; it restores ordinary independent open/close
interaction from the current state. Selecting a node highlights its joint and incoming
parent-to-child bone segment in cyan in the bind-pose gizmo, and updates one separate technical panel with that bone's identity, parent,
local TRS, radius/length, and bind matrices. The selected-bone panel permits an explicit rename.
The same read-only selection is available directly in the viewport: a left click on a bind joint or
parent-to-child segment selects the corresponding bone and synchronizes the hierarchy/details panel.
Collapsing a parent hides its complete descendant subtree. Structural reachability is computed
independently from the nodes rendered in the current frame, so hidden valid children are never
mistaken for malformed orphan roots and redrawn in parallel at the top level.
The bind viewport distinguishes two related structures: solid parent-to-child links express
hierarchical inheritance, while thin non-selectable head-to-tail lines and endpoint joints retain
every bone's explicit authored extent. A four-bone connected chain therefore shows all four bone
extents even though it has only three parent-child relationships; the two representations may
overlap where a child head is connected exactly to its parent's tail.
Clicking and dragging empty viewport space continues to orbit the camera; Bind Pose Contract does
not turn this selection path into direct manipulation.
Empty or duplicate names are rejected transactionally; weights and animation tracks continue
targeting the unchanged stable bone ID. Rename and reparent stage a whole-asset snapshot before
committing; failed mutations discard it without changing history. Undo/Redo restores skeleton,
weights, clips, preview, hierarchy, selection, and gizmos together.
Root nodes highlight only their joint because they have no incoming parent segment.
The hierarchy has its own scroll region, so expanding a large rig does not clip its lower branches
or push the selected-bone panel out of reach.

The selected-bone panel supports reparenting to another bone or to root. **Preserve global bind
pose** is enabled by default and recalculates local TRS so the bone does not jump; disabling it keeps
local TRS and intentionally lets the subtree move. Self-parenting and hierarchy cycles are rejected,
and the tree is rebuilt only after the complete canonical candidate validates.

**Edit local bind TRS** exposes parent-relative translation, quaternion rotation, scale, radius, and
length. Applying normalizes the quaternion and transactionally recompiles and validates the complete
canonical asset. Because this is a local bind correction, the selected bone and its descendants move;
child transforms are not silently compensated. Invalid input leaves the asset unchanged, and the
successful edit participates in the shared bounded Undo/Redo history.

The separate Bone Editor provides direct joint/segment manipulation, constrained movement,
segment rotation, connection editing, radius editing, snapping, cancellation, and one transaction
per completed gesture. These numeric Bind Pose Contract fields remain available for exact values and
feed the same canonical skeleton state rather than maintaining a second representation.

Its **Weights and complete skeleton** group also owns explicit asset-level maintenance. With no
type-42 data, an explicit target-bone selector can rigidly initialize every frame-zero vertex and then
redistribute influences in Paint Weights. **Remove all weights** deletes only type 42, preserving
bones and clips. **Remove all bones and weights** reports bone, weighted-vertex, and clip counts,
then atomically deletes sections 41-43 because clips cannot remain valid without their skeleton.
Both destructive actions require separate confirmation and create one Undo entry.

**Generate automatic bone weights** is the non-rigid bootstrap. It scores every frame-zero vertex
against every explicit head-to-tail segment; a joint-only bone behaves as a zero-length segment.
Bone radius makes distance scale-aware, the four strongest candidates are normalized, and zero to
twelve configurable iterations diffuse 40 percent of each update through stored triangle adjacency
while retaining 60 percent of the current value. Each iteration prunes and renormalizes back to four
influences. The operation is deterministic, name/anatomy/importer independent, available only when
type 42 is absent, and commits one Undo entry. If initialization or the final canonical batch fails,
the staged asset snapshot is restored. This is an envelope-distance plus topology solver inspired by
automatic-weight workflows; it is not claimed to reproduce Blender's internal bone-heat solver.
Because duplicated seam copies have independent triangle neighborhoods, topology diffusion can make
weights that began equal diverge. After the final diffusion iteration and before the canonical batch,
the generator therefore resolves the established connected coincident-seam groups, averages each
group independently, retains and normalizes its strongest four combined influences, and assigns the
same result to every copy. The success status reports how many seam groups were synchronized.

For a pinned Paint Weights vertex, **Analyze Deformed Geometry Here** evaluates its incident
triangles with the canonical LBS palette for the selected authoring clip at the current playhead.
The read-only report exposes minimum deformed-to-bind area ratio, faces below the 25 percent collapse
limit, minimum alignment against the bind normal transformed by the same vertex weights, inverted
faces, and minimum/maximum edge-length ratios. Faces below 50 percent area or 0.25 normal alignment
are marked orange in bind space. Using a transformed reference normal distinguishes actual inversion
from an ordinary rigid rotation of the animated part.
The diagnostic owns an explicit time slider clamped to the selected authoring clip duration. Changing
the time invalidates the previous report and overlay; pressing Analyze evaluates exactly the displayed
time, independently of the Runtime Preview playback position or another worktree's playhead.

**Analyze Bind Topology Here** is a second read-only pinned diagnostic. It virtually welds all vertex
positions within the same mesh-scale tolerance used by seam analysis, builds undirected triangle-edge
incidence on those virtual roots, and classifies edges referenced by exactly one triangle as open.
It reports the complete open-edge count, distance from the pin to the nearest open edge, and the best
endpoint-matched gap to a non-adjacent opposing open edge. The candidate pair is marked red. Virtual
welding prevents ordinary UV/material duplicates from being mislabeled as holes and never changes the
stored geometry.

**Analyze Coincident-Copy Normals** compares every usable stored bind normal in the pinned seam group
and then applies the Compact LBS normal path at the explicit diagnostic time: the weighted palette
3x3 transform followed by normalization. The report gives the maximum pairwise angle in bind and
after deformation, plus normal coverage for the group. Angles above 5 degrees are presented as a
visible discontinuity candidate. This is read-only and does not toggle the engine-global lighting
state or force a mesh shader-variant reload.
Each valid copy can be expanded to inspect bind and deformed XYZ, both angles relative to the pinned
copy, and an area-weighted incident-face average with its angle to the stored bind normal. Incident
face cross products are sign-oriented toward that copy's stored normal before averaging, so the
engine's CW/CCW convention cannot create a false 180-degree mismatch. These details identify which
copies form one smooth group and which represent an intentional hard geometric boundary.
The report can be printed to the terminal as one machine-readable summary line followed by one line
per copy containing index, selection, bind/deformed vectors and angles, incident-face average, and
stored-to-geometric difference. Printing is read-only and avoids manually transcribing wide panels.
The confirmed local **Recompute Incompatible Normals Here** repair uses a configurable stored-to-
incident-face angle limit (30 degrees by default), previews affected copies, and replaces only those
stored normals with their normalized incident-face averages. Position, UV, weights, and compatible
copy normals remain unchanged. The edits use the original frame/subset/local-vertex identity, create
one Undo entry, rebuild the cached vertex data, and immediately rerun the pinned normal report.
The same test is available mesh-wide through **Analyze All Incompatible Normals** without requiring a
pin. It reports affected versus usable normals, unavailable normals, maximum difference, and the
active limit, with orange markers for affected vertices. Separately confirmed **Recompute All
Incompatible Normals** applies only that cached impact set, in one Undoable operation, then rebuilds
the geometry cache and reruns the audit. Changing the limit or committing another edit invalidates
both the audit and its confirmation. This remains distinct from aesthetic smoothing below the limit.

**Coincident Normal Smoothing** is that separate aesthetic operation. For each connected coincident
seam, usable stored normals are partitioned into complete-link groups: a candidate joins only when
its angle to every current member is within the configurable limit (30 degrees by default). This
prevents a transitive 0/20/40-degree chain from merging endpoints beyond the requested limit. Groups
with at least two members receive one normalized average; divisions above the limit remain hard.
On-demand analysis reports changed vertices/groups/seams and marks impact in cyan. Explicit apply
preserves positions, UVs, and weights, commits one Undo entry, and reruns the analysis.

**Exact Coincident Positions** is the final read-only source-geometry check for those established
seam groups. It compares the stored XYZ coordinates directly, without tolerance rounding, reports
how many groups have any strict nonzero spread, the affected vertex count, minimum and maximum
nonzero spread, the number of copies and pair comparisons actually evaluated, and the spread of the
pinned group when available. Affected copies are marked red.
It does not weld vertices or otherwise modify geometry; its purpose is to distinguish a real
micro-gap in the imported mesh from weight, deformation, topology, or normal artifacts.
If a visible fissure is already present in the static source mesh before a skeleton, weights, or
animation exists, skeletal deformation is excluded as its cause. The skeletal investigation may be
resumed for another asset only when that asset is intact before rigging and develops a fissure after
weighting or deformation.

**Add bone** creates a root or child using a unique name and parent-relative translation. New bones
start with identity rotation/scale and inherit the selected bone's authoring radius/length; those
values can then be corrected through the local-bind fields. Addition allocates a new stable ID,
preserves existing weights/tracks, validates the complete canonical asset, selects the new bone, and
participates in the shared rollback history.

When a loaded static mesh has no canonical skeleton, Bind Pose Contract offers **Create initial
skeleton**. Its default root is placed at the center of the mesh's AABB base, with scale-aware radius
and length suggestions. Creation writes only the canonical skeleton; it does not fabricate weights
or clips. The new root can immediately be extended with the ordinary add/edit/reparent workflow and
the whole initialization can be reverted.

Inside **Add bone**, **Add chain** creates `prefix1..prefixN` beneath the chosen parent. Every bone
uses the same local translation step and becomes parent of the next; rotation/scale start at identity
and radius/length inherit the selected bone. The chain is validated and committed as one operation,
selects its last bone, and produces one rollback entry—partial chains are never retained.

**Mirror subtree** previews the number of duplicated bones, global X/Y/Z reflection plane, and name
prefix. On confirmation it mirrors full global bind matrices—not only joint positions—then derives
valid locals while preserving the copied hierarchy and assigning new IDs. Existing weights are not
guessed or mirrored. The current helper is limited to assets without clips; animation-aware mirroring
remains a later refinement. The mirrored root is selected and the complete operation is reversible.

After a local skeleton has been created but before any canonical weights exist, the selected-bone
panel offers **Initialize skin weights**. The impact preview states the complete frame-zero vertex
count and the selected bone. Explicit confirmation creates type-42 coverage by rigidly binding
every vertex to that bone with weight `1.0`; it does not infer envelopes or proximity. The operation
is transactional, participates in the whole-asset rollback, and opens **Paint Weights**
immediately so influences can be redistributed with its visual authoring and regional tools. Existing
weights are never replaced by this action.

**Remove bone** first displays direct-child, weighted-vertex, and animation-track counts. The first
safe policy removes only a leaf absent from both the weight palette and all tracks, and requires an
explicit confirmation. Referenced bones remain blocked rather than silently reparenting children,
redistributing weights, or discarding animation. Successful removal selects the former parent when
available and can be reverted through the shared history.

A referenced leaf exposes **Transfer weights to**. Choosing an explicit replacement transfers its
palette entry; overlapping influences on the same vertex are summed rather than duplicated. Tracks
are never retargeted as if their local transforms belonged to another bone: removal remains disabled
until **Discard this bone's animation tracks** is explicitly checked. Child-bearing removal follows
the separate policy below.

For a child-bearing bone in an asset without clips, **Reparent children and preserve global bind**
promotes its direct children to the removed bone's parent, or to roots when removing a root. Their
local TRS is derived again so each global bind remains unchanged. With canonical clips, promoted
children receive full-TRS tracks baked at the union of their own and the removed bone's authored key
times, plus clip boundaries. Global poses are preserved at those samples; the editor warns that
continuous interpolation between samples can differ. A composition requiring shear rejects the
whole operation.

The panel and bind-pose gizmo read the canonical bind report. Assets without a canonical frame-1
skeleton must be imported or authored before using bone-dependent worktrees.

Open **Runtime Skeletal Preview** to select a canonical clip, play or restart it, pause/resume,
seek by time, change the shared `0.05x..4x` playback speed, or explicitly return the mesh to bind
pose. Speed advances the base clip, Absolute layer, and active fade from the same scaled delta.
Choose Auto, LBS, or rigid DQS in the same panel;
changing it rebuilds the preview so the method is selected before mesh loading and shader creation.
Auto selects DQS only if bind and all clips use unit scale; otherwise it selects LBS and shows the
reason. The panel reports requested/resolved methods and explains the limits directly: how many bones this mesh requires and the
maximum accepted by the current device for one mesh draw. Multiple mesh instances are evaluated
separately; the capacity is not a combined scene-wide bone budget. The Execution Path selector
chooses Auto, GPU, or CPU before loading the preview instance. Auto is the default, prefers GPU,
and falls back to CPU only when the resolved LBS or rigid
DQS mesh cannot use GPU and CPU is ready; it never changes the selected LBS/DQS method.
Explicit GPU and CPU selections remain mandatory comparison paths with no fallback. CPU supports
resolved LBS or rigid DQS when the loaded report says `cpu-lbs-ready` or `cpu-dqs-ready`; invalid
non-rigid DQS content reports an unavailable reason rather than changing method or claiming a CPU
fallback.
Bind restoration stops
the active player; it does not assume that time zero of an authored clip is the bind pose.
The Clip Layer controls can be prepared before playback. **Combination Playback** can compose the
selected target as one transient layer over the base, or replace the base with a cross-fade to the
target clip. It can play one selected combination or save entries and run them sequentially. Each
sequence entry starts its base at time zero, then starts the layer or base cross-fade after its
delay. The target clip starts at its own time zero; for a base cross-fade, it becomes the new base
after the transition. The sequence waits for the active clips to finish, so shorter looping clips
can repeat; global pause also pauses the sequence. The list is editor-only and is cleared when the
runtime preview is rebuilt. Selecting a saved entry enables **Show snippet code**, which displays
Lua example code for that entry's layer or base cross-fade settings. The code assumes a loaded mesh
variable named `character`; call its generated update function from the game's existing `onLoop()`.
Selecting an entry also restores its base, target, layer mode, weight, fade, and timing settings in
the editor controls without starting playback.
The slider is a lightweight playback scrubber: it does not expose tracks or edit keys. The mesh deformation uses the runtime player and
matching active-backend LBS or DQS palette. When a clip layer is active, the optional mask skeleton
follows the primary preview's final evaluated global transforms while retaining per-bone mask colors.
In LBS/DQS and GPU/CPU comparison it intentionally does not duplicate the secondary instance.
Runtime Preview can also load multiple optional secondary **wearable / follower** `.msh` meshes.
The editor loads each follower with the primary preview's resolved LBS or DQS method and the same
GPU or CPU execution path, runs `getSkeletalSharingCompatibility` against the primary runtime mesh,
displays the compatibility reason and relevant mismatch fields, and only then calls
`enableSkeletalPoseSharing(primary)`.
When compatible, each follower keeps its own mesh, material, textures, and skin weights while
rendering from the primary player's already evaluated pose. Followers mirror the primary preview's
editor transform, including comparison offsets, and each has its own visibility and remove action.
A remove-all action clears the whole transient collection. Rebuilding or reloading the primary
preview, resetting the editor mesh, leaving the scene, or destroying the editor safely unlinks and
destroys every follower. This composition is transient editor state and is not persisted; it is
separate from the optional LBS/DQS comparison mesh and does not replace or reuse that comparison
instance.
Resolution details, per-instance capacity guidance, and the evaluated-gizmo scope are
available as hover tooltips on their corresponding Runtime Preview report or control.
Runtime Preview also provides a movable editor-only light window following Mesh Debug's controls:
**Enable Preview Lighting**, ambient color, directional color, an orbit direction gizmo with numeric
XYZ feedback, and Reset. Disabled is an explicit unlit baseline. Enabling or disabling rebuilds the
runtime mesh under the matching load-time shader state; color and direction edits apply immediately.
Reset restores the inspection defaults and disables lighting. Other worktrees force 3D lighting off,
and none of these diagnostic values are serialized.

Open **Create / Edit Animations** to inspect the canonical type-43 structure before editing is
enabled. The node selects a named clip and displays its stable ID, duration, looping policy, tracks,
target bone identity, T/R/S channel mask, and every key's time, local quaternion TRS, easing, and
Cubic-Bezier controls. Selecting a track synchronizes the editor's selected bone index. Clips,
tracks, keys, poses, and timeline operations are editable through the transaction model described
below.

The **Map Bones** worktree loads a source MSH alongside the current target mesh and draws both bind
skeletons over their mesh previews in the View. Clicking either rig selects its bone. Clicking one
source bone and then one target bone creates a one-to-one pair; the source table and target choice
stay synchronized with View selection. The selected bone is yellow and its mapped counterpart is
green. Unmapped bones remain available for inspection. The editor can suggest pairs by normalized
bone names, and mapping files save source and target hierarchy paths so stale maps are rejected.

### Apply Catalog Animation worktree

**Apply Catalog Animation** browses a Lua index of local FBX sources. Payload paths are relative to
the catalog directory by default; choose an alternate payload folder when the catalog and payloads
are stored separately. The catalog stays in memory while the user filters by motion or static pose,
category, and text. Results are paged in groups of 24. Entries without payloads remain visible and
cannot be previewed or applied until extracted. Selecting an entry with a missing payload requests
automatic extraction of that entry and previews it when extraction succeeds. Missing entries can
also be selected for batch extraction with the explicit queue controls.

**Create catalog...** accepts an indexed FBX package folder or custom FBX sources. Custom sources can be
a folder scan or individually selected files, with an optional separate CSV folder. The index can
use `metadata.csv` to associate files with IDs and provide names, descriptions, categories, and
frame counts. `parameters.csv` is supported; `mixamo_api_parameters.csv` is also recognized as an
external reference format. `SHA256SUMS_animation.csv` provides size and SHA-256 values, and
`static_clips.csv` provides static-pose details. Metadata files are optional in the custom source
mode. FBX files without a matching metadata row receive basic records from their filenames.

**Edit categories...** opens an ordered rule table before saving. Each rule assigns one category per
FBX by case-insensitive substring matching against the FBX filename or its catalog and internal
animation names. The last matching rule assigns the category. A category supplied by CSV stays in
place when no rule matches. The table reports the number of FBX records assigned by each rule.

Catalog creation scans FBX files with Blender's Python to find their skeletal clip names, so Search
can match internal clip names before payload extraction. It reports progress and can be canceled.
**Save catalog...** writes the Lua index and loads it into the worktree. Animation curves remain in
separate payload files rather than the index.

Missing payloads can be selected on the current page or across the filtered results and extracted
in a queue. Blender processes one FBX at a time and writes the Lua payload under the catalog's
`payload/` folder. The catalog records the source folder; choose an alternate FBX source folder when
that path is unavailable. Each output is checked against the source hash when one is available and
must include Blender post-process metadata with X=-90 degrees. The queue can be canceled and failed
entries remain selected for retry. Extraction creates payloads without applying all selected clips
to the open mesh.

Selecting an available entry reads and validates only its payload. The worktree supports automatic
same-topology mapping, a name-suggested partial map, or a saved bone map. If names do not match,
source-to-target bone pairs can be edited directly from the payload skeleton. The editor reports
mapped and unmatched bone counts and requires at least one valid mapped key. Saved maps are checked
against the source and target skeleton identities. When an FBX contains multiple source clips, each
clip appears as a separate selectable result. A single-clip FBX stays as one result.

The selected animation previews on a private runtime mesh. The mesh authoring state remains unchanged
until **Confirm and edit**. `meshDebug:loadSkeletalAnimationPreview` adds the retargeted clip directly
to the private runtime asset in memory; selecting another entry replaces it. Canceling or leaving
the worktree removes the temporary clip and restores the runtime mesh's original animation
collection. Catalog preview and name-suggested mapping do not write temporary MSH or LUA files. Idle
frames do not rescan the catalog or rebuild the preview.

**Confirm and edit** appends the retargeted clip and keys as one Undoable operation, then opens
**Create / Edit Animations** with that clip selected. Static poses become non-looping clips. Motion
entries have shared adjustment controls:

- **Overdrive** uses 50 as neutral and retimes key times and clip duration with the speed multiplier
  `2^((value-50)/50)`.
- **Arm-Space** uses 200 as neutral, ranges from 0 to 500, and applies an approximate quaternion
  offset to mapped shoulder and upper-arm tracks. It does not adjust forearm or finger tracks.
- **Elbows**, **Hips / thighs**, and **Knees** use 250 as neutral and range from 0 to 500. They apply
  local offsets to mapped forearm, `UpLeg`, and `Leg` tracks respectively.

These controls adjust mapped tracks and do not use IK. CSV parameter defaults remain catalog
metadata and do not create per-animation controls. **Keep global adjustments when changing
animation** starts unchecked. When enabled, it retains the five control values between catalog
entries, including static poses. When disabled, selecting an entry resets them to their neutral
values. Pose cleanup can continue in **Create / Edit Animations**.
The preview rebuilds from the cached base payload only when a control changes.

**Import Animation from MSH...**, located before the clip selector, opens a separate adjustment
window. It loads one animated source MSH and pre-fills the destination name from the selected source
clip; the name remains editable. Automatic mapping still detects common prefixes generically and requires the same
bone count, unique normalized names, and identical mapped parent relationships. Alternatively, a
saved Map Bones file or a temporary name-suggested map permits a partial one-to-one mapping between
different skeletons. Source tracks without pairs are skipped, and target bones without tracks stay at
their bind pose. Manual maps are validated against the ordered source and target hierarchy paths
before import. The target geometry,
materials, skeleton identities, and vertex weights remain unchanged.

The same window can scan an FBX, GLB, or Blend file through Blender. Select one scanned skeletal
animation, choose its frame sampling step, and prepare a temporary MSH that contains the source
bind skeleton and that animation. Its post-process rotation and optional uniform scale are applied
to both bind and animation data before the same bone mapping workflow begins. The temporary MSH
omits textures because this path imports animation only; texture UV inversion therefore has no
effect. Blender must be installed or selected with **Browse for Blender executable...**.

For each mapped bone, keys are adapted offline from source bind-local TRS to target bind-local TRS.
Translation deltas use the corresponding bone-length ratio, root translation uses the measured
skeleton-height ratio, rotation preserves the source bind-relative quaternion delta, and scale
preserves its bind-relative ratio. An optional **Subtract bind-pose rotation difference** setting
uses the source local rotation for mapped bones instead of the target bind rotation; this can retain
an A-Pose source's arm angle on a T-Pose target, and can move the target away from its bind pose.
Translation and scale still retarget to the target. Key times, channel masks, easing, Bezier controls,
duration, and looping policy are retained. Manual maps report mapped-ancestor-chain differences that
can alter the result, so the imported clip should be reviewed in the target preview. Import creates
one destination clip and pastes mapped keys through the canonical batch API. The editor's whole-asset snapshot
restores the original target if either stage fails, and a successful import participates in Undo/Redo.
After commit, the editor rebuilds the runtime preview once from the updated in-memory canonical MSH,
so the imported clip is available in Runtime Skeletal Preview without requiring a persistent Save
first. This remains offline bind-relative retargeting, not runtime retargeting.

**Global orientation correction** applies a constant X/Y/Z rotation to the mapped root's rotation
keys for the selected clip. It leaves root translation, the target bind pose, and mesh geometry
unchanged, so an animation can face a different direction without rotating its movement path. The
correction requires a mapped root with rotation keys. It is stored in the imported clip keys, and
bulk import is disabled while the correction is non-zero so it cannot affect unrelated clips.

When the source has multiple clips, **Import all clips** adds every clip with mapped keys using its
source name. Clips with no keys on mapped bones are skipped. A duplicate source name or a name that
already exists in the target stops the batch before mutation; users can import those clips
individually and edit their destination names. The batch commits as one Undo/Redo operation and
restores the target if any clip fails.

The same node can create an empty clip and update the selected clip's name, duration, and loop
policy. Clip IDs remain unchanged when properties are edited. A duration reduction that would
exclude an existing key is rejected rather than truncating or moving animation data. **Resize clip
duration** is the explicit retiming operation: it scales every key time proportionally to the new
duration, preserves each key's T/R/S, easing, and Bezier data, and commits the complete candidate
atomically. It can shorten or lengthen a clip; compression that would make two keys collide is
rejected without mutation. Clip removal requires explicit confirmation because it removes all
contained tracks and keys; removing the final clip also removes canonical type-43 storage. These
operations use the shared whole-asset history boundary; track, key, timeline, and viewport
authoring are documented below.

Track-container authoring is now available for the selected clip. The editor lists only bones that
do not already have a track there, accepts any nonempty T/R/S channel combination, and creates the
track with one key at time zero copied from the bone's local bind TRS. This seed prevents an invalid
empty-track intermediate and initially evaluates to bind pose. Existing track channel masks may be
changed transactionally; stored key values remain intact and are revalidated under the enabled
channels. Track removal requires confirmation because all of that track's keys are removed with it.
Key-value editing and the timeline are available as described below.

Keyframe authoring is available inside each expanded track. A new key time must be unique and lie
inside the clip; insertion samples the existing clip and captures that bone's evaluated local TRS,
so merely adding a key preserves the current curve. Expanded keys expose editable time,
translation, quaternion rotation, scale, easing, and Cubic-Bezier controls. Applying normalizes the
quaternion, reorders a moved key by time, and validates the complete type-43 collection. Removal
requires confirmation and the final key cannot be removed because canonical tracks may not be
empty. Every insertion, update, and removal uses whole-asset history. The graphical timeline and
pose-oriented viewport controls described below use the same canonical transactions.

The Animation worktree now also has the shared in-memory pose contract needed by those controls.
Its time scrubber evaluates the current unsaved clip directly from `meshDebug`, installs the packed
LBS/DQS palette on the preview instance without saving or reloading, and rebuilds the visible
skeleton from the same evaluated global transforms. Consequently the mesh and skeleton show the
same pose while editing. Mouse picking, translation/rotation/uniform-scale gizmos, explicit commit,
Auto Key, playback, and the graphical timeline build on this contract; numeric key fields remain
precise diagnostic/fallback controls rather than the intended primary UX.
The **Pose time** scrubber is a duration-clamped `DragFloat`, not a coarse full-width slider.
Dragging seeks continuously, while Ctrl+click or double-click enables exact numeric entry. A change
pauses active authoring playback and refreshes the same in-memory pose used by timeline seeking.
Tutorial 2's dedicated pose step focuses this control directly.
Move, Rotate, Scale, and Auto Key keep their detailed guidance in hover tooltips so the Animation
panel remains readable at its standard width.
Bone selection is now viewport-driven as well as tree/track-driven. Clicking either an evaluated
joint or its parent-to-child segment performs a nearest-hit ray test and selects the child bone;
dragging empty viewport space continues to orbit the camera. This establishes the selection
semantics that translation and rotation gizmos will consume without yet mutating the pose.

The selected evaluated bone pose can be copied into a separate pose clipboard. **Copy selected bone
pose** captures the local translation, quaternion rotation, and scale currently visible at the
playhead, including an uncommitted temporary gizmo result. **Paste bone pose at playhead** resolves
the same stable bone ID in the current skeleton and commits T+R+S as one canonical key transaction.
It works after switching clips, creates or extends the required bone track through the existing
authoring-key contract, and produces one Undo entry. A missing bone rejects without mutation. This
clipboard is distinct from the timeline multi-key clipboard, so their controls and meanings do not
compete for Ctrl+C/Ctrl+V. The copy and paste actions occupy separate GUI lines for readability,
and each exposes a tooltip describing the one-bone scope, temporary-pose capture, T+R+S key commit,
indirect descendant motion, and Undo boundary.

Immediately after **Paste bone pose at playhead**, **Orientação Global Rotation Deg** enables a
global-axis rotation gizmo centered on the mesh bounds. Dragging an X/Y/Z ring previews a constant
orientation correction at the current playhead without editing the clip. **Apply global orientation**
is disabled until the preview has a non-zero rotation. Applying it premultiplies the same correction
onto every rotation key on each root-bone track in the selected clip and creates one Undo entry.
Root translation and scale values, key times, and interpolation stay unchanged. Switching clips
clears the pending preview so it cannot be applied to a different clip accidentally.

A second, explicitly labeled clipboard handles the **complete skeleton pose**. Copy captures the
evaluated local T/R/S of every bone at the current playhead, including the current temporary gizmo
override. Paste requires exactly the same stable bone identities, then creates or updates T+R+S keys
for all bones at the destination playhead through one candidate validation, one commit, and one Undo
entry. No partial skeleton pose is retained if any identity or transform is invalid. The UI reports
the copied bone count, source clip, and source time, and tooltips distinguish this operation from the
single-bone and timeline-key clipboards.

The selected animation bone now displays world-space X/Y/Z translation handles. Dragging a handle
computes displacement along that axis, converts the world delta through the inverse parent basis,
and feeds the resulting local translation back into the one-bone in-memory override contract on
every move. Mesh, evaluated skeleton, and gizmo update together. The result is explicitly marked
temporary and can be discarded; mouse release does not silently create or overwrite a key. This
deliberate boundary lets the next slice define auto-key versus explicit commit without conflating
viewport mechanics with persistence policy.

Temporary translation can now be committed explicitly with **Create / update translation key**.
The atomic operation finds or creates the selected bone's track, enables its translation channel,
and creates or updates the key at the current authoring time. It validates the complete canonical
animation before replacement and participates in whole-asset rollback. Mouse release still
performs no persistence, and Auto Key remains deliberately disabled.

If the editable pose cannot be installed on the runtime preview, the editor reports the failed
contract clause instead of a generic incompatibility. Diagnostics distinguish unavailable skeletal
GPU input, palette capacity, resolved-method mismatch, row/bone counts, non-finite data, and the
first ordered stable-bone identity mismatch. Assets without canonical runtime weights or whose
unsaved skeleton order differs from the file-backed preview are therefore actionable rather than
appearing as an unexplained gizmo failure.
In particular, a canonical skeleton and clips can animate the bone gizmo without being capable of
deforming a mesh: type-42 canonical vertex weights are also required. This condition is reported as
`invalid-canonical-data (canonical vertex weights are missing)` rather than being treated as an
identity or shader problem.

Enable **Compare LBS / DQS pose stress** to replace the single preview with two runtime instances:
LBS on the left and rigid DQS on the right. Both receive the same clip, restart, pause/resume, seek,
and bind-restoration commands; the right instance is re-seeked to the left instance's time each
frame to avoid drift. The camera reframes both meshes automatically. This comparison is read-only,
and a DQS pose rejection is reported while the LBS instance remains visible.
Enable **Compare GPU / CPU** to reuse the same side-by-side preview and synchronization lifecycle
for execution-path parity: the left instance is GPU and the right instance is CPU using the same
resolved method selected before load. This mode is mutually exclusive with LBS/DQS pose stress,
disables the normal method/execution selectors while active, and reports each side from its loaded
`getSkeletalSkinningReport()` resolved execution path rather than the requested combo state. Disabling it
returns to the ordinary single-preview controls without writing method or execution changes into
the mesh asset.

The editor supports **Save**, **Save As**, and bounded 50-entry **Undo/Redo** across existing atomic
bind, bone, weight, clip, track, key, timeline, and pose-authoring operations. New commits clear Redo;
loading another mesh or quitting removes the editor-owned temporary snapshots. On Windows these
snapshots are anchored under `TEMP`/`TMP` because MinGW's `os.tmpname()` may return a root-relative
name that is not writable; other platforms retain their native temporary directory behavior.

Preview reconstruction follows the authoritative asset boundary. An unmodified load uses the
selected file directly. Once any canonical edit makes the session dirty, a preview request first
saves the current `meshDebug` state to an editor-owned temporary mesh, loads the runtime preview
from that snapshot, and immediately removes the temporary file. Saving is therefore a persistence
choice, not a prerequisite for Paint Weights, Runtime Preview, or animation authoring to observe
unsaved skeleton, weight, and clip changes.

## 3. Interface workflow

Only one worktree is open at a time. Opening another automatically closes the previous one and
updates the viewport. **Show Mesh** is shared. Skeleton visualization is contextual: Bind Pose
Contract displays the bind skeleton automatically, Paint Weights owns its local visibility option,
and Runtime Skeletal Preview optionally draws the primary player's final evaluated pose with mask
colors. Runtime LBS/DQS comparison geometry is shown only in that worktree; its secondary instance
does not receive a duplicate skeleton gizmo.

## Bone Editor

**Bone Editor** is the mouse-first bind-construction surface for ordinary users; **Bind Pose
Contract** remains the advanced diagnostic and matrix-oriented surface. Both edit the same canonical
skeleton. In the Bone Editor presentation, one bone is shown as a head joint, a tail joint, and the
segment between them. The persisted representation remains one canonical transform node, but now
also stores its explicit second joint as a bone-local tail offset. This is authoring geometry, not
an unrelated second skeleton, and it follows the bone's evaluated global pose.

The first delivered slice provides X/Y/Z, a positive **Bone length**, and **Add Bone**. With no
prior selection it creates an independent root whose head is at that position and whose derived
tail is initialized at that length along local +Y. Length defaults to 1. **Add Joint** creates only
the hierarchy transform and therefore has no selectable tail or segment; **Add Bone** creates the
explicit endpoint and segment. Imported FBX bones retain Blender's actual head and tail even when
coordinate conversion changes the visual aim axis.

**Visual tail orientation** is an explicit editor-only normalization for rigs whose authored FBX
bone axes do not follow their hierarchy positions. A bone with one child points to that child's
head; leaves and safe multi-child branches continue their incoming direction while retaining their
current visual length. Every bone that owns a connected child is skipped so no joint or bind
transform moves.
The complete operation is transactional and Undoable. It changes only explicit `tailOffset` and
`length`: bind rotations, weights, animation tracks, and the bone axes reconstructed during
MSH-to-FBX export from global bind matrices remain unchanged. Consequently, saving and reopening
the edited MSH preserves these visual tails, but an MSH -> FBX -> MSH round-trip does not: FBX
export reconstructs the armature from the unchanged bind axes, and FBX import then captures those
Blender bone tails as the new explicit endpoints. Running **Visual tail orientation** again after
that round-trip is the expected workflow, not repair of damaged animation data.

Extending a selected explicit tail creates a child whose local head is exactly that tail offset and
sets `connectedToParent=true`. This explicit constraint is what later joint dragging will use to
move the shared parent tail and child head together; ordinary parenthood does not imply connection.
The integer immediately before **Extend Selected Tail** chooses between 1 and 256 new segments; the
whole chain is committed atomically. Every new tail continues the selected segment's parent-local
direction. When the selected segment has a parent, its own length is inherited by every new segment;
for a root, the **Bone length** field supplies the repeated length. This includes bones whose
imported aim axis is not local `+Y`.

The **Snap X/Y/Z** controls constrain joint and segment dragging in global space. With one or more
axes checked, only those coordinates receive the mouse displacement; unchecked coordinates remain
at their gesture-start values. With all three unchecked, dragging remains freely projected on the
camera-facing plane. A selected endpoint/segment also exposes always-on-top red X, green Y, and blue
Z handles; dragging one handle temporarily constrains only that gesture without changing the
checkboxes. **Snap step** quantizes global displacement to the requested positive interval, while
zero disables quantization. Endpoint/segment picking has priority over handles, only the outer 65%
of a handle is pickable, and camera-near-parallel axes do not capture input. The active axis remains
fully colored while the other two dim during the gesture.

Dragging an explicit tail uses a camera-facing plane through the endpoint. The resulting world-space
point is converted back through the bone's global bind basis into `tailOffset`; the head remains
fixed, length is recomputed, and explicitly connected child heads follow the shared joint. One
rollback snapshot covers the complete gesture rather than producing one history entry per frame.
During the gesture the editor requests a lightweight bind report that omits weight/track impact
counts and caps expensive gizmo reconstruction to roughly 30 Hz; the complete report is restored
on release. Tail-only mutation also skips redundant full weight/clip validation because it cannot
change IDs, palettes, vertex influences, clip IDs, or track targets.

Picking treats a parent tail and every child head marked `connectedToParent` as one logical joint;
clicking or dragging any coincident member highlights and moves the whole group through the owning
parent tail. Coincident endpoints without an explicit connection remain independent. Repeated
clicks cycle deterministically through candidates at the nearest depth, so zoom is not required to
reach an obscured tail. Cycling occurs only on left-button release when the pointer moved no more
than three pixels. On press, an already highlighted candidate remains locked; moving beyond that
threshold starts its drag and release does not change the selection.

An independent head can also be dragged on the same camera-facing plane. Its new world point is
converted into parent-local translation, its explicit tail remains fixed in global bind space, and
the segment is therefore stretched from its initial endpoint. Moving a connected logical joint
instead edits the owning parent tail; connected child heads follow while each child's opposite tail
is preserved, reshaping both adjacent segments rather than translating the child segment wholesale.
**Preserve other joints** is enabled by default: descendants outside the joint being manipulated
have their local bind TRS compensated so their global joints stay in place. Disabling it restores
ordinary hierarchical propagation, allowing the edited joint to carry the descendant subtree.
Dragging the body of a selected segment translates its head and tail together, retaining its length
and orientation. A connected child head follows the displaced tail; the same preservation checkbox
decides whether the rest of the hierarchy stays globally fixed or follows that movement.
The explicit **Move/Rotate** segment tool removes interaction ambiguity. In **Rotate**, dragging the
segment keeps its head and displayed global length fixed and changes only the tail direction;
connected heads follow that tail, and Preserve other joints retains its existing compensation
meaning. Global X/Y/Z constraints also apply to the rotated endpoint before conversion back to
bone-local space. The required local tail magnitude is derived through the complete bind linear
basis, so non-uniform ancestor scale cannot visually stretch or shrink the rotating segment.
When Rotate is selected, a yellow camera-facing orbit guide is drawn around the fixed head with the
current visual segment length as its radius. A cross marks the fixed head, a radial line connects it
to the tail, and the XYZ gizmo is anchored at that head. The center and radial markers are offset a
small amount toward the camera so the always-on-top skeleton does not occlude them. Moving translates
both endpoints; rotating keeps the head at the guide center and constrains the tail to that circle.
In this tool mode, clicking an owned head, tail, or shared joint is interpreted as selecting its
owning segment and immediately starts segment rotation; Move mode retains direct joint manipulation.
The XYZ axis renderables keep origin-relative line geometry and place the renderable itself at the
selected pivot, ensuring the always-on-top pass sorts them at their real world location while editing.
The Animation-worktree translation gizmo follows the same rule and updates its persistent line
objects in place while previewing an unsaved pose, avoiding destroy/recreate trails during dragging.
The Animation worktree now offers explicit Move and Rotate tools. Rotate draws persistent local
X/Y/Z rings at the evaluated joint; dragging a ring applies a normalized quaternion override to the
shared in-memory pose, so the deformed mesh and evaluated skeleton update together without changing
the bind pose or clip. Mouse release remains temporary. The user must explicitly create/update the
rotation key (channel R), or discard the temporary pose.
Animation also retains each explicit authoring tail and its head-to-tail segment as a non-selectable
reference that follows the evaluated bone matrix. Real transform joints and parent-to-child links
remain the only animation-picking targets, but the visible armature no longer loses its Bone Editor
shape merely because the workspace changed.
During interactive Move/Rotate preview, Animation uses persistent joint shapes and parent-child line
segments. Pose refresh updates their positions and dynamic line buffers in place; it does not destroy
and recreate the complete skeleton for every mouse event. A structural selection/load change still
performs the normal complete rebuild.
Auto Key is explicitly opt-in and defaults off. When enabled, releasing a Move or Rotate gesture
that actually changed the evaluated pose commits one undoable key for only that gesture's channel
(T or R). A click without movement creates no key. When disabled, mouse release retains the
temporary override for explicit commit or discard.
The graphical timeline occupies a separate horizontal window along the bottom of the editor. Its
left edge follows the actual right edge of the resizable worktree panel and its right edge reaches
the screen boundary, leaving the panel unobstructed. It draws a time ruler, one
scrollable row per canonical track, wide bone/channel labels, key markers, and the current authoring playhead. Clicking empty ruler/row space seeks
the shared in-memory pose. Clicking a key selects its track and bone and seeks exactly to its stored
time. Only vertically visible track rows submit labels, lines, and key draw commands, avoiding
per-frame work for off-screen tracks. A selected key can be dragged horizontally: the marker and
playhead preview the clamped time in memory, collision with another key in the same track is shown
in red and rejected, and mouse release performs one backend-validated update plus one rollback entry.
For usable pointer feedback, entering an eight-pixel zone around another marker snaps the preview to
that key's exact time and activates collision state; the dragged marker is drawn last so its larger
red indicator cannot be hidden by the destination marker.
The key's T/R/S/easing payload is preserved while canonical ordering is recomputed by the backend.
Timeline selection is distinct from mutation. A normal click selects one key; `Ctrl+click` toggles
independent keys across tracks, selected markers remain yellow, and the window reports/clears the
selection count. Pressing a selected marker without Ctrl preserves the group and drags every selected
key by one shared time delta. Preview clamps the group by its earliest/latest key and checks every
moved key against unselected keys in its track. Release calls one candidate-copy backend operation;
all affected tracks reorder and validate together or none changes.
The track canvas consumes the complete remaining vertical area of the freely resizable timeline
window, so increasing window height reveals more rows before scrolling. Dragging from empty timeline
space draws a translucent selection rectangle and selects every visible marker inside it on release;
without Ctrl it replaces the selection, while Ctrl adds the rectangle result to the current set. A
stationary empty-space click retains its seek behavior.
**Duplicate at playhead** copies the complete selected group within its existing tracks, aligning the
earliest selected key to the current playhead and preserving relative timing and all key payloads.
The action is disabled for a zero delta or an out-of-range group; collisions reject atomically and
leave both original keys and selection source data unchanged.
**Copy selected keys** (`Ctrl+C`) stores detached complete payloads together with stable bone IDs,
track channel masks, and original times. **Paste at playhead** (`Ctrl+V`) aligns the earliest copied
key to the playhead and atomically resolves or creates destination tracks. The clipboard therefore
survives selection changes, source edits, and switching clips without retaining fragile indices.
An existing destination track must have the same T/R/S mask; missing tracks are created with the
copied mask. Unknown bones, incompatible masks, an out-of-range destination, or a collision reject
the complete paste without modifying the asset. Keyboard shortcuts do not intercept an active ImGui
control, and the timeline identifies the clipboard's source clip.
The row after **Snap to closest bone key** has **Start (s)** and **End (s)** fields plus
**Select keys in range**. The interval includes both endpoints and replaces the current selection
with every matching key across all bone tracks, avoiding viewport-by-viewport selection when the rig
has many bones.
**Insert at playhead (ripple)** opens space equal to the selected group's time span across every
track, shifts later keys, and inserts a copy aligned by its earliest key. **Reverse temporal order**
keeps each copied key's T/R/S and interpolation values while placing the selected keys in reverse
chronological order, so the inserted segment plays the selected poses back in reverse. When the
playhead matches the selected interval's final key time, that key stays at the playhead as the
turnaround and is not copied a second time. The clip duration grows with the inserted space;
endpoint keys receive only the canonical numerical separation required to remain distinct. Invalid
candidates are rejected atomically.
**Insert empty time at playhead** creates a gap of the requested duration without copying or creating
keys. Every key at or after the playhead moves by the same amount across all tracks, and the clip
duration grows equally. The operation produces one rollback entry.
The timeline can also preview a **time removal** interval beginning at the playhead. A shaded
range and impact summary report its effective bounds, keys that would be deleted, and tracks that
would become empty. This stage is deliberately non-mutating; canonical tracks with no surviving key
are identified as blockers before transactional removal is enabled. After explicit confirmation,
**Remove interval** deletes keys in the semi-open range, shifts later keys left, shrinks the clip,
and creates one rollback entry. Confirmation is invalidated whenever the playhead or duration changes.
The detached canonical clip/track/key report is cached while the asset is unchanged. Skeleton or
animation mutation invalidates it through the shared bind/report refresh boundary. This avoids
rebuilding and garbage-collecting the complete nested Lua report every frame while Animation is idle.
The timeline maintains a clip-specific visible time range. Ctrl plus the mouse wheel zooms around
the time under the cursor, the unmodified wheel remains vertical track scrolling, middle-button
drag pans horizontally, and **Fit clip** restores the complete
duration. The ruler, playhead, markers, picking, dragging, box selection, and removal preview all
share this visible-range transform; off-screen keys are not submitted as edge-clamped markers.
When zoom makes the visible range smaller than the clip, a full-width **Horizontal pan** slider is
shown and moves the same range used by middle-button drag. It disappears automatically at full-clip
framing.
When keys are selected, **Fit selection** frames their minimum/maximum times with ten-percent padding
on each side. A selection confined to one time column receives a small centered range instead of a
zero-width view. Both framing actions preserve the canonical clip and selection.
**Time snap** optionally quantizes timeline seeking and the dragged selection anchor to a positive
configurable interval (default `1/30 s`). Group key movement still uses one shared delta, preserving
relative timing. Insert/duplicate/remove actions inherit snap through the positioned playhead, while
all mutations retain canonical collision and bounds validation.
Preset buttons for 24, 25, 30, 50, and 60 FPS set the interval to the exact reciprocal of the chosen
rate and enable snap immediately. The numeric field remains available for arbitrary intervals.
The ruler chooses major divisions adaptively from the `1/2/5 x 10^n` family using the current
visible duration and pixel width. Labels increase decimal precision as the step shrinks, major grid
lines span the track canvas, and a hard tick cap protects the frame loop from pathological ranges.
Animation pose tools now expose Move, Rotate, and Scale. The compact LBS Scale tool draws one
yellow bone-local diagonal handle and changes X/Y/Z by the same strictly positive factor, evaluating
the temporary in-memory pose continuously. With Auto Key disabled,
the result remains temporary until explicitly committed as channel `S`; with Auto Key enabled, mouse
release commits only scale through the shared snapshot/rollback transaction. DQS incompatibility is
still reported by the existing runtime method contract rather than silently changing skinning mode.
The yellow diagonal Scale handle applies one positive factor to all three local scale components,
preserving their existing proportions. Per-axis scale handles are intentionally unavailable: compact
LBS palettes do not carry inverse-transpose normal matrices, while rigid DQS rejects scale.
Non-uniform X/Y/Z scale remains reserved for a later non-compact normal-palette/shader contract.
The Scale tool is enabled from the preview's resolved method, not merely its requested method. Forced
DQS and Auto resolving to DQS disable Scale; forced LBS and Auto resolving to LBS enable its uniform
handle. Changing to an incompatible method while Scale is selected returns the tool to Move.
Animation also exposes its own **Authoring preview method** selector for Auto, LBS, or DQS and reports
the resolved method. Switching serializes the current unsaved canonical asset to a temporary file,
rebuilds the immutable-method preview from that snapshot, then removes the file; unsaved skeleton,
weights, and animation edits are therefore retained. Scaled clips can explicitly select LBS instead
of first visiting Runtime Skeletal Preview.
The timeline window receives its panel-relative bottom position and remaining width only on first
appearance; afterward it is freely movable and resizable by the user.
Timeline authoring playback advances `authoringTime` through the same in-memory pose evaluator used
by seek and gizmos; it does not start a separate runtime player. Play/Restart begins at zero,
Pause/Resume preserves time, Stop returns to zero, speed is clamped to `0.05x..4x`, and clip loop is
honored. Non-looping playback stops at duration. Timeline seeking or beginning a transform gesture
pauses playback before editing, and playback itself never creates or changes keys.
For the selected explicit segment, the panel reports its normalized local direction, current length,
inclination from local `+Y`, and azimuth in the local `XZ` plane. These values update during drag.
Roll is deliberately reported as undefined: head and tail determine an axis but cannot determine
twist around that axis, and this endpoint tool does not silently rewrite the canonical bind quaternion.
During any Bone Editor head, tail, or segment gesture, `Esc` or right-click reloads the complete
pre-mouse-down skeletal snapshot. Cancellation restores the prior modified state, keeps the selected
stable bone when it still exists, creates no history entry, and rebuilds reports, preview, and gizmos.
The selected segment also draws a short yellow always-on-top arrow from its head toward its tail.
The arrow follows the endpoint continuously during rotation, providing spatial direction feedback
directly at the joint instead of relying only on numeric angles. One persistent line object is
updated in place during the gesture, preventing stale arrow geometry from accumulating between
render frames.
For a selected non-root bone, **Connect head to parent tail** establishes the explicit shared-joint
constraint against its current parent. The head snaps to that tail while the selected segment's
global tail is preserved; Preserve other joints controls compensation of the remaining hierarchy.
**Disconnect from parent tail** only clears the constraint and moves no geometry. These actions do
not change parenthood: choosing another parent remains a distinct structural operation.

The selected bone's **Remove Bone** section exposes the existing transactional deletion contract in
the mouse-first workspace. It reports child, weighted-vertex, and animation-track impact; strict
unreferenced leaves need no remap, while referenced/branching bones require an explicit replacement,
global-preserving child promotion, and track-discard confirmation where applicable. The last bone
cannot be removed. While the removal section is open, the selected weight-transfer target is
highlighted in green across its joint, tail, and segment; the bone being removed retains the blue
selection color. Success selects the surviving parent and creates one rollback entry.

**Joint radius** edits the selected bone's positive visual/picking radius, optionally applying one value to
its complete descendant subtree. The nonnegative change is atomic, refreshes viewport geometry and
selection tolerance immediately, and creates one rollback entry. Radius remains authoring metadata:
it does not create envelopes or modify canonical vertex weights. The radius field uses a
scale-proportional `DragFloat` interaction for quick visual adjustment.
This makes a bone visible even on a static mesh that began without any skeleton. Connected extension
and mouse manipulation of joints/segments use the same canonical asset and history boundary.

Viewport picking distinguishes the head (initial joint), tail (final joint), and bone segment. A selected joint
highlights only that endpoint; selecting the segment highlights the segment and both endpoints.
Clicking empty viewport space clears the selection and remains available for camera orbit. This
selection feeds the delivered move/rotate, snapping, connection, radius, and structural operations.

## 4. Persistence and editor history

Weight changes are stored in the mesh-v11 vertex skin-weight section. Saving the `.msh` preserves
the skeleton, weights, and edited clips. See [Mesh v11 Format](mesh-v11-format.md) for the binary
contract and [Bones, Armatures, Skin Weights, and FBX](bones-armatures-and-fbx.md) for import and
export behavior.

The editor maintains bounded 50-entry Undo and Redo stacks backed by complete temporary MSH
snapshots. Each atomic commit creates one Undo entry and clears Redo. Undo and Redo restore mesh
data, modified state, worktree, selected bone and clip, and playhead, then refresh reports and the
runtime preview. `Ctrl+Z` undoes; `Ctrl+Y` or `Ctrl+Shift+Z` redoes. Loading another mesh and normal
quit paths remove owned history snapshots. A completed mouse drag creates one entry. Undo and Redo
descriptions remain visible in the global status overlay and use the current editor language.

Runtime Skeletal Preview identifies whether its player was built from the saved asset or an
in-memory canonical snapshot. **Refresh runtime preview from memory** builds a player from the
current unsaved skeleton, weights, and clips. Later editor mutations mark that preview stale until
it is refreshed. Method and comparison changes rebuild from the current in-memory asset.

Tutorial 2 refreshes the runtime preview before selecting and playing `worm_sway`. The **Apply clip
properties** tooltip describes the effect on clip name, duration, loop flag, ID, tracks, and keys.
**Resize clip duration** changes the time scale of the authored animation, including endpoint keys,
and creates one Undo entry.

## 5. Interface text compatibility

The current ImGui font atlas supports Portuguese letters and accents, but does not guarantee
all typographic punctuation or symbol glyphs. Runtime-visible labels, tooltips, status messages,
formatted ranges, and dynamically truncated names use ASCII-safe symbols: `-` instead of typographic
dashes, `...` instead of the ellipsis glyph, `deg` instead of the degree glyph, `x` instead of the
multiplication glyph, and `->` instead of a Unicode arrow. Unsupported symbols can render as `?`.
This restriction does not apply to comments or documentation that ImGui does not render.

## 6. Current capability boundaries

- Runtime preview uses the engine's compiled OpenGL ES, DirectX 9, or Metal backend. It has no
  runtime backend selector.
- The evaluated mask gizmo follows the primary instance. It is not duplicated for the secondary
  instance in LBS/DQS comparison.
- Compatible wearable/follower meshes can share the primary evaluated pose in the preview. This
  sharing is transient and is not serialized as a persistent player relationship.
- The editor has no protected or exclusion volumes for weight painting.
- Abrupt-transition classification follows stored triangle indices. Repair also synchronizes
  compatible connected coincident copies.
- Runtime animation composition supports one transient layer over a base clip. A timed fade can
  target the base or layer; a base cross-fade promotes its target to the base clip. Absolute and
  bind-relative Additive modes are available. Transition curves and priority controls are not
  available.
- Per-bone layer masks multiply layer weight by stable bone identity and default to all ones when
  absent. The worktree exposes selected-bone weight, descendant propagation, All 0, All 1, Invert,
  and selected-subtree controls. The mask is transient and separate from skin weights and Paint
  Weights vertex masks.
- The editor does not provide richer pose-stress overlays or antipodality tooling.
- Canonical bind inspection and weight repair are available in this editor. Mesh Debug supports
  canonical FBX export and uniform whole-asset scaling. Whole-mesh rotation, translation, and
  centralization are unavailable for skeletal assets.
