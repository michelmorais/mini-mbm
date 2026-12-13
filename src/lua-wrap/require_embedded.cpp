/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2004-2017 by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation        |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and       |
| to permit persons to whom the Software is furnished to do so, subject to the following conditions:                     |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of       |
| the Software.                                                                                                          |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE   |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR  |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|                                                                                                                        |
|-----------------------------------------------------------------------------------------------------------------------*/

#include <string.h>
#include <lua-wrap/require_embedded.h>

// Plugins for Android and iOS: dynamic .so/.dylib loading is blocked by the sandbox,
// so all plugins must be statically linked and registered via this embedded loader.
#if defined USE_LSQLITE3
extern "C" 
{
    #include <lsqlite3/lsqlite3.h>
}
#ifndef REQUIRE_EMBEDDED
    #define REQUIRE_EMBEDDED
#endif
#endif

#if defined USE_BOX2D
    #include <box2d/box2d-lua.h>
#ifndef REQUIRE_EMBEDDED
    #define REQUIRE_EMBEDDED
#endif
#endif

#if defined USE_IMGUI
    #include <imGui/imgui-lua.h>
#ifndef REQUIRE_EMBEDDED
    #define REQUIRE_EMBEDDED
#endif
#endif

#if defined USE_INTERACTION_ANIMATION_RUNTIME
    #include <interaction-animation-runtime/interaction-animation-runtime-lua.h>
#ifndef REQUIRE_EMBEDDED
    #define REQUIRE_EMBEDDED
#endif
#endif

#if defined USE_MESH_MORPH_TRANSITION_SCHEDULER
    #include <mesh-morph-transition-scheduler/mesh-morph-transition-scheduler-lua.h>
#ifndef REQUIRE_EMBEDDED
    #define REQUIRE_EMBEDDED
#endif
#endif

#if defined USE_ATTACHMENTS
    #include <attachments/attachments-lua.h>
#ifndef REQUIRE_EMBEDDED
    #define REQUIRE_EMBEDDED
#endif
#endif

#if defined REQUIRE_EMBEDDED
    #pragma message("REQUIRE_EMBEDDED is enabled, one or more library is linked, usually this is for ANDROID")
    #pragma message("plugins for android (https://developer.android.com/about/versions/nougat/android-7.0-changes.html#ndk) will be linked (workaround)")
    //# plugins for android (https://developer.android.com/about/versions/nougat/android-7.0-changes.html#ndk) will be linked (workaround)
    int __luaB_require_embedded(lua_State *lua)
    {
        const char* name     = luaL_checkstring(lua,1);
        (void)name;
        #if defined USE_LSQLITE3
            #pragma message("Using USE_LSQLITE3 embedded, usually this is for ANDROID")
            if(strcmp(name,"lsqlite3") == 0)
                return luaopen_lsqlite3(lua);
        #endif

        #if defined USE_BOX2D
            #pragma message("Using USE_BOX2D embedded, usually this is for ANDROID")
            if((strcmp(name,"box2d") == 0 || strcmp(name,"libbox2d") == 0))
                return luaopen_box2d(lua);
        #endif

        #if defined USE_BOX2D
            #pragma message("Using box2dLiquidFun compatibility embedded, usually this is for ANDROID")
            if((strcmp(name,"box2dLiquidFun") == 0 || strcmp(name,"libbox2dLiquidFun") == 0))
            {
                return mbm_open_box2d_compat(lua);
            }
        #endif

        #if defined USE_IMGUI
            #pragma message("Using USE_IMGUI embedded, usually this is for ANDROID")
            if(strcmp(name,"ImGui") == 0)
                return luaopen_ImGui(lua);
        #endif

        #if defined USE_INTERACTION_ANIMATION_RUNTIME
            #pragma message("Using interaction animation runtime embedded for this platform")
            if((strcmp(name,"interaction_animation_runtime") == 0 ||
                strcmp(name,"libinteraction_animation_runtime") == 0))
                return luaopen_interaction_animation_runtime(lua);
        #endif

        #if defined USE_MESH_MORPH_TRANSITION_SCHEDULER
            #pragma message("Using mesh morph transition scheduler embedded for this platform")
            if((strcmp(name,"mesh_morph_transition_scheduler") == 0 ||
                strcmp(name,"libmesh_morph_transition_scheduler") == 0))
                return luaopen_mesh_morph_transition_scheduler(lua);
        #endif

        #if defined USE_ATTACHMENTS
            #pragma message("Using attachments embedded for this platform")
            if((strcmp(name,"attachments") == 0 ||
                strcmp(name,"libattachments") == 0))
                return luaopen_attachments(lua);
        #endif
        lua_pushnil(lua);
        return 1;
    }
#endif
