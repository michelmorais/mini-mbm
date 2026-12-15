# Mesh Morph Transition

Mesh Morph Transition creates a runtime transition between two MSH meshes. The meshes may have
different topology, vertex order, UVs, textures, and skeletons. The editor computes directional
surface correspondences and stores a morph target on each endpoint. At either end of playback,
the runtime uses the corresponding original endpoint mesh and its own rig.

## Editor workflow

Open the editor with the `mesh_morph_transition` launcher. Its workspaces are:

- **Source** and **Destination**: load the endpoint meshes, choose mapping controls, calculate
  surface correspondences, and inspect each half of the transition.
- **Texture atlas**: optionally bake the destination appearance into source UV space and the source
  appearance into destination UV space. These atlases let the transition blend textures along
  with geometry.
- **Compare poses**: inspect the selected source and destination skeletal clips side by side and
  set the animation samples used at the handoff. The clips can have different durations.
- **Morph**: scrub or play the full transition. The preview can use rest poses or the paired clip
  poses, and can advance the clips with the transition. Preview lighting is available in every
  workspace and affects only the editor preview.

Mapping can use paired surface regions, a maximum projection distance, paired oriented volume
constraints, and paired morph guides. These controls affect geometric correspondence; they do not
identify semantic anatomy. Incorrect correspondences can produce unwanted deformation. Surface
regions, volumes, and guides are authored in rest-pose space. Oriented volumes limit the search to
the paired volume on the other mesh; region masks leave vertices outside the selected source region
unmapped. Projection distance rejects matches farther than the configured mesh-local distance.

Paired morph guides are separate from volume constraints. Each guide pair has one box on each
mesh, and its source-to-destination and destination-to-source guides can be enabled independently.
An enabled guide moves the correspondence search point toward an arrow direction, then projects
the result back onto the target surface. Direction-only mode uses the natural match distance;
desired-displacement mode supplies a preferred distance in mesh units. Strength blends between the
natural and guided searches, while edge falloff fades the guide near the box boundary. Existing
region masks and projection distance still apply to guided matches. Paired volume constraints can
be disabled independently, preserving their boxes in the project while testing guide behavior.
Use the **Edit direction in view** radio mode to drag only the arrow tip in the view plane while
keeping its length and the box center fixed. **Edit length in view** lets the tip slide along the
current direction; it sets the desired displacement distance while keeping the direction and box
center fixed. These modes are exclusive with moving, rotating, or resizing the box.

Review both mapping directions and the transition around the endpoint handoff. A successful
projection is a geometric match, not a guarantee that two points or surfaces represent the same
anatomical part. Volume boundaries and region boundaries are hard constraints and can create visible
seams when placed across a surface.

Editor projects use the `.mmtp` extension. They store mesh paths, mapping controls, paired regions,
volume constraints and guides, clip handoff samples, output paths, and preview/editor settings. A
project is authoring data; it is not required by the game at runtime.

## Runtime assets and progress

Export produces two runtime MSH files:

- The origin MSH contains the forward morph target, using origin topology, UVs, texture, weights,
  skeleton, and animation clips.
- The destination MSH contains the reverse morph target, using destination topology, UVs, texture,
  weights, skeleton, and animation clips.

Both files contain matching MSH section 52 version 2 metadata. Each directional morph target has a
default weight of zero, so either exported MSH can also be loaded as a standalone mesh. The paired
runtime workflow does not require a third carrier MSH. The original textures referenced by both
meshes and any exported texture atlases must be included with the game assets. Atlases are optional;
without them, geometry morphs but texture appearance does not blend. When an atlas is attached, the
runtime binds it through the `TextureMask` material role and blends it in the generated pre-light
shader body before the mesh's normal lighting calculation. Its blend weight is the `.x` component
of `PreLightParameters[0]`.

For a crossover at progress `c` (the editor default is `0.5`):

