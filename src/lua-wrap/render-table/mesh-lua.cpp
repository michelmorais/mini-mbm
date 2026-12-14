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

#include <lua-wrap/render-table/mesh-lua.h>

#include <cstring>
#include <cstdlib>
#include <memory>
#include <vector>
#include <plugin-helper/user-data-lua.h>
#include <lua-wrap/common-methods-lua.h>
#include <core_mbm/mesh-manager.h>
#include <render/mesh.h>
#include <core_mbm/renderizable.h>
#include <platform/mismatch-platform.h>
#include <core_mbm/scene.h>

#if DEBUG_FREE_LUA
	#include <core_mbm/util-interface.h>
#endif

namespace mbm
{

    MESH *getMeshFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<MESH **>(lua_check_userType(lua,rawi,indexTable,L_USER_TYPE_MESH));
        return *ud;
    }

    int onDestroyMeshLua(lua_State *lua)
    {
        MESH *                mesh     = getMeshFromRawTable(lua, 1, 1);
        auto *userData = static_cast<USER_DATA_RENDER_LUA *>(mesh->getUserData());
        if (userData)
        {
            userData->unrefAllTableLua(lua);
            delete userData;
        }
        mesh->setUserData(nullptr);
    #if DEBUG_FREE_LUA
        const char *fileName = mesh->getFileName();
        static int  num      = 1;
        PRINT_IF_DEBUG("free [%s] [%s] [%d]\n",mesh->getTypeClassName(), fileName ? fileName : "NULL", num++);
    #endif
        DEVICE *             device    = DEVICE::getInstance();
        auto *userScene = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
        userScene->remove(mesh);
        delete mesh;
        return 0;
    }

	int onDestroyNoGcMeshLua(lua_State *lua)
    {
        MESH *                mesh     = getMeshFromRawTable(lua, 1, 1);
        auto *userData = static_cast<USER_DATA_RENDER_LUA *>(mesh->getUserData());
        if (userData)
        {
            userData->unrefAllTableLua(lua);
            delete userData;
        }
        mesh->setUserData(nullptr);
    #if DEBUG_FREE_LUA
        const char *fileName = mesh->getFileName();
        static int  num      = 1;
        PRINT_IF_DEBUG("free [%s] [%s] [%d]\n",mesh->getTypeClassName(), fileName ? fileName : "NULL", num++);
    #endif
        DEVICE *             device    = DEVICE::getInstance();
        auto *userScene = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
        userScene->remove(mesh);
        return 0;
    }

    int onLoadMeshLua(lua_State *lua)
    {
        MESH *      mesh     = getMeshFromRawTable(lua, 1, 1);
        const char *fileName = luaL_checkstring(lua, 2);
        if (mesh->getFileName() && strcmp(mesh->getFileName(), fileName) == 0)
        {
            lua_pushboolean(lua, 1);
            return 1;
        }
        else
        {
            mesh->release();
        }
        if (mesh->load(fileName))
            lua_pushboolean(lua, 1);
        else
            lua_pushboolean(lua, 0);
        return 1;
    }

    int onPlayArticulatedAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const int priority = static_cast<int>(luaL_optinteger(lua, 3, 0));
        const float blendDuration = static_cast<float>(luaL_optnumber(lua, 4, 0.0));
        const float weight = static_cast<float>(luaL_optnumber(lua, 5, 1.0));
        lua_pushboolean(lua, mesh->playArticulatedAnimation(
            name, priority, blendDuration, weight) ? 1 : 0);
        return 1;
    }

    int onGetTotalArticulatedAnimationsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getTotalArticulatedAnimations()));
        return 1;
    }

    int onGetArticulatedAnimationNameLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0
            ? mesh->getArticulatedAnimationName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name)
            lua_pushstring(lua, name);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onGetArticulatedAnimationDurationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        float duration = 0.0f;
        if (mesh->getArticulatedAnimationDuration(luaL_checkstring(lua, 2), &duration))
            lua_pushnumber(lua, duration);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onPauseArticulatedAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->pauseArticulatedAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onResumeArticulatedAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->resumeArticulatedAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onDisableArticulatedAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->disableArticulatedAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onSeekArticulatedAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const float time = static_cast<float>(luaL_checknumber(lua, 3));
        lua_pushboolean(lua, mesh->seekArticulatedAnimation(name, time) ? 1 : 0);
        return 1;
    }

    int onGetArticulatedAnimationTimeLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        float time = 0.0f;
        if (mesh->getArticulatedAnimationTime(name, &time))
            lua_pushnumber(lua, time);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onGetTotalArticulatedPartsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getTotalArticulatedParts()));
        return 1;
    }

    int onGetArticulatedPartInfoLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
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
        if (!mesh->getArticulatedPartInfo(static_cast<uint32_t>(index - 1), &partId,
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

    int onGetArticulatedPartTransformLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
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
            ? mesh->getArticulatedPartTransformById(static_cast<uint64_t>(lua_tointeger(lua, 2)),
                                                    worldSpace, &partId, &matrix, &position,
                                                    &pivotPosition, rotation, &angle, &scale)
            : mesh->getArticulatedPartTransform(partName, worldSpace, &partId, &matrix,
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

    int onGetTotalSkeletalAnimationsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getTotalSkeletalAnimations()));
        return 1;
    }

    int onGetSkeletalAnimationNameLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0
            ? mesh->getSkeletalAnimationName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onGetSkeletalAnimationDurationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        float duration = 0.0f;
        if (index > 0 && mesh->getSkeletalAnimationDuration(static_cast<uint32_t>(index - 1), &duration))
            lua_pushnumber(lua, duration);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onGetTotalSkeletalWeightProfilesLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getTotalSkeletalWeightProfiles()));
        return 1;
    }

    int onGetSkeletalWeightProfileNameLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0
            ? mesh->getSkeletalWeightProfileName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onSetSkeletalWeightProfileLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        lua_pushboolean(lua, index > 0 &&
            mesh->setSkeletalWeightProfile(static_cast<uint32_t>(index - 1)) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalWeightProfileLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getSkeletalWeightProfile() + 1));
        return 1;
    }

    uint32_t morphTargetIndex(lua_State *lua, MESH *mesh, const int index)
    {
        if (lua_type(lua, index) == LUA_TSTRING)
        {
            const char *name = luaL_checkstring(lua, index);
            for (uint32_t target = 0; target < mesh->getTotalMorphTargets(); ++target)
                if (std::strcmp(mesh->getMorphTargetName(target), name) == 0) return target;
            return UINT32_MAX;
        }
        const lua_Integer value = luaL_checkinteger(lua, index);
        return value > 0 && static_cast<uint64_t>(value) <= mesh->getTotalMorphTargets()
            ? static_cast<uint32_t>(value - 1) : UINT32_MAX;
    }

    int onGetTotalMorphTargetsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getTotalMorphTargets()));
        return 1;
    }

    int onGetMorphTargetNameLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0 ? mesh->getMorphTargetName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onGetMorphTargetInfoLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0 || static_cast<uint32_t>(index - 1) >= mesh->getTotalMorphTargets())
        { lua_pushnil(lua); return 1; }
        const uint32_t target = static_cast<uint32_t>(index - 1);
        char id[17] = "";
        snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(mesh->getMorphTargetId(target)));
        lua_createtable(lua, 0, 4);
        lua_pushstring(lua, id); lua_setfield(lua, -2, "id");
        lua_pushstring(lua, mesh->getMorphTargetName(target)); lua_setfield(lua, -2, "name");
        lua_pushstring(lua, mesh->getMorphTargetConvention(target)); lua_setfield(lua, -2, "convention");
        lua_pushnumber(lua, mesh->getMorphTargetDefaultWeight(target)); lua_setfield(lua, -2, "defaultWeight");
        return 1;
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    int onGetMorphTransitionInfoLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        MESH_MORPH_TRANSITION_INFO info;
        if (!mesh->getMorphTransitionInfo(info))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 15);
        lua_pushboolean(lua, info.pairedMeshMode ? 1 : 0); lua_setfield(lua, -2, "pairedMeshMode");
        lua_pushstring(lua, info.name); lua_setfield(lua, -2, "name");
        lua_pushstring(lua, info.forwardCarrierPath); lua_setfield(lua, -2, "forwardCarrierPath");
        lua_pushstring(lua, info.reverseCarrierPath); lua_setfield(lua, -2, "reverseCarrierPath");
        lua_pushstring(lua, info.destinationPath); lua_setfield(lua, -2, "destinationPath");
        lua_pushstring(lua, info.forwardTargetName); lua_setfield(lua, -2, "forwardTargetName");
        lua_pushstring(lua, info.reverseTargetName); lua_setfield(lua, -2, "reverseTargetName");
        lua_pushstring(lua, info.forwardTextureAtlasPath); lua_setfield(lua, -2, "forwardTextureAtlasPath");
        lua_pushstring(lua, info.reverseTextureAtlasPath); lua_setfield(lua, -2, "reverseTextureAtlasPath");
        lua_pushstring(lua, info.sourceAnimationName); lua_setfield(lua, -2, "sourceAnimationName");
        lua_pushstring(lua, info.destinationAnimationName); lua_setfield(lua, -2, "destinationAnimationName");
        lua_pushnumber(lua, info.crossoverProgress); lua_setfield(lua, -2, "crossoverProgress");
        lua_pushnumber(lua, info.defaultDuration); lua_setfield(lua, -2, "defaultDuration");
        lua_pushnumber(lua, info.sourceHandoffTime); lua_setfield(lua, -2, "sourceHandoffTime");
        lua_pushnumber(lua, info.destinationStartTime); lua_setfield(lua, -2, "destinationStartTime");
        return 1;
    }
