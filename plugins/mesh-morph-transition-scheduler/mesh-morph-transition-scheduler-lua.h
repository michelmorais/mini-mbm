/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2026      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                        |
|                                                                                                                        |
| Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated           |
| documentation files (the "Software"), to deal in the Software without restriction, including without limitation       |
| the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to    |
| permit persons to whom the Software is furnished to do so, subject to the following conditions:                         |
|                                                                                                                        |
| The above copyright notice and this permission notice shall be included in all copies or substantial portions of the   |
| Software.                                                                                                              |
|                                                                                                                        |
| THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE  |
| WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR |
| COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR       |
| OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.       |
|-----------------------------------------------------------------------------------------------------------------------*/

#ifndef MESH_MORPH_TRANSITION_SCHEDULER_LUA_H
#define MESH_MORPH_TRANSITION_SCHEDULER_LUA_H

#if defined (_WIN32) || defined (WIN32)
    #ifdef MESH_MORPH_TRANSITION_SCHEDULER_BUILD_DLL
        #define MESH_MORPH_TRANSITION_SCHEDULER_API __declspec(dllexport)
    #else
        #define MESH_MORPH_TRANSITION_SCHEDULER_API __declspec(dllimport)
    #endif
#elif defined (__GNUC__)
    #define MESH_MORPH_TRANSITION_SCHEDULER_API __attribute__ ((__visibility__("default")))
#endif

extern "C"
{
    #include <lua.h>
    #include <lauxlib.h>
    #include <lualib.h>
}

extern "C" MESH_MORPH_TRANSITION_SCHEDULER_API int luaopen_mesh_morph_transition_scheduler(lua_State *lua);
extern "C" MESH_MORPH_TRANSITION_SCHEDULER_API int luaopen_libmesh_morph_transition_scheduler(lua_State *lua);

#endif // !MESH_MORPH_TRANSITION_SCHEDULER_LUA_H
