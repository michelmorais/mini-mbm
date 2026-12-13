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

#include "mesh-morph-transition-scheduler-lua.h"

#include <plugin-helper/plugin-helper.h>
#include <core_mbm/plugin-callback.h>
#include <core_mbm/util-interface.h>
#include "mesh-morph-transition-runtime-lua.h"

#include <string>
#include <unordered_set>
#include <vector>

namespace
{
    constexpr const char *PLUGIN_METATABLE = "_mbmMeshMorphTransitionSchedulerPlugin";
    int PLUGIN_IDENTIFIER = 1;

    class MESH_MORPH_TRANSITION_SCHEDULER final : public PLUGIN
    {
      public:
        explicit MESH_MORPH_TRANSITION_SCHEDULER(lua_State *mainLua) noexcept
            : mainLua(mainLua)
        {
        }

        ~MESH_MORPH_TRANSITION_SCHEDULER() override
        {
            onDestroy();
        }

        void onSubscribe(int, int, void *, void *) override
        {
            active = true;
        }

        void onResizeWindow(int, int) override {}
        void onTouchDown(int, float, float) override {}
        void onTouchUp(int, float, float) override {}
        void onTouchMove(int, float, float) override {}
        void onTouchZoom(float) override {}
        void onKeyDown(int) override {}
        void onKeyUp(int) override {}
        void onDoubleClick(float, float, int) override {}
        void onKeyDownJoystick(int, int) override {}
        void onKeyUpJoystick(int, int) override {}
        void onMoveJoystick(int, float, float, float, float) override {}
        void onInfoDeviceJoystick(int, int, const char *, const char *) override {}
        void onPrepare() override {}
        void onRender() override {}

        void onLoop(float delta) override
        {
            if (!active || !mainLua)
                return;

            updateKeys.assign(controllers.begin(), controllers.end());
            for (const void *key : updateKeys)
            {
                if (controllers.find(key) == controllers.end())
                    continue;
                const int stackTop = lua_gettop(mainLua);
                mbm::plugin_weak_registry_get(mainLua, key);
                if (!lua_istable(mainLua, -1))
                {
                    lua_settop(mainLua, stackTop);
                    controllers.erase(key);
                    continue;
                }

                const int controllerIndex = lua_absindex(mainLua, -1);
                lua_getfield(mainLua, controllerIndex, "__engineAutoUpdate");
                if (!lua_isfunction(mainLua, -1))
                {
                    lua_settop(mainLua, stackTop);
                    mbm::plugin_weak_registry_clear(mainLua, key);
                    controllers.erase(key);
                    continue;
                }

                lua_pushvalue(mainLua, controllerIndex);
                lua_pushnumber(mainLua, static_cast<lua_Number>(delta));
                if (lua_pcall(mainLua, 2, 2, 0) != LUA_OK)
                {
                    const char *message = lua_tostring(mainLua, -1);
                    ERROR_LOG("mesh_morph_transition_scheduler update failed: %s",
                        message ? message : "unknown Lua error");
                    lua_pushvalue(mainLua, -1);
                    lua_setfield(mainLua, controllerIndex, "lastError");
                    lua_pushboolean(mainLua, 0);
                    lua_setfield(mainLua, controllerIndex, "playing");
                    lua_settop(mainLua, stackTop);
                    mbm::plugin_weak_registry_clear(mainLua, key);
                    controllers.erase(key);
                    continue;
                }

                const bool keepUpdating = lua_toboolean(mainLua, -2) != 0;
                if (!keepUpdating)
                {
                    const char *message = lua_tostring(mainLua, -1);
                    if (message && message[0])
                        ERROR_LOG("mesh_morph_transition_scheduler stopped: %s", message);
                }
                lua_settop(mainLua, stackTop);
                if (!keepUpdating || controllers.find(key) == controllers.end())
                {
                    mbm::plugin_weak_registry_clear(mainLua, key);
                    controllers.erase(key);
                }
            }
            updateKeys.clear();
        }

        bool track(lua_State *lua, const int index)
        {
            if (!lua || !lua_istable(lua, index) || !active || destroying)
                return false;
            const void *key = lua_topointer(lua, index);
            if (!key)
                return false;
            mbm::plugin_weak_registry_set(lua, key, index);
            controllers.insert(key);
            return true;
        }

