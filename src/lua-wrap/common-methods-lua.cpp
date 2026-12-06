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

extern "C" 
{
    #include <lua.h>
    #include <lauxlib.h>
    #include <lualib.h>
}

#include <lua-wrap/common-methods-lua.h>
#include <lua-wrap/render-table/animation-lua.h>
#include <plugin-helper/shader-lua.h>
#include <plugin-helper/user-data-lua.h>
#include <plugin-helper/plugin-helper.h>
#include <lua-wrap/vec3-lua.h>
#include <core_mbm/renderizable.h>
#include <core_mbm/device.h>
#include <core_mbm/physics.h>
#include <core_mbm/scene.h>
#include <platform/mismatch-platform.h>
#include <cstring>

namespace mbm
{
    
    void getTypeWordRenderizableLua(lua_State * lua, const int index, bool & is2dw, bool & is2ds, bool & is3d)
    {
        const char *type = luaL_checkstring(lua, index);
        const int len = static_cast<int>(strlen(type));
        switch (len)
        {
            case 0:
            {
                is2dw = true;
                is2ds = false;
                is3d = false;
            }
            break;
            case 1:
            {
                if(type[0] == '3')
                {
                    is2dw = false;
                    is2ds = false;
                    is3d = true;
                }
                else
                {
                    is2dw = true;
                    is2ds = false;
                    is3d = false;
                }
            }
            break;
            case 2:
            {
                if(strcasecmp(type,"3d") == 0)
                {
                    is2dw = false;
                    is2ds = false;
                    is3d = true;
                }
                else
                {
                    is2dw = true;
                    is2ds = false;
                    is3d = false;
                }
            }
            break;
            default:// 
            {
                if(strcasecmp(type,"2ds") == 0)
                {
                    is2dw = false;
                    is2ds = true;
                    is3d = false;
                }
                else
                {
                    is2dw = true;
                    is2ds = false;
                    is3d = false;
                }
                
            }
            break;
        }
    }

