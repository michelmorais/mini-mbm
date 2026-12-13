#https://cmake.org/cmake/help/latest/manual/cmake-toolchains.7.html

#selecting compiler
#sudo update-alternatives --set cc /usr/bin/gcc
#sudo update-alternatives --set c++ /usr/bin/g++
#
#sudo update-alternatives --set cc /usr/bin/clang
#sudo update-alternatives --set c++ /usr/bin/clang++

#-----------------------------------------------------------------------------------------------------------------------
# -DUSE_ASAN=1 : AddressSanitizer + UndefinedBehaviorSanitizer (GCC/Clang only). Use this for hunting
# memory corruption / thread-safety bugs (e.g. a bug that manifests as a different crash signature on
# every run is a strong signal to reach for this before more gdb sessions).
#
# Use a DEDICATED build directory, never your normal dev build - the sanitizers add real runtime
# overhead and change some behavior (e.g. more conservative memory layout):
#   mkdir -p build/linux_debug_asan && cd build/linux_debug_asan
#   cmake ../.. -DPLAT=Linux -DUSE_ALL=1 -DCMAKE_BUILD_TYPE=Debug -DUSE_ASAN=1
#   make -j$(nproc)
#
# On Linux/macOS, plugins are loaded via dlopen() *after* the main executable, which can load the
# sanitizer runtime out of order and abort immediately with "ASan runtime does not come first in
# initial library list". If you see that, preload it explicitly:
#   LD_PRELOAD=$(gcc -print-file-name=libasan.so) ./bin/debug/linux_x86/mini-mbm --scene ...
#-----------------------------------------------------------------------------------------------------------------------
if(USE_ASAN)
    add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer -g)
    set(CMAKE_EXE_LINKER_FLAGS "${CMAKE_EXE_LINKER_FLAGS} -fsanitize=address,undefined")
    set(CMAKE_SHARED_LINKER_FLAGS "${CMAKE_SHARED_LINKER_FLAGS} -fsanitize=address,undefined")
endif()

#-----------------------------------------------------------------------------------------------------------------------
# -DUSE_MISSING_DIALOG_FOR_FILES=0 : when an engine asset path (texture, mesh, sprite, font, tile,
# particle, etc.) cannot be resolved, desktop builds normally open a blocking native "where is this
# file?" picker so a human can locate it. Default is ENABLED for Windows/Linux/macOS interactive
# editor use. Android and iOS always disable this behavior.
#
# Explicitly pass -DUSE_MISSING_DIALOG_FOR_FILES=0 for headless/CI/test builds (testLib, mini-mbm,
# Lua scripts) - there is no human there to click the dialog. Disabling it preserves the normal
# load failure behavior, with textures retaining their historical solid-white fallback.
#-----------------------------------------------------------------------------------------------------------------------
if(NOT DEFINED USE_MISSING_DIALOG_FOR_FILES)
    set(USE_MISSING_DIALOG_FOR_FILES 1)
endif()
set(CMAKE_VERSION_MAJOR "3.25.1")

cmake_minimum_required(VERSION ${CMAKE_VERSION_MAJOR} FATAL_ERROR)
cmake_policy(SET CMP0054 NEW)

option(ENGINE_DISTRIBUTION "Enable the Windows mini-mbm-dev installer and portable package" OFF)
set(MBM_CGAL_BIN_DIR "" CACHE PATH
    "Directory containing the mbm-cgal worker executables to bundle with ENGINE_DISTRIBUTION")

set(CMAKE_SUCCESS_SET_PLAT           0)
set(OPTIMIZED                    "-O3")
option(USE_NORMAL_MAPPING_3D "Compile 3D normal-map rendering integration" ON)
add_compile_definitions(USE_NORMAL_MAPPING_3D=$<BOOL:${USE_NORMAL_MAPPING_3D}>)
set(SUPPORTED_MAX_LIGHTS "4" CACHE STRING "Compile-time supported max lights for engine lighting (1..4)")

if(NOT SUPPORTED_MAX_LIGHTS MATCHES "^[1-4]$")
    message(SEND_ERROR "SUPPORTED_MAX_LIGHTS must be an integer in the range 1..4")
endif()

add_definitions(-DSUPPORTED_MAX_LIGHTS=${SUPPORTED_MAX_LIGHTS})

# On Apple platforms, suppress the "has no symbols" ranlib/libtool warning that
# fires for platform-specific .cpp files that compile to empty object files when
# their backend #ifdefs don't apply (e.g. OpenGL ES objects in an iOS Metal build).
if(APPLE)
    if(CMAKE_GENERATOR STREQUAL "Xcode")
        # Xcode drives its own libtool — set the build setting directly.
        set(CMAKE_XCODE_ATTRIBUTE_OTHER_LIBTOOLFLAGS "-no_warning_for_no_symbols")
    else()
        # Makefile / Ninja generators use ar + ranlib.
        set(CMAKE_C_ARCHIVE_CREATE   "<CMAKE_AR> Scr <TARGET> <LINK_FLAGS> <OBJECTS>")
        set(CMAKE_CXX_ARCHIVE_CREATE "<CMAKE_AR> Scr <TARGET> <LINK_FLAGS> <OBJECTS>")
        set(CMAKE_C_ARCHIVE_FINISH   "<CMAKE_RANLIB> -no_warning_for_no_symbols -c <TARGET>")
        set(CMAKE_CXX_ARCHIVE_FINISH "<CMAKE_RANLIB> -no_warning_for_no_symbols -c <TARGET>")
    endif()
endif()

STRING(TOLOWER "${CMAKE_BUILD_TYPE}" CMAKE_BUILD_TYPE_LOWER)

set(MBM_OUTPUT_ROOT "${CMAKE_CURRENT_LIST_DIR}" CACHE PATH
    "Root for bin/ and libs/; set per build when comparing incompatible feature profiles")
if (CMAKE_BUILD_TYPE_LOWER STREQUAL "debug")
    set(FOLDER_BIN "${MBM_OUTPUT_ROOT}/bin/debug")
    set(FOLDER_LIB "${MBM_OUTPUT_ROOT}/libs/debug")
else()
    set(FOLDER_BIN "${MBM_OUTPUT_ROOT}/bin/release")
    set(FOLDER_LIB "${MBM_OUTPUT_ROOT}/libs/release")
endif()

set(ROOT_FOLDER "${CMAKE_CURRENT_LIST_DIR}")


file(MAKE_DIRECTORY ${FOLDER_BIN})
file(MAKE_DIRECTORY ${FOLDER_LIB})

message("\n")
message("+-------------------------------------------------------------+")
message("|For editor (Visual studio code, Sublime, etc...)             |")
message("|Set the environment variable PLAT_EDITOR to specific platform|")
message("+-------------------------------------------------------------+")
message("\n")

function(SHOW_OPTIONS_SELECTED)
    if(USE_LUA)
        message("-DUSE_LUA=1                : Provide LUA engine embedded on core_mbm")
    else()
        message("-DUSE_LUA=0                : Provide LUA engine embedded on core_mbm")
    endif()
    if(USE_VR)
        message("-DUSE_VR=1                 : Provide VR class embedded on LUA engine (Default 1 (Linux, Windows), Default 0 (Android), use -DDISABLE_VR=1 to disable)")
    else()
        message("-DUSE_VR=0                 : Provide VR class embedded on LUA engine (Default 1 (Linux, Windows), Default 0 (Android), use -DDISABLE_VR=1 to disable)")
    endif()

    message("-DAUDIO=${AUDIO}               : Select the audio engine available. Default: Linux/Windows -DAUDIO=portaudio , Android -DAUDIO=opensl , MacOs -DAUDIO=avfoundation , -DAUDIO=none will remove audio dependency")

    if(USE_ALL)
        message("-DUSE_ALL=1                : Enable all features available")
    else()
        message("-DUSE_ALL=0                : DO Not Enable all features available")
    endif()
    if(PLAT_LOWER STREQUAL "android")
        if(USE_STL_STATIC)
            message("-DUSE_STL_STATIC=1         : Use stl static (c++_static) lib. '0' for c++_shared")
        else()
            message("-DUSE_STL_STATIC=0         : Use stl shared (c++_shared) lib. '1' for  c++_static")
        endif()
        message("-DANDROID_NATIVE_API_LEVEL=${ANDROID_NATIVE_API_LEVEL}")
    endif()
    message("******************************************************************************************************")
endfunction()