        bool untrack(lua_State *lua, const int index) noexcept
        {
            if (!lua || !lua_istable(lua, index))
                return false;
            const void *key = lua_topointer(lua, index);
            const auto found = controllers.find(key);
            if (found == controllers.end())
                return true;
            mbm::plugin_weak_registry_clear(lua, key);
            controllers.erase(found);
            return true;
        }

        void onDestroy() override
        {
            if (destroying)
                return;
            destroying = true;
            active = false;
            if (mainLua)
            {
                for (const void *key : controllers)
                    mbm::plugin_weak_registry_clear(mainLua, key);
            }
            controllers.clear();
            updateKeys.clear();
            mainLua = nullptr;
            destroying = false;
        }

      private:
        lua_State *mainLua = nullptr;
        std::unordered_set<const void *> controllers;
        std::vector<const void *> updateKeys;
        bool active = false;
        bool destroying = false;
    };

    int onTrackControllerLua(lua_State *lua)
    {
        auto *scheduler = static_cast<MESH_MORPH_TRANSITION_SCHEDULER *>(
            lua_touserdata(lua, lua_upvalueindex(1)));
        luaL_checktype(lua, 1, LUA_TTABLE);
        lua_pushboolean(lua, scheduler && scheduler->track(lua, 1));
        return 1;
    }

    int onUntrackControllerLua(lua_State *lua)
    {
        auto *scheduler = static_cast<MESH_MORPH_TRANSITION_SCHEDULER *>(
            lua_touserdata(lua, lua_upvalueindex(1)));
        luaL_checktype(lua, 1, LUA_TTABLE);
        lua_pushboolean(lua, scheduler && scheduler->untrack(lua, 1));
        return 1;
    }

    int onPluginGc(lua_State *lua)
    {
        lua_rawgeti(lua, 1, 1);
        auto **scheduler = static_cast<MESH_MORPH_TRANSITION_SCHEDULER **>(lua_touserdata(lua, -1));
        lua_pop(lua, 1);
        if (scheduler && *scheduler)
        {
            delete *scheduler;
            *scheduler = nullptr;
        }
        return 0;
    }

    void ensurePluginMetatable(lua_State *lua)
    {
        if (luaL_newmetatable(lua, PLUGIN_METATABLE))
        {
            lua_pushcfunction(lua, onPluginGc);
            lua_setfield(lua, -2, "__gc");
        }
        lua_pop(lua, 1);
    }
}

extern "C" MESH_MORPH_TRANSITION_SCHEDULER_API int luaopen_mesh_morph_transition_scheduler(lua_State *lua)
{
    ensurePluginMetatable(lua);
    lua_newtable(lua);
    const int module = lua_absindex(lua, -1);
    auto **userdata = static_cast<MESH_MORPH_TRANSITION_SCHEDULER **>(
        lua_newuserdata(lua, sizeof(MESH_MORPH_TRANSITION_SCHEDULER *)));
    *userdata = new MESH_MORPH_TRANSITION_SCHEDULER(mbm::getMainLuaState(lua));
    MESH_MORPH_TRANSITION_SCHEDULER *scheduler = *userdata;
    mbm::plugin_stamp_userdata(lua, &PLUGIN_IDENTIFIER);
    lua_rawseti(lua, module, 1);
    luaL_getmetatable(lua, PLUGIN_METATABLE);
    lua_setmetatable(lua, module);

    lua_pushlightuserdata(lua, scheduler);
    lua_pushcclosure(lua, onTrackControllerLua, 1);
    lua_setfield(lua, module, "track");
    lua_pushlightuserdata(lua, scheduler);
    lua_pushcclosure(lua, onUntrackControllerLua, 1);
    lua_setfield(lua, module, "untrack");

    mbm::plugin_doSubscribe(lua, module, "mesh_morph_transition_scheduler");

    if (luaL_loadbuffer(lua, mesh_morph_transition_scheduler_detail::runtimeModuleLua,
            sizeof(mesh_morph_transition_scheduler_detail::runtimeModuleLua) - 1,
            "@mesh_morph_transition_scheduler/runtime.lua") != LUA_OK)
        return lua_error(lua);
    lua_pushvalue(lua, module);
    if (lua_pcall(lua, 1, 1, 0) != LUA_OK)
        return lua_error(lua);
    lua_remove(lua, module);
    return 1;
}

extern "C" MESH_MORPH_TRANSITION_SCHEDULER_API int luaopen_libmesh_morph_transition_scheduler(lua_State *lua)
{
    return luaopen_mesh_morph_transition_scheduler(lua);
}
