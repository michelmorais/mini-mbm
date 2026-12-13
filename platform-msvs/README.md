# Windows Platform — Visual Studio Project Notes

The Windows port uses a pre-configured **Visual Studio 2026** solution located at
`platform-msvs/mini-mbm.sln`. All project files and third-party libraries are
checked into the repository — no additional CMake configure step is needed.

> For cross-compilation via CMake + MinGW on Windows, see the CMake build
> instructions in the [Building the Engine](../README.md#building-the-engine)
> section of the main README. The notes below apply to the Visual Studio workflow.

---

## Prerequisites

| Tool | Minimum version | Notes |
|---|---|---|
| **Visual Studio 2026** | Current stable | Community edition is sufficient |
| **Desktop development with C++ workload** | - | Installs the MSVC x64/x86 build tools |
| **Windows 11 SDK** | 10.0.26100.0 or newer stable | Provides Direct3D 11, DXGI, HLSL compiler headers, and x86/x64 import libraries |

For a new development machine, open **Visual Studio Installer**, choose
**Modify** for Visual Studio 2026, select **Desktop development with C++**, and
confirm that the current MSVC x64/x86 tools and a Windows 11 SDK version at
least 10.0.26100.0 are selected under **Individual components**. The optional
Windows **Graphics Tools** feature is recommended for the Direct3D debug layer
and graphics diagnostics.

Do not install the legacy standalone **DirectX SDK (June 2010)** for the
Direct3D 11 backend. Direct3D 11 headers and libraries are part of the Windows
SDK. That legacy SDK remains relevant only to the existing Direct3D 9/D3DX
configuration.

If the DirectX 9 SDK is installed in a non-default location, set
`MbmDirectX9SdkRoot` in `platform-msvs/mbm-backend.user.props`. DirectX 11 does
not read this property.

---

## Opening the Solution

```cmd
start platform-msvs\mini-mbm.sln
```

Or open **Visual Studio → File → Open → Project/Solution…** and browse to
`platform-msvs/mini-mbm.sln`.

---

## Solution Projects

All projects live under `platform-msvs/`. The Visual Studio solution writes
executables, DLLs, import libraries, and editor scripts to
`platform-msvs\Debug\` or `platform-msvs\Release\`. The separate CMake/MinGW
workflow uses the `bin/` and `libs/` directories described below.

| Project name | Directory | Description |
|---|---|---|
| **mini_mbm** | `mini-mbm/` | Main executable — Windows entry point, links the engine library and all enabled plugins |
| **mini-mbm-lib** | `mini-mbm-lib/` | Core engine static library (rendering loop, Lua manager, plugin registration) |
| **mini-mbm-launcher** | `mini-mbm-launcher/` | Launcher executable with script browser dialog — shown when the engine starts without a scene argument |
| **mini-mbm-dev** | `mini-mbm-dev/` | Development / editor build — includes built-in Lua editors; optional plugins depend on their build flags |
| **core_mbm** | `core_mbm/` | Foundational engine library (device, scene, input, camera, animation, audio) |
| **lua5.4** | `lua5.4/` | Lua 5.4.1 static library |
| **lsqlite3** | `lsqlite3/` | SQLite3 Lua bindings (used by the Asset Packager) |
| **ImGui** | `imGui/` | Dear ImGui plugin with DirectX 9, DirectX 11, OpenGL 3, and Win32 backends — powers all built-in editors |
| **box2d** | `box2d/` | Box2D 2.4.1 with optional LiquidFun particles |
| **box2dLiquidFun** | `box2d-liquid-fun/` | Compatibility facade forwarding to `box2d.dll` |
| **bullet3d** | `bullet2.8/` | Bullet 2.84 3D physics plugin |
| **tilemap** | `tilemap/` | Tiled tile-map plugin |
| **tiny_obj_loader** | `tiny-obj-loader/` | Tiny OBJ mesh loader library |
| **plugin-helper** | `plugin-helper/` | Shared utilities for plugin development (Lua shader bindings, class identification) |
| **interaction-animation-runtime** | `interaction-animation-runtime/` | Lua runtime DLL for `require "interaction_animation_runtime"` |
| **mesh-morph-transition** | `mesh-morph-transition/` | Optional runtime coordinator DLL for `require "mesh_morph_transition"`; enable with `/p:USE_MESH_MORPH_TRANSITION=true` |
| **attachments** | `attachments/` | Attachments and constraints runtime DLL for `require "attachments"` |
| **distribution** | `distribution/` | Asset packaging DLL — AES-128-CBC encrypted SQLite archive library |
| **distribution_exe** | `distribution-exe/` | `distribution.exe` CLI — packs/extracts `.asset` files; called by `package-game.bat` |
| **libTest** | `libTest/` | Unit and integration test library |

---

## Selecting the Graphics Backend

The shared defaults are controlled by `platform-msvs/mbm-backend.props`, which is
imported by every project in the solution. To switch without modifying those defaults,
set the `<MbmBackend>` property in `platform-msvs/mbm-backend.user.props`:

```xml
<!-- DirectX 9 -->
<MbmBackend>DirectX9</MbmBackend>

<!-- DirectX 11 (default for Release) -->
<MbmBackend>DirectX11</MbmBackend>

<!-- OpenGL ES 2.0 (default for Debug) -->
<MbmBackend>OpenGLES</MbmBackend>
```

Default assignments:

| Configuration | Default backend |
|---|---|
| `Debug\|Win32` | **OpenGL ES** |
| `Release\|Win32` | **DirectX 11** |
| `Debug\|x64` | **OpenGL ES** |
| `Release\|x64` | **DirectX 11** |

You can override without editing the file by passing `/p:MbmBackend=DirectX9`,
`DirectX11`, or `OpenGLES` on the MSBuild command line (see below).

The same property sheet also defines the lighting compile-time cap:

```xml
<MbmSupportedMaxLights>4</MbmSupportedMaxLights>
```

Accepted values are `1..4`. This maps to the engine preprocessor define
`SUPPORTED_MAX_LIGHTS`, which controls the compiled supported light count used by
the default light-capable shaders and staging arrays. You can override it from
MSBuild with `/p:MbmSupportedMaxLights=2`.

`MbmUseNormalMapping3D` defaults to `1` and accepts numeric `0` or `1`.
Build with `/p:MbmUseNormalMapping3D=0 /p:MbmSupportedMaxLights=2` to remove
3D normal-map rendering and compile lighting for at most two point lights per draw.
The property maps to `USE_NORMAL_MAPPING_3D` across affected projects. A full rebuild
is required when changing either setting. Asset validation/persistence, explicit
CPU tangent authoring and 2dw normal mapping remain available. The linked engine
reports the setting through `mbm.isNormalMapping3DCompiled()` in Lua or
`mbm::isNormalMapping3DCompiled()` from `core_mbm/render-features.h` in C++.

Build and test one isolated normal-mapping matrix entry from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File platform-msvs/run-normal-map-tests.ps1 -Backend dx11 -Normal 1 -Lights 2 -Output build/normal-windows/dx11-on-2
```

The output directory must be new. The script builds `libTest` and `mini_mbm`
with matching libraries and per-project intermediate directories, disables the
missing-file picker, then runs the Python regression suite. It defaults to
Debug x86 and requires DX11 debug-layer and post-teardown lifecycle markers.
Use `-Backend dx9`, `-Normal 0`, and `-Lights 1..4` for the other entries;
DX9 requires its existing SDK setup; the native resource suite explicitly checks
SM3 device capabilities and selected `vs_3_0`/`ps_3_0` profiles. The DX9 runner
also executes `--normal-map-sm2-test` in a separate process: forced SM2 profiles,
actual bytecode and unlit pixel/resource checks, plus the expected default-lighting
capacity failure. This is not functional SM2 lighting or a real SM2 device test.
`-Configuration Release` is supported but
does not establish DX11 debug-layer acceptance. Python 3 (`py -3`) is required;
pass `-Python` for a different interpreter or `-MSBuild` for an explicit tool path.
The execution-policy override applies only to this PowerShell process.
Add `-SkeletalParity` to include native synthetic/Lorekeeper LBS/DQS CPU/GPU
position/normal comparisons. With prebuilt binaries, the Python runner accepts
`--skeletal-parity`. All four case markers are required; DX11 Debug also requires
debug-layer and post-teardown lifecycle markers for this step. This is numerical
deformation coverage, not skeletal normal-map material/render integration.
Add `-Dx11Failure` (DX11 only) to run 20 recovery cases: 15 mapped COM creation
failures and five constant-buffer `Map` scenarios; prebuilt Python runs accept
`--dx11-failure`. ON tests recovery and warm reuse; OFF requires no mapped
creation calls. Debug runs also require debug-layer and lifecycle markers.
This covers static single-batch resources plus rollback in a second batch of
one subset and across two subsets. It does not cover compiler failures or device
loss. Each case also compares 64x64 offscreen RGBA pixels after recovery with an
independent fault-free reference. `Map` coverage includes matrices, lighting and
normal settings, plus lighting/normal settings in the second subset. Each fault
is repeated before fallback/retry; buffers remain allocated and successful maps
must be unmapped exactly once. A second-subset failure preserves the first
subset's pixels. OFF still exercises matrix/light failures and requires no
normal-settings mapping. The runner requires all 20 resource/pixel markers and
five `Map` markers; use a matching rebuilt `libTest`. Reference/recovered RGB PPM images
are saved under `results/fixtures/pixels-*-{reference,recovered}.ppm`.
Build arguments/logs and `results/report.json`, test logs and PNGs remain under
the chosen output directory. [Normal mapping](../docs/normal-mapping.md#validation-scope)
describes the validated Windows DX9 SM3/DX11 Debug x86 configurations and the
Linux/macOS coverage. Windows Release performance, actual device loss and broader
fault injection are outside that validation scope.

## Missing Asset File Picker Policy

The Visual Studio engine/editor build enables the missing-file picker by default.
This is useful when developing the engine or preparing an engine setup: a moved
texture, mesh, sprite, shader, or other asset can be located interactively.

For a game build intended for publication, disable it so the shipped game never
opens a development-only file picker when an asset is missing:

```cmd
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Release /p:Platform=x86 /p:MbmMissingDialogForFiles=false /m /v:minimal
```

To explicitly enable it for an engine/editor build, use:

```cmd
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Debug /p:Platform=x86 /p:MbmMissingDialogForFiles=true /m /v:minimal
```

The corresponding CMake/MinGW option is
`-DUSE_MISSING_DIALOG_FOR_FILES=1` or `=0`.

---

## Build Configurations

The solution exposes four configurations:

| Configuration | Platform | Notes |
|---|---|---|
| `Debug` | `Win32` (x86) | Debug symbols, no optimization. OpenGL ES backend by default. |
| `Release` | `Win32` (x86) | Full optimization. DirectX 11 backend by default. |
| `Debug` | `x64` | Debug symbols. OpenGL ES backend by default. |
| `Release` | `x64` | Full optimization. DirectX 11 backend by default. |

---

## Building from the Command Line (MSBuild)

```cmd
rem Debug (whole solution, x86)
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Debug /p:Platform=x86 /m /v:minimal

rem Release
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Release /p:Platform=x86 /m /v:minimal

rem Override backend
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Release /p:Platform=x86 /p:MbmBackend=DirectX9 /m /v:minimal

rem DirectX 11 backend
msbuild platform-msvs\mini-mbm.sln /t:core_mbm /p:Configuration=Debug /p:Platform=x86 /p:MbmBackend=DirectX11 /m /v:minimal

rem Build a single project
msbuild platform-msvs\core_mbm\core_mbm.vcxproj /p:Configuration=Debug /p:Platform=x86 /m
```

> **Note:** Always specify `/p:Platform=x86`. The solution platform names are `x86` and `x64` (not `Win32`). Only 32-bit portaudio binaries are bundled; the x64 platform configuration is not fully supported.

---

## Skeletal Numeric Parity Tests

`libTest` provides native encoded/readback comparison against the shared CPU references for both
Windows graphics backends. Build the selected backend and run its matching command from the output
directory:

```cmd
rem DirectX 9 (explicit backend selection)
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Debug /p:Platform=x86 /p:MbmBackend=DirectX9 /m /v:minimal
cd platform-msvs\Debug
libTest.exe --directx9-skeletal-parity-test

rem OpenGL ES through ANGLE (explicit backend selection)
msbuild platform-msvs\mini-mbm.sln /p:Configuration=Release /p:Platform=x86 /p:MbmBackend=OpenGLES /m /v:minimal
cd platform-msvs\Release
libTest.exe --gles-skeletal-parity-test
```

Each command exercises synthetic and Lorekeeper LBS/DQS positions and normals. All four cases must
report `PASS`, the suite must end with `cases=4 PASS`, and the process must exit with status zero.
The Windows OpenGL ES result is specifically ANGLE coverage and does not replace native OpenGL ES
coverage on Linux.

---

## Post-Build: Copying DLLs

The MSBuild pre-build steps invoke `copy-dlls.bat` automatically for the projects
that need third-party files. It copies the graphics/audio runtime files and the
editor scripts; Lua and plugin DLLs are built by their own solution projects and
are emitted directly into the same output directory.

> **Note:** DirectSound (`-DAUDIO=dsound`) uses a Windows system DLL — no audio
> file needs to be copied.

```cmd
cd platform-msvs
copy-dlls.bat "%CD%\Debug" x32
copy-dlls.bat "%CD%\Release" x32
```

The script sources third-party files from the repository tree. Re-run it only
when staging an output directory manually; adding a plugin does not require
adding a second copy rule because the plugin target writes its DLL to `OutDir`.

---

## Output Locations

| Artifact | Path |
|---|---|
| Debug executable | `platform-msvs\Debug\mini_mbm.exe` |
| Release executable | `platform-msvs\Release\mini_mbm.exe` |
| Debug DLLs/import libraries | `platform-msvs\Debug\` |
| Release DLLs/import libraries | `platform-msvs\Release\` |

---

## Game Delivery — Distribution Packages

Two packaging paths are available. Both produce the same staging folder
(`<GameName>.GameDir\`) containing the renamed executable, runtime DLLs, game
assets, and a `launch.bat`. From that folder you can optionally produce a
one-file NSIS installer (`.exe`), a Windows Installer package (`.msi` via WiX),
or a portable ZIP archive.

The writable save-file directory (`%APPDATA%\<GameName>\`) is computed by the
delivery binary at startup and exposed to Lua via `mbm.doCommands('get_save_dir')` —
the same API used on Linux and macOS.

---

## Building Just the Engine with CMake / MinGW

For a distributable installer containing the engine and editors, see
[Distributing the Engine and Editors](#distributing-the-engine-and-editors).

Use this when you want to develop or test the engine itself — no game assets or
packaging needed.  The build outputs `mini-mbm.exe` plus `mini-mbm-dev.exe` (the editor launcher) and
all plugin `.dll` files into `bin\debug\windows_x86\` or `bin\release\windows_x86\`.

MinGW runtime DLLs (`libgcc_s_*.dll`, `libstdc++-6.dll`, `libwinpthread-1.dll`),
the audio backend DLL (`portaudio_x86.dll`), the graphics backend DLLs
(`D3DCompiler_47.dll`; `libEGL.dll` + `libGLESv2.dll` for OpenGL ES), and the
`editor\` folder of Lua scripts are staged automatically by the shared
`mini-mbm-runtime-assets` CMake target. Both `mini-mbm` and `mini-mbm-dev`
depend on this target, so no manual copying is required.

```cmd
mkdir build
cd build

cmake .. -G "MinGW Makefiles" ^
    -DPLAT=Windows -DUSE_ALL=1 ^
    -DAUDIO=portaudio ^
    -DCMAKE_BUILD_TYPE=Release

mingw32-make -j%NUMBER_OF_PROCESSORS%
```

For a Debug build:

```cmd
mkdir build
cd build

cmake .. -G "MinGW Makefiles" ^
    -DPLAT=Windows -DUSE_ALL=1 ^
    -DAUDIO=portaudio ^
    -DCMAKE_BUILD_TYPE=Debug

mingw32-make -j%NUMBER_OF_PROCESSORS%
```

To select the graphics backend explicitly, add one of:

| Flag | Backend |
|---|---|
| `-DUSE_DIRECTX9=1` | DirectX 9 (adds `D3DCompiler_47.dll`) |
| `-DUSE_DIRECTX11=1` | DirectX 11 backend (Windows SDK; generated default material lighting, skeletal animation, render-to-texture, particles, geometry, and RGB/RGBA texture sampling are available) |
| `-DUSE_OPENGL_ES=1` | OpenGL ES emulation (adds `libEGL.dll`, `libGLESv2.dll`) |

After the build, run the engine directly from the repo root:

```cmd
rem Run a specific Lua script
bin\release\windows_x86\mini-mbm.exe editor\scene_editor2d.lua

rem Open the dev launcher (ImGui tool selector — same as the MSVS mini-mbm-dev project)
bin\release\windows_x86\mini-mbm-dev.exe
```

> **Tip:** CMake stages the editor folder and the enabled third-party runtime DLLs
> through `mini-mbm-runtime-assets`. `copy-dlls.bat` is for the Visual Studio
> output; plugin DLLs are produced by their build targets and are included by
> the CMake Windows delivery step.

---

## Adding a Lua Plugin

A desktop Lua plugin is a shared library loaded by `require`. Keep the plugin
name consistent across the CMake target, DLL filename, Lua entry points, and
the Lua call:

```text
target:  interaction_animation_runtime
DLL:     interaction_animation_runtime.dll
Lua:     require "interaction_animation_runtime"
entry:   luaopen_interaction_animation_runtime
```

When `USE_MESH_MORPH_TRANSITION=true`, the mesh morph transition plugin is built as
`mesh_morph_transition.dll`.
Requiring it returns the transition API directly; the DLL embeds the coordinator
and its plugin hook advances active transitions after the Lua scene loop.

For a new plugin:

1. Add its source directory and target-name variables in the root
   `CMakeLists.txt`.
2. Add `add_subdirectory(...)` under the appropriate `USE_*` and platform
   guards. Lua plugins normally require `USE_LUA`.
3. In the plugin `CMakeLists.txt`, use `SHARED` on desktop platforms and keep
   `CMAKE_SHARED_LIBRARY_PREFIX` empty so the DLL name matches `require`.
   Link the plugin against `LUA_LIBRARY`, `CORE_MBM_LIBRARY`, and
   `PLUGIN_HELPER_LIBRARY` when those symbols are used.
4. Export both `luaopen_<name>` and `luaopen_lib<name>` when compatibility with
   both `require "<name>"` and `require "lib<name>"` is desired.
5. If the executable can start before the DLL is built, add a target dependency
   from `mini-mbm` and `mini-mbm-dev` to the plugin target. This is needed for
   dynamically loaded Windows plugins.
6. For the Visual Studio solution, add the project to the solution, set its
   `TargetName` to the Lua module name, and keep its `OutDir` aligned with the
   selected `Debug`/`Release` output directory. `copy-dlls.bat` should not copy
   plugin DLLs from a second location.

The CMake engine distribution collects all `SHARED_LIBRARY` and
`MODULE_LIBRARY` targets recursively, so a new plugin does not need a separate
entry in the installer manifest. Re-run CMake after adding the target, then
build and verify the DLL beside the executable before testing `require`.

---

## Distributing the Engine and Editors

Enable `ENGINE_DISTRIBUTION` to package **mini-mbm-dev** for people who want to
use the engine without cloning this repository or installing a compiler.
The installer opens the editor launcher and includes:

- `mini-mbm-dev.exe`, `mini-mbm.exe`, and the `distribution.exe` asset packager;
- all shared libraries/plugins enabled in this build, plus their runtime DLL dependencies;
- the complete `editor/` scripts and assets, `docs/`, `game-template/`, and license notices;
- Start Menu and Desktop shortcuts, getting-started instructions, and an uninstaller.

### Complete command (MinGW + NSIS)

Run in **Command Prompt (`cmd.exe`)**, from the repository root. The publisher
needs CMake 3.25.1+, the MinGW 32-bit toolchain described below, and NSIS installed
in `PATH`, `C:\Program Files (x86)\NSIS`, or `C:\Program Files\NSIS`.
Recipients only need the resulting setup executable.

Choose **one** of the four configure commands below, then run the common build
command. The explicit `=0` flags reset cached backend/Steam selections when you
reuse this build directory.

```cmd
set "PATH=C:\msys64\mingw32\bin;%PATH%"

rem Option 1: OpenGL ES / ANGLE
cmake -S . -B build\mingw_engine_installer -G "MinGW Makefiles" ^
    -DPLAT=Windows -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_ALL=1 -DUSE_BULLET3D=1 ^
    -DAUDIO=portaudio -DUSE_OPENGL_ES=1 -DUSE_DIRECTX11=0 -DUSE_DIRECTX9=0 ^
    -DUSE_STEAM=0 ^
    -DENGINE_DISTRIBUTION=ON

rem OR option 2: DirectX 11
cmake -S . -B build\mingw_engine_installer -G "MinGW Makefiles" ^
    -DPLAT=Windows -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_ALL=1 -DUSE_BULLET3D=1 ^
    -DAUDIO=portaudio -DUSE_DIRECTX11=1 -DUSE_OPENGL_ES=0 -DUSE_DIRECTX9=0 ^
    -DUSE_STEAM=0 ^
    -DENGINE_DISTRIBUTION=ON

rem OR option 3: DirectX 11 + Steam
cmake -S . -B build\mingw_engine_installer -G "MinGW Makefiles" ^
    -DPLAT=Windows -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_ALL=1 -DUSE_BULLET3D=1 ^
    -DAUDIO=portaudio -DUSE_DIRECTX11=1 -DUSE_OPENGL_ES=0 -DUSE_DIRECTX9=0 ^
    -DUSE_STEAM=1 ^
    -DSTEAMWORKS_SDK_PATH="C:/Program Files (x86)/steamworks_sdk_165/sdk" ^
    -DENGINE_DISTRIBUTION=ON

rem OR option 4: DirectX 11 + Steam + cgal
cmake -S . -B build\mingw_engine_installer -G "MinGW Makefiles" ^
    -DPLAT=Windows -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_ALL=1 -DUSE_BULLET3D=1 ^
    -DAUDIO=portaudio -DUSE_DIRECTX11=1 -DUSE_OPENGL_ES=0 -DUSE_DIRECTX9=0 ^
    -DUSE_STEAM=1 ^
    -DSTEAMWORKS_SDK_PATH="C:/Program Files (x86)/steamworks_sdk_165/sdk" ^
    -DENGINE_DISTRIBUTION=ON ^
    -DMBM_CGAL_BIN_DIR="C:/Users/miche/Documents/mbm-cgal/install-win-x86/bin"

cmake --build build\mingw_engine_installer --target engine-installer --parallel %NUMBER_OF_PROCESSORS%
```

This single build target compiles the required executables and plugins, assembles
the runtime folder, checks DLL dependencies and architecture, and invokes NSIS.
For engine version `7.213.1`, the output is:

```text
build\mingw_engine_installer\mini-mbm-dev-7.213.1-windows-x86-setup.exe
```

The version is read from `include/version/version.h`. The installer defaults to
`%LOCALAPPDATA%\Programs\mini-mbm-dev`, installs for the current user without
administrator privileges, and registers an entry in Windows Settings > Apps.
Keep games/assets outside the installation directory. Uninstall removes the
packaged files and shortcuts, leaving additional user-created files intact.

`mini-mbm-dev.exe` is built with the Windows console subsystem so editor diagnostics
remain visible. The installed shortcuts and the optional post-install launch use
`launch.bat`, which keeps the console open after the editor exits; press a key when
you have finished copying the error output. The game-delivery executable retains
its existing console-free behavior.

Use a fresh build directory; **do not set `GAME_ASSETS_DIR`** for this workflow.
The distribution requires Release, Lua, ImGui, SQLite, Tiled, Box2D and LiquidFun
(`USE_ALL=1` enables these). `USE_BULLET3D=1` adds the optional 3D physics plugin.
The mesh morph transition plugin is disabled by default in the Visual Studio solution; enable it
with `/p:USE_MESH_MORPH_TRANSITION=true` when building the engine and runtime DLL.
Steam is not enabled by `USE_ALL`; it requires a separately supplied Steamworks SDK.
With `USE_STEAM=1`, the package includes the compiled `steam.dll` plugin and the SDK's
`redistributable_bin/steam_api.dll` for x86 (or `redistributable_bin/win64/steam_api64.dll`
for x64). A missing SDK runtime fails configuration. The Steam client itself and a
game's App ID configuration are not part of this package. A script that calls
`require "steam"` will attempt to initialize the Steam API.
Configure one graphics backend at a time. Build variants sequentially, since their
binary output directory is shared. Bundled third-party DLLs are intended for x86 builds;
packaging rejects DLLs whose architecture does not match the compiler target.

To bundle the optional `mbm-cgal` workers used by the mesh editors, add
`-DMBM_CGAL_BIN_DIR=C:/path/to/mbm-cgal/install-win/bin`. The directory must contain
`mbm-cgal-planar.exe`, `mbm-cgal-remesh.exe`, `mbm-cgal-repair.exe` and
`mbm-cgal-audit.exe`; DLLs in that directory are included in the package. For the
supported MinGW32 package, build `mbm-cgal` and its vcpkg dependencies with the
`x86-windows` triplet. The `x64-windows` installation cannot be included in an x86
package. The packaged `launch.bat` sets `MBM_CGAL_FOLDER` so the editors discover
the bundled workers automatically.

### Portable alternatives

These targets need no NSIS installation:

```cmd
cmake --build build\mingw_engine_installer --target engine-stage --parallel %NUMBER_OF_PROCESSORS%
cmake --build build\mingw_engine_installer --target engine-zip --parallel %NUMBER_OF_PROCESSORS%
```

`engine-stage` assembles `build\mingw_engine_installer\mini-mbm-dev.EngineDir\`.
`engine-zip` produces `mini-mbm-dev-<version>-windows-x86.zip` in the build directory.
Open `launch.bat` inside the extracted folder to retain diagnostics after exit, or
run `mini-mbm-dev.exe` directly from an existing terminal.
Each packaging invocation refreshes the staging folder, including changes to editor
scripts and documentation even when no C++ compilation is needed. Missing NSIS or
unresolved runtime dependencies make the installer target fail explicitly.

---

## Game Delivery — Distribution Packages

### Path A — CMake / MinGW (recommended for CI and scripted builds)

Mirrors the Linux AppDir and iOS Xcode packaging workflows. Pass the same three
flags and the build assembles `GameDir\` automatically after `make`.

#### Prerequisites — MinGW toolchain

CMake needs `gcc`, `g++`, and `mingw32-make` on `PATH` before you run
`cmake -G "MinGW Makefiles"`. The easiest way to get them on Windows is via
**MSYS2** ([https://www.msys2.org](https://www.msys2.org)).

> **32-bit vs 64-bit:** `mingw64` and `ucrt64` produce **64-bit (x86_64)** binaries.
> `mingw32` produces **32-bit (i686)** binaries, matching Visual Studio's `Win32`
> platform target. The engine and all bundled third-party libraries are validated
> against the 32-bit build; use `mingw32` unless you have a specific reason to
> build 64-bit.

After installing MSYS2 to `C:\msys64`, open the **MSYS2** shell and install the
toolchain into whichever environment you need:

| Environment | Architecture | Runtime | Recommended for |
|---|---|---|---|
| `mingw32` | **32-bit (i686)** | `msvcrt` | Fully supported |
| `mingw64` | 64-bit (x86_64) | `msvcrt` | 64-bit builds |
| `ucrt64` | 64-bit (x86_64) | UCRT (Win 10+) | 64-bit modern builds |

```bash
# mingw32 environment (32-bit — recommended)
pacman -S mingw-w64-i686-gcc mingw-w64-i686-make mingw-w64-i686-cmake

# — OR — mingw64 environment (64-bit, msvcrt)
pacman -S mingw-w64-x86_64-gcc mingw-w64-x86_64-make mingw-w64-x86_64-cmake

# — OR — ucrt64 environment (64-bit, UCRT)
pacman -S mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-make mingw-w64-ucrt-x86_64-cmake
```

Then add the corresponding `bin\` directory to your **system** `PATH` (once,
permanently) via *System Properties → Environment Variables → Path*:

| Environment chosen | Directory to add to PATH |
|---|---|
| `mingw32` | `C:\msys64\mingw32\bin` |
| `mingw64` | `C:\msys64\mingw64\bin` |
| `ucrt64` | `C:\msys64\ucrt64\bin` |

Or add it for the current terminal session only:

```cmd
rem mingw32 (32-bit — recommended)
set PATH=C:\msys64\mingw32\bin;%PATH%

rem mingw64 (64-bit)
set PATH=C:\msys64\mingw64\bin;%PATH%

rem ucrt64 (64-bit)
set PATH=C:\msys64\ucrt64\bin;%PATH%
```

Verify the setup:

```cmd
gcc --version
mingw32-make --version
cmake --version
```

All three must print a version number before the `cmake -G "MinGW Makefiles"` step
will succeed.

> **Note on the `mingw32-make` name:** The "32" is historical — this executable is
> present in **all** MSYS2 environments including `mingw64` and `ucrt64`. It is not
> related to the target architecture; the compiler determines whether the output
> binary is 32-bit or 64-bit.

#### CMake delivery flags

| Flag | Required? | Description |
|---|---|---|
| `-DGAME_ASSETS_DIR=C:\path\to\assets` | **Yes** (activates delivery) | Absolute path to your game assets folder. Must contain `main.lua`. |
| `-DGAME_NAME="My Game"` | No (default: `mini-mbm`) | Display name — used for the window title, EXE name, and installer. |
| `-DGAME_ASSETS_PASSWORD=secret` | No | If set, assets are AES-128-CBC encrypted (PBKDF2-HMAC-SHA256, 100 000 iterations). Omit for unencrypted packing. |
| `-DGAME_ICON_PNG=C:\path\to\icon.png` | No | Any-size PNG. ImageMagick (`convert`) converts it to `.ico` automatically if found in `PATH` or the standard install location. |
| `-DGAME_ICON_ICO=C:\path\to\icon.ico` | No | Supply a ready-made `.ico` directly (takes priority over `-DGAME_ICON_PNG`). |

#### Complete MinGW + NSIS installer example

Run these commands in **Command Prompt (`cmd.exe`)**, from the repository root.
This requires the MinGW 32-bit toolchain and CMake described above, plus NSIS
installed in `PATH` or `C:\Program Files (x86)\NSIS` / `C:\Program Files\NSIS`.
Replace the game name and assets path; the assets folder must contain `main.lua`.
Use a fresh build directory to avoid cached compiler, backend, or delivery settings.

```cmd
set "PATH=C:\msys64\mingw32\bin;%PATH%"

cmake -S . -B build\mingw_game_installer -G "MinGW Makefiles" ^
    -DPLAT=Windows -DUSE_ALL=1 -DAUDIO=portaudio ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_OPENGL_ES=1 ^
    -DGAME_NAME="My Game" ^
    -DGAME_ASSETS_DIR="C:/path/to/my-game/assets"

cmake --build build\mingw_game_installer --parallel %NUMBER_OF_PROCESSORS%
cmake --build build\mingw_game_installer --target nsis
```

The installer is `build\mingw_game_installer\My_Game-windows-setup.exe`.
The portable staging folder is `build\mingw_game_installer\My_Game.GameDir\`.
If NSIS is missing, the target only prints instructions and leaves the staging
folder available; it does not produce the installer. This packages a game using
the engine; it does not create an engine/editor development installer.

#### Example build

```cmd
mkdir build
cd build

rem Build (portaudio is the default audio backend for Windows)
cmake .. -G "MinGW Makefiles" ^
    -DPLAT=Windows -DUSE_ALL=1 -DAUDIO=portaudio ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_DIRECTX9=1 ^
    -DGAME_NAME="Tower Defense Monster" ^
    -DGAME_ASSETS_DIR="C:\Users\miche\Documents\tower-defense\assets" ^
    -DGAME_ICON_PNG="C:\Users\miche\Documents\tower-defense\propaganda\1024x1024-icon.png"

rem using backend OpenGlEs
rem The required DLLs (libEGL.dll, libGLESv2.dll, d3dcompiler_47.dll) are
rem bundled in the repo at third-party\gles\bin — no external download needed.

cmake .. -G "MinGW Makefiles" ^
    -DPLAT=Windows -DUSE_ALL=1 -DAUDIO=dsound ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_OPENGL_ES=1  ^
    -DGAME_NAME="Tower Defense Monster" ^
    -DGAME_ASSETS_DIR="C:\Users\miche\Documents\tower-defense\assets" ^
    -DGAME_ICON_PNG="C:\Users\miche\Documents\tower-defense\propaganda\1024x1024-icon.png"


rem Enabling steam plugin + asset encryption
rem IMPORTANT: Use forward slashes in -DSTEAMWORKS_SDK_PATH on MinGW.
rem Backslashes are misinterpreted by ld.exe as escape sequences and will
rem cause a "cannot find steam_api.lib: No such file or directory" link error.

cmake .. -G "MinGW Makefiles" ^
    -DPLAT=Windows -DUSE_ALL=1 -DAUDIO=portaudio ^
    -DCMAKE_BUILD_TYPE=Release ^
    -DUSE_OPENGL_ES=1  ^
    -DUSE_STEAM=1 ^
    -DSTEAMWORKS_SDK_PATH="C:/Program Files (x86)/steamworks_sdk_165/sdk" ^
    -DGAME_NAME="Tower Defense Monster" ^
    -DGAME_ASSETS_DIR="C:\Users\miche\Documents\tower-defense\assets" ^
    -DGAME_ASSETS_PASSWORD="agasdOyu86555" ^
    -DGAME_ICON_PNG="C:\Users\miche\Documents\tower-defense\propaganda\1024x1024-icon.png"

mingw32-make -j%NUMBER_OF_PROCESSORS%    :: GameDir assembled automatically
mingw32-make nsis                        :: produces Tower_Defense_Monster-windows-setup.exe
mingw32-make msi                         :: produces Tower_Defense_Monster-windows.msi
mingw32-make zip                         :: produces Tower_Defense_Monster-windows.zip
```

After `mingw32-make`, the staging folder is:

```
build\
    Tower_Defense_Monster.GameDir\
        Tower_Defense_Monster.exe
        distribution.dll              (asset library — required at runtime)
        d3dcompiler_47.dll   (or libEGL.dll + libGLESv2.dll for OpenGL ES)
        box2d.dll  ImGui.dll  ...   (plugin DLLs)
        Tower_Defense_Monster.ico
        launch.bat
        assets\
            Tower_Defense_Monster.asset   ← packed (+ optionally encrypted) archive
```

#### Packaging tools (all optional — `mingw32-make` alone is sufficient for a portable folder)

| Tool | Target | Output | Download |
|---|---|---|---|
| [NSIS](https://nsis.sourceforge.io) | `mingw32-make nsis` | `GameName-windows-setup.exe` | https://nsis.sourceforge.io |
| [WiX v4](https://wixtoolset.org) | `mingw32-make msi` | `GameName-windows.msi` | `dotnet tool install --global wix` |
| [WiX v3](https://github.com/wixtoolset/wix3/releases) | `mingw32-make msi` | `GameName-windows.msi` | GitHub releases |
| (built-in) | `mingw32-make zip` | `GameName-windows.zip` | — no extra tools needed |

If a packaging tool is not found, the target prints the download URL and exits
cleanly; the `GameDir\` folder is always ready regardless.

---

### Path B — Visual Studio solution (`package-game.bat`)

For interactive development builds, run `package-game.bat` from `platform-msvs\`
after building the solution.

#### Prerequisites

| Tool | Required for | Download |
|---|---|---|
| Visual Studio 2026 (built solution) | Everything | - |
| `cmake` in `PATH` | MSI generation | https://cmake.org/download/ |
| [NSIS](https://nsis.sourceforge.io) | `*-windows-setup.exe` | https://nsis.sourceforge.io |
| [WiX v4](https://wixtoolset.org) or [WiX v3](https://github.com/wixtoolset/wix3/releases) | `*-windows.msi` | `dotnet tool install --global wix` |
| PowerShell (built into Windows) | `*-windows.zip` | — |

#### Usage

```cmd
cd platform-msvs

rem Basic usage
package-game.bat "Tower Defense Monster" C:\Users\miche\tower-defense\assets Release

rem With an icon
package-game.bat "Tower Defense Monster" C:\Users\miche\tower-defense\assets Release C:\Users\miche\tower-defense\icon.ico

rem With an icon and asset encryption password
package-game.bat "Tower Defense Monster" C:\Users\miche\tower-defense\assets Release C:\Users\miche\tower-defense\icon.ico mysecret
```

| Argument | Required? | Description |
|---|---|---|
| `%1` Game name | **Yes** | Display name — use quotes for names with spaces |
| `%2` Assets dir | **Yes** | Absolute path to game assets folder (must contain `main.lua`) |
| `%3` Config | No | `Debug` or `Release` (default: `Release`) |
| `%4` Icon `.ico` | No | Path to a Windows `.ico` file |
| `%5` Password | No | If supplied, assets are AES-128-CBC encrypted via `distribution.exe` |

#### What the script produces

The script always assembles the staging folder first, then runs each packaging
step if the required tool is available:

```
<repo-root>\
    Tower_Defense_Monster.GameDir\      ← always produced
        Tower_Defense_Monster.exe
        distribution.dll              (asset library — required at runtime)
        d3dcompiler_47.dll  ...  (runtime + plugin DLLs)
        Tower_Defense_Monster.ico
        launch.bat
        assets\
            Tower_Defense_Monster.asset   ← packed (+ optionally encrypted) archive
    Tower_Defense_Monster-windows-setup.exe  ← NSIS (if makensis found)
    Tower_Defense_Monster-windows.msi        ← WiX  (if cmake + WiX found)
    Tower_Defense_Monster-windows.zip        ← ZIP  (PowerShell, always)
```

All three installers perform a **per-user install** (no UAC prompt):
- **NSIS** installs to `%LOCALAPPDATA%\Programs\<GameName>\`
- **MSI** installs to `%LOCALAPPDATA%\Programs\<GameName>\`, with Start Menu + Desktop shortcuts and an *Uninstall* entry in Settings → Apps
- **ZIP** is a portable folder — extract anywhere and run `launch.bat`

#### Steps performed

1. Reads `platform-msvs\Debug\mini_mbm.exe` or `platform-msvs\Release\mini_mbm.exe`;
   if no MSVS executable exists, it falls back to the CMake `bin\debug|release\windows_x86\mini-mbm.exe`
2. Renames it to `<GameName>.exe` inside `<GameName>.GameDir\`
3. Copies runtime DLLs from `third-party\` (d3dcompiler, libEGL/libGLESv2)
4. Copies `distribution.dll` from the selected output directory
5. Copies plugin DLLs from the selected output directory
6. Packs game assets into `GameDir\assets\<GameName>.asset` using `distribution.exe` (encrypted if password supplied)
7. Writes `launch.bat` (launches `<GameName>.exe` with the correct working directory)
8. Generates and runs NSIS (if `makensis` is in `PATH` or its default install location)
9. Generates the MSI via `cmake -P make-msi.cmake` (if `cmake` is in `PATH` and WiX is installed)
10. Creates a ZIP archive via PowerShell `Compress-Archive`

#### MSI generation details (`make-msi.cmake`)

The MSI is produced by the standalone script `platform-msvs/make-msi.cmake`,
which can also be called directly without going through `package-game.bat`:

```cmd
cmake -DGAME_NAME="Tower Defense Monster" ^
      -DGAME_DIR="C:\path\to\Tower_Defense_Monster.GameDir" ^
      -DOUTPUT_DIR="C:\path\to\output" ^
      -DICON_ICO="C:\path\to\icon.ico" ^
      -P platform-msvs\make-msi.cmake
```

| Parameter | Required? | Description |
|---|---|---|
| `-DGAME_NAME` | **Yes** | Display name |
| `-DGAME_DIR` | **Yes** | Path to the populated `GameDir\` folder |
| `-DOUTPUT_DIR` | No | Where to write the `.msi` (default: same directory as the script) |
| `-DICON_ICO` | No | Path to a `.ico` file for the installer dialog |

The script detects WiX v3.x (any version) or v4 automatically. If neither is
found it prints download instructions and exits cleanly.

> **Tip:** Use absolute paths. The script does not expand environment variables
> inside path arguments on all Windows configurations.

## Optional Box2D particles

`box2d` owns the only physics implementation. `box2dLiquidFun.dll` forwards the
legacy Lua entry points to it, and its project references `box2d` to enforce build
order and import-library linking. The old LiquidFun source tree remains available
for the CMake legacy-only comparison profile.

The solution defaults to `MbmBox2dParticles=1`. Build with
`/p:MbmBox2dParticles=0` to exclude all particle sources and fluid bindings:

```cmd
msbuild platform-msvs\mini-mbm.sln /t:Rebuild /p:Configuration=Release /p:Platform=x86 /p:MbmBox2dParticles=0
msbuild platform-msvs\mini-mbm.sln /t:Rebuild /p:Configuration=Release /p:Platform=x86 /p:MbmBox2dParticles=1
```

Use a rebuild when switching profiles. OFF retains the facade so that requiring
`box2dLiquidFun` produces the explicit particles-disabled error; `require "box2d"`
continues to work. Valid values are `0` and `1`. The default is declared in
the `box2d` project's `UserMacros` property group.

The current solution also maps its `x64` configuration to Win32 projects; those
commands do not validate a native 64-bit build. The executable is
`platform-msvs/Release/mini_mbm.exe` (or `Debug/mini_mbm.exe`). For unattended
tests, pass `/p:MbmMissingDialogForFiles=false` to disable the
missing-file picker.

Source-list checks can run without Windows:
`python3 src/test-lib/physics-compat/check-msvs.py`. This checks manifests and
conditional exclusions; it does not replace compiling and testing with MSVC.
Runtime ON/OFF commands and regression coverage: [physics test suite](../src/test-lib/physics-compat/README.md).