function(SHOW_OTHERS_OPTIONS_ENGINE)
    message("******************************************************************************************************")
    message("Options/Features used to the engine:")
    
    if(USE_OPENGL_ES)
        message("-DUSE_OPENGL_ES=1          : Use opengl as backend (Current is ENABLED)")
    else()
        message("-DUSE_OPENGL_ES=0          : Use opengl as backend  (Current is DISABLED)")
    endif()

    if(USE_DIRECTX9)
        message("-DUSE_DIRECTX9=1            : Use DirectX 9 as backend  (Current is ENABLED)")
    else()
        message("-DUSE_DIRECTX9=0            : Use DirectX 9 as backend  (Current is DISABLED)")
    endif()

    if(USE_DIRECTX11)
        message("-DUSE_DIRECTX11=1           : Use DirectX 11 as backend (Current is ENABLED)")
    else()
        message("-DUSE_DIRECTX11=0           : Use DirectX 11 as backend (Current is DISABLED)")
    endif()

    if(USE_METAL)
        message("-DUSE_METAL=1              : Use Metal as backend  (Current is ENABLED)")
    else()
        message("-DUSE_METAL=0              : Use Metal as backend  (Current is DISABLED)")
    endif()

    message("-DUSE_NORMAL_MAPPING_3D=${USE_NORMAL_MAPPING_3D} : Compile 3D normal-map rendering integration")
    message("-DSUPPORTED_MAX_LIGHTS=${SUPPORTED_MAX_LIGHTS} : Compile-time supported max lights for engine lighting (Current value)")

    if(USE_LUA)
        message("-DUSE_LUA=1                : Use LUA script engine embedded on core_mbm (Current is ENABLED)")
    else()
        message("-DUSE_LUA=0                : Use LUA script engine embedded on core_mbm  (Current is DISABLED)")
    endif()

    if(USE_VR)
        message("-DUSE_VR=1                 : Use VR class  (Current is ENABLED)")
    else()
        message("-DUSE_VR=0                 : Use VR class  (Current is DISABLED)")
    endif()

    message("-DUSE_BOX2D=${USE_BOX2D}             : Unified Box2D 2.4.1 Lua plugin")
    message("-DUSE_BOX2D_PARTICLES=${USE_BOX2D_PARTICLES} : Optional LiquidFun particles in the unified plugin")
    message("-DUSE_ATTACHMENTS=${USE_ATTACHMENTS}       : Attachments and constraints Lua plugin")
    if(USE_MESH_MORPH_TRANSITION)
        message("-DUSE_MESH_MORPH_TRANSITION=1 : Optional mesh morph transition plugin and render integration")
    else()
        message("-DUSE_MESH_MORPH_TRANSITION=0 : Optional mesh morph transition plugin and render integration")
    endif()
    if(USE_BOX2D)
        message("box2dLiquidFun                         : Compatibility entry points use unified Box2D; fluids require particles ON")
    else()
        message("box2dLiquidFun                         : Requires USE_BOX2D=1; fluids require USE_BOX2D_PARTICLES=ON")
    endif()

    if(USE_BULLET3D)
        message("-DUSE_BULLET3D=1            : Build Bullet3D Lua plugin (Current is ENABLED)")
    else()
        message("-DUSE_BULLET3D=0            : Build Bullet3D Lua plugin (Current is DISABLED)")
    endif()

    if(USE_ASAN)
        message("-DUSE_ASAN=1               : AddressSanitizer + UBSan ENABLED - debug-only, real runtime overhead. See comment above 'if(USE_ASAN)' near the top of this file for the LD_PRELOAD note.")
    else()
        message("-DUSE_ASAN=0               : use -DUSE_ASAN=1 in a dedicated build dir to hunt memory-corruption/thread-safety bugs (see comment near the top of this file)")
    endif()

    if(USE_MISSING_DIALOG_FOR_FILES AND NOT (PLAT_LOWER STREQUAL "android" OR PLAT_LOWER STREQUAL "ios"))
        message("-DUSE_MISSING_DIALOG_FOR_FILES=1 : Missing desktop files open a native file-picker dialog (Current is ENABLED, this is the default) - pass -DUSE_MISSING_DIALOG_FOR_FILES=0 for headless/CI/test builds")
    else()
        message("-DUSE_MISSING_DIALOG_FOR_FILES=0 : Missing files do not open a picker (Current is DISABLED on this platform/configuration)")
    endif()
    message("******************************************************************************************************")
endfunction()

function(SHOW_ANDROID_OPTIONS)
    message("Options for Android:")
    message("-DANDROID_ABI=arm64-v8a                : (principal 64) ARMv8 AArch64 instruction set - since NDK r10")
    message("-DANDROID_ABI=armeabi-v7a              : (principal)    ARMv7 based devices with hardware FPU instructions (VFPv3_D16);")
    message("-DANDROID_ABI='armeabi-v7a with NEON'  : same as armeabi-v7a, but sets NEON as floating-point unit;")
    message("-DANDROID_ABI='armeabi-v7a with VFPV3' : same as armeabi-v7a, but sets VFPv3_D32 as floating-point unit;")
    message("-DANDROID_ABI=x86                      : IA-32 instruction set")
    message("-DANDROID_ABI=mips                     : MIPS32 instruction set")
    message("-DANDROID_ABI=mips64                   : MIPS64 instruction set (r6) - since NDK r10")
    message("-DANDROID_ABI=x86_64                   : Intel64 instruction set (r1) - since NDK r10")
    message("-DANDROID_NATIVE_API_LEVEL=24          : MINSDKVERSION Android 8.0 (API level 24) (Nougat)")
    if(USE_STL_STATIC)
        message("-DUSE_STL_STATIC=1                     : Use stl static (c++_static) lib. '0' for c++_shared")
    else()
        message("-DUSE_STL_STATIC=0                     : Use stl shared (c++_shared) lib. '1' for  c++_static (Not recomened)")
    endif()
    if(USE_LSQLITE3)
        message("-DUSE_LSQLITE3=1                       : lSqLite3 is enabled")
    else()
        message("-DUSE_LSQLITE3=0                       : use -DUSE_LSQLITE3=1 to build lsqlite3")
    endif()
    if(USE_BOX2D)
        message("-DUSE_BOX2D=1                          : Box2d is enabled")
    else()
        message("-DUSE_BOX2D=0                          : use -DUSE_BOX2D=1 to build box2d")
    endif()
    message("-DUSE_BOX2D_PARTICLES=${USE_BOX2D_PARTICLES} : Optional unified LiquidFun particles")
    if(USE_BULLET3D)
        message("-DUSE_BULLET3D=1                        : Bullet3D is enabled")
    else()
        message("-DUSE_BULLET3D=0                        : use -DUSE_BULLET3D=1 to build Bullet3D")
    endif()
    if(USE_IMGUI)
        message("-DUSE_IMGUI=1                          : ImGui is enabled")
    else()
        message("-DUSE_IMGUI=0                          : use -DUSE_IMGUI=1 to build ImGui")
    endif()
endfunction()

if(NOT PLAT)
    message("Platform not set...")
    if(DEFINED ENV{PLAT_EDITOR})
        set(PLAT $ENV{PLAT_EDITOR})
        set(USE_ALL True)
        message("Platform editor set as ${PLAT}")
    endif()
endif()

if(NOT PLAT)
    message("******************************************************************************************************")
    message("Platform NOT defined!")
    message("Please type:")
    message("cmake -DPLAT= <Windows>, <Linux>, <Android>, <MacOs> or <iOS>" )
    SHOW_ANDROID_OPTIONS()
    message("Please remove the folder 'CMakeFiles' and the file 'CMakeCache.txt' before try to run 'cmake' again!")
    message("")
    message("******************************************************************************************************")
    message("Options/features available to the engine:")
    SHOW_OPTIONS_SELECTED()
    SHOW_OTHERS_OPTIONS_ENGINE()

    message(SEND_ERROR "Platform NOT defined! Aborting...")
