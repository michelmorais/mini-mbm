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

#include <new>
#include <algorithm>
#include <cmath>
#include <climits>
#include <limits>
#include <map>
#include <exception>
#include <cstdlib>
#include <cstring>
#include <cerrno>
#include <string>
#include <vector>

#include <lua-wrap/render-table/mesh-debug-lua.h>
#include "image-mesh-job.h"
#include <lua-wrap/render-table/animation-lua.h>
#include <lua-wrap/render-table/mesh-lua.h>
#include <lua-wrap/render-table/sprite-lua.h>
#include "../../render/sprite-editor-access.h"
#include "../../render/mesh-editor-access.h"
#include <lua-wrap/render-table/font-lua.h>
#include <lua-wrap/render-table/gif-view-lua.h>
#include <lua-wrap/render-table/texture-view-lua.h>
#include <lua-wrap/render-table/particle-lua.h>
#include <core_mbm/mesh-manager.h>
#include <core_mbm/image-mesh.h>
#include <core_mbm/dynamic-var.h>
#include <core_mbm/animation.h>
#include <core_mbm/shapes.h>
#include <core_mbm/texture-manager.h>
#include <core_mbm/shader-fx.h>
#include <render/particle.h>
#include <core_mbm/util-interface.h>
#include <core_mbm/shader-var-cfg.h>
#include <core_mbm/physics.h>
#include <core_mbm/scene.h>
#include <plugin-helper/plugin-helper.h>
#include <draw-compatibility.h>

#if DEBUG_FREE_LUA
	#include <core_mbm/util-interface.h>
#endif

#include <cmath>
#include <cfloat>
#include <cstring>

namespace mbm
{
	class LINE_MESH;

    namespace
    {
        bool parseMaterialTextureSlotType(lua_State *lua, const int indexArg, uint16_t &slotType)
        {
            const int type = lua_type(lua, indexArg);
            if (type == LUA_TNUMBER)
            {
                const auto raw = static_cast<uint16_t>(luaL_checkinteger(lua, indexArg));
                switch (raw)
                {
                    case util::MATERIAL_TEXTURE_SLOT_NORMAL:
                    case util::MATERIAL_TEXTURE_SLOT_SPECULAR:
                    case util::MATERIAL_TEXTURE_SLOT_EMISSIVE:
                    case util::MATERIAL_TEXTURE_SLOT_MASK:
                    {
                        slotType = raw;
                        return true;
                    }
                    default:
                    {
                        return false;
                    }
                }
            }
            if (type == LUA_TSTRING)
            {
                const char *name = lua_tostring(lua, indexArg);
                if (strcasecmp(name, "normal") == 0)
                {
                    slotType = util::MATERIAL_TEXTURE_SLOT_NORMAL;
                    return true;
                }
                if (strcasecmp(name, "specular") == 0)
                {
                    slotType = util::MATERIAL_TEXTURE_SLOT_SPECULAR;
                    return true;
                }
                if (strcasecmp(name, "emissive") == 0)
                {
                    slotType = util::MATERIAL_TEXTURE_SLOT_EMISSIVE;
                    return true;
                }
                if (strcasecmp(name, "mask") == 0)
                {
                    slotType = util::MATERIAL_TEXTURE_SLOT_MASK;
                    return true;
                }
            }
            return false;
        }

        util::MATERIAL_TEXTURE_SLOT_DEBUG *findMaterialTextureSlot(util::SUBSET_DEBUG *subset,
                                                                   const uint16_t slotType) noexcept
        {
            if (subset == nullptr)
                return nullptr;
            for (auto &slot : subset->materialTextureSlots)
            {
                if (slot.type == slotType)
                    return &slot;
            }
            return nullptr;
        }

        void pushSimplifyReport(lua_State *lua, const MESH_SIMPLIFY_REPORT &report)
        {
            lua_newtable(lua);
#define MBM_SIMPLIFY_INT(field) lua_pushinteger(lua, report.field); lua_setfield(lua, -2, #field)
#define MBM_SIMPLIFY_NUM(field) lua_pushnumber(lua, report.field); lua_setfield(lua, -2, #field)
#define MBM_SIMPLIFY_BOOL(field) lua_pushboolean(lua, report.field); lua_setfield(lua, -2, #field)
            MBM_SIMPLIFY_BOOL(unchanged); MBM_SIMPLIFY_BOOL(qemRan);
            MBM_SIMPLIFY_INT(sourceVertexCount); MBM_SIMPLIFY_INT(resultVertexCount);
            MBM_SIMPLIFY_INT(sourceTriangleCount); MBM_SIMPLIFY_INT(resultTriangleCount);
            MBM_SIMPLIFY_NUM(maximumGeometricError); MBM_SIMPLIFY_BOOL(skinWeightAware);
            MBM_SIMPLIFY_BOOL(poseSampledError); MBM_SIMPLIFY_INT(sampledPoseCount);
            MBM_SIMPLIFY_INT(sampledClipCount); MBM_SIMPLIFY_NUM(maximumPoseError);
            MBM_SIMPLIFY_BOOL(geometryFrameAware); MBM_SIMPLIFY_INT(geometryFrameCount);
            MBM_SIMPLIFY_NUM(maximumFrameError); MBM_SIMPLIFY_NUM(maximumRelativeError);
            MBM_SIMPLIFY_INT(collapseCount); MBM_SIMPLIFY_INT(boundaryRejectedCollapseCount);
            MBM_SIMPLIFY_INT(boundaryCollapseCount);
            MBM_SIMPLIFY_INT(topologyRejectedCollapseCount); MBM_SIMPLIFY_INT(orientationRejectedCollapseCount);
            MBM_SIMPLIFY_INT(invalidRejectedCollapseCount); MBM_SIMPLIFY_INT(degenerateTriangleCount);
            MBM_SIMPLIFY_INT(nonManifoldEdgeCount); MBM_SIMPLIFY_INT(connectedComponentCount);
            MBM_SIMPLIFY_INT(detailPenalizedCandidateCount); MBM_SIMPLIFY_INT(detailPenalizedCollapseCount);
            MBM_SIMPLIFY_INT(clearanceRejectedCollapseCount);
#undef MBM_SIMPLIFY_INT
#undef MBM_SIMPLIFY_NUM
#undef MBM_SIMPLIFY_BOOL
        }

    }

    class MESH_DEBUG_LUA
    {
      public:
        MESH_MBM_DEBUG mesh;
        std::map<std::string, DYNAMIC_VAR *> lsDynamicVar;

        MESH_DEBUG_LUA()
        = default;

        ~MESH_DEBUG_LUA()
        {
            std::map<std::string, DYNAMIC_VAR *>::const_iterator it;
            for (it = this->lsDynamicVar.cbegin(); it != this->lsDynamicVar.cend(); ++it)
            {
                DYNAMIC_VAR *dVar = it->second;
                if (dVar)
                    delete dVar;
            }
            this->lsDynamicVar.clear();
        }

        inline const char * getFileName()
        {
            return this->mesh.getFilenameMesh();
        }
    };


    MESH_DEBUG_LUA *getMeshDebugFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<MESH_DEBUG_LUA **>(lua_check_userType(lua,rawi,indexTable,L_USER_TYPE_MESH_DEBUG));
        luaL_argcheck(lua, *ud != nullptr, rawi, "meshDebug object has been destroyed");
        return *ud;
    }

    bool readMorphDeltaArray(lua_State *lua, const int index, const char *fieldName,
                              const uint32_t vertexCount, std::vector<VEC3> &out,
                              const bool required)
    {
        const int absolute = lua_absindex(lua, index);
        if (lua_isnoneornil(lua, absolute))
        {
            if (required) luaL_error(lua, "%s is required", fieldName);
            out.clear();
            return false;
        }
        luaL_checktype(lua, absolute, LUA_TTABLE);
        if (lua_rawlen(lua, absolute) != vertexCount)
            luaL_error(lua, "%s count must match the frame-0 vertex count", fieldName);
        out.resize(vertexCount);
        for (uint32_t vertex = 0; vertex < vertexCount; ++vertex)
        {
            lua_rawgeti(lua, absolute, static_cast<lua_Integer>(vertex + 1));
            luaL_checktype(lua, -1, LUA_TTABLE);
            lua_getfield(lua, -1, "x");
            out[vertex].x = static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 1);
            lua_getfield(lua, -1, "y");
            out[vertex].y = static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 1);
            lua_getfield(lua, -1, "z");
            out[vertex].z = static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 1);
            lua_pop(lua, 1);
        }
        return true;
    }

    int onAddMorphTargetDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const char *convention = luaL_optstring(lua, 3, "");
        const float defaultWeight = static_cast<float>(luaL_optnumber(lua, 4, 0.0));
        std::vector<VEC3> positions;
        std::vector<VEC3> normals;
        const uint32_t vertexCount = static_cast<uint32_t>(lua_rawlen(lua, 5));
        readMorphDeltaArray(lua, 5, "positionDeltas", vertexCount, positions, true);
        const bool hasNormals = readMorphDeltaArray(lua, 6, "normalDeltas", vertexCount, normals, false);
        char errorOut[255] = "";
        uint32_t newIndex = 0;
        if (!meshDebug->mesh.addMorphTarget(name, convention, defaultWeight, positions.data(),
                hasNormals ? normals.data() : nullptr, vertexCount, &newIndex,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(newIndex + 1));
        return 1;
    }

    int onUpdateMorphTargetDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "morph target index must be one-based");
        const char *name = luaL_checkstring(lua, 3);
        const char *convention = luaL_optstring(lua, 4, "");
        const float defaultWeight = static_cast<float>(luaL_optnumber(lua, 5, 0.0));
        std::vector<VEC3> positions;
        std::vector<VEC3> normals;
        const uint32_t vertexCount = static_cast<uint32_t>(lua_rawlen(lua, 6));
        readMorphDeltaArray(lua, 6, "positionDeltas", vertexCount, positions, true);
        const bool hasNormals = readMorphDeltaArray(lua, 7, "normalDeltas", vertexCount, normals, false);
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateMorphTarget(static_cast<uint32_t>(index - 1), name, convention,
                defaultWeight, positions.data(), hasNormals ? normals.data() : nullptr,
                vertexCount, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onRemoveMorphTargetDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "morph target index must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeMorphTarget(static_cast<uint32_t>(index - 1), errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onLoadMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const int type            = lua_type(lua,2);
        if (type == LUA_TTABLE)
        {
            RENDERIZABLE *ptr      = getRenderizableFromRawTable(lua, 1, 2);
            const MESH_MBM* mesh   = ptr->getMesh();
            if (meshDebug->mesh.loadDebugFromMemory(mesh))
                lua_pushboolean(lua, 1);
            else
                lua_pushboolean(lua, 0);
        }
        else if(type == LUA_TSTRING)
        {
            const char *    fileName  = lua_tostring(lua, 2);
            if (meshDebug->mesh.loadV11(fileName))
                lua_pushboolean(lua, 1);
            else
                lua_pushboolean(lua, 0);
        }
        else
        {
            return lua_error_debug(lua, "Expected [string] file name or [renderizable]. Got [%s]",luaL_typename(lua,type));
        }
        return 1;
    }

    int onSimplifyMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        luaL_argcheck(lua, lua_gettop(lua) <= 6, 7, "expected ratio, subset, frame, preserveDetails, boundaryCollapseThreshold");
        const float ratio = static_cast<float>(luaL_checknumber(lua, 2));
        int targetSubsetIndex = -1;
        if (lua_gettop(lua) >= 3 && !lua_isnil(lua, 3))
        {
            const lua_Integer requestedSubset = luaL_checkinteger(lua, 3);
            targetSubsetIndex = requestedSubset > 0
                ? static_cast<int>(requestedSubset - 1) : -2;
        }
        int targetFrameIndex = 0;
        if (lua_gettop(lua) >= 4 && !lua_isnil(lua, 4))
        {
            const lua_Integer requestedFrame = luaL_checkinteger(lua, 4);
            targetFrameIndex = requestedFrame > 0
                ? static_cast<int>(requestedFrame - 1) : -1;
        }
        const bool preserveDetails = lua_gettop(lua) < 5 || lua_isnil(lua, 5) || lua_toboolean(lua, 5);
        const float boundaryCollapseThreshold = lua_gettop(lua) < 6 || lua_isnil(lua, 6)
            ? 0.0f : static_cast<float>(luaL_checknumber(lua, 6));
        MESH_SIMPLIFY_REPORT report;
        char errorOut[255] = "";
        if (!meshDebug->mesh.simplify(ratio, report, errorOut,
                                      static_cast<int>(sizeof(errorOut)), targetSubsetIndex,
                                      targetFrameIndex, preserveDetails,
                                      boundaryCollapseThreshold))
        {
            lua_pushnil(lua);
            lua_pushstring(lua, errorOut);
            return 2;
        }
        pushSimplifyReport(lua, report);
        return 1;
    }

    int onStartSimplifyMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        luaL_argcheck(lua, lua_gettop(lua) <= 6, 7, "expected ratio, subset, frame, preserveDetails, boundaryCollapseThreshold");
        const float ratio = static_cast<float>(luaL_checknumber(lua, 2));
        int targetSubsetIndex = -1;
        if (!lua_isnoneornil(lua, 3))
        {
            const lua_Integer requested = luaL_checkinteger(lua, 3);
            targetSubsetIndex = requested > 0 ? static_cast<int>(requested - 1) : -2;
        }
        int targetFrameIndex = 0;
        if (!lua_isnoneornil(lua, 4))
        {
            const lua_Integer requested = luaL_checkinteger(lua, 4);
            targetFrameIndex = requested > 0 ? static_cast<int>(requested - 1) : -1;
        }
        const bool preserveDetails = lua_isnoneornil(lua, 5) || lua_toboolean(lua, 5);
        const float boundaryCollapseThreshold = lua_isnoneornil(lua, 6)
            ? 0.0f : static_cast<float>(luaL_checknumber(lua, 6));
        if (meshDebug->mesh.startSimplify(ratio, targetSubsetIndex, targetFrameIndex,
                                          preserveDetails, boundaryCollapseThreshold))
        {
            lua_pushboolean(lua, 1);
            return 1;
        }
        lua_pushnil(lua);
        lua_pushstring(lua, "a simplification is already running or the worker could not start");
        return 2;
    }

    int onCancelSimplifyMeshDebugLua(lua_State *lua)
    {
        auto *asset=getMeshDebugFromRawTable(lua,1,1);
        lua_pushboolean(lua,asset->mesh.cancelSimplify());
        return 1;
    }

    int onGetSimplifyStatusMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        float progress = 0.0f;
        const MESH_SIMPLIFY_STATE state = meshDebug->mesh.getSimplifyState(progress);
        const char *stateName = state == MESH_SIMPLIFY_STATE::RUNNING ? "running"
            : state == MESH_SIMPLIFY_STATE::SUCCEEDED ? "completed"
            : state == MESH_SIMPLIFY_STATE::CANCELLED ? "cancelled"
            : state == MESH_SIMPLIFY_STATE::FAILED ? "failed" : "idle";
        lua_createtable(lua, 0, 4);
        lua_pushstring(lua, stateName); lua_setfield(lua, -2, "state");
        lua_pushnumber(lua, progress); lua_setfield(lua, -2, "progress");
        if (state == MESH_SIMPLIFY_STATE::SUCCEEDED || state == MESH_SIMPLIFY_STATE::FAILED || state == MESH_SIMPLIFY_STATE::CANCELLED)
        {
            MESH_SIMPLIFY_REPORT report;
            char errorOut[255] = "";
            const bool success = meshDebug->mesh.getSimplifyResult(report, errorOut,
                static_cast<int>(sizeof(errorOut)));
            if (success)
            {
                pushSimplifyReport(lua, report);
                lua_setfield(lua, -2, "report");
            }
            else
            {
                lua_pushstring(lua, errorOut);
                lua_setfield(lua, -2, "error");
            }
        }
        return 1;
    }

    int onSaveMeshDebugLua(lua_State *lua)
    {
        const int       top           = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug     = getMeshDebugFromRawTable(lua, 1, 1);
        const char *    fileName      = luaL_checkstring(lua, 2);
        const bool      calNormal     = top > 2 ? (lua_toboolean(lua, 3) ? true : false) : false;
        const bool      calUV         = top > 3 ? (lua_toboolean(lua, 4) ? true : false) : false;
        const bool      compress      = top > 4 ? (lua_toboolean(lua, 5) ? true : false) : false;
        char            strError[255] = "";
        const bool calculateRenderBounds = top > 6 ? (lua_toboolean(lua, 7) ? true : false) : false;
        const bool preserveRenderBounds = top > 7 ? (lua_toboolean(lua, 8) ? true : false) : true;
        if (meshDebug->mesh.saveV11(fileName, calNormal, calUV, compress, strError,sizeof(strError)-1,
                                    top>5 && lua_toboolean(lua,6), calculateRenderBounds,
                                    preserveRenderBounds))
        {
            MESH_MANAGER::getInstance()->fakeRelease(fileName);
            lua_pushboolean(lua, 1);
        }
        else
        {
			lua_print_line(lua,TYPE_LOG_ERROR, "Failed to save mesh debug\n%s",strError);
            lua_pushboolean(lua, 0);
        }
        return 1;
    }

#if defined(USE_MESH_MORPH_TRANSITION)
    int onGetMorphTransitionInfoDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        mbm::MESH_MORPH_TRANSITION_INFO info;
        if (!meshDebug->mesh.getMorphTransitionInfo(info))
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

    int onSetMorphTransitionInfoDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        luaL_checktype(lua, 2, LUA_TTABLE);
        lua_getfield(lua, 2, "pairedMeshMode");
        const bool pairedMeshMode = lua_toboolean(lua, -1) != 0;
        if (!lua_isnil(lua, -1) && !lua_isboolean(lua, -1))
            return luaL_error(lua, "morph transition field 'pairedMeshMode' must be boolean");
        lua_pop(lua, 1);
        std::string values[10];
        const char *keys[] = {"name", "forwardCarrierPath", "reverseCarrierPath", "destinationPath",
            "forwardTargetName", "reverseTargetName", "forwardTextureAtlasPath",
            "reverseTextureAtlasPath", "sourceAnimationName", "destinationAnimationName"};
        const bool required[] = {true, !pairedMeshMode, !pairedMeshMode, !pairedMeshMode,
            true, true, false, false, false, false};
        for (int index = 0; index < 10; ++index)
        {
            lua_getfield(lua, 2, keys[index]);
            if (lua_isnil(lua, -1) && !required[index])
                values[index].clear();
            else
            {
                size_t length = 0;
                const char *value = luaL_checklstring(lua, -1, &length);
                if (std::memchr(value, '\0', length))
                    return luaL_error(lua, "morph transition field '%s' contains a null byte", keys[index]);
                values[index].assign(value, length);
            }
            lua_pop(lua, 1);
        }
        mbm::MESH_MORPH_TRANSITION_INFO info;
        info.pairedMeshMode = pairedMeshMode;
        info.name = values[0].c_str();
        info.forwardCarrierPath = values[1].c_str();
        info.reverseCarrierPath = values[2].c_str();
        info.destinationPath = values[3].c_str();
        info.forwardTargetName = values[4].c_str();
        info.reverseTargetName = values[5].c_str();
        info.forwardTextureAtlasPath = values[6].c_str();
        info.reverseTextureAtlasPath = values[7].c_str();
        info.sourceAnimationName = values[8].c_str();
        info.destinationAnimationName = values[9].c_str();
        const auto readNumber = [lua](const char *field, const float fallback)
        {
            lua_getfield(lua, 2, field);
            const float value = lua_isnil(lua, -1) ? fallback :
                static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 1);
            if (!std::isfinite(value))
                luaL_error(lua, "morph transition field '%s' must be finite", field);
            return value;
        };
        info.crossoverProgress = readNumber("crossoverProgress", 0.5f);
        info.defaultDuration = readNumber("defaultDuration", 2.0f);
        info.sourceHandoffTime = readNumber("sourceHandoffTime", 0.0f);
        info.destinationStartTime = readNumber("destinationStartTime", 0.0f);
        lua_pushboolean(lua, meshDebug->mesh.setMorphTransitionInfo(info) ? 1 : 0);
        return 1;
    }

    int onClearMorphTransitionInfoDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        meshDebug->mesh.clearMorphTransitionInfo();
        return 0;
    }
