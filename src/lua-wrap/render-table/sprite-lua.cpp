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

extern "C" 
{
    #include <lua.h>
    #include <lauxlib.h>
    #include <lualib.h>
}

#include <lua-wrap/render-table/sprite-lua.h>
#include <lua-wrap/common-methods-lua.h>
#include <plugin-helper/user-data-lua.h>
#include <render/sprite.h>
#include <core_mbm/renderizable.h>
#include <core_mbm/scene.h>
#include <memory>

#if DEBUG_FREE_LUA
	#include <core_mbm/util-interface.h>
#endif

namespace mbm
{

    SPRITE *getSpriteFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<SPRITE **>(lua_check_userType(lua,rawi,indexTable,L_USER_TYPE_SPRITE));
        return *ud;
    }

    int onDestroySpriteLua(lua_State *lua)
    {
        SPRITE *              sprite   = getSpriteFromRawTable(lua, 1, 1);
        auto *userData = static_cast<USER_DATA_RENDER_LUA *>(sprite->getUserData());
        if (userData)
        {
            userData->unrefAllTableLua(lua);
            delete userData;
        }
        sprite->setUserData(nullptr);
    #if DEBUG_FREE_LUA
        static int  num      = 1;
        const char *fileName = sprite->getFileName();
        PRINT_IF_DEBUG("free [%s] [%s] [%d]\n",sprite->getTypeClassName(), fileName ? fileName : "NULL", num++);
    #endif
        DEVICE *             device    = DEVICE::getInstance();
        auto *userScene = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
        userScene->remove(sprite);
        delete sprite;
        return 0;
    }

	int onDestroyNoGcSpriteLua(lua_State *lua)
    {
        SPRITE *              sprite   = getSpriteFromRawTable(lua, 1, 1);
        auto *userData = static_cast<USER_DATA_RENDER_LUA *>(sprite->getUserData());
        if (userData)
        {
            userData->unrefAllTableLua(lua);
            delete userData;
        }
        sprite->setUserData(nullptr);
    #if DEBUG_FREE_LUA
        static int  num      = 1;
        const char *fileName = sprite->getFileName();
        PRINT_IF_DEBUG("free [%s] [%s] [%d]\n",sprite->getTypeClassName(), fileName ? fileName : "NULL", num++);
    #endif
        DEVICE *             device    = DEVICE::getInstance();
        auto *userScene = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
        userScene->remove(sprite);
        return 0;
    }

    int onLoadSpriteLua(lua_State *lua)
    {
        SPRITE *    sprite   = getSpriteFromRawTable(lua, 1, 1);
        const char *fileName = luaL_checkstring(lua, 2);
        if (sprite->getFileName() && strcmp(sprite->getFileName(), fileName) == 0)
        {
            lua_pushboolean(lua, 1);
            return 1;
        }
        else
        {
            sprite->release();
        }
        if (sprite->load(fileName))
            lua_pushboolean(lua, 1);
        else
            lua_pushboolean(lua, 0);
        return 1;
    }

    int onPlayArticulatedAnimationSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const int priority = static_cast<int>(luaL_optinteger(lua, 3, 0));
        const float blendDuration = static_cast<float>(luaL_optnumber(lua, 4, 0.0));
        const float weight = static_cast<float>(luaL_optnumber(lua, 5, 1.0));
        lua_pushboolean(lua, sprite->playArticulatedAnimation(
            name, priority, blendDuration, weight) ? 1 : 0);
        return 1;
    }

    int onGetTotalArticulatedAnimationsSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(sprite->getTotalArticulatedAnimations()));
        return 1;
    }

    int onGetArticulatedAnimationNameSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0
            ? sprite->getArticulatedAnimationName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name)
            lua_pushstring(lua, name);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onPauseArticulatedAnimationSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, sprite->pauseArticulatedAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onResumeArticulatedAnimationSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, sprite->resumeArticulatedAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onDisableArticulatedAnimationSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, sprite->disableArticulatedAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onSeekArticulatedAnimationSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const float time = static_cast<float>(luaL_checknumber(lua, 3));
        lua_pushboolean(lua, sprite->seekArticulatedAnimation(name, time) ? 1 : 0);
        return 1;
    }

    int onGetArticulatedAnimationTimeSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        float time = 0.0f;
        if (sprite->getArticulatedAnimationTime(name, &time))
            lua_pushnumber(lua, time);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onGetTotalArticulatedPartsSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(sprite->getTotalArticulatedParts()));
        return 1;
    }

    int onGetArticulatedPartInfoSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0)
        {
            lua_pushnil(lua);
            return 1;
        }
        uint64_t partId = 0;
        uint32_t frameIndex = 0;
        uint32_t subsetIndex = 0;
        uint64_t parentPartId = 0;
        const char *name = nullptr;
        if (!sprite->getArticulatedPartInfo(static_cast<uint32_t>(index - 1), &partId,
                                            &frameIndex, &subsetIndex, &name, &parentPartId))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 6);
        char id[17] = "";
        snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(partId));
        lua_pushstring(lua, id); lua_setfield(lua, -2, "partId");
        lua_pushinteger(lua, static_cast<lua_Integer>(frameIndex + 1)); lua_setfield(lua, -2, "frame");
        lua_pushinteger(lua, static_cast<lua_Integer>(subsetIndex + 1)); lua_setfield(lua, -2, "subset");
        lua_pushstring(lua, name ? name : ""); lua_setfield(lua, -2, "name");
        snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(parentPartId));
        lua_pushstring(lua, id); lua_setfield(lua, -2, "parentPartId");
        return 1;
    }

    int onGetArticulatedPartTransformSpriteLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 1);
        const bool byId = lua_isinteger(lua, 2) != 0;
        const char *partName = byId ? "" : luaL_checkstring(lua, 2);
        const char *space = luaL_optstring(lua, 3, "model");
        const bool worldSpace = strcmp(space, "world") == 0;
        if (!worldSpace && strcmp(space, "model") != 0)
            return luaL_error(lua, "space must be 'model' or 'world'");
        uint64_t partId = 0;
        MATRIX matrix;
        VEC3 position;
        VEC3 pivotPosition;
        float rotation[4] = {};
        VEC3 angle;
        VEC3 scale;
        const bool resolved = byId
            ? sprite->getArticulatedPartTransformById(static_cast<uint64_t>(lua_tointeger(lua, 2)),
                                                      worldSpace, &partId, &matrix, &position,
                                                      &pivotPosition, rotation, &angle, &scale)
            : sprite->getArticulatedPartTransform(partName, worldSpace, &partId, &matrix,
                                                  &position, &pivotPosition, rotation, &angle, &scale);
        if (!resolved)
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 9);
        char id[17] = "";
        snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(partId));
        lua_pushstring(lua, id); lua_setfield(lua, -2, "partId");
        lua_pushstring(lua, partName); lua_setfield(lua, -2, "name");
        lua_pushstring(lua, space); lua_setfield(lua, -2, "space");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, position.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, position.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, position.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "position");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, pivotPosition.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, pivotPosition.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, pivotPosition.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "pivotPosition");
        lua_createtable(lua, 0, 4);
        lua_pushnumber(lua, rotation[0]); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, rotation[1]); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, rotation[2]); lua_setfield(lua, -2, "z");
        lua_pushnumber(lua, rotation[3]); lua_setfield(lua, -2, "w");
        lua_setfield(lua, -2, "rotation");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, angle.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, angle.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, angle.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "angle");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, scale.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, scale.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, scale.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "scale");
        lua_createtable(lua, 16, 0);
        for (int matrixIndex = 0; matrixIndex < 16; ++matrixIndex)
        {
            lua_pushnumber(lua, matrix.p[matrixIndex]);
            lua_rawseti(lua, -2, matrixIndex + 1);
        }
        lua_setfield(lua, -2, "matrix");
        return 1;
    }

    // Background-thread-friendly equivalent of "load". The callback/thread refs are temporary and
    // the self value is weak; USER_DATA_RENDER_LUA cancels the context before object reclamation.
    namespace
    {
        struct AsyncLoadCtxSprite
        {
            lua_State *lua;
            RENDERIZABLE *owner;
            int        refCallback;
            int        refThread;
            bool       cancelled;
        };

        void cancelAsyncLoadSprite(lua_State *lua, void *pendingAsync)
        {
            auto *ctx = static_cast<AsyncLoadCtxSprite *>(pendingAsync);
            ctx->cancelled = true;
            plugin_weak_registry_clear(lua, ctx);
            if (ctx->refCallback != LUA_NOREF)
            {
                luaL_unref(lua, LUA_REGISTRYINDEX, ctx->refCallback);
                ctx->refCallback = LUA_NOREF;
            }
            if (ctx->refThread != LUA_NOREF)
            {
                luaL_unref(lua, LUA_REGISTRYINDEX, ctx->refThread);
                ctx->refThread = LUA_NOREF;
            }
        }

        void finishAsyncLoadSprite(AsyncLoadCtxSprite *ctx)
        {
            lua_State *lua = ctx->lua;
            if (RENDERIZABLE::isAlive(ctx->owner))
            {
                auto *userData = static_cast<USER_DATA_RENDER_LUA *>(ctx->owner->getUserData());
                if (userData && userData->pendingAsync == ctx)
                {
                    userData->pendingAsync = nullptr;
                    userData->cancelPendingAsync = nullptr;
                }
            }
            cancelAsyncLoadSprite(lua, ctx);
        }
    }

    int onLoadAsyncSpriteLua(lua_State *lua)
    {
        SPRITE *    sprite   = getSpriteFromRawTable(lua, 1, 1);
        const char *fileName = luaL_checkstring(lua, 2);
        if (lua_type(lua, 3) != LUA_TFUNCTION)
            return lua_error_debug(lua, "expected [function] as callback for loadAsync");
        auto *userData = static_cast<USER_DATA_RENDER_LUA *>(sprite->getUserData());
        if (userData)
            userData->cancelPendingAsyncLoad(lua);
        auto ctx         = std::make_shared<AsyncLoadCtxSprite>();
        ctx->lua         = lua;
        ctx->owner       = sprite;
        ctx->cancelled   = false;
        lua_pushvalue(lua, 3);
        ctx->refCallback = luaL_ref(lua, LUA_REGISTRYINDEX);
        plugin_weak_registry_set(lua, ctx.get(), 1);
        lua_pushthread(lua);
        ctx->refThread   = luaL_ref(lua, LUA_REGISTRYINDEX);
        if (userData)
        {
            userData->pendingAsync = ctx.get();
            userData->cancelPendingAsync = cancelAsyncLoadSprite;
        }
        sprite->loadAsync(fileName, [ctx](bool success)
        {
            lua_State *lua = ctx->lua;
            bool callbackFailed = false;
            std::string callbackError;
            if (!ctx->cancelled && RENDERIZABLE::isAlive(ctx->owner))
            {
                lua_rawgeti(lua, LUA_REGISTRYINDEX, ctx->refCallback);
                if (lua_isfunction(lua, -1))
                {
                    plugin_weak_registry_get(lua, ctx.get());
                    if (lua_isnil(lua, -1))
                    {
                        lua_pop(lua, 2);
                    }
                    else
                    {
                        lua_pushboolean(lua, success);
                        if (lua_pcall(lua, 2, 0, 0))
                        {
                            callbackFailed = true;
                            callbackError = lua_tostring(lua, -1) ? lua_tostring(lua, -1) : "unknown Lua callback error";
                        }
                    }
                }
                else
                {
                    lua_pop(lua, 1);
                }
            }
            finishAsyncLoadSprite(ctx.get());
            if (callbackFailed)
                lua_error_debug(lua, "\n%s", callbackError.c_str());
        });
        return 0;
    }

    int onNewSpriteLua(lua_State *lua)
    {
        const int top                = lua_gettop(lua);
        luaL_Reg  regSpriteMethods[] = {{"load", onLoadSpriteLua}, {"loadAsync", onLoadAsyncSpriteLua},
                                        {"playArticulatedAnimation", onPlayArticulatedAnimationSpriteLua},
                                        {"getTotalArticulatedAnimations", onGetTotalArticulatedAnimationsSpriteLua},
                                        {"getArticulatedAnimationName", onGetArticulatedAnimationNameSpriteLua},
                                        {"pauseArticulatedAnimation", onPauseArticulatedAnimationSpriteLua},
                                        {"resumeArticulatedAnimation", onResumeArticulatedAnimationSpriteLua},
                                        {"disableArticulatedAnimation", onDisableArticulatedAnimationSpriteLua},
                                        {"seekArticulatedAnimation", onSeekArticulatedAnimationSpriteLua},
                                        {"getArticulatedAnimationTime", onGetArticulatedAnimationTimeSpriteLua},
                                        {"getTotalArticulatedParts", onGetTotalArticulatedPartsSpriteLua},
                                        {"getArticulatedPartInfo", onGetArticulatedPartInfoSpriteLua},
                                        {"getArticulatedPartTransform", onGetArticulatedPartTransformSpriteLua},
                                        {"getArticulatedPartTransformById", onGetArticulatedPartTransformSpriteLua},
                                        {nullptr, nullptr}};

        SELF_ADD_COMMON_METHODS selfMethods(regSpriteMethods);
        const luaL_Reg *             regMethods = selfMethods.get();

        VEC3 position(0, 0, 0);
        bool is2dw = true;
        bool is2ds = true;
        bool is3d = false;
        for (int i = 2; i <= top; ++i)
        {
            switch (i)
            {
                case 2:
                {
                    getTypeWordRenderizableLua(lua,i,is2dw,is2ds,is3d);
                }
                break;
                case 3: // x
                {
                    position.x = luaL_checknumber(lua, i);
                }
                break;
                case 4: // y
                {
                    position.y = luaL_checknumber(lua, i);
                }
                break;
                case 5: // z
                {
                    position.z = luaL_checknumber(lua, i);
                }
                break;
                default: {
                }
                break;
            }
        }
        lua_settop(lua, 0);
        lua_createtable(lua, 0, selfMethods.getSize());
        luaL_setfuncs(lua, regMethods, 0);
        luaL_getmetatable(lua, "_mbmSprite");
        lua_setmetatable(lua, -2);
        DEVICE *         device      = DEVICE::getInstance();
        auto **             udata       = static_cast<SPRITE **>(lua_newuserdata(lua, sizeof(SPRITE *)));
        auto               sprite      = new SPRITE(device->getScene(), is3d, is2ds);
        auto tableLuaMbm = new USER_DATA_RENDER_LUA();
        sprite->setUserData(tableLuaMbm);
        *udata                            = sprite;
        VEC3 &spritePosition              = sprite->getPosition();
        if (position.x != 0.0f) //-V550
            spritePosition.x = position.x;
        if (position.y != 0.0f) //-V550
            spritePosition.y = position.y;
        if (position.z != 0.0f) //-V550
            spritePosition.z = position.z;

        /* trick to ensure that we will receive the expected metatable type expected metatable type. */
        const char* __userdata_name = getUserTypeAsString(L_USER_TYPE_SPRITE);
        luaL_getmetatable(lua,__userdata_name);
        lua_setmetatable(lua,-2);
        /* end trick */

        lua_rawseti(lua, -2, 1);
        return 1;
    }

	int onNewSpriteNoGcLua(lua_State *lua,RENDERIZABLE * renderizable)
	{
		lua_settop(lua,0);
		if(renderizable == nullptr || renderizable->getUserData() != nullptr)
			return false;
		
		//table
		luaL_Reg  regSpriteMethods[] = {{"load", onLoadSpriteLua}, {"loadAsync", onLoadAsyncSpriteLua},
                                        {"playArticulatedAnimation", onPlayArticulatedAnimationSpriteLua},
                                        {"getTotalArticulatedAnimations", onGetTotalArticulatedAnimationsSpriteLua},
                                        {"getArticulatedAnimationName", onGetArticulatedAnimationNameSpriteLua},
                                        {"pauseArticulatedAnimation", onPauseArticulatedAnimationSpriteLua},
                                        {"resumeArticulatedAnimation", onResumeArticulatedAnimationSpriteLua},
                                        {"disableArticulatedAnimation", onDisableArticulatedAnimationSpriteLua},
                                        {"seekArticulatedAnimation", onSeekArticulatedAnimationSpriteLua},
                                        {"getArticulatedAnimationTime", onGetArticulatedAnimationTimeSpriteLua},
                                        {nullptr, nullptr}};

        SELF_ADD_COMMON_METHODS selfMethods(regSpriteMethods);
        const luaL_Reg *             regMethods = selfMethods.get();
        
		lua_createtable(lua, 0, selfMethods.getSize());//the table renderizable
		luaL_setfuncs(lua, regMethods, 0);//Registers all functions in the array l (see luaL_Reg) into the table on the top of the stack 
        

		//Metatable
		luaL_Reg regSpriteMethodsMetaTable[] = {
                                       {"__newindex", onNewIndexRenderizableLua},
                                       {"__index", onIndexRenderizableLua},
                                       {"__gc", onDestroyNoGcSpriteLua},
                                       {"__close", onDestroyRenderizable},
                                       {nullptr, nullptr}};

		lua_newtable(lua);//the metatable from renderizable
		luaL_setfuncs(lua, regSpriteMethodsMetaTable, 0);//Registers all functions in the array l (see luaL_Reg) into the table on the top of the stack 
		lua_setmetatable(lua,-2);
		
		auto ** udata             = static_cast<SPRITE **>(lua_newuserdata(lua, sizeof(SPRITE *)));
        auto sprite               = static_cast<SPRITE*>(renderizable);
		auto user_data            = new USER_DATA_RENDER_LUA();
        renderizable->setUserData(user_data);
        *udata                    = sprite;
        
		/* trick to ensure that we will receive the expected metatable type expected metatable type. */
        const char* __userdata_name = getUserTypeAsString(L_USER_TYPE_SPRITE);
        luaL_getmetatable(lua,__userdata_name);
		lua_setmetatable(lua,-2);//metatable from user data
		/* end trick */

        lua_rawseti(lua, -2, 1);//userdata as raw index in the table renderizable
		
		user_data->refTableLua(lua, 1, &user_data->ref_MeAsTable);//always ref to be able to retrieve 
		return 1;
	}

    void registerClassSprite(lua_State *lua)
    {
        luaL_Reg regSpriteMethods[] = {{"new", onNewSpriteLua},
                                       {"__newindex", onNewIndexRenderizableLua},
                                       {"__index", onIndexRenderizableLua},
                                       {"__gc", onDestroySpriteLua},
                                       {"__close", onDestroyRenderizable},
                                       {nullptr, nullptr}};
        luaL_newmetatable(lua, "_mbmSprite");
        luaL_setfuncs(lua, regSpriteMethods, 0);
        lua_setglobal(lua, "sprite");
        lua_settop(lua,0);
    }
};