    int onIsOverBoundingBoxRenderizable(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top == 3)
        {
            RENDERIZABLE *ptr        = getRenderizableFromRawTable(lua, 1, 1);
            const float        x     = luaL_checknumber(lua, 2);
            const float        y     = luaL_checknumber(lua, 3);
            bool               ret   = false;
            DEVICE *      device = DEVICE::getInstance();
            if (ptr->is3DObject())
                ret = ptr->isOver3d(device, x, y);
            else if (ptr->is2dScreenObject())
                ret = ptr->isOver2ds(device, x, y);
            else
                ret = ptr->isOver2dw(device, x, y);
            lua_pushboolean(lua, ret ? 1 : 0);
            return 1;
        }
        return lua_error_debug(lua, "\nExpected: [renderizable],[x],[y](2ds)");
    }

    int onCheckCollisionBoundingBoxRenderizable(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top >= 2 && lua_type(lua,2) == LUA_TTABLE)
        {
            RENDERIZABLE *ptrA      = getRenderizableFromRawTable(lua, 1, 1);
            RENDERIZABLE *ptrB      = getRenderizableFromRawTable(lua, 1, 2);
            const bool  useAABB     = top > 2 ? (lua_toboolean(lua,3) ? true : false)  : true;

            if(ptrA == ptrB)
            {
                return lua_error_debug(lua, "\nRenderizable must be different: [A == B] )");
            }

            DEVICE *      device = DEVICE::getInstance();
            bool collide    = false;
            bool goOn       = false;
            float w1 = 0.0f;
			float h1 = 0.0f;
			float w2 = 0.0f;
			float h2 = 0.0f;
            // True center of each object's AABB, not just its pivot -- (0,0,0) offset for anything
            // pivoted at its own visual center (the overwhelming majority of objects), a real
            // correction for anything that isn't (TEXT_DRAW's alignment-driven offset, or any 3D
            // mesh anchored off its geometric center -- see MBM_VERSION 6.9.0). Replaces the old
            // doOffsetIfText()/undoOffsetIfText() mutate-position-then-restore hack, which only
            // ever handled TEXT_DRAW and did so by temporarily corrupting the live position.
            const VEC3 positionA = ptrA->getPosition() + ptrA->getBoundingAABBCenterOffset();
            const VEC3 positionB = ptrB->getPosition() + ptrB->getBoundingAABBCenterOffset();

            if(ptrA->is2dScreenObject())
            {
                if(ptrB->is2dScreenObject())//2ds
                {
                    if(useAABB)
                    {
                        ptrA->getAABB(&w1,&h1);
                        ptrB->getAABB(&w2,&h2);
                        goOn = true;
                    }
                    else
                    {
                        goOn =  ptrA->getWidthHeight(&w1,&h1) &&
                                ptrB->getWidthHeight(&w2,&h2);
                    }
                    if(goOn)
                    {
                        collide = device->checkBoundCollision(positionA, w1,h1,positionB,w2,h2);
                    }
                }
                else if(ptrB->is3DObject() == false)//2dw
                {
                    if(useAABB)
                    {
                        ptrA->getAABB(&w1,&h1);
                        ptrB->getAABB(&w2,&h2);
                        goOn = true;
                    }
                    else
                    {
                       goOn =   ptrA->getWidthHeight(&w1,&h1) &&
                                ptrB->getWidthHeight(&w2,&h2);
                    }
                    if(goOn)
                    {
                        VEC2 pos;
                        device->transformeWorld2dToScreen2d_scaled(positionB.x,positionB.y,pos);
                        const VEC3 p2(pos.x,pos.y,0.0f);
                        collide = device->checkBoundCollision(positionA,w1,h1,p2,w2,h2);
                    }
                }

            }
            else if(ptrA->is3DObject() == false)//2dw
            {
                if(ptrB->is3DObject() == false && ptrB->is2dScreenObject() == false) // 2dw
                {
                    if(useAABB)
                    {
                        ptrA->getAABB(&w1,&h1);
                        ptrB->getAABB(&w2,&h2);
                        goOn = true;
                    }
                    else
                    {
                       goOn =   ptrA->getWidthHeight(&w1,&h1) &&
                                ptrB->getWidthHeight(&w2,&h2);
                    }
                    if(goOn)
                    {
                        collide = device->checkBoundCollision(positionA,w1,h1,positionB,w2,h2);
                    }
                }
                else if(ptrB->is2dScreenObject())
                {
                    if(useAABB)
                    {
                        ptrA->getAABB(&w1,&h1);
                        ptrB->getAABB(&w2,&h2);
                        goOn = true;
                    }
                    else
                    {
                       goOn =   ptrA->getWidthHeight(&w1,&h1) &&
                                ptrB->getWidthHeight(&w2,&h2);
                    }
                    if(goOn)
                    {
                        VEC3 pos;
                        device->transformeScreen2dToWorld2d_scaled(positionB.x,positionB.y,pos);
                        collide = device->checkBoundCollision(positionA,w1,h1,pos,w2,h2);
                    }
                }

            }
            else//3d
            {
                if(ptrB->is3DObject())//3d
                {
                    float d1 , d2 = 0.0f;
                    if(useAABB)
                    {
                        ptrA->getAABB(&w1,&h1,&d1);
                        ptrB->getAABB(&w2,&h2,&d2);
                        goOn = true;
                    }
                    else
                    {
                       goOn =   ptrA->getWidthHeight(&w1,&h1,&d1) &&
                                ptrB->getWidthHeight(&w2,&h2,&d2);
                    }
                    if(goOn)
                    {
                        collide = device->checkBoundCollision(positionA,w1,h1,d1,positionB,w2,h2,d2);
                    }
                }
            }
            lua_pushboolean(lua, collide ? 1 : 0);
        }
		else if (top == 3 || top == 4)
		{
			// Was `top == 3` only, which made the `top > 3` useAABB check below unreachable dead
			// code: obj:collide(x, y, useAABB) (4 args total: self+x+y+useAABB) never matched this
			// branch at all, since top==4 -- it fell through to the final `else` and errored with
			// "Expected: [renderizable],[renderizable] or [x,y]" instead of accepting the optional
			// 4th argument the code below was clearly written to support.
			RENDERIZABLE *ptrA  = getRenderizableFromRawTable(lua, 1, 1);
			const float x		= luaL_checknumber(lua,2);
			const float y		= luaL_checknumber(lua,3);
			const bool  useAABB     = top > 3 ? (lua_toboolean(lua,4) ? true : false)  : true;
			const VEC2 positioScreen(x,y);
			
			DEVICE *      device = DEVICE::getInstance();
			bool collide    = false;
			float w = 0.0f;
			float h = 0.0f;
			float d = 0.0f;
			if (useAABB)
				ptrA->getAABB(&w,&h,&d);
			else
				ptrA->getWidthHeight(&w,&h,&d);
            // True AABB center, not just the pivot -- see the object-vs-object branch above for
            // why (same MBM_VERSION 6.9.0 mechanism, same doOffsetIfText() hack it replaces).
            const VEC3 positionA = ptrA->getPosition() + ptrA->getBoundingAABBCenterOffset();
			if(ptrA->is2dScreenObject())
			{
				const VEC2 rect(w*0.5f,h*0.5f);
				collide = device->isPointScreen2DOnRectangleScreen2d(positioScreen,rect,positionA);
			}
			else if(ptrA->is3DObject() == false) //2dw
			{
				const VEC2 rect(w*0.5f,h*0.5f);
				collide = device->isPointScreen2DOnRectangleWorld2d(positioScreen,rect,positionA);
			}
			else//3d
			{
				// A real screen-space ray/AABB test (rayCast + rayIntersectsAABB), not an
				// unprojection at a *guessed* depth. The previous approach passed the object's own
				// world Z as that guessed depth (assuming it approximates distance from the
				// camera), which degenerates to the camera's own position for any object near
				// world Z=0 -- collide() could never register a hit on such an object, from any
				// screen point -- and was inaccurate in general for a free-orbiting camera, where
				// an object's Z has no fixed relationship to its actual camera distance.
				VEC3 rayOrigin(0.0f,0.0f,0.0f);
				VEC3 rayDir(0.0f,0.0f,0.0f);
				if (device->rayCast(x,y,&rayOrigin,&rayDir))
				{
					collide = device->rayIntersectsAABB(rayOrigin,rayDir,positionA,w,h,d);
				}
			}
			lua_pushboolean(lua, collide ? 1 : 0);
		}
        else
        {
            return lua_error_debug(lua, "\nExpected: [renderizable],[renderizable] or\n[x,y]");
        }
        return 1;
    }

    int onGetSizeRenderizableLua(lua_State *lua)
    {
        const int          top    = lua_gettop(lua);
        RENDERIZABLE *ptr         = getRenderizableFromRawTable(lua, 1, 1);
        const bool consider_scale = top > 1 ? lua_toboolean(lua,2) : true;
        float              w   = 0;
        float              h   = 0;
        if (ptr->is3DObject())
        {
            float d = 0;
            if (ptr->getWidthHeight(&w, &h, &d, consider_scale))
            {
                lua_pushnumber(lua, w);
                lua_pushnumber(lua, h);
                lua_pushnumber(lua, d);
            }
            else
            {
                lua_pushnumber(lua, 0);
                lua_pushnumber(lua, 0);
                lua_pushnumber(lua, 0);
            }
            return 3;
        }
        else
        {
            if (ptr->getWidthHeight(&w, &h, consider_scale))
            {
                lua_pushnumber(lua, w);
                lua_pushnumber(lua, h);
            }
            else
            {
                lua_pushnumber(lua, 0);
                lua_pushnumber(lua, 0);
            }
            return 2;
        }
    }

    int onGetAABBRenderizableLua(lua_State *lua)
    {
        const int          top = lua_gettop(lua);
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        float              w   = 0;
        float              h   = 0;
        if (top > 1 && lua_toboolean(lua, 2))
            ptr->updateAABB();
        if (ptr->is3DObject())
        {
            float d = 0;
            ptr->getAABB(&w, &h, &d);
            lua_pushnumber(lua, w);
            lua_pushnumber(lua, h);
            lua_pushnumber(lua, d);
            return 3;
        }
        else
        {
            ptr->getAABB(&w, &h);
            lua_pushnumber(lua, w);
            lua_pushnumber(lua, h);
            return 2;
        }
    }

    // Returns the object's TRUE geometric AABB center in world space (position + the true
    // center offset -- see MBM_VERSION 6.9.0) -- NOT just position, which getAABB() alone has
    // always implicitly (and often wrongly) assumed to already be the center.
    int onGetAABBCenterRenderizableLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        if (top > 1 && lua_toboolean(lua, 2))
            ptr->updateAABB();
        const VEC3 &position = ptr->getPosition();
        const VEC3 &offset = ptr->getBoundingAABBCenterOffset();
        lua_pushnumber(lua, position.x + offset.x);
        lua_pushnumber(lua, position.y + offset.y);
        if (ptr->is3DObject())
        {
            lua_pushnumber(lua, position.z + offset.z);
            return 3;
        }
        return 2;
    }

    int onSetPosRenderizableLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top > 1)
        {
            RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
            if(top == 2 && lua_type(lua,2) == LUA_TTABLE)
            {
                RENDERIZABLE *that = getRenderizableFromRawTable(lua, 1, 2);
                VEC3 &position = ptr->getPosition();
                const VEC3 &thatPosition = that->getPosition();
                position.x = thatPosition.x;
                position.y = thatPosition.y;
                if(ptr->is3DObject())
                    position.z = thatPosition.z;
            }
            else
            {
                VEC3 &position = ptr->getPosition();
                for (int i = 2; i <= top; ++i)
                {
                    switch (i)
                    {
                        case 2: // x
                        {
                            position.x = luaL_checknumber(lua, i);
                        }
                        break;
                        case 3: // y
                        {
                            position.y = luaL_checknumber(lua, i);
                        }
                        break;
                        case 4: // z
                        {
                            position.z = luaL_checknumber(lua, i);
                        }
                        break;
                        default: {
                        }
                        break;
                    }
                }
            }
        }
        return 0;
    }

    int onGetPosRenderizableLua(lua_State *lua)
    {
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        return onNewVec3LuaNoGC(lua, &ptr->getPosition());
    }

    int onSetAngleRenderizableLua(lua_State *lua)
    {
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        const int          top = lua_gettop(lua);
        if (top > 1)
        {
            if(top == 2 && lua_type(lua,2) == LUA_TTABLE)
            {
                RENDERIZABLE *that = getRenderizableFromRawTable(lua, 1, 2);
                VEC3 &angle = ptr->getAngle();
                const VEC3 &thatAngle = that->getAngle();
                angle.z = thatAngle.z;
                if(ptr->is3DObject())
                {
                    angle.x = thatAngle.x;
                    angle.y = thatAngle.y;
                }
            }
            else
            {
                VEC3 &angle = ptr->getAngle();
                for (int i = 2; i <= top; ++i)
                {
                    switch (i)
                    {
                        case 2: // x
                        {
                            angle.x = luaL_checknumber(lua, i);
                        }
                        break;
                        case 3: // y
                        {
                            angle.y = luaL_checknumber(lua, i);
                        }
                        break;
                        case 4: // z
                        {
                            angle.z = luaL_checknumber(lua, i);
                        }
                        break;
                        default: {
                        }
                        break;
                    }
                }
            }
        }
        return 0;
    }

    int onGetAngleRenderizableLua(lua_State *lua)
    {
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        return onNewVec3LuaNoGC(lua, &ptr->getAngle());
    }

    int onSetScaleRenderizableLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top)
        {
            RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
            if(top == 2 && lua_type(lua,2) == LUA_TTABLE)
            {
                RENDERIZABLE *that = getRenderizableFromRawTable(lua, 1, 2);
                VEC3 &scale = ptr->getScale();
                const VEC3 &thatScale = that->getScale();
                scale.x = thatScale.x;
                scale.y = thatScale.y;
                if(ptr->is3DObject())
                    scale.z = thatScale.z;
            }
            else
            {
                VEC3 &scale = ptr->getScale();
                for (int i = 2; i <= top; ++i)
                {
                    switch (i)
                    {
                        case 2: // x
                        {
                            scale.x = luaL_checknumber(lua, i);
                        }
                        break;
                        case 3: // y
                        {
                            scale.y = luaL_checknumber(lua, i);
                        }
                        break;
                        case 4: // z
                        {
                            scale.z = luaL_checknumber(lua, i);
                        }
                        break;
                        default: {
                        }
                        break;
                    }
                }
            }
        }
        return 0;
    }

    int isOnFrustumRenderizable(lua_State *lua)
    {
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, ptr->getIsObjectOnFrustum());
        return 1;
    }

    int isLoadedRenderizable(lua_State *lua)
    {
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        lua_pushboolean(lua, ptr->isLoaded());
        return 1;
    }

    int onDestroyRenderizable(lua_State *lua)
    {
        /*
            Only disables RENDERIZABLE rendering through the accessor API and unregisters Lua callbacks.
            No delete, cleanup until LUA garbage collection or the scene change.
            The actual delete only happens when Lua GC eventually runs the __gc metamethod
            potentially many frames later.
            You can force the GC to run with collectgarbage("collect") after this function if you want to free memory immediately, but be careful with that, 
            as you might have references to the renderizable still in Lua, and that would cause a crash if accessed after GC.
            Alternative we have mbm.lua_gc() that can be called from LUA and it is implemented in C++.
        */
        RENDERIZABLE *        ptr            = getRenderizableFromRawTable(lua, 1, 1);
        DEVICE *              device         = DEVICE::getInstance();
        auto * userScene      = static_cast<USER_DATA_SCENE_LUA *>(device->getScene()->getUserData());
        auto *userDataRender = static_cast<USER_DATA_RENDER_LUA *>(ptr->getUserData());
        if (userDataRender)
            userDataRender->unrefAllTableLua(lua); // cancel pending work and destroy all
        userScene->remove(ptr);
        return 0;
    }

    int onGetScaleRenderizableLua(lua_State *lua)
    {
        RENDERIZABLE *ptr = getRenderizableFromRawTable(lua, 1, 1);
        return onNewVec3LuaNoGC(lua, &ptr->getScale());
    }

    int onMoveRenderizableLua(lua_State *lua)
    {
        RENDERIZABLE *ptr    = getRenderizableFromRawTable(lua, 1, 1);
        const int          top    = lua_gettop(lua);
        DEVICE *      device = DEVICE::getInstance();
        VEC3 &position = ptr->getPosition();
        switch (top)
        {
            case 2:
            {
                const float x = luaL_checknumber(lua, 2);
                position.x += (device->delta * x);
            }
            break;
            case 3:
            {
                const float x = luaL_checknumber(lua, 2);
                const float y = luaL_checknumber(lua, 3);
                position.x += (device->delta * x);
                position.y += (device->delta * y);
            }
            break;
            case 4:
            {
                const float x = luaL_checknumber(lua, 2);
                const float y = luaL_checknumber(lua, 3);
                const float z = luaL_checknumber(lua, 4);
                position.x += (device->delta * x);
                position.y += (device->delta * y);
                position.z += (device->delta * z);
            }
            break;
            default: {
            }
            break;
        }
        return 0;
    }

    int onRotateRenderizableLua(lua_State *lua)
    {
        const int top = lua_gettop(lua);
        if (top == 3)
        {
            RENDERIZABLE *ptr    = getRenderizableFromRawTable(lua, 1, 1);
            const char *       angle  = luaL_checkstring(lua, 2);
            const float        radian = luaL_checknumber(lua, 3);
            DEVICE *      device = DEVICE::getInstance();
            VEC3 &rotation = ptr->getAngle();
            if (angle)
            {
                switch (angle[0])
                {
                    case 'x':
                    case 'X': { rotation.x += (device->delta * radian);}
                    break;
                    case 'y':
                    case 'Y': { rotation.y += (device->delta * radian);}
                    break;
                    case 'z':
                    case 'Z': { rotation.z += (device->delta * radian);}
                    break;
                    default: { return lua_error_debug(lua, "expected: string angle: x, y or z, number(radian)");}
                }
            }
            else
            {
                return lua_error_debug(lua, "expected: string angle: x, y or z, number(radian)");
            }
        }
        else
        {
            return lua_error_debug(lua, "expected: string angle: x, y or z, number(radian)");
        }
        return 0;
    }

    int onGetPhysicsFromRenderizable(lua_State *lua)
    {
        RENDERIZABLE * ptr                = getRenderizableFromRawTable(lua, 1, 1);
        const mbm::INFO_PHYSICS * physics = ptr->getInfoPhysics();
        lua_newtable(lua);
        if(physics)
        {
            int index_main_table = 1;   
            for(uint32_t i =0; i < physics->lsCube.size(); ++i)
            {
                const CUBE * cube = physics->lsCube[i];
                lua_newtable(lua);
                lua_pushstring(lua,"cube");
                lua_setfield(lua,-2,"type");

                lua_pushnumber(lua,cube->absCenter.x);
                lua_setfield(lua,-2,"x");

                lua_pushnumber(lua,cube->absCenter.y);
                lua_setfield(lua,-2,"y");

                lua_pushnumber(lua,cube->absCenter.z);
                lua_setfield(lua,-2,"z");

                lua_pushnumber(lua,cube->halfDim.x * 2.0f);
                lua_setfield(lua,-2,"width");

                lua_pushnumber(lua,cube->halfDim.y * 2.0f);
                lua_setfield(lua,-2,"height");

                lua_pushnumber(lua,cube->halfDim.z * 2.0f);
                lua_setfield(lua,-2,"depth");

                lua_rawseti(lua, -2, index_main_table++);
            }

            for(uint32_t i =0; i < physics->lsSphere.size(); ++i)
            {
                const SPHERE * sphere = physics->lsSphere[i];
                lua_newtable(lua);
                lua_pushstring(lua,"sphere");
                lua_setfield(lua,-2,"type");

                lua_pushnumber(lua,sphere->absCenter[0]);
                lua_setfield(lua,-2,"x");

                lua_pushnumber(lua,sphere->absCenter[1]);
                lua_setfield(lua,-2,"y");

                lua_pushnumber(lua,sphere->absCenter[2]);
                lua_setfield(lua,-2,"z");

                lua_pushnumber(lua,sphere->ray);
                lua_setfield(lua,-2,"ray");

                lua_rawseti(lua, -2, index_main_table++);
            }

            for(uint32_t i =0; i < physics->lsTriangle.size(); ++i)
            {
                const TRIANGLE * triangle = physics->lsTriangle[i];
                lua_newtable(lua);
                lua_pushstring(lua,"triangle");
                lua_setfield(lua,-2,"type");

                lua_pushnumber(lua,triangle->position.x);
                lua_setfield(lua,-2,"x");

                lua_pushnumber(lua,triangle->position.y);
                lua_setfield(lua,-2,"y");

                for (int j=0; j < 3; ++j)
                {
                    lua_newtable(lua);
                    lua_pushnumber(lua,triangle->point[j].x);
                    lua_setfield(lua,-2,"x");

                    lua_pushnumber(lua,triangle->point[j].y);
                    lua_setfield(lua,-2,"y");

                    lua_pushnumber(lua,triangle->point[j].z);
                    lua_setfield(lua,-2,"z");

                    const char l = 'a' + static_cast<char>(j);
					const char letter[2] = {l,0};
                    lua_setfield(lua,-2,letter);
                }

                lua_rawseti(lua, -2, index_main_table++);
            }

            for(uint32_t i =0; i < physics->lsCubeComplex.size(); ++i)
            {
                const CONVEX_POLYHEDRON_8 * polyhedron = physics->lsCubeComplex[i];
                lua_newtable(lua);
                lua_pushstring(lua,"convex_polyhedron_8");
                lua_setfield(lua,-2,"type");

                for(int j=0; j< 8; ++j)
                {
                    lua_newtable(lua);
                    
                    lua_pushnumber(lua,polyhedron->p[j].x);
                    lua_setfield(lua,-2,"x");

                    lua_pushnumber(lua,polyhedron->p[j].y);
                    lua_setfield(lua,-2,"y");

                    lua_pushnumber(lua,polyhedron->p[j].z);
                    lua_setfield(lua,-2,"z");

                    const char l = 'a' + static_cast<char>(j);
					const char letter[2] = {l,0};
                    lua_setfield(lua,-2,letter);
                }

                lua_rawseti(lua, -2, index_main_table++);
            }

            for (const CONVEX_POLYHEDRON *polyhedron : physics->lsConvexPolyhedron)
            {
                lua_newtable(lua);
                lua_pushstring(lua, "convex_polyhedron");
                lua_setfield(lua, -2, "type");
                lua_newtable(lua);
                for (size_t i = 0; i < polyhedron->points.size(); ++i)
                {
                    const VEC3 &point = polyhedron->points[i];
                    lua_newtable(lua);
                    lua_pushnumber(lua, point.x);
                    lua_setfield(lua, -2, "x");
                    lua_pushnumber(lua, point.y);
                    lua_setfield(lua, -2, "y");
                    lua_pushnumber(lua, point.z);
                    lua_setfield(lua, -2, "z");
                    lua_rawseti(lua, -2, static_cast<lua_Integer>(i + 1));
                }
                lua_setfield(lua, -2, "points");
                lua_rawseti(lua, -2, index_main_table++);
            }
            
        }
        return 1;
    }

    int onNewIndexRenderizableLua(lua_State *lua) // escrita
    {
        /*
        **********************************
                Estado da pilha
                -3|    table |1
                -2|   string |2
                -1|   number |3
        **********************************
        */
        RENDERIZABLE *ptr  = getRenderizableFromRawTable(lua, 1, 1);
        const char *       what = luaL_checkstring(lua, 2);
        const int          len  = static_cast<int>(strlen(what));
        switch (len)
        {
            case 1:
            {
                VEC3 &position = ptr->getPosition();
                switch (what[0])
                {
                    case 'x': position.x = luaL_checknumber(lua, 3); break;
                    case 'y': position.y = luaL_checknumber(lua, 3); break;
                    case 'z': position.z = luaL_checknumber(lua, 3); break;
                    default: { return setVariable(lua, ptr, what);
                    }
                }
            }
            break;
            case 2:
            {
                switch (what[0])
                {
                    case 's':
                    {
                        VEC3 &scale = ptr->getScale();
                        switch (what[1])
                        {
                            case 'x': scale.x = luaL_checknumber(lua, 3); break;
                            case 'y': scale.y = luaL_checknumber(lua, 3); break;
                            case 'z': scale.z = luaL_checknumber(lua, 3); break;
                            default: { return setVariable(lua, ptr, what);
                            }
                        }
                    }
                    break;
                    case 'a':
                    {
                        VEC3 &angle = ptr->getAngle();
                        switch (what[1])
                        {
                            case 'x': angle.x = luaL_checknumber(lua, 3); break;
                            case 'y': angle.y = luaL_checknumber(lua, 3); break;
                            case 'z': angle.z = luaL_checknumber(lua, 3); break;
                            default: { return setVariable(lua, ptr, what);
                            }
                        }
                    }
                    break;
                    default: { return setVariable(lua, ptr, what);
                    }
                }
            }
            break;
            case 7:
            {
                if (strcmp("visible", what) == 0)
                {
                    ptr->setEnableRender(lua_toboolean(lua, 3) ? true : false);
                    if (ptr->isRenderEnabled())//force on frustum at least this frame
                        ptr->setIsObjectOnFrustum(true);
                }
                else
                    return setVariable(lua, ptr, what);
            }
            break;
            case 11:
            {
                if (strcmp("alwaysOnTop", what) == 0)
                {
                    ptr->setAlwaysOnTop(lua_toboolean(lua, 3) ? true : false);
                }
                else
                    return setVariable(lua, ptr, what);
            }
            break;
            case 12:
            {
                if (strcmp("alwaysRender", what) == 0)
                {
                    ptr->setAlwaysRenderize(lua_toboolean(lua, 3) ? true : false);
                    if (ptr->isAlwaysRenderizeEnabled())//force on frustum at least this frame
                    {
                        ptr->setEnableRender(true);
                        ptr->setIsObjectOnFrustum(true);
                    }
                }
                else
                    return setVariable(lua, ptr, what);
            }
            break;
            case 19:
            {
                if (strcmp("alwaysOnTopPriority", what) == 0)
                    ptr->setAlwaysOnTopPriority(static_cast<int>(luaL_checkinteger(lua, 3)));
                else
                    return setVariable(lua, ptr, what);
            }
            break;
            default: { return setVariable(lua, ptr, what);
            }
        }
        return 0;
    }

    int onIndexRenderizableLua(lua_State *lua) // leitura
    {
        /*
        **********************************
                Estado da pilha
                -2|    table |1
                -1|   string |2
        **********************************
        */
        RENDERIZABLE *ptr  = getRenderizableFromRawTable(lua, 1, 1);
        const char *       what = luaL_checkstring(lua, 2);
        const int          len  = static_cast<int>(strlen(what));
        switch (len)
        {
            case 1:
            {
                const VEC3 &position = ptr->getPosition();
                switch (what[0])
                {
                    case 'x': lua_pushnumber(lua, position.x); break;
                    case 'y': lua_pushnumber(lua, position.y); break;
                    case 'z': lua_pushnumber(lua, position.z); break;
                    default: { return getVariable(lua, ptr, what);
                    }
                }
            }
            break;
            case 2:
            {
                switch (what[0])
                {
                    case 's':
                    {
                        const VEC3 &scale = ptr->getScale();
                        switch (what[1])
                        {
                            case 'x': lua_pushnumber(lua, scale.x); break;
                            case 'y': lua_pushnumber(lua, scale.y); break;
                            case 'z': lua_pushnumber(lua, scale.z); break;
                            default: { return getVariable(lua, ptr, what);
                            }
                        }
                    }
                    break;
                    case 'a':
                    {
                        const VEC3 &angle = ptr->getAngle();
                        switch (what[1])
                        {
                            case 'x': lua_pushnumber(lua, angle.x); break;
                            case 'y': lua_pushnumber(lua, angle.y); break;
                            case 'z': lua_pushnumber(lua, angle.z); break;
                            default: { return getVariable(lua, ptr, what);
                            }
                        }
                    }
                    break;
                    default: { return getVariable(lua, ptr, what);
                    }
                }
            }
            break;
            case 7:
            {
                if (strcmp("visible", what) == 0)
                    lua_pushboolean(lua, ptr->isRenderEnabled());
                else
                    return getVariable(lua, ptr, what);
            }
            break;
            case 11:
            {
                if (strcmp("alwaysOnTop", what) == 0)
                    lua_pushboolean(lua, ptr->isAlwaysOnTop());
                else
                    return getVariable(lua, ptr, what);
            }
            break;
            case 12:
            {
                if (strcmp("alwaysRender", what) == 0)
                    lua_pushboolean(lua, ptr->isAlwaysRenderizeEnabled());
                else
                    return getVariable(lua, ptr, what);
            }
            break;
            case 19:
            {
                if (strcmp("alwaysOnTopPriority", what) == 0)
                    lua_pushinteger(lua, ptr->getAlwaysOnTopPriority());
                else
                    return getVariable(lua, ptr, what);
            }
            break;
            default: { return getVariable(lua, ptr, what);
            }
        }
        return 1;
    }


    SELF_ADD_COMMON_METHODS::SELF_ADD_COMMON_METHODS(luaL_Reg ptrRegMethods[])
    {
        this->regMethods                 = ptrRegMethods;
        this->prtRegAnimationsMethodsRet = nullptr;
        this->newSizeMethods             = 0;
    }

    SELF_ADD_COMMON_METHODS::~SELF_ADD_COMMON_METHODS()
    {
        if (this->prtRegAnimationsMethodsRet)
            delete[] this->prtRegAnimationsMethodsRet;
        this->prtRegAnimationsMethodsRet = nullptr;
    }


    const luaL_Reg * SELF_ADD_COMMON_METHODS::get(const luaL_Reg *regMethodsReplace)
    {
        
        static luaL_Reg regAnimationsMethods[] = {// animations
                                                    {"getAnim", onGetAnimationsManagerLua},
                                                    {"setAnim", onSetAnimationsManagerLua},
                                                    {"getIndexFrame", onGetIndexFrameAnimationsManagerLua},
                                                    {"setIndexFrame", onSetIndexFrameAnimationsManagerLua},
                                                    {"restartAnim", onRestartAnimationsManagerLua},
                                                    {"isEndedAnim", onIsEndedAnimationsManagerLua},
                                                    {"onEndAnim", setCallBackEndAnimationsManagerLua},
                                                    {"onEndFx", setCallBackEndEffectLua },
                                                    {"setTexture", onSetTextureAnimationLua},
                                                    {"setMaterialTexture", onSetMaterialTextureAnimationLua},
                                                    {"getNormalMapSettings", onGetNormalMapSettingsAnimationLua},
                                                    {"setNormalMapSettings", onSetNormalMapSettingsAnimationLua},
                                                    {"getMaterialTexture", onGetMaterialTextureAnimationLua},
                                                    {"setTypeAnim", onSetAnimationTypeLua},
                                                    {"setColor", onSetTextureAnimationLua},
                                                    {"getTotalAnim", onGetTotalAnimationsManagerLua},
                                                    {"addAnim", onAddAnimationsManagerLua},
                                                    {"getTotalFrame", onGetTotalFrameAnimationsManagerLua},
                                                    {"getAnimationFrameRange", onGetAnimationFrameRangeLua},
                                                    // basic renderizable
                                                    {"setPos", onSetPosRenderizableLua},
                                                    {"getPos", onGetPosRenderizableLua},
                                                    {"setAngle", onSetAngleRenderizableLua},
                                                    {"getAngle", onGetAngleRenderizableLua},
                                                    {"setScale", onSetScaleRenderizableLua},
                                                    {"getScale", onGetScaleRenderizableLua},
                                                    {"isOnScreen", isOnFrustumRenderizable},
                                                    {"isLoaded", isLoadedRenderizable},
                                                    {"destroy", onDestroyRenderizable},
                                                    // util
                                                    {"move", onMoveRenderizableLua},
                                                    {"rotate", onRotateRenderizableLua},
                                                    // blend function
                                                    {"setBlend", onSetRenderRenderizableState},
                                                    {"getBlend", onGetRenderRenderizableState},
                                                    // bounding box
                                                    {"getSize", onGetSizeRenderizableLua},
                                                    {"getAABB", onGetAABBRenderizableLua},
                                                    {"getAABBCenter", onGetAABBCenterRenderizableLua},
                                                    {"isOver", onIsOverBoundingBoxRenderizable},
                                                    {"collide", onCheckCollisionBoundingBoxRenderizable},
                                                    // shader table common
                                                    {"getShader", onGetShaderTableRenderizableLuaNoGC},
													{"forceEndAnimFx", onForceEndAnimFxRenderizable },
                                                    // physics
                                                    {"getPhysics", onGetPhysicsFromRenderizable},
                                                    {nullptr, nullptr}};

        const unsigned int mysize    = (sizeof(regAnimationsMethods) / sizeof(luaL_Reg)) - 1;
        unsigned int       sizeOther = 0;
        for (unsigned int i = 0; regMethods; ++i, ++sizeOther)
        {
            luaL_Reg reg = regMethods[i];
            if (reg.func == nullptr || reg.name == nullptr)
            {
                break;
            }
        }
        this->newSizeMethods = sizeOther + mysize + 1;
        if (this->newSizeMethods)
        {
            this->prtRegAnimationsMethodsRet = new luaL_Reg[this->newSizeMethods];
            if (regMethodsReplace)
            {
                std::map<std::string, lua_CFunction> mapReg;
                for (unsigned int i = 0; regMethodsReplace[i].name; ++i)
                {
                    mapReg[regMethodsReplace[i].name] = regMethodsReplace[i].func;
                }
                for (unsigned int i = 0; i < this->newSizeMethods; ++i)
                {
                    if (i >= sizeOther)
                    {
                        unsigned int  newIndex                   = i - sizeOther;
                        luaL_Reg *    reg                        = &regAnimationsMethods[newIndex];
                        lua_CFunction newFunc                    = reg->name ? mapReg[reg->name] : nullptr;
                        this->prtRegAnimationsMethodsRet[i].func = newFunc ? newFunc : reg->func;
                        this->prtRegAnimationsMethodsRet[i].name = reg->name;
                    }
                    else
                    {

                        luaL_Reg *    reg                        = &regMethods[i]; //-V522
                        lua_CFunction newFunc                    = reg->name ? mapReg[reg->name] : nullptr; //-V522
                        this->prtRegAnimationsMethodsRet[i].func = newFunc ? newFunc : reg->func;
                        this->prtRegAnimationsMethodsRet[i].name = reg->name;
                    }
                }
            }
            else
            {
                for (unsigned int i = 0; i < this->newSizeMethods; ++i)
                {
                    if (i >= sizeOther)
                    {
                        unsigned int newIndex                    = i - sizeOther;
                        luaL_Reg *   reg                         = &regAnimationsMethods[newIndex];
                        this->prtRegAnimationsMethodsRet[i].func = reg->func;
                        this->prtRegAnimationsMethodsRet[i].name = reg->name;
                    }
                    else
                    {

                        luaL_Reg *reg                            = &regMethods[i];
                        this->prtRegAnimationsMethodsRet[i].func = reg->func; //-V522
                        this->prtRegAnimationsMethodsRet[i].name = reg->name;
                    }
                }
            }
            return this->prtRegAnimationsMethodsRet;
        }
        return nullptr;
    }

    unsigned int SELF_ADD_COMMON_METHODS::getSize() const
    {
        return this->newSizeMethods;
    }
      
};