else()
    STRING(TOLOWER "${PLAT}" PLAT_LOWER)

    # Backward compatibility: -DPLAT=Apple was the old name for macOS.
    # Accept it silently so existing scripts keep working.
    if(PLAT_LOWER STREQUAL "apple")
        message(WARNING "PLAT=Apple is deprecated. Use PLAT=MacOs instead.")
        set(PLAT_LOWER "macos")
        set(PLAT "MacOs")
    endif()

    if(PLAT_LOWER STREQUAL "android")

        message("NDK_ROOT:"         $ENV{NDK_ROOT})

        #Android version
        set(CMAKE_SYSTEM_NAME           Android)
        set(ENGINE_TARGET_PLATFORM      "Android")
        if(NOT ANDROID_NATIVE_API_LEVEL)
            message(STATUS "ANDROID_NATIVE_API_LEVEL set to default:24 ")
            set(ANDROID_NATIVE_API_LEVEL    24)#  $MINSDKVERSION Android 8.0 (API level 24) (Nougat)
        endif()
        set(ANDROID_PLATFORM            "android-${ANDROID_NATIVE_API_LEVEL}")# MINSDKVERSION
        set(CMAKE_SYSTEM_VERSION        ${ANDROID_NATIVE_API_LEVEL}) # API level
        set(CMAKE_ANDROID_API           ${ANDROID_NATIVE_API_LEVEL}) # API level
        set(NDK_ROOT                    $ENV{NDK_ROOT})
        set(CMAKE_TOOLCHAIN_FILE        ${NDK_ROOT}/build/cmake/android.toolchain.cmake)
        set(CMAKE_ANDROID_NDK           ${NDK_ROOT})

        if(USE_STL_STATIC)
            set(CMAKE_ANDROID_STL_TYPE  c++_static CACHE STRING "" FORCE)
            set(ANDROID_STL             c++_static CACHE STRING "" FORCE)
        else()
            set(CMAKE_ANDROID_STL_TYPE  c++_shared CACHE STRING "" FORCE)
            set(ANDROID_STL             c++_shared CACHE STRING "" FORCE)
        endif()
        
        set(APP_OPTIM                   release)
        set(ANDROID_LD                  on)
        set(ANDROID_TOOLCHAIN           clang)#gcc does not work anymore
        
        
        if(${ANDROID_NATIVE_API_LEVEL} GREATER_EQUAL 23) #True is Default for API level 23 or newer.
            message(STATUS "ARM_NEON Enabled...")
            set(CMAKE_ANDROID_ARM_NEON      TRUE)#set to armeabi-v7a.  set CMAKE_ANDROID_ARM_NEON to ON to target ARM NEON devices.
            set(ANDROID_ARM_NEON            TRUE)
        endif()

        add_definitions(-DANDROID)

        if(NOT USE_VR AND NOT DISABLE_VR)
            set(DISABLE_VR 1)
        endif()

        
        if(NOT ANDROID_ABI)
            message("******************************************************************************************************")
            message("ANDROID_ABI is not set...")
            SHOW_ANDROID_OPTIONS()
            message("Setting to arm64-v8a")
            message("")
            set(CMAKE_ANDROID_ARCH_ABI      "arm64-v8a")
            set(ANDROID_ABI                 "arm64-v8a")
        else()
            if(ANDROID_ABI STREQUAL "armeabi-v7a")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to armeabi-v7a")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "armeabi-v7a")
            elseif(ANDROID_ABI STREQUAL "armeabi-v7a with NEON")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to armeabi-v7a with NEON")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "armeabi-v7a with NEON")
                set(CMAKE_ANDROID_ARM_NEON      TRUE)#is set to armeabi-v7a set CMAKE_ANDROID_ARM_NEON to ON to target ARM NEON devices.
                set(ANDROID_ARM_NEON            TRUE)
            elseif(ANDROID_ABI STREQUAL "armeabi-v7a with VFPV3")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to armeabi-v7a with VFPV3 however I am not sure if it is working :/")
                message("There is a problem: https://github.com/android-ndk/ndk/issues/906")
                message("We here are setting ANDROID_ARM_MODE to  thumb otherwise will not compile using android-ndk-r20 (current this test)")
                message("******************************************************************************************************")
                set(ANDROID_ABI                 "armeabi-v7a")
                set(CMAKE_ANDROID_ARCH_ABI      "armeabi-v7a with VFPV3")
                set(CMAKE_ANDROID_ARM_MODE      thumb)#ON to target 32-bit ARM processors, default is to target the 16-bit Thumb processors
                set(ANDROID_ARM_MODE            thumb)#tumb or arm
            elseif(ANDROID_ABI STREQUAL "x86")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to x86")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "x86")
            elseif(ANDROID_ABI STREQUAL "mips")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to mips")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "mips")
            elseif(ANDROID_ABI STREQUAL "mips64")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to mips64")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "mips64")
            elseif(ANDROID_ABI STREQUAL "arm64-v8a")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to arm64-v8a")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "arm64-v8a")
            elseif(ANDROID_ABI STREQUAL "x86_64")
                message("******************************************************************************************************")
                message("ANDROID_ABI is set to x86_64")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "x86_64")
            else()
                message("******************************************************************************************************")
                message("ANDROID_ABI is unknown: [${ANDROID_ABI}]")
                message("Setting to armeabi-v7a")
                message("******************************************************************************************************")
                set(CMAKE_ANDROID_ARCH_ABI      "armeabi-v7a")
                set(ANDROID_ABI                 "armeabi-v7a")
            endif()
        endif()
        
        set(ABI                     ${ANDROID_ABI})
        set(FOLDER_ARCHITECTURE     ${CMAKE_ANDROID_ARCH_ABI})

        if(NOT AUDIO)
            set(AUDIO opensl)
        endif()

        if(NOT DEFINED ENV{NDK_ROOT})

            message(SEND_ERROR "NDK_ROOT is unset ... aborting" )

        elseif(NOT EXISTS ${CMAKE_TOOLCHAIN_FILE})

            message(SEND_ERROR "toolchain DO NOT found at ${CMAKE_TOOLCHAIN_FILE}" )
        
        else()

            #success
            set(CMAKE_SUCCESS_SET_PLAT           1)

        endif()
    elseif(PLAT_LOWER STREQUAL "windows")

        if(NOT USE_VR AND NOT DISABLE_VR)
            set(USE_VR 1)
            add_definitions(-DUSE_VR)
        endif()

        if(NOT AUDIO)
            set(AUDIO portaudio)
        endif()

        set(DWIN32 1)
        set(D_WINDOWS 1)
        set(WIN32 1)
        set(_WINDOWS 1)
        set(Platform     "Win32")
        add_definitions(-DWIN32)
        add_definitions(-D_WINDOWS)
        set(CMAKE_SYSTEM_NAME           "Windows")
        set(ENGINE_TARGET_PLATFORM      "Windows")
        set(FOLDER_ARCHITECTURE         "windows_x86")

        set(CMAKE_SUCCESS_SET_PLAT           1)
        message(STATUS " Windows platform: CMake/MinGW build supported. For Visual Studio use platform-msvs/mini-mbm.sln directly.")

    elseif(PLAT_LOWER STREQUAL "linux")

        set(CMAKE_SYSTEM_NAME           "Linux")
        set(ENGINE_TARGET_PLATFORM      "Linux")
        set(FOLDER_ARCHITECTURE         "linux_x86")
        #success
        set(CMAKE_SUCCESS_SET_PLAT           1)

        if(NOT USE_VR AND NOT DISABLE_VR)
            set(USE_VR 1)
            add_definitions(-DUSE_VR)
        endif()

        if(NOT AUDIO)
            set(AUDIO portaudio)
        endif()
        
    elseif(PLAT_LOWER STREQUAL "macos")

        set(CMAKE_SYSTEM_NAME           "Darwin")
        set(ENGINE_TARGET_PLATFORM      "MacOs")
        set(FOLDER_ARCHITECTURE          "arm64") #macos with M1, M2, M3, M4 ...
        # Set the minimum OS before project() so every target, including static
        # libraries, is compiled for the same deployment target as the app.
        if(MAS_DELIVERY AND NOT CMAKE_OSX_DEPLOYMENT_TARGET)
            set(CMAKE_OSX_DEPLOYMENT_TARGET "12.0" CACHE STRING "macOS deployment target" FORCE)
        endif()
        #success
        set(CMAKE_SUCCESS_SET_PLAT           1)

        if(NOT USE_VR AND NOT DISABLE_VR)
            set(USE_VR 1)
            add_definitions(-DUSE_VR)
        endif()

        if(NOT AUDIO)
            set(AUDIO avfoundation)
        endif()

    elseif(PLAT_LOWER STREQUAL "ios")

        # These must be in the CMake cache before project() runs its compiler-detection
        # step, otherwise the Xcode generator cannot find the iOS SDK clang.
        # Using CACHE ... FORCE guarantees that even on a fresh (empty-cache) configure.
        set(CMAKE_SYSTEM_NAME           "iOS"    CACHE STRING "Target platform" FORCE)
        set(CMAKE_OSX_SYSROOT           "iphoneos" CACHE STRING "iOS SDK sysroot" FORCE)
        set(CMAKE_OSX_ARCHITECTURES     "arm64"  CACHE STRING "iOS architectures" FORCE)
        set(CMAKE_OSX_DEPLOYMENT_TARGET "14.0"   CACHE STRING "iOS deployment target" FORCE)

        set(ENGINE_TARGET_PLATFORM      "iOS")
        set(FOLDER_ARCHITECTURE         "iphoneos_arm64")
        add_definitions(-DMBM_PLATFORM_IOS)

        # Suppress the CMake Xcode-generator quirk that adds a red "Resources/Info.plist"
        # reference to every static library target.  We provide our own Info.plist only
        # for the mini-mbm app target via MACOSX_BUNDLE_INFO_PLIST, so auto-generation
        # is not needed anywhere.
        if(CMAKE_GENERATOR STREQUAL "Xcode")
            set(CMAKE_XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE NO)
        endif()

        # Allow the caller to override for Simulator:  -DCMAKE_OSX_SYSROOT=iphonesimulator
        # Note: command-line -D values are stored in the cache first, so they win over FORCE here only
        # if passed on the very same cmake invocation.  Wipe the build dir to change the sysroot.
        #success
        set(CMAKE_SUCCESS_SET_PLAT           1)

        if(NOT DISABLE_VR)
            set(DISABLE_VR 1)   # No VR on iOS
        endif()

        if(NOT AUDIO)
            set(AUDIO avfoundation)   # AVFoundation works on iOS unchanged
        endif()

    else()

        message(SEND_ERROR " Platform unknown ${PLAT}")
        
    endif()
endif()


if(USE_MISSING_DIALOG_FOR_FILES AND NOT (PLAT_LOWER STREQUAL "android" OR PLAT_LOWER STREQUAL "ios"))
    add_definitions(-DUSE_MISSING_DIALOG_FOR_FILES)
endif()


if(FOLDER_ARCHITECTURE)
    #specific architecture
    file(MAKE_DIRECTORY ${FOLDER_BIN}/${FOLDER_ARCHITECTURE})
    file(MAKE_DIRECTORY ${FOLDER_LIB}/${FOLDER_ARCHITECTURE})
    set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY ${FOLDER_LIB}/${FOLDER_ARCHITECTURE})
    set(CMAKE_LIBRARY_OUTPUT_DIRECTORY ${FOLDER_BIN}/${FOLDER_ARCHITECTURE})
    set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${FOLDER_BIN}/${FOLDER_ARCHITECTURE})
endif()