- At `0`, the runtime shows the origin mesh exactly.
- Between `0` and `c`, it applies the origin's forward target with weight `progress`.
- At `c`, it switches to the destination endpoint with its reverse target at weight `1 - c`.
- Between `c` and `1`, it applies the destination's reverse target with weight `1 - progress`.
- At `1`, it shows the destination mesh exactly, with its native rig, weights, UVs, and texture.

The source and destination keep separate skeletal rigs. When paired clip playback is enabled, the
source clip advances to its selected handoff time at the crossover; the destination clip starts at
its independently selected start time and continues to the end of that clip. The editor pairs clips
by name. Matching names do not ensure matching motion, so inspect both poses at the handoff. The
runtime does not retarget one skeleton onto the other.

## Lua API

The `mesh_morph_transition` plugin owns both mesh instances and advances playback automatically
between Lua `onLoop` and rendering. The game does not need to call an update method each frame.

```lua
local mesh_morph = require 'mesh_morph_transition'
local transition, err = mesh_morph.new(
    'assets/rat-origin.msh',
    'assets/rat-destination.msh',
    '3d')
assert(transition, err)

local character = transition.current
character:setPos(0, 0, 0)

transition:setOnComplete(function(destinationMesh, currentProxy, controller)
    -- Keep the native destination mesh after releasing the transition controller.
    character = assert(controller:takeDestination())
    controller:destroy()
    character:playSkeletalAnimation('idle')
end)
transition:play()
```

`transition.current` and `getCurrentMesh()` return a stable proxy that forwards mesh methods and
properties to the active endpoint. Transform changes made through the proxy are applied to both
endpoints, so placement remains consistent when the active mesh changes. `getActiveMesh()` returns
the concrete active mesh and its role. `takeDestination()` transfers the destination mesh out of
the controller after completion; otherwise `destroy()` releases both owned meshes.

`play(duration?, animateClips?)` starts playback at zero and uses the pair's default duration when
`duration` is omitted. The second argument controls paired skeletal clip playback. `pause()` and
`resume()` control playback; `setProgress(progress)` changes the transition position, while
`seek(progress, animateClips?)` also samples the paired clip poses. `setOnComplete(fn)` installs an
optional completion callback.

To advance manually, construct the transition with `{autoUpdate = false}` as the fourth argument
and call `update(delta)` from the game loop. Automatic advancement is enabled by default.

The plugin also accepts a version 1 section-52 descriptor path, which references a source mesh,
forward and reverse carrier meshes, and a destination mesh. The editor's paired endpoint export
uses the two-MSH form described above.

## Build inclusion

`USE_MESH_MORPH_TRANSITION` controls the runtime plugin and the engine integration used by it. In a
normal build its default is OFF. CMake uses `USE_ALL` as the option default, so `-DUSE_ALL=1` opts in
unless `-DUSE_MESH_MORPH_TRANSITION=0` is also supplied. `USE_LUA=1` alone never enables it. The
feature requires Lua:

```sh
cmake ../.. -DPLAT=Linux -DUSE_LUA=1 -DUSE_MESH_MORPH_TRANSITION=1
```

With the feature enabled, CMake builds and loads the plugin. Android, iOS, and macOS App Store builds
embed and link it into the executable. The Visual Studio solution accepts
`/p:USE_MESH_MORPH_TRANSITION=true`; its plugin project is otherwise a Utility target and does not
produce the DLL.

When disabled, the plugin target, `require` registration, section-52 transition metadata handling,
transition-only Lua methods, and per-instance target-texture blend API are compiled out. The
per-frame uniform updates and target-texture sampler/bind calls for this blend are also compiled out
in OpenGL ES, DirectX 9, DirectX 11, and Metal. MSH readers skip section 52 as an unknown optional
section in this build, and MeshDebug saves omit it. Generic morph-target deformation and animation
remain available independently.

See [Lua API: runtime mesh morph transitions](lua-api.md#runtime-mesh-morph-transitions) for the
complete method signatures and [MSH v11 section 52](mesh-v11-format.md#section_morph_transition--52-versions-1-and-2)
for the metadata layout.
