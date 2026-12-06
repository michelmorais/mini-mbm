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

#include <plugin-helper/user-data-lua.h>
#include <lua-wrap/render-table/animation-lua.h>
#include <core_mbm/animation.h>
#include <core_mbm/renderizable.h>
#include <core_mbm/device.h>
#include <core_mbm/mesh-manager.h>
#include <core_mbm/blend.h>
#include <core_mbm/scene.h>
#include <core_mbm/texture-manager.h>
#include <platform/mismatch-platform.h>

extern "C"
{
    #include <lua.h>
    #include <lauxlib.h>
    #include <lualib.h>
}

#include <cmath>
#include <cfloat>
#include <cstring>

namespace mbm
{
    ANIMATION_MANAGER *getAnimationManagerFromRawTable(lua_State *lua, const int rawi, const int indexTable,RENDERIZABLE **renderizable)
    {
        RENDERIZABLE *        ptr       = getRenderizableFromRawTable(lua, rawi,indexTable);
        auto *animation                 = ptr->getAnimationManager();
        if (animation && renderizable)
            *renderizable = ptr;
        else if(animation == nullptr)
            lua_error_debug(lua, "\nObject [%s] has no animation control\n",ptr->getTypeClassName());
        return animation;
    }

    int onGetAnimationsManagerLua(lua_State *lua)
    {
        const int top                 = lua_gettop(lua);
        const int indexAnim           = top > 1 ? luaL_checkinteger(lua,2) - 1 : -1;
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        ANIMATION *        anim       = nullptr;
        if(indexAnim > -1)
            anim       = animations->getAnimation(indexAnim);
        else
            anim       = animations->getAnimation();
        if (anim)
        {
            lua_pushstring(lua, anim->getNameAnimation());
            lua_pushinteger(lua, animations->getIndexAnimation() + 1);
        }
        else
        {
            lua_pushstring(lua, "erro");
            lua_pushnil(lua);
        }
        return 2;
    }

