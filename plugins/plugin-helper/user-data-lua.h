/*-----------------------------------------------------------------------------------------------------------------------|
| MIT License (MIT)                                                                                                      |
| Copyright (C) 2015      by Michel Braz de Morais  <michel.braz.morais@gmail.com>                                       |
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

#ifndef USERDATA_LUA_H
#define USERDATA_LUA_H

#include <string>
#include <vector>
#include <map>
#include "plugin-helper.h"

extern "C" 
{
    #include <lua.h>
}

namespace mbm
{
struct USER_DATA_AUDIO_LUA;
struct DYNAMIC_VAR;
class TIMER_CALL_BACK;
class RENDERIZABLE;

    struct USER_DATA_SCENE_LUA
    {
        lua_State *                        lua;
        lua_CFunction                      oldPanicFunction;
        std::vector<USER_DATA_AUDIO_LUA *> lsLuaCallBackStream; // lista de objetos callBack (LUA) (stream)
        std::vector<RENDERIZABLE *>        lsLuaCallBackOnTouchAsynchronous; // lista de objetos callBack (LUA) (onTouch) - RENDERIZABLE
        std::vector<RENDERIZABLE *>        lsLuaCallBackOnTouchSynchronous; // sincrono - lista de objetos callBack (LUA) (onTouch) - RENDERIZABLE
        std::vector<TIMER_CALL_BACK *>     lsTimerCallBack;                 // CallBack para timers Lua
        std::map<std::string, DYNAMIC_VAR *> _lsDynamicVarCam2d;
        std::map<std::string, DYNAMIC_VAR *> _lsDynamicVarCam3d;
        PLUGIN_HELPER_API USER_DATA_SCENE_LUA();
        PLUGIN_HELPER_API virtual ~USER_DATA_SCENE_LUA();
        PLUGIN_HELPER_API void remove(TIMER_CALL_BACK *obj);
        PLUGIN_HELPER_API void remove(RENDERIZABLE *obj);
    };

    struct REF_FUNCTION_LUA
    {
        PLUGIN_HELPER_API constexpr REF_FUNCTION_LUA(){}
        PLUGIN_HELPER_API virtual ~REF_FUNCTION_LUA();
        PLUGIN_HELPER_API void refFunctionLua(lua_State *lua, const int index, int *ref_MeAsTable);
        PLUGIN_HELPER_API void refTableLua(lua_State *lua, const int index, int *ref_MeAsTable);
        PLUGIN_HELPER_API void refWeakTableLua(lua_State *lua, const int index);
        PLUGIN_HELPER_API void pushWeakTableLua(lua_State *lua) const;
        PLUGIN_HELPER_API void clearWeakTableLua(lua_State *lua);
        PLUGIN_HELPER_API void unrefTableLua(lua_State *lua, int *ref_MeAsTable);
        PLUGIN_HELPER_API virtual void unrefAllTableLua(lua_State *lua) = 0; // destroy all
    };

    struct USER_DATA_RENDER_LUA : public REF_FUNCTION_LUA
    {
        using CANCEL_PENDING_ASYNC = void (*)(lua_State *lua, void *pendingAsync);

        float x, y, z; // where touch down
        int   key;
        int   ref_MeAsTable; // me as lua script
        int   ref_CallBackAnimation;
        int   ref_CallBackEffectShader;
        int   ref_CallBackTouchDown;
        void *extra;
        void *pendingAsync;
        CANCEL_PENDING_ASYNC cancelPendingAsync;
        PLUGIN_HELPER_API USER_DATA_RENDER_LUA();
        PLUGIN_HELPER_API virtual ~USER_DATA_RENDER_LUA();
        PLUGIN_HELPER_API void cancelPendingAsyncLoad(lua_State *lua);
        PLUGIN_HELPER_API virtual void unrefAllTableLua(lua_State *lua);
    };

    struct USER_DATA_AUDIO_LUA : public REF_FUNCTION_LUA
    {
        int         ref_MeAsTable; // me as lua script
        int         ref_CallBackStream;
        std::string fileNameStream;
        PLUGIN_HELPER_API USER_DATA_AUDIO_LUA();
        PLUGIN_HELPER_API virtual ~USER_DATA_AUDIO_LUA();
        PLUGIN_HELPER_API void unrefAllTableLua(lua_State *lua);
    };

	struct USER_DATA_SHAPE_LUA : public USER_DATA_RENDER_LUA
    {
        int         ref_CallBackEditVertexBuffer;
        PLUGIN_HELPER_API USER_DATA_SHAPE_LUA();
        PLUGIN_HELPER_API virtual ~USER_DATA_SHAPE_LUA();
		PLUGIN_HELPER_API virtual void unrefAllTableLua(lua_State *lua);
    };

};

#endif