if(CMAKE_SUCCESS_SET_PLAT EQUAL 1)

    #Here starts to check project/working C/C++ compiler
    # Use GAME_NAME for the project name so -G Xcode produces <GameName>.xcodeproj
    if(DEFINED GAME_NAME)
        project(${GAME_NAME})
    else()
        project(mini-mbm)
    endif()

    set(CMAKE_CXX_STANDARD 17)
    set(CMAKE_CXX_STANDARD_REQUIRED ON)
    set(CMAKE_CXX_EXTENSIONS OFF)
    
    #set(CMAKE_VERBOSE_MAKEFILE on)

    set(LUA_LIB_VERSION               "5.4.1")
    set(BOX2DLIB_VERSION              "2.4.1")
    set(BULLET_LIB_VERSION            "2.84")
    

    set(VERSION_MAJOR 1)
    set(VERSION_MINOR 0)
    set(VERSION_PATCH 0)

    #library folder
    set(SRC 				       "src")
    set(MODULES     		       "modules")
    set(THIRD_PARTY 		       "third-party")
    set(PLUGINS     		       "plugins")
    set(LUA_LIB 			       ${THIRD_PARTY}/lua-${LUA_LIB_VERSION})
    set(SQLITE_LIB 			       ${THIRD_PARTY}/lsqlite3)
    set(PLUGIN_LIB                 ${PLUGINS}/plugin-helper)
    set(BULLET_LIB 			       ${PLUGINS}/bullet3d)
    set(IMGUI_LIB                  ${PLUGINS}/imGui)
    set(BOX2D_LUA_LIB              ${PLUGINS}/box2d)
    set(TILED_LIB   		       ${PLUGINS}/tiled)
    set(STEAM_LUA_LIB              ${PLUGINS}/steam)
    set(INTERACTION_ANIMATION_RUNTIME_LIB ${PLUGINS}/interaction-animation-runtime)
    set(MESH_MORPH_TRANSITION_LIB ${PLUGINS}/mesh-morph-transition)
    set(ATTACHMENTS_LIB              ${PLUGINS}/attachments)
    set(PORT_AUDIO_LIB 		       ${THIRD_PARTY}/portaudio)
    set(BOX2D_LIB                  ${THIRD_PARTY}/box2d-${BOX2DLIB_VERSION})
    
    
    #libraries name
    set(LUA_LIBRARY                     lua-${LUA_LIB_VERSION})
    set(CORE_MBM_LIBRARY                core_mbm)
    set(SQLITE3_LUA_LIBRARY             lsqlite3)
    set(BULLET_3D_LIBRARY               bullet3d)
    set(BOX2D_LIBRARY                   box2d-${BOX2DLIB_VERSION})
    set(BOX2D_LUA_LIBRARY               box2d)
    set(IMGUI_LIBRARY                   ImGui)
    set(STEAM_LIBRARY                   steam)
    set(TILED_LIBRARY                   tilemap)
    set(PORT_AUDIO_WRAPPER_LIBRARY      pa_wrapper)
    set(PLUGIN_HELPER_LIBRARY           plugin_helper)
    set(INTERACTION_ANIMATION_RUNTIME_LIBRARY interaction_animation_runtime)
    set(MESH_MORPH_TRANSITION_LIBRARY mesh_morph_transition)
    set(ATTACHMENTS_LIBRARY             attachments)
    
    
    set(CORE_MBM_LIB 			${SRC}/core_mbm)
    set(TEST_LIB 			    ${SRC}/test-lib)
    set(MINI_MBM                ${SRC})

    message(STATUS " ENGINE_TARGET_PLATFORM ${ENGINE_TARGET_PLATFORM}")

    if(NOT CMAKE_BUILD_TYPE)
        message(STATUS " CMAKE_BUILD_TYPE Not Set" )
        message(STATUS " CMAKE_BUILD_TYPE setting it to Release..." )
        set(CMAKE_BUILD_TYPE Release)
    else()
        message(STATUS " CMAKE_BUILD_TYPE ${CMAKE_BUILD_TYPE}" )
    endif()

    if (CMAKE_BUILD_TYPE_LOWER STREQUAL "debug")
        set(CMAKE_BUILD_TYPE Debug)
    else()
        set(CMAKE_BUILD_TYPE Release)
    endif()

    # Default feature flags (override with -DUSE_*=1)
    if(NOT DEFINED USE_LUA)
        set(USE_LUA 0)
    endif()
    option(USE_MESH_MORPH_TRANSITION
        "Build mesh morph transition runtime and its engine integration" ${USE_ALL})
    # Default all plugin flags to 0 so they must be explicitly opted in
    if(NOT DEFINED USE_IMGUI)
        set(USE_IMGUI 0)
    endif()
    if(NOT DEFINED USE_BOX2D)
        set(USE_BOX2D 0)
    endif()
    if(USE_BOX2D_LIQUID_FUN)
        message(FATAL_ERROR "USE_BOX2D_LIQUID_FUN has been removed. Use USE_LUA=1 USE_BOX2D=1 USE_BOX2D_PARTICLES=ON and remove the old flag (or set it OFF).")
    endif()
    # USE_ALL selects the unified fluid profile unless explicitly disabled.
    option(USE_BOX2D_PARTICLES "Enable LiquidFun particles in Box2D 2.4.1" ${USE_ALL})
    if(NOT DEFINED USE_LSQLITE3)
        set(USE_LSQLITE3 0)
    endif()
    if(NOT DEFINED USE_BULLET3D)
        set(USE_BULLET3D 0)
    endif()
    if(NOT DEFINED USE_TILEMAP)
        set(USE_TILEMAP 0)
    endif()
    if(NOT DEFINED USE_STEAM)
        set(USE_STEAM 0)
    endif()
    if(NOT DEFINED USE_ATTACHMENTS)
        set(USE_ATTACHMENTS 0)
    endif()
    # STEAMWORKS_SDK_PATH: path to the Steamworks SDK (required when USE_STEAM=1)
    # Each developer sets this to their own SDK download from the Steamworks partner portal.
    # Example: -DSTEAMWORKS_SDK_PATH=/home/user/steamworks_sdk
    if(NOT DEFINED STEAMWORKS_SDK_PATH)
        set(STEAMWORKS_SDK_PATH "")
    endif()

    if(USE_ALL)
        message(STATUS "Enabling all features available")
        set(USE_VR                  1)
        set(USE_LUA                 1)
        set(USE_BOX2D               1)
        set(USE_IMGUI               1)
        set(USE_LSQLITE3            1)
        set(USE_TILEMAP             1)
        set(USE_ATTACHMENTS          1)
        # USE_STEAM is intentionally NOT set by USE_ALL — it requires
        # STEAMWORKS_SDK_PATH which must be supplied by each developer.
    endif()

    if(USE_MESH_MORPH_TRANSITION AND NOT USE_LUA)
        message(FATAL_ERROR "USE_MESH_MORPH_TRANSITION requires USE_LUA=1")
    endif()

    if(USE_BOX2D_PARTICLES AND (NOT USE_BOX2D OR NOT USE_LUA))
        message(FATAL_ERROR "USE_BOX2D_PARTICLES requires USE_BOX2D=1 and USE_LUA=1")
    endif()

    #graphics backend
   
    set(_SELECTED_GRAPHICS_BACKENDS 0)
    foreach(_BACKEND_OPTION USE_DUMMY_BACK_END_ENGINE USE_DIRECTX9 USE_DIRECTX11 USE_METAL USE_OPENGL_ES)
        if(${_BACKEND_OPTION})
            math(EXPR _SELECTED_GRAPHICS_BACKENDS "${_SELECTED_GRAPHICS_BACKENDS} + 1")
        endif()
    endforeach()
    if(_SELECTED_GRAPHICS_BACKENDS GREATER 1)
        message(FATAL_ERROR "Select exactly one graphics backend")
    endif()

    if(USE_DUMMY_BACK_END_ENGINE)
        message(STATUS " Using DUMMY_BACK_END_ENGINE...")
        add_definitions(-DUSE_DUMMY_BACK_END_ENGINE)
    elseif(USE_DIRECTX11)
        set(USE_DIRECTX11 1)
        add_definitions(-DUSE_DIRECTX11)
    elseif(USE_DIRECTX9)
        set(USE_DIRECTX9 1)
        add_definitions(-DUSE_DIRECTX9)
    elseif(USE_METAL)
        set(USE_METAL 1)
        add_definitions(-DUSE_METAL)
    elseif(USE_OPENGL_ES)
        set(USE_OPENGL_ES 1)
        add_definitions(-DUSE_OPENGL_ES)
    else()
        if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
            message(STATUS " Defaulting to USE_OPENGL_ES backend...")
            set(USE_OPENGL_ES 1)
            add_definitions(-DUSE_OPENGL_ES)
        elseif(CMAKE_SYSTEM_NAME STREQUAL "Windows")
            message(STATUS " Defaulting to USE_DIRECTX9 backend...")
            set(USE_DIRECTX9 1)
            add_definitions(-DUSE_DIRECTX9)
        elseif(CMAKE_SYSTEM_NAME STREQUAL "Darwin")
            message(STATUS " Defaulting to USE_METAL backend...")
            set(USE_METAL 1)
            add_definitions(-DUSE_METAL)
        elseif(CMAKE_SYSTEM_NAME STREQUAL "Android")
            message(STATUS " Defaulting to USE_OPENGL_ES backend...")
            set(USE_OPENGL_ES 1)
            add_definitions(-DUSE_OPENGL_ES)
        elseif(${PLAT} STREQUAL "Android")
            message(STATUS " Defaulting to USE_OPENGL_ES backend...")
            set(USE_OPENGL_ES 1)
            add_definitions(-DUSE_OPENGL_ES)
        elseif(${PLAT} STREQUAL "Linux")
            message(STATUS " Defaulting to USE_OPENGL_ES backend...")
            set(USE_OPENGL_ES 1)
            add_definitions(-DUSE_OPENGL_ES)
        elseif(${PLAT} STREQUAL "Windows")
            message(STATUS " Defaulting to USE_DIRECTX9 backend...")
            set(USE_DIRECTX9 1)
            add_definitions(-DUSE_DIRECTX9)
        elseif(${PLAT} STREQUAL "MacOs")
            message(STATUS " Defaulting to USE_METAL backend...")
            set(USE_METAL 1)
            add_definitions(-DUSE_METAL)
        elseif(${PLAT} STREQUAL "iOS")
            message(STATUS " Defaulting to USE_METAL backend...")
            set(USE_METAL 1)
            add_definitions(-DUSE_METAL)
        else()
            message(STATUS "CMAKE_SYSTEM_NAME:${CMAKE_SYSTEM_NAME}" )
            message(SEND_ERROR "You must select at least one graphics backend: USE_OPENGL_ES, USE_DIRECTX9, USE_DIRECTX11, USE_METAL or USE_DUMMY_BACK_END_ENGINE")
        endif()
    endif()

    # Resolve the default backend before enabling its language. A fresh Apple
    # build may select Metal without an explicit -DUSE_METAL argument.
    if(APPLE AND USE_METAL)
        enable_language(OBJCXX)
        set(CMAKE_OBJCXX_STANDARD 17)
        set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)
        set(CMAKE_OBJCXX_EXTENSIONS OFF)
    endif()

    #default definitions: opengl, deprecated version, VR, lua options default compatibility
    if(NOT USE_VR AND DISABLE_VR)
        message(STATUS " Disabling VR class")
        add_definitions(-DLUA_COMPAT_ALL -DLUA_ANSI)
    else()
        message(STATUS " VR class available")
        set(USE_VR 1)
        add_definitions(-DUSE_VR -DLUA_COMPAT_ALL -DLUA_ANSI)
    endif()

    if (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows")
        message(STATUS " WHAT Configuration for Windows is set...")
        if(USE_DIRECTX9 OR USE_DIRECTX11)
            set(LIB_EGL_HELD "")
            set(LIB_GLESv2_HELD "")
        else()
            set(LIB_EGL_HELD "${CMAKE_SOURCE_DIR}/third-party/gles/libs/libEGL.dll.lib")
            set(LIB_GLESv2_HELD "${CMAKE_SOURCE_DIR}/third-party/gles/libs/libGLESv2.dll.lib")
        endif()
    elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "Android")
        message(STATUS " Configuration for Android is set...")

        # ── Android Gradle project generation ────────────────────────────────────────
        # These variables can be overridden on the cmake command line:
        #   -DGAME_PACKAGE=com.example.mygame
        #   -DGAME_NAME=MyGame
        #   -DGRADLE_VERSION=8.7
        #   -DGRADLE_ABI_FILTERS="\"arm64-v8a\", \"x86_64\""
        #   -DANDROID_SDK_ROOT=/path/to/sdk
        #   -DGAME_APP_DIR=/path/to/output
        #   -DGAME_ASSETS_DIR=/path/to/your/game/assets
        if(NOT DEFINED GAME_PACKAGE)
            set(GAME_PACKAGE "com.mini.mbm.game")
        endif()
        if(NOT DEFINED GAME_NAME)
            set(GAME_NAME "mini-mbm")
        endif()
        if(NOT DEFINED GRADLE_VERSION)
            set(GRADLE_VERSION "8.7")
        endif()
        if(NOT DEFINED GRADLE_ABI_FILTERS)
            set(GRADLE_ABI_FILTERS "\"arm64-v8a\", \"x86_64\"")
        endif()
        if(NOT DEFINED GAME_APP_DIR)
            set(GAME_APP_DIR "${CMAKE_BINARY_DIR}/android-studio")
        endif()
        # Expand leading ~ to $ENV{HOME} (CMake does not expand ~ in -D values)
        if(GAME_APP_DIR MATCHES "^~/")
            string(REGEX REPLACE "^~/" "$ENV{HOME}/" GAME_APP_DIR "${GAME_APP_DIR}")
        endif()
        if(NOT IS_ABSOLUTE "${GAME_APP_DIR}")
            get_filename_component(GAME_APP_DIR "${GAME_APP_DIR}" ABSOLUTE)
        endif()

        # Optional: path to the game's assets folder.
        # When set, Gradle will serve assets directly from this directory (no copying).
        if(NOT DEFINED GAME_ASSETS_DIR)
            set(GAME_ASSETS_DIR "")
        endif()
        # Normalise to an absolute path so the generated build.gradle always works
        # regardless of where ./gradlew is invoked from.
        if(GAME_ASSETS_DIR MATCHES "^~/")
            string(REGEX REPLACE "^~/" "$ENV{HOME}/" GAME_ASSETS_DIR "${GAME_ASSETS_DIR}")
        endif()
        if(GAME_ASSETS_DIR AND NOT IS_ABSOLUTE "${GAME_ASSETS_DIR}")
            get_filename_component(GAME_ASSETS_DIR "${GAME_ASSETS_DIR}" ABSOLUTE)
        endif()
        # Build the Groovy snippet used in sourceSets { main { assets.srcDirs = [...] } }
        # This is the fallback; it gets overridden to "" below once _AND_APP_MAIN is known
        # and a symlink is created so Android Studio does not index the game repo root.
        if(GAME_ASSETS_DIR)
            set(GRADLE_ASSETS_SRCDIRS "assets.srcDirs = ['${GAME_ASSETS_DIR}']")
            message(STATUS "Android game assets: ${GAME_ASSETS_DIR}")
        else()
            set(GRADLE_ASSETS_SRCDIRS "")
        endif()

        # Locate Android SDK root (needed for local.properties)
        if(NOT DEFINED ANDROID_SDK_ROOT)
            if(DEFINED ENV{ANDROID_HOME})
                set(ANDROID_SDK_ROOT "$ENV{ANDROID_HOME}")
            elseif(DEFINED ENV{ANDROID_SDK_ROOT})
                set(ANDROID_SDK_ROOT "$ENV{ANDROID_SDK_ROOT}")
            else()
                # Try common default locations
                if(EXISTS "$ENV{HOME}/Android/Sdk")
                    set(ANDROID_SDK_ROOT "$ENV{HOME}/Android/Sdk")
                elseif(EXISTS "$ENV{HOME}/Library/Android/sdk")
                    set(ANDROID_SDK_ROOT "$ENV{HOME}/Library/Android/sdk")
                elseif(EXISTS "$ENV{LOCALAPPDATA}/Android/Sdk")
                    set(ANDROID_SDK_ROOT "$ENV{LOCALAPPDATA}/Android/Sdk")
                else()
                    set(ANDROID_SDK_ROOT "/path/to/Android/Sdk")
                    message(WARNING "ANDROID_SDK_ROOT not set — update local.properties after generation.")
                endif()
            endif()
        endif()
        if(NOT ANDROID_SDK_ROOT STREQUAL "/path/to/Android/Sdk")
            message(STATUS "Android SDK found at: ${ANDROID_SDK_ROOT}")
        endif()

        # Read NDK version from source.properties so Gradle's ndkVersion matches
        set(ANDROID_NDK_VERSION "")
        set(_NDK_PROPS "${NDK_ROOT}/source.properties")
        if(EXISTS "${_NDK_PROPS}")
            file(STRINGS "${_NDK_PROPS}" _ndk_rev_line REGEX "^Pkg\.Revision")
            if(_ndk_rev_line MATCHES "Pkg\.Revision *= *([0-9]+\\.[0-9]+\\.[0-9]+)")
                set(ANDROID_NDK_VERSION "${CMAKE_MATCH_1}")
            endif()
        endif()
        if(ANDROID_NDK_VERSION STREQUAL "")
            set(ANDROID_NDK_VERSION "29.0.14206865")
            message(WARNING "Could not read NDK version from source.properties — defaulting to ${ANDROID_NDK_VERSION}")
        else()
            message(STATUS "NDK version: ${ANDROID_NDK_VERSION}")
        endif()

        # Build the cmake arguments string for the Gradle DSL (Groovy quoted-string list)
        set(_GRADLE_CMAKE_ARGS "\"-DPLAT=Android\"")
        string(APPEND _GRADLE_CMAKE_ARGS ", \"-DAUDIO=${AUDIO}\"")
        if(USE_LUA)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_LUA=1\"")
        endif()
        if(USE_ALL)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_ALL=1\"")
        endif()
        if(USE_MESH_MORPH_TRANSITION)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_MESH_MORPH_TRANSITION=1\"")
        else()
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_MESH_MORPH_TRANSITION=0\"")
        endif()
        if(USE_BOX2D)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_BOX2D=1\"")
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_BOX2D_PARTICLES=${USE_BOX2D_PARTICLES}\"")
        endif()
        if(USE_IMGUI)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_IMGUI=1\"")
        endif()
        if(USE_LSQLITE3)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_LSQLITE3=1\"")
        endif()
        if(USE_STL_STATIC)
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DUSE_STL_STATIC=1\"")
        else()
            # When not using static STL, explicitly tell the NDK toolchain to
            # use c++_shared.  Without this, the toolchain defaults to c++_static
            # (a cache variable that overrides the normal set() in this file),
            # and libc++_shared.so never gets copied/packaged into the APK.
            string(APPEND _GRADLE_CMAKE_ARGS ", \"-DANDROID_STL=c++_shared\"")
        endif()
        set(GRADLE_CMAKE_ARGS "${_GRADLE_CMAKE_ARGS}")

        # ── Create the output directory tree ─────────────────────────────────────────
        set(_AND_APP_MAIN "${GAME_APP_DIR}/app/src/main")
        file(MAKE_DIRECTORY "${_AND_APP_MAIN}/java/com/mini/mbm")
        file(MAKE_DIRECTORY "${_AND_APP_MAIN}/res/values")
        file(MAKE_DIRECTORY "${_AND_APP_MAIN}/res/xml")
        file(MAKE_DIRECTORY "${GAME_APP_DIR}/gradle/wrapper")

        # Copy assets into the project so it is self-contained (no external symlinks).
        # Android Studio will not index the game repo root and the project can be
        # opened on any machine that has a copy of the android-studio/ folder.
        if(GAME_ASSETS_DIR)
            set(_AND_ASSETS_LINK "${_AND_APP_MAIN}/assets")
            file(COPY "${GAME_ASSETS_DIR}/" DESTINATION "${_AND_ASSETS_LINK}")
            set(GRADLE_ASSETS_SRCDIRS "")  # Gradle finds assets at the standard location
        endif()

        set(_AND_TMPL  "${CMAKE_CURRENT_SOURCE_DIR}/platform-android/templates")
        set(_AND_GRDLE "${CMAKE_CURRENT_SOURCE_DIR}/platform-android/gradle")

        # ── Copy FileProvider path config ─────────────────────────────────────────────
        file(COPY "${_AND_TMPL}/file_paths.xml" DESTINATION "${_AND_APP_MAIN}/res/xml")

        # ── Android App Icon ──────────────────────────────────────────────────────────
        # Default: use the built-in Android system icon.
        # Override by passing -DGAME_ICON_PNG=/path/to/icon.png (auto-resized via Python)
        # or -DGAME_ICON_DIR=/path/to/res (must contain mipmap-*/ subdirectories).
        set(ANDROID_APP_ICON "@android:mipmap/sym_def_app_icon")
        set(_AND_RES_DIR "${_AND_APP_MAIN}/res")
        set(_RESIZE_SCRIPT "${CMAKE_CURRENT_SOURCE_DIR}/platform-android/resize_icon.py")

        if(DEFINED GAME_ICON_PNG)
            if(NOT EXISTS "${GAME_ICON_PNG}")
                message(WARNING "GAME_ICON_PNG '${GAME_ICON_PNG}' not found — using system icon.")
            else()
                find_program(_PY3 python3)
                if(_PY3)
                    execute_process(
                        COMMAND "${_PY3}" "${_RESIZE_SCRIPT}" "${GAME_ICON_PNG}" "${_AND_RES_DIR}"
                        RESULT_VARIABLE _PY_RESULT
                        ERROR_VARIABLE  _PY_ERR)
                    if(_PY_RESULT EQUAL 0)
                        set(ANDROID_APP_ICON "@mipmap/ic_launcher")
                        message(STATUS "Android icon generated from: ${GAME_ICON_PNG}")
                    else()
                        message(WARNING "Android icon generation failed: ${_PY_ERR}")
                    endif()
                else()
                    message(WARNING "'python3' not found — Android icon not generated (install Python 3 + Pillow).")
                endif()
            endif()
        endif()

        if(DEFINED GAME_ICON_DIR)
            if(NOT IS_DIRECTORY "${GAME_ICON_DIR}")
                message(WARNING "GAME_ICON_DIR '${GAME_ICON_DIR}' is not a directory.")
            else()
                file(GLOB _MIPMAP_DIRS LIST_DIRECTORIES true "${GAME_ICON_DIR}/mipmap-*")
                if(_MIPMAP_DIRS)
                    foreach(_mdir IN LISTS _MIPMAP_DIRS)
                        file(COPY "${_mdir}" DESTINATION "${_AND_RES_DIR}")
                    endforeach()
                    set(ANDROID_APP_ICON "@mipmap/ic_launcher")
                    message(STATUS "Android icon copied from: ${GAME_ICON_DIR}")
                else()
                    message(WARNING "GAME_ICON_DIR '${GAME_ICON_DIR}' has no mipmap-* subdirectories.")
                endif()
            endif()
        endif()

        # ── Configure template files (@ONLY prevents CMake variable expansion) ───────
        configure_file("${_AND_TMPL}/AndroidManifest.xml.in"
                       "${_AND_APP_MAIN}/AndroidManifest.xml" @ONLY)
        configure_file("${_AND_TMPL}/app-build.gradle.in"
                       "${GAME_APP_DIR}/app/build.gradle" @ONLY)
        configure_file("${_AND_TMPL}/root-build.gradle.in"
                       "${GAME_APP_DIR}/build.gradle" @ONLY)
        configure_file("${_AND_TMPL}/settings.gradle.in"
                       "${GAME_APP_DIR}/settings.gradle" @ONLY)
        # Detect Java home for local.properties (suppresses the Android Studio
        # "Invalid Gradle JDK configuration" warning about #GRADLE_LOCAL_JAVA_HOME).
        if(DEFINED ENV{JAVA_HOME})
            set(_AND_JAVA_HOME_LINE "java.home=$ENV{JAVA_HOME}")
        else()
            find_package(Java QUIET)
            if(Java_JAVA_EXECUTABLE)
                get_filename_component(_jdir "${Java_JAVA_EXECUTABLE}" DIRECTORY)
                get_filename_component(_jdir "${_jdir}" DIRECTORY)
                set(_AND_JAVA_HOME_LINE "java.home=${_jdir}")
            else()
                set(_AND_JAVA_HOME_LINE "")
            endif()
        endif()
        configure_file("${_AND_TMPL}/local.properties.in"
                       "${GAME_APP_DIR}/local.properties" @ONLY)
        configure_file("${_AND_TMPL}/gradle.properties.in"
                       "${GAME_APP_DIR}/gradle.properties" @ONLY)
        configure_file("${_AND_TMPL}/strings.xml.in"
                       "${_AND_APP_MAIN}/res/values/strings.xml" @ONLY)
        file(COPY "${_AND_TMPL}/proguard-rules.pro"
             DESTINATION "${GAME_APP_DIR}/app")

        # ── Gradle wrapper scripts ────────────────────────────────────────────────────
        configure_file("${_AND_GRDLE}/gradlew"
                       "${GAME_APP_DIR}/gradlew" @ONLY)
        configure_file("${_AND_GRDLE}/gradlew.bat"
                       "${GAME_APP_DIR}/gradlew.bat" @ONLY)
        configure_file("${_AND_GRDLE}/wrapper/gradle-wrapper.properties.in"
                       "${GAME_APP_DIR}/gradle/wrapper/gradle-wrapper.properties" @ONLY)

        # ── Copy MbmActivity.java (thin NativeActivity wrapper) ───────────────────────
        file(COPY "${CMAKE_CURRENT_SOURCE_DIR}/platform-android/MbmActivity.java"
             DESTINATION "${_AND_APP_MAIN}/java/com/mini/mbm")

        # Make gradlew executable on POSIX hosts (file(CHMOD) is CMake-native, no subprocess)
        if(NOT WIN32)
            file(CHMOD "${GAME_APP_DIR}/gradlew"
                 PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                             GROUP_READ GROUP_EXECUTE
                             WORLD_READ WORLD_EXECUTE)
        endif()

        # ── Download gradle-wrapper.jar (binary — cannot be stored in repo as text) ──
        set(_WRAPPER_JAR "${GAME_APP_DIR}/gradle/wrapper/gradle-wrapper.jar")
        if(NOT EXISTS "${_WRAPPER_JAR}")
            message(STATUS "Downloading gradle-wrapper.jar for Gradle ${GRADLE_VERSION}...")
            file(DOWNLOAD
                "https://raw.githubusercontent.com/gradle/gradle/v${GRADLE_VERSION}.0/gradle/wrapper/gradle-wrapper.jar"
                "${_WRAPPER_JAR}"
                TIMEOUT 60
                STATUS _dl_status
                LOG _dl_log)
            list(GET _dl_status 0 _dl_code)
            if(NOT _dl_code EQUAL 0)
                message(WARNING
                    "Could not download gradle-wrapper.jar automatically.\n"
                    "Run once inside '${GAME_APP_DIR}':\n"
                    "  gradle wrapper --gradle-version ${GRADLE_VERSION}")
            endif()
        endif()

    elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "Linux")
        message(STATUS " Configuration for Linux (Debian, ubuntu,...) is set...")
    elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "MacOs")
        message(STATUS " Configuration for MacOs (Darwin) is set...")
    elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "iOS")
        message(STATUS " Configuration for iOS is set...")
    else()
        message(SEND_ERROR "Unknown ENGINE_TARGET_PLATFORM ${ENGINE_TARGET_PLATFORM}")
    endif()


    #-fPIC : The -fPIC option tells the compiler to generate position independent code (PIC).
    # This is needed because the code in a shared library may be loaded into a different memory location
    # for different executables.
    # So, it's important to generate PIC code for shared libraries so that user code deos not dependent
    # on the absolute memory address of symbols.

    if (CMAKE_BUILD_TYPE_LOWER STREQUAL "debug")
        
        if(MSVC)
            set(_G_DEBUG "")
            set(OPTIMIZED "/Od")
            set(CMAKE_CXX_FLAGS_DEBUG "${CMAKE_CXX_FLAGS_DEBUG} /Od")
            set(CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG} /Od")
        else()
            set(_G_DEBUG " -g")
            set(OPTIMIZED "-O0")
            set(CMAKE_CXX_FLAGS_DEBUG "${CMAKE_CXX_FLAGS_DEBUG} -g -O0")
            set(CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG} -g -O0")
        endif()
        add_definitions(-D_DEBUG)

        if (${ENGINE_TARGET_PLATFORM} STREQUAL "Android")
            set(NDK_DEBUG 1)
            add_definitions(-DNDK_DEBUG)
        endif()

    endif()

    
    if (USE_LUA)
    
        message(STATUS "Using LUA script...")
        if (${ENGINE_TARGET_PLATFORM} STREQUAL "Linux")
            if ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "Clang")
                set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -std=c++17")
                set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
            elseif ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "GNU")
                set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -static-libstdc++ -std=c++17")
                set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
            elseif ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "Intel")
                set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -static-libstdc++ -std=c++17")
                set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
            endif()
        elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows")
            if ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "MSVC")
                set(CMAKE_CXX_FLAGS " /W4 /O2 /EHsc /DNOMINMAX /D_CRT_SECURE_NO_WARNINGS")
            endif()
        elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "Android")
            set(CMAKE_CXX_FLAGS " -fPIC -O3 -Wall ${_G_DEBUG} -std=c++17")
            set(CMAKE_C_FLAGS "-O3 -Wall")
        elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "MacOs" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "iOS")
            set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -std=c++17")
            set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
        endif()

    else()

        message(INFO " Using pure CPP...")
        if (${ENGINE_TARGET_PLATFORM} STREQUAL "Linux")
            if ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "Clang")
                set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -std=c++17")
                set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
            elseif ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "GNU")
                set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -static-libstdc++ -std=c++17")
                set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
            elseif ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "Intel")
                set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -static-libstdc++ -std=c++17")
                set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
            endif()
        elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows")
            if ("${CMAKE_CXX_COMPILER_ID}" STREQUAL "MSVC")
                set(CMAKE_CXX_FLAGS " /W4 /O2 /EHsc /DNOMINMAX /D_CRT_SECURE_NO_WARNINGS")
            endif()
        elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "Android")
            set(CMAKE_CXX_FLAGS " -fPIC -O3 -Wall ${_G_DEBUG} -std=c++17")
            set(CMAKE_C_FLAGS "-O3 -Wall")
        elseif (${ENGINE_TARGET_PLATFORM} STREQUAL "MacOs" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "iOS")
            set(CMAKE_CXX_FLAGS " -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG} -std=c++17")
            set(CMAKE_C_FLAGS "${OPTIMIZED} -Wall")
        else()
            message(SEND_ERROR "Unknown ENGINE_TARGET_PLATFORM ${ENGINE_TARGET_PLATFORM}")
        endif()

    endif()

    if(APPLE AND USE_METAL)
        # .mm files previously used the CXX rule; preserve their build flags now
        # that the native Metal tests also require explicit Objective-C++ support.
        set(CMAKE_OBJCXX_FLAGS "${CMAKE_OBJCXX_FLAGS} -fPIC ${OPTIMIZED} -Wall ${_G_DEBUG}")
    endif()

    if (CMAKE_BUILD_TYPE_LOWER STREQUAL "debug")
        message(STATUS " *** CMAKE_BUILD_TYPE_LOWER=Debug mode ***")
    else()
        message(STATUS "*** CMAKE_BUILD_TYPE_LOWER=Release mode ***")
    endif()

    if(${AUDIO} STREQUAL "none")
        add_definitions(-DAUDIO_ENGINE_NONE)
    endif()

    if (USE_LUA)
        add_definitions(-DUSE_LUA)
    endif()

    # ── GAME_ASSETS_PASSWORD safety check ────────────────────────────────────
    # Characters that break shell expansion or Makefile variable syntax are
    # forbidden in the password.  They cause a mismatch between the password
    # baked into the executable at compile time and the one used to encrypt the
    # .asset file at pack time:
    #   %   — CMD environment variable delimiter (%VAR%) and Makefile escape (%%→%)
    #   *   — shell glob / Makefile wildcard
    #   =   — CMake cache entry separator
    #   "   — shell quoting / compile definition quoting
    #   !   — CMD delayed expansion (!VAR!) and bash history expansion
    #   ^   — CMD escape character
    #   &   — CMD command chaining
    #   |   — CMD pipe
    #   <   — CMD redirection
    #   >   — CMD redirection
    #   ( ) — CMD grouping
    # Safe characters: letters, digits, - _ @ # $ . , + ~ ;
    if(DEFINED GAME_ASSETS_PASSWORD AND NOT "${GAME_ASSETS_PASSWORD}" STREQUAL "")
        set(_FORBIDDEN_CHARS "%=*\"!^&|<>()")
        # CMake string(FIND) cannot test a character class, so check each one.
        foreach(_BAD_CHAR % = * "\"" ! ^ & | < > "(" ")")
            string(FIND "${GAME_ASSETS_PASSWORD}" "${_BAD_CHAR}" _BAD_POS)
            if(NOT _BAD_POS EQUAL -1)
                message(FATAL_ERROR
                    "\n"
                    "  GAME_ASSETS_PASSWORD contains the character '${_BAD_CHAR}' which is\n"
                    "  unsafe in shell/Makefile contexts and will cause a password mismatch\n"
                    "  between the packed .asset file and the compiled executable.\n"
                    "\n"
                    "  Forbidden characters: ${_FORBIDDEN_CHARS}\n"
                    "  Safe characters     : letters  digits  - _ @ # \$ . , + ~ ;\n"
                    "\n"
                    "  Please choose a password that does not contain any of the above.\n")
            endif()
        endforeach()
    endif()
    # ─────────────────────────────────────────────────────────────────────────

    if(USE_MESH_MORPH_TRANSITION)
        add_compile_definitions(USE_MESH_MORPH_TRANSITION)
        if(USE_LUA AND
            (ENGINE_TARGET_PLATFORM STREQUAL "Android" OR
             ENGINE_TARGET_PLATFORM STREQUAL "iOS" OR
             (ENGINE_TARGET_PLATFORM STREQUAL "MacOs" AND MAS_DELIVERY)))
            add_compile_definitions(USE_MESH_MORPH_TRANSITION_EMBEDDED)
        endif()
    endif()

    add_subdirectory(${CORE_MBM_LIB} 		        ${CORE_MBM_LIB})
    add_subdirectory(${MINI_MBM}                    ${MINI_MBM})

    if (USE_LUA)
        add_subdirectory(${LUA_LIB} 			${LUA_LIB})
    endif()

    #plugins ################################################################################################
    # Plugins only make sense when use LUA
    # For Android, we must lik them all, if we do not enable all, do not link and the package size will be smaller
    message(STATUS "Checking plugins...")

    if (USE_LUA)
        # we always need plugin-helper when using LUA script
        add_subdirectory(${PLUGIN_LIB}                   ${PLUGIN_LIB})
        add_subdirectory(${INTERACTION_ANIMATION_RUNTIME_LIB}
                         ${INTERACTION_ANIMATION_RUNTIME_LIB})
        if(USE_MESH_MORPH_TRANSITION)
            add_subdirectory(${MESH_MORPH_TRANSITION_LIB}
                             ${MESH_MORPH_TRANSITION_LIB})
        endif()
        if(USE_ATTACHMENTS)
            add_subdirectory(${ATTACHMENTS_LIB} ${ATTACHMENTS_LIB})
        endif()
        if(PLAT_LOWER STREQUAL "android")
            if(USE_IMGUI)
                add_subdirectory(${IMGUI_LIB} 		${IMGUI_LIB})
            endif()
            if(USE_BOX2D)
                add_subdirectory(${BOX2D_LUA_LIB}        ${BOX2D_LUA_LIB})
            endif()
            if(USE_LSQLITE3)
                message(STATUS "Added SQLITE3 for android")
                add_subdirectory(${SQLITE_LIB} 		${SQLITE_LIB})
            endif()
        else()
            if(USE_IMGUI)
                add_subdirectory(${IMGUI_LIB} 			${IMGUI_LIB})
            endif()
            if(USE_LSQLITE3)
                add_subdirectory(${SQLITE_LIB} 		    ${SQLITE_LIB})
            endif()
            if(USE_BOX2D)
                add_subdirectory(${BOX2D_LUA_LIB}       ${BOX2D_LUA_LIB})
            endif()
            if(USE_BULLET3D AND (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "Linux"))
                add_subdirectory(${BULLET_LIB}       ${BULLET_LIB})
            endif()
        endif()
    else()
        message(STATUS "LUA NOT defined for ANDROID plugins...")
        if(USE_IMGUI)
            message(SEND_ERROR "USE_IMGUI defined but LUA is not enabled!")
        endif()
        if(USE_BOX2D)
            message(SEND_ERROR "USE_BOX2D defined but LUA is not enabled!")
        endif()
        if(USE_LSQLITE3)
            message(SEND_ERROR "USE_LSQLITE3 defined but LUA is not enabled!")
        endif()
        if(USE_BULLET3D)
            message(SEND_ERROR "USE_BULLET3D defined but LUA is not enabled!")
        endif()
        if(USE_ATTACHMENTS)
            message(SEND_ERROR "USE_ATTACHMENTS defined but LUA is not enabled!")
        endif()
    endif()

    # Windows Lua runtime plugins are DLLs loaded by require(). Keep them in
    # the executable build graph so mini-mbm cannot finish without its runtime modules.
    if (ENGINE_TARGET_PLATFORM STREQUAL "Windows"
        AND USE_LUA
        AND TARGET ${INTERACTION_ANIMATION_RUNTIME_LIBRARY})
        if (TARGET mini-mbm)
            add_dependencies(mini-mbm ${INTERACTION_ANIMATION_RUNTIME_LIBRARY})
        endif()
        if (TARGET mini-mbm-dev)
            add_dependencies(mini-mbm-dev ${INTERACTION_ANIMATION_RUNTIME_LIBRARY})
        endif()
    endif()

    if (USE_LUA AND USE_MESH_MORPH_TRANSITION AND TARGET ${MESH_MORPH_TRANSITION_LIBRARY})
        if (TARGET mini-mbm)
            add_dependencies(mini-mbm ${MESH_MORPH_TRANSITION_LIBRARY})
        endif()
        if (TARGET mini-mbm-dev)
            add_dependencies(mini-mbm-dev ${MESH_MORPH_TRANSITION_LIBRARY})
        endif()
    endif()

    if (USE_LUA AND USE_ATTACHMENTS AND TARGET ${ATTACHMENTS_LIBRARY})
        if (TARGET mini-mbm)
            add_dependencies(mini-mbm ${ATTACHMENTS_LIBRARY})
        endif()
        if (TARGET mini-mbm-dev)
            add_dependencies(mini-mbm-dev ${ATTACHMENTS_LIBRARY})
        endif()
    endif()

    #The following plugins are supposed to be 'helpers' in editor. We are not going to build it for Android
    if(NOT PLAT_LOWER STREQUAL "android" AND USE_LUA AND USE_TILEMAP)
        add_subdirectory(${TILED_LIB}       ${TILED_LIB})
    endif()

    # Steam plugin: Windows, Linux, and macOS only (not Android, not iOS)
    # Requires -DSTEAMWORKS_SDK_PATH=/path/to/steamworks_sdk
    if(USE_STEAM AND USE_LUA AND NOT PLAT_LOWER STREQUAL "android" AND NOT ENGINE_TARGET_PLATFORM STREQUAL "iOS")
        if(NOT STEAMWORKS_SDK_PATH OR STEAMWORKS_SDK_PATH STREQUAL "")
            message(SEND_ERROR "USE_STEAM=1 requires -DSTEAMWORKS_SDK_PATH=/path/to/steamworks_sdk (download from the Steamworks partner portal)")
        else()
            message(STATUS "Steam plugin enabled, SDK at ${STEAMWORKS_SDK_PATH}")
            add_subdirectory(${STEAM_LUA_LIB}   ${STEAM_LUA_LIB})
        endif()
    endif()

    #end plugins ############################################################################################

    #modules #################################################################################################
    # Modules are different from plugins as they are optional features, and they usually does not interact with the core engine, 
    # they are more like 'extensions' that can be used in the editor or in the game.
    #
    # The problem of trying to use module in some platforms is that some platforms do not support dynamic libraries, and modules are usually built as dynamic libraries, 
    # so we need to check if the platform supports it before trying to use it.
    #
    # I would say that module are mostly for editor helpers, and they do not make sense on mobile platforms, so we are going to build them only for Windows and Linux, 
    # and for MacOs we need to make them static libraries due the rules of the App Store, and we do not need that.
    #
    # We keep the modules only for Linux / Windows, as they are mostly for editor helpers and do not make sense on mobile platforms. 
    # Also, for MacOs we need to make them static libraries due the rules of the App Store, and we do not need that.
    if (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "Linux")
        add_subdirectory(${MODULES}                     ${MODULES})
    endif()
    
    #end modules #############################################################################################

    # in case you want a wrapper over portaudio uncomment this
    if (${AUDIO} STREQUAL "portaudio" )
        add_subdirectory(${PORT_AUDIO_LIB} 			${PORT_AUDIO_LIB})
    endif()

    if (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "Linux" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "MacOs")
        add_subdirectory(${TEST_LIB} 				${TEST_LIB})
        add_subdirectory(distribution               distribution)
    endif()

    if(ENGINE_DISTRIBUTION)
        include("${CMAKE_SOURCE_DIR}/platform-msvs/engine-distribution.cmake")
    endif()

    message("")
    message("******************************************************************************************************")
    message("Options/Features used in this compilation:")
    SHOW_OPTIONS_SELECTED()
    SHOW_OTHERS_OPTIONS_ENGINE()

    # iOS + Xcode generator: tell the developer which project to open
    if(PLAT_LOWER STREQUAL "ios" AND CMAKE_GENERATOR STREQUAL "Xcode")
        if(DEFINED GAME_NAME)
            set(_XCODEPROJ_NAME "${GAME_NAME}")
        else()
            set(_XCODEPROJ_NAME "mini-mbm")
        endif()
        message("")
        message("******************************************************************************************************")
        message("  Xcode project generated.  Open it with:")
        message("    open \"${CMAKE_BINARY_DIR}/${_XCODEPROJ_NAME}.xcodeproj\"")
        message("  Then: Signing & Capabilities → set your Team → press ⌘R")
        message("******************************************************************************************************")
        message("")
    endif()

    # Android: show where the Gradle project was generated
    if(PLAT_LOWER STREQUAL "android" AND DEFINED GAME_APP_DIR)
        message("")
        message("******************************************************************************************************")
        message("  Android Studio project generated at:")
        message("    ${GAME_APP_DIR}")
        message("")
        message("  Open in Android Studio:")
        message("    studio \"${GAME_APP_DIR}\"")
        message("    (or: File → Open → select the folder above)")
        message("")
        message("  Build from the command line:")
        message("    cd \"${GAME_APP_DIR}\" && ./gradlew assembleDebug")
        message("  If gradle-wrapper.jar is missing, run once in that folder:")
        message("    gradle wrapper --gradle-version ${GRADLE_VERSION}")
        message("******************************************************************************************************")
        message("")
    endif()

    # Show all built targets at the end of the build (must depend on ALL targets so it runs last)
    set(LS_TARGET_DEPS mini-mbm core_mbm)
    if (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "Linux" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "MacOs")
        list(APPEND LS_TARGET_DEPS testLib)
    endif()
    if(USE_LUA)
        list(APPEND LS_TARGET_DEPS ${PLUGIN_HELPER_LIBRARY} lua-${LUA_LIB_VERSION})
        if(PLAT_LOWER STREQUAL "android")
            if(USE_IMGUI)
                list(APPEND LS_TARGET_DEPS ${IMGUI_LIBRARY})
            endif()
            if(USE_BOX2D)
                list(APPEND LS_TARGET_DEPS ${BOX2D_LUA_LIBRARY})
            endif()
            if(USE_LSQLITE3)
                list(APPEND LS_TARGET_DEPS ${SQLITE3_LUA_LIBRARY})
            endif()
        else()
            if(USE_IMGUI)
                list(APPEND LS_TARGET_DEPS ${IMGUI_LIBRARY})
            endif()
            if(USE_LSQLITE3)
                list(APPEND LS_TARGET_DEPS ${SQLITE3_LUA_LIBRARY})
            endif()
            if(USE_BOX2D)
                list(APPEND LS_TARGET_DEPS ${BOX2D_LUA_LIBRARY})
            endif()
            if(USE_BULLET3D AND (${ENGINE_TARGET_PLATFORM} STREQUAL "Windows" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "Linux"))
                list(APPEND LS_TARGET_DEPS ${BULLET_3D_LIBRARY})
            endif()
            if(${ENGINE_TARGET_PLATFORM} STREQUAL "Linux")
                list(APPEND LS_TARGET_DEPS lua-${LUA_LIB_VERSION}.exe)
            endif()
        endif()
    endif()
    # Desktop unified builds also produce a forwarding module. Wait for it
    # before listing outputs; embedded profiles have no separate facade target.
    if(USE_BOX2D AND TARGET box2dLiquidFun)
        list(APPEND LS_TARGET_DEPS box2dLiquidFun)
    endif()
    if(NOT PLAT_LOWER STREQUAL "android" AND USE_LUA AND USE_TILEMAP)
        list(APPEND LS_TARGET_DEPS ${TILED_LIBRARY})
    endif()
    if(${ENGINE_TARGET_PLATFORM} STREQUAL "Linux" OR ${ENGINE_TARGET_PLATFORM} STREQUAL "MacOs")
        list(APPEND LS_TARGET_DEPS shortcuts)
    endif()
    find_program(LS ls HINTS /bin)
    find_program(DU du HINTS /usr/bin /bin)
    if (LS AND DU)
        # Write a cmake -P script so that directory checks work reliably
        # (sh -c quoting is fragile when CMake expands variables into the command list)
        set(_SHOW_BUILT_SCRIPT "${CMAKE_BINARY_DIR}/show_built.cmake")
        file(WRITE "${_SHOW_BUILT_SCRIPT}"
            "message(\"--- Shared libraries / executables ---\")\n"
            "execute_process(COMMAND ${LS} -lSh \"${FOLDER_BIN}/${FOLDER_ARCHITECTURE}/\")\n"
            "message(\"--- Static libraries ---\")\n"
            "if(EXISTS \"${FOLDER_LIB}/${FOLDER_ARCHITECTURE}\")\n"
            "  execute_process(COMMAND ${LS} -lSh \"${FOLDER_LIB}/${FOLDER_ARCHITECTURE}/\")\n"
            "else()\n"
            "  message(\"none\")\n"
            "endif()\n"
            "message(\"--- Totals ---\")\n"
            "execute_process(COMMAND ${DU} -sh \"${FOLDER_BIN}/${FOLDER_ARCHITECTURE}\")\n"
            "if(EXISTS \"${FOLDER_LIB}/${FOLDER_ARCHITECTURE}\")\n"
            "  execute_process(COMMAND ${DU} -sh \"${FOLDER_LIB}/${FOLDER_ARCHITECTURE}\")\n"
            "endif()\n")
        add_custom_target(show_built ALL
            COMMAND ${CMAKE_COMMAND} -P "${_SHOW_BUILT_SCRIPT}"
            DEPENDS ${LS_TARGET_DEPS}
            COMMENT "Built targets in ${FOLDER_BIN}/${FOLDER_ARCHITECTURE}:")
    else()
        message("NOT found ls or du command!")
    endif()
else()

    message(SEND_ERROR " Failled to set platform: ${PLAT}")

endif()