    int onSetAnimationsManagerLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top >= 2)
        {
            ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
            if (lua_type(lua, 2) == LUA_TNUMBER)
            {
                const unsigned int index = lua_tointeger(lua, 2) - 1;
                animations->setAnimationByIndex(index); //-V522
            }
            else
            {
                const char *name = luaL_checkstring(lua, 2);
                animations->setAnimation(name);
            }
        }
        else
        {
            return lua_error_debug(lua, "\nexpected setAnim([number] or [string])\n");
        }
        return 0;
    }

    int onGetIndexFrameAnimationsManagerLua(lua_State *lua)
    {
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        ANIMATION *   anim       = animations->getAnimation(); //-V522
        if (anim)
            lua_pushinteger(lua, anim->getIndexCurrentFrame() + 1);
        else
            lua_pushinteger(lua, 0);
        return 1;
    }

    int onSetIndexFrameAnimationsManagerLua(lua_State *lua)
    {
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        ANIMATION *anim = animations->getAnimation();
        const lua_Integer frame = luaL_checkinteger(lua, 2);
        if (!anim || frame < static_cast<lua_Integer>(anim->getIndexInitialFrame()) + 1 ||
            frame > static_cast<lua_Integer>(anim->getIndexFinalFrame()) + 1)
            return lua_error_debug(lua, "Frame outside the selected animation interval");
        anim->setType(TYPE_ANIMATION_PAUSED);
        anim->setIndexCurrentFrame(static_cast<int>(frame - 1));
        return 0;
    }

    int onRestartAnimationsManagerLua(lua_State *lua)
    {
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        animations->restartAnimation(); //-V522
        return 0;
    }

    int onIsEndedAnimationsManagerLua(lua_State *lua)
    {
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        ANIMATION *        anim       = animations->getAnimation(); //-V522
        if (anim)
            lua_pushboolean(lua, anim->isEnded());
        else
            lua_pushboolean(lua, 0);
        return 1;
    }

    void onEndAnimationCallBackAnimationsLua(const char *fileNameAnimation, RENDERIZABLE *renderer)
    {
        if (renderer)
        {
            auto *userData  = static_cast<USER_DATA_RENDER_LUA *>(renderer->getUserData());
            DEVICE *         device    = DEVICE::getInstance();
            auto * sceneData = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
            lua_State *           lua       = sceneData->lua;
            lua_rawgeti(lua, LUA_REGISTRYINDEX, userData->ref_CallBackAnimation);
            if (lua_isfunction(lua, -1))
            {
                userData->pushWeakTableLua(lua);
                if (!lua_istable(lua, -1))
                {
                    lua_pop(lua, 2);
                    return;
                }
                lua_pushstring(lua, fileNameAnimation);
                if (lua_pcall(lua, 2, 0, 0))
                    lua_error_debug(lua, "\n%s", luaL_checkstring(lua, -1));
            }
            else
            {
                lua_pop(lua, 1);
            }
        }
    }

    void onEndEffectCallBackAnimationsLua(const char *shaderName, RENDERIZABLE *renderizable)
    {
        if (renderizable)
        {
            auto *userData = static_cast<USER_DATA_RENDER_LUA *>(renderizable->getUserData());
            DEVICE *         device = DEVICE::getInstance();
            auto * sceneData = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
            lua_State *           lua = sceneData->lua;
            lua_rawgeti(lua, LUA_REGISTRYINDEX, userData->ref_CallBackEffectShader);
            if (lua_isfunction(lua, -1))
            {
                userData->pushWeakTableLua(lua);
                if (!lua_istable(lua, -1))
                {
                    lua_pop(lua, 2);
                    return;
                }
                lua_pushstring(lua, shaderName);
                if (lua_pcall(lua, 2, 0, 0))
                    lua_error_debug(lua, "\n%s", luaL_checkstring(lua, -1));
            }
            else
            {
                lua_pop(lua, 1);
            }
        }
    }

    int setCallBackEndAnimationsManagerLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top == 2)
        {
            RENDERIZABLE *        renderizable = nullptr;
            ANIMATION_MANAGER *   animations   = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
            if(renderizable && renderizable->getUserData())
            {
                auto *userData     = static_cast<USER_DATA_RENDER_LUA *>(renderizable->getUserData());
                userData->refWeakTableLua(lua, 1);
                userData->refFunctionLua(lua, 2, &userData->ref_CallBackAnimation);
                if(userData->ref_CallBackAnimation == LUA_NOREF)
                    animations->setOnEndAnimation(nullptr);
                else
                    animations->setOnEndAnimation(onEndAnimationCallBackAnimationsLua); //-V522
            }
        }
        return 0;
    }

    int setCallBackEndEffectLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top == 2)
        {
            RENDERIZABLE *        renderizable = nullptr;
            ANIMATION_MANAGER *   animations = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
            if(renderizable && renderizable->getUserData())
            {
                auto *userData = static_cast<USER_DATA_RENDER_LUA *>(renderizable->getUserData());
                userData->refWeakTableLua(lua, 1);
                userData->refFunctionLua(lua, 2, &userData->ref_CallBackEffectShader);
                if(userData->ref_CallBackEffectShader == LUA_NOREF)
                    animations->setOnEndFx(nullptr);
                else
                    animations->setOnEndFx(onEndEffectCallBackAnimationsLua); //-V522
            }
        }
        return 0;
    }

    
    int onSetAnimationTypeLua(lua_State *lua)
    {
        const int          top             = lua_gettop(lua);
        RENDERIZABLE *     renderizable    = nullptr;
        ANIMATION_MANAGER *animations      = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        auto * animation                   = animations->getAnimation();
        unsigned int old_type              = mbm::TYPE_ANIMATION_PAUSED;
        if(animation)
        {
            old_type = animation->getType();
            const unsigned int type = top >= 2 ? luaL_checkinteger(lua, 2) : 0;
            if(type >= mbm::TYPE_ANIMATION_PAUSED && type <= mbm::TYPE_ANIMATION_RECURSIVE_LOOP)
            {
                animation->setType(static_cast<mbm::TYPE_ANIMATION>(type));
            }
            else
            {
                lua_error_debug(lua,"expected type between %d-%d\ngot %d",mbm::TYPE_ANIMATION_PAUSED ,mbm::TYPE_ANIMATION_RECURSIVE_LOOP,type );
            }
        }
        lua_pushinteger(lua,old_type);
        return 1;
    }

    int onSetTextureAnimationLua(lua_State *lua)
    {
        const int          top             = lua_gettop(lua);
        RENDERIZABLE *     renderizable    = nullptr;
        ANIMATION_MANAGER *animations      = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        const int type                     = lua_type(lua,2);
        if(type == LUA_TSTRING)
        {
            const char *       fileNameTexture = lua_tostring(lua, 2);
            const bool         alpha           = top >= 3 ? (lua_toboolean(lua, 3) ? true : false) : true;
            const unsigned int stage           = top >= 4 ? luaL_checkinteger(lua, 4) : 1;

            if (stage > 2 || stage == 0)
            {
                lua_pushboolean(lua, 0);
                return lua_error_debug(lua, "stage must be 1 or 2");
            }
            else if(renderizable)
            {
                const bool ret = animations->setTexture(renderizable->getMesh(), fileNameTexture, stage-1, alpha); //-V522
                lua_pushboolean(lua, ret ? 1 : 0);
            }
        }
        else if(type == LUA_TNUMBER)
        {
            const float r = luaL_checknumber(lua,2);
            const float g = luaL_checknumber(lua,3);
            const float b = luaL_checknumber(lua,4);
            const float a = top > 4 ? luaL_checknumber(lua,5) : 1.0f;

            char color_hex[32] = {};
            const mbm::COLOR c(r,g,b,a);
            mbm::COLOR::getStringHexColorFromColor(c,color_hex,sizeof(color_hex));
            const bool ret = animations->setTexture(renderizable->getMesh(), color_hex, 0, true);
            lua_pushboolean(lua, ret ? 1 : 0);
        }
        else
        {
            return lua_error_debug(lua, "expected\n"
            "[texture_file_name], [alpha], [stage (1 or 2)]\n"
            "[red color (0-1)], [green color (0-1)], [blue color (0-1)], [alpha color (0-1)]\n"
            );
        }
        return 1;
    }

    static bool parseTextureRole(lua_State *lua, const int indexArg, TEXTURE_ROLE &outRole)
    {
        if (lua_type(lua, indexArg) == LUA_TSTRING)
        {
            const char *roleName = lua_tostring(lua, indexArg);
            if (strcasecmp(roleName, "diffuse") == 0 || strcasecmp(roleName, "primary") == 0)
                outRole = TEXTURE_ROLE_DIFFUSE;
            else if (strcasecmp(roleName, "fx") == 0 || strcasecmp(roleName, "animation_effect") == 0)
                outRole = TEXTURE_ROLE_ANIMATION_EFFECT;
            else if (strcasecmp(roleName, "normal") == 0)
                outRole = TEXTURE_ROLE_NORMAL;
            else if (strcasecmp(roleName, "specular") == 0)
                outRole = TEXTURE_ROLE_SPECULAR;
            else if (strcasecmp(roleName, "emissive") == 0)
                outRole = TEXTURE_ROLE_EMISSIVE;
            else if (strcasecmp(roleName, "mask") == 0)
                outRole = TEXTURE_ROLE_MASK;
            else
                return false;
            return true;
        }
        if (lua_type(lua, indexArg) == LUA_TNUMBER)
        {
            const int roleNumber = static_cast<int>(luaL_checkinteger(lua, indexArg));
            if (roleNumber < TEXTURE_ROLE_DIFFUSE || roleNumber > TEXTURE_ROLE_MASK)
                return false;
            outRole = static_cast<TEXTURE_ROLE>(roleNumber);
            return true;
        }
        return false;
    }

    int onSetMaterialTextureAnimationLua(lua_State *lua)
    {
        const int          top          = lua_gettop(lua);
        RENDERIZABLE *     renderizable = nullptr;
        ANIMATION_MANAGER *animations   = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        TEXTURE_ROLE       role         = TEXTURE_ROLE_DIFFUSE;
        if (!parseTextureRole(lua, 2, role))
            return lua_error_debug(lua, "Expected texture role [diffuse|normal|specular|emissive|mask|fx]");
        const char *fileNameTexture = luaL_checkstring(lua, 3);
        const bool     alpha        = top >= 4 ? (lua_toboolean(lua, 4) ? true : false) : true;
        ANIMATION *anim             = animations->getAnimation(); //-V522
        if (role == TEXTURE_ROLE_ANIMATION_EFFECT)
        {
            // FX is one shared texture per *animation* (mbm::FX::textureAnimationEffect), refreshed
            // into BUFFER_GL's per-stage texture map every draw call (FX::bindTextureAnimationEffect) -
            // writing straight to that map here would just get overwritten on the next frame.
            if (anim == nullptr)
            {
                lua_pushboolean(lua, 0);
                return 1;
            }
            if (fileNameTexture[0] == 0)
            {
                anim->getFx().textureAnimationEffect = nullptr;
            }
            else
            {
                TEXTURE *newTex = TEXTURE_MANAGER::getInstance()->load(fileNameTexture, alpha);
                if (newTex == nullptr)
                {
                    lua_pushboolean(lua, 0);
                    return 1;
                }
                anim->getFx().textureAnimationEffect = newTex;
            }
            lua_pushboolean(lua, 1);
            return 1;
        }
        const uint32_t subset = top >= 5 ? static_cast<uint32_t>(luaL_checkinteger(lua, 5) - 1) : 0;
        const int      curFrame = anim ? anim->getIndexCurrentFrame() : 0;
        const uint32_t frame    = top >= 6 ? static_cast<uint32_t>(luaL_checkinteger(lua, 6) - 1)
                                           : static_cast<uint32_t>(curFrame < 0 ? 0 : curFrame);
        const MESH_MBM *mesh        = renderizable->getMesh();
        const bool      ret         = mesh && mesh->setMaterialTexture(frame, subset, role, fileNameTexture, alpha);
        lua_pushboolean(lua, ret ? 1 : 0);
        return 1;
    }

    int onGetNormalMapSettingsAnimationLua(lua_State *lua)
    {
        RENDERIZABLE *renderizable = nullptr;
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        const ANIMATION *animation = animations->getAnimation();
        const int currentFrame = animation ? animation->getIndexCurrentFrame() : 0;
        const lua_Integer subsetArg = luaL_optinteger(lua, 2, 1);
        const lua_Integer frameArg = luaL_optinteger(lua, 3, currentFrame < 0 ? 1 : currentFrame + 1);
        const MESH_MBM *mesh = renderizable->getMesh();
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

    int onSetNormalMapSettingsAnimationLua(lua_State *lua)
    {
        RENDERIZABLE *renderizable = nullptr;
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        const ANIMATION *animation = animations->getAnimation();
        const int currentFrame = animation ? animation->getIndexCurrentFrame() : 0;
        const lua_Integer subsetArg = luaL_optinteger(lua, 4, 1);
        const lua_Integer frameArg = luaL_optinteger(lua, 5, currentFrame < 0 ? 1 : currentFrame + 1);
        const MESH_MBM *mesh = renderizable->getMesh();
        if (frameArg < 1 || static_cast<uint64_t>(frameArg) > UINT32_MAX || subsetArg < 1 || static_cast<uint64_t>(subsetArg) > UINT32_MAX)
            return lua_error_debug(lua, "Normal-map frame/subset index out of range");
        const auto frame = static_cast<uint32_t>(frameArg - 1);
        const auto subset = static_cast<uint32_t>(subsetArg - 1);
        const char *convention = luaL_checkstring(lua, 2);
        int greenSign = 1;
        if (strcmp(convention, "-Y") == 0) greenSign = -1;
        else if (strcmp(convention, "+Y") != 0)
            return lua_error_debug(lua, "Expected normal-map convention [+Y|-Y]");
        const lua_Number requestedStrength = luaL_checknumber(lua, 3);
        if (!std::isfinite(requestedStrength) || requestedStrength < 0 || requestedStrength > FLT_MAX)
            return lua_error_debug(lua, "Normal-map strength must be finite, non-negative and representable as float");
        const bool ok = mesh && mesh->setNormalMapSettings(frame, subset, greenSign, static_cast<float>(requestedStrength));
        lua_pushboolean(lua, ok);
        return 1;
    }

    int onGetMaterialTextureAnimationLua(lua_State *lua)
    {
        const int          top          = lua_gettop(lua);
        RENDERIZABLE *     renderizable = nullptr;
        ANIMATION_MANAGER *animations   = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        TEXTURE_ROLE       role         = TEXTURE_ROLE_DIFFUSE;
        if (!parseTextureRole(lua, 2, role))
            return lua_error_debug(lua, "Expected texture role [diffuse|normal|specular|emissive|mask|fx]");
        ANIMATION *anim = animations->getAnimation(); //-V522
        if (role == TEXTURE_ROLE_ANIMATION_EFFECT)
        {
            const TEXTURE *tex = anim ? anim->getFx().textureAnimationEffect : nullptr;
            if (tex)
                lua_pushstring(lua, tex->getFileNameTexture());
            else
                lua_pushnil(lua);
            return 1;
        }
        const uint32_t subset    = top >= 3 ? static_cast<uint32_t>(luaL_checkinteger(lua, 3) - 1) : 0;
        const int      curFrame  = anim ? anim->getIndexCurrentFrame() : 0;
        const uint32_t frame     = top >= 4 ? static_cast<uint32_t>(luaL_checkinteger(lua, 4) - 1)
                                            : static_cast<uint32_t>(curFrame < 0 ? 0 : curFrame);
        const MESH_MBM *mesh     = renderizable->getMesh();
        const TEXTURE * tex      = mesh ? mesh->getMaterialTexture(frame, subset, role) : nullptr;
        if (tex)
            lua_pushstring(lua, tex->getFileNameTexture());
        else
            lua_pushnil(lua);
        return 1;
    }

    const char *getNextNameAnim()
    {
        static char randomName[255] = "";
        static int  n               = 1;
        snprintf(randomName, sizeof(randomName), "anim_%d", n++);
        return randomName;
    }
    //- addAnim(    string* name,number* type,number* StartFrame,
    //          number* FinalFrame,number intervalBetweenFrames)
    //- Retorno: index[number], name[string]
    //
    int onAddAnimationsManagerLua(lua_State *lua)
    {
        const int          top          = lua_gettop(lua);
        RENDERIZABLE *     renderizable = nullptr;
        ANIMATION_MANAGER *animations   = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        const char *       name         = top >= 2 ? luaL_checkstring(lua, 2) : getNextNameAnim();
        const unsigned int type         = top >= 3 ? luaL_checkinteger(lua, 3) : 0;
        const unsigned int startFrame   = top >= 4 ? luaL_checkinteger(lua, 4) - 1 : 0;
        const unsigned int finalFrame   = top >= 5 ? luaL_checkinteger(lua, 5) - 1 : 0;
        const float        interval     = top >= 6 ? luaL_checknumber(lua, 6) : 1.0f;
        const unsigned int index        = animations->addAnimation(); //-V522
        ANIMATION *   anim         = animations->getAnimation(index);
        if (anim)
        {
            if (name)
                anim->setNameAnimation(name);
            if (type <= 6)
                anim->setType(static_cast<TYPE_ANIMATION>(type));
            //------------------------------------------------------------------------------------------------------------
            const MESH_MBM *   mesh        = renderizable->getMesh();
            const unsigned int tTotalFrame = mesh ? mesh->getTotalFrame() : 0;
            if (startFrame < tTotalFrame)
                anim->setIndexInitialFrame(startFrame);
            if (finalFrame < tTotalFrame)
                anim->setIndexFinalFrame(finalFrame);
            if (interval > 0.0f)
                anim->setIntervalChangeFrame(interval);
            lua_pushstring(lua, anim->getNameAnimation());
            lua_pushinteger(lua, index+1);
        }
        else
        {
            lua_pushnil(lua);
            lua_pushnil(lua);
        }
        return 2;
    }

    int onGetTotalFrameAnimationsManagerLua(lua_State *lua)
    {
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        if (animations)
        {
            int total = 0;
            const unsigned int s=animations->getTotalAnimation();
            for (unsigned int i = 0; i < s; ++i)
            {
                ANIMATION* anim = animations->getAnimation(i);
                const int finalFrame = anim->getIndexFinalFrame();
                const int initialFrame = anim->getIndexInitialFrame();
                total = total > finalFrame ? total : finalFrame;
                total = total > initialFrame ? total : initialFrame;
            }
            lua_pushinteger(lua, total+1);
        }
        else
        {
            lua_pushinteger(lua, 0);
        }
        return 1;
    }

    int onGetAnimationFrameRangeLua(lua_State *lua)
    {
        ANIMATION_MANAGER *animations = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        ANIMATION *animation = animations ? animations->getAnimation() : nullptr;
        if (!animation)
        {
            lua_pushinteger(lua, 0);
            lua_pushinteger(lua, 0);
            return 2;
        }
        lua_pushinteger(lua, animation->getIndexInitialFrame() + 1);
        lua_pushinteger(lua, animation->getIndexFinalFrame() + 1);
        return 2;
    }

    int onGetTotalAnimationsManagerLua(lua_State *lua)
    {
        RENDERIZABLE *          renderizable = nullptr;
        ANIMATION_MANAGER *anim         = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        if (anim)
            lua_pushinteger(lua, anim->getTotalAnimation());
        else
            lua_pushinteger(lua, 0);
        return 1;
    }

    int onSetRenderRenderizableState(lua_State *lua)
    {
        const char *errLog = "\nExpected:\n"
                             "[string value] or \n"
                             "[number value]\n"
                             "where:\n"
                             "value:\n"
                             "0 -  'disable'.\n"
                             "1 -  'zero'.\n"
                             "2 -  'one'.\n"
                             "3 -  'src_color'.\n"
                             "4 -  'inv_src_color'.\n"
                             "5 -  'src_alpha'.\n"
                             "6 -  'inv_src_alpha'.\n"
                             "7 -  'dest_alpha'.\n"
                             "8 -  'inv_dest_alpha'.\n"
                             "9 -  'dest_color'.\n"
                             "10 - 'inv_dest_color'.\n";
        const int top = lua_gettop(lua);
        if (top == 2)
        {
            RENDERIZABLE *          renderizable= nullptr;
            ANIMATION_MANAGER *animManager = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
            ANIMATION* anim                = animManager->getAnimation(); //-V522
            const int          t_arg_1      = lua_type(lua, 2);
            if (t_arg_1 == LUA_TSTRING)
            {
                const char *value = luaL_checkstring(lua, 2);
                if (strcmp("disable", value) == 0)
                    anim->setBlendState(BLEND_DISABLE);
                else if (strcmp("zero", value) == 0)
                    anim->setBlendState(BLEND_ZERO);
                else if (strcmp("one", value) == 0)
                    anim->setBlendState(BLEND_ONE);
                else if (strcmp("src_color", value) == 0)
                    anim->setBlendState(BLEND_SRCCOLOR);
                else if (strcmp("inv_src_color", value) == 0)
                    anim->setBlendState(BLEND_INVSRCCOLOR);
                else if (strcmp("src_alpha", value) == 0)
                    anim->setBlendState(BLEND_SRCALPHA);
                else if (strcmp("inv_src_alpha", value) == 0)
                    anim->setBlendState(BLEND_INVSRCALPHA);
                else if (strcmp("dest_alpha", value) == 0)
                    anim->setBlendState(BLEND_DESTALPHA);
                else if (strcmp("inv_dest_alpha", value) == 0)
                    anim->setBlendState(BLEND_INVDESTALPHA);
                else if (strcmp("dest_color", value) == 0)
                    anim->setBlendState(BLEND_DESTCOLOR);
                else if (strcmp("inv_dest_color", value) == 0)
                    anim->setBlendState(BLEND_INVDESTCOLOR);
                else
                {
                    return lua_error_debug(lua, errLog);
                }
            }
            else
            {
                const unsigned int value = luaL_checkinteger(lua, 2);
                if (value > 10)
                {
                    return lua_error_debug(lua, errLog);
                }
                else
                {
                    anim->setBlendState(static_cast<BLEND_STATE>(value));
                }
            }
        }
        else
        {
            return lua_error_debug(lua, errLog);
        }
        return 0;
    }

    int onGetRenderRenderizableState(lua_State *lua)
    {
        RENDERIZABLE *          renderizable= nullptr;
        ANIMATION_MANAGER *animManager = getAnimationManagerFromRawTable(lua, 1, 1, &renderizable);
        ANIMATION* anim                = animManager->getAnimation(); //-V522
        const BLEND_STATE blendState   = anim->getBlendState();
        const char *       descr       = renderizable->getBlend().getDesc(blendState);
        lua_pushstring(lua, descr);
        lua_pushnumber(lua, static_cast<lua_Number>(blendState));
        return 2;
    }

    int onForceEndAnimFxRenderizable(lua_State *lua)
    {
        ANIMATION_MANAGER *animManager = getAnimationManagerFromRawTable(lua, 1, 1, nullptr);
        ANIMATION* anim = animManager->getAnimation(); //-V522
        if(anim)
        {
            bool bForce_endAnim = lua_toboolean(lua, 2);
            bool bForce_endFx = lua_toboolean(lua, 3);
            if(bForce_endAnim)
            {
                anim->setEnded(true);
            }
            if(bForce_endFx)
            {
                FX &fx = anim->getFx();
                fx.fxPS->forceEndFx();
                fx.fxVS->forceEndFx();
                fx.shader.update();
            }
        }
        return 0;
    }
};