#endif

    int onSetMorphWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const uint32_t target = morphTargetIndex(lua, mesh, 2);
        const float weight = static_cast<float>(luaL_checknumber(lua, 3));
        const bool ok = target != UINT32_MAX && mesh->setMorphWeight(target, weight);
        lua_pushboolean(lua, ok ? 1 : 0);
        return 1;
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    int onSetMorphTextureBlendLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *targetName = luaL_checkstring(lua, 2);
        const char *texturePath = luaL_checkstring(lua, 3);
        lua_pushboolean(lua, mesh->setMorphTextureBlend(targetName, texturePath) ? 1 : 0);
        return 1;
    }

    int onClearMorphTextureBlendLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->clearMorphTextureBlend() ? 1 : 0);
        return 1;
    }
#endif

    int onGetMorphWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const uint32_t target = morphTargetIndex(lua, mesh, 2);
        float weight = 0.0f;
        if (target == UINT32_MAX || !mesh->getMorphWeight(target, &weight)) { lua_pushnil(lua); return 1; }
        lua_pushnumber(lua, weight);
        return 1;
    }

    int onClearMorphWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const uint32_t target = morphTargetIndex(lua, mesh, 2);
        lua_pushboolean(lua, target != UINT32_MAX && mesh->clearMorphWeight(target) ? 1 : 0);
        return 1;
    }

    int onResetMorphWeightsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->resetMorphWeights() ? 1 : 0);
        return 1;
    }

    int onGetTotalMorphClipsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(mesh->getTotalMorphClips()));
        return 1;
    }

    int onGetMorphClipNameLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0 ? mesh->getMorphClipName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onGetMorphClipDurationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        float duration = 0.0f;
        if (index <= 0 || !mesh->getMorphClipDuration(static_cast<uint32_t>(index - 1), &duration))
        { lua_pushnil(lua); return 1; }
        lua_pushnumber(lua, duration);
        return 1;
    }

    int onPlayMorphAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->playMorphAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onPauseMorphAnimationLua(lua_State *lua)
    { MESH *mesh = getMeshFromRawTable(lua, 1, 1); lua_pushboolean(lua, mesh->pauseMorphAnimation() ? 1 : 0); return 1; }
    int onResumeMorphAnimationLua(lua_State *lua)
    { MESH *mesh = getMeshFromRawTable(lua, 1, 1); lua_pushboolean(lua, mesh->resumeMorphAnimation() ? 1 : 0); return 1; }
    int onStopMorphAnimationLua(lua_State *lua)
    { MESH *mesh = getMeshFromRawTable(lua, 1, 1); lua_pushboolean(lua, mesh->stopMorphAnimation() ? 1 : 0); return 1; }
    int onSeekMorphAnimationLua(lua_State *lua)
    { MESH *mesh = getMeshFromRawTable(lua, 1, 1); lua_pushboolean(lua, mesh->seekMorphAnimation(static_cast<float>(luaL_checknumber(lua, 2))) ? 1 : 0); return 1; }
    int onGetMorphAnimationTimeLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1); float time = 0.0f;
        if (mesh->getMorphAnimationTime(&time)) lua_pushnumber(lua, time); else lua_pushnil(lua);
        return 1;
    }
    int onSetMorphAnimationPlaybackSpeedLua(lua_State *lua)
    { MESH *mesh = getMeshFromRawTable(lua, 1, 1); lua_pushboolean(lua, mesh->setMorphAnimationPlaybackSpeed(static_cast<float>(luaL_checknumber(lua, 2))) ? 1 : 0); return 1; }
    int onGetMorphAnimationPlaybackSpeedLua(lua_State *lua)
    { MESH *mesh = getMeshFromRawTable(lua, 1, 1); lua_pushnumber(lua, mesh->getMorphAnimationPlaybackSpeed()); return 1; }

    int onGetMorphAnimationReportLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        MORPH_ANIMATION_REPORT report;
        mesh->getMorphAnimationReport(report);
        lua_createtable(lua, 0, 16);
        lua_pushinteger(lua, report.targetCount); lua_setfield(lua, -2, "targetCount");
        lua_pushinteger(lua, report.clipCount); lua_setfield(lua, -2, "clipCount");
        lua_pushinteger(lua, static_cast<lua_Integer>(report.deformationCount)); lua_setfield(lua, -2, "deformationCount");
        lua_pushinteger(lua, static_cast<lua_Integer>(report.uploadCount)); lua_setfield(lua, -2, "uploadCount");
        lua_pushboolean(lua, report.ready ? 1 : 0); lua_setfield(lua, -2, "ready");
        lua_pushboolean(lua, report.playing ? 1 : 0); lua_setfield(lua, -2, "playing");
        lua_pushboolean(lua, report.paused ? 1 : 0); lua_setfield(lua, -2, "paused");
        lua_pushinteger(lua, report.clipIndex == UINT32_MAX ? 0 : static_cast<lua_Integer>(report.clipIndex + 1)); lua_setfield(lua, -2, "clipIndex");
        lua_pushnumber(lua, report.clipTime); lua_setfield(lua, -2, "clipTime");
        lua_pushnumber(lua, report.clipDuration); lua_setfield(lua, -2, "clipDuration");
        lua_pushnumber(lua, report.playbackSpeed); lua_setfield(lua, -2, "playbackSpeed");
        if (report.clipName) lua_pushstring(lua, report.clipName); else lua_pushnil(lua);
        lua_setfield(lua, -2, "clipName");
        lua_pushstring(lua, report.executionPath); lua_setfield(lua, -2, "executionPath");
        lua_pushstring(lua, report.morphExecutionPath); lua_setfield(lua, -2, "morphExecutionPath");
        lua_pushstring(lua, report.morphStatus); lua_setfield(lua, -2, "morphStatus");
        lua_pushstring(lua, report.status); lua_setfield(lua, -2, "status");
        return 1;
    }

    int onSetSkeletalSkinningMethodLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *method = luaL_checkstring(lua, 2);
        SKELETAL_SHADER_METHOD selected;
        if (std::strcmp(method, "lbs") == 0)
            selected = SKELETAL_SHADER_METHOD::LBS;
        else if (std::strcmp(method, "dqs") == 0)
            selected = SKELETAL_SHADER_METHOD::DQS_RIGID;
        else if (std::strcmp(method, "auto") == 0)
            selected = SKELETAL_SHADER_METHOD::AUTO;
        else
            return luaL_error(lua, "skeletal skinning method must be 'lbs', 'dqs', or 'auto'");
        lua_pushboolean(lua, mesh->setSkeletalSkinningMethod(selected) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalSkinningMethodLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const SKELETAL_SHADER_METHOD method = mesh->getSkeletalSkinningMethod();
        lua_pushstring(lua, method == SKELETAL_SHADER_METHOD::AUTO ? "auto" :
            method == SKELETAL_SHADER_METHOD::DQS_RIGID ? "dqs" : "lbs");
        return 1;
    }

    int onGetResolvedSkeletalSkinningMethodLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const SKELETAL_SHADER_METHOD method = mesh->getResolvedSkeletalSkinningMethod();
        lua_pushstring(lua, method == SKELETAL_SHADER_METHOD::NONE ? "unresolved" :
            method == SKELETAL_SHADER_METHOD::DQS_RIGID ? "dqs" : "lbs");
        return 1;
    }

    int onSetSkeletalExecutionPathLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *path = luaL_checkstring(lua, 2);
        SKELETAL_EXECUTION_PATH selected;
        if (std::strcmp(path, "gpu") == 0)
            selected = SKELETAL_EXECUTION_PATH::GPU;
        else if (std::strcmp(path, "cpu") == 0)
            selected = SKELETAL_EXECUTION_PATH::CPU;
        else if (std::strcmp(path, "auto") == 0)
            selected = SKELETAL_EXECUTION_PATH::AUTO;
        else
            return luaL_error(lua, "skeletal execution path must be 'gpu', 'cpu', or 'auto'");
        lua_pushboolean(lua, mesh->setSkeletalExecutionPath(selected) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalExecutionPathLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const SKELETAL_EXECUTION_PATH path = mesh->getSkeletalExecutionPath();
        lua_pushstring(lua, path == SKELETAL_EXECUTION_PATH::AUTO ? "auto" :
            path == SKELETAL_EXECUTION_PATH::CPU ? "cpu" : "gpu");
        return 1;
    }

    int onGetResolvedSkeletalExecutionPathLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushstring(lua, mesh->getResolvedSkeletalExecutionPath() == SKELETAL_EXECUTION_PATH::CPU
            ? "cpu" : "gpu");
        return 1;
    }

    int onGetSkeletalSkinningReportLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *status = nullptr, *resolutionReason = nullptr;
        uint32_t requiredBoneCount = 0, effectiveBoneCapacity = 0;
        const char *executionPath = nullptr, *executionStatus = nullptr;
        const char *requestedExecutionPath = nullptr, *resolvedExecutionPath = nullptr, *executionReason = nullptr;
        mesh->getSkeletalSkinningReport(&status, &resolutionReason, &requiredBoneCount,
                                        &effectiveBoneCapacity, &executionPath, &executionStatus,
                                        &requestedExecutionPath, &resolvedExecutionPath, &executionReason);
        lua_createtable(lua, 0, 12);
        lua_pushstring(lua, status ? status : "unknown");
        lua_setfield(lua, -2, "status");
        lua_pushinteger(lua, static_cast<lua_Integer>(requiredBoneCount));
        lua_setfield(lua, -2, "requiredBoneCount");
        lua_pushinteger(lua, static_cast<lua_Integer>(effectiveBoneCapacity));
        lua_setfield(lua, -2, "effectiveBoneCapacity");
        const SKELETAL_SHADER_METHOD requested = mesh->getSkeletalSkinningMethod();
        lua_pushstring(lua, requested == SKELETAL_SHADER_METHOD::AUTO ? "auto" :
            requested == SKELETAL_SHADER_METHOD::DQS_RIGID ? "dqs" : "lbs");
        lua_setfield(lua, -2, "requestedMethod");
        const SKELETAL_SHADER_METHOD resolved = mesh->getResolvedSkeletalSkinningMethod();
        lua_pushstring(lua, resolved == SKELETAL_SHADER_METHOD::NONE ? "unresolved" :
            resolved == SKELETAL_SHADER_METHOD::DQS_RIGID ? "dqs" : "lbs");
        lua_setfield(lua, -2, "resolvedMethod");
        lua_pushstring(lua, resolutionReason ? resolutionReason : "unknown");
        lua_setfield(lua, -2, "resolutionReason");
        lua_pushstring(lua, executionPath ? executionPath : "gpu");
        lua_setfield(lua, -2, "executionPath");
        lua_pushstring(lua, requestedExecutionPath ? requestedExecutionPath : "auto");
        lua_setfield(lua, -2, "requestedExecutionPath");
        lua_pushstring(lua, resolvedExecutionPath ? resolvedExecutionPath : "gpu");
        lua_setfield(lua, -2, "resolvedExecutionPath");
        lua_pushstring(lua, executionStatus ? executionStatus : "unknown");
        lua_setfield(lua, -2, "executionStatus");
        lua_pushstring(lua, executionReason ? executionReason : "unknown");
        lua_setfield(lua, -2, "executionReason");
        return 1;
    }

    int onSetSkeletalAuthoringPaletteLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *methodName = luaL_checkstring(lua, 2);
        const SKELETAL_SHADER_METHOD method = std::strcmp(methodName, "dqs") == 0
            ? SKELETAL_SHADER_METHOD::DQS_RIGID : std::strcmp(methodName, "lbs") == 0
            ? SKELETAL_SHADER_METHOD::LBS : SKELETAL_SHADER_METHOD::NONE;
        luaL_checktype(lua, 3, LUA_TTABLE);
        const size_t count = lua_rawlen(lua, 3);
        std::vector<float> rows(count);
        for (size_t index = 0; index < count; ++index)
        {
            lua_rawgeti(lua, 3, static_cast<lua_Integer>(index + 1));
            rows[index] = static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 1);
        }
        const float time = static_cast<float>(luaL_checknumber(lua, 4));
        luaL_checktype(lua, 5, LUA_TTABLE);
        const size_t boneCount=lua_rawlen(lua,5);
        std::vector<uint64_t> boneIds(boneCount);
        for (size_t index=0; index<boneCount; ++index)
        {
            lua_rawgeti(lua,5,static_cast<lua_Integer>(index+1));
            const char *boneId=luaL_checkstring(lua,-1);
            char *end=nullptr;
            boneIds[index]=static_cast<uint64_t>(std::strtoull(boneId,&end,16));
            if (!end || end==boneId || *end!='\0')
                return luaL_error(lua,"ordered bone identity %d is not hexadecimal",static_cast<int>(index+1));
            lua_pop(lua,1);
        }
        char errorOut[255]="";
        const bool applied=mesh->setSkeletalAuthoringPalette(method, rows.data(),
            static_cast<uint32_t>(rows.size()),boneIds.data(),
            static_cast<uint32_t>(boneIds.size()),time,errorOut,static_cast<int>(sizeof(errorOut)));
        lua_pushboolean(lua,applied);
        if (applied) lua_pushnil(lua); else lua_pushstring(lua,errorOut);
        return 2;
    }

    int onPlaySkeletalAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->playSkeletalAnimation(luaL_checkstring(lua, 2)) ? 1 : 0);
        return 1;
    }

    int onCrossFadeSkeletalAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->crossFadeSkeletalAnimation(
            luaL_checkstring(lua, 2), static_cast<float>(luaL_checknumber(lua, 3))) ? 1 : 0);
        return 1;
    }

    int onPauseSkeletalAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->pauseSkeletalAnimation() ? 1 : 0);
        return 1;
    }

    int onResumeSkeletalAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->resumeSkeletalAnimation() ? 1 : 0);
        return 1;
    }

    int onStopSkeletalAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->stopSkeletalAnimation() ? 1 : 0);
        return 1;
    }

    int onSeekSkeletalAnimationLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->seekSkeletalAnimation(
            static_cast<float>(luaL_checknumber(lua, 2))) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalAnimationTimeLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        float time = 0.0f;
        if (mesh->getSkeletalAnimationTime(&time)) lua_pushnumber(lua, time); else lua_pushnil(lua);
        return 1;
    }

    int onSetSkeletalAnimationPlaybackSpeedLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->setSkeletalAnimationPlaybackSpeed(
            static_cast<float>(luaL_checknumber(lua, 2))) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalAnimationPlaybackSpeedLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushnumber(lua, mesh->getSkeletalAnimationPlaybackSpeed());
        return 1;
    }

    int onPlaySkeletalAnimationAbsoluteLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->playSkeletalAnimationAbsoluteLayer(
            luaL_checkstring(lua, 2), static_cast<float>(luaL_checknumber(lua, 3))) ? 1 : 0);
        return 1;
    }

    int onPlaySkeletalAnimationAdditiveLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->playSkeletalAnimationAdditiveLayer(
            luaL_checkstring(lua, 2), static_cast<float>(luaL_checknumber(lua, 3))) ? 1 : 0);
        return 1;
    }

    int onPauseSkeletalAnimationLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->pauseSkeletalAnimationLayer() ? 1 : 0);
        return 1;
    }

    int onResumeSkeletalAnimationLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->resumeSkeletalAnimationLayer() ? 1 : 0);
        return 1;
    }

    int onIsSkeletalAnimationLayerPausedLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->isSkeletalAnimationLayerPaused() ? 1 : 0);
        return 1;
    }

    int onStopSkeletalAnimationAbsoluteLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->stopSkeletalAnimationAbsoluteLayer() ? 1 : 0);
        return 1;
    }

    int onSeekSkeletalAnimationAbsoluteLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->seekSkeletalAnimationAbsoluteLayer(
            static_cast<float>(luaL_checknumber(lua, 2))) ? 1 : 0);
        return 1;
    }

    int onSetSkeletalAnimationAbsoluteLayerWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->setSkeletalAnimationAbsoluteLayerWeight(
            static_cast<float>(luaL_checknumber(lua, 2))) ? 1 : 0);
        return 1;
    }

    int onFadeSkeletalAnimationAbsoluteLayerLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->fadeSkeletalAnimationAbsoluteLayer(
            static_cast<float>(luaL_checknumber(lua, 2)),
            static_cast<float>(luaL_checknumber(lua, 3))) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalAnimationAbsoluteLayerWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        float weight = 0.0f;
        if (mesh->getSkeletalAnimationAbsoluteLayerWeight(&weight)) lua_pushnumber(lua, weight);
        else lua_pushnil(lua);
        return 1;
    }

    int onGetSkeletalAnimationAbsoluteLayerTimeLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        float time = 0.0f;
        if (mesh->getSkeletalAnimationAbsoluteLayerTime(&time)) lua_pushnumber(lua, time);
        else lua_pushnil(lua);
        return 1;
    }

    uint64_t checkSkeletalBoneId(lua_State *lua, const int index)
    {
        const char *text = luaL_checkstring(lua, index);
        char *end = nullptr;
        const uint64_t id = static_cast<uint64_t>(std::strtoull(text, &end, 16));
        if (!text[0] || !end || end[0] != '\0' || id == 0)
            luaL_error(lua, "skeletal bone id must be a nonzero hexadecimal string");
        return id;
    }

    int onSetSkeletalAnimationLayerBoneWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->setSkeletalAnimationLayerBoneWeight(
            checkSkeletalBoneId(lua, 2), static_cast<float>(luaL_checknumber(lua, 3))) ? 1 : 0);
        return 1;
    }

    int onSetSkeletalAnimationLayerBoneWeightsLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        luaL_checktype(lua, 2, LUA_TTABLE);
        const size_t count = lua_rawlen(lua, 2);
        if (count == 0 || count > UINT32_MAX)
            return luaL_error(lua, "skeletal layer mask batch must be a nonempty array");
        std::vector<uint64_t> boneIds(count);
        std::vector<float> weights(count);
        for (size_t index = 0; index < count; ++index)
        {
            lua_rawgeti(lua, 2, static_cast<lua_Integer>(index + 1));
            luaL_checktype(lua, -1, LUA_TTABLE);
            lua_getfield(lua, -1, "boneId");
            boneIds[index] = checkSkeletalBoneId(lua, -1);
            lua_pop(lua, 1);
            lua_getfield(lua, -1, "weight");
            weights[index] = static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 2);
        }
        lua_pushboolean(lua, mesh->setSkeletalAnimationLayerBoneWeights(
            boneIds.data(), weights.data(), static_cast<uint32_t>(count)) ? 1 : 0);
        return 1;
    }

    int onGetSkeletalAnimationLayerBoneWeightLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        float weight = 0.0f;
        if (!mesh->getSkeletalAnimationLayerBoneWeight(checkSkeletalBoneId(lua, 2), &weight))
            return 0;
        lua_pushnumber(lua, weight);
        return 1;
    }

    int onClearSkeletalAnimationLayerMaskLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->clearSkeletalAnimationLayerMask() ? 1 : 0);
        return 1;
    }

    int onGetSkeletalAnimationPoseLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const uint32_t count = mesh->getSkeletalAnimationPoseBoneCount();
        if (count == 0)
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, static_cast<int>(count), 0);
        for (uint32_t index = 0; index < count; ++index)
        {
            uint64_t stableBoneId = 0;
            int32_t parentIndex = -1;
            MATRIX globalMatrix;
            if (!mesh->getSkeletalAnimationPoseBone(index, &stableBoneId, &parentIndex,
                                                     &globalMatrix))
            {
                lua_pop(lua, 1);
                lua_pushnil(lua);
                return 1;
            }
            lua_createtable(lua, 0, 3);
            char boneId[17] = "";
            snprintf(boneId, sizeof(boneId), "%016llx",
                     static_cast<unsigned long long>(stableBoneId));
            lua_pushstring(lua, boneId); lua_setfield(lua, -2, "boneId");
            lua_pushinteger(lua, parentIndex + 1); lua_setfield(lua, -2, "parentIndex");
            lua_createtable(lua, 16, 0);
            for (int matrixIndex = 0; matrixIndex < 16; ++matrixIndex)
            {
                lua_pushnumber(lua, globalMatrix.p[matrixIndex]);
                lua_rawseti(lua, -2, matrixIndex + 1);
            }
            lua_setfield(lua, -2, "globalMatrix");
            lua_rawseti(lua, -2, index + 1);
        }
        return 1;
    }

    int onGetSkeletalBoneTransformLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *boneName = luaL_checkstring(lua, 2);
        const char *space = luaL_optstring(lua, 3, "model");
        const bool worldSpace = strcmp(space, "world") == 0;
        if (!worldSpace && strcmp(space, "model") != 0)
            return luaL_error(lua, "space must be 'model' or 'world'");

        uint64_t stableBoneId = 0;
        MATRIX matrix;
        VEC3 position;
        float rotation[4] = {};
        VEC3 angle;
        VEC3 scale;
        if (!mesh->getSkeletalBoneTransform(boneName, worldSpace, &stableBoneId, &matrix,
                                            &position, rotation, &angle, &scale))
        {
            lua_pushnil(lua);
            return 1;
        }

        lua_createtable(lua, 0, 7);
        char boneId[17] = "";
        snprintf(boneId, sizeof(boneId), "%016llx",
                 static_cast<unsigned long long>(stableBoneId));
        lua_pushstring(lua, boneId); lua_setfield(lua, -2, "boneId");
        lua_pushstring(lua, space); lua_setfield(lua, -2, "space");

        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, position.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, position.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, position.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "position");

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
        for (int index = 0; index < 16; ++index)
        {
            lua_pushnumber(lua, matrix.p[index]);
            lua_rawseti(lua, -2, index + 1);
        }
        lua_setfield(lua, -2, "matrix");
        return 1;
    }

    int onGetSkeletalSocketReportLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const uint32_t count = mesh->getSkeletalSocketCount();
        lua_createtable(lua, static_cast<int>(count), 0);
        for (uint32_t index = 0; index < count; ++index)
        {
            uint64_t socketId = 0;
            uint64_t boneId = 0;
            const char *name = nullptr;
            const char *boneName = nullptr;
            if (!mesh->getSkeletalSocketInfo(index, &socketId, &boneId, &name, &boneName))
            {
                lua_pop(lua, 1);
                lua_pushnil(lua);
                return 1;
            }
            lua_createtable(lua, 0, 4);
            char id[17] = "";
            snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(socketId));
            lua_pushstring(lua, id); lua_setfield(lua, -2, "socketId");
            snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(boneId));
            lua_pushstring(lua, id); lua_setfield(lua, -2, "boneId");
            lua_pushstring(lua, name ? name : ""); lua_setfield(lua, -2, "name");
            lua_pushstring(lua, boneName ? boneName : ""); lua_setfield(lua, -2, "boneName");
            lua_rawseti(lua, -2, index + 1);
        }
        return 1;
    }

    int onGetSkeletalSocketTransformLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *socketName = luaL_checkstring(lua, 2);
        const char *space = luaL_optstring(lua, 3, "model");
        const bool worldSpace = strcmp(space, "world") == 0;
        if (!worldSpace && strcmp(space, "model") != 0)
            return luaL_error(lua, "space must be 'model' or 'world'");

        uint64_t socketId = 0;
        uint64_t boneId = 0;
        MATRIX matrix;
        VEC3 position;
        float rotation[4] = {};
        VEC3 angle;
        VEC3 scale;
        if (!mesh->getSkeletalSocketTransform(socketName, worldSpace, &socketId, &boneId, &matrix,
                                              &position, rotation, &angle, &scale))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 8);
        char id[17] = "";
        snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(socketId));
        lua_pushstring(lua, id); lua_setfield(lua, -2, "socketId");
        snprintf(id, sizeof(id), "%016llx", static_cast<unsigned long long>(boneId));
        lua_pushstring(lua, id); lua_setfield(lua, -2, "boneId");
        lua_pushstring(lua, socketName); lua_setfield(lua, -2, "name");
        lua_pushstring(lua, space); lua_setfield(lua, -2, "space");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, position.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, position.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, position.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "position");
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
        for (int index = 0; index < 16; ++index)
        {
            lua_pushnumber(lua, matrix.p[index]);
            lua_rawseti(lua, -2, index + 1);
        }
        lua_setfield(lua, -2, "matrix");
        return 1;
    }

    int onGetSkeletalRootMotionDeltaLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *boneName = luaL_checkstring(lua, 2);
        const char *space = luaL_optstring(lua, 3, "model");
        const bool worldSpace = strcmp(space, "world") == 0;
        if (!worldSpace && strcmp(space, "model") != 0)
            return luaL_error(lua, "space must be 'model' or 'world'");
        uint64_t stableBoneId = 0;
        VEC3 translation;
        if (!mesh->getSkeletalRootMotionDelta(boneName, worldSpace, &stableBoneId,
                                               &translation))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 3);
        char boneId[17] = "";
        snprintf(boneId, sizeof(boneId), "%016llx",
                 static_cast<unsigned long long>(stableBoneId));
        lua_pushstring(lua, boneId); lua_setfield(lua, -2, "boneId");
        lua_pushstring(lua, space); lua_setfield(lua, -2, "space");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, translation.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, translation.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, translation.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "translation");
        return 1;
    }

    static void pushHexBoneId(lua_State *lua, const uint64_t stableBoneId)
    {
        char boneId[17] = "";
        snprintf(boneId, sizeof(boneId), "%016llx",
                 static_cast<unsigned long long>(stableBoneId));
        lua_pushstring(lua, boneId);
    }

    int onGetSkeletalSharingCompatibilityLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        MESH *other = getMeshFromRawTable(lua, 1, 2);
        SKELETAL_SHARING_COMPATIBILITY report;
        mesh->getSkeletalSharingCompatibility(*other, report);
        lua_createtable(lua, 0, 12);
        lua_pushboolean(lua, report.compatible ? 1 : 0);
        lua_setfield(lua, -2, "compatible");
        lua_pushstring(lua, report.reason ? report.reason : "missing_skeleton");
        lua_setfield(lua, -2, "reason");
        lua_pushinteger(lua, static_cast<lua_Integer>(report.boneCount));
        lua_setfield(lua, -2, "boneCount");
        if (report.boneIndex != UINT32_MAX)
        {
            lua_pushinteger(lua, static_cast<lua_Integer>(report.boneIndex + 1));
            lua_setfield(lua, -2, "boneIndex");
        }
        if (report.boneName)
        {
            lua_pushstring(lua, report.boneName);
            lua_setfield(lua, -2, "boneName");
        }
        if (report.boneId != 0)
        {
            pushHexBoneId(lua, report.boneId);
            lua_setfield(lua, -2, "boneId");
        }
        if (report.otherBoneId != 0)
        {
            pushHexBoneId(lua, report.otherBoneId);
            lua_setfield(lua, -2, "otherBoneId");
        }
        if (report.parentIndex != report.otherParentIndex)
        {
            lua_pushinteger(lua, static_cast<lua_Integer>(report.parentIndex + 1));
            lua_setfield(lua, -2, "parentIndex");
            lua_pushinteger(lua, static_cast<lua_Integer>(report.otherParentIndex + 1));
            lua_setfield(lua, -2, "otherParentIndex");
        }
        if (report.parentBoneId != report.otherParentBoneId)
        {
            pushHexBoneId(lua, report.parentBoneId);
            lua_setfield(lua, -2, "parentBoneId");
            pushHexBoneId(lua, report.otherParentBoneId);
            lua_setfield(lua, -2, "otherParentBoneId");
        }
        if (report.observedError != 0.0f || report.tolerance != 0.0f)
        {
            lua_pushnumber(lua, report.observedError);
            lua_setfield(lua, -2, "observedError");
            lua_pushnumber(lua, report.tolerance);
            lua_setfield(lua, -2, "tolerance");
        }
        return 1;
    }

    int onEnableSkeletalPoseSharingLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        MESH *source = getMeshFromRawTable(lua, 1, 2);
        lua_pushboolean(lua, mesh->enableSkeletalPoseSharing(*source) ? 1 : 0);
        return 1;
    }

    int onDisableSkeletalPoseSharingLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->disableSkeletalPoseSharing() ? 1 : 0);
        return 1;
    }

    int onGetSkeletalPoseSharingLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const MESH *source = nullptr;
        bool active = false;
        const char *reason = "disabled";
        const bool enabled = mesh->getSkeletalPoseSharing(&source, &active, &reason);
        lua_createtable(lua, 0, 4);
        lua_pushboolean(lua, enabled ? 1 : 0);
        lua_setfield(lua, -2, "enabled");
        lua_pushboolean(lua, active ? 1 : 0);
        lua_setfield(lua, -2, "active");
        lua_pushstring(lua, reason ? reason : "disabled");
        lua_setfield(lua, -2, "reason");
        if (source && source->getFileName())
        {
            lua_pushstring(lua, source->getFileName());
            lua_setfield(lua, -2, "sourceFile");
        }
        return 1;
    }

    int onEnableAutomaticSkeletalRootMotionLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const bool applyRotation = lua_gettop(lua) >= 3 && lua_toboolean(lua, 3);
        lua_pushboolean(lua, mesh->enableAutomaticSkeletalRootMotion(
            luaL_checkstring(lua, 2), applyRotation) ? 1 : 0);
        return 1;
    }

    int onDisableAutomaticSkeletalRootMotionLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, mesh->disableAutomaticSkeletalRootMotion() ? 1 : 0);
        return 1;
    }

    int onGetAutomaticSkeletalRootMotionBoneLua(lua_State *lua)
    {
        MESH *mesh = getMeshFromRawTable(lua, 1, 1);
        const char *boneName = nullptr;
        uint64_t stableBoneId = 0;
        bool applyRotation = false;
        if (!mesh->getAutomaticSkeletalRootMotionBone(&boneName, &stableBoneId,
                &applyRotation))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 3);
        char boneId[17] = "";
        snprintf(boneId, sizeof(boneId), "%016llx",
                 static_cast<unsigned long long>(stableBoneId));
        lua_pushstring(lua, boneName); lua_setfield(lua, -2, "name");
        lua_pushstring(lua, boneId); lua_setfield(lua, -2, "boneId");
        lua_pushboolean(lua, applyRotation ? 1 : 0); lua_setfield(lua, -2, "applyRotation");
        return 1;
    }

    // Background-thread-friendly equivalent of "load":
    // mesh:loadAsync(fileName, function(tmesh, success) ... end). The callback and initiating
    // thread are held in the registry only for the pending load's duration; `self` is a weak value.
    // Destroying or collecting the mesh cancels the context before its C++ object is reclaimed.
    namespace
    {
        struct AsyncLoadCtxMesh
        {
            lua_State *lua;
            RENDERIZABLE *owner;
            int        refCallback;
            int        refThread;
            bool       cancelled;
        };

        void cancelAsyncLoadMesh(lua_State *lua, void *pendingAsync)
        {
            auto *ctx = static_cast<AsyncLoadCtxMesh *>(pendingAsync);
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

        void finishAsyncLoadMesh(AsyncLoadCtxMesh *ctx)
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
            cancelAsyncLoadMesh(lua, ctx);
        }
    }

    int onLoadAsyncMeshLua(lua_State *lua)
    {
        MESH *      mesh     = getMeshFromRawTable(lua, 1, 1);
        const char *fileName = luaL_checkstring(lua, 2);
        if (lua_type(lua, 3) != LUA_TFUNCTION)
            return lua_error_debug(lua, "expected [function] as callback for loadAsync");
        auto *userData = static_cast<USER_DATA_RENDER_LUA *>(mesh->getUserData());
        if (userData)
            userData->cancelPendingAsyncLoad(lua);
        auto ctx         = std::make_shared<AsyncLoadCtxMesh>();
        ctx->lua         = lua;
        ctx->owner       = mesh;
        ctx->cancelled   = false;
        lua_pushvalue(lua, 3);
        ctx->refCallback = luaL_ref(lua, LUA_REGISTRYINDEX);
        plugin_weak_registry_set(lua, ctx.get(), 1);
        // onInitScene can run in a short-lived coroutine. The callback also needs
        // its Lua stack alive, including across reentrant addPath/GC during save.
        lua_pushthread(lua);
        ctx->refThread = luaL_ref(lua, LUA_REGISTRYINDEX);
        if (userData)
        {
            userData->pendingAsync = ctx.get();
            userData->cancelPendingAsync = cancelAsyncLoadMesh;
        }
        mesh->loadAsync(fileName, [ctx](bool success)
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
            finishAsyncLoadMesh(ctx.get());
            if (callbackFailed)
                lua_error_debug(lua, "\n%s", callbackError.c_str());
        });
        return 0;
    }

	int onNewMeshNoGcLua(lua_State *lua,RENDERIZABLE * renderizable)
	{
		lua_settop(lua,0);
		if(renderizable == nullptr || renderizable->getUserData() != nullptr)
			return false;
		
		//table
		luaL_Reg                     regMeshMethods[] = {{"load", onLoadMeshLua}, {"loadAsync", onLoadAsyncMeshLua},
                                                     {"playArticulatedAnimation", onPlayArticulatedAnimationLua},
                                                     {"getTotalArticulatedAnimations", onGetTotalArticulatedAnimationsLua},
                                                     {"getArticulatedAnimationName", onGetArticulatedAnimationNameLua},
                                                     {"getArticulatedAnimationDuration", onGetArticulatedAnimationDurationLua},
                                                     {"pauseArticulatedAnimation", onPauseArticulatedAnimationLua},
                                                     {"resumeArticulatedAnimation", onResumeArticulatedAnimationLua},
                                                     {"disableArticulatedAnimation", onDisableArticulatedAnimationLua},
                                                     {"seekArticulatedAnimation", onSeekArticulatedAnimationLua},
                                                     {"getArticulatedAnimationTime", onGetArticulatedAnimationTimeLua},
                                                     {"getTotalArticulatedParts", onGetTotalArticulatedPartsLua},
                                                     {"getArticulatedPartInfo", onGetArticulatedPartInfoLua},
                                                     {"getArticulatedPartTransform", onGetArticulatedPartTransformLua},
                                                     {"getArticulatedPartTransformById", onGetArticulatedPartTransformLua},
                                                     {"getTotalSkeletalAnimations", onGetTotalSkeletalAnimationsLua},
                                                     {"getSkeletalAnimationName", onGetSkeletalAnimationNameLua},
                                                     {"getSkeletalAnimationDuration", onGetSkeletalAnimationDurationLua},
                                                     {"getTotalSkeletalWeightProfiles", onGetTotalSkeletalWeightProfilesLua},
                                                     {"getSkeletalWeightProfileName", onGetSkeletalWeightProfileNameLua},
                                                     {"setSkeletalWeightProfile", onSetSkeletalWeightProfileLua},
                                                     {"getSkeletalWeightProfile", onGetSkeletalWeightProfileLua},
                                                     {"getTotalMorphTargets", onGetTotalMorphTargetsLua},
                                                     {"getMorphTargetName", onGetMorphTargetNameLua},
                                                     {"getMorphTargetInfo", onGetMorphTargetInfoLua},
#if defined(USE_MESH_MORPH_TRANSITION)
                                                     {"getMorphTransitionInfo", onGetMorphTransitionInfoLua},
#endif
                                                     {"setMorphWeight", onSetMorphWeightLua},
#if defined(USE_MESH_MORPH_TRANSITION)
                                                     {"setMorphTextureBlend", onSetMorphTextureBlendLua},
                                                     {"clearMorphTextureBlend", onClearMorphTextureBlendLua},
#endif
                                                     {"getMorphWeight", onGetMorphWeightLua},
                                                     {"clearMorphWeight", onClearMorphWeightLua},
                                                     {"resetMorphWeights", onResetMorphWeightsLua},
                                                     {"getTotalMorphClips", onGetTotalMorphClipsLua},
                                                     {"getMorphClipName", onGetMorphClipNameLua},
                                                     {"getMorphClipDuration", onGetMorphClipDurationLua},
                                                     {"playMorphAnimation", onPlayMorphAnimationLua},
                                                     {"pauseMorphAnimation", onPauseMorphAnimationLua},
                                                     {"resumeMorphAnimation", onResumeMorphAnimationLua},
                                                     {"stopMorphAnimation", onStopMorphAnimationLua},
                                                     {"seekMorphAnimation", onSeekMorphAnimationLua},
                                                     {"getMorphAnimationTime", onGetMorphAnimationTimeLua},
                                                     {"setMorphAnimationPlaybackSpeed", onSetMorphAnimationPlaybackSpeedLua},
                                                     {"getMorphAnimationPlaybackSpeed", onGetMorphAnimationPlaybackSpeedLua},
                                                     {"getMorphAnimationReport", onGetMorphAnimationReportLua},
                                                     {"setSkeletalSkinningMethod", onSetSkeletalSkinningMethodLua},
                                                     {"getSkeletalSkinningMethod", onGetSkeletalSkinningMethodLua},
                                                     {"getResolvedSkeletalSkinningMethod", onGetResolvedSkeletalSkinningMethodLua},
                                                     {"setSkeletalExecutionPath", onSetSkeletalExecutionPathLua},
                                                     {"getSkeletalExecutionPath", onGetSkeletalExecutionPathLua},
                                                     {"getResolvedSkeletalExecutionPath", onGetResolvedSkeletalExecutionPathLua},
                                                     {"getSkeletalSkinningReport", onGetSkeletalSkinningReportLua},
                                                     {"playSkeletalAnimation", onPlaySkeletalAnimationLua},
                                                     {"crossFadeSkeletalAnimation", onCrossFadeSkeletalAnimationLua},
                                                     {"pauseSkeletalAnimation", onPauseSkeletalAnimationLua},
                                                     {"resumeSkeletalAnimation", onResumeSkeletalAnimationLua},
                                                     {"stopSkeletalAnimation", onStopSkeletalAnimationLua},
                                                     {"seekSkeletalAnimation", onSeekSkeletalAnimationLua},
                                                     {"getSkeletalAnimationTime", onGetSkeletalAnimationTimeLua},
                                                     {"setSkeletalAnimationPlaybackSpeed", onSetSkeletalAnimationPlaybackSpeedLua},
                                                     {"getSkeletalAnimationPlaybackSpeed", onGetSkeletalAnimationPlaybackSpeedLua},
                                                     {"playSkeletalAnimationAbsoluteLayer", onPlaySkeletalAnimationAbsoluteLayerLua},
                                                     {"playSkeletalAnimationAdditiveLayer", onPlaySkeletalAnimationAdditiveLayerLua},
                                                     {"pauseSkeletalAnimationLayer", onPauseSkeletalAnimationLayerLua},
                                                     {"resumeSkeletalAnimationLayer", onResumeSkeletalAnimationLayerLua},
                                                     {"isSkeletalAnimationLayerPaused", onIsSkeletalAnimationLayerPausedLua},
                                                     {"stopSkeletalAnimationAbsoluteLayer", onStopSkeletalAnimationAbsoluteLayerLua},
                                                     {"seekSkeletalAnimationAbsoluteLayer", onSeekSkeletalAnimationAbsoluteLayerLua},
                                                     {"setSkeletalAnimationAbsoluteLayerWeight", onSetSkeletalAnimationAbsoluteLayerWeightLua},
                                                     {"fadeSkeletalAnimationAbsoluteLayer", onFadeSkeletalAnimationAbsoluteLayerLua},
                                                     {"getSkeletalAnimationAbsoluteLayerWeight", onGetSkeletalAnimationAbsoluteLayerWeightLua},
                                                     {"getSkeletalAnimationAbsoluteLayerTime", onGetSkeletalAnimationAbsoluteLayerTimeLua},
                                                     {"setSkeletalAnimationLayerBoneWeight", onSetSkeletalAnimationLayerBoneWeightLua},
                                                     {"setSkeletalAnimationLayerBoneWeights", onSetSkeletalAnimationLayerBoneWeightsLua},
                                                     {"getSkeletalAnimationLayerBoneWeight", onGetSkeletalAnimationLayerBoneWeightLua},
                                                     {"clearSkeletalAnimationLayerMask", onClearSkeletalAnimationLayerMaskLua},
                                                     {"getSkeletalAnimationPose", onGetSkeletalAnimationPoseLua},
                                                     {"getSkeletalBoneTransform", onGetSkeletalBoneTransformLua},
                                                     {"getSkeletalSocketReport", onGetSkeletalSocketReportLua},
                                                     {"getSkeletalSocketTransform", onGetSkeletalSocketTransformLua},
                                                     {"getSkeletalRootMotionDelta", onGetSkeletalRootMotionDeltaLua},
                                                     {"getSkeletalSharingCompatibility", onGetSkeletalSharingCompatibilityLua},
                                                     {"enableSkeletalPoseSharing", onEnableSkeletalPoseSharingLua},
                                                     {"disableSkeletalPoseSharing", onDisableSkeletalPoseSharingLua},
                                                     {"getSkeletalPoseSharing", onGetSkeletalPoseSharingLua},
                                                     {"enableAutomaticSkeletalRootMotion", onEnableAutomaticSkeletalRootMotionLua},
                                                     {"disableAutomaticSkeletalRootMotion", onDisableAutomaticSkeletalRootMotionLua},
                                                     {"getAutomaticSkeletalRootMotionBone", onGetAutomaticSkeletalRootMotionBoneLua},
                                                     {"setSkeletalAuthoringPalette", onSetSkeletalAuthoringPaletteLua},
                                                     {nullptr, nullptr}};

        SELF_ADD_COMMON_METHODS selfMethods(regMeshMethods);
        const luaL_Reg *             regMethods = selfMethods.get();
        
		lua_createtable(lua, 0, selfMethods.getSize());//the table renderizable
		luaL_setfuncs(lua, regMethods, 0);//Registers all functions in the array l (see luaL_Reg) into the table on the top of the stack 
        

		//Metatable
		luaL_Reg regMeshMethodsMetaTable[] = {{"__newindex", onNewIndexRenderizableLua},
                                     {"__index", onIndexRenderizableLua},
                                     {"__gc", onDestroyNoGcMeshLua},
                                     {"__close", onDestroyRenderizable},
                                     {nullptr, nullptr}};

		lua_newtable(lua);//the metatable from renderizable
		luaL_setfuncs(lua, regMeshMethodsMetaTable, 0);//Registers all functions in the array l (see luaL_Reg) into the table on the top of the stack 
		lua_setmetatable(lua,-2);
		
		auto ** udata             = static_cast<MESH **>(lua_newuserdata(lua, sizeof(MESH *)));
        auto mesh                 = static_cast<MESH*>(renderizable);
		auto user_data            = new USER_DATA_RENDER_LUA();
        renderizable->setUserData(user_data);
        *udata                    = mesh;
        
		/* trick to ensure that we will receive the expected metatable type expected metatable type. */
        const char* __userdata_name = getUserTypeAsString(L_USER_TYPE_MESH);
        luaL_getmetatable(lua,__userdata_name);
		lua_setmetatable(lua,-2);//metatable from user data
		/* end trick */

        lua_rawseti(lua, -2, 1);//userdata as raw index in the table renderizable
		
		user_data->refTableLua(lua, 1, &user_data->ref_MeAsTable);//always ref to be able to retrieve 
		return 1;
	}

    int onNewMeshLua(lua_State *lua)
    {
        const int                    top              = lua_gettop(lua);
        luaL_Reg                     regMeshMethods[] = {{"load", onLoadMeshLua}, {"loadAsync", onLoadAsyncMeshLua},
                                                         {"playArticulatedAnimation", onPlayArticulatedAnimationLua},
                                                         {"getTotalArticulatedAnimations", onGetTotalArticulatedAnimationsLua},
                                                         {"getArticulatedAnimationName", onGetArticulatedAnimationNameLua},
                                                         {"getArticulatedAnimationDuration", onGetArticulatedAnimationDurationLua},
                                                         {"pauseArticulatedAnimation", onPauseArticulatedAnimationLua},
                                                         {"resumeArticulatedAnimation", onResumeArticulatedAnimationLua},
                                                         {"disableArticulatedAnimation", onDisableArticulatedAnimationLua},
                                                         {"seekArticulatedAnimation", onSeekArticulatedAnimationLua},
                                                         {"getArticulatedAnimationTime", onGetArticulatedAnimationTimeLua},
                                                         {"getTotalArticulatedParts", onGetTotalArticulatedPartsLua},
                                                         {"getArticulatedPartInfo", onGetArticulatedPartInfoLua},
                                                         {"getArticulatedPartTransform", onGetArticulatedPartTransformLua},
                                                         {"getTotalSkeletalAnimations", onGetTotalSkeletalAnimationsLua},
                                                         {"getSkeletalAnimationName", onGetSkeletalAnimationNameLua},
                                                         {"getSkeletalAnimationDuration", onGetSkeletalAnimationDurationLua},
                                                         {"getTotalSkeletalWeightProfiles", onGetTotalSkeletalWeightProfilesLua},
                                                         {"getSkeletalWeightProfileName", onGetSkeletalWeightProfileNameLua},
                                                         {"setSkeletalWeightProfile", onSetSkeletalWeightProfileLua},
                                                         {"getSkeletalWeightProfile", onGetSkeletalWeightProfileLua},
                                                     {"getTotalMorphTargets", onGetTotalMorphTargetsLua},
                                                     {"getMorphTargetName", onGetMorphTargetNameLua},
                                                     {"getMorphTargetInfo", onGetMorphTargetInfoLua},
#if defined(USE_MESH_MORPH_TRANSITION)
                                                     {"getMorphTransitionInfo", onGetMorphTransitionInfoLua},
#endif
                                                     {"setMorphWeight", onSetMorphWeightLua},
#if defined(USE_MESH_MORPH_TRANSITION)
                                                     {"setMorphTextureBlend", onSetMorphTextureBlendLua},
                                                     {"clearMorphTextureBlend", onClearMorphTextureBlendLua},
#endif
                                                     {"getMorphWeight", onGetMorphWeightLua},
                                                     {"clearMorphWeight", onClearMorphWeightLua},
                                                     {"resetMorphWeights", onResetMorphWeightsLua},
                                                     {"getTotalMorphClips", onGetTotalMorphClipsLua},
                                                     {"getMorphClipName", onGetMorphClipNameLua},
                                                     {"getMorphClipDuration", onGetMorphClipDurationLua},
                                                     {"playMorphAnimation", onPlayMorphAnimationLua},
                                                     {"pauseMorphAnimation", onPauseMorphAnimationLua},
                                                     {"resumeMorphAnimation", onResumeMorphAnimationLua},
                                                     {"stopMorphAnimation", onStopMorphAnimationLua},
                                                     {"seekMorphAnimation", onSeekMorphAnimationLua},
                                                     {"getMorphAnimationTime", onGetMorphAnimationTimeLua},
                                                     {"setMorphAnimationPlaybackSpeed", onSetMorphAnimationPlaybackSpeedLua},
                                                     {"getMorphAnimationPlaybackSpeed", onGetMorphAnimationPlaybackSpeedLua},
                                                     {"getMorphAnimationReport", onGetMorphAnimationReportLua},
                                                         {"setSkeletalSkinningMethod", onSetSkeletalSkinningMethodLua},
                                                         {"getSkeletalSkinningMethod", onGetSkeletalSkinningMethodLua},
                                                         {"getResolvedSkeletalSkinningMethod", onGetResolvedSkeletalSkinningMethodLua},
                                                         {"setSkeletalExecutionPath", onSetSkeletalExecutionPathLua},
                                                         {"getSkeletalExecutionPath", onGetSkeletalExecutionPathLua},
                                                         {"getResolvedSkeletalExecutionPath", onGetResolvedSkeletalExecutionPathLua},
                                                         {"getSkeletalSkinningReport", onGetSkeletalSkinningReportLua},
                                                         {"playSkeletalAnimation", onPlaySkeletalAnimationLua},
                                                         {"crossFadeSkeletalAnimation", onCrossFadeSkeletalAnimationLua},
                                                         {"pauseSkeletalAnimation", onPauseSkeletalAnimationLua},
                                                         {"resumeSkeletalAnimation", onResumeSkeletalAnimationLua},
                                                         {"stopSkeletalAnimation", onStopSkeletalAnimationLua},
                                                         {"seekSkeletalAnimation", onSeekSkeletalAnimationLua},
                                                         {"getSkeletalAnimationTime", onGetSkeletalAnimationTimeLua},
                                                         {"setSkeletalAnimationPlaybackSpeed", onSetSkeletalAnimationPlaybackSpeedLua},
                                                         {"getSkeletalAnimationPlaybackSpeed", onGetSkeletalAnimationPlaybackSpeedLua},
                                                         {"playSkeletalAnimationAbsoluteLayer", onPlaySkeletalAnimationAbsoluteLayerLua},
                                                         {"playSkeletalAnimationAdditiveLayer", onPlaySkeletalAnimationAdditiveLayerLua},
                                                         {"pauseSkeletalAnimationLayer", onPauseSkeletalAnimationLayerLua},
                                                         {"resumeSkeletalAnimationLayer", onResumeSkeletalAnimationLayerLua},
                                                         {"isSkeletalAnimationLayerPaused", onIsSkeletalAnimationLayerPausedLua},
                                                         {"stopSkeletalAnimationAbsoluteLayer", onStopSkeletalAnimationAbsoluteLayerLua},
                                                         {"seekSkeletalAnimationAbsoluteLayer", onSeekSkeletalAnimationAbsoluteLayerLua},
                                                         {"setSkeletalAnimationAbsoluteLayerWeight", onSetSkeletalAnimationAbsoluteLayerWeightLua},
                                                         {"fadeSkeletalAnimationAbsoluteLayer", onFadeSkeletalAnimationAbsoluteLayerLua},
                                                         {"getSkeletalAnimationAbsoluteLayerWeight", onGetSkeletalAnimationAbsoluteLayerWeightLua},
                                                         {"getSkeletalAnimationAbsoluteLayerTime", onGetSkeletalAnimationAbsoluteLayerTimeLua},
                                                         {"setSkeletalAnimationLayerBoneWeight", onSetSkeletalAnimationLayerBoneWeightLua},
                                                         {"setSkeletalAnimationLayerBoneWeights", onSetSkeletalAnimationLayerBoneWeightsLua},
                                                         {"getSkeletalAnimationLayerBoneWeight", onGetSkeletalAnimationLayerBoneWeightLua},
                                                         {"clearSkeletalAnimationLayerMask", onClearSkeletalAnimationLayerMaskLua},
                                                         {"getSkeletalAnimationPose", onGetSkeletalAnimationPoseLua},
                                                         {"getSkeletalBoneTransform", onGetSkeletalBoneTransformLua},
                                                         {"getSkeletalSocketReport", onGetSkeletalSocketReportLua},
                                                         {"getSkeletalSocketTransform", onGetSkeletalSocketTransformLua},
                                                         {"getSkeletalRootMotionDelta", onGetSkeletalRootMotionDeltaLua},
                                                         {"getSkeletalSharingCompatibility", onGetSkeletalSharingCompatibilityLua},
                                                         {"enableSkeletalPoseSharing", onEnableSkeletalPoseSharingLua},
                                                         {"disableSkeletalPoseSharing", onDisableSkeletalPoseSharingLua},
                                                         {"getSkeletalPoseSharing", onGetSkeletalPoseSharingLua},
                                                         {"enableAutomaticSkeletalRootMotion", onEnableAutomaticSkeletalRootMotionLua},
                                                         {"disableAutomaticSkeletalRootMotion", onDisableAutomaticSkeletalRootMotionLua},
                                                         {"getAutomaticSkeletalRootMotionBone", onGetAutomaticSkeletalRootMotionBoneLua},
                                                         {"setSkeletalAuthoringPalette", onSetSkeletalAuthoringPaletteLua},
                                                         {nullptr, nullptr}};
        SELF_ADD_COMMON_METHODS selfMethods(regMeshMethods);
        const luaL_Reg *             regMethods = selfMethods.get();

        VEC3 position(0, 0, 0);
        bool is3d  = true;
        bool is2ds = false;
        bool is2dw = false;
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
        // luaL_newlib(lua, regMethods);
        lua_createtable(lua, 0, selfMethods.getSize());
        luaL_setfuncs(lua, regMethods, 0);
        luaL_getmetatable(lua, "_mbmMesh");
        lua_setmetatable(lua, -2);

        auto **      udata  = static_cast<MESH **>(lua_newuserdata(lua, sizeof(MESH *)));
        DEVICE *device = DEVICE::getInstance();
        auto        mesh   = new MESH(device->getScene(), is3d, is2ds);
        mesh->setUserData(new USER_DATA_RENDER_LUA());
        *udata              = mesh;
        VEC3 &meshPosition  = mesh->getPosition();
        if (position.x != 0.0f) //-V550
            meshPosition.x = position.x;
        if (position.y != 0.0f) //-V550
            meshPosition.y = position.y;
        if (position.z != 0.0f) //-V550
            meshPosition.z = position.z;

        /* trick to ensure that we will receive the expected metatable type expected metatable type. */
        const char* __userdata_name = getUserTypeAsString(L_USER_TYPE_MESH);
        luaL_getmetatable(lua,__userdata_name);
        lua_setmetatable(lua,-2);
        /* end trick */

        lua_rawseti(lua, -2, 1);
        return 1;
    }

    void registerClassMesh(lua_State *lua)
    {
        luaL_Reg regMeshMethods[] = {{"new", onNewMeshLua},
                                     {"__newindex", onNewIndexRenderizableLua},
                                     {"__index", onIndexRenderizableLua},
                                     {"__gc", onDestroyMeshLua},
                                     {"__close", onDestroyRenderizable},
                                     {nullptr, nullptr}};
        luaL_newmetatable(lua, "_mbmMesh");
        luaL_setfuncs(lua, regMeshMethods, 0);
        lua_setglobal(lua, "mesh");
        lua_settop(lua,0);
    }
};