#endif

    int onFakeReleaseMeshManagerLua(lua_State *lua)
    {
        const char *fileName = luaL_checkstring(lua, 2);
        MESH_MANAGER::getInstance()->fakeRelease(fileName);
        return 0;
    }

    int onGetInfoMeshDebugLua(lua_State *lua)
    {
        util::HEADER_MESH headerMeshMbmOut;
        util::TYPE_MESH   typeOut;
		util::INFO_DRAW_MODE info_mode;
        INFO_BOUND_FONT  datailFontOut;
        std::vector<util::STAGE_PARTICLE> lsParticleInfo;
        int version = 0;
        const char *          fileName = luaL_checkstring(lua, 2);
        if (!MESH_MBM_DEBUG::getInfo(fileName, headerMeshMbmOut, info_mode,typeOut, datailFontOut, lsParticleInfo, &version))
        {
            lua_pushnil(lua);
            return 1;
        }
        /*
        table = {
        totalFrames   = number    --Total frames
        animation     = number    --Number of animations
        type          = "string"  --Type: mesh, sprite, font, texture, frame, unknown
		modeDraw      = "string"  --Mode TRIANGLES, TRIANGLE_STRIP, TRIANGLE_FAN
		modeCullFace  = "string"  --FRONT, BACK, FRONT_AND_BACK
		modeFrontFace = "string"  --CW, CCW
        hasNormal     = boolean   --has normal coordinates*
        hasTexture    = boolean   --Has textura coordinates**
        position      = {x,y,z}   --Initial position (deprected)
        angle         = {x,y,z}   --Initial angle (deprected)
        */
        lua_newtable(lua);
        lua_pushinteger(lua, version);
        lua_setfield(lua, -2, "version");
        lua_pushinteger(lua, headerMeshMbmOut.totalAnimation);
        lua_setfield(lua, -2, "animation");
        bool unknown = false;
        switch (typeOut)
        {
            case util::TYPE_MESH_3D:        { lua_pushstring(lua, "mesh");      }break;
            case util::TYPE_MESH_USER:      { lua_pushstring(lua, "user");      }break;
            case util::TYPE_MESH_SPRITE:    { lua_pushstring(lua, "sprite");    }break;
            case util::TYPE_MESH_FONT:      { lua_pushstring(lua, "font");      }break;
            case util::TYPE_MESH_TEXTURE:   { lua_pushstring(lua, "texture");   }break;
            case util::TYPE_MESH_SHAPE:     { lua_pushstring(lua, "shape");     }break;
            case util::TYPE_MESH_PARTICLE:  { lua_pushstring(lua, "particle");  }break;
			case util::TYPE_MESH_TILE_MAP:  { lua_pushstring(lua, "tile");      }break;
            default:                        {
                                                lua_pushstring(lua, "unknown");
                                                unknown = true;
                                            }
                                            break;
        }
        lua_setfield(lua, -2, "type");

		lua_pushstring(lua, util::get_mode_draw_from_uint(info_mode.mode_draw,"UNKNOWN"));
		lua_setfield(lua, -2, "modeDraw");

		lua_pushstring(lua, util::get_mode_cull_face_from_uint(info_mode.mode_cull_face,"UNKNOWN"));
		lua_setfield(lua, -2, "modeCullFace");

		lua_pushstring(lua, util::get_mode_front_face_direction_from_uint(info_mode.mode_front_face_direction,"UNKNOWN"));
		lua_setfield(lua, -2, "modeFrontFace");

        lua_pushinteger(lua, headerMeshMbmOut.totalFrames);
        lua_setfield(lua, -2, "totalFrames");

        lua_pushboolean(lua, headerMeshMbmOut.hasNorText[0]);
        lua_setfield(lua, -2, "hasNormal");

        lua_pushboolean(lua, headerMeshMbmOut.hasNorText[1]);
        lua_setfield(lua, -2, "hasTexture");

        // angle
        lua_newtable(lua);
        lua_pushnumber(lua, headerMeshMbmOut.angleX);
        lua_setfield(lua, -2, "x");

        lua_pushnumber(lua, headerMeshMbmOut.angleY);
        lua_setfield(lua, -2, "y");

        lua_pushnumber(lua, headerMeshMbmOut.angleZ);
        lua_setfield(lua, -2, "z");

        lua_setfield(lua, -2, "angle");

        lua_newtable(lua);
        lua_pushnumber(lua, headerMeshMbmOut.posX);
        lua_setfield(lua, -2, "x");

        lua_pushnumber(lua, headerMeshMbmOut.posY);
        lua_setfield(lua, -2, "y");

        lua_pushnumber(lua, headerMeshMbmOut.posZ);
        lua_setfield(lua, -2, "z");

        lua_setfield(lua, -2, "position");

        if(typeOut == util::TYPE_MESH_TEXTURE || unknown)
        {
            lua_pushstring(lua,datailFontOut.fontName.c_str());
            lua_setfield(lua, -2, "ext");
        }
        if (typeOut == util::TYPE_MESH_PARTICLE)
        {
            lua_pushinteger(lua, static_cast<lua_Integer>(lsParticleInfo.size()));
            lua_setfield(lua, -2, "stages");
        }
        return 1;
    }

    int onGetTypeMeshDebugLua(lua_State *lua)
    {
        const int       top       = lua_gettop(lua);
        if (top > 1)
        {
            MESH_MBM_DEBUG  meshTmp;
            const char *        fileName = luaL_checkstring(lua, 2);
            util::TYPE_MESH type     = meshTmp.getType(fileName);
            switch (type)
            {
                case util::TYPE_MESH_3D: { lua_pushstring(lua, "mesh");}
                break;
                case util::TYPE_MESH_USER: { lua_pushstring(lua, "user");}
                break;
                case util::TYPE_MESH_SPRITE: { lua_pushstring(lua, "sprite");}
                break;
                case util::TYPE_MESH_FONT: { lua_pushstring(lua, "font");}
                break;
                case util::TYPE_MESH_TEXTURE: { lua_pushstring(lua, "texture");}
                break;
                case util::TYPE_MESH_SHAPE: { lua_pushstring(lua, "shape");}
                break;
                case util::TYPE_MESH_PARTICLE: { lua_pushstring(lua, "particle"); }
                break;
				case util::TYPE_MESH_TILE_MAP: { lua_pushstring(lua, "tile"); }
				break;
                default: { lua_pushstring(lua, "unknown");}
                break;
            }
        }
        else
        {
            MESH_DEBUG_LUA* meshDebug     = getMeshDebugFromRawTable(lua, 1, 1);
            util::TYPE_MESH type = meshDebug->mesh.getType();
            switch (type)
            {
                case util::TYPE_MESH_3D: { lua_pushstring(lua, "mesh");}
                break;
                case util::TYPE_MESH_USER: { lua_pushstring(lua, "user");}
                break;
                case util::TYPE_MESH_SPRITE: { lua_pushstring(lua, "sprite");}
                break;
                case util::TYPE_MESH_FONT: { lua_pushstring(lua, "font");}
                break;
                case util::TYPE_MESH_TEXTURE: { lua_pushstring(lua, "texture");}
                break;
                case util::TYPE_MESH_SHAPE: { lua_pushstring(lua, "shape");}
                break;
                case util::TYPE_MESH_PARTICLE: { lua_pushstring(lua, "particle"); }
                break;
				case util::TYPE_MESH_TILE_MAP: { lua_pushstring(lua, "tile"); }
				break;
                default: { lua_pushstring(lua, "unknown");}
                break;
            }
        }
        return 1;
    }

    int onSetPhysicsCollidersMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        PHYSICS_COLLIDERS colliders;
        if (onSetPhysicsFromTableLuaToLineMesh(lua, &colliders, nullptr) != 0)
            return lua_error_debug(lua, "Could not parse physics colliders");
        if (!meshDebug->mesh.setPhysicsColliders(colliders))
            return lua_error_debug(lua, "Could not store physics colliders");
        lua_pushboolean(lua, 1);
        return 1;
    }

    static bool readRenderBoundsVector(lua_State *lua, const int index, VEC3 &out)
    {
        luaL_checktype(lua, index, LUA_TTABLE);
        lua_getfield(lua, index, "x");
        lua_getfield(lua, index, "y");
        lua_getfield(lua, index, "z");
        const bool valid = lua_isnumber(lua, -3) && lua_isnumber(lua, -2) && lua_isnumber(lua, -1);
        if (valid)
        {
            out.x = static_cast<float>(lua_tonumber(lua, -3));
            out.y = static_cast<float>(lua_tonumber(lua, -2));
            out.z = static_cast<float>(lua_tonumber(lua, -1));
        }
        lua_pop(lua, 3);
        return valid;
    }

    int onGetRenderBoundsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        VEC3 localMin, localMax;
        if (!meshDebug->mesh.getRenderBounds(localMin, localMax))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_createtable(lua, 0, 2);
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, localMin.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, localMin.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, localMin.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "min");
        lua_createtable(lua, 0, 3);
        lua_pushnumber(lua, localMax.x); lua_setfield(lua, -2, "x");
        lua_pushnumber(lua, localMax.y); lua_setfield(lua, -2, "y");
        lua_pushnumber(lua, localMax.z); lua_setfield(lua, -2, "z");
        lua_setfield(lua, -2, "max");
        return 1;
    }

    int onSetRenderBoundsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        VEC3 localMin, localMax;
        if (!readRenderBoundsVector(lua, 2, localMin) || !readRenderBoundsVector(lua, 3, localMax))
            return lua_error_debug(lua, "Render bounds require finite vector tables with x, y and z");
        lua_pushboolean(lua, meshDebug->mesh.setRenderBounds(localMin, localMax) ? 1 : 0);
        return 1;
    }

    int onClearRenderBoundsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        meshDebug->mesh.clearRenderBounds();
        return 0;
    }

    namespace
    {
        constexpr size_t MAX_PHYSICS_RIG_COLLIDERS_LUA = 1000000u;
        constexpr size_t MAX_PHYSICS_RIG_POINTS_LUA = 1000000u;

        void pushPhysicsRigVector(lua_State *lua, const VEC3 &value)
        {
            lua_createtable(lua, 0, 3);
            lua_pushnumber(lua, value.x); lua_setfield(lua, -2, "x");
            lua_pushnumber(lua, value.y); lua_setfield(lua, -2, "y");
            lua_pushnumber(lua, value.z); lua_setfield(lua, -2, "z");
        }

        const char *physicsRigTargetKindName(const uint8_t kind)
        {
            switch (kind)
            {
                case util::PHYSICS_RIG_TARGET_BONE: return "bone";
                case util::PHYSICS_RIG_TARGET_PART: return "part";
                case util::PHYSICS_RIG_TARGET_SOCKET: return "socket";
                default: return nullptr;
            }
        }

        uint64_t physicsRigId(lua_State *lua, const int index, const uint8_t kind)
        {
            if (kind == util::PHYSICS_RIG_TARGET_BONE || kind == util::PHYSICS_RIG_TARGET_SOCKET)
            {
                if (lua_isinteger(lua, index))
                {
                    const lua_Integer value = lua_tointeger(lua, index);
                    if (value <= 0) luaL_error(lua, "physics rig target id must be positive");
                    return static_cast<uint64_t>(value);
                }
                const char *text = luaL_checkstring(lua, index);
                if (!text[0]) luaL_error(lua, "physics rig bone id must not be empty");
                char *end = nullptr;
                errno = 0;
                const unsigned long long value = std::strtoull(text, &end, 16);
                if (errno == ERANGE || end == text || *end != '\0' || value == 0)
                    luaL_error(lua, "physics rig bone or socket id must be a non-zero hexadecimal string");
                return static_cast<uint64_t>(value);
            }
            const lua_Integer value = luaL_checkinteger(lua, index);
            if (value <= 0) luaL_error(lua, "physics rig target id must be positive");
            return static_cast<uint64_t>(value);
        }

        void readPhysicsRigVector(lua_State *lua, const int index, VEC3 &out, const char *name)
        {
            luaL_checktype(lua, index, LUA_TTABLE);
            lua_getfield(lua, index, "x"); const lua_Number x = luaL_checknumber(lua, -1); lua_pop(lua, 1);
            lua_getfield(lua, index, "y"); const lua_Number y = luaL_checknumber(lua, -1); lua_pop(lua, 1);
            lua_getfield(lua, index, "z"); const lua_Number z = luaL_checknumber(lua, -1); lua_pop(lua, 1);
            if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(z))
                luaL_error(lua, "%s must contain finite x, y and z", name);
            out = VEC3(static_cast<float>(x), static_cast<float>(y), static_cast<float>(z));
        }

        void readPhysicsRigTarget(lua_State *lua, const int index, util::PHYSICS_RIG_TARGET_V11 &out)
        {
            const int absolute = lua_absindex(lua, index);
            luaL_checktype(lua, absolute, LUA_TTABLE);
            lua_getfield(lua, absolute, "kind");
            const char *kindName = luaL_checkstring(lua, -1);
            out.kind = 0;
            if (std::strcmp(kindName, "bone") == 0) out.kind = util::PHYSICS_RIG_TARGET_BONE;
            else if (std::strcmp(kindName, "part") == 0) out.kind = util::PHYSICS_RIG_TARGET_PART;
            else if (std::strcmp(kindName, "socket") == 0) out.kind = util::PHYSICS_RIG_TARGET_SOCKET;
            else luaL_error(lua, "physics rig target kind must be bone, part or socket");
            lua_pop(lua, 1);
            lua_getfield(lua, absolute, "id");
            out.id = physicsRigId(lua, -1, out.kind);
            lua_pop(lua, 1);
            lua_getfield(lua, absolute, "tailOffset");
            if (!lua_isnil(lua, -1))
            {
                out.hasTailOffset = true;
                readPhysicsRigVector(lua, -1, out.tailOffset, "physics rig tailOffset");
            }
            else out.hasTailOffset = false;
            lua_pop(lua, 1);
        }

        uint8_t physicsRigShape(const char *name)
        {
            if (std::strcmp(name, "cube") == 0) return util::PHYSICS_RIG_SHAPE_CUBE;
            if (std::strcmp(name, "sphere") == 0) return util::PHYSICS_RIG_SHAPE_SPHERE;
            if (std::strcmp(name, "capsule") == 0) return util::PHYSICS_RIG_SHAPE_CAPSULE;
            if (std::strcmp(name, "cylinder") == 0) return util::PHYSICS_RIG_SHAPE_CYLINDER;
            if (std::strcmp(name, "convex_polyhedron") == 0) return util::PHYSICS_RIG_SHAPE_CONVEX_POLYHEDRON;
            if (std::strcmp(name, "triangle") == 0) return util::PHYSICS_RIG_SHAPE_TRIANGLE;
            return 0;
        }

        uint8_t physicsRigMotion(const char *name)
        {
            if (std::strcmp(name, "follow_pose") == 0) return util::PHYSICS_RIG_MOTION_FOLLOW_POSE;
            if (std::strcmp(name, "kinematic") == 0) return util::PHYSICS_RIG_MOTION_KINEMATIC;
            if (std::strcmp(name, "dynamic") == 0) return util::PHYSICS_RIG_MOTION_DYNAMIC;
            return 0;
        }

        uint8_t physicsRigAuthority(const char *name)
        {
            if (std::strcmp(name, "pose") == 0) return util::PHYSICS_RIG_AUTHORITY_POSE;
            if (std::strcmp(name, "external") == 0) return util::PHYSICS_RIG_AUTHORITY_EXTERNAL;
            if (std::strcmp(name, "solver") == 0) return util::PHYSICS_RIG_AUTHORITY_SOLVER;
            return 0;
        }

        uint8_t physicsRigBodyType(const char *name)
        {
            if (std::strcmp(name, "kinematic") == 0) return util::PHYSICS_RIG_BODY_KINEMATIC;
            if (std::strcmp(name, "dynamic") == 0) return util::PHYSICS_RIG_BODY_DYNAMIC;
            return 0;
        }

        const char *physicsRigShapeName(const uint8_t shape)
        {
            switch (shape)
            {
                case util::PHYSICS_RIG_SHAPE_CUBE: return "cube";
                case util::PHYSICS_RIG_SHAPE_SPHERE: return "sphere";
                case util::PHYSICS_RIG_SHAPE_CAPSULE: return "capsule";
                case util::PHYSICS_RIG_SHAPE_CYLINDER: return "cylinder";
                case util::PHYSICS_RIG_SHAPE_CONVEX_POLYHEDRON: return "convex_polyhedron";
                case util::PHYSICS_RIG_SHAPE_TRIANGLE: return "triangle";
                default: return nullptr;
            }
        }

        const char *physicsRigMotionName(const uint8_t motion)
        {
            return motion == util::PHYSICS_RIG_MOTION_FOLLOW_POSE ? "follow_pose"
                : motion == util::PHYSICS_RIG_MOTION_KINEMATIC ? "kinematic"
                : motion == util::PHYSICS_RIG_MOTION_DYNAMIC ? "dynamic" : nullptr;
        }

        const char *physicsRigAuthorityName(const uint8_t authority)
        {
            return authority == util::PHYSICS_RIG_AUTHORITY_POSE ? "pose"
                : authority == util::PHYSICS_RIG_AUTHORITY_EXTERNAL ? "external"
                : authority == util::PHYSICS_RIG_AUTHORITY_SOLVER ? "solver" : nullptr;
        }

        const char *physicsRigBodyTypeName(const uint8_t bodyType)
        {
            return bodyType == util::PHYSICS_RIG_BODY_KINEMATIC ? "kinematic"
                : bodyType == util::PHYSICS_RIG_BODY_DYNAMIC ? "dynamic" : nullptr;
        }

        void readPhysicsRigNumber(lua_State *lua, const int table, const char *field, float &out,
                                  const float defaultValue)
        {
            lua_getfield(lua, table, field);
            if (lua_isnil(lua, -1)) out = defaultValue;
            else
            {
                const lua_Number value = luaL_checknumber(lua, -1);
                if (!std::isfinite(value)) luaL_error(lua, "physics rig %s must be finite", field);
                out = static_cast<float>(value);
            }
            lua_pop(lua, 1);
        }

        void readPhysicsRigBoolean(lua_State *lua, const int table, const char *field, bool &out,
                                   const bool defaultValue)
        {
            lua_getfield(lua, table, field);
            if (lua_isnil(lua, -1)) out = defaultValue;
            else { luaL_checktype(lua, -1, LUA_TBOOLEAN); out = lua_toboolean(lua, -1) != 0; }
            lua_pop(lua, 1);
        }

        void readPhysicsRigTable(lua_State *lua, const int index, util::PHYSICS_RIG_V11 &out)
        {
            const int absolute = lua_absindex(lua, index);
            luaL_checktype(lua, absolute, LUA_TTABLE);
            lua_getfield(lua, absolute, "version");
            const lua_Integer version = lua_isnil(lua, -1) ? 1 : luaL_checkinteger(lua, -1);
            lua_pop(lua, 1);
            if (version != 1) luaL_error(lua, "unsupported physics rig version");
            lua_getfield(lua, absolute, "colliders");
            luaL_checktype(lua, -1, LUA_TTABLE);
            const size_t colliderCount = lua_rawlen(lua, -1);
            if (colliderCount > MAX_PHYSICS_RIG_COLLIDERS_LUA)
                luaL_error(lua, "too many physics rig colliders");
            const int collidersIndex = lua_absindex(lua, -1);
            out = {};
            out.version = 1;
            out.colliders.reserve(colliderCount);
            for (size_t indexCollider = 0; indexCollider < colliderCount; ++indexCollider)
            {
                lua_rawgeti(lua, collidersIndex, static_cast<lua_Integer>(indexCollider + 1));
                const int colliderIndex = lua_absindex(lua, -1);
                luaL_checktype(lua, colliderIndex, LUA_TTABLE);
                util::PHYSICS_RIG_COLLIDER_V11 collider;
                lua_getfield(lua, colliderIndex, "id");
                collider.id = luaL_checkstring(lua, -1); lua_pop(lua, 1);
                if (collider.id.empty()) luaL_error(lua, "physics rig collider id must not be empty");
                lua_getfield(lua, colliderIndex, "target");
                readPhysicsRigTarget(lua, -1, collider.target); lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "targetEnd");
                if (!lua_isnil(lua, -1))
                {
                    collider.hasTargetEnd = true;
                    readPhysicsRigTarget(lua, -1, collider.targetEnd);
                }
                lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "shape");
                collider.shape = physicsRigShape(luaL_checkstring(lua, -1)); lua_pop(lua, 1);
                if (collider.shape == 0) luaL_error(lua, "invalid physics rig shape");
                lua_getfield(lua, colliderIndex, "motion");
                collider.motion = physicsRigMotion(luaL_optstring(lua, -1, "follow_pose")); lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "authority");
                collider.authority = physicsRigAuthority(luaL_optstring(lua, -1, "pose")); lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "bodyType");
                collider.bodyType = physicsRigBodyType(luaL_optstring(lua, -1, "kinematic")); lua_pop(lua, 1);
                if (!collider.motion || !collider.authority || !collider.bodyType)
                    luaL_error(lua, "invalid physics rig motion, authority or bodyType");
                readPhysicsRigBoolean(lua, colliderIndex, "sensor", collider.sensor, true);
                readPhysicsRigBoolean(lua, colliderIndex, "enabled", collider.enabled, true);
                lua_getfield(lua, colliderIndex, "dimensions");
                const int dimensionsIndex = lua_absindex(lua, -1);
                luaL_checktype(lua, dimensionsIndex, LUA_TTABLE);
                if (collider.shape == util::PHYSICS_RIG_SHAPE_CUBE ||
                    collider.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE)
                {
                    readPhysicsRigVector(lua, dimensionsIndex, collider.dimensions, "physics rig dimensions");
                    if (collider.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE)
                    {
                        lua_getfield(lua, dimensionsIndex, "points");
                        if (!lua_isnil(lua, -1))
                        {
                            luaL_checktype(lua, -1, LUA_TTABLE);
                            const size_t pointCount = lua_rawlen(lua, -1);
                            if (pointCount != 3) luaL_error(lua, "triangle physics rig needs exactly 3 points");
                            const int pointsIndex = lua_absindex(lua, -1);
                            collider.points.reserve(pointCount);
                            for (size_t point = 0; point < pointCount; ++point)
                            {
                                lua_rawgeti(lua, pointsIndex, static_cast<lua_Integer>(point + 1));
                                VEC3 value;
                                readPhysicsRigVector(lua, -1, value, "physics rig triangle point");
                                collider.points.push_back(value);
                                lua_pop(lua, 1);
                            }
                        }
                        lua_pop(lua, 1);
                    }
                }
                else if (collider.shape == util::PHYSICS_RIG_SHAPE_SPHERE)
                    readPhysicsRigNumber(lua, dimensionsIndex, "radius", collider.radius, 0.0f);
                else if (collider.shape == util::PHYSICS_RIG_SHAPE_CAPSULE || collider.shape == util::PHYSICS_RIG_SHAPE_CYLINDER)
                {
                    readPhysicsRigNumber(lua, dimensionsIndex, "radius", collider.radius, 0.0f);
                    readPhysicsRigNumber(lua, dimensionsIndex, "length", collider.length, 0.0f);
                }
                else
                {
                    lua_getfield(lua, dimensionsIndex, "points");
                    luaL_checktype(lua, -1, LUA_TTABLE);
                    const size_t pointCount = lua_rawlen(lua, -1);
                    if (pointCount > MAX_PHYSICS_RIG_POINTS_LUA) luaL_error(lua, "too many physics rig points");
                    const int pointsIndex = lua_absindex(lua, -1);
                    collider.points.reserve(pointCount);
                    for (size_t point = 0; point < pointCount; ++point)
                    {
                        lua_rawgeti(lua, pointsIndex, static_cast<lua_Integer>(point + 1));
                        VEC3 value; readPhysicsRigVector(lua, -1, value, "physics rig point");
                        collider.points.push_back(value); lua_pop(lua, 1);
                    }
                    lua_pop(lua, 1);
                }
                lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "offset");
                if (lua_isnil(lua, -1)) collider.offset = VEC3();
                else readPhysicsRigVector(lua, -1, collider.offset, "physics rig offset");
                lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "rotation");
                if (lua_isnil(lua, -1))
                {
                    collider.rotationW = 1.0f;
                }
                else
                {
                    const int rotationIndex = lua_absindex(lua, -1);
                    readPhysicsRigNumber(lua, rotationIndex, "x", collider.rotationX, 0.0f);
                    readPhysicsRigNumber(lua, rotationIndex, "y", collider.rotationY, 0.0f);
                    readPhysicsRigNumber(lua, rotationIndex, "z", collider.rotationZ, 0.0f);
                    readPhysicsRigNumber(lua, rotationIndex, "w", collider.rotationW, 1.0f);
                }
                lua_pop(lua, 1);
                lua_getfield(lua, colliderIndex, "scale");
                if (lua_isnil(lua, -1)) collider.scale = VEC3(1.0f, 1.0f, 1.0f);
                else readPhysicsRigVector(lua, -1, collider.scale, "physics rig scale");
                lua_pop(lua, 1);
                out.colliders.push_back(std::move(collider));
                lua_pop(lua, 1);
            }
            lua_pop(lua, 1);
        }

        void pushPhysicsRigTarget(lua_State *lua, const util::PHYSICS_RIG_TARGET_V11 &target)
        {
            lua_newtable(lua);
            lua_pushstring(lua, physicsRigTargetKindName(target.kind)); lua_setfield(lua, -2, "kind");
            if (target.kind == util::PHYSICS_RIG_TARGET_BONE ||
                target.kind == util::PHYSICS_RIG_TARGET_SOCKET)
            {
                char text[17] = "";
                snprintf(text, sizeof(text), "%016llx", static_cast<unsigned long long>(target.id));
                lua_pushstring(lua, text);
            }
            else lua_pushinteger(lua, static_cast<lua_Integer>(target.id));
            lua_setfield(lua, -2, "id");
            if (target.hasTailOffset)
            {
                pushPhysicsRigVector(lua, target.tailOffset);
                lua_setfield(lua, -2, "tailOffset");
            }
        }

        void pushPhysicsRigTable(lua_State *lua, const util::PHYSICS_RIG_V11 &rig)
        {
            lua_createtable(lua, 0, 2);
            lua_pushinteger(lua, static_cast<lua_Integer>(rig.version)); lua_setfield(lua, -2, "version");
            lua_createtable(lua, static_cast<int>(rig.colliders.size()), 0);
            for (size_t index = 0; index < rig.colliders.size(); ++index)
            {
                const auto &collider = rig.colliders[index];
                lua_newtable(lua);
                lua_pushstring(lua, collider.id.c_str()); lua_setfield(lua, -2, "id");
                pushPhysicsRigTarget(lua, collider.target); lua_setfield(lua, -2, "target");
                if (collider.hasTargetEnd) { pushPhysicsRigTarget(lua, collider.targetEnd); lua_setfield(lua, -2, "targetEnd"); }
                lua_pushstring(lua, physicsRigShapeName(collider.shape)); lua_setfield(lua, -2, "shape");
                lua_pushstring(lua, physicsRigMotionName(collider.motion)); lua_setfield(lua, -2, "motion");
                lua_pushstring(lua, physicsRigAuthorityName(collider.authority)); lua_setfield(lua, -2, "authority");
                lua_pushstring(lua, physicsRigBodyTypeName(collider.bodyType)); lua_setfield(lua, -2, "bodyType");
                lua_pushboolean(lua, collider.sensor); lua_setfield(lua, -2, "sensor");
                lua_pushboolean(lua, collider.enabled); lua_setfield(lua, -2, "enabled");
                lua_newtable(lua);
                if (collider.shape == util::PHYSICS_RIG_SHAPE_CUBE ||
                    collider.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE)
                {
                    lua_pushnumber(lua, collider.dimensions.x); lua_setfield(lua, -2, "x");
                    lua_pushnumber(lua, collider.dimensions.y); lua_setfield(lua, -2, "y");
                    lua_pushnumber(lua, collider.dimensions.z); lua_setfield(lua, -2, "z");
                    if (collider.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE && !collider.points.empty())
                    {
                        lua_createtable(lua, static_cast<int>(collider.points.size()), 0);
                        for (size_t point = 0; point < collider.points.size(); ++point)
                        {
                            pushPhysicsRigVector(lua, collider.points[point]);
                            lua_rawseti(lua, -2, static_cast<lua_Integer>(point + 1));
                        }
                        lua_setfield(lua, -2, "points");
                    }
                }
                else if (collider.shape == util::PHYSICS_RIG_SHAPE_SPHERE) { lua_pushnumber(lua, collider.radius); lua_setfield(lua, -2, "radius"); }
                else if (collider.shape == util::PHYSICS_RIG_SHAPE_CAPSULE || collider.shape == util::PHYSICS_RIG_SHAPE_CYLINDER)
                { lua_pushnumber(lua, collider.radius); lua_setfield(lua, -2, "radius"); lua_pushnumber(lua, collider.length); lua_setfield(lua, -2, "length"); }
                else
                {
                    lua_createtable(lua, static_cast<int>(collider.points.size()), 0);
                    for (size_t point = 0; point < collider.points.size(); ++point) { pushPhysicsRigVector(lua, collider.points[point]); lua_rawseti(lua, -2, static_cast<lua_Integer>(point + 1)); }
                    lua_setfield(lua, -2, "points");
                }
                lua_setfield(lua, -2, "dimensions");
                pushPhysicsRigVector(lua, collider.offset); lua_setfield(lua, -2, "offset");
                lua_createtable(lua, 0, 4);
                lua_pushnumber(lua, collider.rotationX); lua_setfield(lua, -2, "x"); lua_pushnumber(lua, collider.rotationY); lua_setfield(lua, -2, "y");
                lua_pushnumber(lua, collider.rotationZ); lua_setfield(lua, -2, "z"); lua_pushnumber(lua, collider.rotationW); lua_setfield(lua, -2, "w");
                lua_setfield(lua, -2, "rotation");
                pushPhysicsRigVector(lua, collider.scale); lua_setfield(lua, -2, "scale");
                lua_rawseti(lua, -2, static_cast<lua_Integer>(index + 1));
            }
            lua_setfield(lua, -2, "colliders");
        }
    }

    int onGetPhysicsRigMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        util::PHYSICS_RIG_V11 rig;
        if (!meshDebug->mesh.getPhysicsRig(rig)) { lua_pushnil(lua); return 1; }
        pushPhysicsRigTable(lua, rig);
        return 1;
    }

    int onSetPhysicsRigMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        util::PHYSICS_RIG_V11 rig;
        readPhysicsRigTable(lua, 2, rig);
        char errorOut[255] = "";
        if (!meshDebug->mesh.setPhysicsRig(rig, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onClearPhysicsRigMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        meshDebug->mesh.clearPhysicsRig();
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onGetPhysicsCollidersMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const PHYSICS_COLLIDERS &colliders = meshDebug->mesh.getPhysicsColliders();
        lua_settop(lua, 0);
        lua_newtable(lua);
        for (uint32_t i = 0; i < colliders.getTotal(); ++i)
        {
            PHYSICS_COLLIDER_INFO info;
            if (!colliders.getInfo(i, info))
                continue;
            lua_newtable(lua);
            if (info.type == PHYSICS_COLLIDER_CUBE)
            {
                lua_pushstring(lua, "cube"); lua_setfield(lua, -2, "type");
                lua_newtable(lua);
                lua_pushnumber(lua, info.center.x); lua_setfield(lua, -2, "x");
                lua_pushnumber(lua, info.center.y); lua_setfield(lua, -2, "y");
                lua_pushnumber(lua, info.center.z); lua_setfield(lua, -2, "z");
                lua_setfield(lua, -2, "center");
                lua_newtable(lua);
                lua_pushnumber(lua, info.halfDimensions.x); lua_setfield(lua, -2, "x");
                lua_pushnumber(lua, info.halfDimensions.y); lua_setfield(lua, -2, "y");
                lua_pushnumber(lua, info.halfDimensions.z); lua_setfield(lua, -2, "z");
                lua_setfield(lua, -2, "half");
            }
            else if (info.type == PHYSICS_COLLIDER_SPHERE)
            {
                lua_pushstring(lua, "sphere"); lua_setfield(lua, -2, "type");
                lua_newtable(lua);
                lua_pushnumber(lua, info.center.x); lua_setfield(lua, -2, "x");
                lua_pushnumber(lua, info.center.y); lua_setfield(lua, -2, "y");
                lua_pushnumber(lua, info.center.z); lua_setfield(lua, -2, "z");
                lua_setfield(lua, -2, "center");
                lua_pushnumber(lua, info.radius); lua_setfield(lua, -2, "ray");
            }
            else if (info.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8)
            {
                lua_pushstring(lua, "convex_polyhedron_8"); lua_setfield(lua, -2, "type");
                for (uint32_t j = 0; j < 8; ++j)
                {
                    VEC3 point;
                    if (!colliders.getPoint(i, j, point))
                        continue;
                    char field[2] = {static_cast<char>('a' + j), 0};
                    lua_newtable(lua);
                    lua_pushnumber(lua, point.x); lua_setfield(lua, -2, "x");
                    lua_pushnumber(lua, point.y); lua_setfield(lua, -2, "y");
                    lua_pushnumber(lua, point.z); lua_setfield(lua, -2, "z");
                    lua_setfield(lua, -2, field);
                }
            }
            else if (info.type == PHYSICS_COLLIDER_TRIANGLE)
            {
                lua_pushstring(lua, "triangle"); lua_setfield(lua, -2, "type");
                lua_pushnumber(lua, info.position.x); lua_setfield(lua, -2, "x");
                lua_pushnumber(lua, info.position.y); lua_setfield(lua, -2, "y");
                for (uint32_t j = 0; j < 3; ++j)
                {
                    VEC3 point;
                    if (!colliders.getPoint(i, j, point))
                        continue;
                    char field[2] = {static_cast<char>('a' + j), 0};
                    lua_newtable(lua);
                    lua_pushnumber(lua, point.x); lua_setfield(lua, -2, "x");
                    lua_pushnumber(lua, point.y); lua_setfield(lua, -2, "y");
                    lua_pushnumber(lua, point.z); lua_setfield(lua, -2, "z");
                    lua_setfield(lua, -2, field);
                }
            }
            else if (info.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON)
            {
                lua_pushstring(lua, "convex_polyhedron"); lua_setfield(lua, -2, "type");
                lua_newtable(lua);
                for (uint32_t j = 0; j < info.pointCount; ++j)
                {
                    VEC3 point;
                    if (!colliders.getPoint(i, j, point))
                        continue;
                    lua_newtable(lua);
                    lua_pushnumber(lua, point.x); lua_setfield(lua, -2, "x");
                    lua_pushnumber(lua, point.y); lua_setfield(lua, -2, "y");
                    lua_pushnumber(lua, point.z); lua_setfield(lua, -2, "z");
                    lua_rawseti(lua, -2, static_cast<lua_Integer>(j + 1));
                }
                lua_setfield(lua, -2, "points");
            }
            lua_rawseti(lua, -2, static_cast<lua_Integer>(i + 1));
        }
        return 1;
    }

    int onSetTypeMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug    = getMeshDebugFromRawTable(lua, 1, 1);
        const char *    typeAsString = luaL_checkstring(lua, 2);
        if (typeAsString)
        {
            if (strcasecmp(typeAsString, "mesh") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_3D);
                lua_pushboolean(lua, 1);
            }
            else if (strcasecmp(typeAsString, "sprite") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_SPRITE);
                lua_pushboolean(lua, 1);
            }
            else if (strcasecmp(typeAsString, "font") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_FONT);
                lua_pushboolean(lua, 1);
            }
            else if (strcasecmp(typeAsString, "user") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_USER);
                lua_pushboolean(lua, 1);
            }
            else if (strcasecmp(typeAsString, "texture") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_TEXTURE);
                lua_pushboolean(lua, 1);
            }
            else if (strcasecmp(typeAsString, "shape") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_SHAPE);
                lua_pushboolean(lua, 1);
            }
            else if (strcasecmp(typeAsString, "particle") == 0)
            {
                meshDebug->mesh.setMeshType(util::TYPE_MESH_PARTICLE);
                lua_pushboolean(lua, 1);
            }
			else if (strcasecmp(typeAsString, "tile") == 0)
			{
				meshDebug->mesh.setMeshType(util::TYPE_MESH_TILE_MAP);
				lua_pushboolean(lua, 1);
			}
            else
            {
                lua_pushboolean(lua, 0);
            }
        }
        else
        {
            lua_pushboolean(lua, 0);
        }
        return 1;
    }

    mbm::INFO_BOUND_FONT* newInfoFontFromLua(lua_State *lua,const int indexTable)
    {
        const int top  = lua_gettop(lua);
        const int type = lua_type(lua, indexTable);
		if(type == LUA_TTABLE)
        {
            lua_getfield(lua,indexTable, "letters");
            const int index_table_letter = top + 1;
            int lenTable = lua_rawlen(lua, index_table_letter);
            mbm::INFO_BOUND_FONT * infoFont = new mbm::INFO_BOUND_FONT();
            for(int i=0; i < lenTable; ++i)
            {
                lua_rawgeti(lua, index_table_letter, i + 1);
                const int i_index_table_letter = index_table_letter + 1;
                if(lua_type(lua, i_index_table_letter) == LUA_TTABLE)
                {
                    auto detailFont = new util::DETAIL_LETTER();
                    getFieldUnsigned8FromTable(lua,    i_index_table_letter,"char_id", &detailFont->letter);
                    getFieldUnsigned8FromTable(lua,    i_index_table_letter,"index",   &detailFont->indexFrame);
                    getFieldUnsignedShortFromTable(lua,i_index_table_letter,"width",   &detailFont->widthLetter);
                    getFieldUnsignedShortFromTable(lua,i_index_table_letter,"height",  &detailFont->heightLetter);
                    if(infoFont->letter[detailFont->letter].detail == nullptr)
                        infoFont->letter[detailFont->letter].detail = detailFont;
                    else
                    {
                        WARN_LOG("Letter [%c] already set\n",detailFont->letter);
                        delete detailFont;
                    }

                }
                lua_pop(lua, 1);
            }
            getFieldPrimaryFromTable(lua,indexTable,      "font_name",LUA_TSTRING,&infoFont->fontName);
            getFieldUnsignedShortFromTable(lua,indexTable,"height",   &infoFont->heightLetter);
            getFieldSignedShortFromTable(lua,indexTable,  "space_x",  &infoFont->spaceXCharacter);
            getFieldSignedShortFromTable(lua,indexTable,  "space_y",  &infoFont->spaceYCharacter);
            return infoFont;
        }
        return nullptr;
    }

	int onSetDetailLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug     = getMeshDebugFromRawTable(lua, 1, 1);
        if (meshDebug->mesh.getMeshType() == util::TYPE_MESH_FONT)
        {
            meshDebug->mesh.replaceDetailInfo(newInfoFontFromLua(lua,2));
        }
        else
        {
            auto getTypeAsString = [] (const util::TYPE_MESH type) -> const char *
            {
                switch (type)
                {
                    case util::TYPE_MESH_3D         : return "3D";
                    case util::TYPE_MESH_USER       : return "USER";
                    case util::TYPE_MESH_SPRITE     : return "SPRITE";
                    case util::TYPE_MESH_TEXTURE    : return "TEXTURE";
                    case util::TYPE_MESH_UNKNOWN    : return "UNKNOWN";
                    case util::TYPE_MESH_SHAPE      : return "SHAPE";
                    case util::TYPE_MESH_PARTICLE   : return "PARTICLE";
                    case util::TYPE_MESH_TILE_MAP   : return "TILE_MAP";
                    default : return "UNKNOWN";
                }
            };
            return lua_error_debug(lua,"Not implemented setDetail for [%s]", getTypeAsString(meshDebug->mesh.getMeshType()));
        }
        return 0;
    }

	int onSetMode_drawMeshDebugLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug     = getMeshDebugFromRawTable(lua, 1, 1);
		const char* s_mode_draw       = luaL_checkstring(lua, 2);
        const unsigned int  mode_draw = util::get_mode_draw_from_string(s_mode_draw);
        if (mode_draw == std::numeric_limits<unsigned int>::max())
        {
			return lua_error_debug(lua,"Invalid mode draw: [%s] \n expected:[%s]",s_mode_draw ? s_mode_draw : "NULL",
				"TRIANGLES, TRIANGLE_STRIP, TRIANGLE_FAN, LINES, LINE_LOOP, LINE_STRIP, POINTS");
        }
        else
        {
            meshDebug->mesh.setModeDraw(mode_draw);
        }
        return 0;
    }

	int onSetMode_CullFaceMeshDebugLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug          = getMeshDebugFromRawTable(lua, 1, 1);
		const char* s_mode_cull_face       = luaL_checkstring(lua, 2);
        const unsigned int  mode_cull_face = util::get_mode_cull_face_from_string(s_mode_cull_face);
        if (mode_cull_face == std::numeric_limits<unsigned int>::max())
        {
			return lua_error_debug(lua,"Invalid mode cull face: [%s] \n expected:[%s]",s_mode_cull_face ? s_mode_cull_face : "NULL",
				"FRONT, BACK, FRONT_AND_BACK");
        }
        else
        {
            meshDebug->mesh.setModeCullFace(mode_cull_face);
        }
        return 0;
    }

	int onSetMode_FrontFaceMeshDebugLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug      = getMeshDebugFromRawTable(lua, 1, 1);
		const char* s_mode_front_face  = luaL_checkstring(lua, 2);
        const unsigned int  mode_front_face = util::get_mode_front_face_direction_from_string(s_mode_front_face);
        if (mode_front_face == std::numeric_limits<unsigned int>::max())
        {
			return lua_error_debug(lua,"Invalid mode cull face: [%s] \n expected:[%s]",s_mode_front_face ? s_mode_front_face : "NULL",
				"CW, CCW");
        }
        else
        {
            meshDebug->mesh.setModeFrontFaceDirection(mode_front_face);
        }
        return 0;
    }

	int onGetMode_drawMeshDebugLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
		const char *  mode_draw   = util::get_mode_draw_from_uint(meshDebug->mesh.getModeDraw(),"nil");
        lua_pushstring(lua,mode_draw);
        return 1;
    }

	int onGetMode_CullFaceMeshDebugLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
		const char *  mode_cull_face = util::get_mode_cull_face_from_uint(meshDebug->mesh.getModeCullFace(),"nil");
        lua_pushstring(lua,mode_cull_face);
        return 1;
    }

	int onGetMode_FrontFaceMeshDebugLua(lua_State *lua)
	{
        MESH_DEBUG_LUA *meshDebug     = getMeshDebugFromRawTable(lua, 1, 1);
		const char *  mode_front_face = util::get_mode_front_face_direction_from_uint(meshDebug->mesh.getModeFrontFaceDirection(),"nil");
        lua_pushstring(lua,mode_front_face);
        return 1;
    }

    int onGetVersionMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, meshDebug->mesh.getFileVersion());
        return 1;
    }

    int onIsAutoplayAnimationMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *kind = luaL_checkstring(lua, 2);
        const char *name = luaL_checkstring(lua, 3);
        lua_pushboolean(lua, meshDebug->mesh.isAutoplayAnimation(kind, name));
        return 1;
    }

    int onSetAutoplayAnimationMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *kind = luaL_optstring(lua, 2, "");
        const char *name = luaL_optstring(lua, 3, "");
        lua_pushboolean(lua, meshDebug->mesh.setAutoplayAnimation(kind, name));
        return 1;
    }

    int onGetMaterialMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const util::MATERIAL &m = meshDebug->mesh.getMaterial();
        lua_newtable(lua);
        lua_newtable(lua);
        lua_pushnumber(lua, m.Diffuse.r);
        lua_setfield(lua, -2, "r");
        lua_pushnumber(lua, m.Diffuse.g);
        lua_setfield(lua, -2, "g");
        lua_pushnumber(lua, m.Diffuse.b);
        lua_setfield(lua, -2, "b");
        lua_pushnumber(lua, m.Diffuse.a);
        lua_setfield(lua, -2, "a");
        lua_setfield(lua, -2, "Diffuse");
        lua_newtable(lua);
        lua_pushnumber(lua, m.Ambient.r);
        lua_setfield(lua, -2, "r");
        lua_pushnumber(lua, m.Ambient.g);
        lua_setfield(lua, -2, "g");
        lua_pushnumber(lua, m.Ambient.b);
        lua_setfield(lua, -2, "b");
        lua_pushnumber(lua, m.Ambient.a);
        lua_setfield(lua, -2, "a");
        lua_setfield(lua, -2, "Ambient");
        lua_newtable(lua);
        lua_pushnumber(lua, m.Specular.r);
        lua_setfield(lua, -2, "r");
        lua_pushnumber(lua, m.Specular.g);
        lua_setfield(lua, -2, "g");
        lua_pushnumber(lua, m.Specular.b);
        lua_setfield(lua, -2, "b");
        lua_pushnumber(lua, m.Specular.a);
        lua_setfield(lua, -2, "a");
        lua_setfield(lua, -2, "Specular");
        lua_newtable(lua);
        lua_pushnumber(lua, m.Emissive.r);
        lua_setfield(lua, -2, "r");
        lua_pushnumber(lua, m.Emissive.g);
        lua_setfield(lua, -2, "g");
        lua_pushnumber(lua, m.Emissive.b);
        lua_setfield(lua, -2, "b");
        lua_pushnumber(lua, m.Emissive.a);
        lua_setfield(lua, -2, "a");
        lua_setfield(lua, -2, "Emissive");
        lua_pushnumber(lua, m.Power);
        lua_setfield(lua, -2, "Power");
        return 1;
    }

    int onSetMaterialMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        util::MATERIAL &m = meshDebug->mesh.getMaterial();
        luaL_checktype(lua, 2, LUA_TTABLE);
        auto getColor = [lua](const char *key, float *r, float *g, float *b, float *a) {
            *r = *g = *b = *a = 1.0f;
            lua_getfield(lua, 2, key);
            if (lua_istable(lua, -1)) {
                lua_getfield(lua, -1, "r");
                if (lua_isnumber(lua, -1)) *r = static_cast<float>(lua_tonumber(lua, -1));
                lua_pop(lua, 1);
                lua_getfield(lua, -1, "g");
                if (lua_isnumber(lua, -1)) *g = static_cast<float>(lua_tonumber(lua, -1));
                lua_pop(lua, 1);
                lua_getfield(lua, -1, "b");
                if (lua_isnumber(lua, -1)) *b = static_cast<float>(lua_tonumber(lua, -1));
                lua_pop(lua, 1);
                lua_getfield(lua, -1, "a");
                if (lua_isnumber(lua, -1)) *a = static_cast<float>(lua_tonumber(lua, -1));
                lua_pop(lua, 1);
            }
            lua_pop(lua, 1);
        };
        float r, g, b, a;
        getColor("Diffuse", &r, &g, &b, &a);
        m.Diffuse = mbm::COLOR(r, g, b, a);
        getColor("Ambient", &r, &g, &b, &a);
        m.Ambient = mbm::COLOR(r, g, b, a);
        getColor("Specular", &r, &g, &b, &a);
        m.Specular = mbm::COLOR(r, g, b, a);
        getColor("Emissive", &r, &g, &b, &a);
        m.Emissive = mbm::COLOR(r, g, b, a);
        lua_getfield(lua, 2, "Power");
        if (lua_isnumber(lua, -1))
            m.Power = static_cast<float>(lua_tonumber(lua, -1));
        lua_pop(lua, 1);
        return 0;
    }

    int onGetTotalFrameMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalFrames()));
        return 1;
    }

    int onGetTotalSubsetMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug  = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const uint32_t totalFrames = meshDebug->mesh.getTotalFrames();
        if (indexFrame < totalFrames)
        {
            lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalSubsets(indexFrame)));
            return 1;
        }
        else
        {
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d)\n"
                            "indexFrame %d ",
                       totalFrames, indexFrame + 1);
        }
    }

    int onGetTotalVertexMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame  = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const auto indexSubset = (unsigned int)luaL_checkinteger(lua, 3) - 1;
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (subset)
        {
            lua_pushinteger(lua, subset->vertexCount);
            return 1;
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
        }
    }

    int onGetTotalIndexMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame  = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const auto indexSubset = (unsigned int)luaL_checkinteger(lua, 3) - 1;
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (subset)
        {
            lua_pushinteger(lua, subset->indexCount);
            return 1;
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
        }
    }

    int onIsIndexBufferMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        if (meshDebug->mesh.hasIndexBuffer(0))
            lua_pushboolean(lua, 1);
        else
            lua_pushboolean(lua, 0);
        return 1;
    }

    int onGetVertexMeshDebugLua(lua_State *lua)
    {
        const int          top            = lua_gettop(lua);
        MESH_DEBUG_LUA *   meshDebug      = getMeshDebugFromRawTable(lua, 1, 1);
        const unsigned int indexFrame     = top > 1 ? (unsigned int)luaL_checkinteger(lua, 2) - 1 : 0;
        const unsigned int indexSubset    = top > 2 ? (unsigned int)luaL_checkinteger(lua, 3) - 1 : 0;
        const unsigned int indexVertex    = top > 3 ? (unsigned int)luaL_checkinteger(lua, 4) - 1 : 0;
        unsigned int       totalVertexRet = top > 4 ? (unsigned int)luaL_checkinteger(lua, 5) : 1;
        util::BUFFER_MESH_DEBUG *buffer = meshDebug->mesh.getFrameBuffer(indexFrame);
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (buffer && subset)
        {
            VEC3 *pPosition = meshDebug->mesh.getPositionArray(indexFrame);
            VEC3 *pNormal   = meshDebug->mesh.getNormalArray(indexFrame);
            VEC2 *pUv       = meshDebug->mesh.getUvArray(indexFrame);
            if (indexVertex < (unsigned int)subset->vertexCount)
            {
                if (totalVertexRet > 1)
                {
                    lua_newtable(lua);
                    if ((int)totalVertexRet > subset->vertexCount)
                        totalVertexRet = subset->vertexCount;
                }
                else
                {
                    totalVertexRet = 1;
                }
                for (unsigned int ii = 0; ii < totalVertexRet; ++ii)
                {
                    lua_newtable(lua);
                    const unsigned int indexRaw = indexVertex + subset->vertexStart + ii;
                    lua_pushnumber(lua, pPosition[indexRaw].x);
                    lua_setfield(lua, -2, "x");

                    lua_pushnumber(lua, pPosition[indexRaw].y);
                    lua_setfield(lua, -2, "y");

                    lua_pushnumber(lua, pPosition[indexRaw].z);
                    lua_setfield(lua, -2, "z");

                    if (pNormal)
                    {
                        lua_pushnumber(lua, pNormal[indexRaw].x);
                        lua_setfield(lua, -2, "nx");
                        lua_pushnumber(lua, pNormal[indexRaw].y);
                        lua_setfield(lua, -2, "ny");
                        lua_pushnumber(lua, pNormal[indexRaw].z);
                        lua_setfield(lua, -2, "nz");
                    }
                    else
                    {
                        lua_pushnumber(lua, 0.0);
                        lua_setfield(lua, -2, "nx");
                        lua_pushnumber(lua, 0.0);
                        lua_setfield(lua, -2, "ny");
                        lua_pushnumber(lua, 0.0);
                        lua_setfield(lua, -2, "nz");
                        #if (DEBUG || _DEBUG)
                        static bool s_warnNormalNull = true;
                        if (s_warnNormalNull)
                        {
                            s_warnNormalNull = false;
                            WARN_LOG("%s:%d Normal array is null for indexFrame %d, returning (0,0,0)\n", __FILE__, __LINE__, indexFrame);
                        }
                        #endif
                    }

                    lua_pushnumber(lua, pUv[indexRaw].x);
                    lua_setfield(lua, -2, "u");

                    lua_pushnumber(lua, pUv[indexRaw].y);
                    lua_setfield(lua, -2, "v");

                    if (totalVertexRet > 1)
                    {
                        lua_rawseti(lua, -2, (ii + 1));
                    }
                }
                return 1;
            }
            else
            {
                return lua_error_debug(lua, "\nOut of bound[indexVertex %d/%d)\n", indexVertex, subset->vertexCount);
            }
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame, indexSubset);
        }
    }

    int onSetVertexMeshDebugLua(lua_State *lua)
    {
        const int          top         = lua_gettop(lua);
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const unsigned int indexFrame  = top > 1 ? (unsigned int)luaL_checkinteger(lua, 2) - 1 : 0;
        const unsigned int indexSubset = top > 2 ? (unsigned int)luaL_checkinteger(lua, 3) - 1 : 0;
        const unsigned int indexVertex = top > 3 ? (unsigned int)luaL_checkinteger(lua, 4) - 1 : 0;
        const int          hasTable    = top > 4 ? lua_type(lua, 5) : 0;
        util::BUFFER_MESH_DEBUG *buffer = meshDebug->mesh.getFrameBuffer(indexFrame);
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (hasTable == LUA_TTABLE && buffer && subset)
        {
            VEC3 *pPosition = meshDebug->mesh.getPositionArray(indexFrame);
            VEC3 *pNormal   = meshDebug->mesh.getNormalArray(indexFrame);
            VEC2 *pUv       = meshDebug->mesh.getUvArray(indexFrame);
            if (indexVertex < static_cast<unsigned int>(subset->vertexCount))
            {
                int lenTable = lua_rawlen(lua, 5);
                if (lenTable <= 0) // hasn't array
                {
                    constexpr int      indexTable = 5;
                    const unsigned int indexRaw   = indexVertex + subset->vertexStart;
                    getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &pPosition[indexRaw].x);
                    getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &pPosition[indexRaw].y);
                    getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &pPosition[indexRaw].z);

                    if (pNormal)
                    {
                        getFieldPrimaryFromTable(lua, indexTable, "nx", LUA_TNUMBER, &pNormal[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "ny", LUA_TNUMBER, &pNormal[indexRaw].y);
                        getFieldPrimaryFromTable(lua, indexTable, "nz", LUA_TNUMBER, &pNormal[indexRaw].z);
                    }

                    getFieldPrimaryFromTable(lua, indexTable, "u", LUA_TNUMBER, &pUv[indexRaw].x);
                    getFieldPrimaryFromTable(lua, indexTable, "v", LUA_TNUMBER, &pUv[indexRaw].y);
                }
                else
                {
                    if (lenTable > subset->vertexCount)
                        lenTable = subset->vertexCount;
                    for (int ii = 0; ii < lenTable; ++ii)
                    {
                        constexpr int      indexTable = 6;
                        const unsigned int indexRaw   = indexVertex + subset->vertexStart + ii;
                        lua_rawgeti(lua, 5, (ii + 1));
                        getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &pPosition[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &pPosition[indexRaw].y);
                        getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &pPosition[indexRaw].z);

                        if (pNormal)
                        {
                            getFieldPrimaryFromTable(lua, indexTable, "nx", LUA_TNUMBER, &pNormal[indexRaw].x);
                            getFieldPrimaryFromTable(lua, indexTable, "ny", LUA_TNUMBER, &pNormal[indexRaw].y);
                            getFieldPrimaryFromTable(lua, indexTable, "nz", LUA_TNUMBER, &pNormal[indexRaw].z);
                        }

                        getFieldPrimaryFromTable(lua, indexTable, "u", LUA_TNUMBER, &pUv[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "v", LUA_TNUMBER, &pUv[indexRaw].y);
                        lua_pop(lua, 1);
                    }
                }
                return 0;
            }
            else
            {
                return lua_error_debug(lua, "\nindexVertex [%d] > vertexCount [%d]", indexVertex, subset->vertexCount);
            }
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
        }
    }

    int onAddVertexMeshDebugLua(lua_State *lua)
    {
        const int          top         = lua_gettop(lua);
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const unsigned int indexFrame  = top > 1 ? (unsigned int)luaL_checkinteger(lua, 2) - 1 : 0;
        const unsigned int indexSubset = top > 2 ? (unsigned int)luaL_checkinteger(lua, 3) - 1 : 0;
        const int          type4       = top > 3 ? lua_type(lua, 4) : LUA_TNIL;
        util::BUFFER_MESH_DEBUG *buffer = meshDebug->mesh.getFrameBuffer(indexFrame);
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (buffer && subset)
        {
            if (type4 == LUA_TNIL)
            {
                if (meshDebug->mesh.addVertex(indexFrame, indexSubset, 1))
                {
                    lua_pushboolean(lua, 1);
                    return 1;
                }
                return lua_error_debug(lua, "\nError on add vertex[indexFrame,indexSubset,vertex = {x,y,z,nx,ny,nz,u,v} | totalVertex]");
            }
            else if (type4 == LUA_TNUMBER)
            {
                const lua_Integer requested = luaL_checkinteger(lua, 4);
                if (requested < 0 || requested > INT32_MAX)
                    return luaL_error(lua, "vertex count must be between 0 and INT32_MAX");
                const auto totalVertex = static_cast<uint32_t>(requested);
                if (meshDebug->mesh.addVertex(indexFrame, indexSubset, totalVertex))
                {
                    lua_pushboolean(lua, 1);
                    return 1;
                }
                return lua_error_debug(lua, "\nError on add vertex[indexFrame,indexSubset,vertex = {x,y,z,nx,ny,nz,u,v} | totalVertex]");
            }
            else if (type4 == LUA_TTABLE)
            {
                int lenTable = lua_rawlen(lua, 4);
                const int vertexCount = subset->vertexCount; // before add vertex
                if (lenTable <= 0)                           // hasn't array
                {
                    if (meshDebug->mesh.addVertex(indexFrame, indexSubset, 1))
                    {
                        buffer = meshDebug->mesh.getFrameBuffer(indexFrame); // re-fetch after addVertex (may reallocate)
                        subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
                        VEC3 *             pPosition  = meshDebug->mesh.getPositionArray(indexFrame);
                        VEC3 *             pNormal    = meshDebug->mesh.getNormalArray(indexFrame);
                        VEC2 *             pUv        = meshDebug->mesh.getUvArray(indexFrame);
                        constexpr int      indexTable = 4;
                        const unsigned int indexRaw   = subset->vertexStart + vertexCount;
                        getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &pPosition[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &pPosition[indexRaw].y);
                        getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &pPosition[indexRaw].z);

                        if (pNormal)
                        {
                            getFieldPrimaryFromTable(lua, indexTable, "nx", LUA_TNUMBER, &pNormal[indexRaw].x);
                            getFieldPrimaryFromTable(lua, indexTable, "ny", LUA_TNUMBER, &pNormal[indexRaw].y);
                            getFieldPrimaryFromTable(lua, indexTable, "nz", LUA_TNUMBER, &pNormal[indexRaw].z);
                        }

                        getFieldPrimaryFromTable(lua, indexTable, "u", LUA_TNUMBER, &pUv[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "v", LUA_TNUMBER, &pUv[indexRaw].y);
                        lua_pushboolean(lua, 1);
                        return 1;
                    }
                    return lua_error_debug(lua,
                               "\nError on add vertex[indexFrame,indexSubset,vertex = {x,y,z,nx,ny,nz,u,v} | totalVertex]");
                }
                else if (meshDebug->mesh.addVertex(indexFrame, indexSubset, lenTable))
                {
                    buffer = meshDebug->mesh.getFrameBuffer(indexFrame); // re-fetch after addVertex (may reallocate)
                    subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
                    VEC3 *pPosition = meshDebug->mesh.getPositionArray(indexFrame);
                    VEC3 *pNormal   = meshDebug->mesh.getNormalArray(indexFrame);
                    VEC2 *pUv       = meshDebug->mesh.getUvArray(indexFrame);
                    for (int ii = 0; ii < lenTable; ++ii)
                    {
                        constexpr int indexTable = 5;
                        const unsigned int indexRaw   = subset->vertexStart + vertexCount + ii;
                        lua_rawgeti(lua, 4, (ii + 1));
                        getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &pPosition[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &pPosition[indexRaw].y);
                        getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &pPosition[indexRaw].z);

                        if (pNormal)
                        {
                            getFieldPrimaryFromTable(lua, indexTable, "nx", LUA_TNUMBER, &pNormal[indexRaw].x);
                            getFieldPrimaryFromTable(lua, indexTable, "ny", LUA_TNUMBER, &pNormal[indexRaw].y);
                            getFieldPrimaryFromTable(lua, indexTable, "nz", LUA_TNUMBER, &pNormal[indexRaw].z);
                        }

                        getFieldPrimaryFromTable(lua, indexTable, "u", LUA_TNUMBER, &pUv[indexRaw].x);
                        getFieldPrimaryFromTable(lua, indexTable, "v", LUA_TNUMBER, &pUv[indexRaw].y);
                        lua_pop(lua, 1);
                    }
                    lua_pushboolean(lua, 1);
                    return 1;
                }
            }
            return lua_error_debug(lua, "\nError on add vertex[indexFrame,indexSubset,vertex = {x,y,z,nx,ny,nz,u,v} | totalVertex]");
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame+1, indexSubset+1);
        }
    }

    int onGetIndexMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const unsigned int indexFrame  = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const unsigned int indexSubset = (unsigned int)luaL_checkinteger(lua, 3) - 1;
        util::BUFFER_MESH_DEBUG *buffer = meshDebug->mesh.getFrameBuffer(indexFrame);
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (buffer && subset)
        {
            uint16_t *indexArray = meshDebug->mesh.getIndexArray(indexFrame);
            if (indexArray)
            {
                lua_newtable(lua);
                const unsigned int s = (subset->indexCount + subset->indexStart);
                for (unsigned int i = subset->indexStart, j = 1; i < s; i++, ++j)
                {
                    const int indexRaw = indexArray[i] - subset->vertexStart;
                    lua_pushinteger(lua, indexRaw+1);
                    lua_rawseti(lua, -2, j);
                }
                return 1;
            }
            else
            {
                lua_pushnil(lua);
                return 1;
            }
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
        }
    }

    int onAddIndexMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame  = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const auto indexSubset = (unsigned int)luaL_checkinteger(lua, 3) - 1;
        const int          type        = lua_type(lua, 4);
        const unsigned int sTableIndex = type == LUA_TTABLE ? lua_rawlen(lua, 4) : 0;
        if (type != LUA_TTABLE)
        {
            return lua_error_debug(lua, "Expected table of index. current is not a table");
        }
        if (sTableIndex == 0)
        {
            return lua_error_debug(lua, "Expected table of full index. current len table[0] empty");
        }
        else
        {
            std::vector<unsigned short int> pIndex(sTableIndex);
            getArrayUintFromTable(lua, 4, const_cast<unsigned short int*>(pIndex.data()), sTableIndex);
            char strErrorOut[255] = "";
			for (unsigned int i=0; i < pIndex.size(); ++i)
			{
				pIndex[i] = pIndex[i] - 1;
			}
            if (!meshDebug->mesh.addIndex(indexFrame, indexSubset, pIndex.data(), sTableIndex, strErrorOut, (int)sizeof(strErrorOut)))
            {
                return lua_error_debug(lua, strErrorOut);
            }
            else
            {
                lua_pushboolean(lua, 1);
                return 1;
            }
        }
    }

    int onGetTextureNameMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame  = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const auto indexSubset = (unsigned int)luaL_checkinteger(lua, 3) - 1;
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (subset)
        {
            if (subset->texture.size())
                lua_pushstring(lua, subset->texture.c_str());
            else
                lua_pushnil(lua);
            return 1;
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame +1, indexSubset +1);
        }
    }

    int onSetTextureNameMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *   meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame  = (unsigned int)luaL_checkinteger(lua, 2) - 1;
        const auto indexSubset = (unsigned int)luaL_checkinteger(lua, 3) - 1;
        const char *       fileName    = lua_type(lua, 4) == LUA_TSTRING ? luaL_checkstring(lua, 4) : nullptr;
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (subset)
        {
            if (fileName && strlen(fileName))
            {
                subset->texture = fileName;
                util::addPath(fileName);
            }
            else
            {
                subset->texture.clear();
            }
            lua_pushboolean(lua, 1);
            return 1;
        }
        else
        {
            const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
            return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                            "indexFrame %d indexSubset %d",
                       static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
        }
    }

    int onPrepareNormalMapMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *author = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer frame = luaL_checkinteger(lua, 2);
        const lua_Integer subset = luaL_checkinteger(lua, 3);
        const char *name = luaL_optstring(lua, 4, "preserve");
        if (frame < 1 || subset < 1 || static_cast<uint64_t>(frame) > UINT32_MAX || static_cast<uint64_t>(subset) > UINT32_MAX)
            return lua_error_debug(lua, "Normal-map indices must be positive uint32 values");
        NORMAL_MAP_POLICY policy = NORMAL_MAP_POLICY::PRESERVE;
        if (strcmp(name, "generate") == 0) policy = NORMAL_MAP_POLICY::GENERATE;
        else if (strcmp(name, "import") == 0) policy = NORMAL_MAP_POLICY::IMPORT;
        else if (strcmp(name, "preserve") != 0)
            return lua_error_debug(lua, "Expected preparation policy [preserve|generate|import]");
        if (policy == NORMAL_MAP_POLICY::IMPORT) luaL_checktype(lua, 5, LUA_TTABLE);
        else if (!lua_isnoneornil(lua, 5))
            return lua_error_debug(lua, "Corner tangents are only accepted with import policy");
        const size_t count = policy == NORMAL_MAP_POLICY::IMPORT ? lua_rawlen(lua, 5) : 0;
        if (count > UINT32_MAX) return lua_error_debug(lua, "Too many corner tangents");
        NORMAL_MAP_REPORT report;
        char error[512] = {};
        bool ok = true;
        {
            std::vector<NORMAL_MAP_CORNER> corners;
            corners.reserve(count);
            for (size_t i = 0; ok && i < count; ++i)
            {
                lua_rawgeti(lua, 5, static_cast<lua_Integer>(i+1));
                if (!lua_istable(lua, -1)) { lua_pop(lua, 1); ok = false; break; }
                float values[4] = {};
                const char *fields[] = {"x", "y", "z", "sign"};
                for (int component = 0; component < 4; ++component)
                {
                    lua_getfield(lua, -1, fields[component]);
                    const double value = lua_tonumber(lua, -1);
                    if (lua_type(lua, -1) != LUA_TNUMBER || !std::isfinite(value) || std::abs(value) > FLT_MAX)
                        ok = false;
                    else values[component] = static_cast<float>(value);
                    lua_pop(lua, 1);
                }
                lua_pop(lua, 1);
                corners.push_back({values[0], values[1], values[2], values[3]});
            }
            if (ok)
                ok = author->mesh.prepareNormalMap(static_cast<uint32_t>(frame-1), static_cast<uint32_t>(subset-1),
                    policy, report, error, sizeof(error), corners.empty() ? nullptr : corners.data(), static_cast<uint32_t>(count));
            else snprintf(error, sizeof(error), "%s", "Each corner needs finite numeric x, y, z and sign fields");
        }
        if (!ok)
        {
            lua_pushnil(lua);
            lua_pushstring(lua, error);
            return 2;
        }
        lua_newtable(lua);
        lua_pushinteger(lua, report.batches); lua_setfield(lua, -2, "batches");
        lua_pushinteger(lua, report.vertices); lua_setfield(lua, -2, "vertices");
        lua_pushinteger(lua, report.unusableTriangles); lua_setfield(lua, -2, "unusableTriangles");
        lua_pushboolean(lua, report.reused); lua_setfield(lua, -2, "reused");
        return 1;
    }

    int onGetNormalMapCornersMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *author = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer frame = luaL_checkinteger(lua, 2), subset = luaL_checkinteger(lua, 3);
        if (frame < 1 || subset < 1 || static_cast<uint64_t>(frame) > UINT32_MAX || static_cast<uint64_t>(subset) > UINT32_MAX)
            return lua_error_debug(lua, "Normal-map indices must be positive uint32 values");
        uint32_t count = 0;
        char error[512] = {};
        const auto frameIndex = static_cast<uint32_t>(frame-1), subsetIndex = static_cast<uint32_t>(subset-1);
        if (!author->mesh.copyNormalMapCorners(frameIndex, subsetIndex, nullptr, 0, count, error, sizeof(error)))
        {
            lua_pushnil(lua); lua_pushstring(lua, error); return 2;
        }
        std::vector<NORMAL_MAP_CORNER> corners(count);
        if (!author->mesh.copyNormalMapCorners(frameIndex, subsetIndex, corners.data(), count, count, error, sizeof(error)))
        {
            lua_pushnil(lua); lua_pushstring(lua, error); return 2;
        }
        lua_createtable(lua, static_cast<int>(std::min<uint32_t>(count, INT_MAX)), 0);
        for (uint32_t i = 0; i < count; ++i)
        {
            const auto &t = corners[i];
            lua_createtable(lua, 0, 4);
            lua_pushnumber(lua, t.x); lua_setfield(lua, -2, "x");
            lua_pushnumber(lua, t.y); lua_setfield(lua, -2, "y");
            lua_pushnumber(lua, t.z); lua_setfield(lua, -2, "z");
            lua_pushnumber(lua, t.sign); lua_setfield(lua, -2, "sign");
            lua_rawseti(lua, -2, static_cast<lua_Integer>(i)+1);
        }
        return 1;
    }

    int onRemoveNormalMapMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *author = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, author->mesh.removeNormalMap());
        return 1;
    }

    int onHasNormalMapTangentsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *author = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, author->mesh.hasNormalMapTangents());
        return 1;
    }

    int onGetNormalMapSettingsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *author = getMeshDebugFromRawTable(lua, 1, 1);
        auto *mesh = &author->mesh;
        const lua_Integer frameArg = luaL_checkinteger(lua, 2);
        const lua_Integer subsetArg = luaL_checkinteger(lua, 3);
        if (frameArg < 1 || static_cast<uint64_t>(frameArg) > UINT32_MAX || subsetArg < 1 || static_cast<uint64_t>(subsetArg) > UINT32_MAX)
            return lua_error_debug(lua, "Normal-map frame/subset index out of range");
        const auto frame = static_cast<uint32_t>(frameArg - 1);
        const auto subset = static_cast<uint32_t>(subsetArg - 1);
        int greenSign = 1;
        float strength = 1;
        if (!mesh || !mesh->getNormalMapSettings(frame, subset, greenSign, strength))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_pushstring(lua, greenSign == 1 ? "+Y" : "-Y");
        lua_pushnumber(lua, strength);
        return 2;
    }

    int onSetNormalMapSettingsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *author = getMeshDebugFromRawTable(lua, 1, 1);
        auto *mesh = &author->mesh;
        const lua_Integer frameArg = luaL_checkinteger(lua, 2);
        const lua_Integer subsetArg = luaL_checkinteger(lua, 3);
        if (frameArg < 1 || static_cast<uint64_t>(frameArg) > UINT32_MAX || subsetArg < 1 || static_cast<uint64_t>(subsetArg) > UINT32_MAX)
            return lua_error_debug(lua, "Normal-map frame/subset index out of range");
        const auto frame = static_cast<uint32_t>(frameArg - 1);
        const auto subset = static_cast<uint32_t>(subsetArg - 1);
        const char *convention = luaL_checkstring(lua, 4);
        int greenSign = 1;
        if (strcmp(convention, "-Y") == 0) greenSign = -1;
        else if (strcmp(convention, "+Y") != 0)
            return lua_error_debug(lua, "Expected normal-map convention [+Y|-Y]");
        const lua_Number requestedStrength = luaL_checknumber(lua, 5);
        if (!std::isfinite(requestedStrength) || requestedStrength < 0 || requestedStrength > FLT_MAX)
            return lua_error_debug(lua, "Normal-map strength must be finite, non-negative and representable as float");
        const bool ok = mesh && mesh->setNormalMapSettings(frame, subset, greenSign, static_cast<float>(requestedStrength));
        lua_pushboolean(lua, ok);
        return 1;
    }

    int onGetMaterialTextureNameMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame = static_cast<unsigned int>(luaL_checkinteger(lua, 2) - 1);
        const auto indexSubset = static_cast<unsigned int>(luaL_checkinteger(lua, 3) - 1);
        uint16_t slotType = 0;
        if (!parseMaterialTextureSlotType(lua, 4, slotType))
            return lua_error_debug(lua, "Expected material texture slot type [normal|specular|emissive|mask]");
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (subset)
        {
            const auto *slot = findMaterialTextureSlot(subset, slotType);
            if (slot && slot->texture.size())
                lua_pushstring(lua, slot->texture.c_str());
            else
                lua_pushnil(lua);
            return 1;
        }
        const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
        return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                        "indexFrame %d indexSubset %d",
                   static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
    }

    int onSetMaterialTextureNameMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const auto indexFrame = static_cast<unsigned int>(luaL_checkinteger(lua, 2) - 1);
        const auto indexSubset = static_cast<unsigned int>(luaL_checkinteger(lua, 3) - 1);
        uint16_t slotType = 0;
        if (!parseMaterialTextureSlotType(lua, 4, slotType))
            return lua_error_debug(lua, "Expected material texture slot type [normal|specular|emissive|mask]");
        const char *fileName = lua_type(lua, 5) == LUA_TSTRING ? luaL_checkstring(lua, 5) : nullptr;
        util::SUBSET_DEBUG *subset = meshDebug->mesh.getSubset(indexFrame, indexSubset);
        if (subset)
        {
            auto *slot = findMaterialTextureSlot(subset, slotType);
            if (fileName && strlen(fileName))
            {
                if (slot == nullptr)
                {
                    util::MATERIAL_TEXTURE_SLOT_DEBUG newSlot;
                    newSlot.type = slotType;
                    newSlot.texture = fileName;
                    subset->materialTextureSlots.push_back(newSlot);
                }
                else
                {
                    slot->texture = fileName;
                }
                util::addPath(fileName);
            }
            else if (slot)
            {
                auto &slots = subset->materialTextureSlots;
                for (auto it = slots.begin(); it != slots.end(); ++it)
                {
                    if (it->type == slotType)
                    {
                        slots.erase(it);
                        break;
                    }
                }
            }
            lua_pushboolean(lua, 1);
            return 1;
        }
        const int tSubset = static_cast<int>(meshDebug->mesh.getTotalSubsets(indexFrame));
        return lua_error_debug(lua, "\nOut of bound[indexFrame(total %d),indexSubset(total %d)\n"
                        "indexFrame %d indexSubset %d",
                   static_cast<int>(meshDebug->mesh.getTotalFrames()), tSubset, indexFrame + 1, indexSubset + 1);
    }

    int onGetFxTextureMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const auto      indexAnim = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const char *    fileName  = meshDebug->mesh.getAnimationEffectTexture(indexAnim);
        if (fileName && fileName[0])
            lua_pushstring(lua, fileName);
        else
            lua_pushnil(lua);
        return 1;
    }

    int onSetFxTextureMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const auto      indexAnim = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const char *    fileName  = lua_type(lua, 3) == LUA_TSTRING ? luaL_checkstring(lua, 3) : nullptr;
        const bool      ret       = meshDebug->mesh.setAnimationEffectTexture(indexAnim, fileName);
        if (ret && fileName && strlen(fileName))
            util::addPath(fileName);
        if (!ret)
            return lua_error_debug(lua, "invalid animation index [%u]", indexAnim + 1);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onAddFrameDebugLua(lua_State *lua)
    {
        const int          top       = lua_gettop(lua);
        MESH_DEBUG_LUA *   meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const unsigned int stride    = top > 1 ? (unsigned int)luaL_checkinteger(lua, 2) : 3;
        unsigned int       ret       = meshDebug->mesh.addBuffer(stride);
        lua_pushinteger(lua, ret);
        return 1;
    }

    int onAddSubsetDebugLua(lua_State *lua)
    {
        const int          top       = lua_gettop(lua);
        MESH_DEBUG_LUA *   meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const unsigned int indexFrame = top > 1 ? (unsigned int)luaL_checkinteger(lua, 2) - 1 : meshDebug->mesh.getTotalFrames() - 1;
        unsigned int ret = meshDebug->mesh.addSubset(indexFrame);
        lua_pushinteger(lua, ret);
        return 1;
    }

    int onAddAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug        = getMeshDebugFromRawTable(lua, 1, 1);
        const char *    nameAnimation    = luaL_checkstring(lua, 2);
        const int       initialFrame     = luaL_checkinteger(lua, 3)-1;
        const int       finalFrame       = luaL_checkinteger(lua, 4)-1;
        const float     timeBetweenFrame = luaL_checknumber(lua, 5);
        const int       typeAnimation    = luaL_checkinteger(lua, 6);
        char            errorOut[255]    = "";
        const int       ret              = meshDebug->mesh.addAnimation(nameAnimation,
                                                                        initialFrame,
                                                                        finalFrame,
                                                                        timeBetweenFrame,
                                                                        typeAnimation,
                                                                        errorOut,
                                                                        (int)sizeof(errorOut));
        if (ret == 0)
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, ret);
        return 1;
    }

    int onCentralizeMeshDebugLua(lua_State *lua)
    {
        const int       top         = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const int       indexFrame  = top > 1 ? luaL_checkinteger(lua, 2) - 1 : -1;
        const int       indexSubset = top > 2 ? luaL_checkinteger(lua, 3) - 1 : -1;
        meshDebug->mesh.centralizeFrame(indexFrame, indexSubset);
        return 0;
    }

    int onCentralizeItselfMeshDebugLua(lua_State *lua)
    {
        const int       top         = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const int       indexFrame  = top > 1 ? luaL_checkinteger(lua, 2) - 1 : -1;
        const int       indexSubset = top > 2 ? luaL_checkinteger(lua, 3) - 1 : -1;
        meshDebug->mesh.centralizeFrameItself(indexFrame, indexSubset);
        return 0;
    }

    // rotateFrame(frame, ax, ay, az [,subset])  -- frame=0 means all; subset=0 means all; angles in degrees
    int onRotateFrameDebugLua(lua_State *lua)
    {
        const int       top         = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const int       frameArg    = top > 1 ? luaL_checkinteger(lua, 2) : 0;
        const int       indexFrame  = frameArg <= 0 ? -1 : frameArg - 1;
        const float     angleX      = top > 2 ? static_cast<float>(luaL_optnumber(lua, 3, 0.0)) : 0.0f;
        const float     angleY      = top > 3 ? static_cast<float>(luaL_optnumber(lua, 4, 0.0)) : 0.0f;
        const float     angleZ      = top > 4 ? static_cast<float>(luaL_optnumber(lua, 5, 0.0)) : 0.0f;
        const int       subsetArg   = top > 5 ? luaL_optinteger(lua, 6, 0) : 0;
        const int       indexSubset = subsetArg <= 0 ? -1 : subsetArg - 1;
        meshDebug->mesh.rotateFrame(indexFrame, indexSubset, angleX, angleY, angleZ);
        return 0;
    }

    // scaleFrame(frame, sx, sy, sz [,subset]) -- frame/subset=0 means all.
    int onScaleFrameDebugLua(lua_State *lua)
    {
        const int       top         = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const int       frameArg    = top > 1 ? luaL_checkinteger(lua, 2) : 0;
        const int       indexFrame  = frameArg <= 0 ? -1 : frameArg - 1;
        const float     sx          = top > 2 ? static_cast<float>(luaL_optnumber(lua, 3, 1.0)) : 1.0f;
        const float     sy          = top > 3 ? static_cast<float>(luaL_optnumber(lua, 4, 1.0)) : 1.0f;
        const float     sz          = top > 4 ? static_cast<float>(luaL_optnumber(lua, 5, 1.0)) : 1.0f;
        const int       subsetArg   = top > 5 ? luaL_optinteger(lua, 6, 0) : 0;
        const int       indexSubset = subsetArg <= 0 ? -1 : subsetArg - 1;
        meshDebug->mesh.scaleFrame(indexFrame, indexSubset, sx, sy, sz);
        return 0;
    }

    // scaleSkeletalAsset(scale) -- atomically scales geometry, canonical bind/clip translations,
    // bone display metadata, and physics bounds. Only a finite positive uniform factor is valid.
    int onScaleSkeletalAssetDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const float scale = static_cast<float>(luaL_checknumber(lua, 2));
        char errorOut[255] = "";
        if (!meshDebug->mesh.scaleSkeletalAsset(scale, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    // translateFrame(frame, dx, dy, dz [,subset])  -- frame=0 means all; subset=0 means all; values added to each vertex position
    int onTranslateFrameDebugLua(lua_State *lua)
    {
        const int       top         = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const int       frameArg    = top > 1 ? luaL_checkinteger(lua, 2) : 0;
        const int       indexFrame  = frameArg <= 0 ? -1 : frameArg - 1;
        const float     dx          = top > 2 ? static_cast<float>(luaL_optnumber(lua, 3, 0.0)) : 0.0f;
        const float     dy          = top > 3 ? static_cast<float>(luaL_optnumber(lua, 4, 0.0)) : 0.0f;
        const float     dz          = top > 4 ? static_cast<float>(luaL_optnumber(lua, 5, 0.0)) : 0.0f;
        const int       subsetArg   = top > 5 ? luaL_optinteger(lua, 6, 0) : 0;
        const int       indexSubset = subsetArg <= 0 ? -1 : subsetArg - 1;
        meshDebug->mesh.translateFrame(indexFrame, indexSubset, dx, dy, dz);
        return 0;
    }

    int onCheckMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug     = getMeshDebugFromRawTable(lua, 1, 1);
        char            strError[255] = "";
        bool            ret           = meshDebug->mesh.check(strError,sizeof(strError)-1);
        lua_pushboolean(lua, ret ? 1 : 0);
        lua_pushstring(lua, strError);
        return 2;
    }

    int onSetStrideMeshDebugLua(lua_State *lua)
    {
        const int       top        = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug  = getMeshDebugFromRawTable(lua, 1, 1);
        const int       stride     = luaL_checkinteger(lua, 2);
        const int       indexFrame = top > 2 ? luaL_checkinteger(lua, 3) -1 : -1;
        const int totalFrames      = static_cast<int>(meshDebug->mesh.getTotalFrames());
        if (stride != 2 && stride != 3)
            return lua_error_debug(lua, "Stride must be 3 or 2");
        if (indexFrame < 0)
        {
            for (int i = 0; i < totalFrames; ++i)
            {
                util::BUFFER_MESH_DEBUG *bufferCurrent = meshDebug->mesh.getFrameBuffer(static_cast<uint32_t>(i));
                bufferCurrent->headerFrame.stride      = stride;
            }
        }
        else if (indexFrame < totalFrames)
        {
            util::BUFFER_MESH_DEBUG *bufferCurrent = meshDebug->mesh.getFrameBuffer(static_cast<uint32_t>(indexFrame));
            bufferCurrent->headerFrame.stride      = stride;
        }
        else
        {
            return lua_error_debug(lua, "Index frame invalid [%d/%d]",top > 2 ? indexFrame + 1 : indexFrame, totalFrames);
        }
        return 0;
    }

    int onGetStrideMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug  = getMeshDebugFromRawTable(lua, 1, 1);
        const int       top        = lua_gettop(lua);
        const int       indexFrame = top > 1 ? luaL_checkinteger(lua, 2) - 1 : 0;
        const int totalFrames      = static_cast<int>(meshDebug->mesh.getTotalFrames());
        if (indexFrame >= 0 && indexFrame < totalFrames)
        {
            util::BUFFER_MESH_DEBUG *bufferCurrent = meshDebug->mesh.getFrameBuffer(static_cast<uint32_t>(indexFrame));
            lua_pushinteger(lua, bufferCurrent->headerFrame.stride);
            return 1;
        }
        return lua_error_debug(lua, "Index frame invalid [%d/%d]", top > 1 ? indexFrame + 1 : indexFrame, totalFrames);
    }

    int onEnableNormalsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug               = getMeshDebugFromRawTable(lua, 1, 1);
        const int       enable                  = lua_toboolean(lua, 2);
        meshDebug->mesh.setHasNormal(enable ? HAS_NOR_IN_FILE : HAS_NOR_NO);
        return 0;
    }

    int onRemoveNormalsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        meshDebug->mesh.removeNormals();
        return 0;
    }

    int onRemoveFrameDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *  meshDebug  = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t    indexFrame = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        meshDebug->mesh.removeBuffer(indexFrame);
        return 0;
    }

    int onRemoveSubsetDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug    = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t  indexFrame   = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t  indexSubset  = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        meshDebug->mesh.removeSubset(indexFrame, indexSubset);
        return 0;
    }

    int onMoveSubsetUpDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug   = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer frame     = luaL_checkinteger(lua, 2);
        const lua_Integer subset    = luaL_checkinteger(lua, 3);
        const bool moved = frame > 0 && subset > 1 &&
                           meshDebug->mesh.moveSubsetUp(static_cast<uint32_t>(frame - 1),
                                                        static_cast<uint32_t>(subset - 1));
        lua_pushboolean(lua, moved ? 1 : 0);
        return 1;
    }

    int onMergeSubsetsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer frame = luaL_checkinteger(lua, 2);
        luaL_checktype(lua, 3, LUA_TTABLE);
        std::vector<uint32_t> subsetIndices;
        const lua_Integer total = static_cast<lua_Integer>(lua_rawlen(lua, 3));
        subsetIndices.reserve(static_cast<size_t>(total));
        for (lua_Integer i = 1; i <= total; ++i)
        {
            lua_rawgeti(lua, 3, i);
            const lua_Integer subset = luaL_checkinteger(lua, -1);
            lua_pop(lua, 1);
            if (subset <= 0)
                return luaL_error(lua, "Subset indices must be one-based positive integers");
            subsetIndices.push_back(static_cast<uint32_t>(subset - 1));
        }
        const bool merged = frame > 0 && meshDebug->mesh.mergeSubsets(
            static_cast<uint32_t>(frame - 1), subsetIndices);
        lua_pushboolean(lua, merged ? 1 : 0);
        return 1;
    }

    int onCopyFrameFromDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug    = getMeshDebugFromRawTable(lua, 1, 1);
        MESH_DEBUG_LUA *srcDebug     = getMeshDebugFromRawTable(lua, 1, 2);
        const uint32_t  srcFrameIdx  = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t  ret          = meshDebug->mesh.copyBufferFrom(srcDebug->mesh, srcFrameIdx);
        lua_pushinteger(lua, static_cast<lua_Integer>(ret));
        return 1;
    }

    int onCopySubsetFromDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug    = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t  targetFrame  = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        MESH_DEBUG_LUA *srcDebug     = getMeshDebugFromRawTable(lua, 1, 3);
        const uint32_t  srcFrame     = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        const uint32_t  srcSubset    = static_cast<uint32_t>(luaL_checkinteger(lua, 5) - 1);
        const uint32_t  ret          = meshDebug->mesh.copySubsetFrom(targetFrame, srcDebug->mesh, srcFrame, srcSubset);
        lua_pushinteger(lua, static_cast<lua_Integer>(ret));
        return 1;
    }

    int onCopySubsetFromRigidDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer targetFrameValue = luaL_checkinteger(lua, 2);
        MESH_DEBUG_LUA *srcDebug = getMeshDebugFromRawTable(lua, 1, 3);
        const lua_Integer srcFrameValue = luaL_checkinteger(lua, 4);
        const lua_Integer srcSubsetValue = luaL_checkinteger(lua, 5);
        const lua_Integer targetBoneValue = luaL_checkinteger(lua, 6);
        if (targetFrameValue <= 0 || srcFrameValue <= 0 || srcSubsetValue <= 0 || targetBoneValue <= 0)
            return luaL_error(lua, "Mesh Debug frame, subset, and bone indices must be one-based positive integers");

        char errorOut[255] = "";
        const uint32_t ret = meshDebug->mesh.copySubsetFromRigid(
            static_cast<uint32_t>(targetFrameValue - 1), srcDebug->mesh,
            static_cast<uint32_t>(srcFrameValue - 1), static_cast<uint32_t>(srcSubsetValue - 1),
            static_cast<uint32_t>(targetBoneValue - 1), errorOut, static_cast<int>(sizeof(errorOut)));
        if (ret == 0)
        {
            lua_pushnil(lua);
            lua_pushstring(lua, errorOut[0] ? errorOut : "rigid subset import failed");
            return 2;
        }
        lua_pushinteger(lua, static_cast<lua_Integer>(ret));
        return 1;
    }

    int onCopySubsetFromUnskinnedDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer targetFrameValue = luaL_checkinteger(lua, 2);
        MESH_DEBUG_LUA *srcDebug = getMeshDebugFromRawTable(lua, 1, 3);
        const lua_Integer srcFrameValue = luaL_checkinteger(lua, 4);
        const lua_Integer srcSubsetValue = luaL_checkinteger(lua, 5);
        if (targetFrameValue <= 0 || srcFrameValue <= 0 || srcSubsetValue <= 0)
            return luaL_error(lua, "Mesh Debug frame and subset indices must be one-based positive integers");

        char errorOut[255] = "";
        const uint32_t ret = meshDebug->mesh.copySubsetFromUnskinned(
            static_cast<uint32_t>(targetFrameValue - 1), srcDebug->mesh,
            static_cast<uint32_t>(srcFrameValue - 1), static_cast<uint32_t>(srcSubsetValue - 1),
            errorOut, static_cast<int>(sizeof(errorOut)));
        if (ret == 0)
        {
            lua_pushnil(lua);
            lua_pushstring(lua, errorOut[0] ? errorOut : "unskinned subset import failed");
            return 2;
        }
        lua_pushinteger(lua, static_cast<lua_Integer>(ret));
        return 1;
    }

    int onRemoveAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t  index     = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        meshDebug->mesh.removeAnimation(index);
        return 0;
    }

    int onAddNormalsMeshDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        meshDebug->mesh.addNormals();
        return 0;
    }

    int onEnableUvMeshDebugLua(lua_State *lua)
    {
        const int       top              = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug        = getMeshDebugFromRawTable(lua, 1, 1);
        const int       enable           = lua_toboolean(lua, 2);
        const int       enableFirstFrame = top > 2 ? lua_toboolean(lua, 3) : 0;
        if (enable)
        {
            if (enableFirstFrame)
                meshDebug->mesh.setHasTexture(HAS_TEX_FIRST_FRAME);
            else
                meshDebug->mesh.setHasTexture(HAS_TEX_EACH_FRAME);
        }
        else
        {
            meshDebug->mesh.setHasTexture(HAS_TEX_NO);
        }
        return 0;
    }

    void fillEffect(const EFFECT_SHADER* fx,const char* textureAnimationEffect,util::INFO_SHADER_DATA** dataInfoShader)
    {
        if(fx->getCurrentShader())
        {
            const unsigned int sTexStage2    = textureAnimationEffect ? static_cast<unsigned int>(strlen(textureAnimationEffect)): 0;
            const unsigned int sizeFileName  = static_cast<unsigned int>(fx->getCurrentShader()->fileName.size());
            const unsigned int totalVar      = fx->getCurrentShader()->getTotalVar();
            const unsigned int sizeArrayVarInBytes = totalVar * 4;
            auto dataInfo = new util::INFO_SHADER_DATA(sizeArrayVarInBytes,
                (short)(sizeFileName ? sizeFileName + 1 : 0),
                (short)(sTexStage2   ? sTexStage2   + 1 : 0));
            *dataInfoShader     = (dataInfo);
            dataInfo->typeAnimation    = fx->getTypeAnim();
            dataInfo->timeAnimation    = fx->getTimeAnimation();
            if(sizeFileName)
                strncpy(dataInfo->fileNameShader,fx->getCurrentShader()->fileName.c_str(),sizeFileName + 1);
            if(sTexStage2)
                strncpy(dataInfo->fileNameTextureStage2,textureAnimationEffect,sTexStage2 + 1);
            for(unsigned int k=0; k < totalVar; ++k)
            {
                const int index       = k * 4;
                VAR_SHADER* var       = fx->getCurrentShader()->getVar(k);
                memcpy(&dataInfo->min[index],var->min,sizeof(var->min));
                memcpy(&dataInfo->max[index],var->max,sizeof(var->max));
                dataInfo->typeVars[k] = var->typeVar;
            }
        }
    }

    int onCopyAnimationsFromMeshLua(lua_State *lua)
    {
        const int       top              = lua_gettop(lua);
        MESH_DEBUG_LUA *meshDebug        = getMeshDebugFromRawTable(lua, 1, 1);
        if(top < 2)
        {
            return lua_error_debug(lua, "expected mesh with shader modified..");
        }
        else
        {
            RENDERIZABLE *renderizable          = nullptr;
            ANIMATION_MANAGER *animations       = getAnimationManagerFromRawTable(lua,1,2,&renderizable);
            auto* shaderStep                    = renderizable->getFx();
            if(verifyDynamicCast(lua, shaderStep, __LINE__, __FILE__) != 1)
                return 0;
            if(animations->getTotalAnimation() == 0)
            {
                PRINT_IF_DEBUG("there is no animation in the mesh!");
            }
            if (renderizable->getTypeClass() == TYPE_CLASS_PARTICLE)
            {
                auto* particle = static_cast<PARTICLE*>(renderizable);
                if (particle)
                {
					auto* lsParticleInfo = new std::vector<util::STAGE_PARTICLE*>();
					meshDebug->mesh.replaceDetailInfo(lsParticleInfo);
                    for (unsigned int i = 0; i < particle->getTotalStage(); ++i)
                    {
                        util::STAGE_PARTICLE* stage = particle->getStageParticle(i);
                        auto  nStage = new util::STAGE_PARTICLE(stage);
                        lsParticleInfo->push_back(nStage);
                    }
                }
            }
            meshDebug->mesh.clearBlendOperations();
            meshDebug->mesh.resizeBlendOperations(animations->getTotalAnimation());

            for (unsigned int i=0; i < animations->getTotalAnimation(); ++i)
            {
                ANIMATION* anim             = animations->getAnimation(i);
                FX &fx                      = anim->getFx();
                const char* textureAnimationEffect = fx.textureAnimationEffect ? fx.textureAnimationEffect->getFileNameTexture() : nullptr;

                util::INFO_ANIMATION::INFO_HEADER_ANIM* infoHead = meshDebug->mesh.getAnimationHeader(i);
                if(infoHead == nullptr && i == meshDebug->mesh.getTotalAnimationHeaders())
                {
                    infoHead = new util::INFO_ANIMATION::INFO_HEADER_ANIM();
                    auto headerAnim = new util::HEADER_ANIMATION();
                    meshDebug->mesh.appendAnimationHeader(infoHead);
                    infoHead->headerAnim = headerAnim;
                    strncpy(headerAnim->nameAnimation,anim->getNameAnimation(),sizeof(headerAnim->nameAnimation));
                    headerAnim->typeAnimation = anim->getType();
                    headerAnim->timeBetweenFrame = anim->getIntervalChangeFrame();
                }
                if(infoHead)
                {
                    if(infoHead->effectShader)
                        delete infoHead->effectShader;
                    infoHead->effectShader = nullptr;
                    util::HEADER_ANIMATION *headerAnim  = infoHead->headerAnim;
					headerAnim->hasShaderEffect = 1;
                    headerAnim->blendState        = static_cast<unsigned short int>(anim->getBlendState());
                    meshDebug->mesh.setBlendOperation(i, fx.blendOperation);

                    if(fx.fxPS->getCurrentShader())
                    {
                        infoHead->effectShader = new util::INFO_FX();
                        infoHead->effectShader->blendOperation = fx.blendOperation;
                        infoHead->effectShader->setTextureAnimationEffectFileName(textureAnimationEffect);
                        fillEffect(fx.fxPS,textureAnimationEffect,&infoHead->effectShader->dataPS);
                    }
                    if(fx.fxVS->getCurrentShader())
                    {
                        if(infoHead->effectShader == nullptr)
                        {
                            infoHead->effectShader = new util::INFO_FX();
                            infoHead->effectShader->blendOperation = fx.blendOperation;
                        }
                        infoHead->effectShader->setTextureAnimationEffectFileName(textureAnimationEffect);
                        fillEffect(fx.fxVS,textureAnimationEffect,&infoHead->effectShader->dataVS);
                    }
                }
            }
        }
        lua_pushboolean(lua,1);
        return 1;
    }


    int onUpdateAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug        = getMeshDebugFromRawTable(lua, 1, 1);
        const int       index            = luaL_checkinteger(lua, 2)-1;
        const char *    nameAnimation    = luaL_checkstring(lua, 3);
        const int       initialFrame     = luaL_checkinteger(lua, 4)-1;
        const int       finalFrame       = luaL_checkinteger(lua, 5)-1;
        const float     timeBetweenFrame = luaL_checknumber(lua, 6);
        const int       typeAnimation    = luaL_checkinteger(lua, 7);
        char            errorOut[255]    = "";

        const bool       ret              = meshDebug->mesh.updateAnimation(index,nameAnimation,
                                                                        initialFrame,
                                                                        finalFrame,
                                                                        timeBetweenFrame,
                                                                        typeAnimation,
                                                                        errorOut,
                                                                        sizeof(errorOut)-1);
        if (ret == false)
            lua_print_line(lua,TYPE_LOG_ERROR,"%s", errorOut);
        lua_pushboolean(lua,ret ? 1 : 0);
        return 1;
    }


    int onGetDetailAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug        = getMeshDebugFromRawTable(lua, 1, 1);
        const int       index            = luaL_checkinteger(lua, 2)-1;

        const util::INFO_ANIMATION::INFO_HEADER_ANIM * head = meshDebug->mesh.getAnim(index);
        if (head == nullptr || head->headerAnim == nullptr)
        {
            lua_print_line(lua,TYPE_LOG_ERROR,"invalid index or no animation");
            lua_pushnil(lua);
            return 1;
        }
        lua_pushstring(lua,head->headerAnim->nameAnimation);
        lua_pushinteger(lua,static_cast<lua_Integer>(head->headerAnim->initialFrame+1));
        lua_pushinteger(lua,static_cast<lua_Integer>(head->headerAnim->finalFrame+1));
        lua_pushnumber(lua,head->headerAnim->timeBetweenFrame);
        lua_pushinteger(lua,static_cast<lua_Integer>(head->headerAnim->typeAnimation));
        return 5;
    }

    int onGetTotalArticulatedPartsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalArticulatedParts()));
        return 1;
    }

    int onGetArticulatedPartDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const int index = static_cast<int>(luaL_checkinteger(lua, 2)) - 1;
        const util::ARTICULATED_PART_V11 *part = index >= 0
            ? meshDebug->mesh.getArticulatedPart(static_cast<uint32_t>(index)) : nullptr;
        if (!part)
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_pushinteger(lua, static_cast<lua_Integer>(part->partId));
        lua_pushinteger(lua, static_cast<lua_Integer>(part->frameIndex + 1));
        lua_pushinteger(lua, static_cast<lua_Integer>(part->subsetIndex + 1));
        lua_pushstring(lua, part->name.c_str());
        lua_pushnumber(lua, part->pivotX); lua_pushnumber(lua, part->pivotY); lua_pushnumber(lua, part->pivotZ);
        lua_pushnumber(lua, part->pivotQX); lua_pushnumber(lua, part->pivotQY);
        lua_pushnumber(lua, part->pivotQZ); lua_pushnumber(lua, part->pivotQW);
        lua_pushinteger(lua, static_cast<lua_Integer>(part->parentPartId));
        return 12;
    }

    int onInitializeArticulatedPartsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.initializeArticulatedParts()));
        return 1;
    }

    int onRemoveArticulatedPartsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.removeArticulatedParts()));
        return 1;
    }

    int onAddArticulatedPartDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint64_t partId = static_cast<uint64_t>(luaL_checkinteger(lua, 2));
        const uint32_t frame = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t subset = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        const char *name = luaL_optstring(lua, 5, "");
        const float px = static_cast<float>(luaL_optnumber(lua, 6, 0.0));
        const float py = static_cast<float>(luaL_optnumber(lua, 7, 0.0));
        const float pz = static_cast<float>(luaL_optnumber(lua, 8, 0.0));
        const float qx = static_cast<float>(luaL_optnumber(lua, 9, 0.0));
        const float qy = static_cast<float>(luaL_optnumber(lua, 10, 0.0));
        const float qz = static_cast<float>(luaL_optnumber(lua, 11, 0.0));
        const float qw = static_cast<float>(luaL_optnumber(lua, 12, 1.0));
        const uint64_t parent = static_cast<uint64_t>(luaL_optinteger(lua, 13, 0));
        char errorOut[255] = "";
        const int ret = meshDebug->mesh.addArticulatedPart(partId, frame, subset, name, px, py, pz,
                                                            qx, qy, qz, qw, parent, errorOut, sizeof(errorOut));
        if (ret == 0)
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, ret);
        return 1;
    }

    int onRemoveArticulatedAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t index = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeArticulatedAnimation(index, errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onUpdateArticulatedPartDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t index = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const char *name = luaL_optstring(lua, 3, "");
        const float px = static_cast<float>(luaL_optnumber(lua, 4, 0.0));
        const float py = static_cast<float>(luaL_optnumber(lua, 5, 0.0));
        const float pz = static_cast<float>(luaL_optnumber(lua, 6, 0.0));
        const float qx = static_cast<float>(luaL_optnumber(lua, 7, 0.0));
        const float qy = static_cast<float>(luaL_optnumber(lua, 8, 0.0));
        const float qz = static_cast<float>(luaL_optnumber(lua, 9, 0.0));
        const float qw = static_cast<float>(luaL_optnumber(lua, 10, 1.0));
        const uint64_t parent = static_cast<uint64_t>(luaL_optinteger(lua, 11, 0));
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateArticulatedPart(index, name, px, py, pz, qx, qy, qz, qw,
                                                   parent, errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onGetTotalArticulatedAnimationsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalArticulatedAnimations()));
        return 1;
    }

    int onGetArticulatedAnimationNameDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t index = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const char *name = meshDebug->mesh.getArticulatedAnimationName(index);
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onGetArticulatedAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t index = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const char *name = nullptr;
        float duration = 0.0f, speed = 1.0f;
        int priority = 0;
        bool loop = false;
        uint8_t blendMode = util::ARTICULATED_BLEND_ABSOLUTE;
        if (!meshDebug->mesh.getArticulatedAnimation(
                index, &name, &duration, &speed, &priority, &loop, &blendMode))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_pushstring(lua, name);
        lua_pushnumber(lua, duration);
        lua_pushnumber(lua, speed);
        lua_pushinteger(lua, priority);
        lua_pushboolean(lua, loop ? 1 : 0);
        lua_pushinteger(lua, static_cast<lua_Integer>(blendMode));
        return 6;
    }

    int onGetTotalArticulatedTracksDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalArticulatedTracks(animation)));
        return 1;
    }

    int onUpdateArticulatedAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t index = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const char *name = luaL_checkstring(lua, 3);
        const float duration = static_cast<float>(luaL_optnumber(lua, 4, 0.0));
        const float speed = static_cast<float>(luaL_optnumber(lua, 5, 1.0));
        const int priority = static_cast<int>(luaL_optinteger(lua, 6, 0));
        const bool loop = lua_isnoneornil(lua, 7) ? true : lua_toboolean(lua, 7) != 0;
        const uint8_t blendMode = static_cast<uint8_t>(
            luaL_optinteger(lua, 8, util::ARTICULATED_BLEND_ABSOLUTE));
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateArticulatedAnimation(
                index, name, duration, speed, priority, loop, blendMode,
                                                        errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onGetArticulatedTrackDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        uint64_t partId = 0; uint8_t mask = 0; uint32_t keyCount = 0;
        if (!meshDebug->mesh.getArticulatedTrack(animation, track, &partId, &mask, &keyCount))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_pushinteger(lua, static_cast<lua_Integer>(partId));
        lua_pushinteger(lua, static_cast<lua_Integer>(mask));
        lua_pushinteger(lua, static_cast<lua_Integer>(keyCount));
        return 3;
    }

    int onGetArticulatedKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t keyIndex = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        float time = 0.0f, px = 0.0f, py = 0.0f, pz = 0.0f;
        float qx = 0.0f, qy = 0.0f, qz = 0.0f, qw = 1.0f;
        float sx = 1.0f, sy = 1.0f, sz = 1.0f;
        uint8_t easing = util::ARTICULATED_EASING_LINEAR;
        float bezierX1 = 0.25f, bezierY1 = 0.25f;
        float bezierX2 = 0.75f, bezierY2 = 0.75f;
        float rotationEulerX = 0.0f, rotationEulerY = 0.0f, rotationEulerZ = 0.0f;
        bool hasRotationEuler = false;
        if (!meshDebug->mesh.getArticulatedKey(animation, track, keyIndex, &time, &px, &py, &pz,
                                               &qx, &qy, &qz, &qw, &sx, &sy, &sz, &easing,
                                               &bezierX1, &bezierY1, &bezierX2, &bezierY2,
                                               &rotationEulerX, &rotationEulerY, &rotationEulerZ,
                                               &hasRotationEuler))
        {
            lua_pushnil(lua);
            return 1;
        }
        lua_pushnumber(lua, time);
        lua_pushnumber(lua, px); lua_pushnumber(lua, py); lua_pushnumber(lua, pz);
        lua_pushnumber(lua, qx); lua_pushnumber(lua, qy); lua_pushnumber(lua, qz); lua_pushnumber(lua, qw);
        lua_pushnumber(lua, sx); lua_pushnumber(lua, sy); lua_pushnumber(lua, sz);
        lua_pushinteger(lua, static_cast<lua_Integer>(easing));
        lua_pushnumber(lua, bezierX1); lua_pushnumber(lua, bezierY1);
        lua_pushnumber(lua, bezierX2); lua_pushnumber(lua, bezierY2);
        lua_pushnumber(lua, rotationEulerX);
        lua_pushnumber(lua, rotationEulerY);
        lua_pushnumber(lua, rotationEulerZ);
        lua_pushboolean(lua, hasRotationEuler ? 1 : 0);
        return 20;
    }

    int onAddArticulatedAnimationDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const float duration = static_cast<float>(luaL_optnumber(lua, 3, 0.0));
        const float speed = static_cast<float>(luaL_optnumber(lua, 4, 1.0));
        const int priority = static_cast<int>(luaL_optinteger(lua, 5, 0));
        const bool loop = lua_isnoneornil(lua, 6) ? true : lua_toboolean(lua, 6) != 0;
        const uint8_t blendMode = static_cast<uint8_t>(
            luaL_optinteger(lua, 7, util::ARTICULATED_BLEND_ABSOLUTE));
        char errorOut[255] = "";
        const int ret = meshDebug->mesh.addArticulatedAnimation(
            name, duration, speed, priority, loop, blendMode, errorOut, sizeof(errorOut));
        if (ret == 0) return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, ret);
        return 1;
    }

    int onAddArticulatedTrackDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint64_t partId = static_cast<uint64_t>(luaL_checkinteger(lua, 3));
        const uint8_t mask = static_cast<uint8_t>(luaL_checkinteger(lua, 4));
        char errorOut[255] = "";
        const int ret = meshDebug->mesh.addArticulatedTrack(animation, partId, mask, errorOut, sizeof(errorOut));
        if (ret == 0) return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, ret);
        return 1;
    }

    int onAddArticulatedKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const float time = static_cast<float>(luaL_checknumber(lua, 4));
        const float px = static_cast<float>(luaL_optnumber(lua, 5, 0.0));
        const float py = static_cast<float>(luaL_optnumber(lua, 6, 0.0));
        const float pz = static_cast<float>(luaL_optnumber(lua, 7, 0.0));
        const float qx = static_cast<float>(luaL_optnumber(lua, 8, 0.0));
        const float qy = static_cast<float>(luaL_optnumber(lua, 9, 0.0));
        const float qz = static_cast<float>(luaL_optnumber(lua, 10, 0.0));
        const float qw = static_cast<float>(luaL_optnumber(lua, 11, 1.0));
        const float sx = static_cast<float>(luaL_optnumber(lua, 12, 1.0));
        const float sy = static_cast<float>(luaL_optnumber(lua, 13, 1.0));
        const float sz = static_cast<float>(luaL_optnumber(lua, 14, 1.0));
        char errorOut[255] = "";
        if (!meshDebug->mesh.addArticulatedKey(animation, track, time, px, py, pz, qx, qy, qz, qw,
                                               sx, sy, sz, errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onSetArticulatedTrackChannelsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint8_t channelMask = static_cast<uint8_t>(luaL_checkinteger(lua, 4));
        char errorOut[255] = "";
        if (!meshDebug->mesh.setArticulatedTrackChannels(
                animation, track, channelMask, errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onSetArticulatedKeyEulerDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const float time = static_cast<float>(luaL_checknumber(lua, 4));
        const float eulerX = static_cast<float>(luaL_checknumber(lua, 5));
        const float eulerY = static_cast<float>(luaL_checknumber(lua, 6));
        const float eulerZ = static_cast<float>(luaL_checknumber(lua, 7));
        char errorOut[255] = "";
        if (!meshDebug->mesh.setArticulatedKeyEuler(animation, track, time, eulerX, eulerY, eulerZ,
                                                    errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onSetArticulatedKeyEasingDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t key = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        const uint8_t easing = static_cast<uint8_t>(luaL_checkinteger(lua, 5));
        char errorOut[255] = "";
        if (!meshDebug->mesh.setArticulatedKeyEasing(animation, track, key, easing,
                                                     errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onSetArticulatedKeyBezierDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t key = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        const float x1 = static_cast<float>(luaL_checknumber(lua, 5));
        const float y1 = static_cast<float>(luaL_checknumber(lua, 6));
        const float x2 = static_cast<float>(luaL_checknumber(lua, 7));
        const float y2 = static_cast<float>(luaL_checknumber(lua, 8));
        char errorOut[255] = "";
        if (!meshDebug->mesh.setArticulatedKeyBezier(animation, track, key, x1, y1, x2, y2,
                                                     errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onUpdateArticulatedKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t key = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        const float time = static_cast<float>(luaL_checknumber(lua, 5));
        const float px = static_cast<float>(luaL_optnumber(lua, 6, 0.0));
        const float py = static_cast<float>(luaL_optnumber(lua, 7, 0.0));
        const float pz = static_cast<float>(luaL_optnumber(lua, 8, 0.0));
        const float qx = static_cast<float>(luaL_optnumber(lua, 9, 0.0));
        const float qy = static_cast<float>(luaL_optnumber(lua, 10, 0.0));
        const float qz = static_cast<float>(luaL_optnumber(lua, 11, 0.0));
        const float qw = static_cast<float>(luaL_optnumber(lua, 12, 1.0));
        const float sx = static_cast<float>(luaL_optnumber(lua, 13, 1.0));
        const float sy = static_cast<float>(luaL_optnumber(lua, 14, 1.0));
        const float sz = static_cast<float>(luaL_optnumber(lua, 15, 1.0));
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateArticulatedKey(animation, track, key, time, px, py, pz,
                                                  qx, qy, qz, qw, sx, sy, sz,
                                                  errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onRemoveArticulatedKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t animation = static_cast<uint32_t>(luaL_checkinteger(lua, 2) - 1);
        const uint32_t track = static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1);
        const uint32_t key = static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1);
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeArticulatedKey(animation, track, key, errorOut, sizeof(errorOut)))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }


    namespace
    {
        void pushSkeletonBindMatrix(lua_State *lua, const MATRIX &matrix)
        {
            lua_createtable(lua, 16, 0);
            for (int index = 0; index < 16; ++index)
            {
                lua_pushnumber(lua, matrix.p[index]);
                lua_rawseti(lua, -2, index + 1);
            }
        }

        void pushSkeletonBindVector(lua_State *lua, const VEC3 &value)
        {
            lua_createtable(lua, 0, 3);
            lua_pushnumber(lua, value.x); lua_setfield(lua, -2, "x");
            lua_pushnumber(lua, value.y); lua_setfield(lua, -2, "y");
            lua_pushnumber(lua, value.z); lua_setfield(lua, -2, "z");
        }

        void pushSkeletonBindId(lua_State *lua, const uint64_t id, const char *field)
        {
            char text[17] = "";
            snprintf(text, sizeof(text), "%016llx", static_cast<unsigned long long>(id));
            lua_pushstring(lua, text);
            lua_setfield(lua, -2, field);
        }
    }

    int onGetSkeletonBindReportDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const bool includeDependencyImpact = lua_gettop(lua) < 2 || lua_toboolean(lua, 2) != 0;
        SKELETON_BIND_SUMMARY summary;
        if (!meshDebug->mesh.getSkeletonBindSummary(summary))
        {
            lua_pushnil(lua);
            return 1;
        }

        lua_createtable(lua, 0, 7);
        lua_pushboolean(lua, summary.valid); lua_setfield(lua, -2, "valid");
        lua_pushinteger(lua, summary.boneCount); lua_setfield(lua, -2, "boneCount");
        lua_pushinteger(lua, summary.diagnosticCount); lua_setfield(lua, -2, "diagnosticCount");
        lua_pushinteger(lua, summary.animationClipCount); lua_setfield(lua, -2, "animationClipCount");
        lua_pushboolean(lua, summary.canonical);
        lua_setfield(lua, -2, "canonical");
        lua_pushnumber(lua, summary.maximumReconstructionError);
        lua_setfield(lua, -2, "maximumReconstructionError");
        lua_pushnumber(lua, summary.maximumBindIdentityError);
        lua_setfield(lua, -2, "maximumBindIdentityError");

        lua_createtable(lua, static_cast<int>(summary.boneCount), 0);
        for (uint32_t index = 0; index < summary.boneCount; ++index)
        {
            SKELETON_BIND_BONE_INFO bone;
            if (!meshDebug->mesh.getSkeletonBindBone(index, bone, includeDependencyImpact))
                continue;
            lua_createtable(lua, 0, 18);
            lua_pushinteger(lua, bone.sourceIndex + 1); lua_setfield(lua, -2, "sourceIndex");
            const char *boneName = meshDebug->mesh.getSkeletonBindBoneName(index);
            lua_pushstring(lua, boneName ? boneName : ""); lua_setfield(lua, -2, "name");
            pushSkeletonBindId(lua, bone.boneId, "boneId");
            pushSkeletonBindId(lua, bone.parentBoneId, "parentBoneId");
            lua_pushinteger(lua, bone.parentIndex + 1); lua_setfield(lua, -2, "parentIndex");
            pushSkeletonBindVector(lua, bone.localTranslation); lua_setfield(lua, -2, "localTranslation");
            lua_createtable(lua, 0, 4);
            lua_pushnumber(lua, bone.localRotationX); lua_setfield(lua, -2, "x");
            lua_pushnumber(lua, bone.localRotationY); lua_setfield(lua, -2, "y");
            lua_pushnumber(lua, bone.localRotationZ); lua_setfield(lua, -2, "z");
            lua_pushnumber(lua, bone.localRotationW); lua_setfield(lua, -2, "w");
            lua_setfield(lua, -2, "localRotation");
            pushSkeletonBindVector(lua, bone.localScale); lua_setfield(lua, -2, "localScale");
            pushSkeletonBindMatrix(lua, bone.localBindMatrix); lua_setfield(lua, -2, "localBindMatrix");
            pushSkeletonBindMatrix(lua, bone.globalBindMatrix); lua_setfield(lua, -2, "globalBindMatrix");
            pushSkeletonBindMatrix(lua, bone.inverseGlobalBindMatrix);
            lua_setfield(lua, -2, "inverseGlobalBindMatrix");
            lua_pushnumber(lua, bone.radius); lua_setfield(lua, -2, "radius");
            lua_pushnumber(lua, bone.length); lua_setfield(lua, -2, "length");
            pushSkeletonBindVector(lua, bone.tailOffset); lua_setfield(lua, -2, "tailOffset");
            lua_pushboolean(lua, bone.hasExplicitTail); lua_setfield(lua, -2, "hasExplicitTail");
            lua_pushboolean(lua, bone.connectedToParent); lua_setfield(lua, -2, "connectedToParent");
            lua_pushinteger(lua, bone.childCount); lua_setfield(lua, -2, "childCount");
            lua_pushinteger(lua, bone.weightedVertexCount); lua_setfield(lua, -2, "weightedVertexCount");
            lua_pushinteger(lua, bone.animationTrackCount); lua_setfield(lua, -2, "animationTrackCount");
            lua_pushboolean(lua, bone.weightPaletteReferenced);
            lua_setfield(lua, -2, "weightPaletteReferenced");
            lua_pushboolean(lua, bone.hasNegativeScale); lua_setfield(lua, -2, "hasNegativeScale");
            lua_pushboolean(lua, bone.hasShear); lua_setfield(lua, -2, "hasShear");
            lua_rawseti(lua, -2, index + 1);
        }
        lua_setfield(lua, -2, "bones");

        lua_createtable(lua, static_cast<int>(summary.diagnosticCount), 0);
        for (uint32_t index = 0; index < summary.diagnosticCount; ++index)
        {
            SKELETON_BIND_DIAGNOSTIC_INFO diagnostic;
            if (!meshDebug->mesh.getSkeletonBindDiagnostic(index, diagnostic))
                continue;
            lua_createtable(lua, 0, 5);
            lua_pushstring(lua, diagnostic.code ? diagnostic.code : "unknown");
            lua_setfield(lua, -2, "code");
            lua_pushinteger(lua, diagnostic.sourceIndex + 1); lua_setfield(lua, -2, "sourceIndex");
            const char *boneName = meshDebug->mesh.getSkeletonBindBoneName(diagnostic.sourceIndex);
            lua_pushstring(lua, boneName ? boneName : ""); lua_setfield(lua, -2, "boneName");
            lua_pushnumber(lua, diagnostic.observedError); lua_setfield(lua, -2, "observedError");
            lua_pushboolean(lua, diagnostic.fatal); lua_setfield(lua, -2, "fatal");
            lua_rawseti(lua, -2, index + 1);
        }
        lua_setfield(lua, -2, "diagnostics");
        return 1;
    }

    int onGetSkeletalSocketReportDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t count = meshDebug->mesh.getSkeletalSocketCount();
        lua_createtable(lua, static_cast<int>(count), 0);
        for (uint32_t index = 0; index < count; ++index)
        {
            SKELETAL_SOCKET_INFO info;
            MATRIX localMatrix;
            SKELETAL_KEY_INFO local;
            if (!meshDebug->mesh.getSkeletalSocketInfo(index, info) ||
                !meshDebug->mesh.getSkeletalSocketBindTransform(index, localMatrix) ||
                !meshDebug->mesh.getSkeletalSocketLocalTransform(index, local))
            {
                lua_pop(lua, 1);
                lua_pushnil(lua);
                return 1;
            }
            lua_createtable(lua, 0, 10);
            pushSkeletonBindId(lua, info.socketId, "socketId");
            pushSkeletonBindId(lua, info.boneId, "boneId");
            lua_pushstring(lua, info.name ? info.name : ""); lua_setfield(lua, -2, "name");
            lua_pushstring(lua, info.boneName ? info.boneName : ""); lua_setfield(lua, -2, "boneName");
            pushSkeletonBindMatrix(lua, localMatrix);
            lua_setfield(lua, -2, "localBindMatrix");
            lua_pushnumber(lua, local.localTranslation.x); lua_setfield(lua, -2, "translationX");
            lua_pushnumber(lua, local.localTranslation.y); lua_setfield(lua, -2, "translationY");
            lua_pushnumber(lua, local.localTranslation.z); lua_setfield(lua, -2, "translationZ");
            lua_pushnumber(lua, local.localRotationX); lua_setfield(lua, -2, "rotationX");
            lua_pushnumber(lua, local.localRotationY); lua_setfield(lua, -2, "rotationY");
            lua_pushnumber(lua, local.localRotationZ); lua_setfield(lua, -2, "rotationZ");
            lua_pushnumber(lua, local.localRotationW); lua_setfield(lua, -2, "rotationW");
            lua_pushnumber(lua, local.localScale.x); lua_setfield(lua, -2, "scaleX");
            lua_pushnumber(lua, local.localScale.y); lua_setfield(lua, -2, "scaleY");
            lua_pushnumber(lua, local.localScale.z); lua_setfield(lua, -2, "scaleZ");
            lua_rawseti(lua, -2, index + 1);
        }
        return 1;
    }

    int onAddSkeletalSocketDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const lua_Integer bone = luaL_checkinteger(lua, 3);
        if (bone <= 0) return luaL_error(lua, "canonical socket bone index must be one-based");
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 4)),
                               static_cast<float>(luaL_checknumber(lua, 5)),
                               static_cast<float>(luaL_checknumber(lua, 6)));
        const float rotationX = static_cast<float>(luaL_checknumber(lua, 7));
        const float rotationY = static_cast<float>(luaL_checknumber(lua, 8));
        const float rotationZ = static_cast<float>(luaL_checknumber(lua, 9));
        const float rotationW = static_cast<float>(luaL_checknumber(lua, 10));
        const VEC3 scale(static_cast<float>(luaL_checknumber(lua, 11)),
                         static_cast<float>(luaL_checknumber(lua, 12)),
                         static_cast<float>(luaL_checknumber(lua, 13)));
        uint32_t newIndex = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalSocket(name, static_cast<uint32_t>(bone - 1),
                translation, rotationX, rotationY, rotationZ, rotationW, scale, &newIndex,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(newIndex + 1));
        return 1;
    }

    int onUpdateSkeletalSocketDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = luaL_checkstring(lua, 3);
        const lua_Integer bone = luaL_checkinteger(lua, 4);
        if (index <= 0 || bone <= 0)
            return luaL_error(lua, "canonical socket and bone indices must be one-based");
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 5)),
                               static_cast<float>(luaL_checknumber(lua, 6)),
                               static_cast<float>(luaL_checknumber(lua, 7)));
        const float rotationX = static_cast<float>(luaL_checknumber(lua, 8));
        const float rotationY = static_cast<float>(luaL_checknumber(lua, 9));
        const float rotationZ = static_cast<float>(luaL_checknumber(lua, 10));
        const float rotationW = static_cast<float>(luaL_checknumber(lua, 11));
        const VEC3 scale(static_cast<float>(luaL_checknumber(lua, 12)),
                         static_cast<float>(luaL_checknumber(lua, 13)),
                         static_cast<float>(luaL_checknumber(lua, 14)));
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateSkeletalSocket(static_cast<uint32_t>(index - 1), name,
                static_cast<uint32_t>(bone - 1), translation, rotationX, rotationY, rotationZ,
                rotationW, scale, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onRemoveSkeletalSocketDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical socket index must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalSocket(static_cast<uint32_t>(index - 1), errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onRenameSkeletalBoneDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        const char *name = luaL_checkstring(lua, 3);
        char errorOut[255] = "";
        if (!meshDebug->mesh.renameSkeletalBone(static_cast<uint32_t>(index - 1), name,
                                                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onReparentSkeletalBoneDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const lua_Integer parent = luaL_checkinteger(lua, 3);
        if (index <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        if (parent < 0) return luaL_error(lua, "canonical parent index must be zero (root) or one-based");
        const bool preserveGlobal = lua_gettop(lua) < 4 || lua_toboolean(lua, 4) != 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.reparentSkeletalBone(static_cast<uint32_t>(index - 1),
                                                  parent == 0 ? -1 : static_cast<int32_t>(parent - 1),
                                                  preserveGlobal, errorOut,
                                                  static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onSetSkeletalBoneBindDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 3)),
                               static_cast<float>(luaL_checknumber(lua, 4)),
                               static_cast<float>(luaL_checknumber(lua, 5)));
        const float rotationX = static_cast<float>(luaL_checknumber(lua, 6));
        const float rotationY = static_cast<float>(luaL_checknumber(lua, 7));
        const float rotationZ = static_cast<float>(luaL_checknumber(lua, 8));
        const float rotationW = static_cast<float>(luaL_checknumber(lua, 9));
        const VEC3 scale(static_cast<float>(luaL_checknumber(lua, 10)),
                         static_cast<float>(luaL_checknumber(lua, 11)),
                         static_cast<float>(luaL_checknumber(lua, 12)));
        const float radius = static_cast<float>(luaL_checknumber(lua, 13));
        const float length = static_cast<float>(luaL_checknumber(lua, 14));
        char errorOut[255] = "";
        if (!meshDebug->mesh.setSkeletalBoneBind(static_cast<uint32_t>(index - 1), translation,
                rotationX, rotationY, rotationZ, rotationW, scale, radius, length,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onAddSkeletalBoneDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer parent = luaL_checkinteger(lua, 2);
        if (parent < 0) return luaL_error(lua, "canonical parent index must be zero (root) or one-based");
        const char *name = luaL_checkstring(lua, 3);
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 4)),
                               static_cast<float>(luaL_checknumber(lua, 5)),
                               static_cast<float>(luaL_checknumber(lua, 6)));
        const float radius = static_cast<float>(luaL_checknumber(lua, 7));
        const float length = static_cast<float>(luaL_checknumber(lua, 8));
        const bool hasExplicitTail = lua_gettop(lua) < 9 || lua_toboolean(lua, 9) != 0;
        const bool connectedToParent = lua_gettop(lua) >= 10 && lua_toboolean(lua, 10) != 0;
        uint32_t newIndex = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalBone(parent == 0 ? -1 : static_cast<int32_t>(parent - 1),
                name, translation, radius, length, hasExplicitTail, connectedToParent, &newIndex,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(newIndex + 1));
        return 1;
    }

    int onSetSkeletalBoneTailDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        const VEC3 tailOffset(static_cast<float>(luaL_checknumber(lua, 3)),
                              static_cast<float>(luaL_checknumber(lua, 4)),
                              static_cast<float>(luaL_checknumber(lua, 5)));
        const bool hasExplicitTail = lua_gettop(lua) < 6 || lua_toboolean(lua, 6) != 0;
        const bool preserveOtherJoints = lua_gettop(lua) < 7 || lua_toboolean(lua, 7) != 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.setSkeletalBoneTail(static_cast<uint32_t>(index - 1), tailOffset,
                hasExplicitTail, preserveOtherJoints, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onSetSkeletalBoneHeadDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer index=luaL_checkinteger(lua,2);
        if(index<=0) return luaL_error(lua,"canonical bone index must be one-based");
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua,3)),
                               static_cast<float>(luaL_checknumber(lua,4)),
                               static_cast<float>(luaL_checknumber(lua,5)));
        const bool preserveOtherJoints=lua_gettop(lua)<6||lua_toboolean(lua,6)!=0;
        char errorOut[255]="";
        if(!meshDebug->mesh.setSkeletalBoneHead(static_cast<uint32_t>(index-1),translation,
                preserveOtherJoints,
                errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        return 0;
    }

    int onTranslateSkeletalBoneSegmentDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer index=luaL_checkinteger(lua,2);
        if(index<=0) return luaL_error(lua,"canonical bone index must be one-based");
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua,3)),
                               static_cast<float>(luaL_checknumber(lua,4)),
                               static_cast<float>(luaL_checknumber(lua,5)));
        const bool preserveOtherJoints=lua_gettop(lua)<6||lua_toboolean(lua,6)!=0;
        char errorOut[255]="";
        if(!meshDebug->mesh.translateSkeletalBoneSegment(static_cast<uint32_t>(index-1),translation,
                preserveOtherJoints,errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        return 0;
    }

    int onSetSkeletalBoneConnectedToParentDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer index=luaL_checkinteger(lua,2);
        if(index<=0) return luaL_error(lua,"canonical bone index must be one-based");
        const bool connected=lua_toboolean(lua,3)!=0;
        const bool preserveOtherJoints=lua_gettop(lua)<4||lua_toboolean(lua,4)!=0;
        char errorOut[255]="";
        if(!meshDebug->mesh.setSkeletalBoneConnectedToParent(static_cast<uint32_t>(index-1),
                connected,preserveOtherJoints,errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        return 0;
    }

    int onSetSkeletalBoneRadiusDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer index=luaL_checkinteger(lua,2);
        if(index<=0) return luaL_error(lua,"canonical bone index must be one-based");
        const float radius=static_cast<float>(luaL_checknumber(lua,3));
        const bool includeDescendants=lua_gettop(lua)>=4&&lua_toboolean(lua,4)!=0;
        char errorOut[255]="";
        if(!meshDebug->mesh.setSkeletalBoneRadius(static_cast<uint32_t>(index-1),radius,
                includeDescendants,errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        return 0;
    }

    int onInitializeSkeletalSkeletonDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 3)),
                               static_cast<float>(luaL_checknumber(lua, 4)),
                               static_cast<float>(luaL_checknumber(lua, 5)));
        const float radius = static_cast<float>(luaL_checknumber(lua, 6));
        const float length = static_cast<float>(luaL_checknumber(lua, 7));
        const bool hasExplicitTail = lua_gettop(lua) < 8 || lua_toboolean(lua, 8) != 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.initializeSkeletalSkeleton(name, translation, radius, length,
                hasExplicitTail,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onAddSkeletalBoneChainDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer parent = luaL_checkinteger(lua, 2);
        if (parent < 0) return luaL_error(lua, "canonical parent index must be zero (root) or one-based");
        const char *prefix = luaL_checkstring(lua, 3);
        const lua_Integer count = luaL_checkinteger(lua, 4);
        if (count <= 0) return luaL_error(lua, "canonical chain count must be positive");
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 5)),
                               static_cast<float>(luaL_checknumber(lua, 6)),
                               static_cast<float>(luaL_checknumber(lua, 7)));
        const float radius = static_cast<float>(luaL_checknumber(lua, 8));
        const float length = static_cast<float>(luaL_checknumber(lua, 9));
        uint32_t lastIndex = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalBoneChain(parent == 0 ? -1 : static_cast<int32_t>(parent - 1),
                prefix, static_cast<uint32_t>(count), translation, radius, length, &lastIndex,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(lastIndex + 1));
        return 1;
    }

    int onExtendSkeletalBoneTailDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer index=luaL_checkinteger(lua,2);
        const lua_Integer count=luaL_checkinteger(lua,3);
        if(index<=0) return luaL_error(lua,"canonical bone index must be one-based");
        if(count<=0) return luaL_error(lua,"canonical extension count must be positive");
        const float radius=static_cast<float>(luaL_checknumber(lua,4));
        const float length=static_cast<float>(luaL_checknumber(lua,5));
        uint32_t lastIndex=0;
        char errorOut[255]="";
        if(!meshDebug->mesh.extendSkeletalBoneTail(static_cast<uint32_t>(index-1),
                static_cast<uint32_t>(count),radius,length,&lastIndex,errorOut,
                static_cast<int>(sizeof(errorOut)))) return lua_error_debug(lua,errorOut);
        lua_pushinteger(lua,static_cast<lua_Integer>(lastIndex+1));
        return 1;
    }

    int onMirrorSkeletalBoneSubtreeDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const lua_Integer axis = luaL_checkinteger(lua, 3);
        if (index <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        if (axis < 1 || axis > 3) return luaL_error(lua, "canonical mirror axis must be 1 (X), 2 (Y), or 3 (Z)");
        const char *prefix = luaL_checkstring(lua, 4);
        uint32_t newRootIndex = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.mirrorSkeletalBoneSubtree(static_cast<uint32_t>(index - 1),
                static_cast<uint32_t>(axis - 1), prefix, &newRootIndex,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(newRootIndex + 1));
        return 1;
    }

    int onRemoveSkeletalBoneDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalBone(static_cast<uint32_t>(index - 1),
                                                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }

    int onRemoveSkeletalBoneRemappedDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const lua_Integer replacement = luaL_checkinteger(lua, 3);
        if (index <= 0 || replacement <= 0)
            return luaL_error(lua, "canonical bone indices must be one-based");
        const bool discardTracks = lua_toboolean(lua, 4) != 0;
        const bool reparentChildren = lua_toboolean(lua, 5) != 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalBoneRemapped(static_cast<uint32_t>(index - 1),
                static_cast<uint32_t>(replacement - 1), discardTracks, reparentChildren,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        return 0;
    }


    int onSetSkeletalVertexWeightDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const uint32_t vertexIndex=static_cast<uint32_t>(luaL_checkinteger(lua,2)-1);
        const char *names[4];
        float weights[4];
        for (int slot=0; slot<4; ++slot)
        {
            const int nameIndex=3+slot*2;
            names[slot]=lua_isnil(lua,nameIndex) ? nullptr : luaL_checkstring(lua,nameIndex);
            weights[slot]=static_cast<float>(luaL_optnumber(lua,nameIndex+1,0.0));
        }
        char errorOut[255]="";
        if (!meshDebug->mesh.setSkeletalVertexWeight(vertexIndex,
                names[0],weights[0],names[1],weights[1],names[2],weights[2],names[3],weights[3],
                errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,1);
        return 1;
    }

    int onGetSkeletalVertexWeightDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        lua_Integer index=luaL_checkinteger(lua,2);
        if (index <= 0) { lua_pushnil(lua); return 1; }
        --index;
        if (lua_gettop(lua) >= 3 && !lua_isnil(lua, 3))
        {
            const lua_Integer subsetIndex=luaL_checkinteger(lua,3);
            const auto *subset = subsetIndex > 0 && static_cast<uint64_t>(subsetIndex) <= UINT32_MAX
                ? meshDebug->mesh.getSubset(0, static_cast<uint32_t>(subsetIndex-1)) : nullptr;
            if (!subset || index < 0 || index >= subset->vertexCount) { lua_pushnil(lua); return 1; }
            index += subset->vertexStart;
        }
        if (index<0 || static_cast<uint64_t>(index)>=UINT32_MAX) { lua_pushnil(lua); return 1; }
        const char *names[4]={nullptr,nullptr,nullptr,nullptr};
        float weights[4]={0,0,0,0};
        if (!meshDebug->mesh.getSkeletalVertexWeight(static_cast<uint32_t>(index),
                &names[0],&weights[0],&names[1],&weights[1],&names[2],&weights[2],&names[3],&weights[3]))
        { lua_pushnil(lua); return 1; }
        for (int slot=0; slot<4; ++slot)
        {
            if (names[slot]) lua_pushstring(lua,names[slot]); else lua_pushnil(lua);
            lua_pushnumber(lua,weights[slot]);
        }
        return 8;
    }

    int onGetSkeletalWeightProfileVertexWeightDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_Integer profile = luaL_checkinteger(lua, 2);
        lua_Integer index = luaL_checkinteger(lua, 3);
        if (profile <= 0 || index <= 0) { lua_pushnil(lua); return 1; }
        --profile;
        --index;
        if (lua_gettop(lua) >= 4 && !lua_isnil(lua, 4))
        {
            const lua_Integer subsetIndex = luaL_checkinteger(lua, 4);
            const auto *subset = subsetIndex > 0 && static_cast<uint64_t>(subsetIndex) <= UINT32_MAX
                ? meshDebug->mesh.getSubset(0, static_cast<uint32_t>(subsetIndex - 1)) : nullptr;
            if (!subset || index < 0 || index >= subset->vertexCount) { lua_pushnil(lua); return 1; }
            index += subset->vertexStart;
        }
        if (index < 0 || static_cast<uint64_t>(index) >= UINT32_MAX)
        { lua_pushnil(lua); return 1; }
        const char *names[4] = {nullptr, nullptr, nullptr, nullptr};
        float weights[4] = {0, 0, 0, 0};
        if (!meshDebug->mesh.getSkeletalWeightProfileVertexWeight(
                static_cast<uint32_t>(profile), static_cast<uint32_t>(index),
                &names[0], &weights[0], &names[1], &weights[1],
                &names[2], &weights[2], &names[3], &weights[3]))
        { lua_pushnil(lua); return 1; }
        for (int slot = 0; slot < 4; ++slot)
        {
            if (names[slot]) lua_pushstring(lua, names[slot]); else lua_pushnil(lua);
            lua_pushnumber(lua, weights[slot]);
        }
        return 8;
    }

    int onSetSkeletalVertexWeightsBatchDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        luaL_checktype(lua, 2, LUA_TTABLE);
        const size_t editCount = lua_rawlen(lua, 2);
        if (editCount == 0 || editCount > UINT32_MAX)
            return luaL_error(lua, "canonical vertex weight batch must contain at least one edit");

        std::vector<SKELETAL_VERTEX_WEIGHT_EDIT> edits(editCount);
        for (size_t editIndex = 0; editIndex < editCount; ++editIndex)
        {
            lua_rawgeti(lua, 2, static_cast<lua_Integer>(editIndex + 1));
            luaL_checktype(lua, -1, LUA_TTABLE);
            SKELETAL_VERTEX_WEIGHT_EDIT &edit = edits[editIndex];
            lua_rawgeti(lua, -1, 1);
            const lua_Integer vertexIndex = luaL_checkinteger(lua, -1);
            if (vertexIndex <= 0 || static_cast<uint64_t>(vertexIndex) > UINT32_MAX)
                return luaL_error(lua, "canonical vertex index must be one-based and fit uint32");
            edit.vertexIndex = static_cast<uint32_t>(vertexIndex - 1);
            lua_pop(lua, 1);
            lua_getfield(lua, -1, "subset");
            if (!lua_isnil(lua, -1))
            {
                const lua_Integer subsetIndex=luaL_checkinteger(lua,-1);
                const auto *subset = subsetIndex > 0 && static_cast<uint64_t>(subsetIndex) <= UINT32_MAX
                    ? meshDebug->mesh.getSubset(0, static_cast<uint32_t>(subsetIndex-1)) : nullptr;
                if (!subset || edit.vertexIndex >= static_cast<uint32_t>(subset->vertexCount))
                    return luaL_error(lua, "canonical subset-local vertex index is out of range");
                edit.vertexIndex += static_cast<uint32_t>(subset->vertexStart);
            }
            lua_pop(lua, 1);
            for (int slot = 0; slot < 4; ++slot)
            {
                lua_rawgeti(lua, -1, 2 + slot * 2);
                edit.boneNames[slot] = lua_isnil(lua, -1) ? nullptr : luaL_checkstring(lua, -1);
                lua_pop(lua, 1);
                lua_rawgeti(lua, -1, 3 + slot * 2);
                edit.weights[slot] = static_cast<float>(luaL_optnumber(lua, -1, 0.0));
                lua_pop(lua, 1);
            }
            lua_pop(lua, 1);
        }

        char errorOut[255] = "";
        if (!meshDebug->mesh.setSkeletalVertexWeightsBatch(edits.data(),
                static_cast<uint32_t>(edits.size()), errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onHasSkeletalVertexWeightsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        lua_pushboolean(lua,meshDebug->mesh.hasSkeletalVertexWeights());
        return 1;
    }

    int onInitializeSkeletalVertexWeightsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer boneIndex = luaL_checkinteger(lua, 2);
        if (boneIndex <= 0) return luaL_error(lua, "canonical bone index must be one-based");
        uint32_t vertexCount = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.initializeSkeletalVertexWeights(static_cast<uint32_t>(boneIndex - 1),
                &vertexCount, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(vertexCount));
        return 1;
    }

    int onRemoveSkeletalVertexWeightsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        uint32_t vertexCount = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalVertexWeights(&vertexCount, errorOut,
                static_cast<int>(sizeof(errorOut)))) return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(vertexCount));
        return 1;
    }

    int onRemoveAllSkeletalDataDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        uint32_t boneCount = 0, vertexCount = 0, clipCount = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeAllSkeletalData(&boneCount, &vertexCount, &clipCount,
                errorOut, static_cast<int>(sizeof(errorOut)))) return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(boneCount));
        lua_pushinteger(lua, static_cast<lua_Integer>(vertexCount));
        lua_pushinteger(lua, static_cast<lua_Integer>(clipCount));
        return 3;
    }

    int onGetSkeletalAnimationReportDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t clipCount = meshDebug->mesh.getTotalSkeletalClips();
        lua_createtable(lua, static_cast<int>(clipCount), 0);
        for (uint32_t clipIndex = 0; clipIndex < clipCount; ++clipIndex)
        {
            SKELETAL_CLIP_INFO clip;
            if (!meshDebug->mesh.getSkeletalClip(clipIndex, clip)) continue;
            lua_createtable(lua, 0, 7);
            pushSkeletonBindId(lua, clip.clipId, "clipId");
            lua_pushstring(lua, meshDebug->mesh.getSkeletalClipName(clipIndex)); lua_setfield(lua, -2, "name");
            lua_pushnumber(lua, clip.duration); lua_setfield(lua, -2, "duration");
            lua_pushboolean(lua, clip.loop); lua_setfield(lua, -2, "loop");
            lua_createtable(lua, static_cast<int>(clip.trackCount), 0);
            for (uint32_t trackIndex = 0; trackIndex < clip.trackCount; ++trackIndex)
            {
                SKELETAL_TRACK_INFO track;
                if (!meshDebug->mesh.getSkeletalTrack(clipIndex, trackIndex, track)) continue;
                lua_createtable(lua, 0, 6);
                pushSkeletonBindId(lua, track.boneId, "boneId");
                lua_pushinteger(lua, track.boneIndex + 1); lua_setfield(lua, -2, "boneIndex");
                const char *boneName = meshDebug->mesh.getSkeletonBindBoneName(track.boneIndex);
                lua_pushstring(lua, boneName ? boneName : ""); lua_setfield(lua, -2, "boneName");
                lua_pushinteger(lua, track.channelMask); lua_setfield(lua, -2, "channelMask");
                lua_createtable(lua, static_cast<int>(track.keyCount), 0);
                for (uint32_t keyIndex = 0; keyIndex < track.keyCount; ++keyIndex)
                {
                    SKELETAL_KEY_INFO key;
                    if (!meshDebug->mesh.getSkeletalKey(clipIndex, trackIndex, keyIndex, key)) continue;
                    lua_createtable(lua, 0, 8);
                    lua_pushnumber(lua, key.time); lua_setfield(lua, -2, "time");
                    pushSkeletonBindVector(lua, key.localTranslation); lua_setfield(lua, -2, "translation");
                    lua_createtable(lua, 0, 4);
                    lua_pushnumber(lua, key.localRotationX); lua_setfield(lua, -2, "x");
                    lua_pushnumber(lua, key.localRotationY); lua_setfield(lua, -2, "y");
                    lua_pushnumber(lua, key.localRotationZ); lua_setfield(lua, -2, "z");
                    lua_pushnumber(lua, key.localRotationW); lua_setfield(lua, -2, "w");
                    lua_setfield(lua, -2, "rotation");
                    pushSkeletonBindVector(lua, key.localScale); lua_setfield(lua, -2, "scale");
                    lua_pushinteger(lua, key.easing); lua_setfield(lua, -2, "easing");
                    lua_createtable(lua, 0, 4);
                    lua_pushnumber(lua, key.bezierX1); lua_setfield(lua, -2, "x1");
                    lua_pushnumber(lua, key.bezierY1); lua_setfield(lua, -2, "y1");
                    lua_pushnumber(lua, key.bezierX2); lua_setfield(lua, -2, "x2");
                    lua_pushnumber(lua, key.bezierY2); lua_setfield(lua, -2, "y2");
                    lua_setfield(lua, -2, "bezier");
                    lua_rawseti(lua, -2, keyIndex + 1);
                }
                lua_setfield(lua, -2, "keys");
                lua_rawseti(lua, -2, trackIndex + 1);
            }
            lua_setfield(lua, -2, "tracks");
            lua_rawseti(lua, -2, clipIndex + 1);
        }
        return 1;
    }

    int onGetMorphExportDataDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const uint32_t targetCount = meshDebug->mesh.getTotalMorphTargets();
        const uint32_t vertexCount = meshDebug->mesh.getMorphVertexCount();
        const uint32_t clipCount = meshDebug->mesh.getTotalMorphClips();
        lua_createtable(lua, 0, 6);
        pushSkeletonBindId(lua, meshDebug->mesh.getMorphMeshId(), "meshId");
        pushSkeletonBindId(lua, meshDebug->mesh.getMorphGeometrySignature(), "geometrySignature");
        lua_pushinteger(lua, static_cast<lua_Integer>(vertexCount));
        lua_setfield(lua, -2, "vertexCount");
        const util::BUFFER_MESH_DEBUG *baseFrame = meshDebug->mesh.getFrameBuffer(0);
        lua_pushboolean(lua, baseFrame && baseFrame->normal != nullptr);
        lua_setfield(lua, -2, "hasNormals");

        lua_createtable(lua, static_cast<int>(targetCount), 0);
        for (uint32_t targetIndex = 0; targetIndex < targetCount; ++targetIndex)
        {
            lua_createtable(lua, 0, 6);
            pushSkeletonBindId(lua, meshDebug->mesh.getMorphTargetId(targetIndex), "id");
            lua_pushstring(lua, meshDebug->mesh.getMorphTargetName(targetIndex));
            lua_setfield(lua, -2, "name");
            lua_pushstring(lua, meshDebug->mesh.getMorphTargetConvention(targetIndex));
            lua_setfield(lua, -2, "convention");
            lua_pushnumber(lua, meshDebug->mesh.getMorphTargetDefaultWeight(targetIndex));
            lua_setfield(lua, -2, "defaultWeight");
            lua_createtable(lua, static_cast<int>(vertexCount), 0);
            for (uint32_t vertexIndex = 0; vertexIndex < vertexCount; ++vertexIndex)
            {
                VEC3 positionDelta, normalDelta;
                if (!meshDebug->mesh.getMorphTargetDelta(targetIndex, vertexIndex,
                                                          &positionDelta, &normalDelta))
                    return luaL_error(lua, "failed to read morph target delta");
                lua_createtable(lua, 0, 3);
                lua_pushnumber(lua, positionDelta.x); lua_setfield(lua, -2, "x");
                lua_pushnumber(lua, positionDelta.y); lua_setfield(lua, -2, "y");
                lua_pushnumber(lua, positionDelta.z); lua_setfield(lua, -2, "z");
                lua_rawseti(lua, -2, static_cast<lua_Integer>(vertexIndex + 1));
            }
            lua_setfield(lua, -2, "positionDeltas");
            lua_createtable(lua, static_cast<int>(vertexCount), 0);
            for (uint32_t vertexIndex = 0; vertexIndex < vertexCount; ++vertexIndex)
            {
                VEC3 normalDelta;
                if (!meshDebug->mesh.getMorphTargetDelta(targetIndex, vertexIndex,
                                                          nullptr, &normalDelta))
                    return luaL_error(lua, "failed to read morph normal delta");
                lua_createtable(lua, 0, 3);
                lua_pushnumber(lua, normalDelta.x); lua_setfield(lua, -2, "x");
                lua_pushnumber(lua, normalDelta.y); lua_setfield(lua, -2, "y");
                lua_pushnumber(lua, normalDelta.z); lua_setfield(lua, -2, "z");
                lua_rawseti(lua, -2, static_cast<lua_Integer>(vertexIndex + 1));
            }
            lua_setfield(lua, -2, "normalDeltas");
            lua_rawseti(lua, -2, static_cast<lua_Integer>(targetIndex + 1));
        }
        lua_setfield(lua, -2, "targets");

        lua_createtable(lua, static_cast<int>(clipCount), 0);
        for (uint32_t clipIndex = 0; clipIndex < clipCount; ++clipIndex)
        {
            float duration = 0.0f;
            bool loop = false;
            uint8_t interpolation = 0;
            uint32_t keyCount = 0;
            if (!meshDebug->mesh.getMorphClipInfo(clipIndex, &duration, &loop,
                                                   &interpolation, &keyCount))
                return luaL_error(lua, "failed to read morph clip info");
            lua_createtable(lua, 0, 7);
            pushSkeletonBindId(lua, meshDebug->mesh.getMorphClipId(clipIndex), "id");
            lua_pushstring(lua, meshDebug->mesh.getMorphClipName(clipIndex)); lua_setfield(lua, -2, "name");
            lua_pushnumber(lua, duration); lua_setfield(lua, -2, "duration");
            lua_pushboolean(lua, loop); lua_setfield(lua, -2, "loop");
            lua_pushinteger(lua, interpolation); lua_setfield(lua, -2, "interpolation");
            lua_createtable(lua, static_cast<int>(keyCount), 0);
            std::vector<float> weights(vertexCount, 0.0f);
            for (uint32_t keyIndex = 0; keyIndex < keyCount; ++keyIndex)
            {
                float time = 0.0f;
                if (!meshDebug->mesh.getMorphClipKey(clipIndex, keyIndex, &time,
                                                       weights.data(), vertexCount))
                    return luaL_error(lua, "failed to read morph clip key");
                lua_createtable(lua, 0, 2);
                lua_pushnumber(lua, time); lua_setfield(lua, -2, "time");
                lua_createtable(lua, static_cast<int>(targetCount), 0);
                for (uint32_t targetIndex = 0; targetIndex < targetCount; ++targetIndex)
                {
                    lua_pushnumber(lua, weights[targetIndex]);
                    lua_rawseti(lua, -2, static_cast<lua_Integer>(targetIndex + 1));
                }
                lua_setfield(lua, -2, "weights");
                lua_rawseti(lua, -2, static_cast<lua_Integer>(keyIndex + 1));
            }
            lua_setfield(lua, -2, "keys");
            lua_rawseti(lua, -2, static_cast<lua_Integer>(clipIndex + 1));
        }
        lua_setfield(lua, -2, "clips");
        return 1;
    }

    int onGetTotalMorphTargetsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalMorphTargets()));
        return 1;
    }

    int onGetMorphTargetNameDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const uint32_t total = meshDebug->mesh.getTotalMorphTargets();
        const char *name = index > 0 && static_cast<uint64_t>(index) <= total
            ? meshDebug->mesh.getMorphTargetName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onGetTotalMorphClipsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalMorphClips()));
        return 1;
    }

    int onGetMorphClipNameDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const uint32_t total = meshDebug->mesh.getTotalMorphClips();
        const char *name = index > 0 && static_cast<uint64_t>(index) <= total
            ? meshDebug->mesh.getMorphClipName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onAddMorphClipDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const float duration = static_cast<float>(luaL_checknumber(lua, 3));
        const bool loop = lua_toboolean(lua, 4) != 0;
        const lua_Integer interpolation = luaL_checkinteger(lua, 5);
        if (interpolation < 0 || interpolation > 1)
            return luaL_error(lua, "morph clip interpolation must be 0 or 1");
        luaL_checktype(lua, 6, LUA_TTABLE);
        const lua_Integer keyCountLua = static_cast<lua_Integer>(lua_rawlen(lua, 6));
        if (keyCountLua < 0 || static_cast<uint64_t>(keyCountLua) > UINT32_MAX)
            return luaL_error(lua, "too many morph clip keys");
        const uint32_t keyCount = static_cast<uint32_t>(keyCountLua);
        const uint32_t targetCount = meshDebug->mesh.getTotalMorphTargets();
        if (targetCount == 0) return luaL_error(lua, "mesh has no morph targets");
        std::vector<float> times;
        std::vector<float> weights;
        times.reserve(keyCount);
        weights.resize(static_cast<size_t>(keyCount) * targetCount);
        for (uint32_t keyIndex = 0; keyIndex < keyCount; ++keyIndex)
        {
            lua_rawgeti(lua, 6, static_cast<lua_Integer>(keyIndex + 1));
            luaL_checktype(lua, -1, LUA_TTABLE);
            lua_getfield(lua, -1, "time");
            times.push_back(static_cast<float>(luaL_checknumber(lua, -1)));
            lua_pop(lua, 1);
            lua_getfield(lua, -1, "weights");
            luaL_checktype(lua, -1, LUA_TTABLE);
            if (lua_rawlen(lua, -1) != targetCount)
                return luaL_error(lua, "morph clip key weight count does not match morph targets");
            for (uint32_t targetIndex = 0; targetIndex < targetCount; ++targetIndex)
            {
                lua_rawgeti(lua, -1, static_cast<lua_Integer>(targetIndex + 1));
                weights[static_cast<size_t>(keyIndex) * targetCount + targetIndex] =
                    static_cast<float>(luaL_checknumber(lua, -1));
                lua_pop(lua, 1);
            }
            lua_pop(lua, 2); // weights table and key table
        }
        char errorOut[255] = "";
        uint32_t index = 0;
        if (!meshDebug->mesh.addMorphClip(name, duration, loop, static_cast<uint8_t>(interpolation),
                                           times.data(), weights.data(), keyCount, &index,
                                           errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(index + 1));
        return 1;
    }

    int onRemoveMorphClipDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "morph clip index must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeMorphClip(static_cast<uint32_t>(index - 1), errorOut,
                                              static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onAddSkeletalClipDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        const float duration = static_cast<float>(luaL_checknumber(lua, 3));
        const bool loop = lua_toboolean(lua, 4) != 0;
        uint32_t index = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalClip(name, duration, loop, &index,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(index + 1));
        return 1;
    }

    int onUpdateSkeletalClipDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical clip index must be one-based");
        const char *name = luaL_checkstring(lua, 3);
        const float duration = static_cast<float>(luaL_checknumber(lua, 4));
        const bool loop = lua_toboolean(lua, 5) != 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateSkeletalClip(static_cast<uint32_t>(index - 1), name, duration, loop,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onScaleSkeletalClipTimeDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical clip index must be one-based");
        const float duration = static_cast<float>(luaL_checknumber(lua, 3));
        char errorOut[255] = "";
        if (!meshDebug->mesh.scaleSkeletalClipTime(static_cast<uint32_t>(index - 1), duration,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onRemoveSkeletalClipDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "canonical clip index must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalClip(static_cast<uint32_t>(index - 1), errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onAddSkeletalTrackDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        const lua_Integer bone = luaL_checkinteger(lua, 3);
        const lua_Integer mask = luaL_checkinteger(lua, 4);
        if (clip <= 0 || bone <= 0) return luaL_error(lua, "canonical clip and bone indices must be one-based");
        uint32_t index = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalTrack(static_cast<uint32_t>(clip - 1),
                static_cast<uint32_t>(bone - 1), static_cast<uint8_t>(mask), &index,
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(index + 1));
        return 1;
    }

    int onUpdateSkeletalTrackChannelsDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        const lua_Integer track = luaL_checkinteger(lua, 3);
        const lua_Integer mask = luaL_checkinteger(lua, 4);
        if (clip <= 0 || track <= 0) return luaL_error(lua, "canonical clip and track indices must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateSkeletalTrackChannels(static_cast<uint32_t>(clip - 1),
                static_cast<uint32_t>(track - 1), static_cast<uint8_t>(mask), errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onRemoveSkeletalTrackDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        const lua_Integer track = luaL_checkinteger(lua, 3);
        if (clip <= 0 || track <= 0) return luaL_error(lua, "canonical clip and track indices must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalTrack(static_cast<uint32_t>(clip - 1),
                static_cast<uint32_t>(track - 1), errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onAddSkeletalKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        const lua_Integer track = luaL_checkinteger(lua, 3);
        const float time = static_cast<float>(luaL_checknumber(lua, 4));
        if (clip <= 0 || track <= 0) return luaL_error(lua, "canonical clip and track indices must be one-based");
        uint32_t index = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalKey(static_cast<uint32_t>(clip - 1),
                static_cast<uint32_t>(track - 1), time, &index, errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(index + 1));
        return 1;
    }

    int onUpdateSkeletalKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        const lua_Integer track = luaL_checkinteger(lua, 3);
        const lua_Integer key = luaL_checkinteger(lua, 4);
        if (clip <= 0 || track <= 0 || key <= 0)
            return luaL_error(lua, "canonical clip, track, and key indices must be one-based");
        const float time = static_cast<float>(luaL_checknumber(lua, 5));
        const VEC3 translation(static_cast<float>(luaL_checknumber(lua, 6)),
                               static_cast<float>(luaL_checknumber(lua, 7)),
                               static_cast<float>(luaL_checknumber(lua, 8)));
        const float qx = static_cast<float>(luaL_checknumber(lua, 9));
        const float qy = static_cast<float>(luaL_checknumber(lua, 10));
        const float qz = static_cast<float>(luaL_checknumber(lua, 11));
        const float qw = static_cast<float>(luaL_checknumber(lua, 12));
        const VEC3 scale(static_cast<float>(luaL_checknumber(lua, 13)),
                         static_cast<float>(luaL_checknumber(lua, 14)),
                         static_cast<float>(luaL_checknumber(lua, 15)));
        const lua_Integer easing = luaL_checkinteger(lua, 16);
        const float x1 = static_cast<float>(luaL_checknumber(lua, 17));
        const float y1 = static_cast<float>(luaL_checknumber(lua, 18));
        const float x2 = static_cast<float>(luaL_checknumber(lua, 19));
        const float y2 = static_cast<float>(luaL_checknumber(lua, 20));
        char errorOut[255] = "";
        if (!meshDebug->mesh.updateSkeletalKey(static_cast<uint32_t>(clip - 1),
                static_cast<uint32_t>(track - 1), static_cast<uint32_t>(key - 1), time,
                translation, qx, qy, qz, qw, scale, static_cast<uint8_t>(easing),
                x1, y1, x2, y2, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onRemoveSkeletalKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        const lua_Integer track = luaL_checkinteger(lua, 3);
        const lua_Integer key = luaL_checkinteger(lua, 4);
        if (clip <= 0 || track <= 0 || key <= 0)
            return luaL_error(lua, "canonical clip, track, and key indices must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalKey(static_cast<uint32_t>(clip - 1),
                static_cast<uint32_t>(track - 1), static_cast<uint32_t>(key - 1), errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, true);
        return 1;
    }

    int onMoveSkeletalKeysDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        luaL_checktype(lua,3,LUA_TTABLE);
        const lua_Integer itemCount=static_cast<lua_Integer>(lua_rawlen(lua,3));
        if (itemCount<=0 || (itemCount%2)!=0)
            return luaL_error(lua,"canonical key move references must contain track/key pairs");
        std::vector<uint32_t> tracks;
        std::vector<uint32_t> keys;
        tracks.reserve(static_cast<size_t>(itemCount/2));
        keys.reserve(static_cast<size_t>(itemCount/2));
        for (lua_Integer item=1;item<=itemCount;item+=2)
        {
            lua_rawgeti(lua,3,item);
            const lua_Integer track=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            lua_rawgeti(lua,3,item+1);
            const lua_Integer key=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            if (track<=0 || key<=0)
                return luaL_error(lua,"canonical track and key indices must be one-based");
            tracks.push_back(static_cast<uint32_t>(track-1));
            keys.push_back(static_cast<uint32_t>(key-1));
        }
        const float delta=static_cast<float>(luaL_checknumber(lua,4));
        char errorOut[255]="";
        if (!meshDebug->mesh.moveSkeletalKeys(static_cast<uint32_t>(clip-1),tracks.data(),
                keys.data(),static_cast<uint32_t>(tracks.size()),delta,errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onDuplicateSkeletalKeysDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        luaL_checktype(lua,3,LUA_TTABLE);
        const lua_Integer itemCount=static_cast<lua_Integer>(lua_rawlen(lua,3));
        if (itemCount<=0 || (itemCount%2)!=0)
            return luaL_error(lua,"canonical key duplicate references must contain track/key pairs");
        std::vector<uint32_t> tracks;
        std::vector<uint32_t> keys;
        tracks.reserve(static_cast<size_t>(itemCount/2));
        keys.reserve(static_cast<size_t>(itemCount/2));
        for (lua_Integer item=1;item<=itemCount;item+=2)
        {
            lua_rawgeti(lua,3,item);
            const lua_Integer track=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            lua_rawgeti(lua,3,item+1);
            const lua_Integer key=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            if (track<=0 || key<=0)
                return luaL_error(lua,"canonical track and key indices must be one-based");
            tracks.push_back(static_cast<uint32_t>(track-1));
            keys.push_back(static_cast<uint32_t>(key-1));
        }
        const float delta=static_cast<float>(luaL_checknumber(lua,4));
        char errorOut[255]="";
        if (!meshDebug->mesh.duplicateSkeletalKeys(static_cast<uint32_t>(clip-1),tracks.data(),
                keys.data(),static_cast<uint32_t>(tracks.size()),delta,errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onRetimeSkeletalKeysDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        luaL_checktype(lua,3,LUA_TTABLE);
        const lua_Integer itemCount=static_cast<lua_Integer>(lua_rawlen(lua,3));
        if (itemCount<=0 || (itemCount%2)!=0)
            return luaL_error(lua,"canonical key retime references must contain track/key pairs");
        std::vector<uint32_t> tracks;
        std::vector<uint32_t> keys;
        tracks.reserve(static_cast<size_t>(itemCount/2));
        keys.reserve(static_cast<size_t>(itemCount/2));
        for (lua_Integer item=1;item<=itemCount;item+=2)
        {
            lua_rawgeti(lua,3,item);
            const lua_Integer track=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            lua_rawgeti(lua,3,item+1);
            const lua_Integer key=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            if (track<=0 || key<=0)
                return luaL_error(lua,"canonical track and key indices must be one-based");
            tracks.push_back(static_cast<uint32_t>(track-1));
            keys.push_back(static_cast<uint32_t>(key-1));
        }
        const float targetStartTime=static_cast<float>(luaL_checknumber(lua,4));
        const float targetEndTime=static_cast<float>(luaL_checknumber(lua,5));
        char errorOut[255]="";
        if (!meshDebug->mesh.retimeSkeletalKeys(static_cast<uint32_t>(clip-1),tracks.data(),
                keys.data(),static_cast<uint32_t>(tracks.size()),targetStartTime,targetEndTime,
                errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onPasteSkeletalKeysDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        luaL_checktype(lua,3,LUA_TTABLE);
        const lua_Integer itemCount=static_cast<lua_Integer>(lua_rawlen(lua,3));
        if (itemCount<=0) return luaL_error(lua,"canonical paste payload must not be empty");
        std::vector<uint64_t> boneIds;
        std::vector<uint8_t> channelMasks;
        std::vector<SKELETAL_KEY_INFO> keys;
        boneIds.reserve(static_cast<size_t>(itemCount));
        channelMasks.reserve(static_cast<size_t>(itemCount));
        keys.reserve(static_cast<size_t>(itemCount));
        for (lua_Integer itemIndex=1;itemIndex<=itemCount;++itemIndex)
        {
            lua_rawgeti(lua,3,itemIndex);
            luaL_checktype(lua,-1,LUA_TTABLE);
            const auto integerAt=[lua](const int index)
            {
                lua_rawgeti(lua,-1,index);
                const lua_Integer value=luaL_checkinteger(lua,-1);
                lua_pop(lua,1);
                return value;
            };
            const auto numberAt=[lua](const int index)
            {
                lua_rawgeti(lua,-1,index);
                const float value=static_cast<float>(luaL_checknumber(lua,-1));
                lua_pop(lua,1);
                return value;
            };
            const lua_Integer mask=integerAt(2);
            if (mask<=0 || mask>7) return luaL_error(lua,
                "canonical paste channel mask must contain only T/R/S channels");
            lua_rawgeti(lua,-1,1);
            const char *boneIdText=luaL_checkstring(lua,-1);
            char *boneIdEnd=nullptr;
            const uint64_t boneId=static_cast<uint64_t>(std::strtoull(boneIdText,&boneIdEnd,16));
            if (!boneIdText[0] || !boneIdEnd || *boneIdEnd!='\0')
                return luaL_error(lua,"canonical paste bone ID must be hexadecimal");
            lua_pop(lua,1);
            boneIds.push_back(boneId);
            channelMasks.push_back(static_cast<uint8_t>(mask));
            SKELETAL_KEY_INFO key;
            key.time=numberAt(3);
            key.localTranslation=VEC3(numberAt(4),numberAt(5),numberAt(6));
            key.localRotationX=numberAt(7);
            key.localRotationY=numberAt(8);
            key.localRotationZ=numberAt(9);
            key.localRotationW=numberAt(10);
            key.localScale=VEC3(numberAt(11),numberAt(12),numberAt(13));
            key.easing=static_cast<uint8_t>(integerAt(14));
            key.bezierX1=numberAt(15);
            key.bezierY1=numberAt(16);
            key.bezierX2=numberAt(17);
            key.bezierY2=numberAt(18);
            keys.push_back(key);
            lua_pop(lua,1);
        }
        const float sourceMinimumTime=static_cast<float>(luaL_checknumber(lua,4));
        const float insertionTime=static_cast<float>(luaL_checknumber(lua,5));
        char errorOut[255]="";
        if (!meshDebug->mesh.pasteSkeletalKeys(static_cast<uint32_t>(clip-1),boneIds.data(),
                channelMasks.data(),keys.data(),static_cast<uint32_t>(keys.size()),
                sourceMinimumTime,insertionTime,errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onInsertSkeletalKeysRippleDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        luaL_checktype(lua,3,LUA_TTABLE);
        const lua_Integer itemCount=static_cast<lua_Integer>(lua_rawlen(lua,3));
        if (itemCount<=0 || (itemCount%2)!=0)
            return luaL_error(lua,"canonical ripple references must contain track/key pairs");
        std::vector<uint32_t> tracks;
        std::vector<uint32_t> keys;
        tracks.reserve(static_cast<size_t>(itemCount/2));
        keys.reserve(static_cast<size_t>(itemCount/2));
        for (lua_Integer item=1;item<=itemCount;item+=2)
        {
            lua_rawgeti(lua,3,item);
            const lua_Integer track=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            lua_rawgeti(lua,3,item+1);
            const lua_Integer key=luaL_checkinteger(lua,-1);
            lua_pop(lua,1);
            if (track<=0 || key<=0)
                return luaL_error(lua,"canonical track and key indices must be one-based");
            tracks.push_back(static_cast<uint32_t>(track-1));
            keys.push_back(static_cast<uint32_t>(key-1));
        }
        const float insertionTime=static_cast<float>(luaL_checknumber(lua,4));
        const bool reverseTemporalOrder=lua_gettop(lua)>=5 && lua_toboolean(lua,5)!=0;
        char errorOut[255]="";
        if (!meshDebug->mesh.insertSkeletalKeysRipple(static_cast<uint32_t>(clip-1),tracks.data(),
                keys.data(),static_cast<uint32_t>(tracks.size()),insertionTime,errorOut,
                static_cast<int>(sizeof(errorOut)),reverseTemporalOrder))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onInsertSkeletalEmptyTimeDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        const float insertionTime=static_cast<float>(luaL_checknumber(lua,3));
        const float duration=static_cast<float>(luaL_checknumber(lua,4));
        char errorOut[255]="";
        if (!meshDebug->mesh.insertSkeletalEmptyTime(static_cast<uint32_t>(clip-1),insertionTime,
                duration,errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onRemoveSkeletalTimeRangeDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        const float startTime=static_cast<float>(luaL_checknumber(lua,3));
        const float duration=static_cast<float>(luaL_checknumber(lua,4));
        uint32_t removedKeyCount=0;
        char errorOut[255]="";
        if (!meshDebug->mesh.removeSkeletalTimeRange(static_cast<uint32_t>(clip-1),startTime,
                duration,&removedKeyCount,errorOut,static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushinteger(lua,static_cast<lua_Integer>(removedKeyCount));
        return 1;
    }

    int onEvaluateSkeletalAuthoringPoseDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer clip = luaL_checkinteger(lua, 2);
        if (clip <= 0) return luaL_error(lua, "canonical clip index must be one-based");
        const float time = static_cast<float>(luaL_checknumber(lua, 3));
        const char *methodName = luaL_checkstring(lua, 4);
        const SKELETAL_SHADER_METHOD method = strcmp(methodName, "dqs") == 0
            ? SKELETAL_SHADER_METHOD::DQS_RIGID : strcmp(methodName, "lbs") == 0
            ? SKELETAL_SHADER_METHOD::LBS : SKELETAL_SHADER_METHOD::NONE;
        const lua_Integer overrideIndex = luaL_optinteger(lua, 5, 0);
        SKELETAL_KEY_INFO overrideLocal;
        const SKELETAL_KEY_INFO *overridePtr = nullptr;
        if (overrideIndex > 0)
        {
            overrideLocal.localTranslation = VEC3(static_cast<float>(luaL_checknumber(lua, 6)),
                static_cast<float>(luaL_checknumber(lua, 7)), static_cast<float>(luaL_checknumber(lua, 8)));
            overrideLocal.localRotationX = static_cast<float>(luaL_checknumber(lua, 9));
            overrideLocal.localRotationY = static_cast<float>(luaL_checknumber(lua, 10));
            overrideLocal.localRotationZ = static_cast<float>(luaL_checknumber(lua, 11));
            overrideLocal.localRotationW = static_cast<float>(luaL_checknumber(lua, 12));
            overrideLocal.localScale = VEC3(static_cast<float>(luaL_checknumber(lua, 13)),
                static_cast<float>(luaL_checknumber(lua, 14)), static_cast<float>(luaL_checknumber(lua, 15)));
            overridePtr = &overrideLocal;
        }
        char errorOut[255] = "";
        if (!meshDebug->mesh.evaluateSkeletalAuthoringPose(static_cast<uint32_t>(clip - 1), time,
                overrideIndex > 0 ? static_cast<int32_t>(overrideIndex - 1) : -1,
                overridePtr, method, errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_createtable(lua, 0, 4);
        lua_pushnumber(lua, time); lua_setfield(lua, -2, "time");
        lua_pushstring(lua, methodName); lua_setfield(lua, -2, "method");
        const uint32_t boneCount = meshDebug->mesh.getSkeletalAuthoringPoseBoneCount();
        lua_createtable(lua, static_cast<int>(boneCount), 0);
        for (uint32_t boneIndex = 0; boneIndex < boneCount; ++boneIndex)
        {
            SKELETAL_POSE_BONE_INFO bone;
            if (!meshDebug->mesh.getSkeletalAuthoringPoseBone(boneIndex, bone)) continue;
            lua_createtable(lua, 0, 5);
            const char *name = meshDebug->mesh.getSkeletonBindBoneName(boneIndex);
            lua_pushstring(lua, name ? name : ""); lua_setfield(lua, -2, "name");
            pushSkeletonBindVector(lua, bone.localTranslation); lua_setfield(lua, -2, "localTranslation");
            lua_createtable(lua, 0, 4);
            lua_pushnumber(lua, bone.localRotationX); lua_setfield(lua, -2, "x");
            lua_pushnumber(lua, bone.localRotationY); lua_setfield(lua, -2, "y");
            lua_pushnumber(lua, bone.localRotationZ); lua_setfield(lua, -2, "z");
            lua_pushnumber(lua, bone.localRotationW); lua_setfield(lua, -2, "w");
            lua_setfield(lua, -2, "localRotation");
            pushSkeletonBindVector(lua, bone.localScale); lua_setfield(lua, -2, "localScale");
            pushSkeletonBindMatrix(lua, bone.globalMatrix); lua_setfield(lua, -2, "globalMatrix");
            lua_rawseti(lua, -2, boneIndex + 1);
        }
        lua_setfield(lua, -2, "bones");
        lua_createtable(lua, static_cast<int>(boneCount), 0);
        for (uint32_t boneIndex=0; boneIndex<boneCount; ++boneIndex)
        {
            SKELETAL_POSE_BONE_INFO bone;
            if (!meshDebug->mesh.getSkeletalAuthoringPoseBone(boneIndex,bone))
                return luaL_error(lua,"failed to read canonical authoring bone identity");
            char boneId[17]="";
            snprintf(boneId,sizeof(boneId),"%016llx",static_cast<unsigned long long>(bone.boneId));
            lua_pushstring(lua,boneId);
            lua_rawseti(lua,-2,boneIndex+1);
        }
        lua_setfield(lua,-2,"boneIds");
        const uint32_t paletteSize = meshDebug->mesh.getSkeletalAuthoringPaletteSize();
        std::vector<float> palette(paletteSize);
        if (!meshDebug->mesh.copySkeletalAuthoringPalette(palette.data(), paletteSize))
            return luaL_error(lua, "failed to copy canonical authoring palette");
        lua_createtable(lua, static_cast<int>(paletteSize), 0);
        for (uint32_t index = 0; index < paletteSize; ++index)
        { lua_pushnumber(lua, palette[index]); lua_rawseti(lua, -2, index + 1); }
        lua_setfield(lua, -2, "palette");
        return 1;
    }

    int onCommitSkeletalAuthoringKeyDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        const lua_Integer bone=luaL_checkinteger(lua,3);
        if (clip<=0 || bone<=0) return luaL_error(lua,"canonical clip and bone indices must be one-based");
        SKELETAL_KEY_INFO local;
        local.time=static_cast<float>(luaL_checknumber(lua,4));
        const uint8_t channelMask=static_cast<uint8_t>(luaL_checkinteger(lua,5));
        local.localTranslation=VEC3(static_cast<float>(luaL_checknumber(lua,6)),
            static_cast<float>(luaL_checknumber(lua,7)),static_cast<float>(luaL_checknumber(lua,8)));
        local.localRotationX=static_cast<float>(luaL_checknumber(lua,9));
        local.localRotationY=static_cast<float>(luaL_checknumber(lua,10));
        local.localRotationZ=static_cast<float>(luaL_checknumber(lua,11));
        local.localRotationW=static_cast<float>(luaL_checknumber(lua,12));
        local.localScale=VEC3(static_cast<float>(luaL_checknumber(lua,13)),
            static_cast<float>(luaL_checknumber(lua,14)),static_cast<float>(luaL_checknumber(lua,15)));
        bool created=false;
        char errorOut[255]="";
        if (!meshDebug->mesh.commitSkeletalAuthoringKey(static_cast<uint32_t>(clip-1),
                static_cast<uint32_t>(bone-1),local.time,channelMask,local,&created,errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,created);
        return 1;
    }

    int onCommitSkeletalAuthoringPoseDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        const lua_Integer clip=luaL_checkinteger(lua,2);
        if (clip<=0) return luaL_error(lua,"canonical clip index must be one-based");
        const float time=static_cast<float>(luaL_checknumber(lua,3));
        luaL_checktype(lua,4,LUA_TTABLE);
        const lua_Integer itemCount=static_cast<lua_Integer>(lua_rawlen(lua,4));
        if (itemCount<=0) return luaL_error(lua,"canonical authoring pose must not be empty");
        std::vector<uint64_t> boneIds;
        std::vector<SKELETAL_KEY_INFO> locals;
        boneIds.reserve(static_cast<size_t>(itemCount));
        locals.reserve(static_cast<size_t>(itemCount));
        for (lua_Integer itemIndex=1;itemIndex<=itemCount;++itemIndex)
        {
            lua_rawgeti(lua,4,itemIndex);
            luaL_checktype(lua,-1,LUA_TTABLE);
            lua_rawgeti(lua,-1,1);
            const char *boneIdText=luaL_checkstring(lua,-1);
            char *boneIdEnd=nullptr;
            const uint64_t boneId=static_cast<uint64_t>(std::strtoull(boneIdText,&boneIdEnd,16));
            if (!boneIdText[0] || !boneIdEnd || *boneIdEnd!='\0')
                return luaL_error(lua,"canonical authoring pose bone ID must be hexadecimal");
            lua_pop(lua,1);
            const auto numberAt=[lua](const int index)
            {
                lua_rawgeti(lua,-1,index);
                const float value=static_cast<float>(luaL_checknumber(lua,-1));
                lua_pop(lua,1);
                return value;
            };
            SKELETAL_KEY_INFO local;
            local.localTranslation=VEC3(numberAt(2),numberAt(3),numberAt(4));
            local.localRotationX=numberAt(5);
            local.localRotationY=numberAt(6);
            local.localRotationZ=numberAt(7);
            local.localRotationW=numberAt(8);
            local.localScale=VEC3(numberAt(9),numberAt(10),numberAt(11));
            boneIds.push_back(boneId);
            locals.push_back(local);
            lua_pop(lua,1);
        }
        char errorOut[255]="";
        if (!meshDebug->mesh.commitSkeletalAuthoringPose(static_cast<uint32_t>(clip-1),time,
                boneIds.data(),locals.data(),static_cast<uint32_t>(locals.size()),errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua,errorOut);
        lua_pushboolean(lua,true);
        return 1;
    }

    int onGetTotalSkeletalWeightBonesDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug=getMeshDebugFromRawTable(lua,1,1);
        lua_pushinteger(lua,static_cast<lua_Integer>(meshDebug->mesh.getTotalSkeletalWeightBones()));
        return 1;
    }

    int onGetTotalSkeletalWeightProfilesDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        lua_pushinteger(lua, static_cast<lua_Integer>(meshDebug->mesh.getTotalSkeletalWeightProfiles()));
        return 1;
    }

    int onGetSkeletalWeightProfileNameDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        const char *name = index > 0
            ? meshDebug->mesh.getSkeletalWeightProfileName(static_cast<uint32_t>(index - 1)) : nullptr;
        if (name) lua_pushstring(lua, name); else lua_pushnil(lua);
        return 1;
    }

    int onAddSkeletalWeightProfileDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *name = luaL_checkstring(lua, 2);
        uint32_t newIndex = 0;
        char errorOut[255] = "";
        if (!meshDebug->mesh.addSkeletalWeightProfile(name, &newIndex, errorOut,
                static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushinteger(lua, static_cast<lua_Integer>(newIndex + 1));
        return 1;
    }

    int onRemoveSkeletalWeightProfileDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer index = luaL_checkinteger(lua, 2);
        if (index <= 0) return luaL_error(lua, "weight profile index must be one-based");
        char errorOut[255] = "";
        if (!meshDebug->mesh.removeSkeletalWeightProfile(static_cast<uint32_t>(index - 1),
                errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onSetSkeletalWeightProfileVerticesBatchDebugLua(lua_State *lua)
    {
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const lua_Integer profileIndex = luaL_checkinteger(lua, 2);
        if (profileIndex <= 0) return luaL_error(lua, "weight profile index must be one-based");
        luaL_checktype(lua, 3, LUA_TTABLE);
        const size_t editCount = lua_rawlen(lua, 3);
        if (editCount == 0 || editCount > UINT32_MAX)
            return luaL_error(lua, "weight profile batch must contain at least one edit");
        std::vector<SKELETAL_VERTEX_WEIGHT_EDIT> edits(editCount);
        for (size_t editIndex = 0; editIndex < editCount; ++editIndex)
        {
            lua_rawgeti(lua, 3, static_cast<lua_Integer>(editIndex + 1));
            luaL_checktype(lua, -1, LUA_TTABLE);
            SKELETAL_VERTEX_WEIGHT_EDIT &edit = edits[editIndex];
            lua_rawgeti(lua, -1, 1);
            const lua_Integer vertexIndex = luaL_checkinteger(lua, -1);
            if (vertexIndex <= 0 || static_cast<uint64_t>(vertexIndex) > UINT32_MAX)
                return luaL_error(lua, "canonical vertex index must be one-based and fit uint32");
            edit.vertexIndex = static_cast<uint32_t>(vertexIndex - 1);
            lua_pop(lua, 1);
            lua_getfield(lua, -1, "subset");
            if (!lua_isnil(lua, -1))
            {
                const lua_Integer subsetIndex = luaL_checkinteger(lua, -1);
                const auto *subset = subsetIndex > 0 && static_cast<uint64_t>(subsetIndex) <= UINT32_MAX
                    ? meshDebug->mesh.getSubset(0, static_cast<uint32_t>(subsetIndex - 1)) : nullptr;
                if (!subset || edit.vertexIndex >= static_cast<uint32_t>(subset->vertexCount))
                    return luaL_error(lua, "canonical subset-local vertex index is out of range");
                edit.vertexIndex += static_cast<uint32_t>(subset->vertexStart);
            }
            lua_pop(lua, 1);
            for (int slot = 0; slot < 4; ++slot)
            {
                lua_rawgeti(lua, -1, 2 + slot * 2);
                edit.boneNames[slot] = lua_isnil(lua, -1) ? nullptr : luaL_checkstring(lua, -1);
                lua_pop(lua, 1);
                lua_rawgeti(lua, -1, 3 + slot * 2);
                edit.weights[slot] = static_cast<float>(luaL_optnumber(lua, -1, 0.0));
                lua_pop(lua, 1);
            }
            lua_pop(lua, 1);
        }
        char errorOut[255] = "";
        if (!meshDebug->mesh.setSkeletalWeightProfileVerticesBatch(
                static_cast<uint32_t>(profileIndex - 1), edits.data(),
                static_cast<uint32_t>(edits.size()), errorOut, static_cast<int>(sizeof(errorOut))))
            return lua_error_debug(lua, errorOut);
        lua_pushboolean(lua, 1);
        return 1;
    }

    int onNewIndexMeshDebug(lua_State *lua) // escrita
    {
        /*
        **********************************
                Estado da pilha
                -3|    table |1
                -2|   string |2
                -1|   number |3
        **********************************
        */
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *    what      = luaL_checkstring(lua, 2);
        return setDynamicVariable(lua, meshDebug->lsDynamicVar, what);
    }

    int onIndexMeshDebug(lua_State *lua) // leitura
    {
        /*
        **********************************
                Estado da pilha
                -2|    table |1
                -1|   string |2
        **********************************
        */
        MESH_DEBUG_LUA *meshDebug = getMeshDebugFromRawTable(lua, 1, 1);
        const char *    what      = luaL_checkstring(lua, 2);
        return getDynamicVariable(lua, meshDebug->lsDynamicVar, what);
    }

	static int onGetStaticExtensionLua(lua_State *lua)
	{
		const char *    file      = luaL_checkstring(lua, 2);
		std::string ext = mbm::MESH_MBM_DEBUG::getExtension(file);
		lua_pushstring(lua,ext.c_str());
		return 1;
	}

    int onDestroyMeshDebugLua(lua_State *lua);

    int onNewMeshDebugLua(lua_State *lua)
    {
        luaL_Reg regFrameMeshMethods[] = {{"fakeRelease", onFakeReleaseMeshManagerLua},
                                          {"destroy", onDestroyMeshDebugLua},
                                          {"load", onLoadMeshDebugLua},
                                          {"simplify", onSimplifyMeshDebugLua},
                                          {"startSimplify", onStartSimplifyMeshDebugLua},
                                          {"getSimplifyStatus", onGetSimplifyStatusMeshDebugLua},
                                          {"cancelSimplify", onCancelSimplifyMeshDebugLua},
                                          {"save", onSaveMeshDebugLua},
                                          {"setType", onSetTypeMeshDebugLua},
                                          {"getType", onGetTypeMeshDebugLua},
			                              {"setModeDraw", onSetMode_drawMeshDebugLua},
			                              {"getModeDraw", onGetMode_drawMeshDebugLua},
										  {"setModeCullFace", onSetMode_CullFaceMeshDebugLua},
			                              {"getModeCullFace", onGetMode_CullFaceMeshDebugLua},
										  {"setModeFrontFace", onSetMode_FrontFaceMeshDebugLua},
			                              {"getModeFrontFace", onGetMode_FrontFaceMeshDebugLua},
                                          {"getVersion", onGetVersionMeshDebugLua},
                                          {"isAutoplayAnimation", onIsAutoplayAnimationMeshDebugLua},
                                          {"setAutoplayAnimation", onSetAutoplayAnimationMeshDebugLua},
                                          {"getMaterial", onGetMaterialMeshDebugLua},
                                          {"setMaterial", onSetMaterialMeshDebugLua},
                                          {"setPhysicsColliders", onSetPhysicsCollidersMeshDebugLua},
                                          {"getPhysicsColliders", onGetPhysicsCollidersMeshDebugLua},
                                          {"getPhysics", onGetPhysicsCollidersMeshDebugLua},
                                          {"getPhysicsRig", onGetPhysicsRigMeshDebugLua},
                                          {"setPhysicsRig", onSetPhysicsRigMeshDebugLua},
                                          {"clearPhysicsRig", onClearPhysicsRigMeshDebugLua},
                                          {"getRenderBounds", onGetRenderBoundsMeshDebugLua},
                                          {"setRenderBounds", onSetRenderBoundsMeshDebugLua},
                                          {"clearRenderBounds", onClearRenderBoundsMeshDebugLua},
                                          {"getTotalFrame", onGetTotalFrameMeshDebugLua},
                                          {"getTotalSubset", onGetTotalSubsetMeshDebugLua},
                                          {"getTotalVertex", onGetTotalVertexMeshDebugLua},
                                          {"getTotalIndex", onGetTotalIndexMeshDebugLua},
                                          {"isIndexBuffer", onIsIndexBufferMeshDebugLua},
                                          {"getVertex", onGetVertexMeshDebugLua},
                                          {"setVertex", onSetVertexMeshDebugLua},
                                          {"addVertex", onAddVertexMeshDebugLua},
                                          {"getIndex", onGetIndexMeshDebugLua},
                                          {"addIndex", onAddIndexMeshDebugLua},
                                          {"getTexture", onGetTextureNameMeshDebugLua},
                                          {"setTexture", onSetTextureNameMeshDebugLua},
                                          {"prepareNormalMap", onPrepareNormalMapMeshDebugLua},
                                          {"hasNormalMapTangents", onHasNormalMapTangentsMeshDebugLua},
                                          {"getNormalMapCorners", onGetNormalMapCornersMeshDebugLua},
                                          {"removeNormalMap", onRemoveNormalMapMeshDebugLua},
                                          {"getNormalMapSettings", onGetNormalMapSettingsMeshDebugLua},
                                          {"setNormalMapSettings", onSetNormalMapSettingsMeshDebugLua},
                                          {"getMaterialTexture", onGetMaterialTextureNameMeshDebugLua},
                                          {"setMaterialTexture", onSetMaterialTextureNameMeshDebugLua},
                                          {"getFxTexture", onGetFxTextureMeshDebugLua},
                                          {"setFxTexture", onSetFxTextureMeshDebugLua},
                                          {"addFrame", onAddFrameDebugLua},
                                          {"removeFrame", onRemoveFrameDebugLua},
                                          {"addSubSet", onAddSubsetDebugLua},
                                          {"removeSubset", onRemoveSubsetDebugLua},
                                          {"moveSubsetUp", onMoveSubsetUpDebugLua},
                                          {"mergeSubsets", onMergeSubsetsDebugLua},
                                          {"copyFrameFrom", onCopyFrameFromDebugLua},
                                          {"copySubsetFrom", onCopySubsetFromDebugLua},
                                          {"copySubsetFromRigid", onCopySubsetFromRigidDebugLua},
                                          {"copySubsetFromUnskinned", onCopySubsetFromUnskinnedDebugLua},
                                          {"addAnim", onAddAnimationDebugLua},
                                          {"removeAnim", onRemoveAnimationDebugLua},
                                          {"centralize", onCentralizeMeshDebugLua},
                                          {"centralizeItself", onCentralizeItselfMeshDebugLua},
                                          {"rotateFrame", onRotateFrameDebugLua},
                                          {"scaleFrame", onScaleFrameDebugLua},
                                          {"scaleSkeletalAsset", onScaleSkeletalAssetDebugLua},
                                          {"translateFrame", onTranslateFrameDebugLua},
                                          {"check", onCheckMeshDebugLua},
                                          {"getStride", onGetStrideMeshDebugLua},
                                          {"setStride", onSetStrideMeshDebugLua},
                                          {"enableNormal", onEnableNormalsMeshDebugLua},
                                          {"removeNormals", onRemoveNormalsMeshDebugLua},
                                          {"addNormals", onAddNormalsMeshDebugLua},
                                          {"enableUv", onEnableUvMeshDebugLua},
                                          {"copyAnimationsFromMesh", onCopyAnimationsFromMeshLua},
                                          {"updateAnim", onUpdateAnimationDebugLua},
                                          {"getAnim", onGetDetailAnimationDebugLua},
                                          {"getSkeletonBindReport", onGetSkeletonBindReportDebugLua},
                                          {"getSkeletalSocketReport", onGetSkeletalSocketReportDebugLua},
                                          {"addSkeletalSocket", onAddSkeletalSocketDebugLua},
                                          {"updateSkeletalSocket", onUpdateSkeletalSocketDebugLua},
                                          {"removeSkeletalSocket", onRemoveSkeletalSocketDebugLua},
                                          {"getMorphExportData", onGetMorphExportDataDebugLua},
#if defined(USE_MESH_MORPH_TRANSITION)
                                          {"getMorphTransitionInfo", onGetMorphTransitionInfoDebugLua},
                                          {"setMorphTransitionInfo", onSetMorphTransitionInfoDebugLua},
                                          {"clearMorphTransitionInfo", onClearMorphTransitionInfoDebugLua},
#endif
                                          {"getTotalMorphTargets", onGetTotalMorphTargetsDebugLua},
                                          {"getMorphTargetName", onGetMorphTargetNameDebugLua},
                                          {"getTotalMorphClips", onGetTotalMorphClipsDebugLua},
                                          {"getMorphClipName", onGetMorphClipNameDebugLua},
                                          {"addMorphTarget", onAddMorphTargetDebugLua},
                                          {"updateMorphTarget", onUpdateMorphTargetDebugLua},
                                          {"removeMorphTarget", onRemoveMorphTargetDebugLua},
                                          {"addMorphClip", onAddMorphClipDebugLua},
                                          {"removeMorphClip", onRemoveMorphClipDebugLua},
                                          {"renameSkeletalBone", onRenameSkeletalBoneDebugLua},
                                          {"reparentSkeletalBone", onReparentSkeletalBoneDebugLua},
                                          {"setSkeletalBoneBind", onSetSkeletalBoneBindDebugLua},
                                          {"setSkeletalBoneTail", onSetSkeletalBoneTailDebugLua},
                                          {"setSkeletalBoneHead", onSetSkeletalBoneHeadDebugLua},
                                          {"translateSkeletalBoneSegment", onTranslateSkeletalBoneSegmentDebugLua},
                                          {"setSkeletalBoneConnectedToParent", onSetSkeletalBoneConnectedToParentDebugLua},
                                          {"setSkeletalBoneRadius", onSetSkeletalBoneRadiusDebugLua},
                                          {"addSkeletalBone", onAddSkeletalBoneDebugLua},
                                          {"initializeSkeletalSkeleton", onInitializeSkeletalSkeletonDebugLua},
                                          {"addSkeletalBoneChain", onAddSkeletalBoneChainDebugLua},
                                          {"extendSkeletalBoneTail", onExtendSkeletalBoneTailDebugLua},
                                          {"mirrorSkeletalBoneSubtree", onMirrorSkeletalBoneSubtreeDebugLua},
                                          {"removeSkeletalBone", onRemoveSkeletalBoneDebugLua},
                                          {"removeSkeletalBoneRemapped", onRemoveSkeletalBoneRemappedDebugLua},
                                          {"setSkeletalVertexWeight", onSetSkeletalVertexWeightDebugLua},
                                          {"setSkeletalVertexWeightsBatch", onSetSkeletalVertexWeightsBatchDebugLua},
                                          {"getSkeletalVertexWeight", onGetSkeletalVertexWeightDebugLua},
                                          {"getSkeletalWeightProfileVertexWeight", onGetSkeletalWeightProfileVertexWeightDebugLua},
                                          {"hasSkeletalVertexWeights", onHasSkeletalVertexWeightsDebugLua},
                                          {"initializeSkeletalVertexWeights", onInitializeSkeletalVertexWeightsDebugLua},
                                          {"removeSkeletalVertexWeights", onRemoveSkeletalVertexWeightsDebugLua},
                                          {"removeAllSkeletalData", onRemoveAllSkeletalDataDebugLua},
                                          {"getSkeletalAnimationReport", onGetSkeletalAnimationReportDebugLua},
                                          {"addSkeletalClip", onAddSkeletalClipDebugLua},
                                          {"updateSkeletalClip", onUpdateSkeletalClipDebugLua},
                                          {"scaleSkeletalClipTime", onScaleSkeletalClipTimeDebugLua},
                                          {"removeSkeletalClip", onRemoveSkeletalClipDebugLua},
                                          {"addSkeletalTrack", onAddSkeletalTrackDebugLua},
                                          {"updateSkeletalTrackChannels", onUpdateSkeletalTrackChannelsDebugLua},
                                          {"removeSkeletalTrack", onRemoveSkeletalTrackDebugLua},
                                          {"addSkeletalKey", onAddSkeletalKeyDebugLua},
                                          {"updateSkeletalKey", onUpdateSkeletalKeyDebugLua},
                                          {"removeSkeletalKey", onRemoveSkeletalKeyDebugLua},
                                          {"moveSkeletalKeys", onMoveSkeletalKeysDebugLua},
                                          {"duplicateSkeletalKeys", onDuplicateSkeletalKeysDebugLua},
                                          {"retimeSkeletalKeys", onRetimeSkeletalKeysDebugLua},
                                          {"pasteSkeletalKeys", onPasteSkeletalKeysDebugLua},
                                          {"insertSkeletalKeysRipple", onInsertSkeletalKeysRippleDebugLua},
                                          {"insertSkeletalEmptyTime", onInsertSkeletalEmptyTimeDebugLua},
                                          {"removeSkeletalTimeRange", onRemoveSkeletalTimeRangeDebugLua},
                                          {"evaluateSkeletalAuthoringPose", onEvaluateSkeletalAuthoringPoseDebugLua},
                                          {"commitSkeletalAuthoringKey", onCommitSkeletalAuthoringKeyDebugLua},
                                          {"commitSkeletalAuthoringPose", onCommitSkeletalAuthoringPoseDebugLua},
                                          {"getTotalSkeletalWeightBones", onGetTotalSkeletalWeightBonesDebugLua},
                                          {"getTotalSkeletalWeightProfiles", onGetTotalSkeletalWeightProfilesDebugLua},
                                          {"getSkeletalWeightProfileName", onGetSkeletalWeightProfileNameDebugLua},
                                          {"addSkeletalWeightProfile", onAddSkeletalWeightProfileDebugLua},
                                          {"removeSkeletalWeightProfile", onRemoveSkeletalWeightProfileDebugLua},
                                          {"setSkeletalWeightProfileVerticesBatch", onSetSkeletalWeightProfileVerticesBatchDebugLua},
                                          {"getTotalArticulatedParts", onGetTotalArticulatedPartsDebugLua},
                                          {"getArticulatedPart", onGetArticulatedPartDebugLua},
                                          {"initializeArticulatedParts", onInitializeArticulatedPartsDebugLua},
                                          {"removeArticulatedParts", onRemoveArticulatedPartsDebugLua},
                                          {"addArticulatedPart", onAddArticulatedPartDebugLua},
                                          {"updateArticulatedPart", onUpdateArticulatedPartDebugLua},
                                          {"getTotalArticulatedAnimations", onGetTotalArticulatedAnimationsDebugLua},
                                          {"getArticulatedAnimationName", onGetArticulatedAnimationNameDebugLua},
                                          {"getArticulatedAnimation", onGetArticulatedAnimationDebugLua},
                                          {"updateArticulatedAnimation", onUpdateArticulatedAnimationDebugLua},
                                          {"getTotalArticulatedTracks", onGetTotalArticulatedTracksDebugLua},
                                          {"getArticulatedTrack", onGetArticulatedTrackDebugLua},
                                          {"getArticulatedKey", onGetArticulatedKeyDebugLua},
                                          {"addArticulatedAnimation", onAddArticulatedAnimationDebugLua},
                                          {"removeArticulatedAnimation", onRemoveArticulatedAnimationDebugLua},
                                          {"addArticulatedTrack", onAddArticulatedTrackDebugLua},
                                          {"setArticulatedTrackChannels", onSetArticulatedTrackChannelsDebugLua},
                                          {"addArticulatedKey", onAddArticulatedKeyDebugLua},
                                          {"setArticulatedKeyEuler", onSetArticulatedKeyEulerDebugLua},
                                          {"setArticulatedKeyEasing", onSetArticulatedKeyEasingDebugLua},
                                          {"setArticulatedKeyBezier", onSetArticulatedKeyBezierDebugLua},
                                          {"updateArticulatedKey", onUpdateArticulatedKeyDebugLua},
                                          {"removeArticulatedKey", onRemoveArticulatedKeyDebugLua},
										  {"getExt", onGetStaticExtensionLua},
                                          {"setDetail", onSetDetailLua},
                                          {nullptr, nullptr}};
        lua_settop(lua, 0);
        luaL_newlib(lua, regFrameMeshMethods);
        luaL_getmetatable(lua, "_mbmMeshDebug");
        lua_setmetatable(lua, -2);

        auto **udata     = static_cast<MESH_DEBUG_LUA **>(lua_newuserdata(lua, sizeof(MESH_DEBUG_LUA *)));
        auto  meshDebug = new MESH_DEBUG_LUA();
        *udata                     = meshDebug;

        /* trick to ensure that we will receive the expected metatable type expected metatable type. */
        const char* __userdata_name = getUserTypeAsString(L_USER_TYPE_MESH_DEBUG);
        luaL_getmetatable(lua,__userdata_name);
        lua_setmetatable(lua,-2);
        /* end trick */

        lua_rawseti(lua, -2, 1);
        return 1;
    }

    // Lua owns scratch storage, including when argument validation raises via longjmp.
    // Keep it on the Lua stack until the native call or async snapshot has finished.
    struct IMAGE_MESH_CONTOUR_STORAGE
    {
        IMAGE_MESH_POINT contour[IMAGE_MESH_MAX_CONTOUR_POINTS];
        IMAGE_MESH_POINT holePoints[16 * IMAGE_MESH_MAX_CONTOUR_POINTS];
    };

    static IMAGE_MESH_CONTOUR_STORAGE *imageMeshContourStorage(lua_State *lua)
    {
        return new (lua_newuserdatauv(lua,sizeof(IMAGE_MESH_CONTOUR_STORAGE),0)) IMAGE_MESH_CONTOUR_STORAGE;
    }

    static void readImageMeshOptions(lua_State *lua,IMAGE_MESH_OPTIONS &options,IMAGE_MESH_POINT *contour,IMAGE_MESH_DAB *dabs,IMAGE_MESH_HOLE *holes,IMAGE_MESH_POINT *holePoints,IMAGE_MESH_HEIGHT_AREA *areas,IMAGE_MESH_POINT *areaPoints,IMAGE_MESH_CURVED_NODE *nodes,IMAGE_MESH_POINT *nodePoints,int optionIndex=2)
    {
        luaL_checktype(lua,optionIndex,LUA_TTABLE);
        const auto integer = [&](const char *name, uint32_t &value)
        {
            lua_getfield(lua, optionIndex, name);
            if (!lua_isnil(lua, -1))
            {
                const lua_Integer input = luaL_checkinteger(lua, -1);
                if (input < 0 || static_cast<uint64_t>(input) > UINT32_MAX)
                    luaL_error(lua, "%s must be an unsigned 32-bit integer", name);
                value = static_cast<uint32_t>(input);
            }
            lua_pop(lua, 1);
        };
        const auto number = [&](const char *name, float &value)
        {
            lua_getfield(lua, optionIndex, name);
            if (!lua_isnil(lua, -1)) value = static_cast<float>(luaL_checknumber(lua, -1));
            lua_pop(lua, 1);
        };
        const auto boolean = [&](const char *name, bool &value)
        {
            lua_getfield(lua, optionIndex, name);
            if (!lua_isnil(lua, -1))
            {
                luaL_checktype(lua, -1, LUA_TBOOLEAN);
                value = lua_toboolean(lua, -1) != 0;
            }
            lua_pop(lua, 1);
        };
        lua_getfield(lua,optionIndex,"sideMode");
        const char *side=luaL_optstring(lua,-1,"edge");
        if (std::strcmp(side,"edge")==0) options.sideMode=IMAGE_MESH_SIDE::EDGE;
        else if (std::strcmp(side,"color")==0) options.sideMode=IMAGE_MESH_SIDE::COLOR;
        else if (std::strcmp(side,"repeat")==0) options.sideMode=IMAGE_MESH_SIDE::REPEAT;
        else if (std::strcmp(side,"band")==0) options.sideMode=IMAGE_MESH_SIDE::BAND;
        else luaL_error(lua,"sideMode must be edge, color, repeat or band");
        lua_pop(lua,1);
        lua_getfield(lua,optionIndex,"sideTexture");
        options.sideTexture=luaL_optstring(lua,-1,nullptr); lua_pop(lua,1);
        number("sideInset",options.sideInset); number("sideRepeatU",options.sideRepeatU); number("sideRepeatV",options.sideRepeatV);
        lua_getfield(lua,optionIndex,"backTexture");
        options.backTexture=luaL_optstring(lua,-1,nullptr); lua_pop(lua,1);
        boolean("backExternal",options.backExternal);
        integer("backColor",options.backColor); boolean("backSolid",options.backSolid);
        integer("sideColor",options.sideColor);
        boolean("sideBandInvert",options.sideBandInvert);
        boolean("sideBandPerpendicular",options.sideBandPerpendicular);
        integer("x", options.x); integer("y", options.y);
        integer("cropWidth", options.cropWidth); integer("cropHeight", options.cropHeight);
        integer("columns", options.columns); integer("rows", options.rows);
        boolean("voxelized",options.voxelized);
        integer("maxVertices", options.maxVertices); integer("maxTriangles", options.maxTriangles);
        number("width", options.width); number("height", options.height);
        number("depth", options.depth); number("relief", options.relief);
        boolean("bevel",options.bevel); number("bevelWidth",options.bevelWidth);
        boolean("bevelFront",options.bevelFront); boolean("bevelBack",options.bevelBack);
        boolean("bevelCorners",options.bevelCorners);
        boolean("bevelRounded",options.bevelRounded); integer("bevelSegments",options.bevelSegments);
        number("borderWidth", options.borderWidth);
        boolean("invert", options.invert); boolean("lockBorder", options.lockBorder);
        boolean("backRelief", options.backRelief); boolean("backMirror", options.backMirror);
        boolean("backOpen", options.backOpen); boolean("backRemap", options.backRemap);
        boolean("separateFront", options.separateFront);
        integer("backX",options.backX); integer("backY",options.backY);
        integer("backCropWidth",options.backCropWidth); integer("backCropHeight",options.backCropHeight);
        integer("ellipseSegments", options.ellipseSegments);
        boolean("followImage",options.followImage); boolean("twoLevels",options.twoLevels);
        integer("smoothPasses",options.smoothPasses);
        integer("geometryBlurRadius",options.geometryBlurRadius);
        number("grooveThreshold",options.grooveThreshold); number("grooveTransition",options.grooveTransition);
        number("heightTolerance",options.heightTolerance);
        lua_getfield(lua,optionIndex,"heightImage");
        options.heightImage=luaL_optstring(lua,-1,nullptr); lua_pop(lua,1);
        boolean("heightImageToRegion",options.heightImageToRegion);
        number("heightBlack",options.heightBlack); number("heightWhite",options.heightWhite); number("heightCurve",options.heightCurve);
        lua_getfield(lua,optionIndex,"heightChannel");
        const char *heightChannel=luaL_optstring(lua,-1,"luminance");
        if (std::strcmp(heightChannel,"luminance")==0) options.heightChannel=IMAGE_MESH_HEIGHT_CHANNEL::LUMINANCE;
        else if (std::strcmp(heightChannel,"red")==0) options.heightChannel=IMAGE_MESH_HEIGHT_CHANNEL::RED;
        else if (std::strcmp(heightChannel,"green")==0) options.heightChannel=IMAGE_MESH_HEIGHT_CHANNEL::GREEN;
        else if (std::strcmp(heightChannel,"blue")==0) options.heightChannel=IMAGE_MESH_HEIGHT_CHANNEL::BLUE;
        else if (std::strcmp(heightChannel,"alpha")==0) options.heightChannel=IMAGE_MESH_HEIGHT_CHANNEL::ALPHA;
        else luaL_error(lua,"heightChannel must be luminance, red, green, blue or alpha");
        lua_pop(lua,1);
        lua_getfield(lua,optionIndex,"heightSource");
        const char *heightSource=luaL_optstring(lua,-1,"image");
        if (std::strcmp(heightSource,"image")==0) options.heightSource=IMAGE_MESH_HEIGHT_SOURCE::IMAGE;
        else if (std::strcmp(heightSource,"manual")==0) options.heightSource=IMAGE_MESH_HEIGHT_SOURCE::MANUAL;
        else if (std::strcmp(heightSource,"mixed")==0) options.heightSource=IMAGE_MESH_HEIGHT_SOURCE::MIXED;
        else if (std::strcmp(heightSource,"curved")==0) options.heightSource=IMAGE_MESH_HEIGHT_SOURCE::CURVED;
        else luaL_error(lua,"heightSource must be image, manual, mixed or curved");
        lua_pop(lua,1);number("baseHeight",options.baseHeight);
        number("curvedX",options.curvedX); number("curvedY",options.curvedY);
        boolean("heightFinishing",options.heightFinishing);
        boolean("curvedPainting",options.curvedPainting);
        boolean("curvedInterior",options.curvedInterior);
        boolean("curvedFaceted",options.curvedFaceted);
        integer("curvedFacetSectors",options.curvedFacetSectors);integer("curvedFacetRings",options.curvedFacetRings);
        boolean("curvedSimplify",options.curvedSimplify);
        number("curvedSimplifyRatio",options.curvedSimplifyRatio);number("curvedSimplifyError",options.curvedSimplifyError);
        number("curvedRadius",options.curvedRadius); number("curvedEdge",options.curvedEdge);
        number("curvedTarget",options.curvedTarget); boolean("curvedSymmetric",options.curvedSymmetric);
        lua_getfield(lua,optionIndex,"curvedNodes");
        if (!lua_isnil(lua,-1))
        {
            luaL_checktype(lua,-1,LUA_TTABLE);
            const size_t count=lua_rawlen(lua,-1);
            if (count>32) luaL_error(lua,"curvedNodes accepts at most 32 nodes");
            options.curvedHierarchy=true;options.curvedNodes=nodes;options.curvedNodeCount=static_cast<uint32_t>(count);
            for (size_t i=0;i<count;++i)
            {
                lua_rawgeti(lua,-1,i+1);luaL_checktype(lua,-1,LUA_TTABLE);
                auto &node=nodes[i];
                lua_getfield(lua,-1,"parent");const lua_Integer parent=luaL_checkinteger(lua,-1);lua_pop(lua,1);
                if (parent<0 || parent>static_cast<lua_Integer>(i)) luaL_error(lua,"Curved parent must precede its child (0 = root)");
                node.parent=static_cast<uint32_t>(parent);
                lua_getfield(lua,-1,"role");const char *role=luaL_checkstring(lua,-1);
                if (std::strcmp(role,"region")!=0 && std::strcmp(role,"target")!=0) luaL_error(lua,"Curved role must be target or region");
                node.inherited=std::strcmp(role,"region")==0;lua_pop(lua,1);
                lua_getfield(lua,-1,"shape");const char *shape=luaL_optstring(lua,-1,"");
                node.polyline=std::strcmp(shape,"polyline")==0;lua_pop(lua,1);
                lua_getfield(lua,-1,"thickness");node.thickness=static_cast<float>(luaL_optnumber(lua,-1,8));lua_pop(lua,1);
                lua_getfield(lua,-1,"profile");const char *profile=luaL_optstring(lua,-1,"linear");
                if (std::strcmp(profile,"linear")==0) node.profile=IMAGE_MESH_CURVED_PROFILE::LINEAR;
                else if (std::strcmp(profile,"smooth")==0) node.profile=IMAGE_MESH_CURVED_PROFILE::SMOOTH;
                else if (std::strcmp(profile,"bezier")==0) node.profile=IMAGE_MESH_CURVED_PROFILE::BEZIER;
                else luaL_error(lua,"Curved profile must be linear, smooth or bezier");
                lua_pop(lua,1);
                lua_getfield(lua,-1,"bezier1");node.bezier1=static_cast<float>(luaL_optnumber(lua,-1,0));lua_pop(lua,1);
                lua_getfield(lua,-1,"bezier2");node.bezier2=static_cast<float>(luaL_optnumber(lua,-1,1));lua_pop(lua,1);
                lua_getfield(lua,-1,"bezier3");node.bezier3=static_cast<float>(luaL_optnumber(lua,-1,1));lua_pop(lua,1);
                lua_getfield(lua,-1,"bezier4");node.bezier4=static_cast<float>(luaL_optnumber(lua,-1,1));lua_pop(lua,1);
                lua_getfield(lua,-1,"bezierPoints");const lua_Integer controls=luaL_optinteger(lua,-1,2);lua_pop(lua,1);
                if (controls<2 || controls>4) luaL_error(lua,"Bezier needs 2, 3 or 4 internal controls");
                node.bezierPoints=static_cast<uint32_t>(controls);
                const size_t n=lua_rawlen(lua,-1);
                if (n<1 || n>128 || (node.inherited && n<3)) luaL_error(lua,"Curved target needs 1..128 points; a local region needs at least 3");
                node.count=static_cast<uint32_t>(n);node.points=nodePoints+i*128;
                for (size_t j=0;j<n;++j)
                {
                    lua_rawgeti(lua,-1,j+1);luaL_checktype(lua,-1,LUA_TTABLE);
                    lua_getfield(lua,-1,"x");nodePoints[i*128+j].x=static_cast<float>(luaL_checknumber(lua,-1));lua_pop(lua,1);
                    lua_getfield(lua,-1,"y");nodePoints[i*128+j].y=static_cast<float>(luaL_checknumber(lua,-1));lua_pop(lua,2);
                }
                lua_pop(lua,1);
            }
        }
        lua_pop(lua,1);
        lua_getfield(lua,optionIndex,"heightAreas");
        if (!lua_isnil(lua,-1))
        {
            luaL_checktype(lua,-1,LUA_TTABLE);
            const size_t count=lua_rawlen(lua,-1);
            if (count>32) luaL_error(lua,"heightAreas accepts at most 32 areas");
            options.heightAreas=areas;options.heightAreaCount=static_cast<uint32_t>(count);
            uint32_t offset=0;
            for (size_t h=0;h<count;++h)
            {
                lua_rawgeti(lua,-1,h+1);luaL_checktype(lua,-1,LUA_TTABLE);
                const size_t n=lua_rawlen(lua,-1);
                auto &area=areas[h];
                lua_getfield(lua,-1,"shape");
                const char *areaShape=luaL_optstring(lua,-1,"polygon");
                area.line=std::strcmp(areaShape,"line")==0;
                if (!area.line && std::strcmp(areaShape,"polygon") && std::strcmp(areaShape,"rectangle") && std::strcmp(areaShape,"ellipse"))
                    luaL_error(lua,"Invalid height area shape");
                lua_pop(lua,1);
                if (n<(area.line?2u:3u) || n>128) luaL_error(lua,"Height areas need 3..128 polygon points or 2..128 line points");
                area.points=areaPoints+offset;area.count=static_cast<uint32_t>(n);
                lua_getfield(lua,-1,"lineWidth");area.lineWidth=static_cast<float>(luaL_optnumber(lua,-1,static_cast<lua_Number>(.05)));lua_pop(lua,1);
                lua_getfield(lua,-1,"mode");
                const char *areaMode=luaL_optstring(lua,-1,"flatten");
                if (!std::strcmp(areaMode,"raise")) area.mode=IMAGE_MESH_BRUSH::RAISE;
                else if (!std::strcmp(areaMode,"lower")) area.mode=IMAGE_MESH_BRUSH::LOWER;
                else if (!std::strcmp(areaMode,"flatten")) area.mode=IMAGE_MESH_BRUSH::FLATTEN;
                else luaL_error(lua,"Height area mode must be raise, lower or flatten");
                lua_pop(lua,1);
                lua_getfield(lua,-1,"height");area.height=static_cast<float>(luaL_optnumber(lua,-1,.75));lua_pop(lua,1);
                lua_getfield(lua,-1,"transition");area.transition=static_cast<float>(luaL_optnumber(lua,-1,static_cast<lua_Number>(.02)));lua_pop(lua,1);
                lua_getfield(lua,-1,"enabled");
                if (!lua_isnil(lua,-1)) { luaL_checktype(lua,-1,LUA_TBOOLEAN);area.enabled=lua_toboolean(lua,-1)!=0; }
                lua_pop(lua,1);
                for (size_t i=0;i<n;++i)
                {
                    lua_rawgeti(lua,-1,i+1);luaL_checktype(lua,-1,LUA_TTABLE);
                    lua_getfield(lua,-1,"x");areaPoints[offset].x=static_cast<float>(luaL_checknumber(lua,-1));lua_pop(lua,1);
                    lua_getfield(lua,-1,"y");areaPoints[offset].y=static_cast<float>(luaL_checknumber(lua,-1));lua_pop(lua,2);
                    ++offset;
                }
                lua_pop(lua,1);
            }
        }
        lua_pop(lua,1);
        lua_getfield(lua,optionIndex,"heightEdits");
        if (!lua_isnil(lua,-1))
        {
            luaL_checktype(lua,-1,LUA_TTABLE);
            const size_t count=lua_rawlen(lua,-1);
            if (count>4096) luaL_error(lua,"heightEdits accepts at most 4096 dabs");
            options.heightEditCount=static_cast<uint32_t>(count); options.heightEdits=dabs;
            for (size_t i=0;i<count;++i)
            {
                lua_rawgeti(lua,-1,static_cast<lua_Integer>(i+1)); luaL_checktype(lua,-1,LUA_TTABLE);
                const auto read=[&](const char *key,float &v)
                { lua_getfield(lua,-1,key); v=static_cast<float>(luaL_checknumber(lua,-1)); lua_pop(lua,1); };
                read("x",dabs[i].x); read("y",dabs[i].y); read("radius",dabs[i].radius);
                read("strength",dabs[i].strength); read("height",dabs[i].height);
                lua_getfield(lua,-1,"mode");
                const char *mode=luaL_checkstring(lua,-1);
                if (std::strcmp(mode,"raise")==0) dabs[i].mode=IMAGE_MESH_BRUSH::RAISE;
                else if (std::strcmp(mode,"lower")==0) dabs[i].mode=IMAGE_MESH_BRUSH::LOWER;
                else if (std::strcmp(mode,"flatten")==0) dabs[i].mode=IMAGE_MESH_BRUSH::FLATTEN;
                else if (std::strcmp(mode,"smooth")==0) dabs[i].mode=IMAGE_MESH_BRUSH::SMOOTH;
                else luaL_error(lua,"heightEdits mode must be raise, lower, flatten or smooth");
                lua_pop(lua,2);
            }
        }
        lua_pop(lua,1);
        lua_getfield(lua,optionIndex,"holes");
        if (!lua_isnil(lua,-1))
        {
            luaL_checktype(lua,-1,LUA_TTABLE);
            const size_t count=lua_rawlen(lua,-1);
            if (count>16) luaL_error(lua,"At most 16 holes are supported");
            options.holes=holes; options.holeCount=static_cast<uint32_t>(count);
            uint32_t offset=0;
            for (size_t h=0;h<count;++h)
            {
                lua_rawgeti(lua,-1,h+1);luaL_checktype(lua,-1,LUA_TTABLE);
                const size_t n=lua_rawlen(lua,-1);
                if (n<3 || n>IMAGE_MESH_MAX_CONTOUR_POINTS) luaL_error(lua,"Each hole needs 3..4096 points");
                holes[h].points=holePoints+offset;holes[h].count=static_cast<uint32_t>(n);
                for (size_t i=0;i<n;++i)
                {
                    lua_rawgeti(lua,-1,i+1);luaL_checktype(lua,-1,LUA_TTABLE);
                    lua_getfield(lua,-1,"x");holePoints[offset].x=static_cast<float>(luaL_checknumber(lua,-1));lua_pop(lua,1);
                    lua_getfield(lua,-1,"y");holePoints[offset].y=static_cast<float>(luaL_checknumber(lua,-1));lua_pop(lua,2);
                    ++offset;
                }
                lua_pop(lua,1);
            }
        }
        lua_pop(lua,1);
        lua_getfield(lua, optionIndex, "shape");
        if (!lua_isnil(lua, -1))
        {
            const char *shape = luaL_checkstring(lua, -1);
            if (std::strcmp(shape, "rectangle") == 0) options.shape = IMAGE_MESH_SHAPE::RECTANGLE;
            else if (std::strcmp(shape, "ellipse") == 0) options.shape = IMAGE_MESH_SHAPE::ELLIPSE;
            else if (std::strcmp(shape, "polygon") == 0) options.shape = IMAGE_MESH_SHAPE::POLYGON;
            else luaL_error(lua, "shape must be rectangle, ellipse or polygon");
        }
        lua_pop(lua, 1);
        if (options.shape == IMAGE_MESH_SHAPE::POLYGON)
        {
            lua_getfield(lua, optionIndex, "contour");
            luaL_checktype(lua, -1, LUA_TTABLE);
            const size_t count = lua_rawlen(lua, -1);
            if (count < 3 || count > IMAGE_MESH_MAX_CONTOUR_POINTS) luaL_error(lua, "contour needs 3..4096 points");
            options.contourCount = static_cast<uint32_t>(count);
            options.contour = contour;
            for (size_t i = 0; i < count; ++i)
            {
                lua_rawgeti(lua, -1, static_cast<lua_Integer>(i + 1));
                luaL_checktype(lua, -1, LUA_TTABLE);
                lua_getfield(lua, -1, "x"); contour[i].x = static_cast<float>(luaL_checknumber(lua, -1)); lua_pop(lua, 1);
                lua_getfield(lua, -1, "y"); contour[i].y = static_cast<float>(luaL_checknumber(lua, -1)); lua_pop(lua, 1);
                lua_pop(lua, 1);
            }
            lua_pop(lua, 1);
        }
    }

    int onGetImageMeshSideContourLua(lua_State *lua)
    {
        IMAGE_MESH_OPTIONS options; auto *storage=imageMeshContourStorage(lua); IMAGE_MESH_POINT inner[2 * IMAGE_MESH_MAX_CONTOUR_POINTS]; IMAGE_MESH_DAB dabs[4096]; IMAGE_MESH_HOLE holes[16]; IMAGE_MESH_HEIGHT_AREA areas[32]; IMAGE_MESH_POINT areaPoints[4096];
        IMAGE_MESH_CURVED_NODE nodes[32];IMAGE_MESH_POINT nodePoints[4096];
        readImageMeshOptions(lua,options,storage->contour,dabs,holes,storage->holePoints,areas,areaPoints,nodes,nodePoints,1);
        uint32_t count=2 * IMAGE_MESH_MAX_CONTOUR_POINTS; float maximum=0; char error[512]="";
        if (!getImageMeshSideContour(options,inner,count,maximum,error,sizeof(error)))
        {
            lua_pushnil(lua); lua_pushstring(lua,error); lua_pushnumber(lua,maximum); return 3;
        }
        lua_createtable(lua,static_cast<int>(count),0);
        for (uint32_t i=0;i<count;++i)
        {
            lua_createtable(lua,0,2);
            lua_pushnumber(lua,inner[i].x); lua_setfield(lua,-2,"x");
            lua_pushnumber(lua,inner[i].y); lua_setfield(lua,-2,"y");
            lua_rawseti(lua,-2,i+1);
        }
        lua_pushnumber(lua,maximum); return 2;
    }

    int onExportImageMeshTextureLua(lua_State *lua)
    {
        const char *source=luaL_checkstring(lua,1),*output=luaL_checkstring(lua,2);
        float bounds[4],transform[4];
        for (int i=0;i<4;++i) bounds[i]=static_cast<float>(luaL_checknumber(lua,3+i));
        const lua_Integer padding=luaL_optinteger(lua,7,4);
        luaL_argcheck(lua,padding>=0 && padding<=32,7,"padding must be 0..32");
        char error[512]="";
        if (!exportImageMeshTexture(source,output,bounds,static_cast<uint32_t>(padding),transform,error,sizeof(error)))
        { lua_pushnil(lua); lua_pushstring(lua,error); return 2; }
        for (float value:transform) lua_pushnumber(lua,value);
        return 4;
    }

    int onGenerateImageMeshMapLua(lua_State *lua)
    {
        const char *path=luaL_checkstring(lua,1);
        const char *output=luaL_checkstring(lua,3);
        if (!lua_isnoneornil(lua,4)) luaL_checktype(lua,4,LUA_TBOOLEAN);
        const bool overlay=lua_toboolean(lua,4)!=0;
        IMAGE_MESH_OPTIONS options; auto *storage=imageMeshContourStorage(lua); IMAGE_MESH_DAB dabs[4096]; IMAGE_MESH_HOLE holes[16]; IMAGE_MESH_HEIGHT_AREA areas[32]; IMAGE_MESH_POINT areaPoints[4096];
        IMAGE_MESH_CURVED_NODE nodes[32];IMAGE_MESH_POINT nodePoints[4096];
        readImageMeshOptions(lua,options,storage->contour,dabs,holes,storage->holePoints,areas,areaPoints,nodes,nodePoints);
        char error[512]="";
        if (!generateImageMeshMap(path,options,output,overlay,error,sizeof(error)))
        {
            lua_pushnil(lua); lua_pushstring(lua,error); return 2;
        }
        lua_pushboolean(lua,true); return 1;
    }

    namespace
    {
        std::atomic<bool> imageMeshWorkerBusy{false};
        std::atomic<bool> imageMapWorkerBusy{false};
    }

    IMAGE_MESH_JOB_LUA::IMAGE_MESH_JOB_LUA() = default;

    IMAGE_MESH_JOB_LUA::~IMAGE_MESH_JOB_LUA()
    {
        cancelled.store(true);
        if (worker.joinable()) worker.join();
    }

    void IMAGE_MESH_JOB_LUA::snapshot(const char *source,const IMAGE_MESH_OPTIONS &o)
    {
        path=source;options=o;
        if (o.heightImage) { heightImage=o.heightImage;options.heightImage=heightImage.c_str(); }
        if (o.sideTexture) { side=o.sideTexture;options.sideTexture=side.c_str(); }
        if (o.backTexture) { back=o.backTexture;options.backTexture=back.c_str(); }
        if (o.contourCount) { contour.assign(o.contour,o.contour+o.contourCount);options.contour=contour.data(); }
        if (o.heightEditCount) { dabs.assign(o.heightEdits,o.heightEdits+o.heightEditCount);options.heightEdits=dabs.data(); }
        holes.resize(o.holeCount);holePoints.resize(o.holeCount);
        for (size_t i=0;i<holes.size();++i)
        {
            const auto &h=o.holes[i];holePoints[i].assign(h.points,h.points+h.count);
            holes[i]={holePoints[i].data(),h.count};
        }
        options.holes=holes.data();
        areas.resize(o.heightAreaCount);areaPoints.resize(o.heightAreaCount);
        for (size_t i=0;i<areas.size();++i)
        {
            const auto &a=o.heightAreas[i];areaPoints[i].assign(a.points,a.points+a.count);
            areas[i]=a;areas[i].points=areaPoints[i].data();
        }
        options.heightAreas=areas.data();
        curvedNodes.resize(o.curvedNodeCount);curvedPoints.resize(o.curvedNodeCount);
        for (size_t i=0;i<curvedNodes.size();++i)
        {
            const auto &node=o.curvedNodes[i];curvedPoints[i].assign(node.points,node.points+node.count);
            curvedNodes[i]=node;curvedNodes[i].points=curvedPoints[i].data();
        }
        options.curvedNodes=curvedNodes.data();
        options.progressContext=this;
        options.progress=[](void *context,const char *label,float value) {
            auto &job=*static_cast<IMAGE_MESH_JOB_LUA *>(context);
            // Stage percentages are estimates. Never move backwards between refinement passes.
            if (value>=job.progress.load(std::memory_order_relaxed))
            {
                job.stage.store(label,std::memory_order_relaxed);
                job.progress.store(value,std::memory_order_relaxed);
            }
            return !job.cancelled.load(std::memory_order_relaxed);
        };
        if (!mapJob) result=std::make_unique<MESH_DEBUG_LUA>();
    }

    void IMAGE_MESH_JOB_LUA::run()
    {
        try
        {
            char message[512]="";
            const bool ok=mapJob?generateImageMeshMap(path.c_str(),options,output.c_str(),overlay,message,sizeof(message)):
                generateImageMesh(path.c_str(),options,result->mesh,report,message,sizeof(message));
            if (!ok) error=message;
            state.store(ok?STATE::COMPLETED:STATE::FAILED,std::memory_order_release);
        }
        catch (const std::exception &e)
        {
            error=e.what();state.store(STATE::FAILED,std::memory_order_release);
        }
        catch (...)
        {
            error="Image mesh worker failed";state.store(STATE::FAILED,std::memory_order_release);
        }
        (mapJob?imageMapWorkerBusy:imageMeshWorkerBusy).store(false,std::memory_order_release);
    }

    namespace
    {
        constexpr const char *imageMeshJobType="mbm.imageMeshJob";
        IMAGE_MESH_JOB_LUA *imageMeshJob(lua_State *lua)
        {
            auto **job=static_cast<IMAGE_MESH_JOB_LUA **>(luaL_checkudata(lua,1,imageMeshJobType));
            if (!*job) luaL_error(lua,"Image mesh job is closed");
            return *job;
        }
        int onDestroyImageMeshJobLua(lua_State *lua)
        {
            auto **job=static_cast<IMAGE_MESH_JOB_LUA **>(luaL_checkudata(lua,1,imageMeshJobType));
            delete *job;*job=nullptr;return 0;
        }
        int onCancelImageMeshJobLua(lua_State *lua)
        {
            auto *job=imageMeshJob(lua);
            job->cancelled.store(true,std::memory_order_relaxed);
            return 0;
        }
        int onGetImageMeshJobStatusLua(lua_State *lua)
        {
            auto *job=imageMeshJob(lua);
            const auto state=job->state.load(std::memory_order_acquire);
            const char *name="running";
            if (state!=IMAGE_MESH_JOB_LUA::STATE::RUNNING)
            {
                if (job->worker.joinable()) job->worker.join();
                if (job->taken) name="consumed";
                else if (job->cancelled.load()) name="cancelled";
                else if (state==IMAGE_MESH_JOB_LUA::STATE::COMPLETED) name="completed";
                else name="failed";
            }
            lua_createtable(lua,0,4);
            lua_pushstring(lua,name);lua_setfield(lua,-2,"state");
            lua_pushnumber(lua,job->progress.load());lua_setfield(lua,-2,"progress");
            lua_pushstring(lua,job->stage.load());lua_setfield(lua,-2,"stage");
            if (state==IMAGE_MESH_JOB_LUA::STATE::FAILED && !job->cancelled.load())
            { lua_pushstring(lua,job->error.c_str());lua_setfield(lua,-2,"error"); }
            return 1;
        }
        int onTakeImageMeshJobResultLua(lua_State *lua)
        {
            auto *job=imageMeshJob(lua);
            if (job->state.load(std::memory_order_acquire)!=IMAGE_MESH_JOB_LUA::STATE::COMPLETED || job->taken || job->cancelled.load())
            { lua_pushnil(lua);lua_pushliteral(lua,"Image mesh result is unavailable");return 2; }
            if (job->worker.joinable()) job->worker.join();
            if (job->mapJob) { job->taken=true;lua_pushboolean(lua,true);return 1; }
            lua_pushcfunction(lua,onNewMeshDebugLua);lua_call(lua,0,1);
            auto **asset=static_cast<MESH_DEBUG_LUA **>(lua_check_userType(lua,1,lua_gettop(lua),L_USER_TYPE_MESH_DEBUG));
            delete *asset;*asset=job->result.release();job->taken=true;
            lua_createtable(lua,0,4);
            lua_pushinteger(lua,job->report.vertices);lua_setfield(lua,-2,"vertices");
            lua_pushinteger(lua,job->report.triangles);lua_setfield(lua,-2,"triangles");
            lua_pushnumber(lua,job->report.minHeight);lua_setfield(lua,-2,"minHeight");
            lua_pushnumber(lua,job->report.maxHeight);lua_setfield(lua,-2,"maxHeight");
            lua_pushnumber(lua,job->report.bevelMaximumWidth);lua_setfield(lua,-2,"bevelMaximumWidth");
            if (job->report.curvedSourceTriangles)
            {
                lua_pushinteger(lua,job->report.curvedSourceTriangles);lua_setfield(lua,-2,"curvedSourceTriangles");
                lua_pushinteger(lua,job->report.curvedResultTriangles);lua_setfield(lua,-2,"curvedResultTriangles");
                lua_pushnumber(lua,job->report.curvedMaximumError);lua_setfield(lua,-2,"curvedMaximumError");
                lua_pushboolean(lua,job->report.curvedTargetReached);lua_setfield(lua,-2,"curvedTargetReached");
            }
            return 2;
        }
    }

    static int startImageMeshJob(lua_State *lua, bool mapJob)
    {
        const char *path=luaL_checkstring(lua,1);
        const char *output=mapJob?luaL_checkstring(lua,3):nullptr;
        if (mapJob && !lua_isnoneornil(lua,4)) luaL_checktype(lua,4,LUA_TBOOLEAN);
        const bool overlay=mapJob && lua_toboolean(lua,4)!=0;
        IMAGE_MESH_OPTIONS options;auto *storage=imageMeshContourStorage(lua); IMAGE_MESH_POINT areaPoints[4096];
        IMAGE_MESH_DAB dabs[4096];IMAGE_MESH_HOLE holes[16];IMAGE_MESH_HEIGHT_AREA areas[32];
        IMAGE_MESH_CURVED_NODE nodes[32];IMAGE_MESH_POINT nodePoints[4096];
        readImageMeshOptions(lua,options,storage->contour,dabs,holes,storage->holePoints,areas,areaPoints,nodes,nodePoints);
        if (luaL_newmetatable(lua,imageMeshJobType))
        {
            const luaL_Reg methods[]={{"getStatus",onGetImageMeshJobStatusLua},{"cancel",onCancelImageMeshJobLua},
                {"takeResult",onTakeImageMeshJobResultLua},{"close",onDestroyImageMeshJobLua},{"__gc",onDestroyImageMeshJobLua},{nullptr,nullptr}};
            luaL_setfuncs(lua,methods,0);lua_pushvalue(lua,-1);lua_setfield(lua,-2,"__index");
            lua_pushliteral(lua,"image mesh job");lua_setfield(lua,-2,"__metatable");
        }
        lua_pop(lua,1);
        auto **handle=static_cast<IMAGE_MESH_JOB_LUA **>(lua_newuserdatauv(lua,sizeof(IMAGE_MESH_JOB_LUA *),0));
        *handle=nullptr;luaL_setmetatable(lua,imageMeshJobType);
        bool expected=false;
        auto &busy=mapJob?imageMapWorkerBusy:imageMeshWorkerBusy;
        if (!busy.compare_exchange_strong(expected,true))
        { lua_pop(lua,1);lua_pushnil(lua);lua_pushstring(lua,mapJob?"Another image map generation is running":"Another image mesh generation is running");return 2; }
        try
        {
            *handle=new IMAGE_MESH_JOB_LUA;
            (*handle)->mapJob=mapJob;(*handle)->overlay=overlay;
            if (output) (*handle)->output=output;
            (*handle)->snapshot(path,options);
            auto *job=*handle;job->worker=std::thread([job]() { job->run(); });
        }
        catch (const std::exception &e)
        {
            delete *handle;*handle=nullptr;busy.store(false);
            lua_pop(lua,1);lua_pushnil(lua);lua_pushstring(lua,e.what());return 2;
        }
        return 1;
    }

    int onStartImageMeshLua(lua_State *lua) { return startImageMeshJob(lua,false); }
    int onStartImageMeshMapLua(lua_State *lua) { return startImageMeshJob(lua,true); }

    int onGenerateImageMeshLua(lua_State *lua)
    {
        const char *path=luaL_checkstring(lua,1);
        IMAGE_MESH_OPTIONS options; auto *storage=imageMeshContourStorage(lua); IMAGE_MESH_DAB dabs[4096]; IMAGE_MESH_HOLE holes[16]; IMAGE_MESH_HEIGHT_AREA areas[32]; IMAGE_MESH_POINT areaPoints[4096];
        IMAGE_MESH_CURVED_NODE nodes[32];IMAGE_MESH_POINT nodePoints[4096];
        readImageMeshOptions(lua,options,storage->contour,dabs,holes,storage->holePoints,areas,areaPoints,nodes,nodePoints);
        const int assetIndex=lua_gettop(lua)+1;
        lua_pushcfunction(lua, onNewMeshDebugLua);
        lua_call(lua, 0, 1);
        MESH_DEBUG_LUA *asset = getMeshDebugFromRawTable(lua, 1, assetIndex);
        IMAGE_MESH_REPORT report;
        char error[512] = "";
        if (!generateImageMesh(path, options, asset->mesh, report, error, sizeof(error)))
        {
            lua_pop(lua, 1);
            lua_pushnil(lua);
            lua_pushstring(lua, error);
            return 2;
        }
        lua_newtable(lua);
        lua_pushinteger(lua, report.vertices); lua_setfield(lua, -2, "vertices");
        lua_pushinteger(lua, report.triangles); lua_setfield(lua, -2, "triangles");
        lua_pushnumber(lua, report.minHeight); lua_setfield(lua, -2, "minHeight");
        lua_pushnumber(lua, report.maxHeight); lua_setfield(lua, -2, "maxHeight");
        lua_pushnumber(lua, report.bevelMaximumWidth); lua_setfield(lua, -2, "bevelMaximumWidth");
        if (report.curvedSourceTriangles)
        {
            lua_pushinteger(lua,report.curvedSourceTriangles);lua_setfield(lua,-2,"curvedSourceTriangles");
            lua_pushinteger(lua,report.curvedResultTriangles);lua_setfield(lua,-2,"curvedResultTriangles");
            lua_pushnumber(lua,report.curvedMaximumError);lua_setfield(lua,-2,"curvedMaximumError");
            lua_pushboolean(lua,report.curvedTargetReached);lua_setfield(lua,-2,"curvedTargetReached");
        }
        return 2;
    }

    int onDestroyMeshDebugLua(lua_State *lua)
    {
        auto **ud = static_cast<MESH_DEBUG_LUA **>(
            lua_check_userType(lua, 1, 1, L_USER_TYPE_MESH_DEBUG));
        MESH_DEBUG_LUA *meshDebug = *ud;
        if (!meshDebug)
            return 0;
    #if DEBUG_FREE_LUA
        static int  num      = 1;
        const char *fileName = meshDebug->getFileName();
        PRINT_IF_DEBUG( "free mesh-debug [%s] [%d]\n", fileName ? fileName : "NULL", num++);
    #endif
        delete meshDebug;
        *ud = nullptr;
        return 0;
    }

    void registerClassAuto(lua_State *lua);

    int onLoadSpritePreviewMeshDebugLua(lua_State *lua)
    {
        SPRITE *sprite = getSpriteFromRawTable(lua, 1, 2);
        const char *path = luaL_optstring(lua, 3, nullptr);
        lua_pushboolean(lua, SPRITE_EDITOR_ACCESS::loadPreview(*sprite, path));
        return 1;
    }

    int onLoadMeshPreviewMeshDebugLua(lua_State *lua)
    {
        MESH *object = getMeshFromRawTable(lua, 1, 2);
        luaL_argcheck(lua, lua_gettop(lua) <= 5, 5, "expected mesh, path, optional frame and subset");
        const char *path = luaL_optstring(lua, 3, nullptr);
        const bool hasFrame = lua_gettop(lua) >= 4 && !lua_isnil(lua, 4);
        const bool hasSubset = lua_gettop(lua) >= 5 && !lua_isnil(lua, 5);
        if (hasFrame != hasSubset)
            return luaL_error(lua, "frame and subset must be provided together");
        if (hasFrame)
        {
            luaL_argcheck(lua, path != nullptr, 3, "path is required for a frame/subset preview");
            const lua_Integer frame = luaL_checkinteger(lua, 4);
            const lua_Integer subset = luaL_checkinteger(lua, 5);
            luaL_argcheck(lua, frame > 0, 4, "frame index must be one-based");
            luaL_argcheck(lua, subset > 0, 5, "subset index must be one-based");
            lua_pushboolean(lua, MESH_EDITOR_ACCESS::loadPreview(
                *object, path, static_cast<uint32_t>(frame - 1), static_cast<uint32_t>(subset - 1)));
            return 1;
        }
        lua_pushboolean(lua, MESH_EDITOR_ACCESS::loadPreview(*object, path));
        return 1;
    }

    int onLoadSkeletalAnimationPreviewMeshDebugLua(lua_State *lua)
    {
        luaL_argcheck(lua, lua_gettop(lua) == 6, 6,
            "expected mesh, name, duration, loop and payload");
        MESH *object = getMeshFromRawTable(lua, 1, 2);
        const char *name = luaL_checkstring(lua, 3);
        const float duration = static_cast<float>(luaL_checknumber(lua, 4));
        const bool loop = lua_toboolean(lua, 5) != 0;
        luaL_checktype(lua, 6, LUA_TTABLE);
        const lua_Integer itemCount = static_cast<lua_Integer>(lua_rawlen(lua, 6));
        luaL_argcheck(lua, itemCount > 0 &&
            static_cast<uint64_t>(itemCount) <= std::numeric_limits<uint32_t>::max(),
            6, "skeletal preview payload must contain keys");

        std::vector<uint64_t> boneIds;
        std::vector<uint8_t> channelMasks;
        std::vector<SKELETAL_KEY_INFO> keys;
        boneIds.reserve(static_cast<size_t>(itemCount));
        channelMasks.reserve(static_cast<size_t>(itemCount));
        keys.reserve(static_cast<size_t>(itemCount));
        for (lua_Integer itemIndex = 1; itemIndex <= itemCount; ++itemIndex)
        {
            lua_rawgeti(lua, 6, itemIndex);
            luaL_checktype(lua, -1, LUA_TTABLE);
            const auto integerAt = [lua](const int index)
            {
                lua_rawgeti(lua, -1, index);
                const lua_Integer value = luaL_checkinteger(lua, -1);
                lua_pop(lua, 1);
                return value;
            };
            const auto numberAt = [lua](const int index)
            {
                lua_rawgeti(lua, -1, index);
                const float value = static_cast<float>(luaL_checknumber(lua, -1));
                lua_pop(lua, 1);
                return value;
            };
            const lua_Integer mask = integerAt(2);
            if (mask <= 0 || mask > 7)
                return luaL_error(lua, "canonical preview channel mask must contain only T/R/S channels");
            lua_rawgeti(lua, -1, 1);
            const char *boneIdText = luaL_checkstring(lua, -1);
            char *boneIdEnd = nullptr;
            const uint64_t boneId = static_cast<uint64_t>(
                std::strtoull(boneIdText, &boneIdEnd, 16));
            if (!boneIdText[0] || !boneIdEnd || *boneIdEnd != '\0')
                return luaL_error(lua, "canonical preview bone ID must be hexadecimal");
            lua_pop(lua, 1);
            boneIds.push_back(boneId);
            channelMasks.push_back(static_cast<uint8_t>(mask));
            SKELETAL_KEY_INFO key;
            key.time = numberAt(3);
            key.localTranslation = VEC3(numberAt(4), numberAt(5), numberAt(6));
            key.localRotationX = numberAt(7);
            key.localRotationY = numberAt(8);
            key.localRotationZ = numberAt(9);
            key.localRotationW = numberAt(10);
            key.localScale = VEC3(numberAt(11), numberAt(12), numberAt(13));
            key.easing = static_cast<uint8_t>(integerAt(14));
            key.bezierX1 = numberAt(15);
            key.bezierY1 = numberAt(16);
            key.bezierX2 = numberAt(17);
            key.bezierY2 = numberAt(18);
            keys.push_back(key);
            lua_pop(lua, 1);
        }
        lua_pushboolean(lua, MESH_EDITOR_ACCESS::setSkeletalAnimationPreview(*object, name,
            duration, loop, boneIds.data(), channelMasks.data(), keys.data(),
            static_cast<uint32_t>(keys.size())));
        return 1;
    }

    int onClearSkeletalAnimationPreviewMeshDebugLua(lua_State *lua)
    {
        luaL_argcheck(lua, lua_gettop(lua) == 2, 2, "expected mesh");
        MESH *object = getMeshFromRawTable(lua, 1, 2);
        lua_pushboolean(lua, MESH_EDITOR_ACCESS::clearSkeletalAnimationPreview(*object));
        return 1;
    }

    int onCommitSkeletalAnimationPreviewMeshDebugLua(lua_State *lua)
    {
        luaL_argcheck(lua, lua_gettop(lua) == 2, 2, "expected mesh");
        MESH *object = getMeshFromRawTable(lua, 1, 2);
        lua_pushboolean(lua, MESH_EDITOR_ACCESS::commitSkeletalAnimationPreview(*object));
        return 1;
    }

    void registerClassMeshDebug(lua_State *lua)
    {
        luaL_Reg regFrameMeshMethods[] = {{"new", onNewMeshDebugLua},
                                          {"loadSpritePreview", onLoadSpritePreviewMeshDebugLua},
                                          {"loadMeshPreview", onLoadMeshPreviewMeshDebugLua},
                                          {"loadSkeletalAnimationPreview", onLoadSkeletalAnimationPreviewMeshDebugLua},
                                          {"clearSkeletalAnimationPreview", onClearSkeletalAnimationPreviewMeshDebugLua},
                                          {"commitSkeletalAnimationPreview", onCommitSkeletalAnimationPreviewMeshDebugLua},
                                          {"__newindex", onNewIndexMeshDebug},
                                          {"__index", onIndexMeshDebug},
                                          {"__gc", onDestroyMeshDebugLua},
                                          {"fakeRelease", onFakeReleaseMeshManagerLua},
                                          {"getInfo", onGetInfoMeshDebugLua},
                                          {"getType", onGetTypeMeshDebugLua},
										  {"getExt", onGetStaticExtensionLua},
                                          {nullptr, nullptr}};
        luaL_newmetatable(lua, "_mbmMeshDebug");
        luaL_setfuncs(lua, regFrameMeshMethods, 0);
        lua_setglobal(lua, "meshDebug");
        lua_settop(lua,0);
        registerClassAuto(lua);
    }

    int onNewAutoLua(lua_State *lua)
    {
        MESH_MBM_DEBUG  meshTmp;
        const char* fileName            = luaL_checkstring(lua,2);//auto sFileName (2ds|2dw|3d) x,y,z
        const util::TYPE_MESH   typeOut = meshTmp.getType(fileName);
        lua_remove(lua,1);//auto sFileName (2ds|2dw|3d) x,y,z ----> sFileName (2ds|2dw|3d) x,y,z

        switch (typeOut)
        {
            case util::TYPE_MESH_3D:
            {
                onNewMeshLua(lua);
                lua_pushstring(lua,"mesh");
                return 2;
            }
            case util::TYPE_MESH_SPRITE:
            {
                onNewSpriteLua(lua);
                lua_pushstring(lua,"sprite");
                return 2;
            }
            case util::TYPE_MESH_FONT:
            {
                if(lua_gettop(lua) > 1)//sFileName (2ds|2dw|3d) x,y,z
                    lua_remove(lua,2);//remove (2ds|2dw|3d) --->sFileName x,y,z
                lua_pushstring(lua,fileName);//sFileName sFileName (no matter the first one)
                if(lua_gettop(lua) > 2)//sFileName
                    lua_insert(lua,2);
                onNewFontLua(lua);
                lua_pushstring(lua,"font");
                return 2;
            }
            case util::TYPE_MESH_TEXTURE:
            {
                bool bIsImage,bIsMesh,bIsUnknown = false;
                const char* ext = meshTmp.getValidExtension(fileName,bIsImage,bIsMesh,bIsUnknown);
                if(ext && strcmp(ext,"GIF") == 0 )
                {
                    onNewGifViewLua(lua);
                    lua_pushstring(lua,"gif");

                }
                else
                {
                    onNewTextureViewLua(lua);
                    lua_pushstring(lua,"texture");
                }
                return 2;
            }
            case util::TYPE_MESH_PARTICLE:
            {
                onNewParticleLua(lua);
                lua_pushstring(lua,"particle");
                return 2;
            }
			case util::TYPE_MESH_TILE_MAP:
			{
				onNewSpriteLua(lua);
				lua_pushstring(lua, "tile");
				return 2;
			}
            default:
                return lua_error_debug(lua, "Failed to get type of mesh in the file:% \nexpected extension:%s",fileName," msh, spt, fnt, ptl ");
        }
    }

    void registerClassAuto(lua_State *lua)
    {
        luaL_Reg regAutoMethods[] = {{"new", onNewAutoLua},
                                          {nullptr, nullptr}};
        luaL_newmetatable(lua, "_mbmAuto");
        luaL_setfuncs(lua, regAutoMethods, 0);
        lua_setglobal(lua, "auto");
        lua_settop(lua,0);
    }

};
