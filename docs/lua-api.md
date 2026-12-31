# mini-mbm Lua API Reference

This document is the canonical Lua API reference for the mini-mbm engine.
For the complete registered plugin method inventory, including APIs without a detailed
usage entry here, see the [plugin symbol index](lua-plugin-symbols.md).
Engine version: see `mbm.get("mbm")` at runtime.

---

## Table of Contents

1. [Scene Lifecycle Callbacks](#1-scene-lifecycle-callbacks)
1a. [Generated Scene Modules](#1a-generated-scene-modules)
2. [Coordinate Systems](#2-coordinate-systems)
3. [mbm Namespace](#3-mbm-namespace)
4. [Camera Object](#4-camera-object)
5. [Render Types — Constructors](#5-render-types--constructors)
6. [Common Renderizable Methods](#6-common-renderizable-methods)
7. [Render Types — Type-Specific Methods](#7-render-types--type-specific-methods)
8. [vec2 / vec3 Objects](#8-vec2--vec3-objects)
8b. [Audio Object](#8b-audio-object)
9. [mbm Constants](#9-mbm-constants)
10. [Plugin: box2d](#10-plugin-box2d)
11. [Plugin: box2dLiquidFun](#11-plugin-box2dliquidfun)
12. [Plugin: ImGui](#12-plugin-imgui)
13. [Plugin: lsqlite3](#13-plugin-lsqlite3)
13b. [Plugin: bullet3d](#13b-plugin-bullet3d)
13c. [Plugin: tilemap](#13c-plugin-tilemap-tiled-editor)
13d. [Plugin: steam](#13d-plugin-steam)
13e. [Plugin: interaction_animation](#13e-plugin-interaction_animation)
13f. [Plugin: attachments](#13f-plugin-attachments)
14. [print() extensions](#14-print-extensions)

[Complete plugin method index](lua-plugin-symbols.md)

---

## 1. Scene Lifecycle Callbacks

The engine calls these global functions in your Lua script. Define the ones you need.

| Function | When Called | Notes |
|---|---|---|
| `onInitScene()` | Once when the scene first loads | Load assets, set camera, set up state here |
| `onLoop(delta)` | Every frame | `delta` = seconds since last frame (float). Main game loop. |
| `onTouchDown(key, x, y)` | Mouse button press / touch begin | `key` = button id; `x,y` in screen pixels |
| `onTouchUp(key, x, y)` | Mouse button release / touch end | Same coords as `onTouchDown` |
| `onTouchMove(key, x, y)` | Mouse cursor / finger move | Called while touch is held |
| `onTouchZoom(zoom)` | Mouse scroll wheel | `zoom` = +1 or -1 |
| `onKeyDown(key)` | Keyboard key pressed | `key` is an integer — use `mbm.getKeyCode("name")` |
| `onKeyUp(key)` | Keyboard key released | Same key codes as `onKeyDown` |
| `onKeyDownJoystick(player, key)` | Gamepad button pressed | `player` = 0-based player index |
| `onKeyUpJoystick(player, key)` | Gamepad button released | |
| `onMoveJoystick(player, lx, ly, rx, ry)` | Gamepad analog stick | Values in [-1, 1] |
| `onInfoDeviceJoystick(player, maxBtn, name, extra)` | Gamepad connected | `name` = device name string |

## 1a. Generated Scene Modules

The Scene Editor 2D, Scene Editor 3D, and GUI Editor export Lua modules that can be loaded with
`require`. Every exported module provides:

| Method | Returns | Description |
|---|---|---|
| `scene:getRequiredAssets()` | array of strings | Unique asset files directly referenced by the exported scene's render objects, in first-use order. Repeated instances appear once. Virtual color values such as `#FFFFFFFF` are omitted. Paths use the same form the runtime loader uses. Assets added later with `scene:addMesh()` or another runtime API are not included. |

This list describes direct scene references. Assets embedded or referenced internally by an asset file
(for example, textures referenced by a mesh) must still be packaged according to that asset format's
requirements. Runtime-created assets must be tracked separately by the game configuration. In the
game-template layout, keep the union of this list and those dynamic dependencies in `assets/`, while
meshes used only for authoring or future production remain under `raw/meshes/`.
Do not use `tMeshOffsets` as the package inventory: it can retain editor metadata for meshes that are
no longer present in the scene's render objects.

Scene Editor 2D and Scene Editor 3D exports additionally provide `scene:getByLayer(layer)` (first
render object or `nil`), `scene:getAllByLayer(layer)` (all render objects, in load order), and
`scene:getLayerIndex(object)` (the object's 1-based layer number or `nil` if it is not assigned to
that scene). Each exported `scene.tPlacedMeshInfo` entry stores this number in its `layer` field.
The number follows the layer order in the editor project; the editor's grid and layer definitions
remain project-only. These values are grouping metadata: the game decides what a layer means, such
as physics objects in layer 1 or animation objects in layer 2. Runtime-created objects can join a
layer by passing `layer` in `scene:addMesh()`'s dynamic configuration table, for example
`scene:addMesh("rock.msh", {layer = 1})`. Objects created without it are not assigned to a layer.

---

## 1b. Method Syntax: `:` vs `.`

Lua distinguishes between **method calls** (`:`) and **property access** (`.`):

```lua
-- Method call (`:`) — passes the object as implicit first argument:
obj:setPos(100, 200)     -- correct
obj:destroy()            -- correct

-- Property access (`.`) — reads or writes a field directly:
obj.x = 100              -- correct
obj.visible = false      -- correct

-- Common mistake: calling a method with `.` instead of `:`:
obj.setPos(100, 200)     -- WRONG — self is not passed
```

Use `:` for engine object methods and physics worlds. Namespace functions (`mbm.*`)
and module functions such as `tImGui.*`, `steam.*`, and `sqlite3.open` use `.`.
SQLite database/statement methods and tilemap editor methods use `:`. Follow the
signature for the specific API; an operation is not automatically a colon method.

---

## 2. Coordinate Systems

Every render object constructor takes a coordinate-system string as its first argument.

| String | System | Description |
|---|---|---|
| `"2dw"` | 2D World | Default. Origin typically at screen center. Camera-affected. |
| `"2ds"` | 2D Screen | Pixel-space. Origin at top-left. Ignores camera movement. Good for HUD. |
| `"3d"` | 3D World | Full perspective 3D space. |

**Conversion helpers:**

```lua
wx, wy       = mbm.to2dw(sx, sy)        -- screen pixels → 2D world coords
sx, sy       = mbm.to2ds(wx, wy)        -- 2D world coords → screen pixels
wx, wy, wz   = mbm.to3d(sx, sy, depth)  -- screen pixels → 3D world coords at given depth
ox,oy,oz,
dx,dy,dz     = mbm.getPickRay(sx, sy)   -- screen pixels → 3D pick ray (origin + unit direction)
```

**`mbm.to3d`'s `depth` is a literal distance traveled from the camera along the ray through
that screen pixel — NOT a target world Z coordinate.** It's easy to assume otherwise (nothing
in the name suggests it), but the underlying C++ makes it explicit: `depth=0` always returns
the camera's own position, for *any* screen pixel — confirmed empirically (two different pixels,
same `depth=0`, identical result) and in source: `DEVICE::transformeScreen2dToWorld3d_scaled`
(`device-common.cpp`) takes this parameter as `howFarZFromCamera` and computes
`out = rayOrigin + rayDir * howFarZFromCamera`, where `rayOrigin`/`rayDir` come from
`DEVICE::rayCast(sx, sy, ...)` — a real screen-ray reconstruction, camera-relative by
construction. Note `rayCast`'s own internal `rayDir` is **not** normalized (its magnitude grows
for pixels away from screen center, an artifact of how it falls out of the projection-matrix
math) — `mbm.to3d`'s `howFarZFromCamera` is therefore a scaling factor along a variable-length
vector, not a literal real-world distance except exactly at screen center. `mbm.getPickRay`
(below) normalizes this before returning it, specifically so it doesn't carry this gotcha into
new code. To reconstruct a full ray from `mbm.to3d` alone (e.g. to intersect a known plane),
sample at two different `depth` values and use their difference as the direction. For new
code, prefer `mbm.getPickRay`; `screenToWorldOnLayerPlane` in `editor/scene_editor3d.lua`
uses it to intersect floor (XZ) and wall (XY) planes.

**`mbm.getPickRay(sx, sy)` returns a proper 3D pick ray for the given screen pixel: `ox,oy,oz`**
(the ray origin — always the camera's own current world position, for any pixel) **and
`dx,dy,dz`** (a normalized/unit direction). Wraps the engine's internal `DEVICE::rayCast`
(`device-common.cpp`). Use this for ray-vs-object tests instead of guessing a
`depth` for `mbm.to3d`. `obj:collide(x, y)` (§6.4) uses the same ray internally.
`DEVICE::rayCast` applies the `camera.scaleScreen2d` correction, so `mbm.getPickRay`,
`mbm.to3d`, and `obj:collide`'s 3D ray/AABB path agree on the same screen point
when a game uses design-resolution scaling via `-ew`/`-eh`.

---

## 3. mbm Namespace

All engine-level functions live in the global `mbm` table.

**Every color value anywhere in this API — `mbm.setColor`, `obj:setColor`, `line:setColor`,
the lighting functions (§3.16), `mbm.colorDialog`, and ImGui's `ColorEdit`/`ColorPicker`
widgets (§12) — is 0.0-1.0 per channel, never 0-255.** Values outside `[0,1]`
clamp or saturate rather than raising an error.

### 3.1 Scene & Control

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.quit` | `()` | — | Exit the application |
| `mbm.pause` | `()` | — | Pause engine time (`delta=0`) and optionally audio; scene logic and rendering continue |
| `mbm.resume` | `()` | — | Resume a paused engine |
| `mbm.loadScene` | `(name: string)` | — | Load a new Lua scene file (relative path) |
| `mbm.getSceneName` | `()` | string | Name of the current scene file |
| `mbm.getFps` | `(real?: bool)` | number | Current FPS. `real=true` returns unsmoothed value. |
| `mbm.getTimeRun` | `()` | number | Seconds elapsed since engine started |
| `mbm.setFakeFps` | `(cycles: int, fps: int)`, `(mode: string)`, or `(speedMultiplier: number)` | — | The two-argument form forces an explicit fake FPS for a period of cycles. A mode or numeric multiplier derives fake FPS from current real FPS for one hour of simulated time. String modes are `"normal"` (1x), `"slow motion"` (0.5x), `"super slow motion"` (0.25x), `"high speed"` (2x), and `"super high speed"` (4x), case-insensitively. A numeric multiplier may be any finite value greater than zero, such as `0.25`, `0.5`, `2`, or `4`. Derived fake FPS is clamped to the engine-supported range of 1-1200, so extreme requested speeds may be limited. |
| `mbm.onErrorStop` | `(stop: bool)` | — | If `true`, halt script on first Lua error |
| `mbm.pauseAudioOnPauseGame` | `(pause: bool)` | — | Whether to pause audio when `mbm.pause()` is called |
| `mbm.doCommands` | `(cmd: string, param: string)` | — | Send a native command to the platform layer |

### 3.2 Display & Rendering

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.getRealSizeScreen` | `()` | w, h | Actual window/framebuffer size in pixels |
| `mbm.getSizeScreen` | `()` | w, h | Logical/scaled back-buffer size |
| `mbm.getDisplayMetrics` | `()` | table | DPI and density info from the OS |
| `mbm.setColor` | `(r, g, b)` | — | Background clear color (0.0–1.0 each channel, not 0-255) |
| `mbm.enableClearScreen` | `(enable: bool)` | — | Toggle clearing the back-buffer each frame |
| `mbm.refresh` | `()` | — | Force a window redraw / resize event |
| `mbm.getObjectsRendered` | `(type?: string)` | number | Count of rendered objects; filter by type name |
| `mbm.enableTextureFilter` | `(enable: bool)` | — | Enable/disable bilinear texture filtering |

### 3.3 Camera

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.getCamera` | `(type: "2d"\|"3d")` | camera | Get the 2D or 3D camera object (see §4) |

### 3.4 Asset Paths

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.addPath` | `(path: string)` | — | Add a directory to the asset-search path list |
| `mbm.getPathEngine` | `()` | string | Engine installation directory |
| `mbm.getFullPath` | `(file: string)` | string\|nil | Resolve `file` against all search paths |
| `mbm.getAllPaths` | `()` | table | Array of all registered search-path strings |
| `mbm.include` | `(script: string)` | — | Execute another Lua file (searched via paths) |
| `mbm.preloadAsset` | `(file: string, alpha?: bool)` | bool | Synchronously load a supported image or mesh asset into the shared manager cache without creating a renderable object |

`mbm.preloadAsset` accepts the engine's supported image formats and mesh asset formats such as
`.spt` and `.msh` (also `.mbm` files with a recognized mesh header). For images, `alpha` defaults
to `true`; the argument is ignored for mesh assets. The call returns `false` for an unknown asset
type or a failed load. Later calls such as `sprite:load`, `mesh:load`, and `texture:load` reuse the
cached shared asset. This is synchronous, so call it during scene initialization or another loading
phase before gameplay needs the asset.

```lua
function onInitScene()
    assert(mbm.preloadAsset("characters/boss.spt"))
    assert(mbm.preloadAsset("images/hud.png"))
end
```

### 3.5 File System

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.existFile` | `(name: string)` | bool, string\|nil | Whether file exists; second return is full path |
| `mbm.listFiles` | `(path: string, recursive?: bool)` | table | Directory listing. Returns `{separator, {path, file1, ...}, ...}` |
| `mbm.openFile` | `(defaultPathOrFile?: string, ...filters: string)` | string\|nil | Show native open-file dialog, optionally starting from a path/name and filtering by one or more extensions |
| `mbm.openMultiFile` | `(defaultPathOrFile?: string, ...filters: string)` | table\|nil | Show native multi-file dialog with the same default-path and filter convention as `openFile` |
| `mbm.saveFile` | `(defaultPathOrFile?: string, ...filters: string)` | string\|nil | Show native save-file dialog; appends the first concrete filter extension when needed |
| `mbm.openFolder` | `(prompt?: string, default?: string)` | string\|nil | Show native folder picker dialog |
| `mbm.compress` | `(fileIn: string, fileOut?: string, level?: int)` | bool | ZIP-compress a file (miniz) |
| `mbm.decompress` | `(fileIn: string, fileOut?: string)` | bool | ZIP-decompress a file |

### 3.6 Input

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.getKeyCode` | `(name: string)` | int | Convert a key name to its integer key code |
| `mbm.getKeyName` | `(code: int)` | string | Convert an integer key code to its name |
| `mbm.isCapitalKeyOn` | `()` | bool | Whether Caps Lock is active |
| `mbm.addOnTouch` | `(renderizable, callback)` | — | Register a per-object touch handler |

**Common key names (pass to `mbm.getKeyCode`):**  
`"ESC"`, `"ENTER"`, `"SPACE"`, `"BACKSPACE"`, `"TAB"`,  
`"LEFT"`, `"RIGHT"`, `"UP"`, `"DOWN"`,  
`"CTRL"`, `"ALT"`, `"SHIFT"`,  
`"A"` … `"Z"`, `"0"` … `"9"`,  
`"F1"` … `"F12"`,  
`"control"`, `"alt"`, `"shift"` (aliases accepted case-insensitively)

### 3.7 Coordinate Transforms

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.to2dw` | `(sx, sy)` | wx, wy | Screen px → 2D world coords |
| `mbm.to2ds` | `(wx, wy)` | sx, sy | 2D world coords → screen px |
| `mbm.to3d` | `(sx, sy, depth)` | wx, wy, wz | Screen px → 3D world coords at given camera-relative depth (see §2's note) |
| `mbm.getPickRay` | `(sx, sy)` | ox,oy,oz, dx,dy,dz | Screen px → 3D pick ray: origin (camera position) + normalized direction (see §2) |

### 3.8 Textures

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.createTexture` | `(pixels: table, w, h, channels, name?, savePath?)` | string\|nil | Create a texture from a raw pixel table (RGB or RGBA) |
| `mbm.existTexture` | `(name: string)` | bool | Whether a named texture is already loaded |
| `mbm.loadTexture` | `(file: string, alpha?: bool)` | textureInfo | Load a texture file and return info table |
| `mbm.readImagePixels` | `(path: string, format?: "rgba" or "alpha")` | bytes, width, height or nil, error | Decode an image supported by the engine's stb loader on the CPU. Default `"rgba"` returns exactly `width*height*4` bytes (R, G, B, A); `"alpha"` returns `width*height` alpha bytes. Both use row-major order from the top-left; absent alpha becomes 255. Rejects images over 16,777,216 pixels before decoding and dimensions that change while loading. Uses the supplied filesystem path without asset-search dialogs. Invalid format arguments raise a Lua argument error. Call on demand, never per frame. |
| `mbm.getAlphaBounds` | `(file: string, alphaThreshold?: int)` | `{x,y,w,h}` or nil | Return the tight, zero-based top-left rectangle containing pixels whose alpha is greater than the threshold (default `0`). Returns nil if decoding fails or no pixel exceeds the threshold. Resolves through engine asset paths and scans the decoded image synchronously; call on demand. |
| `mbm.writeImagePixels` | `(path: string, rgba: string, width: integer, height: integer)` | true or nil, error | Encode top-left row-major RGBA8 bytes as PNG at the exact path, without creating a GPU texture, changing channels, or applying color correction. Dimensions must be positive, at most 16,777,216 pixels, and byte count must equal `width*height*4`. Invalid dimensions/length and encoding/filesystem errors return `nil, error`; argument type errors raise a Lua error. Does not append an extension or create directories. Synchronous; call only on explicit export or changed preview data. |
| `mbm.createDirectories` | `(path: string)` | true or nil, error | Create a directory and missing parent directories. Succeeds if the directory already exists. Uses a filesystem path, without invoking a shell. |

Texture-info handles returned by `mbm.loadTexture` also provide explicit editor cache operations:

- `info:reload(path)` returns a boolean. Reloads pixels from the supplied filesystem path
  into the existing shared texture object; its original cache key remains unchanged.
  This releases the previous GPU image first, so a failed reload does not preserve it.
- `info:release()` returns no values. Releases GPU storage while retaining the cache
  object and handle for later reload. It does not remove the file.
- `info:isLoaded()` is false after release; `info:isValid()`
  can remain true because the cache object still exists.

These operations affect every consumer of the same cached texture. Use private,
uniquely named temporary files for editor previews, reload before submitting ImGui
images for the frame, and stop drawing released handles. Lua garbage collection
of a texture-info handle alone does not release the manager-owned GPU texture.

### 3.9 Global Variables (cross-scene storage)

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.setGlobal` | `(name: string, value: any)` | — | Store a value that persists across scene loads |
| `mbm.getGlobal` | `(name: string)` | any | Retrieve a stored global value |
| `mbm.clearGlobals` | `()` | — | Clear all stored globals (except engine internals) |

### 3.10 Shaders

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.getShaderList` | `(detail?, filter?, min?, max?, code?)` | table | List registered shaders. All params optional booleans/strings. |
| `mbm.existShader` | `(name: string)` | bool | Whether a shader file is registered |
| `mbm.addShader` | `(shaderTable)` | bool | Register a new inline shader at runtime |
| `mbm.getParticleShaderCode` | `()` | string\|nil | Get the built-in particle pixel shader GLSL source |
| `mbm.sortShader` | `()` | — | Sort the shader list |

**`mbm.addShader` table format:**
```lua
mbm.addShader({
    name = "my_effect.ps",         -- must end in .ps (pixel) or .vs (vertex)
    code = "void main() { ... }",  -- GLSL source
    var  = { myUniform = {1.0, 0.0, 0.0} },  -- default values
    min  = { myUniform = {0.0, 0.0, 0.0} },  -- optional
    max  = { myUniform = {1.0, 1.0, 1.0} },  -- optional
})
```

### 3.11 Encryption & Security

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.encrypt` | `(fileIn, fileOut?, password?, iv?)` | bool | AES-encrypt a file |
| `mbm.decrypt` | `(fileIn, fileOut?, password?, iv?)` | bool | AES-decrypt a file |
| `mbm.shuffle` | `(msg: string, key: string)` | string | Vigenère-encrypt a string |
| `mbm.undoShuffle` | `(msg: string, key: string)` | string | Vigenère-decrypt a string |

### 3.12 Dialogs

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.messageBox` | `(title, msg)` | — | Native message dialog |
| `mbm.inputBox` | `(title, default?)` | string\|nil | Native text input dialog |
| `mbm.inputPassword` | `(title)` | string\|nil | Native password input (masked) |
| `mbm.colorDialog` | `(r?, g?, b?)` | r, g, b \| nil | Native color picker; optional default color and the returned r,g,b are all 0.0-1.0, not 0-255 |

### 3.13 System Info

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.is` | `(platform: string)` | bool | Platform check: `"Windows"`, `"Linux"`, `"MacOs"`, `"Android"`, `"iOS"` |
| `mbm.get` | `(what: string)` | string\|bool | Query engine info (see below) |
| `mbm.getIdiom` | `()` | string | OS language/idiom (`"en"`, `"pt_br"`, etc.) |
| `mbm.getUserName` | `()` | string | OS username of the current user |
| `mbm.showConsole` | `(show: bool)` | — | Show/hide the debug console window (Windows) |
| `mbm.getAzimute` | `()` | number | Device compass azimuth angle |

**`mbm.get(what)` accepted values:**  
`"version"` (full version string), `"mbm"`, `"lua"`, `"audio"`, `"opengl"`, `"directx"`,  
`"backend_engine"` / `"engine"`, `"exe"`, `"debug"`,  
`"USE_VR"`, `"USE_OPENGL_ES"`, `"USE_DIRECTX9"`, `"USE_DIRECTX11"`, `"USE_METAL"`,
`"USE_EDITOR_FEATURES"`,   
`"windows"`, `"linux"`, `"macos"`, `"android"`, `"ios"` (returns bool like `mbm.is`)

### 3.14 Plugins

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.doSubscribe` | `(pluginUserdata)` | int | Internal plugin-bootstrap function: register plugin userdata for engine callbacks and return its 1-based index, or `0` if registration fails. Native plugin initialization calls this through `plugin_doSubscribe`; game scripts normally do not need it. |

Plugin frame callbacks follow a fixed engine order. For each frame, the engine
runs scene logic (including Lua `onLoop`), completes deferred main-thread work,
updates physics and audio, calls each plugin's `onLoop(delta)`, and then renders
the scene. Therefore `PLUGIN::onLoop` is a post-simulation, pre-render phase.
Changes to renderable transforms made there are visible in the current frame;
they must not be assumed to affect the physics step that has already completed.

### 3.15 Misc

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.getSplash` | `()` | renderizable\|nil | Get the splash-screen renderizable (if active) |
| `mbm.lua_gc` | `()` | integer | Force a full Lua garbage-collection cycle and return the approximate number of kilobytes reclaimed. Call after dropping references when needed, not every frame. |
| `mbm.executeInThread` | `(command: string)` | — | Execute a command through the legacy desktop background launcher (not Android/iOS) |
| `mbm.executeProcessAsync` | `(options: table)` | process job\|nil, error? | Start an executable directly on Windows, Linux, or macOS. `options.executable` is required, `options.arguments` is an optional string array, and `options.hidden` defaults to `true` on Windows. The job exposes `isRunning()`, `getExitCode()`, `wait()`, `cancel()`, and `destroy()`. `job:wait()` blocks the calling thread until the child exits, using an operating-system wait instead of active polling; it returns the exit code (also for an already finished job), or nil after destruction. On POSIX, interrupted blocking waits resume. This does not pump frames or keep the UI responsive; use asynchronous status polling for interactive work. |
| `mbm.getExecutablePath` | `()` | string\|nil | Return the absolute path of the running executable on Windows, Linux, or macOS. This is independent of the current working directory and is unavailable on Android/iOS. |
| `mbm.generateImageResourceHeaderFromPng` | `(pngFile, headerFile)` | bool | Convert PNG to a C++ `static-resource` header |
| `mbm.setMinMaxWindowSize` | `(minX, minY, maxX, maxY)` | — | Set window size constraints |

### 3.16 Lighting

Every function takes a `target` string identifying which render space the light state applies
to: `"3d"` or `"2dw"` (2D-screen space `"2ds"` has no lighting). Color/position/direction
arguments accept either a table (`{r,g,b,*a}` / `{x,y,z}`) or the components expanded inline —
both forms are shown below. Alpha (`a`) always defaults to `1.0` when omitted. All the setters
below return nothing on success and **raise a Lua error** (catchable with `pcall`) if `target`
or the arguments are invalid — they do not return `false`.

All colors accepted/returned by the functions below (ambient, directional, point-light colors)
are **0.0-1.0 per channel**, not 0-255 — values are clamped to `[0,1]` internally
(`device-common.cpp`'s `clampLightChannel`), so passing e.g. `255` silently saturates to `1.0`
rather than erroring.

| Function | Signature | Returns | Description |
|---|---|---|---|
| `mbm.setLightEnabled` | `(target, enabled: bool)` | — (errors on failure) | Enable/disable lighting for `target` |
| `mbm.resetLight` | `(target)` | — (errors on failure) | Reset `target`'s lighting (ambient/directional/point) to engine defaults |
| `mbm.setAmbientLight` | `(target, {r,g,b,*a})` or `(target, r,g,b,*a)` | — (errors on failure) | Set the ambient light color |
| `mbm.setDirectionalLight` | `(target, direction, color)` or `(target, x,y,z, r,g,b,*a)` | — (errors on failure) | Set directional light direction + color together |
| `mbm.setDirectionalLightDirection` | `(target, direction)` or `(target, x,y,z)` | — (errors on failure) | Set only the directional light's direction |
| `mbm.setDirectionalLightColor` | `(target, color)` or `(target, r,g,b,*a)` | — (errors on failure) | Set only the directional light's color |
| `mbm.setPointLight` | `(target, position, radius, color)` or `(target, x,y,z, radius, r,g,b,*a)` | — (errors on failure) | Set the (single, legacy) point light position/radius/color together |
| `mbm.setPointLightPosition` | `(target, position)` or `(target, x,y,z)` | — (errors on failure) | Set only the point light's position |
| `mbm.setPointLightRadius` | `(target, radius)` | — (errors on failure) | Set only the point light's radius |
| `mbm.setPointLightColor` | `(target, color)` or `(target, r,g,b,*a)` | — (errors on failure) | Set only the point light's color |
| `mbm.addPointLight` | `(target, position, radius, color)` or `(target, x,y,z, radius, r,g,b,*a)` | — (errors on failure) | Add a point light to `target`'s multi-light list (up to `getSupportedMaxLights`) |
| `mbm.clearPointLights` | `(target)` | — (errors on failure) | Remove every point light previously added via `addPointLight` |
| `mbm.setRequestedMaxLights` | `(target, requestedMaxLights: int)` | — (errors on failure) | Request how many point lights the shader should support; errors if it exceeds `getSupportedMaxLights` for the current backend |
| `mbm.getSupportedMaxLights` | `(target)` | int | Max point lights the current graphics backend can support for `target` |
| `mbm.getValidatedMaxLights` | `(target)` | int | The actually-validated max lights currently in effect for `target` |
| `mbm.setLightSelectionMode` | `(target, mode: string)` | — (errors on failure) | Set how per-object point lights are chosen when there are more lights than `getValidatedMaxLights`. Only `"per_object_nearest"` exists today |
| `mbm.getSelectedPointLights` | `(target, objectCenter, objectBoundingAABB)` | table | For one object at `objectCenter` with half-extents `objectBoundingAABB` (both `{x,y,z}`), returns the array (1-indexed) of point lights actually selected for it: `{sourceIndex, distanceToObjectCenter, position={x,y,z}, radius, color={r,g,b,a}}` per entry. `sourceIndex` is the 1-based index into the list `addPointLight` built |
| `mbm.getLightState` | `(target)` | table | Full lighting snapshot: `{enabled, target, requestedMaxLights, supportedMaxLights, validatedMaxLights, lightSelectionMode, ambientColor={r,g,b,a}, directionalColor={r,g,b,a}, directionalDirection={x,y,z}, pointColor={r,g,b,a}, pointPosition={x,y,z}, pointRadius, pointLights={...}}` |

```lua
-- Typical setup: ambient + directional "sun" light, plus a couple of point lights
-- (colors are 0.0-1.0 per channel, not 0-255 -- see note above)
mbm.setLightEnabled("3d", true)
mbm.setAmbientLight("3d", 0.12, 0.12, 0.16)
mbm.setDirectionalLight("3d", 0, -1, 0.3, 1.0, 0.98, 0.9)

mbm.setRequestedMaxLights("3d", 4)
mbm.addPointLight("3d", 100, 50, 0, 300, 1.0, 0.47, 0)   -- x,y,z, radius, r,g,b
mbm.addPointLight("3d", -200, 80, 50, 250, 0.31, 0.47, 1.0)

function onLoop(delta)
    -- Ask which of the point lights actually affect this specific object, e.g. for a
    -- forward-lit custom shader that only supports a handful of lights per draw call.
    local selected = mbm.getSelectedPointLights("3d", {x=player.x, y=player.y, z=player.z}, {x=50,y=50,z=50})
    for _, light in ipairs(selected) do
        -- light.position, light.radius, light.color, light.distanceToObjectCenter
    end
end
```

---

## 4. Camera Object

Obtained via `local cam = mbm.getCamera("2d")` or `mbm.getCamera("3d")`.

### Properties (read/write)

| Camera | Properties | Description |
|---|---|---|
| 2D | `cam.x`, `cam.y` | Camera position in logical units |
| 2D | `cam.sx`, `cam.sy` | Camera scale |
| 3D | `cam.x`, `cam.y`, `cam.z` | Camera position in world space |
| 3D | `cam.fx`, `cam.fy`, `cam.fz` | Camera look-at / focus point |
| 3D | `cam.ux`, `cam.uy`, `cam.uz` | Camera up vector |

These are built-in properties for the camera type shown in the table. Other camera keys are stored
as dynamic Lua values and do not change the camera transform.

### 2D Camera Methods

| Method | Signature | Returns | Description |
|---|---|---|---|
| `cam:setPos` | `(vec2)` or `(x [, y])` | — | Set the 2D camera position |
| `cam:getPos` | `()` | vec2 view | Get the 2D camera position |
| `cam:scaleToScreen` | `(width, height, axis?)` | — | 2D camera only. Fit the logical design size to the current screen; `axis` accepts `"x"`, `"y"`, or `"xy"` |
| `cam:move` | `(vec2)`, `(x)`, or `(x, y)` | — | Move the camera using per-second velocity values scaled by frame delta |

### 3D Camera Methods

| Method | Signature | Returns | Description |
|---|---|---|---|
| `cam:setPos` | `(vec3)` or `(x [, y [, z]])` | — | Set the camera position; omitted numeric components are unchanged |
| `cam:getPos` | `()` | vec3 view | Get the camera position |
| `cam:setFocus` | `(vec3)` or `(x [, y [, z]])` | — | Set the look-at target; omitted numeric components are unchanged |
| `cam:getFocus` | `()` | vec3 view | Get the look-at target |
| `cam:setUp` | `(vec3)` or `(x, y, z)` | — | Set the up vector |
| `cam:getUp` | `()` | vec3 view | Get the up vector |
| `cam:getNormal` | `(direction: "R"|"L"|"U"|"D"|"B"|"F")` | vec3 | Return the current camera-relative direction vector |
| `cam:move` | `(vec3)`, `(x [, y [, z]])`, or `(direction, unit)` | — | Move using per-second velocity values scaled by frame delta; directions are `"R"`, `"L"`, `"U"`, `"D"`, `"B"`, or `"F"` |
| `cam:setAngleOfView` | `(degrees)` | — | Set the field-of-view angle |
| `cam:setFar` | `(distance)` | — | Set the far clip plane distance. Objects beyond it are culled; the default is 1000 |
| `cam:setNear` | `(distance)` | — | Set the near clip plane distance |

The `getPos` result on either camera, plus the 3D `getFocus` and `getUp` results, are live views
into camera state; these getters do not return independent copies. The 3D camera's `setFar`,
`setNear`, and `setAngleOfView` methods have no corresponding getters in Lua. The 2D camera has no
perspective clipping planes.

---

## 5. Render Types — Constructors

All constructors follow the pattern: `TypeName:new(coordType, x?, y?, z?)`.  
`coordType` is `"2dw"`, `"2ds"`, or `"3d"` (see §2).

| Global Name | Coord Types | Asset Format | Description |
|---|---|---|---|
| `sprite` | `2dw`, `2ds`, `3d` | `.spt` | Animated 2D/3D sprite |
| `mesh` | `3d` | `.msh` | 3D mesh |
| `texture` | `2dw`, `2ds`, `3d` | PNG, JPG, BMP, etc. | Plain textured quad |
| `gif` | `2dw`, `2ds` | `.gif` | Animated GIF |
| `backGround` | `2dw`, `3d` | various | Scrolling background or 3D backdrop |
| `font` | — | `.fnt` (pre-parsed binary) or `.ttf`/`.otf`/`.true-font` (runtime parsed) | Font renderer (see §7.4) |
| `particle` | `2dw`, `2ds`, `3d` | `.ptl` config file or configure manually | Particle emitter |
| `shape` | `2dw`, `2ds`, `3d` | procedural | Procedurally generated mesh |
| `line` | `2dw`, `2ds`, `3d` | procedural | Line-based geometry |
| `tile` | `2dw` | tile-map file | Tile map with layers |
| `render2texture` | — | — | Off-screen render target |
| `vec2` | — | — | 2D vector math object |
| `vec3` | — | — | 3D vector math object |

**Examples:**
```lua
-- 2D world sprite at origin
local player = sprite:new("2dw")
player:load("hero.spt")

-- HUD texture in screen space
local hudBg = texture:new("2ds", 20, 20)
hudBg:load("hud_bg.png")

-- 3D mesh
local cube = mesh:new("3d", 0, 0, -500)
cube:load("cube.msh")

-- Particle emitter
local sparks = particle:new("2dw", 0, 0, 0)
sparks:load("sparks.ptl")

-- Procedural rectangle shape
local box = shape:new("2dw", 100, 200)
box:create({0,0, 0,50, 50,50, 50,0}, {1,2,3, 1,3,4}, {0,0, 0,1, 1,1, 1,0})
```

---

## 6. Common Renderizable Methods

Every render object (sprite, mesh, texture, gif, backGround, particle, shape, line, tile, render2texture) inherits these methods.

### 6.1 Transform Methods

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:setPos` | `(x, y, z?)` or `(otherObj)` | — | Set world position. Can copy from another object. |
| `obj:getPos` | `()` | vec3 | Get world position |
| `obj:setAngle` | `(ax, ay?, az?)` or `(otherObj)` | — | Set rotation in radians |
| `obj:getAngle` | `()` | vec3 | Get rotation in radians |
| `obj:setScale` | `(sx, sy?, sz?)` or `(otherObj)` | — | Set scale (1.0 = original size) |
| `obj:getScale` | `()` | vec3 | Get scale |
| `obj:move` | `(vx, vy, vz?)` | — | Move relative to current position (delta-scaled) |
| `obj:rotate` | `(axis: string, radians)` | — | Rotate on axis `"x"`, `"y"`, or `"z"` (delta-scaled) |

> **Note:** `obj:move` and `obj:rotate` are automatically multiplied by `device.delta` so they are frame-rate independent.

### 6.2 Direct Property Access (no method call needed)

```lua
obj.x   = 100      -- position X
obj.y   = 200      -- position Y
obj.z   = 0        -- position Z
obj.sx  = 2.0      -- scale X
obj.sy  = 2.0      -- scale Y
obj.sz  = 1.0      -- scale Z
obj.ax  = 0        -- angle X (radians)
obj.ay  = 0        -- angle Y
obj.az  = 3.14     -- angle Z (radians)

obj.visible      = false  -- hide the object (default true)
obj.alwaysRender = true   -- render even when off-screen / outside frustum
obj.alwaysOnTop = true    -- render in the category's overlay sub-pass
obj.alwaysOnTopPriority = 1 -- higher populated layers appear above lower ones (default 0)
```

`alwaysOnTopPriority` only affects objects whose `alwaysOnTop` property is true. Priorities render
in ascending order, with depth cleared between populated layers. Objects at the same priority retain
ordinary depth behavior against each other. The property does not affect render-to-texture captures.

### Normal-map material settings

`mbm.isNormalMapping3DCompiled()` takes no arguments and returns a boolean for
whether the linked engine was built with `USE_NORMAL_MAPPING_3D` (default enabled).
It reports the build capability, not whether the current device/profile, object,
shader or tangent basis can render the effect. There is no runtime setter.
When false, default/reserved 3D lighting uses geometric normals, while 2dw normal
mapping, explicit CPU authoring, asset validation and persistence remain available.
Normal-map material settings and texture assignments can still be read/edited;
they do not enable compiled-out 3D rendering.

Available on renderables using the common animation/material methods:

```lua
local convention, strength = obj:getNormalMapSettings([subset=1], [frame=current])
local ok = obj:setNormalMapSettings("-Y", 2.0, [subset=1], [frame=current])
```

Indices are one-based. Convention is exactly `"+Y"` or `"-Y"`; strength must be
finite, non-negative and representable as a float. Defaults are `"+Y", 1` for valid
subsets without settings. A getter returns `nil` when the asset/subset is missing;
a setter returns `false`. Invalid value types, conventions, strengths and indices
outside the positive uint32 range raise a Lua error without mutation.

These are shared asset properties, like material textures: changing them affects
instances using that cached asset. They neither assign a normal texture nor modify
texture pixels or tangents. Static 3D lighting on OpenGL ES, DirectX 11,
DirectX 9 (vs_3_0/ps_3_0) and Metal consumes these properties when a prepared
tangent basis and normal texture are available and `mbm.isNormalMapping3DCompiled()`
is true. Strength zero disables the detail.
Skinned meshes do not consume the prepared tangent basis. These properties do not
change the existing 2dw equations. See [normal mapping](light.md#material-texture-slots)
for rendering requirements and limitations.

### 6.3 Size & Bounds

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:getSize` | `(considerScale?: bool)` | w, h [, d] | Object dimensions. 3D returns depth too. |
| `obj:getAABB` | `(update?: bool)` | w, h [, d] | Axis-aligned bounding box **size only** — does NOT imply the box is centered at `getPosition()`. Pass `true` to force recalc. |
| `obj:getAABBCenter` | `(update?: bool)` | x, y [, z] | The AABB's **true** geometric center in world space. Equals `getPosition()` when the object's geometry is centered on its own pivot (the common case); differs for anything anchored elsewhere (a mesh pivoted at its base/floor, a character pivoted at its feet, `font` text whose origin is alignment-driven, not centered). Pass `true` to force recalc. |
| `obj:isOnScreen` | `()` | bool | Whether the object is visible within the camera frustum |
| `obj:isLoaded` | `()` | bool | Whether the asset is fully loaded |

### 6.4 Collision

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:collide` | `(other, useAABB?: bool)` or `(x, y, useAABB?: bool)` | bool | AABB collision vs another object, or vs screen point. `useAABB` defaults to `true` (use `getAABB`); pass `false` to compare raw `getWidthHeight` dimensions instead. |
| `obj:isOver` | `(x, y)` | bool | Is screen point (x, y) inside the object's bounding rect |

**`obj:collide(x, y)` on a 3D object performs a ray/AABB test**
(`common-methods-lua.cpp`, `onCheckCollisionBoundingBoxRenderizable`). It casts a
screen-space pick ray (`DEVICE::rayCast`) and intersects the object's world AABB
using `DEVICE::rayIntersectsAABB` (slab method). The optional `useAABB` argument
is accepted in both the screen-point and object forms. See §2 for
`mbm.getPickRay` when testing against a box that is not a renderizable's AABB.

All forms of `obj:collide` use the object's true AABB center
(`obj:getAABBCenter()`, §6.3), including geometry offset from its pivot.
Collision queries do not change the object's position.

### 6.5 Physics

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:getPhysicsColliders` | `()` | table | Read-only collider list. Types: `"cube"`, `"sphere"`, `"triangle"`, `"convex_polyhedron_8"`, and `"convex_polyhedron"`. The variable polyhedron uses `points={{x=...,y=...,z=...},...}`. `obj:getPhysics()` remains a read-only alias. |

`convex_polyhedron` is a 3D shape and requires 4 to 4096 points. Points are local to the
renderizable; optional `x`, `y`, `z` or `center` fields can offset the complete point list.
Collider reads return section-51 data when present; otherwise, supported section-20 shapes are
converted during mesh loading.
Runtime renderables do not expose a collider setter.

### 6.6 Animation & Shaders

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:setAnim` | `(name: string\|index: int)` | — | Play animation by name or index |
| `obj:getAnim` | `(index?: int)` | name, index | Get current (or nth) animation name and index |
| `obj:addAnim` | `(name?, type?, startFrame?, finalFrame?, intervalSeconds?)` | name, index | Define a frame animation; frames and returned index are 1-based. Defaults: generated name, paused type, first frame, first frame, 1 second. A non-positive interval keeps the default. |
| `obj:getTotalAnim` | `()` | int | Number of animations defined |
| `obj:getTotalFrame` | `()` | int | Total frames in current animation |
| `obj:getAnimationFrameRange` | `()` | initialFrame, finalFrame | Absolute 1-based frame interval of the selected animation |
| `obj:getIndexFrame` | `()` | int | Current frame index (1-based) |
| `obj:setIndexFrame` | `(frame: int)` | — | Select an absolute 1-based frame inside the current static animation interval and pause that frame animation. Raises an error outside the interval. Does not pause or seek articulated/skeletal players, nor shader FX. |
| `obj:restartAnim` | `()` | — | Restart animation from frame 1 |
| `obj:isEndedAnim` | `()` | bool | Whether a non-looping frame animation, articulated clip, skeletal base clip, or skeletal layer clip has finished through normal playback. Looping clips never report completion; a pause or isolated seek by itself does not set completion. |
| `obj:onEndAnim` | `(callback)` | — | Call `callback(obj, animationName)` once when a non-looping frame, articulated, skeletal base, or skeletal layer clip ends through normal playback. Looping clips, pause, and an isolated seek do not emit completion. |
| `obj:onEndFx` | `(callback)` | — | Call `callback()` when shader effect ends |
| `obj:setTypeAnim` | `(type: int)` | — | Set animation loop type using `mbm.*` constants |
| `obj:forceEndAnimFx` | `()` | — | Immediately stop the current shader animation effect |
| `obj:setTexture` | `(textureName: string)` | bool | Replace the object's texture at runtime. `textureName` can also be a solid-color shorthand `"#RRGGBB"`/`"#RRGGBBAA"` hex string (alpha-last, e.g. `"#FF0000FF"` for opaque red) instead of a file path — generates a small solid-color texture on the fly |
| `obj:setColor` | `(r, g, b, a?)` | bool | Tint the object (0.0-1.0 per channel, not 0-255). Same underlying binding as `setTexture` (dispatches on argument type: a string sets a texture, numbers set a solid tint) — passing >1 values doesn't error, they just clamp/wrap like any float color channel |
| `obj:getShader` | `()` | table | Get the shader controller. Use the shader methods below; there are no object methods named `setPixelShader` or `setVertexShader`. |
| `obj:setBlend` | `(srcBlend, dstBlend, op?)` | — | Set blend mode using `mbm.*` blend constants |
| `obj:getBlend` | `()` | srcBlend, dstBlend, op | Get current blend mode |

#### Shader controller methods

The table returned by `obj:getShader()` controls the pixel shader (PS), vertex
shader (VS), their variables and the shader animation state. Shader variables
are declared by `mbm.addShader` in `var`, `min` and `max` tables. A variable
has a current value plus a minimum and maximum range; the range is used by the
shader animation controls and by editor widgets.

| Method | Signature | Returns | Description |
|---|---|---|---|
| `shader:load` | `(pixelShaderName?, vertexShaderName?)` | bool | Apply the named shaders. Pass `nil` for a stage to clear that stage and use the default engine shader. |
| `shader:setPS` / `shader:setVS` | `(variableName, value1, value2?, value3?, value4?)` | bool | Change only the current value of a PS/VS variable. The variable must exist in the active shader. |
| `shader:setPSall` / `shader:setVSall` | `(variableName, value1, value2?, value3?, value4?)` | bool | Set the current value, minimum and maximum to the supplied values. Use this when initializing a variable whose complete configuration must be synchronized. |
| `shader:setPSmin` / `shader:setVSmin` | `(variableName, value1, value2?, value3?, value4?)` | bool | Change only the minimum value/range of a PS/VS variable. |
| `shader:setPSmax` / `shader:setVSmax` | `(variableName, value1, value2?, value3?, value4?)` | bool | Change only the maximum value/range of a PS/VS variable. |
| `shader:getPS` / `shader:getVS` | `(variableName)` | value1, value2, value3, value4 | Read the current PS/VS variable values. The number of returned values depends on the variable type. |
| `shader:getPSmin` / `shader:getVSmin` | `(variableName)` | value1, value2, value3, value4 | Read the configured minimum values. |
| `shader:getPSmax` / `shader:getVSmax` | `(variableName)` | value1, value2, value3, value4 | Read the configured maximum values. |
| `shader:getVars` | `()` | pixelVars, vertexVars | Return variable descriptor tables containing `name`, `type`, `value`, `min` and `max`. |
| `shader:getNames` | `()` | pixelName, vertexName | Return the active shader names, or `nil` for a cleared stage. |
| `shader:getCode` | `()` | pixelCode, vertexCode | Return the active shader source strings, or `nil` for a cleared stage. |
| `shader:setPStype` / `shader:setVStype` | `(type)` | bool | Set shader animation type. Accepts a numeric constant or `PAUSED`, `GROWING`, `GROWING_LOOP`, `DECREASING`, `DECREASING_LOOP`, `RECURSIVE` or `RECURSIVE_LOOP`. |
| `shader:getPStype` / `shader:getVStype` | `()` | name, type | Return the animation type name and numeric value. |
| `shader:setPStime` / `shader:setVStime` | `(seconds)` | bool | Set the animation duration for the PS/VS variables. |
| `shader:getPStime` / `shader:getVStime` | `()` | number | Read the PS/VS animation duration. |
| `shader:setBlendOp` | `(operation)` | — | Set `ADD`, `SUBTRACT`, `REVERSE_SUBTRACT`, `MIN` or `MAX`; numeric values 1-5 are also accepted. |
| `shader:getBlendOp` | `()` | string | Read the active blend operation. |
| `shader:getTextureAnimationEffect` / `shader:getTextureStage2` | `()` | string|nil | Read the texture assigned to the shader animation texture stage. |
| `shader:setPreLightShaderCode` | `(source: string|backendTable|nil, vectorCount?: int)` | bool | Set or clear the generated shader's partial pre-light body and configure its float4 parameter array. |
| `shader:setPreLightShaderParameters` | `(vectors: float4[])` | bool | Update all configured float4 parameters without recompiling the shader. |

For example, `setPS` changes only the current value, while `setPSall` keeps
the current value and the editor/animation range in sync:

```lua
local shader = object:getShader()
shader:load('my-effect.ps', nil)
shader:setPSall('uvScale', 1.0, 1.0)
shader:setPS('uvScale', 2.0, 1.0) -- changes only the current value
```

Shader methods raise a Lua error when the requested variable does not exist in
the active shader; successful setters return `true` unless noted otherwise.

The pre-light extension is inserted into the generated pixel shader after diffuse texture sampling
and before the engine's generated lighting or output. It requires texture coordinates and can update
`texColor`, sample the `TextureMask` role, and read `PreLightParameters[index]`. The body must use the
active backend's shader language and must not declare a shader entry point or output. The generated engine shaders must be active;
custom PS/VS shaders cannot be combined with this extension. The renderable must already have a
compiled shader when `setPreLightShaderCode` is called. Replacing or clearing the body recompiles its
current shader variant, preserving its skeletal and morph configuration; changing parameter values
does not recompile.

Pass a string to provide code for the current build's backend only. For portable game scripts, pass
a table with sources keyed by backend: `opengl_es`, `directx9`, `directx11` and `metal`. Include the
key for the backend used by the current build. Pass `nil` and zero (or omit the count) to clear the
extension. `vectorCount`
configures zero to 64 float4 values, subject to the backend's shader resource limits. Each row passed
to `setPreLightShaderParameters` must contain exactly four numbers. Use RGBA for a color, `x` for a
scalar, or `xyz` for a three-component value; the array index in shader code starts at zero.
The controller changes the currently selected animation's FX, in line with the other shader
controller methods; apply the body again after switching to an animation with a separate FX.
`setPreLightShaderCode` returns `false` if compilation fails. `setPreLightShaderParameters` returns
`false` when the number of supplied vectors differs from the configured count; malformed tables raise
a Lua error.

```lua
local shader = character:getShader()
local preLightCode = {
    opengl_es = "texColor *= PreLightParameters[0];",
    directx9 = "texColor *= PreLightParameters[0];",
    directx11 = "texColor *= PreLightParameters[0];",
    metal = "texColor *= PreLightParameters[0];"
}

assert(shader:setPreLightShaderCode(preLightCode, 1))
assert(shader:setPreLightShaderParameters({{0.85, 0.95, 1.0, 1.0}}))
```

The Mesh Morph Transition plugin also owns this pre-light extension while texture-atlas blending
is active on its mesh. Do not set a separate Lua pre-light body on that same active transition mesh.

#### Articulated playback (`mesh` and `sprite`)

These methods are available on loaded `.msh` and `.spt` objects whose asset contains articulated
Parts and clips. Playback state is local to the object instance even when several objects share the
same cached asset. See [Mesh V11 articulated parts and animation](mesh-v11-format.md#6f-section_articulated_parts-and-section_articulated_animation-payloads)
for the persisted asset model, and the [Articulated Animation guide](articulated-animation.md) for
composition, authoring, playback lifecycle, and examples.

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:playArticulatedAnimation` | `(name, priority?, blendDuration?, weight?)` | bool | Start/restart a clip. Defaults: priority `0`, immediate blend, weight `1` |
| `obj:getTotalArticulatedAnimations` | `()` | int | Number of articulated clips in the loaded asset |
| `obj:getArticulatedAnimationName` | `(index: int)` | string or nil | Name of the 1-based articulated clip, or `nil` when out of range |
| `obj:getArticulatedAnimationDuration` | `(name)` | number or nil | Duration in seconds for a named articulated clip |
| `obj:getTotalArticulatedParts` | `()` | int | Number of named rigid articulated parts in the loaded mesh |
| `obj:getArticulatedPartInfo` | `(index: int)` | table or nil | 1-based part metadata: `partId`, `frame`, `subset`, `name`, and `parentPartId` |
| `obj:getArticulatedPartTransform` | `(name, space?)` | table or nil | Evaluated part pose with `position`, `pivotPosition`, quaternion `rotation`, Euler `angle`, `scale`, and `matrix`; `space` is `world` or `model` (default `model`) |
| `obj:getArticulatedPartTransformById` | `(partId, space?)` | table or nil | Evaluated part pose by stable `partId`; use this for assets whose subset names repeat across frames |
| `obj:pauseArticulatedAnimation` | `(name)` | bool | Freeze an active clip and its blend progress |
| `obj:resumeArticulatedAnimation` | `(name)` | bool | Resume a paused active clip |
| `obj:disableArticulatedAnimation` | `(name)` | bool | Remove an active clip from pose composition |
| `obj:seekArticulatedAnimation` | `(name, time)` | bool | Move an active clip's playback position to the specified time, clamped to `0..duration` |
| `obj:getArticulatedAnimationTime` | `(name)` | number or nil | Current time for an active clip, or `nil` when it is inactive/unknown |

#### Canonical skeletal playback (`mesh`, GPU/CPU LBS/DQS profile)

These methods control type-43 skeletal clips on a loaded canonical type-41/42/43 `.msh`. Playback
state and the evaluated GPU palette belong to the individual `mesh` instance even when several
objects share the same cached asset and shader program. The surface supports one base clip plus one
optional transient layer in explicit Absolute or bind-relative Additive mode. Each clip has independent time and authored loop/clamp behavior;
global pause/resume freezes both, while the layer also has an independent pause. Local TRS poses are composed before one final LBS/DQS palette,
and the layer is never serialized into the mesh asset. Choose `"lbs"` (the engine default),
rigid `"dqs"`, or `"auto"` before `load`. Auto resolves once to DQS only when bind and every clip
contain unit scale; otherwise it resolves to LBS. Changing method after load returns `false`, because
the resolved method is part of the compiled default-shader variant. The Absolute layer supports a
linear timed fade and a per-instance non-negative playback-speed multiplier shared by base, layer,
and fade. Per-bone masks, completion callbacks, and Metal are delivered; transition curves/queues
and priorities remain future work. OpenGL ES, DirectX9, DirectX11, and Metal provide the current GPU paths.
The default requested execution policy is `"auto"`, which prefers GPU and resolves once at load to
CPU only when the loaded mesh's
resolved LBS or rigid DQS method cannot fit the GPU path and the CPU path is ready. Execution auto
does not change the LBS/DQS method. Explicit `"gpu"` is mandatory GPU with no fallback, and explicit
`"cpu"` is mandatory CPU. The CPU path supports resolved LBS and rigid DQS through the same
immutable bind-geometry to per-instance dynamic-buffer path. If neither GPU nor CPU can support the
resolved method, the report keeps a GPU resolved path with an unavailable status/reason rather than
changing method. LBS compact normals
reject negative scale, shear, or non-uniform scale; rigid DQS rejects any scale/shear instead of
silently switching to LBS.

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:getTotalSkeletalAnimations` | `()` | int | Number of canonical skeletal clips |
| `obj:getSkeletalAnimationName` | `(index: int)` | string or nil | Name of the 1-based clip |
| `obj:getSkeletalAnimationDuration` | `(index: int)` | number or nil | Duration in seconds of the 1-based clip |
| `obj:getTotalSkeletalWeightProfiles` | `()` | int | Number of available weight profiles, including the 1-based `default` profile |
| `obj:getSkeletalWeightProfileName` | `(index: int)` | string or nil | Name of a 1-based profile; profile 1 is always `default` |
| `obj:setSkeletalWeightProfile` | `(index: int)` | bool | Switch this mesh instance immediately to a 1-based profile; GPU-compatible alternate profiles upload an instance-owned influence buffer on first use and reuse it, while unsupported profiles use the CPU reference path; rejected while morph rendering is active |
| `obj:getSkeletalWeightProfile` | `()` | int | Current 1-based profile index; returns 1 for the default profile |
| `obj:setSkeletalSkinningMethod` | `(method: "auto"|"lbs"|"dqs")` | bool | Select requested policy before `load`; returns `false` after the mesh is loaded |
| `obj:getSkeletalSkinningMethod` | `()` | string | Requested method/policy |
| `obj:getResolvedSkeletalSkinningMethod` | `()` | string | Actual compiled method (`"lbs"` or `"dqs"`), or `"unresolved"` before an Auto mesh is loaded |
| `obj:setSkeletalExecutionPath` | `(path: "gpu"|"cpu"|"auto")` | bool | Select requested execution policy before `load`; default is `"auto"` |
| `obj:getSkeletalExecutionPath` | `()` | string | Requested execution policy: `"gpu"`, `"cpu"`, or `"auto"` |
| `obj:getResolvedSkeletalExecutionPath` | `()` | string | Actual immutable execution path after load: `"gpu"` or `"cpu"` |
| `obj:getSkeletalSkinningReport` | `()` | table | `requestedMethod`, `resolvedMethod`, `resolutionReason`, preparation `status`, required bones, resolved-method maximum bones per draw, legacy `executionPath`, `requestedExecutionPath`, `resolvedExecutionPath`, `executionStatus`, and `executionReason`. Before load, default reports `requestedExecutionPath = "auto"`, provisional `resolvedExecutionPath = "gpu"`, `executionStatus = "not-loaded"`, and `executionReason = "not-loaded"`. After load, `executionPath` is always the actual resolved `"gpu"` or `"cpu"` path |
| `obj:playSkeletalAnimation` | `(name)` | bool | Start or restart one clip at time zero; cancel a pending cross-fade so its target cannot replace this clip later. An ordinary transient layer remains active. |
| `obj:crossFadeSkeletalAnimation` | `(name, duration)` | bool | Linearly transition from the active base pose to `name` starting at target time zero, then promote the target to the sole base clip. Duration must be finite and non-negative; zero is immediate play. A positive transition replaces any ordinary transient layer and uses an unmasked Absolute blend; requesting another cross-fade before promotion returns `false`. |
| `obj:pauseSkeletalAnimation` | `()` | bool | Freeze the active clip and palette |
| `obj:resumeSkeletalAnimation` | `()` | bool | Resume the active clip |
| `obj:stopSkeletalAnimation` | `()` | bool | Stop the active clip and restore bind-pose deformation |
| `obj:seekSkeletalAnimation` | `(time)` | bool | Seek the active clip, clamped to its duration |
| `obj:getSkeletalAnimationTime` | `()` | number or nil | Current time, or `nil` when inactive |
| `obj:setSkeletalAnimationPlaybackSpeed` | `(speed)` | bool | Set a finite non-negative per-instance multiplier shared by base clip, Absolute layer, and fade; `0` freezes temporal progress without changing pause state |
| `obj:getSkeletalAnimationPlaybackSpeed` | `()` | number | Current multiplier; defaults to `1` |
| `obj:playSkeletalAnimationAbsoluteLayer` | `(name, weight)` | bool | Start or replace the transient second clip at time zero with strict Absolute weight `0..1`; requires an active base clip |
| `obj:playSkeletalAnimationAdditiveLayer` | `(name, weight)` | bool | Start or replace the transient second clip in bind-relative Additive local-TRS mode with strict weight `0..1`; requires an active base clip |
| `obj:pauseSkeletalAnimationLayer` | `()` | bool | Freeze only the active layer's clip time and fade while the base may continue |
| `obj:resumeSkeletalAnimationLayer` | `()` | bool | Resume independently paused layer time and fade |
| `obj:isSkeletalAnimationLayerPaused` | `()` | bool | Whether an active layer is independently paused |
| `obj:stopSkeletalAnimationAbsoluteLayer` | `()` | bool | Remove the transient Absolute or Additive layer while preserving the base clip; the method handles both modes |
| `obj:seekSkeletalAnimationAbsoluteLayer` | `(time)` | bool | Seek the active Absolute or Additive layer independently, clamped to its clip duration |
| `obj:setSkeletalAnimationAbsoluteLayerWeight` | `(weight)` | bool | Change the active Absolute or Additive layer's strict weight `0..1` |
| `obj:fadeSkeletalAnimationAbsoluteLayer` | `(targetWeight, duration)` | bool | Linearly animate the active Absolute or Additive layer from its current weight to a strict target `0..1`; duration must be non-negative, pause freezes progress, and reaching zero removes the layer |
| `obj:getSkeletalAnimationAbsoluteLayerWeight` | `()` | number or nil | Current evaluated Absolute or Additive layer weight, or `nil` when no layer is active |
| `obj:getSkeletalAnimationAbsoluteLayerTime` | `()` | number or nil | Current independent Absolute or Additive layer time, or `nil` when no layer is active |
| `obj:setSkeletalAnimationLayerBoneWeight` | `(boneId, weight)` | bool | Set one active layer-mask multiplier using a nonzero hexadecimal stable bone ID and strict weight `0..1`; `1` restores the compatibility default |
| `obj:setSkeletalAnimationLayerBoneWeights` | `(edits)` | bool | Atomically apply a nonempty array of `{boneId=hexString, weight=number}` edits; IDs must be unique and valid and every weight must be in `0..1`, otherwise the complete batch is rejected unchanged |
| `obj:getSkeletalAnimationLayerBoneWeight` | `(boneId)` | number or nil | Get one active layer-mask multiplier; returns `1` for an unmasked valid bone and no value when the layer or identity is invalid |
| `obj:clearSkeletalAnimationLayerMask` | `()` | bool | Atomically restore every active layer-mask multiplier to the all-ones compatibility default |
| `obj:getSkeletalAnimationPose` | `()` | table or nil | Copy the active player's final evaluated global pose as ordered `{boneId, parentIndex, globalMatrix}` records; `parentIndex` is one-based with `0` for a root, and inactive/authoring-palette players return `nil`. If automatic root motion is enabled, this is the neutralized final pose, not the raw motion pose. |
| `obj:getSkeletalBoneTransform` | `(boneName, space?)` | table or nil | Read one named bone from the final evaluated pose in `"model"` (default) or `"world"` space. Returns `{boneId, space, position={x,y,z}, angle={x,y,z}, rotation={x,y,z,w}, scale={x,y,z}, matrix={...16 values...}}`; `angle` is Euler XYZ in radians for `setAngle`, while `rotation` preserves the normalized quaternion. Unknown bones, inactive poses, singular transforms, and sheared transforms return `nil`. If automatic root motion is enabled, this reads the neutralized final pose. |
| `obj:getSkeletalSocketReport` | `()` | table | Returns socket records `{socketId, boneId, name, boneName}`. `socketId` and `boneId` are opaque non-zero hexadecimal strings. An empty array means the mesh has no socket metadata. |
| `obj:getSkeletalSocketTransform` | `(socketName, space?)` | table or nil | Reads a named socket from the final evaluated pose, or from the canonical bind pose when skeletal playback is inactive, and returns the same pose fields as `getSkeletalBoneTransform`, plus `socketId` and `boneId`. |
| `obj:getSkeletalRootMotionDelta` | `(boneName, space?)` | table or nil | Copy the named bone's raw translation delta between the two latest continuous evaluated poses as `{boneId, space, translation={x,y,z}}`. Space is `"model"` by default or `"world"`, where the current mesh rotation/scale is applied. Returns `nil` before the first advancing update and after pause, seek, direct play/stop, authoring-pose installation, or a loop wrap. The query does not consume the delta and continues to report the raw selected-bone delta even when automatic root motion is enabled. |
| `obj:getSkeletalSharingCompatibility` | `(otherMesh)` | table | Read-only preflight for evaluated-pose/palette sharing between two loaded meshes. Returns `{compatible:boolean, reason:string, boneCount:int}` plus mismatch fields such as `boneIndex`, `boneName`, `boneId`, `otherBoneId`, parent IDs/indices, `observedError`, and `tolerance` when applicable. Strict compatibility requires both meshes to have canonical skeletons, equal bone count, exact ordered stable bone IDs and names, equal parent indices and parent IDs, and equivalent local/global bind matrices within the engine's scale-aware skeletal matrix tolerance. Clips, weights, geometry, and `skeletonId` do not need to match. Reason codes are `compatible`, `missing_skeleton`, `bone_count_mismatch`, `bone_identity_mismatch`, `hierarchy_mismatch`, and `bind_transform_mismatch`. |
| `obj:enableSkeletalPoseSharing` | `(sourceMesh)` | bool | Make this loaded mesh a direct follower of another loaded compatible mesh. The follower keeps its own geometry, textures, render transform, and skin weights, but its skeletal draw uses the source mesh's already-evaluated per-instance palette. The call rejects self, unloaded source/follower, incompatible skeletons, follower chains, and converting a source that already has followers into a follower, without changing the existing sharing state. It does not start animation on the source and it does not copy palette data. |
| `obj:disableSkeletalPoseSharing` | `()` | bool | Disable follower pose sharing. Returns `true`; it is valid to call when already disabled. |
| `obj:getSkeletalPoseSharing` | `()` | table | Returns `{enabled:boolean, active:boolean, reason:string, sourceFile:string?}`. `enabled` means a source link exists. `active` means the source is still loaded, still compatible, has the same resolved skinning method, has the same skeletal execution path, and currently has an active evaluated pose/palette. Reasons are `disabled`, `not_loaded`, `source_not_loaded`, `skinning_method_mismatch`, `execution_path_mismatch`, `source_pose_inactive`, `active`, or a compatibility reason if the relationship became invalid. Source or follower reload/release/destruction clears the link to avoid dangling pointers. When enabled but inactive, the follower renders without shared skeletal deformation rather than CPU-deforming vertices. |
| `obj:enableAutomaticSkeletalRootMotion` | `(boneName, applyRotation?)` | bool | Enable per-instance automatic root motion for a loaded mesh and valid canonical bone name. Each continuous advancing update applies that bone's raw translation delta to the mesh position in world space, then neutralizes that bone's local translation in the final evaluated/rendered pose so the motion is not doubled. When `applyRotation` is true, the same continuous update also applies the raw normalized-quaternion rotational delta to the mesh angle and neutralizes the selected bone's local rotation to bind in the final pose. The default/false path is translation-only for compatibility. Discontinuities invalidate history instead of moving or rotating the mesh. |
| `obj:disableAutomaticSkeletalRootMotion` | `()` | bool | Disable automatic root motion and invalidate the root-motion delta history for this instance |
| `obj:getAutomaticSkeletalRootMotionBone` | `()` | table or nil | Return `{name, boneId, applyRotation}` for the currently enabled automatic root-motion bone, or `nil` when disabled |
| `obj:setSkeletalAuthoringPalette` | `(method, palette, time, orderedBoneIds)` | bool, string or nil | Editor bridge: install an evaluated `"lbs"` or `"dqs"` palette as a paused in-memory pose after exact ordered-bone identity validation; failure returns a diagnostic reason |

#### Morph targets and clips (`mesh`)

Morph controls are per mesh instance. Target arrays and authored clips remain immutable in the
cached `.msh` asset; manual weights, the active clip, time, pause state, and playback speed belong
to the individual `mesh` object. Target arguments accept either a 1-based target index or its
unique name. Finite manual weights are clamped to `[0,1]`; a non-finite value returns `false`.
Manual values override the sampled clip value for that target. Clearing one override or calling
`resetMorphWeights` restores the clip/default contribution. Stopping a clip clears its sampled
contribution while retaining manual overrides. Non-looping clips clamp at their duration and stop;
looping clips wrap time. `seekMorphAnimation` clamps to the active clip interval and preserves its
playing/paused state.

Morph deformation precedes skeletal deformation. Select `"dqs"` with
`setSkeletalSkinningMethod` before loading to use rigid DQS with morph targets on the native
OpenGL ES, DirectX 9, DirectX 11, or Metal GPU skeletal path, or on the CPU reference. Indexed
GPU morph deformation is capability-dependent; when unavailable, CPU morph output still feeds the
GPU DQS stage. Existing rigid-transform eligibility rules apply. Mesh Debug requests `"auto"` for
morph previews, so its report resolves to DQS when the bind and all skeletal clips are rigid;
otherwise it reports the LBS fallback and the compatibility reason.

| Method | Signature | Returns | Description |
|---|---|---|---|
| `obj:getTotalMorphTargets` | `()` | int | Number of morph targets; available on runtime mesh and MeshDebug authoring objects |
| `obj:getMorphTargetName` | `(index: int)` | string or nil | Name of the 1-based target |
| `obj:getMorphTargetInfo` | `(index: int)` | table or nil | `{id, name, convention, defaultWeight}`; `id` is a hexadecimal string |
| `obj:getMorphTransitionInfo` | `()` | table or nil | Runtime mesh: read optional section-52 transition metadata; available with `USE_MESH_MORPH_TRANSITION=1` |
| `meshD:getMorphTransitionInfo` | `()` | table or nil | MeshDebug: read section-52 transition metadata; available with `USE_MESH_MORPH_TRANSITION=1` |
| `meshD:setMorphTransitionInfo` | `(info: table)` | bool | MeshDebug: validate and stage section-52 transition metadata; paired mode allows empty carrier/destination paths; available with `USE_MESH_MORPH_TRANSITION=1` |
| `meshD:clearMorphTransitionInfo` | `()` | none | MeshDebug: remove transition metadata from the next save; available with `USE_MESH_MORPH_TRANSITION=1` |
| `meshD:addMorphTarget` | `(name, convention, defaultWeight, positionDeltas, normalDeltas?)` | int | MeshDebug only: append a validated dense target from frame-0 `{x,y,z}` delta arrays and return its 1-based index; normal deltas are optional and become zero deltas when the base mesh has normals; existing morph clip keys gain a zero weight for the new target |
| `meshD:updateMorphTarget` | `(index, name, convention, defaultWeight, positionDeltas, normalDeltas?)` | bool | MeshDebug only: replace one target transactionally after frame-0 topology, finite-value, identity, and normal-delta validation |
| `meshD:removeMorphTarget` | `(index)` | bool | MeshDebug only: remove a target transactionally and remove the corresponding target-order weight from every morph clip; removing the last target is allowed only when no clips remain |
| `obj:setMorphWeight` | `(target: int\|string, weight)` | bool | Set a per-instance manual override, clamped to `[0,1]` |
| `obj:setMorphTextureBlend` | `(targetName: string, targetTexturePath: string)` | bool | Attach a transferred diffuse atlas and blend it using the named target's evaluated weight; available with `USE_MESH_MORPH_TRANSITION=1` |
| `obj:clearMorphTextureBlend` | `()` | bool | Remove the per-instance target atlas; available with `USE_MESH_MORPH_TRANSITION=1` |
| `obj:getMorphWeight` | `(target: int\|string)` | number or nil | Current evaluated target weight |
| `obj:clearMorphWeight` | `(target: int\|string)` | bool | Clear one manual override and restore clip/default contribution |
| `obj:resetMorphWeights` | `()` | bool | Clear all manual overrides; returns `true` when no overrides are already active |
| `obj:getTotalMorphClips` / `meshD:getTotalMorphClips` | `()` | int | Number of authored morph clips on a runtime mesh or MeshDebug candidate |
| `obj:getMorphClipName` / `meshD:getMorphClipName` | `(index: int)` | string or nil | Name of the 1-based morph clip; `nil` for an invalid index |
| `obj:getMorphClipDuration` | `(index: int)` | number or nil | Duration in seconds |
| `meshD:addMorphClip` | `(name, duration, loop, interpolation, keys)` | int or Lua error | MeshDebug only: append a validated clip and return its 1-based index; each key is `{time, weights}` and `weights` follows the mesh target order |
| `meshD:removeMorphClip` | `(index: int)` | bool or Lua error | MeshDebug only: remove a 1-based morph clip |
| `obj:playMorphAnimation` | `(name)` | bool | Start or restart a morph clip at time zero |
| `obj:pauseMorphAnimation` | `()` | bool | Pause the active morph clip |
| `obj:resumeMorphAnimation` | `()` | bool | Resume the active morph clip |
| `obj:stopMorphAnimation` | `()` | bool | Stop the active clip and restore default/manual weights |
| `obj:seekMorphAnimation` | `(time)` | bool | Seek the active clip, clamped to its duration |
| `obj:getMorphAnimationTime` | `()` | number or nil | Current active clip time |
| `obj:setMorphAnimationPlaybackSpeed` | `(speed)` | bool | Set a finite non-negative per-instance playback multiplier |
| `obj:getMorphAnimationPlaybackSpeed` | `()` | number | Current multiplier; defaults to `1` |
| `obj:getMorphAnimationReport` | `()` | table | Target/clip counts, readiness, active clip state, evaluation/upload counters, skin execution path (`cpu` or `gpu-skeletal-composite`), morph execution path (`gpu-indexed-deltas` when the measured GLES2, DirectX 11, DirectX 9, or macOS Metal path is available, otherwise `cpu-reference`), morph capability status, and status. CPU morph with GPU skeletal DQS is a valid fallback combination. |

`setMorphTextureBlend` and `clearMorphTextureBlend` are compiled into the engine only with
`USE_MESH_MORPH_TRANSITION=1`. The setter expects an atlas already transferred into this mesh's UV
space; it does not project or remap UVs at runtime. The target texture is sampled with the mesh UVs
across its subsets, and its blend amount follows that target's current evaluated morph weight. This transient path
requires UVs and the engine's default morph shader. Keep any explicitly loaded `TEXTURE_INFO`
handle alive while the atlas is attached, and call `clearMorphTextureBlend` before releasing that
handle. Meshes without a target atlas retain their existing morph shader path without the extra
diffuse sample. The association is per instance. Section 52 can store the atlas path for a mesh
transition; the runtime coordinator loads it and attaches it with `setMorphTextureBlend`.

#### Runtime mesh morph transitions

The `mesh_morph_transition` API is available only when the build enables both `USE_LUA=1` and
`USE_MESH_MORPH_TRANSITION=1`. It loads two runtime-ready MSH copies: the origin with a forward morph
target and the destination with a reverse morph target. Both retain their own geometry, topology,
UVs, texture, rig, and animations. The editor suggests separate output paths based on the input
names, but an author may explicitly export over the matching input MSH; the editor project
remembers the selected output paths. Each file remains usable as an ordinary standalone mesh
because its directional target defaults to weight zero. Section 52 version 2 marks the files as a
matched pair. Each optional atlas path is resolved relative to the MSH that stores it.

The `mesh_morph_transition` plugin contains the transition coordinator and advances
playing controllers after Lua `onLoop` and before rendering, so the game only needs to call
`play()`. The controller owns the two loaded renderables. Its stable `current` Lua table forwards mesh methods and
properties to the active endpoint and carries the active renderable reference for APIs that accept
mesh objects.

```lua
local mesh_morph = require 'mesh_morph_transition'
local transition, err = mesh_morph.new(
    'assets/rat-transform-origin.msh',
    'assets/rat-transform-destination.msh',
    '3d')
assert(transition, err)

local characterMesh = transition.current -- same stable proxy as getCurrentMesh()
characterMesh:setPos(0, 0, 0) -- transform is kept on both endpoints
transition:setOnComplete(function(destinationMesh, currentProxy, controller)
    -- Transfer the exact destination table if it will outlive the transition controller.
    characterMesh = assert(controller:takeDestination())
    controller:destroy()
    characterMesh:playSkeletalAnimation('idle')
end)
transition:play() -- starts at 0 and uses the MSH pair's defaultDuration
```

`current` resolves to the origin at progress 0, to the directional endpoint during playback, and to
the exact destination at progress 1. Method calls such as `current:playSkeletalAnimation(...)` are
forwarded to whichever mesh is active when the call happens. Transform setters and transform
properties (`x/y/z`, `sx/sy/sz`, `ax/ay/az`) are applied to both endpoints so the switch preserves
placement. `getActiveMesh()` returns the actual active mesh table and its role (`source`, `forward`,
`reverse`, or `destination`) for code that needs the concrete endpoint table. `getCurrentMesh()` and
the `current` field return the stable proxy. Calling `current:destroy()` destroys the transition
controller and both endpoints instead of destroying only the active endpoint.

`play(duration?, animateClips?)` starts or restarts at 0; omitting `duration` uses `defaultDuration`.
`pause()` freezes playback, and `resume()` continues from the current progress. `setOnComplete(fn)`
registers an optional callback called as `fn(destinationMesh, currentProxy, controller)` when playback
reaches 1. `getCompletionError()` reports a callback error without interrupting the game loop.
`pause()` and `resume()` register or remove the controller from the scheduler as needed.

When both clip names are present, paired clip playback is enabled unless `animateClips` is false.
The origin clip reaches `sourceHandoffTime` at the crossover; the destination clip starts at
`destinationStartTime` there and reaches its end at progress 1. The two times are independent, and
both meshes must contain the clips described in section 52 with their respective durations. The
authored handoff/start times cannot exceed those clip durations; otherwise `new()` returns
`nil, errorCode`.

`update(delta)` is available for a controller created with `{autoUpdate = false}`; otherwise it
returns `false, 'transition_uses_engine_auto_update'`. Pass options as the fourth argument:
`mesh_morph.new(originPath, destinationPath, '3d', {autoUpdate = false})`; manual mode calls
`update(delta)` from `onLoop`. `setProgress(progress)` scrubs geometry and pauses skeletal clips
without seeking them; use `seek(progress, animateClips?)` to scrub the corresponding clip pose too.
`getLastError()` returns a scheduler update error, if one occurred. Call `takeDestination()` after
completion to transfer the exact destination out of controller ownership; it remains usable for its
native animations. `destroy()` releases the remaining mesh. If the destination is not taken,
`destroy()` releases both endpoints.

The plugin also accepts a version-1 section-52 descriptor path with
`new(descriptorPath, '3d', options?)`. That descriptor references the source, two carrier meshes,
and destination. The editor exports the two-MSH paired form described above.

```lua
local face = mesh:new("3d")
assert(face:load("character-face.msh"))
for index = 1, face:getTotalMorphTargets() do
    local target = face:getMorphTargetInfo(index)
    print(target.name, target.id, target.defaultWeight)
end
assert(face:setMorphWeight("jawOpen", 0.35))
assert(face:playMorphAnimation("speech"))
face:setMorphAnimationPlaybackSpeed(0.75)
local report = face:getMorphAnimationReport()
print(report.clipName, report.clipTime, report.status)
face:clearMorphWeight("jawOpen")
face:stopMorphAnimation()

-- Authoring/export bridge (mesh-debug objects only):
local meshD = meshDebug:new()
assert(meshD:load("character-face.msh"))
local clipIndex = meshD:addMorphClip("sorrir", 1.0, false, 1, {
    {time = 0.0, weights = {0, 0, 0, 0, 0, 0}},
    {time = 1.0, weights = {0, 0.8, 0, 0, 0, 0}},
})
assert(clipIndex)
assert(meshD:getTotalMorphClips() >= 1)
assert(meshD:getMorphClipName(clipIndex) == "sorrir")
assert(meshD:removeMorphClip(clipIndex))
```

`addMorphClip` validates the complete candidate asset before committing it. It requires at
least two keys, a first key at time `0`, a final key at `duration`, and one finite weight per
morph target. An editor maps named project weights to this target order and replaces an embedded
clip with the same name.

```lua
local character = mesh:new("3d")
assert(character:setSkeletalSkinningMethod("auto"))
assert(character:setSkeletalExecutionPath("auto"))
assert(character:load("character-walk.msh"))
-- Select an alternate profile by its stable name; profile 1 is always "default".
local requestedProfile = "Head_fall"
for profileIndex = 1, character:getTotalSkeletalWeightProfiles() do
    if character:getSkeletalWeightProfileName(profileIndex) == requestedProfile then
        assert(character:setSkeletalWeightProfile(profileIndex))
        break
    end
end
local report = character:getSkeletalSkinningReport()
print(report.requestedMethod, report.resolvedMethod, report.resolutionReason,
      report.requestedExecutionPath, report.resolvedExecutionPath, report.executionReason)
assert(character:playSkeletalAnimation("Walk"))
assert(character:enableAutomaticSkeletalRootMotion("mixamorig:Hips"))
assert(character:crossFadeSkeletalAnimation("Run", 0.25))
assert(character:setSkeletalAnimationPlaybackSpeed(0.5))
assert(character:playSkeletalAnimationAbsoluteLayer("LookAround", 0.35))
-- To use bind-relative deltas instead:
-- assert(character:playSkeletalAnimationAdditiveLayer("LookAround", 0.35))
character:seekSkeletalAnimationAbsoluteLayer(0.2)
character:setSkeletalAnimationAbsoluteLayerWeight(0.5)
character:fadeSkeletalAnimationAbsoluteLayer(1.0, 0.25)
character:pauseSkeletalAnimationLayer()
character:resumeSkeletalAnimationLayer()
character:seekSkeletalAnimation(0.5)
character:pauseSkeletalAnimation()
character:resumeSkeletalAnimation()
character:stopSkeletalAnimationAbsoluteLayer()

-- Read the final hand pose each frame for an attachment such as a sword.
local hand = character:getSkeletalBoneTransform("mixamorig:RightHand", "world")
if hand then
    sword:setPos(hand.position.x, hand.position.y, hand.position.z)
    sword:setAngle(hand.angle.x, hand.angle.y, hand.angle.z)
    -- hand.rotation preserves quaternion XYZW; hand.matrix preserves the complete transform.
end

-- Raw root-motion deltas remain available as a non-consuming query, even when automatic
-- root motion is enabled.
local rootDelta = character:getSkeletalRootMotionDelta("mixamorig:Hips", "world")
if rootDelta then
    print(rootDelta.translation.x, rootDelta.translation.y, rootDelta.translation.z)
end
```

### 6.7 Depth / Ordering

Draw order (depth-sorting) is controlled via the `obj.z` property:

```lua
obj.z = -10   -- push further back (draws earlier, appears behind)
obj.z =  10   -- push forward   (draws later,  appears in front)
```

For 2D world objects in the same layer, higher `z` values render on top. For tile maps, each tile layer is rendered at a specific `z` depth — you can insert 3D or 2D mesh objects between layers by assigning a matching `z` value, enabling correct depth sorting (e.g., a character sprite walking behind trees by placing the character between two tile layers).

### 6.8 Destroy

```lua
obj:destroy()    -- removes from scene, releases Lua callbacks and cancels pending async work
obj = nil        -- drop the script reference; userdata is reclaimed by Lua GC when unreferenced
```
The C++ object is deleted by the render type's `__gc` handler after all Lua references are gone.
Calling `obj:destroy()` does not make later method calls valid; set the Lua variable to `nil` after
destroying it. A pending `loadAsync` callback is discarded when the object is destroyed.

Callback registrations and physics-body associations use weak native references to the renderizable
Lua table. They can call back with the original object while it is alive, but they do not keep an
ordinary Lua-owned object alive after the script drops its last reference. The renderizable
`__gc` path removes its touch registrations and physics associations before deleting the C++
object. Engine-owned `NoGC` handles are the exception: they remain strongly owned by the engine.

---

## 7. Render Types — Type-Specific Methods

### 7.1 sprite

```lua
local s = sprite:new("2dw", x, y, z)
s:load("file.spt")   -- load sprite asset; returns bool
```
All common methods apply. Animation names come from the `.spt` file.

### 7.2 mesh

```lua
local m = mesh:new("3d", x, y, z)
m:load("file.mbm")   -- load mesh; returns bool
```

`mesh:loadAsync` is a background-thread-friendly equivalent of `load`: the file I/O and mesh
parsing happen on a worker thread, and the callback always fires later — from the engine's normal
per-frame update, never inline from the `loadAsync` call itself, not even when the file turns out
to already be cached. Do not assume the mesh is ready on the line right after calling it.
The binding temporarily retains the callback and initiating Lua thread until completion; the mesh
table is observed through a weak registry value. If Lua collects or destroys the mesh while the
load is pending, the callback is discarded and the native completion path ignores the deleted
object safely.
A coroutine may finish and lose its script references while the load is pending;
its stack remains alive through the callback, including extraction/save and GC.

```lua
m:loadAsync("file.mbm", function(self_mesh, success)
    if success then
        self_mesh:setScale(1, 1, 1)
    else
        print("error", "red", "failed to load mesh")
    end
end)
```

### 7.3 texture

```lua
local t = texture:new("2dw", x, y)
t:load("image.png")  -- returns bool
t:setSize(width, height) -- set the displayed quad size
```

### 7.4 font

Font is the only render type created differently — it does not take coordinates in `new`:

```lua
local fnt = font:new("roboto.fnt", height?, spaceW?, spaceH?, savePng?)
-- height     number  optional font height override
-- spaceW     number  optional space character width
-- spaceH     number  optional line height
-- savePng    bool    debug: save generated texture atlas to PNG

local label = fnt:add("Hello World", coordType?, x?, y?, z?)   -- returns a text object
local other = fnt:addText("Alias", coordType?, x?, y?, z?)     -- alias of add
-- coordType  string  "2dw"/"2ds"/"3d" (§2) -- REQUIRED to pass x/y/z at all; see warning below
-- label.x, label.y, label.z, label.visible, label.sx ...  (all common props)
label.text = "new text"       -- update text content

fnt:setSpace(w, h)            -- change spacing
fnt:getSpace()                -- returns w, h
fnt:getHeight()               -- font height in units
fnt:setLetterXDiff(dx)        -- per-letter X offset
fnt:getLetterXDiff(letter)    -- current X offset for one letter
fnt:setLetterYDiff(dy)        -- per-letter Y offset
fnt:getLetterYDiff(letter)    -- current Y offset for one letter
fnt:setSizeLetter(size)
fnt:getSizeLetter()
fnt:getTexture()              -- returns texture name string
fnt:getTotal()                -- count of text objects created from this font
label:getSizeText(text?)      -- measure the child text object
label:setWildCard(character)  -- set a wildcard character on the child text object
```

If the font's animation or shader cannot be prepared, `fnt:add()` returns no value and leaves the
parent font and its previously created text objects valid. Callers that retain the result may test
it for `nil`; a shader compilation failure must not expose a partially initialized text object.

**`fnt:add`'s 2nd argument is a coordinate-type string, not `x`** (`onAddTextFontLua`,
`font-lua.cpp`): the C++ binding reads argument position 3 (the 2nd argument after `text`) via
`getTypeWordRenderizableLua` and only reads positions 4/5/6 as `x`/`y`/`z` if that 3rd Lua argument
is present — `fnt:add("score", -300, 250)` (2 numbers, no coord-type string) does **not** error, but silently drops
both numbers: `getTypeWordRenderizableLua` coerces `-300` to the string `"-300.0"` via Lua's
number-to-string rule, that doesn't match `"2ds"`, so it silently defaults to `is2dw = true` and
the label lands at `2dw` `(0,0)`, not at your intended position. Always pass the coordinate type:
`fnt:add("score", "2ds", -300, 250)`.

**Child text objects returned by `fnt:add()` do not keep their parent `font` alive.**
The font's `__gc` callback (`onDestroyFontLua`, `font-lua.cpp`) deletes the
`FONT_DRAW` and every `TEXT_DRAW` it owns. Retained child references then become
invalid. Keep the font referenced for as long as its text objects are in use,
for example in a top-level local rather than a local scoped to `onInitScene()`.

### 7.5 gif

```lua
local g = gif:new("2dw", x, y)
g:load("anim.gif")   -- returns bool
g:setSize(width, height) -- set the displayed quad size
```

### 7.6 backGround

```lua
local bg = backGround:new("2dw")
bg:load("sky.png")           -- or a mesh file
bg:setFront("overlay.png")   -- 2D foreground layer
bg:setFront3d("fg.mbm")      -- 3D foreground mesh
```

### 7.7 particle

```lua
local p = particle:new("2dw", x, y)
p:load("fire.ptl")       -- load from config file, or configure manually:

p:setMinOffset(x, y, z)   p:getMinOffset()
p:setMaxOffset(x, y, z)   p:getMaxOffset()
p:setMinDirection(x,y,z)  p:getMinDirection()
p:setMaxDirection(x,y,z)  p:getMaxDirection()
p:setMinColor(r,g,b,a)    p:getMinColor()
p:setMaxColor(r,g,b,a)    p:getMaxColor()
p:setMinSize(w, h)        p:getMinSize()
p:setMaxSize(w, h)        p:getMaxSize()
p:setMinSpeed(v)          p:getMinSpeed()
p:setMaxSpeed(v)          p:getMaxSpeed()
p:setMinLifeTime(t)       p:getMinLifeTime()
p:setMaxLifeTime(t)       p:getMaxLifeTime()

p:setTotalParticle(n)     -- pool size
p:getTotalParticle()      -- total created
p:getTotalAlive()         -- currently alive

p:setInvertedColor(bool)  p:getInvertedColor()
p:getTexture()            -- texture name
p:restartAnim()
p:add(x, y, z?)           -- emit a particle at position
p:addAnim(frame)          -- add animation frame
p:getStage(idx)           p:setStage(idx, cfg)
p:addStage(cfg)           p:getTotalStage()
p:getAriseTime()          p:setAriseTime(t)
p:getStageTime()          p:setStageTime(t)
```

### 7.8 shape

```lua
local sh = shape:new("2dw", x, y)  -- or shape:new("3d", x, y, z)

-- Named primitive (flat 2D-style shapes; still usable as flat markers/highlights in 3D):
sh:create("circle", width, height, numTriangles?, dynamic?, nickName?)      -- numTriangles default 18
sh:create("rectangle", width, height, numTriangles?, dynamic?, nickName?)   -- aliases: "quad"/"square"/"rect"
sh:create("triangle", width, height, numTriangles?, dynamic?, nickName?)
sh:create("triangle", {x1,y1, x2,y2, x3,y3}, dynamic?, nickName?)          -- explicit 2D triangle (flat 6-number table, no z)

-- Raw vertex list -- any shape, "x,y" pairs for a 2D shape / "x,y,z" triples for a 3D one:
sh:create(verticesFlat, uvsFlatOrNil, nickName?, modeDraw?, modeCullFace?, modeFrontFace?)

-- Indexed variants (separate vertex/index/uv buffers):
sh:createIndexed(vertices, indices, uvs, nickName?, modeDraw?, modeCullFace?, modeFrontFace?)
sh:createDynamicIndexed(vertices, indices, uvs, nickName?, modeDraw?, modeCullFace?, modeFrontFace?)  -- updatable each frame
sh:onRender(callback)  -- callback(sh) called every frame for dynamic update
```

Named primitives are double-sided in all coordinate modes, including `"3d"`: each front
triangle has a matching triangle with reversed winding, so the shape remains visible from
either side with back-face culling enabled. This includes rectangle aliases and the explicit
six-number triangle form, in both static and dynamic modes. `numTriangles` controls front-side
tessellation; the total index count doubles, while vertex/UV counts and physics stay unchanged.
Dynamic edits therefore move both sides together. Raw vertex/index creation keeps the supplied
geometry and culling behavior.

Indexed shapes use 16-bit vertex indices and therefore support at most 65,535 distinct vertices,
but the triangle index list itself may contain more than 65,535 entries. The Lua binding validates
that complete list with a 32-bit loop counter; large triangle collections do not wrap the validator.

**Pitfall: `nickName` is a shared cache key, not a per-instance label or a "reload guard."** Every
`create*` variant above ultimately resolves its geometry through the engine's mesh manager, keyed
by `nickName` (or an auto-generated name if omitted) — **across every `shape` object in the
process**, not scoped to the one object you called `:create()` on. If you build a shape whose
vertex content actually changes over time (e.g. regenerating geometry from live/draggable input
each time it edits) and reuse the same literal `nickName` on every rebuild, every call after the
very first silently returns that first call's cached mesh — your new vertex data is discarded with
no error, and any other shape that happens to reuse the same name gets that same stale geometry
too. Confirmed directly in `src/render/shape-mesh.cpp` (`SHAPE_MESH::load` calls
`MESH_MANAGER::load(nickName, ...)`, a name-first cache lookup) and reproduced building Scene
Editor 3D's triangle object marker (`editor/scene_editor3d.lua`): reusing one fixed nickname across
every point-drag rebuild made the shape appear completely static, and made every triangle marker
in the scene look identical to whichever one was created first.
- **Safe to share a fixed `nickName`** only when the content is deliberately identical across every
  instance that uses it (e.g. one unit-size cube/sphere/quad, with each instance differentiated
  purely via `:setPos()`/`:setScale()` — the intended, efficient use of this cache). Otherwise give
  each rebuild a unique `nickName`, e.g. an index/counter baked into the string.
  `onCreateTriangleShapeMeshLua`'s own fallback (used whenever `nickName` is omitted for the 2D
  explicit-triangle form above) demonstrates the safe pattern directly: it derives the name FROM
  the actual point values (`"triangle_points:x1:y1:...:dynamic"`), so different content is
  guaranteed to produce a different, non-colliding name.

### 7.9 line

```lua
local ln = line:new("2dw", x, y)
ln:add({x1,y1, x2,y2, x3,y3})   -- add line strip vertices
ln:set({x1,y1, x2,y2}, idx)     -- update a specific segment (table FIRST, then index -- confirmed against line-mesh-lua.cpp)
ln:size()                         -- number of line segments
ln:setColor(r, g, b, a?)         -- line color (0.0-1.0 each channel, not 0-255)
ln:setPhysicsColliders(physicsTable, drawOutline?) -- runtime-only physics silhouette
ln:drawBounding(bool)             -- show bounding box
```

### 7.10 tile

```lua
local tmap = tile:new("2dw")
tmap:load("map.tmx")   -- Tiled TMX format or engine format
-- tile maps have layers accessible via tmap:getLayer(name)
-- use the tiled plugin (require "tiled") for advanced tile operations
```

Each tile layer is rendered at its own `z` depth. To mix sprites/meshes with tile layers (e.g., a character that walks behind foreground trees), assign the character sprite a `z` value between the two layer depths:

```lua
-- assume background layer z = -5, foreground (tree) layer z = 5
character.z = 0   -- renders after background, before trees
```

The core tile object also exposes these operations. The Tiled plugin adds a separate editor API;
these methods operate on the loaded renderable map:

| Method | Purpose |
|---|---|
| `tmap:getProperties()` / `tmap:getObjects()` | Read map properties and object data |
| `tmap:createTileObject(tileId, layer)` | Build a renderable tile object from the map data |
| `tmap:setLayerVisible(layer, visible)` | Enable or hide a layer |
| `tmap:getTypeMap()` / `tmap:getTotalLayer()` | Read map type and layer count |
| `tmap:disableTile(x, y [, layer])` / `tmap:enableTile(x, y [, layer])` | Disable or restore tile rendering |
| `tmap:getPositionsFromBrickID(id [, layer])` / `tmap:getPositionFromTileID(id)` | Resolve tile positions |
| `tmap:getNearPosition(x, y [, layer])` | Find the nearby tile position |
| `tmap:getTileSize()` / `tmap:getMapSize()` | Read tile and map dimensions |
| `tmap:getPhysicsBrick(id)` | Read the physics data for a brick |
| `tmap:setTileID(x, y, brickId, layer)` / `tmap:getTileID(x, y, layer)` | Edit or read a tile ID; the getter returns tile and brick IDs |
| `tmap:getLayerZ(layer)` / `tmap:setLayerZ(layer, z)` | Read or set layer depth |

The renderable tile object returned by `tmap:createTileObject(...)` also has
`tileObject:setBrickID(brickId)`, which changes that object's assigned brick ID.

### 7.11 render2texture

```lua
local rt = render2texture:new(type, x?, y?, z?)
local ok, textureName, textureInfo = rt:create(width, height, hasAlpha?, name?)
```

`type` follows the normal render-object convention: `"2dw"`, `"2ds"`, or `"3d"`. The optional
position defaults to `(0, 0, 0)`. `create` defaults to the current back-buffer dimensions when
width/height are omitted, enables alpha by default, and generates an internal texture name when
`name` is omitted. It returns `success`, the texture name, and a texture-info object; on failure it
returns `false, nil, nil`.

Objects are assigned to the off-screen pass with `rt:add(object)` and removed with
`rt:remove(object)`. `rt:clear()` removes all assigned objects, `rt:release()` releases the target,
and `rt:save(fileName, x?, y?, width?, height?)` writes a rectangular region to PNG. The omitted
region defaults to the complete render target, and the method returns a boolean success value.
`rt:enableFrame(enabled)` controls whether the render-target object's own textured frame is drawn
in the normal scene pass; `false` selects texture-only mode and suppresses that frame draw.

`rt:getCamera(type)` (`type` is `"2d"` or `"3d"`) returns a camera object independent of the main
scene camera (`mbm.getCamera`), with its own `setPos`/`getPos`/`setFocus`/`getFocus`/`setScale`/
`getScale`/`setAngle`/`getAngle`/`setUp`/`getUp`/`move`, plus
`setNear`/`getNear`/`setFar`/`getFar`:

```lua
local camRt = rt:getCamera('3d')
camRt:setPos(0, 100, -300)
camRt:setFocus(0, 0, 0)
camRt:setNear(0.1)   -- 3D: perspective near plane (default 0.1)
camRt:setFar(2000)   -- 3D: perspective far plane, objects beyond this are culled (default 1000)
```

For `rt:getCamera('2d')`, `setNear`/`setFar` instead drive the 2D camera's own orthographic depth
range (default -100/100), independent of the 3D pair above — each camera object always affects
only its own projection.

---

## 8. vec2 / vec3 Objects

```lua
local v2 = vec2:new(x, y)
local v3 = vec3:new(x, y, z)
```

### Properties (read/write)
```lua
v.x   v.y   v.z    -- component access
```

### Methods
```lua
v:set(x, y, z?)    -- set all components
v:get()            -- returns x, y, z

-- Arithmetic (returns new vec):
local r = v + other
local r = v - other
local r = v * scalar
local r = v / scalar

v:length()         -- magnitude
v:normalize()      -- normalize v in place; returns nothing
v:dot(other)       -- dot product
v:cross(other)     -- cross product (vec3 only)
v:lerp(a, b, t)    -- write the linear interpolation of a and b into v
v2:azimuth()       -- angle of v in radians; vec2 only
v2:azimuth(other)  -- angle of v - other in radians; vec2 only
```

---

## 8b. Audio Object

Create audio with `audio:new(file, inMemory?, play?, loop?)`. It returns an audio object or `nil`
when the file cannot be loaded. `inMemory`, `play`, and `loop` default to `false`.

| Method | Signature | Returns | Description |
|---|---|---|---|
| `audio:play` | `(loop?)` | bool | Start or resume playback; `loop` defaults to `false` |
| `audio:pause` | `()` | bool | Pause playback |
| `audio:stop` | `()` | bool | Stop playback |
| `audio:setVolume` | `(volume)` | bool | Set volume |
| `audio:getVolume` | `()` | number | Get volume |
| `audio:setPan` | `(pan)` | bool | Set stereo pan |
| `audio:getPan` | `()` | number | Get stereo pan |
| `audio:setPitch` | `(pitch)` | bool | Set playback pitch |
| `audio:getPitch` | `()` | number | Get playback pitch |
| `audio:isPlaying` | `()` | bool | Whether playback is active |
| `audio:isPaused` | `()` | bool | Whether playback is paused |
| `audio:reset` | `()` | bool | Reset playback state |
| `audio:getLen` | `()` | int | Get the sound duration in milliseconds |
| `audio:setPosition` | `(position: int)` | bool | Seek to a backend position |
| `audio:onEnd` | `(callback)` | — | Register `callback(audio, fileName)`; Lua execution is queued on the scene thread |
| `audio:getName` | `()` | string | Get the loaded file name |
| `audio:setPersistent` | `(persistent: bool)` | — | Keep or release the sound across scene teardown according to manager policy |
| `audio:isPersistent` | `()` | bool | Whether the sound is persistent |
| `audio:destroy` | `()` | — | Immediately release the object; later garbage collection is a no-op |

---

## 9. mbm Constants

Access as `mbm.CONSTANT_NAME`.

### Animation States

| Constant | Description |
|---|---|
| `mbm.PAUSED` | Animation is paused |
| `mbm.GROWING` | Playing forward, stops at end |
| `mbm.GROWING_LOOP` | Playing forward, loops |
| `mbm.DECREASING` | Playing backward, stops at start |
| `mbm.DECREASING_LOOP` | Playing backward, loops |
| `mbm.RECURSIVE` | Ping-pong, stops |
| `mbm.RECURSIVE_LOOP` | Ping-pong, loops |

### Blend Equation Operators

| Constant | Value |
|---|---|
| `mbm.ADD` | 1 |
| `mbm.SUBTRACT` | 2 |
| `mbm.REVERSE_SUBTRACT` | 3 |
| `mbm.MIN` | 4 |
| `mbm.MAX` | 5 |

### Blend Factors

`mbm.DISABLE`, `mbm.ZERO`, `mbm.ONE`,  
`mbm.SRC_COLOR`, `mbm.INV_SRC_COLOR`,  
`mbm.SRC_ALPHA`, `mbm.INV_SRC_ALPHA`,  
`mbm.DEST_ALPHA`, `mbm.INV_DEST_ALPHA`,  
`mbm.DEST_COLOR`, `mbm.INV_DEST_COLOR`

### Stage Constants
`mbm.STAGE_1`, `mbm.STAGE_2`

---

## 10. Plugin: box2d

Box2D 2.4.1 rigid-body physics; build with `-DUSE_LUA=1 -DUSE_BOX2D=1`.
`-DUSE_BOX2D_PARTICLES=ON` adds the ported LiquidFun particle
solver and the fluid API in section 11 to the same backend. The default is OFF;
`USE_ALL=1` defaults it to ON, while respecting an explicit OFF (and cached values).
OFF excludes particle sources and fluid methods. The bindings are in
[`physics-box-2d-lua.cpp`](../plugins/box2d/physics-box-2d-lua.cpp) and
[`physics-box2d-joint-lua.cpp`](../plugins/box2d/physics-box2d-joint-lua.cpp).
The [plugin symbol index](lua-plugin-symbols.md) lists every registered method.

```lua
require "box2d" -- registers the global factory; do not assign require's result to box2d
local world = box2d:new(0, -10)
```

All world and joint calls below use `:`. `body` means the original **loaded
renderizable**, not a separately returned body object. Body creation returns a boolean.
Keep the world alive while using its bodies/joints. Simulation advances automatically
through engine callbacks; `pause()` / `start()` control it. There is no `step()` or
`destroy()` world method; scene/userdata cleanup releases the world.

In signatures, `arg=default` denotes an optional trailing argument, not Lua named-argument
syntax. Omit trailing arguments to use defaults; most numeric options do not accept `nil`.
`none` means no Lua return values.

### 10.1 World configuration

| Call | Returns / behavior |
|---|---|
| `box2d:new(gx=0, gy=-90.8, scale=10, velocityIterations=10, positionIterations=3, multiply=1)` | World table; nonpositive constructor `multiply` becomes 1 |
| `box2d:getVersion()` | Library version string |
| `box2d:supportsParticles()` / `world:supportsParticles()` | Boolean compile-time particle capability; does not create a particle system |
| `world:setGravity(x, y)` / `world:getGravity()` | none / `x, y` |
| `world:setScale(scale)` / `world:getScale()` | none / number |
| `world:setMultiply(value)` / `world:getMultiply()` | none / simulation time multiplier |
| `world:getVelocityIterations()` / `world:getPositionIterations()` | Integer solver iteration counts |
| `world:pause()` / `world:start()` | none |

| `world:attachRigPhysics(meshOrSprite, options?)` | `{rigId=..., colliderCount=...}`; reads `PHYSICS_RIG` from the loaded `.msh` or `.spt` and creates one native Box2D body per enabled supported collider |
| `world:detachRigPhysics(meshOrSprite)` | boolean; destroys the native rig bodies attached to the renderable |
| `world:setRigColliderTransform(meshOrSprite, colliderId, x, y, angle)` | none; moves an externally controlled kinematic rig collider using render coordinates and radians |
| `world:setRigColliderLinearVelocity(meshOrSprite, colliderId, vx, vy)` | none; sets an externally controlled kinematic rig collider velocity in physics units per second |
| `world:setRigColliderFilter(meshOrSprite, colliderId, filter)` | none; replaces the Box2D filter on every fixture belonging to the attached rig collider |
| `world:getRigColliderDebugLines(meshOrSprite, colliderId)` | Table of fixture outlines in render-space coordinates; each fixture is a flat `{x1,y1,...}` point array, and circles use 24 segments |

`attachRigPhysics` resolves bone, articulated-part and socket targets in the plugin's native
update loop. It uses direct XY mapping, applies the mesh position/scale and supported Y-facing/Z
rotation before discarding Z, and updates only pose-authoritative bodies from the pose. A collider
with solver/dynamic authority is left to Box2D after its initial transform. Optional `options`
fields are `density`, `friction`, `restitution`, `facing` (`1` or `-1`), `facingAngleY` (radians),
`rotationZ` (radians), `replaceExisting` (default `true`), and `physicsRig`. `physicsRig` is a
transient version-1 rig table used by editor previews to attach the current in-memory definition;
when omitted, the plugin reads `PHYSICS_RIG` from the loaded mesh. When `facingAngleY` or
`rotationZ` is supplied, those values are explicit projection angles and are applied once; if
omitted, the plugin falls back to the mesh transform. Convex `PHYSICS_RIG` colliders are not
accepted by this first native adapter yet; use the supported cube/rectangle, sphere/circle,
triangle, capsule or cylinder forms. For articulated sprites, the Physics Editor exposes only
rectangle, circle, triangle and capsule; the serialized rectangle and circle use the native
Box2D equivalents. Triangle colliders may contain three explicit local `dimensions.points` in
addition to the legacy width/height dimensions. The attachment is runtime state only and is never
written back to the asset.

For an articulated `.spt`, the native adapter accepts `part` targets and uses the sprite's
evaluated articulated-part pose with direct XY mapping. Skeletal `bone` and `socket` targets
remain mesh capabilities. The attachment is runtime state only and is never written back to the
asset.

`setRigColliderTransform` and `setRigColliderLinearVelocity` locate the attached collider by
the stable `colliderId` stored in `PHYSICS_RIG`. They are intended for colliders with
`authority="external"` and `bodyType="kinematic"`; calling them for `follow_pose` or solver-owned
colliders raises an error. `setRigColliderTransform` receives render-space `x` and `y`, while
`angle` is in radians. Linear velocity uses Box2D physics units per second, matching
`world:setLinearVelocity`. Pose updates do not overwrite externally controlled colliders.
`setRigColliderFilter` accepts `{categoryBits=0x0001, maskBits=0xFFFF, groupIndex=0}` and applies
the filter to all fixtures of that collider, including the three fixtures used by a capsule.
Filters are runtime state and are not saved in `PHYSICS_RIG`.
The Rig Physics authoring UI can rename collider IDs; after renaming, pass the new ID to these
methods and compare contact `colliderId` values against the new ID.

`scale` is render units per physics unit. Body creation and `setTransform`, `testPoint`,
`queryAABB`, and `rayCast` convert render coordinates. Ray hit positions are converted
back to render coordinates. Body position/center/point/vector getters, velocities,
forces, impulses, manifolds, and joint definitions/accessors use raw physics units.
Angles and angular velocities use radians and radians/second.

### 10.2 Bodies

| Call | Returns / behavior |
|---|---|
| `world:addStaticBody(body, density=0, friction=0.3, sx=1, sy=1, isSensor=false)` | boolean |
| `world:addDynamicBody(body, density=1, friction=10, restitution=0.1, sx=1, sy=1, isSensor=false, isBullet=false)` | boolean |
| `world:addKinematicBody(body, density=1, friction=10, restitution=0.1, sx=1, sy=1, isSensor=false)` | boolean |
| `world:addBody(body, info)` | boolean; table form described below |
| `world:destroyBody(body)` | none; queues body removal |
| `world:setTransform(body, x=body.x, y=body.y, angle=body.az)` | none; synchronizes the physics transform using render coordinates |
| `world:getPosition(body)` | `x, y` in physics units |
| `world:getType(body)` | `"static"`, `"kinematic"`, or `"dynamic"` |
| `world:setType(body, type)` | **Binding limitation:** currently reads argument 2 as both body and type and throws for a normal body table. Choose the type at creation. |
| `world:getMass(body)` / `world:setMass(body, mass)` | number / none |
| `world:getInertia(body)` | number |
| `world:setDensity(body, density, resetMass=true)` | none |
| `world:setFriction(body, friction, updateContacts=true)` | none |
| `world:setRestitution(body, restitution, updateContacts=true)` | none |
| `world:getGravityScale(body)` / `world:setGravityScale(body, value)` | number / none |
| `world:setAngularDamping(body, value)` | none |
| `world:setFixedRotation(body, enabled)` / `world:setSleepingAllowed(body, enabled)` | none |
| `world:setBullet(body, enabled)` | none |
| `world:isAwake(body)` / `world:setAwake(body, awake)` | boolean / none |
| `world:isActive(body)` / `world:setActive(body, active)` | boolean / none; setter queues activation/deactivation |
| `world:setEnable(body, enabled)` | none; changes fixture collision mask to `0xFFFF` or `0`, rather than changing body activity |
| `world:setFilter(body, filter)` / `world:setFilter(filter)` | none; one body's fixtures / all bodies |
| `world:isOnTheGround(body, groundCategoryMask=0xFFFF)` | boolean; true when a dynamic body has an enabled, non-sensor contact with a static fixture whose `categoryBits` intersects the mask and whose contact normal has a dot product of at least `0.5` with normalized gravity |
| `world:isTouchingWall(body, wallCategoryMask=0xFFFF)` | `touching, normalX, normalY`; the first matching static contact whose normal has an absolute dot product of at most `0.5` with normalized gravity; normal points from the dynamic body toward the wall, or `0, 0` when false |
| `world:testPoint(body, x, y)` | boolean; point is in render coordinates |

`addBody` requires `info.type`: `"static"`, `"dynamic"`, `"kinematic"`, or
`"character"`. Fields: `density` (default 1), `friction` (0.3 for static, otherwise 10),
`sx=1`, `sy=1`, `isSensor=false`, `restitution=0.1` (nonstatic), `isBullet=false`
(dynamic only). `character` creates a dynamic body with fixed rotation and sleeping
disabled. The table reads `density`, **not** `mass`; use `setMass` separately.
Creation can throw for unloaded objects or objects already owning a body.

A filter is `{categoryBits=0x0001, maskBits=0xFFFF, groupIndex=0}`. Supply the fields
you want to override. `sx` and `sy` scale the collision geometry, not the render object.
`groundCategoryMask` is matched against the `categoryBits` on the contacted static fixture.
It filters existing Box2D contacts, so the body filter's `maskBits` must still allow
collision with the floor category. For example:

```lua
local GROUND = 0x0002
world:setFilter(floor, {categoryBits=GROUND, maskBits=0xFFFF, groupIndex=0})
if world:isOnTheGround(player, GROUND) then
    -- player has a qualifying ground contact
end
```

`groundCategoryMask` must be from `0` to `0xFFFF`. The default mask `0xFFFF` accepts
every nonzero fixture category; a mask of `0` accepts none. If world gravity is zero,
the call returns `false` because it has no ground direction.

`world:isTouchingWall` uses the same category-mask rules and only checks enabled,
non-sensor contacts with static fixtures. It returns the contact normal from the player
toward the wall, so a wall jump can push in the opposite direction. For example:

```lua
local WALL = 0x0004
world:setFilter(wall, {categoryBits=WALL, maskBits=0xFFFF, groupIndex=0})
local touchingWall, normalX, normalY = world:isTouchingWall(player, WALL)
if touchingWall then
    -- Use -normalX and -normalY for an impulse away from the wall.
end
```

The wall test returns `false, 0, 0` when there is no matching wall contact or when
world gravity is zero. The body's `maskBits` must still allow collision with the wall.

### 10.3 Motion and coordinate conversion

| Call | Returns / behavior |
|---|---|
| `world:setLinearVelocity(body, x, y)` / `world:getLinearVelocity(body)` | none / `x, y` |
| `world:setAngularVelocity(body, value)` / `world:getAngularVelocity(body)` | none / number |
| `world:applyForce(body, x, y, worldX?, worldY?)` | none; wakes body; omitting both point coordinates applies at center |
| `world:applyForceToCenter(body, x, y, awake=false)` | none |
| `world:applyTorque(body, torque, awake=true)` | none |
| `world:applyAngularImpulse(body, impulse, awake=true)` | none |
| `world:applyLinearImpulse(body, x, y, worldX?, worldY?)` | none; wakes body; omitting both point coordinates applies at center |
| `world:applyLinearImpulseToCenter(body, x, y)` | none; wakes body |
| `world:getLocalCenter(body)` / `world:getWorldCenter(body)` | `x, y` |
| `world:getLocalPoint(body, worldX, worldY)` | `x, y` |
| `world:getWorldPoint(body, localX, localY)` | `x, y` |
| `world:getWorldVector(body, localX, localY)` | `x, y`; transforms a direction |

### 10.4 Contacts and queries

`world:setContactListener(onBegin, onEnd?, onPreSolve?, onPostSolve?)` returns nothing.
Pass `nil` for callbacks to clear; `world:setContactListener(nil)` clears all four.
Calling it with no arguments raises an error. Callback arguments are:

| Callback | Arguments |
|---|---|
| Begin / end | `bodyA, bodyB, infoA?, infoB?` (no manifold argument) |
| Pre-solve | `bodyA, bodyB, oldManifold, infoA?, infoB?` |
| Post-solve | `bodyA, bodyB, impulse, infoA?, infoB?` |

`infoA` and `infoB` are `nil` for ordinary Box2D bodies. For a body created by
`attachRigPhysics`, the corresponding value is
`{source="rig", rigId=integer, colliderId=string, sensor=boolean}`. This identifies
the collider that produced each side of a contact while `bodyA` and `bodyB` remain
the owning renderizable tables. These optional trailing arguments preserve callbacks
that accept only the existing body and manifold/impulse arguments.

`oldManifold` has `type` (`circles`, `face_a`, `face_b`, or `unknown`), `pointCount`,
`localNormal={x,y}`, `localPoint={x,y}`, and `points`, a 1-based array of two records
`{localPoint={x,y}, normalImpulse=number, tangentImpulse=number}`. Only `pointCount`
entries represent active contacts. `impulse` has `count`, `normalImpulses`, and
`tangentImpulses` (two-element arrays; use `count`).

| Call | Returns / behavior |
|---|---|
| `world:getManifolds(body, touchingOnly=false, enabledOnly=false)` | Array of local manifold tables |
| `world:getWorldManifolds(body)` | Array of `{normal={x,y}, separations={s1,s2}, points={{x,y},{x,y}}}`; includes the contact list without filtering |
| `world:setManifolds(body, manifolds)` | none; requires the full current contact-list length and the local manifold structure above |
| `world:queryAABB(x1, y1, x2, y2, callback)` | none; callback receives `body`, returns `true` to continue or `false` to stop; nonboolean return stops |
| `world:rayCast(x1, y1, x2, y2, callback)` | none; callback receives `body, hitX, hitY, normalX, normalY, fraction`; returns a numeric ray fraction/control value |

Ray callback control: `0` stops, `1` continues the whole ray, a hit fraction clips it,
and `-1` ignores a fixture. A nonnumeric result uses the current hit fraction. Ray
endpoints must differ. Queries operate on fixtures, so a body can be reported more than once.

### 10.5 Joint creation

`world:joint(bodyA, bodyB, definition)` returns a numeric joint registration index
(or 0 on creation failure), **not** a joint table. Use `world:getJoint(body, index=1)`
to retrieve a joint table or `nil`. The current lookup first uses the 1-based index
in the world joint list, without checking body ownership; if out of range, it falls
back to the first joint associated with that body. Use the returned registration index
while the joint list is unchanged; removal can shift indices. `world:destroyJoint(body)`
returns nothing and removes joints associated with the body. Discard joint tables when
their joint/body/world is destroyed.

`definition.name` selects a joint. All definitions accept `collideConnected`.
Vector fields below are tables `{x=number, y=number}` in physics units; angular fields
are radians. Other omitted fields retain the binding/Box2D joint-definition defaults.

| Name | Additional accepted fields |
|---|---|
| `distance` | `anchor1`, `anchor2`, `localAnchorA`, `localAnchorB`, `length`, `frequencyHz`, `dampingRatio` |
| `friction` | `anchor`, `localAnchorA`, `localAnchorB`, `maxForce`, `maxTorque` |
| `gear` | `indexA=1`, `indexB=1` (existing joints on each body), `ratio` |
| `motor` | `correctionFactor`, `linearOffset`, `angularOffset`, `maxForce`, `maxTorque` |
| `mouse` | `target`, `maxForce`, `frequencyHz`, `dampingRatio` |
| `prismatic` | `anchor`, `axis`, `localAnchorA`, `localAnchorB`, `localAxisA`, `enableLimit`, `enableMotor`, `lowerTranslation`, `upperTranslation`, `maxMotorForce`, `motorSpeed`, `referenceAngle` |
| `pulley` | `anchorA`, `anchorB`, `groundAnchorA`, `groundAnchorB`, `localAnchorA`, `localAnchorB`, `lengthA`, `lengthB`, `ratio` |
| `revolute` | `anchor`, `localAnchorA`, `localAnchorB`, `enableLimit`, `enableMotor`, `lowerAngle`, `upperAngle`, `maxMotorTorque`, `motorSpeed`, `referenceAngle` |
| `rope` | `localAnchorA`, `localAnchorB`, `maxLength`; implemented using a distance joint in Box2D 2.4.1 |
| `weld` | `anchor`, `localAnchorA`, `localAnchorB`, `frequencyHz`, `dampingRatio`, `referenceAngle` |
| `wheel` / `line` | `anchor`, `axis`, `localAnchorA`, `localAnchorB`, `localAxisA`, `frequencyHz`, `dampingRatio`, `enableMotor`, `maxMotorTorque`, `motorSpeed` |

### 10.6 Joint methods

Setters below return nothing; scalar getters return a number unless stated otherwise.
Methods are registered on every joint table, but only the listed joint types support
specialized operations. Unsupported operations log a warning; setters do nothing
and getters generally return zero, so zero alone does not prove support.

| Calls on `joint` | Supported types / result |
|---|---|
| `getReactionForce(invDt)` / `getReactionTorque(invDt)` | All; `x, y` / number; argument is inverse timestep |
| `isActive()` / `setActive(active)` | All; boolean / none; setter changes **both bodies'** activity |
| `getAnchorA()` / `getAnchorB()` | All; `x, y` |
| `getMotorSpeed()` / `setMotorSpeed(value)` / `enableMotor(enabled)` | revolute, prismatic, wheel |
| `getMaxMotorTorque()` / `setMaxMotorTorque(value)` | revolute, wheel, motor (motor's maximum torque) |
| `getDamping()` / `setDamping(value)` | distance, wheel, weld; on gear this reads/writes the gear **ratio** |
| `getStiffness()` / `setStiffness(value)` | distance, wheel, weld |
| `getMaxForce()` / `setMaxForce(value)` | mouse, friction, motor, prismatic (maximum motor force) |
| `getLength()` / `setLength(value)` | distance (including the `rope` construction above) |
| `getTarget()` / `setTarget(x, y)` | mouse; getter returns `x, y` |
| `getCorrectionFactor()` / `setCorrectionFactor(value)` | motor |
| `getLinearOffset()` / `setLinearOffset(x, y)` | motor; getter returns `x, y` |
| `getAngularOffset()` / `setAngularOffset(value)` | motor |
| `getLimits()` / `setLimits(lower, upper)` / `enableLimit(enabled)` | revolute, prismatic; getter returns `lower, upper` |

---

## 11. Plugin: box2dLiquidFun

A CMake build with `USE_BOX2D=1` supplies `box2dLiquidFun`
as a forwarding module to Box2D 2.4.1. Enable `USE_LUA=1` and
`USE_BOX2D_PARTICLES=ON` to use fluids. Both `require "box2d"` and
`require "box2dLiquidFun"` work in either order without compiling a second physics
backend. Their `luaopen_lib*` entry points remain available. With particles OFF,
loading the compatibility module raises an error naming the required CMake option.

Construct with
`box2dLiquidFun:new(gx=0, gy=-90.8, scale=10, velocityIterations=10, positionIterations=3, multiply=1)`.
`box2dLiquidFun:getVersion()` returns `2.4.1`; `supportsParticles()` returns true.
Both factories use the same backend but create separate worlds. Bodies, joints and
fluids must remain with their owning world. Fluid destruction checks this ownership.
The world exposes section 10's rigid methods plus `createFluid` and `destroyFluid`.
Sources: [world](../plugins/box2d/physics-box-2d-lua.cpp),
[joints](../plugins/box2d/physics-box2d-joint-lua.cpp),
[fluid creation](../plugins/box2d/physics-box-2d-fluid-create-lua.cpp),
[fluid methods](../plugins/box2d/physics-box-2d-fluid-lua.cpp).

Enable fluids with `USE_LUA=1 USE_BOX2D=1 USE_BOX2D_PARTICLES=ON`.
`USE_BOX2D_LIQUID_FUN=ON` is a configuration error. Direct Visual Studio projects
use `MbmBox2dParticles=0|1` with the unified backend and forwarding DLL.
Embedded loaders call `mbm_open_box2d_compat` directly. See
[Box2D configuration and regression tests](box2d.md).

### 11.1 Joint compatibility

The unified backend retains `getDamping` / `setDamping` and `getStiffness` /
`setStiffness` and adds the legacy `getDampingRatio` / `setDampingRatio` and
`getFrequencyHz` / `setFrequencyHz` methods. The legacy methods convert physical
units for distance, wheel and weld joints: `k = m*(2*pi*f)^2`,
`c = 2*m*ratio*(2*pi*f)`, using reduced inertia for weld joints and reduced mass
otherwise. Zero-frequency joints retain their damping-ratio setting. On gear joints,
the ratio methods operate directly on the gear ratio. Unsupported legacy spring
operations raise Lua errors. These methods are available in both particle profiles.

The compatibility factory preserves legacy defaults (distance/weld: 0 Hz, ratio 0;
wheel: 2 Hz, ratio 0.7). Its soft distance joints use free distance limits, and its
`rope` uses a distance joint with only an upper limit; rope `getLength` / `setLength`
operate on that maximum. The modern factory retains its existing construction
behavior. The compatibility flag selects construction defaults and joint semantics
within the same Box2D 2.4.1 backend; it does not select a second solver.
Joint handles become invalid after their joint, either connected body or world is
released; access raises an error after the queued destruction is processed.

### 11.2 Fluid construction and options

`world:createFluid(shapeOrRenderizable, options?)` returns a fluid table; errors are
raised on failure. A physics table uses the same shape format as `setPhysicsColliders`, e.g.
`{type="rectangle", width=200, height=100, center={x=0,y=0,z=0}}`.
A renderizable supplies its collision geometry. Place the fluid using `options.position`.

```lua
require "box2dLiquidFun"
local world = box2dLiquidFun:new(0, -10)
local fluid = world:createFluid(
    {type="rectangle", width=200, height=100, center={x=0,y=0,z=0}},
    {radius=0.5, damping=0.2, position={x=0,y=100,z=0}, flags="water"}
)
fluid:setDensity(1)
local shader = fluid:getShader()
```

| Option | Default / meaning |
|---|---|
| `texture` | `"#FF00FFAA"`; texture name or solid-color texture |
| `is2dScreen`, `is3d` | false, false |
| `segmented`, `radiusScale` | false, 1; rendering configuration |
| `radius`, `damping` | 0.5 physics units, 0.5 |
| `riseTime` | 0; non-negative finite duration in simulated seconds for the initial emission |
| `fixtureMaskBits` | 65535; integer bitmask of rigid-body categories allowed to collide with this fluid (0 disables all) |
| `lifetime`, `angularVelocity`, `strength`, `stride` | 0, 0, 1, 0 |
| `angle` | Source renderizable's z angle, otherwise 0 |
| `scale` | `{x=1,y=1}` |
| `linearVelocity` | `{x=0,y=0}` |
| `position` | `{x=0,y=0,z=0}` in render coordinates |
| `color` | Optional `{r,g,b,a}`; omitted channels default to 1 |
| `blend` | Optional `disable`, `zero`, `one`, `src_color`, `inv_src_color`, `src_alpha`, `inv_src_alpha`, `dest_alpha`, `inv_dest_alpha`, `dest_color`, `inv_dest_color` |
| `operation` | Optional `ADD`, `SUBTRACT`, `REVERSE_SUBTRACT`, `MIN`, `MAX` |
| `flags` | String or array of strings; defaults to `water` |
| `groupFlags` | String or array of strings; defaults to `solidParticleGroup` |

`particleRadius` and `density` are **not** read from the options table. Use `radius`
and `fluid:setDensity(value)`. Supported particle flag strings (case-sensitive):
`water`, `zombie`, `wall`, `spring`, `elastic`, `viscous`, `powder`, `tensile`,
`colorMixing`, `destructionListener`, `barrier`, `staticPressure`, `reactive`,
`repulsive`, `fixtureContactListener`, `particleContactListener`, `fixtureContactFilter`,
`particleContactFilter`. These select flags, not additional Lua callback registrations.
Group strings: `solidParticleGroup`, `rigidParticleGroup`, `particleGroupCanBeEmpty`,
`particleGroupWillBeDestroyed`, `particleGroupNeedsUpdateDepth`, `particleGroupInternalMask`.
An array of group flags is ORed with the default solid-group flag; a string replaces it.

#### Convex polygon contours

The shared physics-table parser accepts `convexPolygon`:

```lua
local contour = {
    type = "convexPolygon",
    points = {
        {x=-10, y=-5}, {x=10, y=-5},
        {x=6, y=5}, {x=-6, y=5},
    },
}
local fluid = world:createFluid(contour, {
    position = {x=100, y=30, z=0},
    radius = 0.3,
    riseTime = 1,
})
-- Later additions use the same shape format (and remain immediate):
fluid:add(contour, {x=120, y=30})
```

`points` must contain 3 to 64 vertices with finite numeric `x,y`, in clockwise or
counterclockwise perimeter order. Coordinates are local XY render units; place the
fluid with `options.position`, or the transform passed to `fluid:add`. Do not repeat
the first vertex to close the contour. Concavity, self-intersection, repeated points,
collinear edges and near-degenerate contours are rejected (cross-product tolerance
is `1e-7` times the squared coordinate extent). This does not compute a convex hull
from an unordered point cloud. Holes and concave contours are not supported.

The parser normalizes winding and stores a triangle fan in `PHYSICS_COLLIDERS`; no additional
shape record is needed. It is also available to other consumers of the shared parser,
including `line:setPhysicsColliders(contour, true)` (the second argument draws the outline). This is
physics geometry, not a new `shape:create` mode.

`triangleList` is an explicit alias for the legacy `polygon`/`polyline` triplet
interpretation. Supply a multiple of three points, one independent triangle per
triplet. Existing `polygon` and `polyline` names retain that interpretation; they do
**not** become ordered-contour inputs.

LiquidFun fills the union of a physics table's triangles on one sampling grid,
both for immediate creation and `riseTime`. Shared edges and overlapping triangles
do not emit duplicate particles. Separate shapes of different kinds (e.g. an
overlapping circle and triangle) are not unioned.

Regression scene: `src/test-lib/fluid_convex_smoke.lua` covers rectangle equivalence,
shared-edge uniqueness, both windings, a hexagon, legacy aliases, invalid contours,
`fluid:add`, gradual emission and a static body built from a line's physics outline.

#### Gradual initial emission

`createFluid(..., {riseTime=1})` distributes the initial
particles over one second of simulated time. `riseTime=0` (the default) keeps
immediate creation. Negative and non-finite values are rejected.

With a positive duration the returned fluid initially contains zero particles.
The C++ physics update creates proportional integer batches and emits the remainder
on the first update reaching the duration. It samples the same shape/stride as
immediate creation; pending particles are positions in a native queue, not live
particles hidden from rendering. The emission region and transforms are captured
at creation and do not follow a moving source mesh. Linear/angular initial velocity,
particle flags and the fixture mask apply to each new batch. `lifetime` starts
when each particle is born, so expired particles need not all be alive at the end.
An explicit `setMaxParticleCount()` limit still applies to live particles.

World pause, zero simulation delta and `fluid:setPaused(true)` suspend emission;
resuming continues the remaining duration. Destroying the fluid or its world cancels
pending emission. `fluid:add()` remains immediate and does not restart `riseTime`.
The queue is released after completion; no Lua timer or callback is required.

Regression: `src/test-lib/fluid_rise_smoke.lua` checks partial/complete emission,
immediate emission, pauses, invalid durations, early destruction, short lifetimes and
adding particles after a group has expired.

#### Fluid collision filtering

`fixtureMaskBits` in `createFluid` selects which rigid-body
categories the fluid can collide with. It is an integer from 0 to 65535 and defaults
to 65535 (unrestricted, including category zero).
For a restricted mask, a contact is allowed when
`fixture.categoryBits & fixtureMaskBits ~= 0`; zero disables all fluid/body contacts.
The body categories are assigned using `world:setFilter(body, {...})`.

```lua
world:setFilter(rat, {categoryBits=0x0002, maskBits=0xffff, groupIndex=-1})
local fluid = world:createFluid({type='circle', ray=10}, {
    fixtureMaskBits = 0xffff ~ 0x0002, -- ignore rats; default-category ground remains solid
    flags = 'water',
})
```

The engine automatically adds `fixtureContactFilter` to the particle flags when the
mask restricts any category. The same mask applies to later `fluid:add()` emissions.
Filtering runs in native code without Lua callbacks; it changes neither rendering
nor particle/particle interactions. Body `maskBits` and `groupIndex` still govern
body/body collisions, but do not participate in this fluid mask test. The mask is
set at creation; there is no fluid-mask setter. Omitting the option uses the
unrestricted default mask.

Regression scene: `src/test-lib/fluid_filter_smoke.lua` checks the default behavior,
excluded categories, floor collision, a zero mask, later emissions, invalid masks,
and preservation of body/body contacts.

#### 3D fluid rendering

With `is3d=true`, fluids render after the normal non-fluid 3D objects, with depth
**testing enabled and depth writes disabled**. This applies to the main viewport and
`render2texture`; overlay priority layers retain precedence in the viewport. Transparent
quad borders do not write depth, and fluids behind opaque geometry remain occluded.
The C++ two-argument fluid draw overload uses its 2D depth policy; the
steered-particle renderer supplies its 3D flag explicitly.

The default `blend="one"` is additive (`SRC_ALPHA, ONE`). Use
`blend="inv_src_alpha"` for conventional alpha blending (`SRC_ALPHA, ONE_MINUS_SRC_ALPHA`)
on OpenGL/DX9; the option selects the **destination** factor, not the source factor.
Metal selects its existing additive/standard pipeline variants for these two modes.
This is a dedicated fluid pass, not a general transparency sorter: transparent non-fluid
meshes and intersecting fluid groups can still require scene-specific compositing.
Particles inside a fluid group are not sorted by depth.
The simulation remains XY and the renderer uses planar quads, not volumetric spheres.

Regression scenes: `testLib 2 --fluid 3d` exercises the C++ steered-particle path;
`src/test-lib/fluid_depth_smoke.lua` exercises LiquidFun and can capture a pixel-checked
3D foreground/background occlusion case using `MBM_FLUID_CAPTURE=/tmp/fluid.png`.
Repeat with `MBM_FLUID_SHIFT=150` to check origin-independent ordering, or
`MBM_FLUID_MODE=2dw` / `2ds` for legacy-mode smoke checks.

### 11.3 Fluid methods

All calls use `fluid:`. Setters, forces, queries and particle destruction return nothing
unless a result is stated. Particle indices are **1-based**; color group indices are
**0-based**. Particle indices can change as the system removes particles.

| Call | Returns / behavior |
|---|---|
| `add(shapeOrRenderizable, transform)` | Number of added particles; required transform table accepts `x,y,z,sx,sy,sz` |
| `getParticleCount()` / `getMaxParticleCount()` / `setMaxParticleCount(count)` | Integer / integer / none |
| `setPaused(paused)` | Pauses this particle system |
| `getDensity()` / `setDensity(value)` | number / none |
| `getGravityScale()` / `setGravityScale(value)` | number / none |
| `getDamping()` / `setDamping(value)` | number / none |
| `getStaticPressureIterations()` / `setStaticPressureIterations(count)` | integer / none |
| `getRadius()` | Radius in physics units; there is no `setRadius` binding |
| `getParticleLifetime(index)` / `setParticleLifetime(index, seconds)` | number / none; invalid index reads as 0 and writes are ignored |
| `destroyParticle(index)` | Invalid index is ignored |
| `destroyParticlesInShape(shapeOrRenderizable)` | Number destroyed; explicit shape supports `rectangle`/`rect`, `circle`, `triangle` plus `x,y,angle` |
| `setColor(groupIndex, r, g, b, a?)` / `setColor(groupIndex, {r,g,b,a})` | Rendering group color; omitted alpha preserves current alpha |
| `getColor(groupIndex)` | `r, g, b, a` |
| `particleApplyLinearImpulse(index, x, y)` / `particleApplyForce(index, x, y)` | Single particle; also accept an array `{{index=1,x=0,y=1}, ...}` instead of numeric arguments |
| `applyLinearImpulse(first, last, x, y)` / `applyForce(first, last, x, y)` | Range operation; see range limitation below |
| `queryAABB(x1, y1, x2, y2, callback)` | Render-coordinate bounds; callback `(fluid, index)`; `false` stops, `nil` continues |
| `queryShapeAABB(shapeOrRenderizable, callback)` | Shape-bounds query; callback as above; prefer a renderizable (see limitation below) |
| `computeAABB()` | `{lowerBound={x,y}, upperBound={x,y}}` in render coordinates |
| `rayCast(x1, y1, x2, y2, callback)` | Callback `(fluid, index, hitX, hitY, normalX, normalY, fraction)`; numeric result controls ray clipping; nonnumeric uses current fraction |
| `getShader()` | Shader configuration table |

Range limitation: the wrapper subtracts 1 from **both** endpoints, clamps each to
`0..particleCount-1`, then forwards them to LiquidFun's end-exclusive range API. Thus
`applyForce(1, count, x, y)` excludes the last particle. Prefer the per-particle methods
(including their array overload) when targeting every particle. Avoid range calls on
an empty system.

`queryShapeAABB` accepts explicit shape tables. `destroyParticlesInShape`
reads explicit shape fields correctly: rectangle `width,height`, circle `ray`,
triangle `a,b,c` (each `{x,y}`), with optional `x,y,angle`.

`world:destroyFluid(fluid)` returns nothing and releases the fluid through the world.
In the unified plugin, methods on a destroyed fluid or its shader raise a Lua error;
queued destruction also rejects further access. Retaining a fluid table does not keep
its world alive. Fluid and joint handles created in a short-lived Lua coroutine
remain valid after that coroutine is collected; their registry cleanup uses the
main Lua thread. Dropping the Lua fluid table
alone does not explicitly destroy the particle system; the world owns its lifetime.
The fluid table exposes the methods above, not the full common renderizable API.

---

## 12. Plugin: ImGui

The tables below cover common usage; the [complete ImGui method index](lua-plugin-symbols.md#imgui)
includes all registered functions with links to their bindings.

Dear ImGui immediate-mode UI. Load with:
```lua
local tImGui = require "ImGui"
```
**All ImGui calls must happen inside `onLoop(delta)`.** They are immediate-mode — call every frame.

### Common Pitfalls

Lua bindings have their own return shapes, ranges and index conventions.
Check `plugins/imGui/imgui-lua.cpp` rather than assuming that a Dear ImGui C++
signature carries over unchanged.

- **`Checkbox`** returns only the resulting value, not `(changed, value)`: `local v = tImGui.Checkbox(label, value)`. Detect a toggle yourself with `if v ~= value then ... end`.
- **`ColorEdit3` / `ColorEdit4` / `ColorPicker3` / `ColorPicker4`** take AND return a single `{r,g,b,*a}` **table** (0.0-1.0 per channel), never separate r,g,b[,a] numbers in either direction. Passing scalars throws `"Expected table [tRgb]"`. Pass the color table itself, not a field such as `color.r`.
- **`Combo`**'s `currentIdx` argument and returned index are **1-based** (Lua array convention) — the binding does the `-1`/`+1` conversion against ImGui's native 0-based index internally. Passing a 0-based index (e.g. `i-1` from a manual lookup loop) renders the combo with nothing selected.
- **`ListBox` has an asymmetric index contract in the current binding:** pass `currentIdx` as a **1-based** Lua index, but read the returned index as **0-based**. `Combo` is 1-based in both directions. For `ListBox`, use the additionally returned selected item string when possible, or add 1 before indexing a Lua array with the returned index.
- **`GetWindowSize` / `GetWindowPos` / `GetItemRectMin` / `GetItemRectMax` / `GetItemRectSize`** each return a single `{x,y}` table, not two numbers. Use `GetWindowWidth()`/`GetWindowHeight()` if you just need plain numbers.
- **Don't use `IsAnyWindowHovered()`/`IsAnyItemHovered()` to decide whether a click/scroll/drag should reach your game scene instead of the UI.** Use **`GetWantCaptureMouse()`** (and `GetWantCaptureKeyboard()` for keyboard) instead. The input contract has three relevant details:
  1. `IsWindowHovered(ImGuiHoveredFlags_AnyWindow)` (what `IsAnyWindowHovered()` wraps) is designed to be queried about a *specific* window from inside that window's `Begin()`/`End()` block; using it as a global "is the UI in front of the mouse anywhere" check is a repurposing of a per-window API, not its intended use. Dear ImGui's own header comment on `IsWindowHovered` says as much: *"If you are trying to check whether your mouse should be dispatched to Dear ImGui or to your app, you should use the `io.WantCaptureMouse` boolean for that!"*
  2. `WantCaptureMouse`/`WantCaptureKeyboard` additionally account for cases `IsAnyWindowHovered()` misses: an active drag started over a window but now outside its rect, or an open combo/popup list rendered outside its parent window's bounds.
  3. Engine-specific: mini-mbm's own input callbacks (`onTouchDown`, `onTouchMove`, `onTouchZoom`) fire from the platform event-dispatch loop **before** `onLoop()` runs for that frame — see `CORE_MANAGER::onLoop()` in `core-manager-common.cpp`: `plugin->onPrepare()` (which calls `ImGui::NewFrame()`) runs, then queued input events are dispatched to the scene, and only *afterward* does `this->logic()` call `onLoop()`, which is where every `Begin()`/window actually gets drawn this frame. `WantCaptureMouse` is computed by `NewFrame()` itself and is documented as valid to read immediately after it — exactly where these callbacks run. `IsAnyWindowHovered()` has no such guarantee at that point in the frame.

  ```lua
  function onTouchDown(key, x, y)
      if tImGui.GetWantCaptureMouse() then return end  -- click was for the UI, not the scene
      ...
  end
  ```

### Window Management

```lua
local open, clicked = tImGui.Begin(title, closeable?, flags?)
-- Returns: is_window_open (bool), was_close_button_clicked (bool)
tImGui.End()

-- Flags helper:
local f = tImGui.Flags("ImGuiWindowFlags_NoMove", "ImGuiWindowFlags_NoResize")
```

Common `ImGuiWindowFlags_*`:
`NoMove`, `NoResize`, `NoTitleBar`, `NoScrollbar`, `MenuBar`, `NoBringToDisplayOnFocus`, `AlwaysAutoResize`

### Layout

```lua
tImGui.SetNextWindowPos({x=x, y=y}, cond?, {x=pivotX, y=pivotY}?)
tImGui.SetNextWindowSize({x=w, y=h}, cond?)
tImGui.SetNextWindowSizeConstraints({x=minW, y=minH}, {x=maxW, y=maxH})
-- cond is an ImGuiCond_* integer, normally built with tImGui.Flags("ImGuiCond_Once")

tImGui.SameLine(offsetX?, spacing?)
tImGui.Separator()
tImGui.Spacing()
tImGui.NewLine()
-- Columns()/NextColumn() were removed from this binding with ImGui 1.92+.
-- Use BeginTable()/TableNextColumn()/EndTable(); see the Tables section below.
tImGui.PushItemWidth(w)
tImGui.PopItemWidth()
```

### Widgets

```lua
tImGui.Text("label")
tImGui.TextColored({r=r, g=g, b=b, a=a}, "text")    -- channels: 0.0–1.0
tImGui.TextWrapped("long text ...")

local pressed = tImGui.Button("label", {x=w, y=h}?)
local pressed = tImGui.SmallButton("label")
local v = tImGui.Checkbox("label", bool_value)   -- returns only the new/current value, not a separate changed flag
-- detect a toggle yourself: `if v ~= bool_value then ... end`

-- Sliders (return changed:bool, newValue)
local c, v  = tImGui.SliderFloat("label", value, min, max, fmt?)
local c, v  = tImGui.SliderInt("label", value, min, max)
local c, values     = tImGui.SliderFloat2("label", {v1, v2}, min, max) -- values[1], values[2]
local c, v1,v2,v3  = tImGui.SliderFloat3("label", v1, v2, v3, min, max)
local c, v1,v2,v3,v4 = tImGui.SliderFloat4("label", v1, v2, v3, v4, min, max)

-- Drag
local c, v = tImGui.DragFloat("label", value, speed?, min?, max?)
local c, v = tImGui.DragInt("label", value, speed?, min?, max?)

-- Input
local c, s = tImGui.InputText("label", str, flags?)
local c, s = tImGui.InputTextMultiline("label", str, {x=w, y=h}?, flags?)
-- There is no maxLen argument. Each call allocates a buffer from the input string's
-- byte length plus 256 bytes (InputText) or 1024 bytes (InputTextMultiline), including
-- room for the terminating NUL. This is fixed capacity during that call, not unlimited
-- resizing; pass the returned string into the next frame to size the next buffer.
-- Word wrapping is available for editable multiline text:
local c, s = tImGui.InputTextMultiline("label", str, {x=w, y=h},
    tImGui.Flags("ImGuiInputTextFlags_WordWrap"))
-- WordWrap is a Dear ImGui beta feature limited to InputTextMultiline and incompatible
-- with ImGuiInputTextFlags_Password. Cursor movement and selection are not yet well tested;
-- long-word wrapping may be visually suboptimal, and it is slower than a regular text field.
local c, v = tImGui.InputFloat("label", value, step?, stepFast?)
local c, v = tImGui.InputInt("label", value, step?, stepFast?)

-- Color
-- ColorEdit3/4 and ColorPicker3/4 take AND return a single {r,g,b,*a} table (0.0-1.0 per
-- channel), NOT separate r,g,b,[a] numbers in either direction. Passing/expecting scalars
-- here throws "Expected table [tRgb]" (ColorEdit4's crash mode when misused) or silently
-- misreads the result.
local c, tRgb  = tImGui.ColorEdit3("label", {r=1,g=1,b=1})            -- tRgb = {r,g,b}
local c, tRgba = tImGui.ColorEdit4("label", {r=1,g=1,b=1,a=1})        -- tRgba = {r,g,b,a}
local c, tRgb  = tImGui.ColorPicker3("label", {r=1,g=1,b=1})
local c, tRgba = tImGui.ColorPicker4("label", {r=1,g=1,b=1,a=1})

-- Combo / Listbox
-- Combo's currentIdx/returned idx are 1-BASED (Lua convention: pass/read them like a Lua
-- array index, e.g. `tItems[idx]`). The C binding does the -1/+1 conversion to ImGui's
-- native 0-based index internally, so index 0 (or any 0-based value) reads as "no selection"
-- and renders the combo box empty.
local c, idx = tImGui.Combo("label", currentIdx, {"item1","item2",...})   -- idx: 1-based
-- ListBox is asymmetric in the current binding: currentIdx is 1-based, returned idx is
-- 0-based. It also returns the selected item string as a third result.
local c, idx0, item = tImGui.ListBox("label", currentIdx1, {"item1","item2",...}, h?)

-- Tree / collapsing
local open = tImGui.TreeNode("label")
tImGui.TreePop()
local open = tImGui.CollapsingHeader("label", flags?)
```

### Menus

```lua
if tImGui.BeginMenuBar() then
    if tImGui.BeginMenu("File") then
        local pressed, checked = tImGui.MenuItem("Open", "Ctrl+O", false)
        tImGui.EndMenu()
    end
    tImGui.EndMenuBar()
end
```

### Popups & Modals

```lua
tImGui.OpenPopup("myPopup")
if tImGui.BeginPopup("myPopup") then
    -- contents
    tImGui.EndPopup()
end

tImGui.OpenPopup("myModal")
local open, closed = tImGui.BeginPopupModal("myModal", true)
if open then
    tImGui.EndPopup()
end
```

### Tables

```lua
if tImGui.BeginTable("id", numCols, flags?) then
    tImGui.TableSetupColumn("Col1")
    tImGui.TableSetupColumn("Col2")
    tImGui.TableHeadersRow()
    for _, row in ipairs(data) do
        tImGui.TableNextRow()
        tImGui.TableSetColumnIndex(0)
        tImGui.Text(row.name)
        tImGui.TableSetColumnIndex(1)
        tImGui.Text(row.value)
    end
    tImGui.EndTable()
end
```

### Image

```lua
tImGui.Image(textureName, {x=w, y=h}?, {x=u0, y=v0}?, {x=u1, y=v1}?, bgColor?, tintColor?, flipV?)
local pressed = tImGui.ImageButton("id", textureName, {x=w, y=h}?, {x=u0, y=v0}?, {x=u1, y=v1}?, bgColor?, tintColor?, flipV?)
```

### Cached geometry overlays

```lua
-- Call during onLoop, while an ImGui frame is active.
local batch = tImGui.CreateGeometryBatch(function()
    tImGui.AddLine({x=10,y=20}, {x=100,y=20}, {r=0,g=1,b=0,a=1}, 2)
    tImGui.AddCircleFilled({x=10,y=20}, 4, {r=1,g=1,b=1,a=1}, 12)
end)
-- Subsequent frames: append cached indexed geometry to the current draw list.
tImGui.AddGeometryBatch(batch)
```

`CreateGeometryBatch(callback)` runs the callback once and returns an opaque Lua
userdata holding CPU-side tessellated geometry. Use only untextured `Add*` drawing
primitives in the callback; no widgets, text, images, clip changes, or nested
batch creation. Callback errors propagate after restoring the drawing target.
`AddGeometryBatch(batch)` uses the current draw-list clipping and the current
atlas white pixel, without rerunning the callback or tessellating shapes.
Recreate the batch when positions, sizes, colors, or geometry change. Coordinates
are absolute window pixels. Lua GC releases the batch; it owns no GPU resources.
Large batches are split at draw-command vertex offsets while retaining 16-bit
indices. The OpenGL ES backend honors these offsets by rebasing vertex attributes;
desktop OpenGL, DirectX and Metal also support draw-command vertex offsets.
Custom backends must provide equivalent support for large batches.

For direct draw-list labels, `AddText` accepts an optional font size after the optional end pointer:

```lua
tImGui.AddText({x=10,y=20}, {r=1,g=1,b=1,a=1}, "label", nil, 18)
```

When the font size is omitted or zero, the default ImGui font size is used.

### Utility

```lua
tImGui.IsItemHovered()       -- was last item hovered?
tImGui.IsItemClicked(btn?)   -- was last item clicked?
tImGui.IsItemActive()
tImGui.GetItemRectMin()      -- returns a single {x,y} table (top-left of last item), NOT two values
tImGui.GetItemRectMax()      -- returns a single {x,y} table (bottom-right), NOT two values
tImGui.GetItemRectSize()     -- returns a single {x,y} table, NOT two values
tImGui.SetTooltip("text")    -- tooltip on hover
tImGui.PushID("id")          tImGui.PopID()
tImGui.GetWindowSize()       -- returns a single {x,y} table, NOT two values (use GetWindowWidth()/GetWindowHeight() for plain numbers)
tImGui.GetWindowPos()        -- returns a single {x,y} table, NOT two values
tImGui.GetWindowWidth()      -- returns a single number
tImGui.GetWindowHeight()     -- returns a single number
tImGui.SetScrollHereY(0.5)   -- scroll to position

tImGui.GetWantCaptureMouse()      -- true if the UI wants this frame's mouse input (see Common Pitfalls above)
tImGui.GetWantCaptureKeyboard()   -- true if the UI wants this frame's keyboard input
tImGui.CaptureMouseFromApp(bool?)     -- manually override WantCaptureMouse for next frame (default true)
tImGui.CaptureKeyboardFromApp(bool?) -- manually override WantCaptureKeyboard for next frame (default true)
```

---

## 13. Plugin: lsqlite3

The [complete SQLite method index](lua-plugin-symbols.md#sqlite) covers module, database,
statement, callback-context, and backup methods, including aliases and conditional APIs.

SQLite3 Lua bindings. Load with:
```lua
sqlite3 = require "lsqlite3"
```

```lua
local db = sqlite3.open(":memory:")     -- in-memory DB
local db = sqlite3.open("game.db")      -- file-based DB

db:execute("CREATE TABLE scores (name TEXT, score INTEGER)")
db:execute("INSERT INTO scores VALUES ('Alice', 1000)")

for row in db:nrows("SELECT * FROM scores ORDER BY score DESC") do
    print(row.name, row.score)
end

local stmt = db:prepare("SELECT * FROM scores WHERE name = ?")
stmt:bind(1, "Alice")
for row in stmt:nrows() do print(row.score) end
stmt:finalize()

db:close()
```

---

## 13b. Plugin: bullet3d

Optional Bullet 2.84 physics: `-DUSE_BULLET3D=1` (not enabled by `USE_ALL`).
`require "bullet3d"` registers the global factory. Construct with
`bullet3d:new(gx=0, gy=-90.8, gz=0, scale=0.2, maxSubSteps=10, fixedTimeStep=1/60)`.
The world advances through the engine; the methods below use `world:` and `body`
is a loaded renderizable. Omitted trailing numeric arguments use the defaults shown.
Source: [Bullet bindings](../plugins/bullet3d/physics-bullet-3d-lua.cpp).

| Call | Returns / behavior |
|---|---|
| `getGravity()` / `setGravity(x,y,z)` | `x,y,z` / none |
| `addStaticBody(body, friction=0.3, sx=1, sy=1, sz=1)` | boolean |
| `addDynamicBody(body, mass=1, friction=0.3, sx=1, sy=1, sz=1)` | boolean |
| `addKinematicBody(body, mass=1, friction=0.3, sx=1, sy=1, sz=1)` | boolean |
| `addDynamicCharacterBody(body, mass=1, friction=0.3, sx=1, sy=1, sz=1)` | boolean |
| `applyForce(body,x,y,z)` / `applyTorque(body,x,y,z)` / `applyImpulse(body,x,y,z)` | none |
| `setLinearVelocity(body,x,y,z)` | none |
| `setFriction(body,value)` / `setRestituition(body,value)` | none; **`Restituition` is the registered spelling** |
| `setMass(body,mass,x,y,z)` | none; includes inertia vector components |
| `interfere(body,x?,y?,z?,ax?,ay?,az?)` | none; omitted coordinates/angles come from the renderizable |
| `setAwake(body,awake)` / `isAwake(body)` / `isOnTheGround(body)` | none / boolean / boolean |
| `setContactListener(beginName?,keepName?,endName?)` | none; names of global Lua functions, not function values; each receives `bodyA,bodyB` |
| `rayCast(x,y,z,endX,endY,endZ)` | `nil` on miss, otherwise `body,x,y,z,endX,endY,endZ` |

The ray binding currently returns the input endpoints alongside the body, **not** the
computed hit point and normal. Passing `nil` contact names leaves existing callbacks
unchanged. Box2D-only methods such as `joint`, `pause`, `destroyBody`, and `queryAABB`
are commented out in the Bullet registration table and are not callable Lua APIs.

---

## 13c. Plugin: tilemap (Tiled editor)

Build with `-DUSE_TILEMAP=1` (included in `USE_ALL`). This is the map **authoring**
plugin, distinct from the core `tile:new(...)` render type in section 7.10.

```lua
local mapEditor = require "tilemap" -- returns an editor instance; also registers TileEditor
-- Additional instances: local other = TileEditor:new()
local version = mapEditor:version()
```

Methods use `:`. `mapEditor:load(filename)` and `mapEditor:save(filename)` read/write
engine binary maps and return booleans. The editor operates in 2D world coordinates.
Its [complete method index](lua-plugin-symbols.md#tilemap-editor) links to each binding,
including APIs for:

- Map dimensions, tile dimensions, background color/texture, map properties, map type,
  render direction, and render limits.
- Layer creation, update, deletion, ordering, movement, properties, and shaders.
- Tileset creation, dimensions, names, and existence checks.
- Brick lookup, editing, expansion, collision geometry, properties, selection,
  rotation, flipping, and duplication.
- Map objects and history (`addHistoric`, `unDo`, `redDo`, `clearHistory` — preserve spelling).
- Preview/render mode, scale, persistence, and version.

Property setters accept records `{name=string,value=number|boolean|string}`;
property getters build arrays of `{name,value,type}` records. The exact setter prefix
and extra layer/brick index arguments vary by target. Consult the linked binding for
those signatures; the method inventory does not imply the signatures are interchangeable.
The commented-out `isLoaded` entry is not exported.

---

## 13d. Plugin: steam

Optional Steamworks plugin: `-DUSE_STEAM=1` and
`-DSTEAMWORKS_SDK_PATH=/path/to/steamworks_sdk`; not enabled by `USE_ALL`.
`local steam = require "steam"` returns an automatically subscribed module. All calls
use **`.`**, with no `self` argument. Source:
[Steam bindings](../plugins/steam/steam-class-lua.cpp).

Check `steam.isReady()` before other calls. Except `isReady`, every method returns
`nil` immediately when the integration is not ready; asynchronous requests then do
not schedule their callback. The normal ready-state contracts are:

| Call | Returns / callback |
|---|---|
| `steam.isReady()` | boolean |
| `steam.getPlayerName()` / `steam.getCurrentLanguage()` | string |
| `steam.getAppId()` | integer |
| `steam.setAchievement(id)` / `steam.clearAchievement(id)` | boolean; also store stats |
| `steam.isAchievementAchieved(id)` | boolean |
| `steam.setStatInt(name,value)` / `steam.setStatFloat(name,value)` | boolean |
| `steam.getStatInt(name)` / `steam.getStatFloat(name)` | integer / number |
| `steam.storeStats()` | boolean; flush pending stat changes |
| `steam.findLeaderboard(name,callback)` | none; callback `(handle)` with integer handle or `nil` |
| `steam.uploadScore(handle,score,callback?)` | none; keeps best score; callback `(success)` |
| `steam.downloadScores(handle,dataType,startRank,endRank,callback)` | none; callback `(entries)` or `nil`; entries are `{rank,score,name}` records |
| `steam.cloudWrite(filename,data)` | boolean; data can be a binary Lua string |
| `steam.cloudRead(filename)` | string or `nil` |
| `steam.cloudDelete(filename)` / `steam.cloudFileExists(filename)` | boolean |
| `steam.isCloudEnabled()` | boolean; both account and app must enable cloud saves |
| `steam.activateOverlay(dialog)` / `steam.activateOverlayURL(url)` | none |
| `steam.showStore(appId)` | none |
| `steam.isDlcInstalled(appId)` | boolean |

`downloadScores` recognizes `"friends"` and `"around_user"`; `"global"` and other
strings use the global request mode. Overlay dialog examples include `"achievements"`,
`"friends"`, `"community"`, `"stats"`, `"leaderboards"`, and `"officialgamegroup"`.
Leaderboard callbacks are processed by the plugin's engine lifecycle; no manual Lua
`runCallbacks` function is exported.

---

## 13e. Plugin: interaction_animation

The `interaction_animation` plugin is built whenever `USE_LUA=1`.
On Android, iOS and macOS App Store builds it is linked into the executable and
resolved by the engine's embedded `require` loader.
It consumes the definition exported by the [Interaction Animation Editor](interaction-animation-editor.md)
and operates on bound `mesh` objects. It does not load mesh files; the game owns the
mesh instances and supplies them in `actors`.
An optional `alias_animation` map on an exported actor is game-side metadata;
the plugin ignores it and plays the concrete clip names in `clipKey`.

The runtime accepts definition versions 16, 17, 18, 19 and 20. Version 17 adds
an optional `cameraRig` and `action = "camera"` events; version 18 adds the
optional `restoreOnFinish` field to camera effect events; version 19 adds
`action = "finish"` events; version 20 adds the optional
`action = "initial_distance"` event. It must be unique, run on `main` at time
0, reference two distinct defined actors, and satisfy
`0 <= minDistance <= maxDistance`. At start or restart, the plugin checks the
actors' straight-line 3D distance before starting the interaction. If it is
outside the inclusive range, `onEvent` receives the failed condition and
`onFinish` runs immediately without `onStart`. See the
[interaction definition reference](interaction-animation.md) for the event
fields and callback details. The `restoreOnFinish` field defaults to `true`
for older definitions and when omitted. Version 16 remains supported for
definitions without camera data. The camera rig is not a mesh actor and does not
need an `actors` binding. At `runtime.start`, the plugin captures the live main
3D camera as the automatic `initial` snapshot. Camera transforms support
actor-relative position and focus offsets, optional field of view, `capture`,
`restore`, and the `shake`, `orbit360` and `spin360` effects. A camera-enabled
interaction exclusively owns the main camera until it stops or its timeline
finishes. A second interaction that requests ownership raises a Lua error.
`stop()` and `restart()` restore the captured initial state while the instance
owns the camera; natural timeline completion or a `finish` event releases
ownership and retains the last pose. Camera effects restore their underlying pose when they finish by
default; set `restoreOnFinish = false` to hold the effect's terminal pose until
a later camera transform or restore starts. See the [camera event
reference](interaction-animation-editor.md#camera) for event fields and examples.

```lua
local definition = require "chomp_eat-interaction"
local runtime = require "interaction_animation"

local instance = runtime.start {
    definition = definition,
    conditions = { defended = false },
    actors = {
        actor1 = machine,
        actor2 = rat,
    },
    callbacks = {
        onStart = function(instance) end,
        onEvent = function(instance, event, index) end,
        onFinish = function(instance)
            local flow = instance:getFlow()
        end,
    },
}

-- The engine advances the instance automatically through its plugin loop.
```

`runtime.start(config)` returns an interaction instance. Actor keys can use the
internal slot name (`actor1`) or its underscore alias (`actor_1`). Every actor
defined in the interaction must have a bound 3D `mesh` object.
If an exported actor contains `weightProfile`, the plugin resolves that stable
profile name on the bound mesh before starting its base clip; missing profile
names are rejected so an interaction cannot silently use the wrong deformation.

| Call | Returns / behavior |
|---|---|
| `runtime.start(config)` | interaction instance; captures each mesh's current transform and starts the base clips |
| `instance:restart()` | the instance; restores captured transforms, clears sampled condition decisions, rearms events and starts again |
| `instance:stop()` | the instance; stops active clips, restores captured transforms and finishes |
| `instance:setCondition(name, value)` | the instance; stores an instance-local boolean for a future conditional event |
| `instance:getCondition(name)` | boolean; returns `false` when the condition was not supplied |
| `instance:isFinished()` | boolean; true after a `finish` event, global duration or `stop()` |
| `instance:getFlow()` | string; active timeline path joined with `:`, e.g. `main:attack_false:counter_attack_2_true` |

After `runtime.start(config)`, the C++ runtime plugin registers the instance and
advances it once per engine frame. The game must not call an update method for
the interaction. Callbacks are optional. `onEvent(instance,event,index)` is
called when an event is reached; `event` is a table containing the exported event fields plus `timeline`
and the active `branchPath` array. Conditional events also provide `condition`,
`conditionValue` and `selectedTimeline`. `index` is one-based. The runtime calls
callbacks only at lifecycle or event boundaries, not
for every internal interpolation step. A `finish` event first reaches
`onEvent`, then calls `onFinish` and stops the interaction at that event's time.
If the active path has no `finish` event, the global duration remains the
completion point. The runtime also validates bound mesh
lifetime before each update; if an actor is destroyed, that instance stops
safely without accessing the destroyed object. While an instance is active, it
retains Lua references to its bound actor tables so the actor meshes remain
alive. Stop and discard the instance before destroying an actor:

```lua
instance:stop()
instance = nil
collectgarbage("collect") -- only when immediate release is required
mesh:destroy()
```

If an actor is destroyed unexpectedly, the runtime stops the instance as a
fallback; the game is still responsible for releasing the instance. Do not call
`instance:stop()` after destroying an actor because `stop()` restores captured
transforms.

---

## 13f. Plugin: attachments

Enable with `-DUSE_ATTACHMENTS=1` (also enabled by `USE_ALL=1`) and load with
`local attachments = require "attachments"`. This plugin is independent from
`interaction_animation`.

`attachments.attach(spec)` supports root transforms, evaluated skeletal-bone sources, named
skeletal sockets, named articulated-part sources, and static frame animation sources. The specification requires `source` and `target` renderizable objects and accepts
`id`, `sourceType` (`"root"`, `"bone"`, `"socket"`, `"articulated_part"`, or `"frame"`), `sourceBone`, `sourceSocket`, `sourcePart`, `sourceAnimation`, or `frameOffsets` when using
the corresponding source, `inherit`, `offset`, `aimPoint`, `aimLimits`, `spring`, and `blend`. Position,
rotation, and scale inheritance are independent. Angles and offset rotation use radians. The
offset is in the selected source's local space, and source scale affects offset position when
scale inheritance is enabled. The optional `targetPivot` is a point in the target mesh's local
space; the target origin is moved so this point remains at the attachment position. Its zero value
preserves the usual target-origin behavior. `offset.rotationMatrix` may contain the authoritative
3x3 source-local rotation captured by the editor or `relation:captureOffset()`; when omitted, the
runtime derives it from `offset.rotation` for backward compatibility. The runtime composes this
source-local rotation before the evaluated source frame, following the engine's row-vector matrix
convention. Bone sources require a mesh
with an active evaluated skeletal pose. Socket sources require optional MSH V11 section 47; a
socket query also resolves to the canonical bind pose while playback is inactive. Articulated-part
sources require a named part in the MSH articulated-parts section; their anchor is the evaluated
part pivot and their orientation/scale come from the part transform. Frame sources require a mesh
whose current generic animation name matches `sourceAnimation`; `frameOffsets[frame]` overrides
the base offset for that absolute frame and missing entries use the base offset. `aimAtSource = true`
requires rotation inheritance and makes the target's local +Z axis point toward the current source
aim point, using world Y as the up reference. `aimPoint` is expressed in source-local coordinates;
its zero value aims at the source origin. The optional `aimLimits` table enables angular limits
for this constraint: `yawMin`, `yawMax`, `pitchMin`, and `pitchMax` are radians relative to the
attachment frame. `reference = "dynamic"` follows the current source frame; `reference =
"captured"` uses the persisted frame captured by the editor. Its `enabled` field must be true
together with `aimAtSource = true`; when it is false, the existing unrestricted look-at behavior is
preserved. The optional `spring` table smooths inherited position and rotation. It is disabled by
default; `stiffness` and `damping` are non-negative engine-time coefficients, and `position` and
`rotation` select which inherited components are smoothed. The optional `blend` table is disabled
by default. Its `weight` is clamped to the range 0..1; zero keeps the target's current pose and one
applies the full constraint. Position, rotation, and scale can be blended independently, with
shortest-path interpolation for rotation.
`influenceEnabled = false` suspends target writes without detaching the relation. The returned
attachment exposes `getBlend()`, `setBlend(blend)`, `setInfluenceEnabled(enabled)`, and
`isInfluenceEnabled()` for runtime transitions. `setBlend()` accepts a partial table and preserves
omitted settings.
Optional `states` entries can group these settings under names such as `equipped` and `released`;
`initialState` selects the starting profile and `setState(name)` switches profiles atomically.

```lua
local relation, err = attachments.attach {
    source = character,
    target = hat,
    sourceType = "socket",
    sourceSocket = "RightHandGrip",
    inherit = {position = true, rotation = true, scale = false},
    aimAtSource = false,
    aimPoint = {x = 0, y = 0, z = 0},
    influenceEnabled = true,
    initialState = "equipped",
    states = {
        equipped = {influenceEnabled = true, blend = {enabled = true, weight = 1}},
        released = {influenceEnabled = false},
    },
    aimLimits = {
        enabled = false,
        reference = "dynamic", -- or "captured"
        yawMin = -math.pi, yawMax = math.pi,
        pitchMin = -math.pi / 2, pitchMax = math.pi / 2,
    },
    spring = {
        enabled = false,
        position = true, rotation = true,
        stiffness = 120, damping = 24,
    },
    blend = {
        enabled = false,
        position = true, rotation = true, scale = true,
        weight = 1,
    },
    offset = {
        position = {x = 0, y = 1.8, z = 0},
        rotation = {x = 0, y = 0, z = 0},
        scale = {x = 1, y = 1, z = 1},
    },
    targetPivot = {x = 0, y = -2, z = 0},
}
assert(relation, err)
```

A successful `attachments.attach(spec)` returns one runtime relation handle;
`spec` is input data and is not the handle. Retain the returned value for calls
such as `relation:captureOffset()` and `relation:detach()`. On failure, the
function returns `nil, errorMessage`. A module exported by the Attachments
Editor wraps this API and returns an array of relation handles, one per target.

```lua
relation:captureOffset()
local offset = relation:getOffset()
local effectivePose = relation:getEffectivePose()
relation:setOffset(offset)
relation:setInherit({position = true, rotation = false, scale = true})
relation:detach() -- preserves the current target pose by default
-- relation:detach({preserveWorldPose = false}) restores the pre-attach pose
```

The call returns `nil, errorMessage` when the source or target is invalid, belongs to another
scene, is the same object, uses an unsupported source type, introduces a cycle, or conflicts with
another active attachment writing the same target component. The returned object provides
`detach`, `isActive`, `getId`, `getOffset`, `setOffset`, `setInherit`, `captureOffset`,
`getEffectivePose`, and `getState`. `getEffectivePose()` returns the pose the relation currently
computes for the target, including the target's current values for non-inherited components.

Resolution runs in the post-simulation, pre-render plugin phase. Active attachments are sorted in a
stable topological order for acyclic chains. Scene teardown deactivates relations and releases
their Lua references. An active attachment intentionally retains Lua references
to its source and target tables, keeping both meshes alive until the relation is
detached. Detach the relation before destroying either participant; if a mesh
becomes invalid unexpectedly, the relation is invalidated and its references are
released during resolution. IK and physics constraints are not supported yet; see
[Attachments and constraints](attachments-constraints.md).

## 14. print() extensions

The engine overrides Lua's built-in `print()` with a colored terminal version.

```lua
print("info", "green", "message")      -- [INFO ] in green
print("warn", "yellow", "message")     -- [WARN ] in yellow
print("error", "red", "message")       -- [ERROR] in red
print("line", "message")               -- includes file:line prefix
print("white", "plain message")        -- explicit color

-- Colors: "white", "red", "yellow", "green", "blue", "magenta", "cian"
-- Tags:   "info", "warn", "error"
-- Special: "line" (adds file+line prefix)
-- Order: [tag] [line] [color] message   (each component is optional)
```

Standard `print(...)` (no tag) still works and prints white.

---

## 15. Mesh Debug authoring

`meshDebug:loadSpritePreview(sprite, path)` is an editor utility for repeatedly
rebuilt SPT previews. It returns a boolean, releases the sprite's previous asset,
and loads a privately owned mesh without adding it to the global mesh cache.
The source file must remain available while the preview is alive for device
restoration. `meshDebug:loadSpritePreview(sprite, nil)` releases the asset and its
private buffers; the sprite object remains valid. This utility is called on the
`meshDebug` factory table, without constructing a Mesh Debug instance.
Ordinary `sprite:load(path)` continues to use the shared cache. Sprite objects
and the public C++ `SPRITE` class expose no editor-specific loading method.

`meshDebug:loadMeshPreview(mesh, path)` provides the same private-asset lifecycle
for 3D mesh previews. `nil` releases the mesh asset and its animation state;
the mesh object remains valid. The file must remain available for device
restoration. This operation belongs to the `meshDebug` factory table, not to
`mesh` objects or the public C++ `MESH` API. Normal `mesh:load` retains the shared
cache behavior and the usual skeletal initialization path.

`meshDebug:loadMeshPreview(mesh, path, index_frame, index_subset)` is the static
preview form. Both indices are required together and are one-based. The runtime
loads only that frame/subset, compacting its vertices, indices, normals, UVs and
material texture slots into one renderable subset. Skeletal, articulated, morph
and frame-animation payloads are intentionally omitted; the original MeshDebug
asset remains authoritative for those data. The function returns `false` when the
source or indices are invalid. Passing only one index is a Lua argument error.

Catalog animation previews can use the current runtime mesh without
serializing an intermediate MSH:

```lua
meshDebug:loadSkeletalAnimationPreview(mesh, name, duration, loop, payload)
meshDebug:clearSkeletalAnimationPreview(mesh)
meshDebug:commitSkeletalAnimationPreview(mesh)
```

`payload` uses the same detached key rows as `meshDebug:pasteSkeletalKeys`:
`{hexBoneId, channelMask, time, tx, ty, tz, qx, qy, qz, qw, sx, sy, sz, easing,
bezierX1, bezierY1, bezierX2, bezierY2}`. Loading a preview adds the clip to the
currently loaded runtime mesh; a later load replaces the prior preview clip. The
editor bridge first tries to detach a private uncached copy from the mesh's source
path. It also supports previews whose source was an already removed temporary
snapshot by updating that in-memory runtime asset. It returns `false` for an
unloaded mesh or an invalid clip. Clearing stops playback and restores the
animation collection that the runtime asset had when the preview began.
Committing keeps the current preview clip in that runtime asset until it is
reloaded. None of these operations writes an MSH file or changes the MeshDebug
authoring object.

`meshDebug:new()` instances expose `destroy()`. It immediately releases the
authoring object, is safe to call more than once, and makes later method calls
raise a Lua error. Garbage collection remains a fallback when an instance is
left alive.


The editor-only `meshDebug` object exposes Mesh V11 authoring operations. Unbound collider authoring
uses `meshDebug:setPhysicsColliders(shapeTable)`, which writes `SECTION_PHYSICS_COLLIDERS` (51).
An empty table clears the collider values and writes an empty section 51, so that choice remains
authoritative if the loaded mesh also contains section 20. Section-20 shapes are converted during
mesh loading and are available through the collider list.

`meshDebug:getMorphTransitionInfo()` reads an existing section-52 descriptor or returns `nil`.
`meshDebug:setMorphTransitionInfo(info)` validates and stages a descriptor for the next save;
`meshDebug:clearMorphTransitionInfo()` removes it. The setter accepts the fields returned by the
runtime mesh getter. Required names and target names must be nonempty; in legacy mode the carrier
and destination paths are required, while `pairedMeshMode = true` requires those three paths to be
empty. Atlas paths and both animation names may be empty, but animation names must be empty or
present as a pair. Paths are stored as supplied, so use paths relative to the MSH that stores them
for portable assets.

```lua
local asset = meshDebug:new() -- or an asset already loaded for editing
assert(asset:setPhysicsColliders({
    {type="cube", center={x=0, y=0, z=0}, half={x=1, y=1, z=0.25}},
    {type="sphere", center={x=0, y=0, z=0}, ray=0.5},
}))
```

The following compatibility and low-level operations are also registered on `meshDebug`. They
are kept here because editor scripts and import tools use them directly; the newer transactional
operations below document their stronger validation contracts in detail.

| Group | Registered methods |
|---|---|
| File/type state | `fakeRelease(path)`, `setType(type)`, `getType()`, `getVersion()`, `check()`, `getInfo(path)`, `getExt(path)`, `setDetail(fontInfo)` |
| Draw state | `setModeDraw(mode)`, `getModeDraw()`, `setModeCullFace(mode)`, `getModeCullFace()`, `setModeFrontFace(mode)`, `getModeFrontFace()` |
| Material/physics | `getMaterial()`, `setMaterial(table)`, `setPhysicsColliders(table)`, `getPhysicsColliders()`, read-only alias `getPhysics()`, `getPhysicsRig()`, `setPhysicsRig(table)`, `clearPhysicsRig()` |
| Render bounds | `getRenderBounds()`, `setRenderBounds(min, max)`, `clearRenderBounds()` |
| Geometry counts and data | `getTotalFrame()`, `getTotalSubset(frame)`, `getTotalVertex(frame, subset)`, `getTotalIndex(frame, subset)`, `isIndexBuffer()`, `getVertex([frame, subset, index, count])`, `setVertex(frame, subset, index, vertex)`, `getIndex(frame, subset)`, `addIndex(frame, subset, indices)`, `addVertex(frame, subset, vertices)` |
| Texture state | `getTexture(frame, subset)`, `setTexture(frame, subset, name)`, `getMaterialTexture(frame, subset, slot)`, `setMaterialTexture(frame, subset, slot, name)`, `getFxTexture(animation)`, `setFxTexture(animation, name)` |
| Frame/subset editing | `addFrame()`, `removeFrame(frame)`, `addSubSet(frame)`, `removeSubset(frame, subset)`, `copyFrameFrom(target, source, frame)`, `copySubsetFrom(targetFrame, source, sourceFrame, sourceSubset)`, `copySubsetFromRigid(targetFrame, source, sourceFrame, sourceSubset, targetBone)`, `copySubsetFromUnskinned(targetFrame, source, sourceFrame, sourceSubset)`, `moveSubsetUp(frame, subset)`, `mergeSubsets(frame, subsets)` |
| Legacy animation editing | `addAnim(...)`, `removeAnim(...)`, `copyAnimationsFromMesh(mesh)`, `updateAnim(...)`, `getAnim(...)` |
| Morph export | `getMorphExportData()` |
| Geometry transforms | `centralize(frame, subset)`, `centralizeItself(frame, subset)`, `rotateFrame(frame, subset, ax, ay, az)`, `scaleFrame(frame, sx, sy, sz [, subset])`, `translateFrame(frame, subset, dx, dy, dz)`, `scaleSkeletalAsset(scale)` |
| Skeletal sockets | `getSkeletalSocketReport()`, `addSkeletalSocket(...)`, `updateSkeletalSocket(...)`, `removeSkeletalSocket(index)` |
| Vertex layout | `getStride()`, `setStride(stride)`, `enableNormal(bool)`, `removeNormals()`, `addNormals()`, `enableUv(bool)` |

Frame and subset indices follow the existing Mesh Debug conventions. Methods in this table that
mutate geometry are legacy geometry-only operations; they do not automatically update canonical
skeletons or animation data. Use the canonical authoring methods below when those dependencies
must remain valid. `setModeDraw` accepts `TRIANGLES`, `TRIANGLE_STRIP`, `TRIANGLE_FAN`, `LINES`,
`LINE_LOOP`, `LINE_STRIP`, or `POINTS`; cull mode accepts `FRONT`, `BACK`, or `FRONT_AND_BACK`,
and front-face direction accepts `CW` or `CCW`.

`meshDebug:getInfo(path)` returns `nil` if the file cannot be inspected; otherwise it returns
`version`, `animation`, `type`, draw/cull/front-face modes, frame count, normal/texture flags,
`angle`, and `position`. Texture/unknown assets may also include `ext`, and particle assets include
`stages`. `meshDebug:getExt(path)` returns the uppercase file extension without the dot, or an empty
string when none is present. `meshDebug:setDetail(fontInfo)` replaces font detail data only for a
font asset; its table has `font_name`, `height`, `space_x`, `space_y`, and an optional `letters`
array of `{char_id, index, width, height}` records. Other asset types raise an error.

`meshDebug:getMorphExportData()` returns a read-only Lua snapshot with `meshId` and
`geometrySignature` as 16-digit hexadecimal strings, `vertexCount`, `hasNormals`, and ordered
`targets` and `clips` arrays. Target records contain `id`, `name`, `convention`, `defaultWeight`,
`positionDeltas`, and `normalDeltas`; clip records contain `id`, `name`, `duration`, `loop`,
`interpolation`, and `keys` (`{time, weights}`), with each key's weights ordered by target index.

The explicit subset import methods below are exceptions: the rigid form extends the destination
canonical weights, while the unskinned form refuses to operate on a destination that has them.

`copySubsetFromRigid(targetFrame, source, sourceFrame, sourceSubset, targetBone)` is the explicit
compatibility escape hatch for importing geometry whose source skeleton or weights do not match the
destination. It copies the subset geometry and materials, then assigns every imported vertex weight
`1.0` to the selected one-based destination canonical bone. It returns the new one-based subset count
on success, or `nil, errorMessage` on failure. The destination must already have valid canonical
weights; `copySubsetFrom` remains the strict compatible-skeleton operation. When the destination has
no canonical weights, use `copySubsetFromUnskinned` to import a subset without skinning.
`copySubsetFromUnskinned(targetFrame, source, sourceFrame, sourceSubset)` makes that intent
explicit and discards any source skinning; it returns the new subset count or `nil, errorMessage`.
It is rejected if the destination already contains canonical skin weights.

Morph target authoring is transactional and currently operates on the in-memory MeshDebug
candidate. `addMorphTarget`, `updateMorphTarget`, and `removeMorphTarget` preserve the previous
valid candidate when validation fails. Position and normal delta arrays use the canonical frame-0
vertex order and contain `{x,y,z}` tables. The native target-authoring worktree uses these APIs for
target identity and batch data operations. Its sculpt controls apply
translation, rotation around a target-specific 3D pivot, or reset to all vertices or to an
existing project mask; the controls commit only on explicit Apply and have local undo/redo. The
rotation gizmo provides X/Y/Z rings to set draft angles and axes to move the pivot. The pivot is
derived from the target selection's weighted center, falling back to the mesh bounds center when no
selection point is available. An edited pivot is stored as editor project metadata with its target
ID; only the resulting vertex deltas are written to the MSH. The displacement overlay
updates its dynamic vertex buffers during a ring drag or angle input changes, before the candidate
is committed. Entering Rotate enables this overlay; changing Preview weight hides it and shows the
textured runtime mesh at the chosen weight. A new neutral target opens Edit with preview weight 1,
all vertices selected, and the textured mesh visible.
In Edit, right click picks a neutral-surface vertex; in Paint, right drag applies a bounded
move/smooth brush, optionally filtered through a project mask. The editor stages each stroke in Lua,
calls
`updateMorphTarget` once on release, and refreshes its runtime preview through a temporary MSH
when the candidate changes. The brush currently preserves existing normal deltas; deformed-surface
picking and normal recomputation remain future work. The authoring editor saves changed/new targets
and deletions as sparse project edits relative to the source MSH; export a new MSH when the target
payload is ready for runtime use.

Mesh Debug can also mark one animation to start on each newly loaded instance of the saved V11
asset:

```lua
local selected = meshD:isAutoplayAnimation(kind, name)
local changed = meshD:setAutoplayAnimation(kind, name)
```

`kind` is `"frame"`, `"articulated"`, or `"skeletal"`; `name` must match an animation in that
family. Both methods return a boolean. `setAutoplayAnimation("", "")` clears the selection. Setting
another animation replaces the previous selection. Frame animation names must be unique for this
selection to succeed. Sprite assets support frame and articulated autoplay; skeletal autoplay is
available for Mesh assets. The selection is persisted in the optional V11 autoplay section, and
playback state itself remains per instance.

To reorder subsets inside a frame, use:

```lua
local moved = meshD:moveSubsetUp(frame, subset)
```

`frame` and `subset` are one-based. The call returns `true` when the subset exchanged positions
with its predecessor, or `false` for the first subset or an invalid index. Articulated Part
occurrences are remapped automatically, so their stable IDs, tracks, pivots, and parent-child
relationships remain attached to the same geometry.

To replace the triangle indices of one subset, use:

```lua
local indices = meshD:getIndex(frame, subset) -- subset-local, one-based indices; nil without an index buffer
local updated = meshD:addIndex(frame, subset, indices)
```

`addIndex` replaces the selected subset's index list with a nonempty table; it returns `true`
on success and raises a Lua error for invalid input. Other subsets retain their index sequences,
including after `moveSubsetUp` or loading a file whose subset order differs from physical buffer
order. The operation does not change vertex positions, normals, UVs, or vertex order.

`meshD:addVertex(frame, subset, vertices)` appends vertices to the target subset's physical
range. Adding an empty subset and populating it preserves the existing subsets' geometry and
index lists, even after reordering subsets. Extending an unindexed subset shifts any later
physical vertex ranges and their surviving index references together. The existing legacy behavior
when extending a subset that already has indices is to clear the frame's index buffer; callers
must rebuild its index lists afterward. A numeric count of zero is a successful no-op; negative
counts and counts above `INT32_MAX` are rejected by the Lua binding. When the target frame has
canonical skeletal weights, positive additions are rejected before mutation: snapshot and remove
those weights, rebuild the geometry, then initialize and restore the weights explicitly.

To merge two or more subsets from one frame, use:

```lua
local merged = meshD:mergeSubsets(frame, {subset1, subset2, ...})
```

Both the frame and subset indices are one-based. The call returns `true` when at least two unique,
valid subsets were merged, or `false` without mutation otherwise. The resulting subset occupies the
first selected subset's position and keeps its primary/material-role textures. Selected geometry is
appended in the existing subset order. Vertex data, indices, canonical weights, and articulated Part
references are remapped automatically. Subsets with different normal-map convention
or strength cannot be merged; the call returns `false` without mutation.

### Triangle simplification

See also [Mesh Simplification](mesh-simplification.md) for the maintained workflow, safety
invariants, Mesh Debug integration, and importer relationship.

```lua
local report, err = meshD:simplify(targetTriangleRatio,
    targetSubset, targetFrame, preserveDetails, boundaryCollapseThreshold)
```

Arguments after the ratio are optional. `targetTriangleRatio` must be finite,
greater than zero, and smaller than one. The native operation uses
quadric-error edge collapses, preserves open boundaries, UV seams, hard-normal splits, material
metadata, and authored physics metadata, and commits only after the complete candidate is valid.
Meshes authored in memory with `addVertex`/`addIndex` can be simplified directly;
saving and reloading first is not required. These editing methods keep frame buffer
counts synchronized with the subset ranges.
Vertices touching an open edge are locked rather than merely constrained to slide along that edge;
assets dominated by open or duplicated seam boundaries may therefore stop before the requested
ratio and fail atomically instead of producing cracks.
Without `targetSubset`, the complete frame is processed as one virtual topology: coincident seams
may connect different material subsets for topology decisions, while triangle material IDs remain
unchanged. `targetSubset` is an optional one-based subset index. When present, only that subset is
reduced; every other subset retains the same rendered positions, normals, UVs, texture assignment,
triangle order, and canonical weights. `targetFrame` is an optional one-based geometry-frame index
and defaults to frame 1. A selected frame in a non-skeletal multi-frame mesh is simplified without
changing any other frame. Passing `targetFrame=0` uses frame 1 as the reference and applies one
shared collapse sequence to every compatible geometry frame. All frames must have identical
vertex/index counts, index values, attribute presence, subset count, and subset ranges; positions
may differ.
`preserveDetails` defaults to `true`. When enabled, strong local normal variation adds a
scale-relative penalty to the collapse cost, causing flat regions to be reduced before sharp edges
and curved details without turning those features into rigid constraints.
`boundaryCollapseThreshold` defaults to `0`, preserving the strict
boundary lock. A value in `0..1` allows clean manifold boundary edges no longer than that fraction
of the source bounding-box diagonal to collapse. Boundary-to-interior and irregular/non-manifold
boundary collapses remain forbidden, as do collapses that fail topology or orientation checks.
On success the call returns a detached table containing
`sourceVertexCount`, `resultVertexCount`, `sourceTriangleCount`, `resultTriangleCount`,
`maximumGeometricError`, `skinWeightAware`, `poseSampledError`, `sampledPoseCount`,
`sampledClipCount`, `maximumPoseError`, `geometryFrameAware`, `geometryFrameCount`, and
`maximumFrameError`. Quality diagnostics also include `maximumRelativeError` (the greatest
geometric or sampled deformation error divided by the source bounding-box diagonal),
`collapseCount`, `boundaryRejectedCollapseCount`, `boundaryCollapseCount`,
`topologyRejectedCollapseCount`,
`orientationRejectedCollapseCount`, and `invalidRejectedCollapseCount`. Rejection counters measure
protected candidates evaluated across simplification passes; they are observability data, not
invalid faces in the committed result. `degenerateTriangleCount`, `nonManifoldEdgeCount`, and
`connectedComponentCount` summarize the committed topology; multiple connected components can be
intentional and are not classified as a defect by themselves.
`detailPenalizedCandidateCount` counts detail-sensitive candidate evaluations across all passes,
while `detailPenalizedCollapseCount` counts how many committed collapses carried that penalty.
`clearanceRejectedCollapseCount` counts candidates rejected because the generated point would
reduce its distance to a nearby triangle from another subset by more than 25%. The check uses a
local spatial grid and repeats against available geometry/pose deformation samples.
On failure the call returns `nil, error` without modifying the mesh.

Before running the expensive collapse passes for a complete frame, the implementation joins exact
source attributes into its logical topology and estimates the requested result's vertex count. If
that estimate exceeds the indexed-mesh limit of 65,535 vertices, it fails immediately and reports
the largest conservative ratio for that source. Editors additionally perform a cheaper estimate
from the selected source vertex count so obviously incompatible requests never start a worker.
The native preflight also counts locked vertices and open/seam edges in the logical source
topology. It rejects before the collapse loop when the locked boundary vertices alone cannot fit
the 65,535-vertex indexed result or when those boundary edges establish a triangle floor above the
requested target.
The boundary-floor error reports the minimum ratio that can satisfy this hard constraint, although
other topology and orientation protections may still require a larger result.

Editor tools should use the instance-owned asynchronous form for large meshes:

```lua
local started, err = meshD:startSimplify(targetTriangleRatio,
    targetSubset, targetFrame, preserveDetails, boundaryCollapseThreshold)
local status = meshD:getSimplifyStatus()
```

`startSimplify` returns immediately after creating the worker. `getSimplifyStatus()` returns a
table with `state` (`idle`, `running`, `completed`, `failed`, or `cancelled`) and normalized `progress` in
`0..1`. A completed status also contains `report`; a failed status contains `error`. The worker,
state, progress, and result are owned by that `meshDebug` instance and require no callback or
engine-loop integration. Lua must poll from its normal `onLoop`. Do not read, save, or mutate the
same instance while its state is `running`; use a detached working `meshDebug` and publish it only
after completion. Destroying the instance requests cooperative cancellation and waits for its worker to finish.

`meshD:cancelSimplify()` requests cooperative cancellation and returns
`true` if accepted before the commit boundary. It returns `false` when no worker
is running, cancellation was already requested, or replacement of the buffers has
begun. Keep polling until terminal status; do not read or mutate the mesh while
it remains `running`. Accepted cancellation produces `state="cancelled"` and an
`error` message, preserving the original geometry, attributes, indices and weights.
`startSimplify` may be called again after that terminal state.

The worker checks cancellation during edge-collapse processing and once before
installing its prepared buffers. An atomic gate arbitrates cancellation versus
commit: a late request cannot report cancellation after modifying the source.
Preparation, allocation and sorting may finish before the next check. The
synchronous `simplify` method retains its existing behavior and return values.

For example, `meshD:simplify(0.5, nil, 3)` simplifies the complete third geometry frame.
`meshD:simplify(0.5, nil, 0)` simplifies every compatible geometry frame with shared collapses.

The implementation accepts indexed or non-indexed 3D triangle-list meshes. Non-indexed triangle
vertices are internally joined only when position, normal, and UV attributes match exactly; this
recovers usable adjacency without crossing authored UV or hard-normal seams. A successful
non-indexed simplification produces an indexed result using the engine's existing `uint16_t`
contract. Shared multi-frame simplification uses the maximum deformation difference across frames
in collapse ranking, then reconstructs each frame from the same compact topology. The projected
edge interpolation factor is applied consistently to positions, attributes, weights, and every
frame deformation sample, keeping reconstructed vertices on their corresponding deformed edges.
Multi-frame skeletal assets remain unsupported. Articulated Parts and animation clips are preserved
because they reference stable frame/subset occurrences and `partId` values rather than vertex
indices. Different articulated Parts are kept in separate topology domains, so coincident vertices
from independently transformed subsets are never collapsed together. For one-frame canonical skeletal assets,
every collapse blends the
source influences, keeps the strongest four, normalizes them,
and preserves the skeleton and animation clips. When clips exist, up to 24 poses are distributed
across up to 24 clips. Edge-collapse ranking includes the maximum difference between the sampled
animated displacement of both endpoints. In this path `skinWeightAware` and `poseSampledError` are
true, while `sampledPoseCount`, `sampledClipCount`, and `maximumPoseError` describe the coverage and
observed pose-space cost. Assets with weights but no clips remain weight-aware with
`poseSampledError=false`. Incomplete canonical data is rejected explicitly.

### Geometry scaling

```lua
meshD:scaleFrame(frame, sx, sy, sz [, subset])
```

`frame=0` and `subset=0` mean all frames/subsets. The operation modifies geometry only. It never
mutates the canonical bind skeleton; changing bind transforms requires an explicit canonical
skeleton-authoring operation rather than an implicit side effect of vertex scaling.

The Mesh Debug editor additionally updates articulated pivot positions and clip-key positions when
scaling all frames and subsets through its shared Transform operation. This is editor policy, not
a side effect of `scaleFrame`; partial edits remain geometry-only. Uniform Keep Ratio resizing
preserves articulated animation proportions without changing rotations, key scale factors or timing.

For a coordinate-unit change of a complete skeletal or morph asset, use:

```lua
meshD:scaleSkeletalAsset(scale)
```

`scale` must be finite and greater than zero. For a skeletal asset, the call transactionally scales
every geometry frame, canonical bind-local translations, bone radius/length metadata, translation
values in every skeletal clip key, and physics bounds; it recompiles inverse bind and validates
skeleton/clips before committing. For a morph asset, it also scales the base geometry and every
morph position delta, preserves normals and normal deltas, recalculates the morph geometry
signature, and preserves target identities, weights, clips, indices, and vertex associations. A
morph asset may contain skeletal data, in which case both payloads are scaled together. Weights,
rotations, normals, and local scale channels are unchanged. Failure raises a Lua error without
partially modifying the asset. Mesh Debug selects this operation automatically when its Transform
node applies a positive uniform scale to all frames and subsets of a canonical skeletal or morph
mesh. Partial transforms remain geometry-only; negative or non-uniform whole-asset skeletal/morph
scaling is rejected. The editor uses the same policy for preview clones and batch operations. It
blocks whole-mesh rotation, translation, and centralization on canonical skeletal assets, including
combined transforms containing those operations; the underlying geometry-only API methods do not
perform that editor policy check.

### Bind-pose diagnostics

```lua
local report = meshD:getSkeletonBindReport(includeDependencyImpact)
```

This read-only call inspects canonical section 41 directly. An asset without section 41 has no
skeletal bind report; there is no exploratory-skeleton compatibility fallback.
It returns a table with `canonical`, `valid`, `boneCount`, `diagnosticCount`, `animationClipCount`,
`maximumReconstructionError`, `maximumBindIdentityError`, `bones`, and `diagnostics`. Each compiled
bone contains its one-based `sourceIndex`, `name`, stable `boneId`/`parentBoneId` as 16-digit hex
strings, one-based `parentIndex` (`0` for a root), local translation/quaternion/scale, row-major
16-number `localBindMatrix`, `globalBindMatrix`, and `inverseGlobalBindMatrix`, plus
`hasNegativeScale` and `hasShear`. IDs are strings because Lua numbers cannot preserve every
`uint64` value exactly. Canonical bone entries also expose authoring metadata `radius`,
`length`, bone-local `tailOffset={x,y,z}`, and `hasExplicitTail`; false means that the transform
joint has no selectable bone segment. Version-1 assets also load in this state. The boolean
`connectedToParent` separately preserves the authoring constraint between this head and
the parent tail; it is not inferred merely from hierarchy or coincident positions.
Removal-impact fields are `childCount`, `weightPaletteReferenced`, `weightedVertexCount`, and
`animationTrackCount`.
Diagnostics contain `code`, one-based `sourceIndex`, `boneName`,
`observedError`, and `fatal`.
`includeDependencyImpact` defaults to true. Passing false leaves the weight/track impact fields at
zero/false and avoids their vertex scans, intended for high-frequency geometric editor previews;
it does not omit transforms, matrices, hierarchy, tails, or diagnostics.

The call never edits the skeleton and the report is a detached Lua snapshot. Mesh Debug and the
Skeletal Animation Editor use it for canonical bind inspection. Lua exposes only the canonical skeletal surface for bones and weights.

`meshD:getSkeletalSocketReport()` returns a detached array of section-47 socket records with
`socketId`, `boneId`, `name`, `boneName`, a row-major `localBindMatrix`, and local TRS fields
`translationX/Y/Z`, `rotationX/Y/Z/W`, and `scaleX/Y/Z`. The following
transactional methods author sockets in the selected bone's local bind space:

```lua
local socketIndex = meshD:addSkeletalSocket(
    "hand_socket", oneBasedBoneIndex,
    tx, ty, tz, qx, qy, qz, qw, sx, sy, sz)
meshD:updateSkeletalSocket(socketIndex, "hand_socket", oneBasedBoneIndex,
    tx, ty, tz, qx, qy, qz, qw, sx, sy, sz)
meshD:removeSkeletalSocket(socketIndex)
```

The bone and socket indices are one-based. Names must be nonempty and unique; the bone must
exist; all values must be finite; the quaternion must be unit length within the engine tolerance;
and all scale components must be positive. Add/update validates a complete candidate before
committing, so a failed call leaves the previous socket set unchanged. New socket IDs are opaque
stable IDs allocated without colliding with existing IDs. Removing the last socket omits section
47 on the next save. A bone referenced by a socket cannot be removed until the socket is removed
or reassigned. The Skeletal Animation Editor exposes these operations in its Bone Editor worktree.
Its viewport supports socket picking and a socket gizmo for translation and rotation, with an
explicit socket selection mode that prevents bone selection conflicts. The Blender roundtrip
already preserves the records as Empty objects parented to their bones.

```lua
meshD:renameSkeletalBone(oneBasedBoneIndex, newName)
```

The new name must be nonempty and unique. The operation copies and recompiles section 41, then
validates existing type-42 weights and type-43 animations before committing. Bone identity remains
its stable `boneId`, so weight palette references and animation-track targets survive rename and
save/reload without remapping. Failure raises a Lua error and preserves the previous skeleton.

```lua
meshD:reparentSkeletalBone(oneBasedBoneIndex, newParentIndex, preserveGlobalBind)
```

`newParentIndex=0` makes the bone a root; positive values are one-based bone indices.
`preserveGlobalBind` defaults to `true`, deriving a new local TRS so the selected bone does not jump.
Passing `false` preserves local TRS and lets its subtree move. Self-parenting, descendant cycles,
non-invertible parents, and preserve-global results requiring shear are rejected. The candidate is
stably reordered parent-first and sections 41–43 are revalidated before commit.

```lua
meshD:setSkeletalBoneBind(oneBasedBoneIndex,
    tx, ty, tz, qx, qy, qz, qw, sx, sy, sz, radius, length)
```

Replaces the selected bone's parent-relative canonical bind TRS and authoring radius/length.
The quaternion is normalized before storage. Quaternion zero, singular scale, non-finite values,
negative radius/length, or a candidate that fails complete section 41–43 validation raises a Lua
error without mutation. Bone and skeleton IDs remain unchanged. The operation deliberately moves
the edited bone and its descendants; it does not compensate child-local transforms. Moving the
head away from a parent tail clears `connectedToParent` rather than preserving a false constraint.

```lua
meshD:setSkeletalBoneTail(oneBasedBoneIndex, tailX, tailY, tailZ,
    hasExplicitTail, preserveOtherJoints)
```

Replaces the Bone Editor endpoint in bone-local bind space. `hasExplicitTail` defaults to true;
an explicit tail must differ from the head. Length metadata is recomputed, and every direct child
marked `connectedToParent` receives the same parent-local head translation atomically. When
`preserveOtherJoints` is omitted or true, the remaining joints are compensated so their global
bind transforms do not move; false retains ordinary hierarchical propagation. Bind orientation is
deliberately not inferred from this authoring geometry.

```lua
meshD:setSkeletalBoneHead(oneBasedBoneIndex, tx, ty, tz, preserveOtherJoints)
```

Moves the head using a parent-local translation while preserving an explicit tail in global bind
space. The operation clears this bone's own `connectedToParent` constraint; children connected to
its preserved tail remain attached. `preserveOtherJoints` defaults to true and compensates every
other joint in global bind space; false lets descendants follow their hierarchy. This is the
bind-authoring primitive used by direct head drag.

```lua
meshD:translateSkeletalBoneSegment(oneBasedBoneIndex, tx, ty, tz, preserveOtherJoints)
```

Moves an explicit bone segment to a new parent-local head translation while retaining its
bone-local tail, so both endpoints receive the same rigid displacement. Connected child heads
follow the moved tail. `preserveOtherJoints` defaults to true and compensates every joint outside
the manipulated segment/shared endpoint; false lets the descendant hierarchy follow normally.

```lua
meshD:setSkeletalBoneConnectedToParent(oneBasedBoneIndex, connected,
    preserveOtherJoints)
```

Explicitly connects or disconnects the bone head relative to its current parent. Disconnecting only
clears the constraint and moves nothing. Connecting requires an explicit parent tail, moves the head
to that tail, preserves the edited segment's global tail, and defaults to compensating every other
joint globally. This operation does not change hierarchy; reparenting remains a separate contract.

```lua
meshD:setSkeletalBoneRadius(oneBasedBoneIndex, radius, includeDescendants)
```

Atomically sets a finite positive authoring/picking radius on the selected bone. When
`includeDescendants` is true, every member of its descendant subtree receives the same value while
ancestors and other branches remain unchanged. Radius is visual/editor metadata and does not alter
canonical vertex weights.

```lua
local newBoneIndex = meshD:addSkeletalBone(parentIndex, name, tx, ty, tz, radius, length,
    hasExplicitTail, connectedToParent)
```

Adds one canonical bone. `parentIndex=0` creates a root; positive values select a one-based existing
parent. The returned index is one-based. The bone receives a new opaque nonzero stable ID, identity
rotation/scale, and the supplied parent-relative translation and nonnegative radius/length. Empty or
duplicate names, invalid parents, non-finite input, or a candidate that fails section 41–43 validation
raises a Lua error without mutation. Existing weight palettes and animation tracks are unchanged.
Both booleans are optional: `hasExplicitTail` defaults to true and `connectedToParent` to false.

```lua
local lastBoneIndex = meshD:addSkeletalBoneChain(parentIndex, namePrefix, count,
    stepX, stepY, stepZ, radius, length)
```

Atomically appends between 1 and 256 linked canonical bones to root (`parentIndex=0`) or an existing
one-based parent. Names are generated as `namePrefix1` through `namePrefixN`; each bone is parent of
the next and receives the same parent-relative translation step, identity rotation/scale, metadata,
and a new opaque stable ID. The returned one-based index identifies the last bone. Any duplicate
generated name, invalid input, ID exhaustion, or failed 41–43 validation rejects the entire chain.

```lua
local lastBoneIndex = meshD:extendSkeletalBoneTail(oneBasedBoneIndex, count, radius, length)
```

Atomically adds between 1 and 256 explicitly connected segments from the selected tail. The first
head uses the selected bone's exact tail; every new segment continues that tail's bone-local
direction with the requested length. Collision-free `Bone_N` labels and stable IDs are allocated,
and any validation failure rejects the complete extension rather than leaving a partial chain.

```lua
local mirroredRootIndex = meshD:mirrorSkeletalBoneSubtree(oneBasedBoneIndex,
    axis, namePrefix)
```

Atomically duplicates the selected bone and all descendants. `axis` is `1` for global X, `2` for Y,
or `3` for Z. Each global bind matrix is reflected across that origin plane by full matrix
conjugation; local TRS is then derived against the original external parent or newly mirrored parent.
Names become `namePrefix .. originalName`, metadata/hierarchy are copied, and every duplicate gets a
new stable ID. Existing weights remain unchanged, so mirrored bones begin without influences. The
first implementation rejects assets with canonical clips, duplicate names, singular parents, shear,
or failed dependency validation. The returned one-based index selects the mirrored subtree root.

```lua
meshD:initializeSkeletalSkeleton(rootName, tx, ty, tz, radius, length)
```

Creates canonical section 41 with one root bone on a loaded mesh that has no skeleton, weights, or
skeletal animations. The new skeleton and root receive stable nonzero IDs, identity rotation/scale,
and the supplied translation and nonnegative metadata. It deliberately does not create section 42
weights or section 43 clips. Existing skeletal data, an unloaded mesh, invalid values, or an empty
name reject without mutation.

```lua
meshD:removeSkeletalBone(oneBasedBoneIndex)
```

Strictly removes one unreferenced leaf while retaining at least one skeleton bone. Removal is
rejected if the bone has children, appears in the canonical weight palette, or is targeted by any
animation track. It never reparents descendants, rewrites palettes, redistributes weights, or
deletes tracks implicitly. The remaining section 41–43 candidate validates before commit; failure
raises a Lua error without mutation.

```lua
local pose = meshD:evaluateSkeletalAuthoringPose(clipIndex, time, method)
-- Optional final arguments override one sampled bone in local space:
-- boneIndex, tx,ty,tz, qx,qy,qz,qw, sx,sy,sz
```

Evaluates the current unsaved canonical clip state with `method` equal to `"lbs"` or `"dqs"`.
The detached result contains `bones` with local TRS and evaluated global matrices, the packed
`palette`, and `boneIds` in exact palette order. Pass all three relevant values to
`mesh:setSkeletalAuthoringPalette(method, pose.palette, time, pose.boneIds)`. The optional one-bone override is applied
after sampling and before hierarchy/global reconstruction. This is an editor-preview bridge; it
does not mutate keys or persist a pose. `boneIds` use the canonical 16-digit hexadecimal string
representation; converting them to 32-bit numbers destroys stable identity.

```lua
local created = meshD:commitSkeletalAuthoringKey(clipIndex, boneIndex, time, channelMask,
    tx,ty,tz, qx,qy,qz,qw, sx,sy,sz)
meshD:commitSkeletalAuthoringPose(clipIndex, time, {
    {hexBoneId, tx,ty,tz, qx,qy,qz,qw, sx,sy,sz},
    ...
})
```

Atomically commits an evaluated local pose to the selected canonical clip/bone. It creates the
bone track when absent, unions the requested T/R/S `channelMask`, and creates or updates the key at
`time`; `created` distinguishes insertion from update. The complete candidate animation validates
before replacement, so failure cannot leave a track or channel half-created.

`commitSkeletalAuthoringPose` is the complete-pose batch equivalent. Its detached input must contain
exactly one local TRS for every stable bone ID in the destination skeleton. It creates missing
tracks with T+R+S, unions T+R+S into existing tracks, and creates or updates one key per bone at
`time`. Duplicate, missing, or unknown identities, invalid transforms, and an out-of-range time
raise a Lua error without committing any bone. It returns `true` after one complete validation and
atomic replacement.

```lua
meshD:removeSkeletalBoneRemapped(oneBasedBoneIndex, replacementBoneIndex,
    discardAnimationTracks, reparentChildrenPreserveGlobal)
```

Removes a leaf while explicitly transferring its weight-palette reference to a different existing
bone. If both bones influence a vertex, their weights are summed and duplicate slots are compacted;
coverage remains normalized. Tracks targeting the removed identity are not retargeted because their
local transforms have different semantics: they are deleted only when `discardAnimationTracks` is
`true`, otherwise the operation rejects. With `reparentChildrenPreserveGlobal=true`, direct children
are moved to the removed bone's parent (or become roots) and receive newly derived local TRS that
preserves their global bind. For animated assets, each promoted child receives a full-TRS linear
track baked at time zero, clip end, and the union of authored key times from the child and removed
bone. Those authored samples preserve global pose; continuous interpolation between them may differ
from the original composed curves. Skeleton, weights, and animations commit together only after
complete validation, and a composition requiring shear rejects without mutation.

### Canonical skeletal-weight editing

```lua
local present = meshD:hasSkeletalVertexWeights()
local paletteSize = meshD:getTotalSkeletalWeightBones()
local initializedVertexCount = meshD:initializeSkeletalVertexWeights(oneBasedBoneIndex)
local removedVertexCount = meshD:removeSkeletalVertexWeights()
local removedBoneCount, removedWeightedVertexCount, removedClipCount =
    meshD:removeAllSkeletalData()
local name1, weight1, name2, weight2, name3, weight3, name4, weight4 =
    meshD:getSkeletalVertexWeight(vertexIndex)
meshD:setSkeletalVertexWeightsBatch({
    {vertexIndex, name1, weight1, name2, weight2, name3, weight3, name4, weight4},
    ...
})
local profile = meshD:addSkeletalWeightProfile("detached")
meshD:setSkeletalWeightProfileVerticesBatch(profile, {
    {vertexIndex, "Head_Cut", 1.0, nil, 0, nil, 0, nil, 0},
})
local profileName = meshD:getSkeletalWeightProfileName(profile)
local name1, weight1, name2, weight2, name3, weight3, name4, weight4 =
    meshD:getSkeletalWeightProfileVertexWeight(profile, vertexIndex)
meshD:removeSkeletalWeightProfile(profile)
```

These one-based vertex operations read and mutate canonical type-42 weights only. Bone names are
accepted for editor ergonomics but are resolved immediately through the canonical skeleton and
persisted as stable `boneId` palette entries. A set requires one to four unique, finite, positive
influences whose sum is one; unused slots are `nil, 0`. Unknown names, invalid sums, duplicate
influences, out-of-range vertices, or assets without matching type-41/type-42 sections raise a Lua
error without modifying the previous vertex. The getter returns eight values, using `nil, 0` for
unused slots, or a single `nil` for an invalid vertex. These methods never read, create, or update
the exploratory sections 11/40.

Weight profiles are alternate validated frame-zero weight sets stored in optional section 48.
`meshD:addSkeletalWeightProfile(name)` copies the current canonical type-42 weights and returns a
new 1-based profile index. `meshD:setSkeletalWeightProfileVerticesBatch(profile, edits)` uses the
same row format and validation as the canonical batch, but changes only that profile. Profile names
must be unique. `meshD:removeSkeletalWeightProfile(profile)` removes one alternate profile; the
canonical default is never removed. At runtime, `mesh:setSkeletalWeightProfile(profile)` changes
only that mesh instance and does not mutate the cached asset or other instances.
`meshD:getSkeletalWeightProfileVertexWeight(profile, vertexIndex, subset?)` reads one-based vertex
weights from an alternate profile using the same optional subset-local indexing as the canonical
getter. GPU-compatible alternate profiles use an instance-owned GPU influence buffer on first use;
unsupported profiles fall back to the CPU reference path while the shared canonical GPU influence
stream remains immutable.

`setSkeletalVertexWeight(vertexIndex, name1, weight1, ..., name4, weight4)` remains registered as a
deprecated compatibility wrapper. New code should use `setSkeletalVertexWeightsBatch`, including
for one vertex, so validation and mutation always use the same atomic transaction boundary.

For subset-based edits in frame 1, `getSkeletalVertexWeight(vertexIndex, subset)` interprets
`vertexIndex` as local to the specified one-based subset. Likewise, a batch row can include
`subset = subsetIndex` alongside its positional fields; its first field is then subset-local.
Both forms resolve the actual physical vertex offset, including after subset reordering.
Omitting the subset preserves the existing frame-global indexing. Mesh Debug capture uses these
forms to snapshot and restore weights without assuming subset-list order matches buffer order.

`setSkeletalVertexWeightsBatch` applies one or more unique one-based vertex edits through a single
detached type-42 candidate. Every row follows the scalar setter's influence contract. The complete
candidate validates before replacement, so an invalid row, duplicate vertex index, unknown bone,
or invalid final canonical collection raises a Lua error without applying any row. It returns
`true` after one atomic commit. This is the backend transaction boundary for a future Paint Weights
stroke; it does not implement brush math, picking, heatmaps, or Undo by itself.

`initializeSkeletalVertexWeights` is the explicit bootstrap for a locally authored skeleton that
does not yet have type-42 data. It creates complete frame-zero coverage and rigidly binds every
vertex to the selected existing bone with weight `1.0`, returning the number of initialized
vertices. It never guesses geometric influences and never replaces existing weights: an absent
canonical skeleton, invalid bone index, empty frame-zero geometry, existing type-42 data, or an
invalid resulting 41/42 contract raises a Lua error without mutation. Subsequent distribution and
blending belong to Paint Weights.

`removeSkeletalVertexWeights` removes the complete canonical type-42 section and returns its vertex
count. It preserves the type-41 skeleton and every type-43 animation clip, allowing weights to be
initialized again deliberately. An asset without canonical weights raises a Lua error without
mutation.

`removeAllSkeletalData` atomically removes the canonical skeleton, weights, and animation sections
41-43 and returns their bone, weighted-vertex, and clip counts. Clips cannot survive without the
skeleton identity they target. An asset without a canonical skeleton raises a Lua error without
mutation.

### Canonical skeletal-animation inspection

```lua
local clips = meshD:getSkeletalAnimationReport()
```

Returns a read-only snapshot of canonical type-43 data. Each clip contains hexadecimal `clipId`,
`name`, `duration`, `loop`, and `tracks`. Each track contains hexadecimal `boneId`, one-based
`boneIndex`, resolved `boneName`, numeric `channelMask` (`1` translation, `2` rotation, `4` scale),
and `keys`. Every key exposes `time`, local `translation`, quaternion `rotation`, local `scale`,
numeric `easing` (`0..5`), and the four normalized Cubic-Bezier control values in `bezier`.
The returned tables are detached copies for editor inspection; modifying them does not mutate the
mesh. An asset without type-43 clips returns an empty table.

```lua
local oneBasedClipIndex = meshD:addSkeletalClip(name, duration, loop)
meshD:updateSkeletalClip(oneBasedClipIndex, name, duration, loop)
meshD:scaleSkeletalClipTime(oneBasedClipIndex, targetDuration)
meshD:removeSkeletalClip(oneBasedClipIndex)
```

These methods transactionally author the canonical clip container without editing tracks or keys.
Creation requires a canonical skeleton, allocates a new nonzero opaque `clipId`, and rejects empty
or duplicate names and non-finite/negative durations. Update preserves the stable ID and rejects a
duration that would place any existing key beyond the clip end. Removal deletes the selected clip
and all of its tracks/keys; removing the final clip clears type-43 storage entirely. Each operation
validates the complete canonical animation collection before commit and raises a Lua error without
mutation on failure.
`scaleSkeletalClipTime` is the explicit retiming operation for an authored clip. It multiplies every
key time by `targetDuration / currentDuration`, moves endpoint keys to the exact new end, and then
commits the new duration and all key times atomically. Translation, rotation, scale, easing, and
Bezier values are preserved. It rejects non-finite or negative durations, zero-duration source clips
when the target differs, key-time collisions caused by compressing the timeline, and any other
invalid candidate without mutation. The Lua binding returns `true` on success and raises a Lua error
on failure.

```lua
local oneBasedTrackIndex = meshD:addSkeletalTrack(
    oneBasedClipIndex, oneBasedBoneIndex, channelMask)
meshD:updateSkeletalTrackChannels(oneBasedClipIndex, oneBasedTrackIndex, channelMask)
meshD:removeSkeletalTrack(oneBasedClipIndex, oneBasedTrackIndex)
```

Track authoring uses stable bone identity internally; one-based bone indices are resolved only at
the API boundary. `channelMask` must contain at least one of translation `1`, rotation `2`, or scale
`4`, and a clip may contain at most one track per bone. Because canonical type-43 forbids empty
tracks, creation inserts one key at time zero initialized from that bone's local bind TRS. Updating
the mask preserves all stored key values and revalidates them under the newly enabled channels.
Removal deletes the selected track and all its keys. All operations validate and commit atomically.

```lua
local oneBasedKeyIndex = meshD:addSkeletalKey(oneBasedClipIndex, oneBasedTrackIndex, time)
meshD:updateSkeletalKey(oneBasedClipIndex, oneBasedTrackIndex, oneBasedKeyIndex,
    time, tx, ty, tz, qx, qy, qz, qw, sx, sy, sz,
    easing, bezierX1, bezierY1, bezierX2, bezierY2)
meshD:removeSkeletalKey(oneBasedClipIndex, oneBasedTrackIndex, oneBasedKeyIndex)
meshD:moveSkeletalKeys(oneBasedClipIndex,
    {trackIndex1, keyIndex1, trackIndex2, keyIndex2, ...}, timeDelta)
meshD:duplicateSkeletalKeys(oneBasedClipIndex,
    {trackIndex1, keyIndex1, trackIndex2, keyIndex2, ...}, timeDelta)
meshD:retimeSkeletalKeys(oneBasedClipIndex,
    {trackIndex1, keyIndex1, trackIndex2, keyIndex2, ...}, targetStartTime, targetEndTime)
meshD:pasteSkeletalKeys(oneBasedDestinationClipIndex, {
    {hexBoneId, channelMask, sourceTime,
     tx, ty, tz, qx, qy, qz, qw, sx, sy, sz,
     easing, bezierX1, bezierY1, bezierX2, bezierY2},
    ...
}, sourceMinimumTime, insertionTime)
meshD:insertSkeletalKeysRipple(oneBasedClipIndex,
    {trackIndex1, keyIndex1, trackIndex2, keyIndex2, ...}, insertionTime,
    reverseTemporalOrder)
meshD:insertSkeletalEmptyTime(oneBasedClipIndex, insertionTime, duration)
local removedKeyCount = meshD:removeSkeletalTimeRange(
    oneBasedClipIndex, startTime, duration)
```

Insertion requires a unique time inside the clip, samples the current canonical clip first, and
stores the target bone's evaluated local TRS at that time; adding a key therefore does not alter the
existing curve by itself. Keys remain strictly time-ordered. Update may change time, TRS, easing
`0..5`, and Bezier controls; it normalizes a finite nonzero quaternion and atomically reorders the
key when its time changes. Duplicate times, invalid transforms, unsupported easing/Bezier values,
and times outside the clip reject without mutation. Removal is allowed only while the track retains
at least one key.
`moveSkeletalKeys` translates every referenced key by the same finite time delta. Pair indices refer
to the ordering before the move. Duplicate references, out-of-range results, or collisions reject
the candidate without mutation; affected tracks are sorted and the complete animation collection
validates once before one atomic commit.
`duplicateSkeletalKeys` uses the same pre-operation pair contract and copies complete key payloads
into their source tracks at shifted times. Existing keys remain untouched. Duplicate references,
out-of-range destinations, and collisions reject the entire candidate before commit.
`retimeSkeletalKeys` maps the selected keys' source minimum/maximum time interval to the requested
target interval, preserving each selected key's relative position. The target interval must be
finite, positive, and inside the clip; the selected keys must span more than one time. Duplicate
references, out-of-range indices, collisions with unselected keys, and any invalid complete
animation candidate reject the entire operation without mutation.
`pasteSkeletalKeys` accepts detached complete key payloads, so the source clip does not need to
exist or remain unchanged. Each hexadecimal bone ID resolves against the destination skeleton. A
matching destination track must have the same T/R/S mask; an absent track is created with the copied
mask and pasted keys. Source times are offset so `sourceMinimumTime` lands at `insertionTime`.
Unknown bones, incompatible masks, invalid transforms, out-of-range times, duplicate destinations,
or any invalid complete animation candidate raise a Lua error and leave the destination untouched.
The method returns `true` on one atomic commit.
`insertSkeletalKeysRipple` requires a selection with a positive time span. It opens that amount of
space across every track by shifting keys at or after `insertionTime`, then copies the selected keys
with their earliest time aligned to the insertion point. Optional `reverseTemporalOrder` defaults to
`false`; when `true`, the copied keys keep their transform and interpolation payloads while their
relative times are reversed across the selected time span. If the insertion time matches the
selection's latest key time, that endpoint stays at the playhead as the turnaround and is not copied
again; keys after it move to make room for the return segment. The clip duration grows by the opened
span (plus the canonical numerical separation needed between endpoint keys). Duplicate references,
invalid results, and collisions reject the entire candidate atomically.
`insertSkeletalEmptyTime` creates no keys. It grows the clip by the positive finite `duration` and
shifts every existing key at or after `insertionTime` by exactly that duration across every track.
The complete result validates and commits atomically.
`removeSkeletalTimeRange` removes keys in the semi-open interval `[startTime, endTime)`, where the
end is clamped to the current clip duration. Surviving keys at or after the end shift left by the
effective removed duration and the clip shrinks equally. It returns the number of deleted keys and
rejects atomically if any track would become empty or the resulting canonical clip would be invalid.

### 15.1 Articulated-animation authoring

The object also exposes the Mesh V11 rigid-animation authoring API.
Indices returned by this API are one-based, matching the existing Mesh Debug methods. Part IDs are
nonzero, globally unique `uint64` identities within the asset; names are labels, may repeat, and are
not used as file references. Each frame/subset occurrence can have only one Part. Invalid mutations
raise a Lua error with the engine validation message; successful mutations return `true`, except
creation methods, which return their new one-based index, and the initialize/remove-all methods,
which return a count.

```lua
local partIndex = meshD:addArticulatedPart(
    partId, frame, subset, name,
    pivotX, pivotY, pivotZ,
    pivotQX, pivotQY, pivotQZ, pivotQW,
    parentPartId)

local added = meshD:initializeArticulatedParts() -- computes missing IDs and AABB-center pivots
local removedParts = meshD:removeArticulatedParts() -- removes parts and their tracks; clips remain
meshD:updateArticulatedPart(partIndex, name,
    pivotX, pivotY, pivotZ,
    pivotQX, pivotQY, pivotQZ, pivotQW,
    parentPartId)

local clipIndex = meshD:addArticulatedAnimation(name, duration, speed, priority, loop, blendMode)
meshD:removeArticulatedAnimation(clipIndex)
local trackIndex = meshD:addArticulatedTrack(clipIndex, partId, channelMask)
meshD:setArticulatedTrackChannels(clipIndex, trackIndex, channelMask)
meshD:addArticulatedKey(clipIndex, trackIndex, time,
    positionX, positionY, positionZ,
    rotationQX, rotationQY, rotationQZ, rotationQW,
    scaleX, scaleY, scaleZ)
meshD:setArticulatedKeyEuler(clipIndex, trackIndex, time,
    rotationEulerX, rotationEulerY, rotationEulerZ)
meshD:setArticulatedKeyEasing(clipIndex, trackIndex, keyIndex, easing)
meshD:setArticulatedKeyBezier(clipIndex, trackIndex, keyIndex, x1, y1, x2, y2)
```

Inspection return values are:

| Method | Returns |
|---|---|
| `getTotalArticulatedParts()` | Part count |
| `getArticulatedPart(index)` | `partId, frame, subset, name, pivotX, pivotY, pivotZ, pivotQX, pivotQY, pivotQZ, pivotQW, parentPartId`, or `nil` |
| `getTotalArticulatedAnimations()` | Clip count |
| `getArticulatedAnimationName(index)` | Name, or `nil` |
| `getArticulatedAnimation(index)` | `name, duration, speed, priority, loop, blendMode`, or `nil` |
| `getTotalArticulatedTracks(animation)` | Track count |
| `getArticulatedTrack(animation, track)` | `partId, channelMask, keyCount`, or `nil` |
| `getArticulatedKey(animation, track, key)` | `time`, position XYZ, quaternion XYZW, scale XYZ, `easing`, Bezier X1/Y1/X2/Y2, authored Euler XYZ, `hasEuler`; or `nil` |

Channel masks are `1` for position, `2` for rotation, and `4` for scale.
`setArticulatedTrackChannels(animation, track, channelMask)` updates the channels controlled by an
existing track and rejects zero or unknown mask bits. Disabling a channel does not erase its values
from the track's keys, so re-enabling it restores their influence. Adding another key for the same
track and time replaces the previous key. `getTotalArticulatedParts()`,
`getArticulatedPart(index)`, `getTotalArticulatedAnimations()`, and
`getArticulatedAnimationName(index)`, `getArticulatedAnimation(index)`,
`getTotalArticulatedTracks(animation)`, `getArticulatedTrack(animation, track)`, and
`getArticulatedKey(animation, track, key)` provide inspection. The editor can create tracks with
independent channel masks and add or replace keys. `updateArticulatedKey(animation, track, key,
time, ...)` moves and edits an existing key, consolidating a collision with another key at the
same time. `updateArticulatedAnimation(index, name, duration, speed, priority, loop, blendMode)` edits clip
metadata while preserving its tracks. `removeArticulatedKey(animation, track, key)` removes one
keyframe without changing the clip's manually editable duration. The clip duration is automatically
kept at least as large as the greatest key time; a requested shorter duration is clamped.
`removeArticulatedAnimation(index)` removes a clip and all its tracks and keys.
`removeArticulatedParts()` removes all parts/pivots and tracks referencing those parts; clips remain.
Mesh Debug displays key rotation as authored Euler degrees; the runtime converts those values to
the quaternion used for rendering. `getArticulatedKey` also returns the key easing mode, and
`setArticulatedKeyEasing` accepts `0` Linear, `1` Ease In, `2` Ease Out, `3` Ease In Out, or
`4` Smoothstep, or `5` Cubic Bezier. `getArticulatedKey` returns the four Bezier control values
after the easing mode, followed by the authored Euler X/Y/Z values and a boolean indicating whether
those Euler values are present. Existing return values keep their original order. Mesh Debug uses
the authored values instead of deriving Euler angles from the equivalent quaternion, preserving
inputs such as `359.99°` when the asset is reopened. `setArticulatedKeyBezier` changes the curve
controls; X is restricted to `0..1`, while Y may leave that range for overshoot. The easing on a
key controls the transition to the next key; the final key has no outgoing segment.
`parentPartId` establishes a same-frame parent relationship. A child inherits the parent's complete
transform and keeps its own local transform; self-parenting, missing parents, and cycles are rejected.
Part names may repeat in the authoring API, but an attachment source must use a unique part name;
the runtime returns `nil` for an ambiguous articulated-part name.

Loaded `mesh` and `sprite` objects also expose evaluated articulated-part inspection:

```lua
local partCount = character:getTotalArticulatedParts()
local part = character:getArticulatedPartInfo(1)
local pose = character:getArticulatedPartTransform(part.name, "world")
-- pose.position is the transformed mesh origin; pivotPosition is the transformed part pivot.
-- pose.rotation (quaternion), pose.angle (radians), pose.scale and pose.matrix are also returned.
```

The Attachment Editor uses these methods to list articulated parts, preview their clips, and export
`sourceType = "articulated_part"` with the selected `sourcePart`. The attachments plugin evaluates
that part every frame; it does not convert the part into a skeletal bone or alter the mesh asset.

Clip composition modes are `0` for Absolute and `1` for Additive. `getArticulatedAnimation(index)`
returns this mode as its sixth result, after `loop`. Absolute is the default. Additive keys represent
deltas: neutral position is `(0,0,0)`, neutral Euler rotation is `(0,0,0)`, and neutral scale is
`(1,1,1)`.

Loaded `mesh` and `sprite` objects expose the same playback controls for `.msh` and `.spt` assets.
Multiple clips may be active. Absolute position, rotation, and scale are resolved independently:
the highest-priority Absolute clip that provides a channel wins that channel, and a newer clip wins
ties. This lets a lower-priority Absolute clip continue supplying channels omitted by the winner.
All active Additive clips are then applied in increasing priority/start order; the ordering matters
for local quaternion rotation composition.

`playArticulatedAnimation(name, priority, blendDuration, weight)` accepts an optional transition duration
in seconds. During that interval, each channel transitions from the already-composed pose of its
lower-priority/older candidates, or from the base transform when no fallback exists. This also
keeps overlapping crossfades continuous. Position and scale use linear interpolation and rotation
uses quaternion spherical interpolation. The default `blendDuration` is `0`, preserving immediate
playback. `weight` defaults to `1`, is clamped to `0..1`, and controls additive intensity; absolute
clips ignore it. Blend duration and weight are runtime state and are not persisted in the asset.
For an additive clip, blend duration fades its contribution from zero to the requested weight.
Authored Euler rotation is weighted before conversion to the final quaternion, preserving intended
full turns such as `0°..359°`; quaternion-only data falls back to spherical interpolation.

`pause` freezes both clip time and blend progress, `resume` continues them, and `disable` removes
the clip from evaluation. Playback state belongs to each renderizable instance: objects loading
the same cached asset share geometry, parts, and clip definitions, but do not share active clips,
time, pause state, priority, blend progress, additive weight, or seek position.

A non-looping articulated clip invokes the same callback registered by `obj:onEndAnim(callback)`
when it reaches its duration. The callback receives the renderizable object and the articulated
clip name. Looping clips do not emit this completion callback. If multiple active clips finish in
the same update, the callback is invoked once for each finished clip.

Non-looping skeletal base and transient layer clips use that same callback and clip-name argument.
They emit once when normal playback reaches the clamped end pose, including while the mesh is
culled. Replay or seeking backward rearms completion; looping clips, pause, and seek alone do not
emit it.

```lua
car:playArticulatedAnimation("wheel_spin", 10, 0.5, 0.75)
-- priority 10, 0.5-second fade, 75% weight when the clip is Additive
car:onEndAnim(function(object, animationName)
    print(animationName .. " finished")
end)
car:pauseArticulatedAnimation("wheel_spin")
car:resumeArticulatedAnimation("wheel_spin")
car:seekArticulatedAnimation("wheel_spin", 0.5)
local currentTime = car:getArticulatedAnimationTime("wheel_spin")
car:disableArticulatedAnimation("wheel_spin")

local icon = sprite:new("2dw")
icon:load("machine.spt")
icon:playArticulatedAnimation("gear_spin") -- priority 0, immediate transition
```

The runtime advances clip time with the engine's `device->delta`, preserving the engine time-scale
and frame-rate behavior. Easing is evaluated in the articulated track sampler before interpolating
position, rotation, and scale. Cubic Bezier solves its normalized-time X curve before evaluating Y.
Version-1 articulated sections default to Linear.


## Image-based mesh generation

`mbm.generateImageMesh(imagePath, options)` returns `asset, report` on success,
where `asset` is a new `meshDebug` authoring object. Processing failures return
`nil, errorMessage`; malformed Lua argument types and out-of-range integer fields
raise a Lua error. This is a synchronous CPU operation: call when inputs change,
not every frame. It does not save files or create GPU resources itself.

```lua
local asset, report = mbm.generateImageMesh("panels.png", {
    x=40, y=28, cropWidth=232, cropHeight=212,
    width=100, height=100, depth=20, relief=8,
    columns=32, rows=32, lockBorder=true, borderWidth=0.1,
})
assert(asset, report)
assert(asset:save("panel.msh", false, false, true))
-- Keep generated normals and UVs: do not request their recalculation on save.
```

| Option | Default | Meaning |
|---|---|---|
| `shape` | `"rectangle"` | `"rectangle"`, `"ellipse"`, or `"polygon"` |
| `ellipseSegments` | 48 | Ellipse perimeter segments, integer in [8, 128]; ignored for other shapes |
| `holes` | nil | Array of up to 16 simple hole contours, each 3..4096 normalized `{x,y}` points, either winding; strictly inside the outer shape, disjoint and non-nested |
| `contour` | — | Polygon-only array of 3..4096 `{x, y}` points in normalized crop coordinates [0, 1]; either winding accepted |
| `x`, `y` | 0 | Zero-based crop origin in pixels, measured from image top-left |
| `cropWidth`, `cropHeight` | 0 | Crop dimensions in pixels; 0 uses the remaining extent on that axis |
| `width`, `height`, `depth` | 100, 100, 20 | World dimensions; each finite and within [0.001, 1000000] |
| `relief` | 8 | Nonnegative outward relief amplitude, at most 1000000 |
| `columns`, `rows` | 32, 32 | Integers in [1, 255]. Grid-cell counts when `voxelized=true`; otherwise rectangular grid cells per axis or contour refinement density for ellipses/polygons, subject to total budget |
| `voxelized` | false | Enables the editor's Voxel 2.5D effect: sample one height at each grid-cell center; emit a flat two-triangle top and exposed block walls. Cells whose center is outside the contour, inside a hole, or on a fully transparent source pixel are omitted. Uses `columns` and `rows` as cell counts; adaptive refinement and editor simplification/remeshing do not apply |
| `invert` | false | Invert luminance before filtering, groove detection and height mapping |
| `followImage` | false | Adaptive image-guided front triangulation and transition alignment; simplified back only when `backRelief=false`; legacy topology when false. Ignored when `voxelized=true` |
| `twoLevels` | false | Map intensity to low/high plateaus with a smoothstep transition |
| `grooveThreshold` | 0.5 | Processed intensities below this value are grooves; finite [0,1] |
| `grooveTransition` | 0.1 | Intensity interval centered on the threshold for the two-height ramp; finite [0.001,1] |
| `smoothPasses` | 0 | Integer [0,4]; edge-preserving 3x3 filtering passes within the crop |
| `geometryBlurRadius` | 0 | Integer 0..32 crop pixels; geometry-only alpha/mask-weighted box filter after finishing and before topology/border attenuation. Nonzero values require continuous image/manual/mixed height; mesh generation rejects curved, voxelized or two-level modes. Height-map export validates the range but keeps the full source unfiltered. |
| `heightImage` | nil | Optional height-only image path. Nil/empty uses the source image. Ignored in manual mode. Maximum 16,777,216 pixels. |
| `heightImageToRegion` | false | False aligns the map with the whole source image; true fits the whole map to the current crop. Bilinear sampling for different resolutions. |
| `heightBlack`, `heightWhite` | 0, 1 | Finite input endpoints: `0 <= black <= white <= 1`. Clamp/rescale selected height channel to [0,1]. Equal endpoints create a step (input >= point gives 1). |
| `heightCurve` | 1 | Finite exponent [0.1,10], applied after black/white normalization and before inversion/filtering. Manual mode ignores tonal adjustments. |
| `heightChannel` | `"luminance"` | `"luminance"`, `"red"`, `"green"`, `"blue"`, or `"alpha"`; image component used before inversion, filtering and groove mapping. Ignored by manual heights. |
| `heightSource` | `"image"` | `"image"` preserves automatic heights, `"manual"` uses `baseHeight`, `"mixed"` combines image heights with ordered areas; `"curved"` uses radial total thickness (see below) |
| `curvedX`, `curvedY` | 0.5, 0.5 | Curved target center in normalized crop coordinates [0,1] |
| `curvedRadius` | 0 | Circle radius in final mesh-plane units [0,1000000]; 0 selects a point |
| `curvedEdge`, `curvedTarget` | 1, 8 | Total thickness at the contour and target, each finite [0.001,1000000] |
| `curvedSymmetric` | true | Split curved thickness equally around Z=0; false keeps a flat back at `min(curvedEdge,curvedTarget)/2` for the legacy profile, or Z=0 with `curvedNodes` |
| `heightFinishing` | true | Apply areas then brush dabs; false restores the base without deleting edits |
| `curvedPainting` | false | Enable finishing over the curved field, bounded by its thickness range; applies areas and then dabs; inactive during faceting |
| `curvedInterior` | false | Discrete harmonic interior transition; requires `curvedNodes` with zero or one root point, segment or polyline target; incompatible with faceting |
| `curvedFaceted` | false | Automatic planar faceting of the curved point/circle profile or nested convex target chain; convex outer contour required |
| `curvedFacetSectors` | 8 | Integer [8,128], minimum angular sectors; outer polygon corners may add sectors. For ellipses, also replaces `ellipseSegments` while active |
| `curvedFacetRings` | 1 | Integer [1,16], uniform transition bands between contour and center/table |
| `curvedSimplify` | false | Opt-in constrained curved surface simplification, before extrusion; ignored outside curved mode and while `curvedFaceted=true` or `curvedInterior=true` |
| `curvedSimplifyRatio` | 0.5 | Requested fraction of front triangles to retain, finite [0.01,1]; a goal, not a guarantee |
| `curvedSimplifyError` | 0.01 | Maximum additional normalized height error, finite [0.0001,0.25], compared with the dense generated surface |
| `curvedNodes` | nil | Optional hierarchy of targets and independent local regions; absent preserves the legacy profile, an empty table makes the root flat |
| `baseHeight` | 0.5 | Finite normalized base height [0,1], used only in manual mode |
| `heightAreas` | nil | Up to 32 ordered closed contours or open lines with flatten/raise/lower operation and inward transition; see below |
| `heightEdits` | nil | Ordered array of at most 4096 brush dabs; see height painting below |
| `heightTolerance` | 0.03 | Adaptive sampled interpolation-error target as a fraction of relief (endpoint thickness difference for curved mode); finite [0.001,1], constrained by density and sampling |
| `bevel` | false | Enable bevel on a closed extrusion, including concavities and holes (3..128 corners per contour), before editor simplification |
| `bevelRounded` | false | Optional circular segmented bevel profile with smooth normals; inactive when bevel is disabled |
| `bevelSegments` | 4 | Integer 2..8; number of arc segments per selected edge/corner when rounding is enabled |
| `bevelWidth` | 1 | Inset distance / rounded radius in mesh units, finite 0.001..1000000; must fit the conservative contour and thickness bound |
| `bevelFront`, `bevelBack`, `bevelCorners` | true | Select front rim, back rim, and vertical corner cuts independently; only active with `bevel=true` |
| `backRelief` | false | Copy final front relief outward onto the back, including painting and border attenuation; use full front topology on the back |
| `backMirror` | false | Flip back UVs horizontally within its source crop; independent of relief, with no change to front or side UVs; ignored for an open back |
| `backExternal` | false | Flat back with an independent image material; mutually exclusive with other back modes |
| `backTexture` | nil | Image path for backExternal; nil/empty uses original crop. Nonempty paths must decode and contain at most 16 million pixels |
| `backSolid` | false | Flat opaque back with a separate solid-color material |
| `backColor` | 0x808080 | RGB integer 0..0xFFFFFF, encoded as `#RRGGBBFF` when backSolid is true |
| `separateFront` | false | Separate front, back and walls into material subsets while preserving positions and UVs. With `backOpen`, only front and walls are emitted. Low-level option; the editor splits normal-map materials after geometry processing to preserve simplification results |
| `backOpen` | false | Omit back vertices/triangles, retaining front and side walls ending at `+depth/2` |
| `backRemap` | false | Flat back sampling an independent rectangle in the same source image |
| `backX`, `backY` | 0 | Remap rectangle's zero-based top-left source pixel |
| `backCropWidth`, `backCropHeight` | 0 | Remap rectangle dimensions; 0 uses corresponding front crop dimension; rectangle must fit inside the source image |
| `lockBorder` | true | Force the outer perimeter to zero relief; hole edges retain the local relief |
| `borderWidth` | 0.1 | Linear transition width in normalized crop coordinates, [0, 0.5]; 0 pins only perimeter vertices; transition distance is measured in normalized crop coordinates to the actual outer contour (holes do not affect the transition) |
| `sideMode` | `"edge"` | `"edge"`, `"color"`, `"repeat"`, or `"band"` |
| `sideColor` | 0x808080 | Opaque RGB integer [0, 0xFFFFFF], used by color mode |
| `sideTexture` | nil | Optional image path for repeat mode; nil/empty repeats the source crop. Explicit paths are validated and decoded before generating |
| `sideRepeatU`, `sideRepeatV` | 1, 1 | Finite repeats around the whole world-space perimeter / through depth, each [0.1, 64] |
| `sideInset` | 1 | Band width in source pixels, at least 1 and at most the contour-specific limit |
| `sideBandPerpendicular` | false | Band mode only: translate UVs inward perpendicular to each edge in source-pixel coordinates, preserving the tangential coordinate. Separate bands may overlap at corners; translation stops at crop boundaries. Width is limited to half the smaller crop span |
| `sideBandInvert` | false | Band mode only: swap outer/inner UV endpoints across side depth; true places the inner contour next to the front and outer next to the back. Does not change front/back UVs or geometry |
| `maxVertices` | 65535 | Total vertex budget, including back, duplicated side vertices and repetition seams; engine cap remains 65535 |
| `maxTriangles` | 131070 | Total triangle budget |

Without `curvedNodes` and with both `curvedFaceted=false` and `curvedInterior=false`, `heightSource="curved"` preserves the legacy profile: it is linear from the real outer contour to a
movable point or circular plateau. The source image still supplies color/UVs. The
center must lie strictly inside the contour's visibility kernel; the target circle
must be strictly inside the contour. Holes are supported as through-cuts
(see below). Rectangle, polygon, and
polygonal ellipse outlines are supported. Center/radius validation is shared by
synchronous and asynchronous mesh/map generation.

Depth/relief, border attenuation, image-derived heights, height image, inversion,
filtering and two-level detection do not affect this mode. Areas and painted dabs
are inactive unless `curvedPainting=true` and `heightFinishing=true`.
Stored back geometry/material flags are inactive: the back is closed, source-textured,
and controlled by `curvedSymmetric`. `backMirror` and side texture settings still apply.
Swap `curvedEdge` and `curvedTarget` to invert thickness. The option reader still
type-checks supplied fields; shared validation also checks tonal/channel ranges
even though they are inactive.

The native field maps thickness to the existing extrusion pipeline using
`depth=min(curvedEdge,curvedTarget)` and
`relief=abs(curvedTarget-curvedEdge)/(curvedSymmetric and 2 or 1)`.
Consequently report `minHeight`/`maxHeight` retain their meaning as outward front
relief displacements, rather than total thickness. The map PNG instead encodes total
thickness divided by the larger endpoint thickness; requesting an overlay in curved
mode also returns this grayscale thickness map.

Before optional hole cuts, the topology contains a center vertex and, for positive radius, a sampled target ring.
Columns/rows seed its density. Mid-edge/centroid samples drive deterministic ring
refinement up to the requested `heightTolerance`, subject to geometry budgets and a
bounded number of passes. This does not certify a global interpolation-error bound.
A circle is approximated by chords. The editor disables the general post-generation
simplifier for curved meshes; calling that simplifier directly does not preserve
radial/plateau constraints by contract.

**Constrained curved simplification.** `curvedSimplify=true` removes interior
vertices and retriangulates their cavities before front/back/side construction.
It keeps all remaining contour/hole vertices, authored target/local-region outlines (including inserted
points on their segments), legacy center/circle-ring vertices and sampled local
extrema. Retained vertices keep their positions/UVs; normals are recomputed.
A conservative error bound propagates through triangle intersections, relative to
the original dense piecewise-linear surface, avoiding cumulative tolerance drift.
Multiply `curvedSimplifyError` by the total thickness range for the additional
thickness error, or by `relief` for displacement on the front face. This does not
turn the initial sampled `heightTolerance` into a global analytic-field guarantee.
The dense mesh must fit the existing budgets first. The pass may stop before the
requested ratio because of constraints, tolerance, float degeneracy, bounded cavity
size (32 incident triangles), or its 32-pass processing limit. Partial reduction
is successful generation. Ratio/error ranges are checked for active mesh simplification.
Height maps use the original analytic field and are unaffected.

Both sync and async mesh reports then include `curvedSourceTriangles` and
`curvedResultTriangles` (front surface only), `curvedMaximumError` (conservative
normalized error bound, not a measured maximum), and `curvedTargetReached`.
These fields are absent when the pass is inactive; existing `vertices`/`triangles`
still describe the entire final mesh. Async jobs copy all three input options,
report stage `curved_simplify`, and support cancellation during the pass.

**Interior transition.** `curvedInterior=true` computes a discrete harmonic
surface on a constrained triangulation of the piece. `curvedNodes` must be present:
an empty table produces a flat piece at `curvedEdge`; otherwise supply exactly one
root target (`parent=0`, `role="target"`), a point, two-point segment, or open
`shape="polyline"` with 2..128 points. All target points and segments must be strictly
inside the contour and outside holes. Self-intersections, backtracking and touching
boundaries are rejected. Convexity and radial visibility are not required.

In the base interior field, the outer and hole boundaries are fixed at `curvedEdge`,
and every target segment is fixed at its `thickness`. Optional height finishing
is applied afterward and may alter those heights. Positive edge weights equal
inverse edge length in world dimensions. A preconditioned conjugate-gradient solve propagates the heights
only through the mesh interior, without bridging voids. Intermediate heights remain
between the two endpoint thicknesses. This is a resolution-dependent discrete
surface with smooth normals, not a promise of a globally differentiable surface or
linear growth with distance. `columns` and `rows` control base tessellation; its
resolution is not driven by `heightTolerance`. Finishing can add local refinement.
Mesh and height map use the same piecewise linear base field before finishing. Unlike radial/faceted holes, interior holes participate in the solve
and alter nearby heights; a target cannot run through a hole.

Facet mode is incompatible. Simplification and authored transition profiles are
inactive; their saved values remain intact. Closed targets, multiple targets and
local regions are not supported by the interior transition. Symmetric/flat
backs, materials, vertex/triangle budgets, export and asynchronous cancellation
remain supported. Flat back is at Z=0. A failed solve produces an error, not a partial
mesh. Geometry and field preparation happen only on requested generation/map tasks.

**Automatic faceting.** `curvedFaceted=true` uses a coarse, piecewise-planar
surface instead of the radial analytic profile. It supports legacy point/circle
controls and `curvedNodes` chains, on convex outer contours. Chains accept convex
closed targets and an optional terminal point; local regions and lines are rejected.
An empty chain makes the root flat. The shared ray origin is the arithmetic mean of
the innermost polygon vertices, or the terminal point. All polygon corners add rays;
each target boundary retains its authored thickness. The final polygon's interior is
flat. Rings divide each connection linearly; saved smooth/Bézier profiles are inactive.
Moving a target may change triangulation across the chain. Existing hierarchy
containment/size/depth validation still applies. Other height modes ignore the facet
settings. For the legacy profile, existing center,
radius, total endpoint thickness, inversion by swapping endpoints and symmetric/flat
back rules still apply. Radius zero produces a peak; positive radius locates the
vertices of the polygonal central table.

`curvedFacetSectors` seeds angular rays; outer polygon vertices add rays as necessary
to preserve corners. An ellipse is first approximated using that sector count, so
its faceted silhouette can differ from the saved `ellipseSegments` approximation.
`curvedFacetRings` divides the transition into uniform radial bands with linear
endpoint thickness interpolation. Bands can remain coplanar; this is not a prescribed
gemological brilliant cut. Nonplanar strips are split into triangles. Columns, rows,
and adaptive height tolerance do not determine tessellation (their general
argument ranges still apply). The protected simplifier is inactive while faceting
is enabled; its saved settings need not be cleared.

Mesh generation, maps and hole intersections evaluate the same planar field. Holes
subdivide existing facet planes without reverting to a curved analytic surface.
Every output triangle has three independent vertices with its geometric unit normal,
including back and side faces; UVs and material subsets are preserved. The complete
vertex budget therefore includes `3 * report.triangles`, subject to the engine's
65,535-vertex ceiling. The report's displacement conventions remain unchanged.
Exports keep the authored normals. Async jobs copy the three scalar options and
report the `facets` stage during field preparation; cancellation remains cooperative.
Projects omitting the fields use curved geometry and smooth normals without faceting.

**Holes in curved relief.** The existing `holes` option also works with
legacy point/circle profiles and `curvedNodes`. Holes cut both surfaces and create
inner walls at the local thickness; they do not change the analytic height field
or introduce a new thickness target. A hole may contain a virtual control point,
cut a target line, or cross target/local-region boundaries. Controls still obey
hierarchy containment and visibility rules on the complete outer contour, independent
of holes. The original control data remains unchanged.

The existing limits apply: up to 16 simple contours of 3..4096 points, strictly inside
the module, with no touching, overlap or nesting between holes. Polygonal circles,
ellipses and concave holes are supported. Generation inserts cut constraints into
the curved triangulation, removes interior faces and unused points, reconstructs
oriented boundary loops and refines the remaining surface. Excessive numeric proximity
or geometry budgets produce a diagnostic instead of partial/open geometry. Dense
uncut construction and intermediate cuts must fit the budget before simplification.

Inner walls use the existing side material rules, including hole-edge sampling for
`sideMode="band"`. Symmetric relief and flat backs use the same cuts. Protected
simplification retains hole boundary vertices. Height maps are transparent inside
holes and keep the same thickness values on the remaining surface. Async mesh/map
jobs already snapshot `holes`; mesh generation includes a `curved_holes` progress
stage and cooperative cancellation. With no holes, the original topology path is
retained. No additional option or persistence format is required.

**Curved hierarchy.** Optional `curvedNodes` replaces the legacy center/radius
profile. It is an array of at most 32 nodes; every node is an array of 1..128
normalized crop points `{x=..., y=...}`, with these fields:

| Field | Meaning |
|---|---|
| `shape` | Optional: `"polyline"` makes 2..128 points an open target, only with `curvedInterior=true`. Otherwise point count determines geometry as below. |
| `parent` | Required integer: 0 is the outer contour; otherwise the index of an earlier node. Maximum depth is 8. |
| `role` | Required `"target"` or `"region"`. Each closed owner has at most one target and may have multiple local regions. |
| `thickness` | Total target thickness, finite [0.001,1000000], default 8. Validated but ignored for inherited local regions. |
| `profile` | `"linear"` (default), `"smooth"`, or `"bezier"`, controlling the transition from the owner to this target. Validated but ignored on local-region nodes. |
| `bezierPoints` | Number of internal control points, integer 2 (default), 3 or 4. The two endpoints are additional and fixed. |
| `bezier1`, `bezier2` | First two vertical controls, defaults 0 and 1. Each must be finite and within [0,1]; they may cross. |
| `bezier3`, `bezier4` | Additional vertical controls, each defaulting to 1. All supplied controls are validated in [0,1], even when unused or the profile is not Bézier. |

Outside interior transition, one point or two points define a terminal point/segment
target. Three or more points define a simple closed contour. Closed targets must be convex; local regions may
be concave. All nodes must be strictly inside their parent. A target must lie entirely
inside its owner's visibility kernel. Independent local regions cannot overlap,
touch or contain one another; explicitly nested regions are allowed. Holes cut the
radial surface after evaluating virtual controls (see Curved holes above). Invalid
geometry returns a diagnostic instead of a partial mesh.

The root border has `curvedEdge` thickness. A closed target without another target
is a plateau; its children may create further transitions. A local region inherits
its owner's underlying height at its border and transitions to its own target.
Without a target it leaves that underlying field unchanged, apart from any local
children. Sibling order does not change the height field. For each transition the
sample projects to the nearest point on the target; the outward ray finds the owner
border. With normalized progress `t` from that border (0) to the target (1), the
thickness is `borderThickness + (targetThickness-borderThickness)*f(t)`:

- Linear: `f(t)=t` (unchanged default).
- Smooth: `f(t)=t*t*(3-2*t)`.
- Bézier with 2 controls: `f(t)=3*(1-t)^2*t*bezier1 + 3*(1-t)*t^2*bezier2 + t^3`.

With `k=bezierPoints`, the Bézier degree is `d=k+1`; endpoints are `(0,0)` and
`(1,1)` and internal control `i` is `(i/d, bezier_i)`. Equally spaced X coordinates
make X identical to `t`. For 3 or 4 controls, the evaluator uses de Casteljau on the
vertical coordinates. Values remain in [0,1], preserving endpoint thicknesses and
preventing overshoot. Two internal controls also preserve monotonicity; with 3 or 4,
crossed controls can produce rises and falls inside that interval. The profile
belongs to the arriving target, not its owner or siblings. Smooth has zero endpoint
slope in the normalized profile; it does not promise global surface smoothness at
polygon corners or local borders with spatially varying inherited heights.

```lua
curvedNodes = {
    {parent=0, role="target", thickness=8, {x=.5,y=.15}, {x=.5,y=.85}},
    {parent=0, role="region", {x=.1,y=.2}, {x=.4,y=.2}, {x=.4,y=.8}, {x=.1,y=.8}},
    {parent=2, role="target", thickness=3, profile="bezier", bezier1=.15, bezier2=.8,
        {x=.25,y=.35}, {x=.25,y=.65}},
}
```

Node points and segments are inserted into the triangulation before adaptive
refinement, preserving narrow controls. Float precision, geometry budgets, and a
20-pass refinement cap still apply. `heightTolerance` is a sampled normalized error,
not a certified global bound. Hierarchy minimum/maximum thickness comes from the root
and all targets; `depth` is that minimum and `relief` their difference divided by
2 for symmetric thickness, otherwise 1. Reports still measure front relief. Maps
normalize total thickness by the maximum. Asynchronous jobs deep-copy node geometry and profile parameters.
Editor-only `shape` and `name` metadata is persisted in `.imesh` but ignored by the API.

**Image-mesh back controls.**

Bevel controls are shared by synchronous and asynchronous image-mesh generation.
They require a closed flat back and simple disjoint contours (3..128 points per
loop). Concave outlines, holes and unlocked varying front-border heights are
supported. Voxel and curved modes remain unsupported. Width measures the inward
contour offset and rounded radius; convex corners join selected rims with
spherical patches. Reentrant corners retain miter joins. This replaces the old
corner-bisector footprint. The front cap is triangulated inside the inset contour,
and rings follow its boundary height, preserving continuity with variable relief.

`report.bevelMaximumWidth` is the conservative safe width in mesh units (zero
when no bevel edges are active). The bound prevents inset topology collapse and
contour collisions. Front/back widths must fit baseline depth, or actual thickness
for uniform unedited manual height. Excessive widths fail with
`Bevel width exceeds the safe limit: <value>`; requests are never silently clamped.
The editor translates that diagnostic. The bound and mesh are computed on the
worker for asynchronous generation, never by per-frame UI queries.

Front/back bevel faces inherit projected UVs and back remap/mirror/material
settings. Vertical walls use the side material. Repeat mode splits at horizontal
and vertical wrap boundaries, mapping configured repeats around the inset contour
and one tile across each convex corner strip. Hole band walls use edge projection.
Flat profiles use hard normals; rounded profiles and spherical patches use radial
normals. Increasing segments adds geometry and processing cost. Final counts
include all bevel geometry and obey the requested budgets. Report height extrema
describe source relief samples before bevel construction. With `bevel=false`,
legacy generation is unchanged. Height-map export describes the source field,
not the bevel geometry.

`backRelief` and `backMirror` are strict optional booleans accepted by the image
mesh options reader. Their defaults preserve existing geometry and UVs.
Copied relief uses the same XY triangulation and final heights as the front,
with reversed winding and reflected normals. It does not mirror the relief
horizontally. Both budgets include the full back, including adaptive and painted
refinement; enabling this option may reject an otherwise valid flat-back budget.
The report's `minHeight`/`maxHeight` still describe one face's relief amplitude,
not the combined thickness.

`backOpen`, `backRelief`, `backRemap`, `backSolid` and `backExternal` are mutually exclusive.
An open back is intentionally non-watertight. It removes back-only geometry
from both budgets; the side-wall geometry and UVs remain unchanged. A remapped
back retains flat-back topology and positions; UVs map normalized front-shape
coordinates into the independent source rectangle. Mirroring is applied within
that rectangle. No second image or material is created.

These options affect mesh generation only; diagnostic height/overlay PNGs remain
front-field diagnostics. The source texture is still referenced, not copied.

Image-mesh height channels: `heightChannel` applies equally to
`generateImageMesh`, `startImageMesh` and `generateImageMeshMap`. Luminance retains
the existing formula `(0.2126*R + 0.7152*G + 0.0722*B)/255`; individual channels
use their byte value divided by 255, without gamma conversion. Missing alpha is
opaque (1). Channel selection does not alter texture references, UVs or the
color source of the groove overlay. Manual mode uses `baseHeight`; mixed mode
uses the selected channel outside manual areas. Filters, inversion, groove
mapping, manual areas and brush edits retain their existing ordering.

**Height levels.** The selected/resampled input channel is converted
with `t=clamp((input-heightBlack)/(heightWhite-heightBlack),0,1)` then
`pow(t,heightCurve)`. Equal black/white use `input >= heightWhite ? 1 : 0`
instead of division. Values outside the allowed ranges fail validation, even
in Manual mode. The default endpoints and exponent preserve the input channel values.
These options apply to source and separate height images, diagnostic maps and
synchronous/asynchronous mesh generation; colors and UVs are unaffected.
Inversion, smoothing, groove mapping, manual areas, brush edits and border
constraints retain their existing downstream ordering.

**Separate height image.** `heightImage` is shared by the synchronous,
asynchronous and diagnostic-map APIs. The color texture, UVs, groove-overlay
colors and export materials continue to use the original image. The worker copies
the path before starting. Missing/invalid maps fail generation in Image/Mixed
modes; Manual ignores the map, including a missing path.

Alignment uses pixel centers at the endpoints: for whole-image alignment,
`u=(cropX+x)/max(1,sourceWidth-1)` and likewise for Y; fitting a region uses
`u=x/max(1,cropWidth-1)`. These normalized coordinates sample the map at
`u*(mapWidth-1)`, with bilinear interpolation of the selected channel. A
single-pixel map axis is constant. Sampling is onto the original crop resolution;
a larger map does not independently increase mesh resolution. No gamma conversion
or automatic aspect-ratio preservation is performed. Filters and edits retain
their existing order. The temporary decoded height map is freed after sampling.

**Side texture controls.**

`edge` uses stretched-edge UVs and an opaque-texel fallback.
`band` maps each wall from the outer source contour at the front to an inner
contour at the rear. It uses the same image and preserves its alpha, without the
edge mode's fallback. Rectangles inset their edges; ellipses retain their axes
and center with reduced radii; polygon edges are offset and intersected.
The inset must preserve a simple nested contour, edge directions and uncrossed
mapping strips. Overly wide bands fail with the computed limit.
These modes retain one subset unless `backSolid` or `backExternal` is enabled, and do not change geometry.

`color` uses an opaque `#RRGGBBFF` solid-color texture on subset 2.
`repeat` uses the resolved image path on subset 2 (the source image when
`sideTexture` is nil/empty). Source fallback UVs stay within the crop pixel
centers, including when the source is an atlas. Invalid nonempty paths still
return an error. This mode introduces UV seams
at whole repetitions; UVs stay within [0,1], independent of runtime texture
address mode. New perimeter splits are also propagated into front/back triangles
to avoid T-junctions. Repetition may add geometry and exhaust the shared budget.
Without `backSolid`/`backExternal`, subset 1 retains front/back materials. With either mode,
there are three subsets: front (1), back (2), and sides (3), including
edge/band sides. Geometry and front/side UVs remain unchanged; solid back UVs are (0.5,0.5). External back UVs span the entire selected image
between pixel centers, fitted to the shape; `backMirror` reverses U. Empty paths
retain source-crop UVs. External image alpha is preserved. Vertex and index array access in the mesh-debug Lua API is per subset;
consumers must iterate all subsets.
Export stores texture references; it does not copy external images.

```lua
local inner, maximum = mbm.getImageMeshSideContour({
    shape="rectangle", cropWidth=100, cropHeight=100, sideInset=5,
})
-- normalized crop points (x,y); no image decode, mesh or GPU allocation.
-- On failure: nil, errorString, maximumInset (0 if no valid limit was found).
```

The query requires explicit crop dimensions >=2, accepts the shape/ellipse/
polygon options above, and returns the same contour used by generation.
With `sideBandPerpendicular=true`, the query instead returns consecutive endpoint pairs
(one independent inner segment per edge, up to 256 points). The editor draws them as
separate segments, not as one closed contour. The C++ query requires capacity >=256
for this mode (>=128 otherwise), and enough room for twice the contour vertex count
(or the contour vertex count for ordinary mapping). Capacity 8192 handles every supported contour;
insufficient capacity returns an error without copying output. Each endpoint is clipped along its normal to the
crop; width is limited to half the smaller pixel span. Geometry generation uses the
same normal translation and keeps front/back materials and geometry unchanged.

For the default contour mapping, its maximum is a conservative limit preserving topology, not a promise that
arbitrarily complex polygons can inset by one pixel. Contour preview queries
should run only when their inputs change.

Asynchronous generation:

```lua
local job, err = mbm.startImageMesh(imagePath, options)
assert(job, err)
-- Poll from onLoop; keep job reachable until finished. Do not busy-wait.
local status = job:getStatus()
-- status.state: "running", "completed", "failed", "cancelled", "consumed"
-- status.progress: estimated fraction [0,1]; status.stage: processing stage
if status.state == "completed" then
    local meshD, report = job:takeResult() -- once; same result types as generateImageMesh
elseif status.state == "failed" then
    print(status.error)
end
-- job:cancel() requests cooperative cancellation before taking the result.
```

`startImageMesh` accepts the same image and options as `generateImageMesh`,
which remains synchronous and unchanged in return shape. Malformed Lua arguments
raise errors; worker-start failure or another active image-mesh worker returns
`nil, message`. Geometry/image validation failures appear in `getStatus().error`
with state `"failed"`. At most one image-mesh worker runs at a time in the Lua
binding; existing completed jobs do not prevent another start.

The job owns copies of the image path, texture paths, contours, holes, areas and
brush dabs. Editing or collecting the source options after start cannot change it.
It runs the CPU generator on a worker without invoking Lua or uploading GPU data.
Take the finished result on the Lua thread, then create previews or export normally.
`takeResult()` returns `nil, message` if unfinished, failed, cancelled or already
consumed; successful consumption returns the `meshDebug` asset and report once.

`cancel()` is nonblocking and cooperative. It requests a stop at a checkpoint,
or discards a completed result that has not yet been taken. Decode/allocation and
other indivisible operations must finish before the next checkpoint. Poll until
the job leaves `"running"`; cancellation never exposes partial geometry. Garbage
collection requests cancellation and joins the worker before freeing its state;
there is no detached worker accessing a closed Lua state.

Progress is monotonic and estimated by stage, not a time-to-completion guarantee.
Stages are `decode`, `heights`, `areas`, `painting`, `topology`, `alignment`,
`refinement`, `surface`, `normals`, `finalize`, and `completed`; unused stages may
be skipped. Polling performs no regeneration or geometry scans. Simplification
and mesh export remain separate operations. For asynchronous PNG previews, use
`startImageMeshMap`, described below.

Height areas (`heightAreas`) use normalized crop coordinates,
with 3–128 points per simple contour, or 2–128 points for an open height line
(`shape="line"`). Each area is an array of `{x,y}` points
with fields `mode` (default `"flatten"`), `height` (default 0.75), `transition` (default 0.02), and `enabled`
(default true). Height and transition are finite [0,1]. For example:

```lua
options.heightSource = "manual"
options.baseHeight = 0.4
options.heightAreas = {
    { {x=.1,y=.1}, {x=.9,y=.1}, {x=.9,y=.9}, {x=.1,y=.9},
      height=.8, transition=.02 },
    { {x=.3,y=.3}, {x=.7,y=.3}, {x=.7,y=.7}, {x=.3,y=.7},
      height=.2, transition=.01 },
}
```

`mode="flatten"` blends toward the target `height`; `"raise"` adds `height * weight`
and `"lower"` subtracts it. Results are clamped to [0,1] after each area. Existing
areas without a mode retain flatten behavior. The weight is the inward transition.

Composition order is image height (including inversion/filtering/two-level mapping),
manual base or curved field, then enabled areas in array order, then brush dabs, then outer
border attenuation and world relief scale. Later areas blend over earlier ones.
Transition is a distance relative to `max(1,min(cropWidth,cropHeight)-1)` pixels:
weight increases linearly from zero at the contour to one that far inside it.
Zero transition assigns the target at every covered pixel, including the edge;
geometry still interpolates source pixels and is constrained by mesh density.
The source texture and UVs remain unchanged. Areas may overlap and extend beyond
the outer shape or across holes, but create geometry only in the module surface.
For closed contours, self-intersections, touching/backtracking edges and negligible
areas are rejected.
A per-call limit of 64 million raster edge evaluations bounds composition cost;
reduce contour points or area sizes if exceeded.

Height lines use `shape="line"` and `lineWidth` (default 0.05, finite [0.001,1]).
Width is the full strip width relative to `max(1,min(cropWidth,cropHeight)-1)`.
Points describe an open path; segments are not connected back to the first point.
Coverage is the union of round-ended segments (distance to the nearest segment
at most half the width), with rounded joins. Self-crossings and repeated points
are allowed; a zero-length segment becomes a disk. All centerline points must
remain within [0,1]; coverage is clipped to the crop and the module geometry.

`height`, `enabled`, ordering and brush composition work exactly as for closed
areas. Transition is measured inward from the strip boundary. If transition is
wider than the radius, even the center does not reach the target height. Lines
share the limit of 32 areas, 128 points each and 64 million edge evaluations.
Closed areas may optionally specify `shape="polygon"`, `"rectangle"` or
`"ellipse"`; these labels retain the existing closed-contour treatment.

```lua
options.heightAreas = {
    { {x=.2,y=.3}, {x=.5,y=.7}, {x=.8,y=.3},
      shape="line", lineWidth=.05, height=.2, transition=0 },
}
```

`"image"` applies enabled areas; switching from mixed to image
keeps them active. Use `heightFinishing=false` to disable the entire finishing
stage, or disable individual areas. `"manual"`
ignores image brightness, inversion, smoothing and two-level detection; its mesh
refinement also ignores the image threshold/transition settings. `"mixed"` applies
areas over the processed image. Both generation and grayscale preview use the
same composed raster, including local adaptive refinement when `followImage=true`.
The blue overlay remains an image-detection diagnostic and does not display areas
or brush corrections (the editor hides it in Manual mode). Editor-only area
metadata `name` is ignored by the native API. `shape="line"` selects an open
centerline; `"polygon"` (default), `"rectangle"` and `"ellipse"` use the supplied
points as a closed polygon rather than generating a primitive.

**Painting over curves.** With `heightSource="curved"` and
`curvedPainting=true` and `heightFinishing=true`, areas then brushes compose after the radial/hierarchical
or interior field. Normalized height 0 maps to the minimum authored thickness and
1 to the maximum; this interpretation also applies to inverted profiles. Targets,
outer borders and hole rims may change height, but holes remain cut out. Symmetric
extrusion and a flat back retain their respective distribution rules. Equal minimum
and maximum thickness makes finishing a no-op. Removing `heightEdits` removes
brush corrections but retains enabled areas. Remove both `heightEdits` and
`heightAreas`, or disable `heightFinishing` or `curvedPainting`, to restore the base
curve. Disabling either flag preserves the stored edits.
Faceting keeps finishing inactive to preserve planar faces. Geometry first
approximates the base curve, then refines edited areas locally; optional curved simplification operates on that final surface. The
editor's original/simplified comparison uses identical painting on both meshes.
The raster base is evaluated in a bounding rectangle covering areas and strokes,
with a margin for interpolation and smoothing. Cancellation and existing painting/geometry budgets still apply.

Height painting (`heightEdits`) is shared by `generateImageMesh` and
`generateImageMeshMap`. Each dab requires `{x, y, radius, strength, height, mode}`.
`x` and `y` are normalized crop coordinates [0,1]; `radius` is [0.001,1] times
`max(1, min(cropWidth,cropHeight)-1)` pixels, with a minimum radius of half a pixel.
`strength` and target `height` are finite [0,1]. Modes are `"raise"`, `"lower"`,
`"flatten"` and `"smooth"`. Dabs run in array order after automatic filtering and
two-level mapping and height areas, before relief amplitude and border attenuation. They use a
smooth radial falloff and clamp heights to [0,1]. Raise/lower add/subtract strength;
flatten blends toward the target; smooth blends toward the local 3x3 mean using
a snapshot of each dab (no scan-order bias). The final painted float raster is interpolated in cells touching changed pixels;
a dilated mask blends back to the automatic field around that area. Sampling far
from the correction stays unchanged. With two levels, painted heights within
0.0001 of an endpoint are snapped to that plateau, matching normal classification
and avoiding tilted normals on tiny near-flat faces. Tiny features remain constrained by source pixels and mesh density.
With `followImage=true`, transition alignment reads the corrected float height
field when painting has an effect. After alignment and diagonal optimization,
local conforming edge splits check painted cells and the surrounding transition,
using half-pixel probes, triangle centroids and edge midpoints. The local sampled
error target is `min(heightTolerance, 0.02)`; a 1/16-source-pixel edge-length floor
and the existing geometry budgets bound refinement. This is not a continuous
error guarantee or a limit on later simplification. Paint with zero net correction
keeps the unpainted topology path. With `followImage=false`, density remains
controlled by `columns` and `rows`.
The contour clips the exported surface; painting never creates holes or changes UVs.
The blue groove overlay still shows automatic threshold detection, not manual paint.

Invalid numbers/counts are rejected. Painting has a per-build budget of 64 million
bounding-box pixel operations (smooth counts nine per pixel); exceeding it returns
`nil, message` rather than an incomplete asset/map. This CPU pass is synchronous.

The generated material is matte (zero specular color and power).
The origin is at the center of the base block. +Y points upward. The front faces
-Z at `-depth/2 - height`; the flat back is at `+depth/2`. With `backRelief=true`,
the back is at `+depth/2 + height`, so the thickness is `depth + 2*height`.
Height uses bilinear
sampling of encoded RGB luminance (`0.2126 R + 0.7152 G + 0.0722 B`), without
linear-light conversion. Optional filtering and two-height remapping happen before
relief amplitude and border attenuation. Alpha does not create holes or alter height. Front and
back use the original crop (including its transparency, unless remapped), and by default side walls stretch
opaque boundary texels through the depth. If a wall segment crosses transparent
texels, its four UVs use one nearby texel having the maximum alpha found within
the crop. Thus a crop containing opaque pixels produces opaque fallback walls;
constant UVs prevent interpolation through another transparent gap. A crop with
only partial transparency retains that maximum alpha, and a fully transparent
crop remains transparent. This changes texture sampling only, not geometry or
front/back UVs. UVs sample pixel centers to avoid adjacent panels at the border.
The fallback lookup is allocated lazily, takes linear work in crop pixels, and
uses four bytes per crop pixel (at most 64 MiB).

With `followImage`, a bounded post-alignment pass tests diagonal flips against
height samples shared by both candidate triangulations. It preserves aligned
threshold edges and only accepts error reductions that do not worsen the pair's
minimum XY triangle quality in world dimensions. Without `twoLevels`, additional
near-extreme contours (0.0001 and 0.9999 processed intensity) capture ramp plateaus;
these may increase geometry counts. This is local optimization, not a guaranteed
maximum-error bound.

When `followImage` and `twoLevels` are both enabled with nonzero relief, plateau
faces take priority when averaging shared front vertex normals. A face is a
plateau when all three mapped corner levels are at least 0.9999 (top) or at most
0.0001 (floor), measured before border attenuation. A vertex incident to plateau
faces uses their average unit normal; other vertices retain the ordinary average.
This preserves plateau shading without duplicating vertices or introducing seams
that constrain simplification. Positions, UVs, indices and geometry counts do not
change; transition shading also changes through the shared normals. Plateau
weighting applies only to the shared front normals in this mode. A copied relief back
uses the reflected front normals, including plateau preservation.

The source image must be decodable by the bundled stb loader and contain at most
16,777,216 pixels. Topology and geometry limits are checked before decoding. Oversized grids,
out-of-bounds crops, nonfinite values and invalid dimensions fail explicitly.
`report` contains `vertices`, `triangles`, `minHeight`, and `maxHeight`; heights
are sampled vertex displacements after inversion and border treatment.

The generated mesh references the resolved original image, which is **not copied**.
Keep it available on the engine's asset paths when loading exported meshes.
The [Image Mesh Editor](image-mesh-editor.md) provides editable contours and holes,
manual height areas and painting, project persistence, undo/redo, preview,
simplification, and individual/batch export with optional portable textures.

Each polygon contour must be simple, without touching edges or crossings; holes
are supplied separately through the `holes` option. Consecutive
forward collinear points are removed; duplicate/near-duplicate points, backtracking,
nonfinite coordinates and negligible area are rejected. Ellipses are approximated
by an inscribed polygon with `ellipseSegments` sides and an initial triangle fan
from its center. Generic polygons use ear clipping to respect concavity;
shared midpoint refinement preserves the boundary and produces conforming triangles.
With `followImage=false`, `columns`/`rows` scale the refinement metric for these shapes: final front edges
have squared length at most approximately 2 after multiplying normalized X/Y deltas
by those resolutions. This is not a rectangular cell count for polygons. Exceeding
the total budget rejects generation instead of silently reducing quality. Budget
errors identify the exceeded resource(s), effective limit(s), and lower-bound
counts already required, including front/back/sides. Refinement stops early, so
these counts are not estimates of the final requested geometry. The Image Mesh
Editor derives `maxTriangles = 2 * maxVertices`; direct API callers may still
supply an independent triangle budget.

With `followImage=true`, the initial contour triangulation is refined by sampled
height interpolation error. Longest-edge splits are shared with adjacent faces;
local Delaunay flips improve triangle shape before each refinement pass. Samples
include triangle centers, edge midpoints, and a crop lattice capped at twice the
requested columns/rows. Regions that are sufficiently flat keep larger faces.
Columns/rows bound subdivision density, rather than forcing uniform cells;
`heightTolerance` is a target over those samples, not a global certified error bound.
Features below the sampling scale may need higher columns/rows.

After refinement, edges are inserted along processed-image isovalues: the threshold
for continuous relief, or both ends of the two-height transition. Shared edge
intersections are solved against the filtered image. Eligible closed flat backs without
holes use the original contour corners (two triangles for a quadrilateral), with side
strips retriangulated to match while retaining all front samples. This optimization also
applies when `followImage=false`. Repeated side textures and transparent edge-texture
crops retain their seams. If reduction is unsafe, the generator retains boundary-only
back triangulation where possible, or the full front topology as a fallback. Copied
back relief and holed modules retain the front topology.
Sharp transition fragments may legitimately be small. All final vertex/triangle
budgets include back and walls; insufficient budgets still return an error.
Filtering and thresholding cannot infer real depth from painted lighting or create holes.

`mbm.generateImageMeshMap(imagePath, options, outputPngPath, overlay?)` writes a
cropped RGBA PNG and returns `true`, or `nil, errorMessage` on processing failure.
Malformed argument types still raise Lua errors. It shares image decoding,
inversion, filtering, two-height mapping and border attenuation with the mesh
operation. With `overlay=false` (default), RGB contains normalized relief in
[0,255], before multiplication by the `relief` world amplitude; alpha is opaque
inside the contour and zero outside. With `overlay=true`, pixels below the
threshold are tinted blue over the original colors, preserving source alpha;
the overlay depicts classification, not the border attenuation. Both images use
the same rectangle/inscribed ellipse/simple polygon contour as the generator.

Map generation performs no mesh/GPU allocation and ignores mesh budgets and
refinement density, so it can diagnose settings that exceed mesh budgets. It
writes the supplied output path; use a separate temporary file, not the source
image. Call only when inputs change or explicitly requested.

`mbm.startImageMeshMap(imagePath, options, outputPngPath, overlay?)`
returns a job with the same `getStatus()` / `cancel()` lifecycle as
`startImageMesh`. One map worker and one geometry worker may run concurrently;
a second active map worker returns `nil, message`. Paths and option arrays are
copied before starting. Decode, height processing, rasterization and PNG encoding
run on the worker; texture/GPU loading stays on the calling thread.

After completion, `job:takeResult()` returns `true` once (the PNG is at the requested
path), or `nil, message` when unavailable. Stages additionally include `map` and
`encode`. Use an output file owned exclusively by this job, separate from inputs.
Cancellation during indivisible PNG encoding may leave a file; only consume it
after successful completion. The caller owns output cleanup after the job stops.
Neither cancellation nor garbage collection deletes files or rolls back writes.
The synchronous API keeps its existing behavior.

Both job types support `job:close()`: request cancellation and join before releasing
native state. It is idempotent; other operations on a closed handle raise an error.
Use polling/cancel during interactive work; reserve blocking `close()` for completed
jobs or teardown. A job's output file must not be deleted while its worker can
still write it. The editor uses unique temporary paths, waits for terminal status
before deleting obsolete output, and closes an active job on scene shutdown.

```lua
local job, err = mbm.startImageMeshMap("panel.png", options, temporaryPng, false)
assert(job, err)
-- Later, from onLoop:
local status = job:getStatus()
if status.state == "completed" then
    assert(job:takeResult())
    -- Load temporaryPng as a texture on this thread.
    job:close()
end
```

```lua
local options = {
    shape="ellipse", followImage=true, twoLevels=true,
    grooveThreshold=0.45, grooveTransition=0.12, smoothPasses=2,
    heightTolerance=0.03, columns=48, rows=48,
}
assert(mbm.generateImageMeshMap("panel.png", options, "height-preview.png", false))
assert(mbm.generateImageMeshMap("panel.png", options, "groove-preview.png", true))
local asset, report = mbm.generateImageMesh("panel.png", options)
assert(asset, report)
```

```lua
local asset, report = mbm.generateImageMesh("panel.png", {
    shape="polygon", columns=24, rows=24,
    contour={{x=0,y=0},{x=1,y=0},{x=1,y=0.4},
             {x=0.4,y=0.4},{x=0.4,y=1},{x=0,y=1}},
})
assert(asset, report)
```

C++ callers can use `mbm::generateImageMesh` from `core_mbm/image-mesh.h` with an
empty `MESH_MBM_DEBUG` destination and value-only options/report. Polygon options
borrow `const IMAGE_MESH_POINT *contour` plus `contourCount` only for the duration
of the call; no pointer is retained. On failure,
discard the destination; generation does not promise transactional mutation.

### Portable image-mesh export

`mbm.exportImageMeshTexture(source, outputPNG, minU, minV, maxU, maxV, padding=4)`
decodes an image on the CPU, exports the rectangle needed by the UV bounds and
replicates its edge pixels into a padding border (including alpha). Bounds must
be finite, ordered and within [0,1]; padding is an integer in [0,32]. Source
images are limited to 16 million pixels; padded output to 32 million. Returns `scaleU, scaleV, offsetU, offsetV`
for `newUV = oldUV * scale + offset`, or `nil, error`. Fractional pixel bounds
include neighboring samples required for linear filtering. Work runs only on
explicit export. Padding reduces bleeding; it does not guarantee isolation at
arbitrarily coarse mip levels.

`meshDebug:save(path, recalculateNormal=false, recalculateUV=false, compress=false,
relativeTextures=false, calculateRenderBounds=false, preserveRenderBounds=true)` accepts optional final flags. When
`relativeTextures` is true, primary and
extra material texture references are written as basenames instead of resolving
them to absolute paths. It does not copy images. Existing calls keep their prior
behavior. The image-mesh portable exporter creates adjacent PNG files before
saving with this flag; solid `#RRGGBBAA` references remain unchanged.

When `calculateRenderBounds` is false, an existing persisted render envelope is reused only when
`preserveRenderBounds` is true. An animated mesh without persisted bounds does not perform pose
sampling during an ordinary save. An old mesh can still use section 20 as a read-time render-bounds
fallback when section 49 is absent; saves migrate that envelope to section 49. Set `calculateRenderBounds` to true for an explicit editor save that samples the skeletal
clips and writes `SECTION_RENDER_BOUNDS`. A modified editor asset can set `preserveRenderBounds`
to false to discard an obsolete envelope without paying the sampling cost.

`meshDebug:getRenderBounds()` returns `nil` when the asset has no persisted render envelope;
otherwise it returns `{min={x=...,y=...,z=...},max={x=...,y=...,z=...}}` in local mesh space.
`meshDebug:setRenderBounds(min, max)` validates finite, ordered vector tables and returns a
boolean. Bounds set explicitly in the current authoring session are preserved when saving with
`calculateRenderBounds=true`; `meshDebug:clearRenderBounds()` removes the explicit envelope from
the next save.

`meshDebug:getPhysicsRig()` returns `nil` when the MSH has no `SECTION_PHYSICS_RIG`; otherwise it
returns the embedded version-1 rig payload. `meshDebug:setPhysicsRig(rig)` validates and stages
that payload for the next `save()`, while `meshDebug:clearPhysicsRig()` removes it from the next
save. These authoring methods do not create runtime physics bodies. Bone and socket target IDs
use opaque hexadecimal strings; numeric socket IDs are also accepted when authoring a rig for
compatibility with older Lua callers.

`meshDebug:copySubsetFrom(targetFrame, source, sourceFrame, sourceSubset)` may
copy the first subset into an empty target frame; the target adopts the source
index-buffer mode. Later copies into that frame must use the same indexed or
non-indexed mode.

Mesh Debug saving also writes optional prepared tangent sections for subsets with
a normal-map texture and usable normals/UVs. Valid loaded preparation is preserved;
changed geometry is prepared again before saving. Assets without a normal map do
not require tangents. The OpenGL ES, DirectX 11, DirectX 9 SM3 and Metal 3D shaders consume
prepared tangent data for static normal-mapped meshes with supported lighting shaders.
See `docs/mesh-v11-format.md`, `SECTION_NORMAL_MAP_TANGENTS`.

### Mesh Debug tangent preparation

`meshD:hasNormalMapTangents()` returns a boolean indicating whether the loaded
authoring mesh retains prepared tangent data for at least one frame/subset.
This constant-time, read-only query does not prepare tangents or validate the
geometry signature; retained data may be stale after geometry edits. Mesh Debug
uses it in its Mesh Info table, including unsaved preparation.

`meshD:removeNormalMap()` removes prepared tangents, normal texture slots and
normal-map convention/strength overrides from **all frames and subsets**. It
preserves geometry and other texture roles; image files on disk are not deleted.
Returns `true` when something changed, or `false` when already empty or while
the simplification worker is running. Available even with `USE_NORMAL_MAPPING_3D=0`.
Saving/reopening the stripped asset does not regenerate tangents because neither
normal texture references nor retained preparation remain. Mesh Debug's Normal
map panel exposes this operation with its existing snapshot-based Undo action.

```lua
local report, err = meshD:prepareNormalMap(frame, subset, policy, corners)
-- policy defaults to "preserve"; corners is only allowed for "import".
local report = assert(meshD:prepareNormalMap(1, 1, "generate"))
local report = assert(meshD:prepareNormalMap(1, 1, "import", {
    {x=1, y=0, z=0, sign=1}, -- first triangle's first corner
    {x=1, y=0, z=0, sign=1},
    {x=1, y=0, z=0, sign=1},
}))
```

Frame/subset indices are one-based. The operation prepares private CPU data without
changing public vertex/index arrays, assigning textures, or uploading buffers:

| Policy | Behavior |
|---|---|
| `preserve` | Reuse validated preparation; generate missing or stale bases with MikkTSpace |
| `generate` | Explicitly recalculate the selected subset, even if its existing base is valid |
| `import` | Replace only the selected subset with the supplied per-corner basis |

Other valid prepared subsets retain their bases. Preparation validates the same
source geometry and authoring normal/UV flags used by save, including frame-zero
shared UVs. Explicit requests require a nonempty triangle surface, normals and UVs;
unlike automatic save preparation, missing prerequisites return an error. The mesh
must not be undergoing asynchronous simplification. Degenerate triangles retain the
finite zero-basis fallback and are counted in the report.

Imported tangents must be finite, unit length, orthogonal to each corner's source
normal, and have sign `+1` or `-1`. Supply **one record per expanded triangle corner**,
including duplicates at seams. Triangle lists follow draw index order; fans expand
as `(0,i+1,i+2)` and odd strip triangles swap their first two corners to preserve
winding (these formulas describe zero-based source positions). This is not an array
indexed by unique source vertex. Preserve source triangulation and normals from the bake.

Success returns `{batches, vertices, unusableTriangles, reused}` for the selected
subset. Counts describe the prepared representation; `reused` means its valid cached
basis was retained. On preparation/input-data failure, returns `nil, error` without
replacing the cached preparation. Invalid argument types, policy names, nonpositive
indices or passing corner data outside `import` raise a Lua error. Save persists the
result in optional section 14, even when there is no normal map. The policy is an
action and is not serialized.

The Mesh Debug preparation panel exposes preserve/recalculate and shares the existing
transform Undo snapshot. Its frame/subset selectors use `0` for all (UI only; the
engine API remains one-based). Each frame uses its own subset count. The report
aggregates successful preparations and lists failures by frame/subset; successful
subsets remain prepared when another fails, and one Undo restores the entire action.
Missing mesh normals must be generated with the normals tool before tangent preparation;
MikkTSpace generates tangents, not missing geometric normals. Import uses this API or the intermediate adapter
`normal_map_authoring.importFrame(asset, frame, data, options)` with
`options.normalMapPolicy`, `options.normalMapPrecompute`, and per-subset
`cornerTangents`. Supplied source tangents require an explicit `import` or `generate`
choice. Import plus `importPostProcess` is rejected to avoid applying a basis from
before UV/geometry changes. The direct Blender exporter does not supply these
corner records automatically.

Image Mesh projects accept the optional boolean `normalMapPrecompute` (default false)
in defaults/region overrides for compatibility with existing projects; it is not
exposed as a separate editor checkbox. When this legacy setting is enabled,
the shared build pipeline prepares all
subsets after simplification, for preview and export. Preparation runs on a build or
explicit user action, never continuously while an editor is idle. Preparation alone
does not assign a normal texture. Image Mesh also supports additive `reliefMode="normal"`,
which preserves geometric relief, generates normal textures for the front, inner-band and repeated-texture sides and prepares their tangents automatically,
regardless of `normalMapPrecompute`. Optional `normalMapResidual` (boolean, default
false) switches the front to a signed height-difference bake against the final mesh;
sides remain additive. Each simplification comparison mesh gets its own residual
texture. This editor setting does not change geometry or add a native API.
Project fields and export behavior are described
in [Image Mesh Editor](image-mesh-editor.md#normal-map-relief). These are editor
project settings, not native `generateImageMesh` options. Static lit rendering on OpenGL ES, DirectX 9 SM3,
DirectX 11 and Metal consumes the prepared basis when a normal texture is assigned.

Image Mesh project field `normalMapGeometryBlur` (integer 0..32, default 0) maps to
native `geometryBlurRadius` only when normal mapping, residual detail and basis
compensation are active on a supported continuous surface. Unlike appearance-only
normal parameters, changing the effective radius rebuilds geometry. Disabling a
prerequisite removes height filtering while keeping the saved radius.
An independently enabled triangle target still simplifies the geometry. The
normal-map generator and 2D height preview use original processed height. The
native filter does not require normal mapping and can also be used directly by
other `generateImageMesh` / `startImageMesh` consumers.

Image Mesh persists `normalMapAutomatic` (boolean, default false) and
`normalMapTargetTriangles` (integer 2..100000, default 1000). These are Lua editor
settings, not native options. With the same prerequisites, automatic mode overrides
the effective manual radius without overwriting it. It probes 0/1/2/4/8/16/32 px,
counts all triangles after simplification/remeshing, and selects the first tested
radius meeting the target, or the fewest triangles (smaller radius on ties).
The target is not guaranteed. Appearance-only edits reuse geometry; exports run the
same selection pipeline. See [Image Mesh Editor](image-mesh-editor.md#normal-map-relief)
for cancellation, bounded-search limitations and result reporting.

Automatic mode implicitly enables QEM even when manual simplification
is disabled. The reduction ratio is computed from the target and current triangle
count; manual method/ratio are retained. Selected CGAL planar cleanup and enabled
remeshing run before the target QEM pass. Topology-limited attempts use a bounded
fallback (at most seven QEM attempts per radius); cancellation and other errors
still abort. This behavior is implemented by the editor using the native generation and simplification APIs.

The **Automatic triangle target** section is independent of normal
mapping. For continuous image/manual/
mixed surfaces, `normalMapAutomatic=true` activates target QEM even with
`reliefMode='geometry'`, residual disabled or compensation disabled. Only the
0/1/2/4/8/16/32 radius search requires all normal-map prerequisites; otherwise the
search uses radius 0 only. Manual height separation still requires residual
compensation. Curved/voxel/two-level modes remain unsupported by this target control.

### Mesh Debug tangent snapshots

```lua
local corners, err = meshD:getNormalMapCorners(frame, subset)
```

One-based frame/subset indices. Returns a fresh table of
`{x, y, z, sign}` tangents, one entry per expanded triangle corner in draw order,
including unusable triangles (`sign == 0`). Triangle fans/strips use the same
expansion as `prepareNormalMap(..., "import", corners)`. Corner indices are not
source vertex indices; this preserves different tangents across UV seams.

The operation first ensures a current basis using **preserve** policy: valid
imported/generated tangents are retained, missing or stale tangents are generated.
It does not assign a texture or change positions, normals or UVs. It can update
preparation caches, performs CPU work, and must not be called every frame.
Tables are copies, so editing the returned values cannot mutate the asset.
Returns `nil, error` for preparation failures (including unavailable frame/subset,
missing normals/UVs or an active simplification worker). Non-positive/out-of-uint32
indices and non-integer arguments raise a Lua argument error.

The Image Mesh baker snapshots these corners with the final geometry and uses them
for `normalMapBasis` (optional project boolean, default false). This option takes
effect only with `normalMapResidual` and `reliefMode="normal"`; it projects the target
height-field normal into the final interpolated render basis. It is an editor
setting, not a native `generateImageMesh` option.

### Mesh Debug normal-map settings

```lua
local convention, strength = meshD:getNormalMapSettings(frame, subset)
local ok = meshD:setNormalMapSettings(frame, subset, "-Y", 2.0)
```

Frame/subset indices are required and one-based. Returns and validation follow the
runtime methods above: `"+Y", 1` defaults, `nil`/`false` for missing subsets, errors
for invalid values or indices outside the positive uint32 range. The authoring
setter returns `true` on success. Properties persist in optional MSH section 15,
including without a texture. Resetting to `"+Y", 1` removes the explicit entry.
Copying/reordering/removing frames or subsets preserves their settings. Changing
only settings leaves prepared tangents intact. Loading from a runtime mesh copies
its current shared material settings; saving/reloading preserves the source convention
without converting texture pixels.

Mesh Debug exposes convention and strength in its Normal map panel. Its frame/subset
selectors accept 0 for all (UI only; Lua indices remain one-based). Mixed selections
show the first subset's values with a warning; Apply replaces both values throughout
the selection. Invalid selections apply nothing. Changes use the existing snapshot
Undo, refresh the preview, and persist on save. Changing these controls does not
assign a texture or explicitly regenerate tangents. Selection scans are cached until
selection or asset edits change; applying settings is an explicit action.

### Image-mesh holes

`generateImageMesh` accepts `options.holes = { { {x=.2,y=.2}, {x=.4,y=.2},
{x=.4,y=.5}, {x=.2,y=.5} }, ... }`. Coordinates are relative to the front crop.
The CPU generator validates finite points, simplicity, nonzero area, strict
containment and disjointness, then bridges the rings for triangulation; bridge
edges are internal edges, never side walls. All perimeter loops participate in
refinement and wall generation. Front/back triangles leave openings, with
inward-facing internal walls. `lockBorder` and border distance apply only to the outer contour. Hole edges retain
the sampled relief, and their internal walls extend to that local height.

With holes, the back uses the front topology (including in adaptive mode) rather
than a compact boundary-only back. Both budgets include all walls and vertices.
Back modes, material splitting and normal generation remain supported. Edge,
color and repeat side modes also apply to internal walls. Repeat U runs along
the combined perimeter of all loops. For `band`, the external wall keeps the
band mapping, while internal walls stretch the hole boundary texture with the
existing opaque-texel fallback. `sideBandInvert` affects only the external band.
Height/overlay maps leave hole interiors transparent.

## Optional offline Mesh Audit module

`require "mesh_audit"` (from `editor/`) exposes read-only asynchronous OBJ/OFF and
meshDebug snapshot analysis through the optional `mbm-cgal-audit` process. It is
a Lua module, not a new native `mbm` method. See [Mesh Audit](mesh-audit.md) for
`startFile`, `startMesh`, job status/cancellation, options and the JSON contract.
