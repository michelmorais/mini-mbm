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


#include <core_mbm/log-util.h>
#include <core_mbm/util-interface.h>
#include <core_mbm/renderizable.h>
#include <core_mbm/dynamic-var.h>
#include "plugin-helper.h"
#include <array>
#include <algorithm>
#include <cmath>
#include <limits>

namespace mbm
{
    namespace
    {
        constexpr const char *weakRegistryName = "_mbmPluginWeakValues";

        struct PhysicsTableStaging
        {
            std::vector<CUBE *> lsCube;
            std::vector<SPHERE *> lsSphere;
            std::vector<CONVEX_POLYHEDRON_8 *> lsCubeComplex;
            std::vector<CONVEX_POLYHEDRON *> lsConvexPolyhedron;
            std::vector<TRIANGLE *> lsTriangle;

            ~PhysicsTableStaging() { release(); }

            void release() noexcept
            {
                for (auto *value : lsCube) delete value;
                for (auto *value : lsSphere) delete value;
                for (auto *value : lsCubeComplex) delete value;
                for (auto *value : lsConvexPolyhedron) delete value;
                for (auto *value : lsTriangle) delete value;
                lsCube.clear();
                lsSphere.clear();
                lsCubeComplex.clear();
                lsConvexPolyhedron.clear();
                lsTriangle.clear();
            }

            bool copyFrom(const PHYSICS_COLLIDERS &colliders)
            {
                for (uint32_t index = 0; index < colliders.getTotal(); ++index)
                {
                    PHYSICS_COLLIDER_INFO info;
                    if (!colliders.getInfo(index, info)) return false;
                    if (info.type == PHYSICS_COLLIDER_CUBE)
                    {
                        auto *cube = new CUBE(info.halfDimensions, info.center);
                        lsCube.push_back(cube);
                    }
                    else if (info.type == PHYSICS_COLLIDER_SPHERE)
                    {
                        auto *sphere = new SPHERE();
                        sphere->absCenter[0] = info.center.x;
                        sphere->absCenter[1] = info.center.y;
                        sphere->absCenter[2] = info.center.z;
                        sphere->ray = info.radius;
                        lsSphere.push_back(sphere);
                    }
                    else if (info.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8)
                    {
                        auto *polyhedron = new CONVEX_POLYHEDRON_8();
                        for (uint32_t point = 0; point < 8; ++point)
                        {
                            VEC3 value;
                            if (!colliders.getPoint(index, point, value)) { delete polyhedron; return false; }
                            polyhedron->p[point].set(value);
                        }
                        lsCubeComplex.push_back(polyhedron);
                    }
                    else if (info.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON)
                    {
                        auto *polyhedron = new CONVEX_POLYHEDRON();
                        polyhedron->points.resize(info.pointCount);
                        for (uint32_t point = 0; point < info.pointCount; ++point)
                            if (!colliders.getPoint(index, point, polyhedron->points[point]))
                            { delete polyhedron; return false; }
                        lsConvexPolyhedron.push_back(polyhedron);
                    }
                    else if (info.type == PHYSICS_COLLIDER_TRIANGLE)
                    {
                        auto *triangle = new TRIANGLE();
                        triangle->position = info.position;
                        for (uint32_t point = 0; point < 3; ++point)
                            if (!colliders.getPoint(index, point, triangle->point[point]))
                            { delete triangle; return false; }
                        lsTriangle.push_back(triangle);
                    }
                }
                return true;
            }

            bool copyTo(PHYSICS_COLLIDERS &colliders) const
            {
                PHYSICS_COLLIDERS candidate;
                for (const auto *value : lsCube) if (!candidate.addCube(*value)) return false;
                for (const auto *value : lsSphere) if (!candidate.addSphere(*value)) return false;
                for (const auto *value : lsCubeComplex) if (!candidate.addConvexPolyhedron8(*value)) return false;
                for (const auto *value : lsConvexPolyhedron)
                    if (!candidate.addConvexPolyhedron(value->points.data(), static_cast<uint32_t>(value->points.size()))) return false;
                for (const auto *value : lsTriangle) if (!candidate.addTriangle(*value)) return false;
                colliders = std::move(candidate);
                return true;
            }
        };

        void pushWeakRegistry(lua_State *lua)
        {
            lua_getfield(lua, LUA_REGISTRYINDEX, weakRegistryName);
            if (!lua_isnil(lua, -1))
                return;

            lua_pop(lua, 1);
            lua_createtable(lua, 0, 0);
            lua_createtable(lua, 0, 1);
            lua_pushliteral(lua, "v");
            lua_setfield(lua, -2, "__mode");
            lua_setmetatable(lua, -2);
            lua_pushvalue(lua, -1);
            lua_setfield(lua, LUA_REGISTRYINDEX, weakRegistryName);
        }
    }

    void plugin_weak_registry_set(lua_State *lua, const void *key, const int index)
    {
        const int absoluteIndex = lua_absindex(lua, index);
        pushWeakRegistry(lua);
        lua_pushvalue(lua, absoluteIndex);
        lua_rawsetp(lua, -2, key);
        lua_pop(lua, 1);
    }

    void plugin_weak_registry_get(lua_State *lua, const void *key)
    {
        pushWeakRegistry(lua);
        lua_rawgetp(lua, -1, key);
        lua_replace(lua, -2);
    }

    void plugin_weak_registry_clear(lua_State *lua, const void *key)
    {
        pushWeakRegistry(lua);
        lua_pushnil(lua);
        lua_rawsetp(lua, -2, key);
        lua_pop(lua, 1);
    }

    static const char * informationSetPhysics =  "\nExpected table physics's information\nExample:\n"
                "{} unique table or array table as described bellow\n"
                "{type='convexPolygon',points={{x=0,y=0},{x=20,y=0},{x=10,y=10}}} ordered convex contour\n"
                "{type='triangleList',points={{x=0,y=0},{x=20,y=0},{x=10,y=10},...}} independent triplets\n"
                "{[1]={type='cube',    center={x=0,y=0,z=0},half={x=0,y=0,z=0}},[2]={...}} \n"
                "{[1]={type='rect',    width=>0,height=>0 or points={[1]={x,y},[2]={x,y},[3]={x,y},[4]={x,y}} \n"
                "{[1]={type='polyline',points={[1]={x,y},[2]={x,y},[3]={x,y},[4]={x,y},...} \n"
                "{[1]={type='polygon', points={[1]={x,y},[2]={x,y},[3]={x,y},[4]={x,y},...} \n"
                "{[1]={type='circle',  width=0,height=0}\n"
                "{[1]={type='ellipse', width=0,height=0}\n"
                "{[1]={type='triangle',a={x=0,y=0,z=0},b={x=0,y=0,z=0},c={x=0,y=0,z=0}},[2]={...}} \n"
                "{[1]={type='sphere',  center={x=0,y=0,z=0},ray=1},[2]={...}} \n"
                "{[1]={type='convex_polyhedron_8', a={x=0,y=0,z=0},b={x=0,y=0,z=0},c={x=0,y=0,z=0},d={x=0,y=0,z=0},e={x=0,y=0,z=0},f={x=0,y=0,z=0},g={x=0,y=0,z=0},h={x=0,y=0,z=0}},[2]={...}} \n"
                "{[1]={type='convex_polyhedron', points={{x=0,y=0,z=0},{x=1,y=0,z=0},{x=0,y=1,z=0},{x=0,y=0,z=1}}},[2]={...}} \n";

    void printStack(lua_State *lua, const char *fileName, const unsigned int numLine)
    {
        std::string stack("\n**********************************"
                          "\nState of stack at\n");
        int top = lua_gettop(lua);
        for (int i = 1, k = top; i <= top; i++, --k)
        {
            char str[255];
            int  type = lua_type(lua, i);
            snprintf(str, sizeof(str), "\t%d| %8s |%d\n", -k, lua_typename(lua, type), i);
            stack += str;
        }
        stack += "**********************************\n\n";
        ERROR_AT(numLine, fileName, stack.c_str());
    }

    void lua_print_line(lua_State *lua, TYPE_LOG type_log, const char *format, ...)
	{
		va_list va_args;
		va_start(va_args, format);
		const auto length = static_cast<size_t>(vsnprintf(nullptr, 0, format, va_args));
		va_end(va_args);
		va_start(va_args, format);
		char * buffer = log_util::formatNewMessage(length, format, va_args);
		va_end(va_args);
		lua_Debug ar;
		memset(&ar, 0, sizeof(lua_Debug));
		if (lua_getstack(lua, 1, &ar))
		{
			if (lua_getinfo(lua, "nSl", &ar))
			{
				switch(type_log)
				{
					case TYPE_LOG_ERROR:
					{
						ERROR_LOG("File[%s] line[%d]\n%s", log_util::basename(ar.short_src), ar.currentline,buffer);
					};
					break;
					case TYPE_LOG_INFO:
					{
						INFO_LOG("File[%s] line[%d]\n%s", log_util::basename(ar.short_src), ar.currentline,buffer);
					};
					break;
					case TYPE_LOG_WARN:
					{
						WARN_LOG("File[%s] line[%d]\n%s", log_util::basename(ar.short_src), ar.currentline,buffer);
					};
					break;
				}
			}
			else
			{
				ERROR_AT(__LINE__,__FILE__,"Could not get the line and file\n%s",buffer);
			}
		}
		else
		{
			ERROR_AT(__LINE__,__FILE__,"Could not get stack from LUA\n%s",buffer);
		}
		delete [] buffer;
	}

    int lua_error_debug(lua_State *lua,  const char *format, ...)
	{
		va_list va_args;
		va_start(va_args, format);
		const auto length = static_cast<size_t>(vsnprintf(nullptr, 0, format, va_args));
		va_end(va_args);
		va_start(va_args, format);
		char * buffer = log_util::formatNewMessage(length, format, va_args);
		va_end(va_args);
		lua_Debug ar;
		memset(&ar, 0, sizeof(lua_Debug));
		if (lua_getstack(lua, 1, &ar))
		{
			if (lua_getinfo(lua, "nSl", &ar))
			{
                // lua_error longjmps: release native storage before raising it.
                luaL_where(lua, 1);
                lua_pushfstring(lua, "File[%s] line[%d]\n%s", log_util::basename(ar.short_src), ar.currentline, buffer);
                delete[] buffer;
                lua_concat(lua, 2);
                return lua_error(lua);
			}
			else
			{
				ERROR_AT(__LINE__,__FILE__,"Could not get the line and file");
			}
		}
		else
		{
			ERROR_AT(__LINE__,__FILE__,"Could not get stack from LUA");
		}
        ERROR_LOG("%s", buffer);
        luaL_where(lua, 1);
        lua_pushstring(lua, buffer);
        delete[] buffer;
        lua_concat(lua, 2);
        return lua_error(lua);
	}

    inline const char* getTypeMetaTableNameUserData(lua_State *lua,L_USER_TYPE* foundType)
    {
        lua_rawgeti(lua,-1, 1);
        const int p  = lua_tointeger(lua,-1);
        lua_pop(lua, 1);
        *foundType = (L_USER_TYPE)p;
        return getUserTypeAsString(p);
    }


    inline void *lua_check_MT_userData (lua_State *lua, int ud,L_USER_TYPE* foundType) 
    {
        void *p = lua_touserdata(lua, ud);
        if (p != nullptr) 
        {  /* value is a userdata? */
            if (lua_getmetatable(lua, ud)) 
            {  /* does it have a metatable? */
                const char * valid_for = getTypeMetaTableNameUserData(lua,foundType);
                luaL_getmetatable(lua, valid_for);  /* get correct metatable */
                if (!lua_rawequal(lua, -1, -2))  /* not the same? */
                    p = nullptr;  /* value is a userdata with wrong metatable */
                lua_pop(lua, 2);  /* remove both metatables */
                return p;
            }
        }
        return nullptr;  /* value is not a userdata with a metatable */
    }

    void *lua_check_userType (  lua_State *lua,
                                const int rawi, 
                                const int indexTable,
                                const mbm::L_USER_TYPE expectedType) 
    {
        mbm::L_USER_TYPE foundType = mbm::L_USER_TYPE_END;
        const int typeObj = lua_type(lua, indexTable);
        if (typeObj != LUA_TTABLE)
        {
            if(typeObj == LUA_TNONE)
                lua_error_debug(lua, "expected: [%s]. got [nil]",getUserTypeAsString(expectedType));
            else
                lua_error_debug(lua, "expected: [%s]. got [%s]",getUserTypeAsString(expectedType),lua_typename(lua, typeObj));
        }
        lua_rawgeti(lua, indexTable, rawi);

        void * user_type = lua_check_MT_userData(lua,-1,&foundType);
        if(user_type == nullptr)
        {
            if(foundType >  mbm::L_USER_TYPE_BEGIN && foundType < mbm::L_USER_TYPE_END)
                lua_error_debug(lua, "expected [%s]. got [%s]",getUserTypeAsString(expectedType),getUserTypeAsString(foundType));
            else
                lua_error_debug(lua, "expected [%s]. got [%s]",getUserTypeAsString(expectedType),lua_typename(lua, typeObj));
        }
        lua_pop(lua, 1);//remove userdata from stack
        if(foundType != expectedType)
        {
            if(expectedType == mbm::L_USER_TYPE_RENDERIZABLE)
            {
                if(mbm::isRenderizableType(foundType))//cast from specific to base class renderizable is ok
                    return user_type;
                lua_error_debug(lua, "expected [%s]. got [%s]",getUserTypeAsString(expectedType),getUserTypeAsString(foundType));
                return nullptr;
            }
            else if(expectedType == mbm::L_USER_TYPE_VEC2 && foundType == mbm::L_USER_TYPE_VEC3)//cast from vec3 to vec2 is ok
            {
                return user_type;
            }
            else if((expectedType == mbm::L_USER_TYPE_VEC2 || expectedType == mbm::L_USER_TYPE_VEC3) && mbm::isRenderizableType(foundType))//get position from renderizable to vec3 or vec2 is ok
            {
                auto **ud = static_cast<mbm::RENDERIZABLE **>(user_type);
                auto *ptr = static_cast<mbm::RENDERIZABLE *>(*ud); //-V522
                static mbm::VEC3 * p;
                p = &(ptr->getPosition());
                return &p;
            }
            else 
            {
                lua_error_debug(lua, "expected [%s]. got [%s]",getUserTypeAsString(expectedType),getUserTypeAsString(foundType));
                return nullptr;
            }
        }
        return user_type;
    }

    void getFieldPrimaryFromTable(lua_State *lua, const int indexTable, const char *fieldName, const int LUA_TYPE,void *ptrRet)
    {
        lua_getfield(lua, indexTable, fieldName);
        switch (LUA_TYPE)
        {
            case LUA_TBOOLEAN:
            {
                auto *b = static_cast<bool *>(ptrRet);
                if (lua_type(lua, -1) == LUA_TBOOLEAN)
                    *b = lua_toboolean(lua, -1) ? true : false;
            }
            break;
            case LUA_TNUMBER:
            {
                auto *n = static_cast<float *>(ptrRet);
                if (lua_type(lua, -1) == LUA_TNUMBER)
                    *n = lua_tonumber(lua, -1);
            }
            break;
            case LUA_TSTRING:
            {
                auto *s = static_cast<std::string *>(ptrRet);
                if (lua_type(lua, -1) == LUA_TSTRING)
                    *s = lua_tostring(lua, -1);
            }
            break;
            default: {
            }
        }
        lua_pop(lua, 1);
    }

    void getFieldUnsigned8FromTable(lua_State *lua, const int indexTable, const char *fieldName,uint8_t *ptrRet)
    {
        lua_getfield(lua, indexTable, fieldName);
        if (lua_type(lua, -1) == LUA_TNUMBER)
            *ptrRet = (uint8_t)lua_tointeger(lua, -1);
        lua_pop(lua, 1);
    }

    void getFieldUnsignedShortFromTable(lua_State *lua, const int indexTable, const char *fieldName,unsigned short int *ptrRet)
    {
        lua_getfield(lua, indexTable, fieldName);
        if (lua_type(lua, -1) == LUA_TNUMBER)
            *ptrRet = (unsigned short int)lua_tointeger(lua, -1);
        lua_pop(lua, 1);
    }

    void getFieldSignedShortFromTable(lua_State *lua, const int indexTable, const char *fieldName, short int *ptrRet)
    {
        lua_getfield(lua, indexTable, fieldName);
        if (lua_type(lua, -1) == LUA_TNUMBER)
            *ptrRet = (short int)lua_tointeger(lua, -1);
        lua_pop(lua, 1);
    }

    void getFieldIntegerFromTable(lua_State *lua, const int indexTable, const char *fieldName,int *ptrRet)
    {
        lua_getfield(lua, indexTable, fieldName);
        if (lua_type(lua, -1) == LUA_TNUMBER)
            *ptrRet = (unsigned short int)lua_tointeger(lua, -1);
        lua_pop(lua, 1);
    }

    void getFloat2FieldTableFromTable(lua_State *lua, const int indexTable, const char *fieldNameTable,const char *fieldName1, const char *fieldName2, float *out1, float *out2)
    {
        lua_getfield(lua, indexTable, fieldNameTable);
        if (lua_type(lua, -1) == LUA_TTABLE)
        {
            const int top = lua_gettop(lua);
            getFieldPrimaryFromTable(lua, top, fieldName1, LUA_TNUMBER, out1);
            getFieldPrimaryFromTable(lua, top, fieldName2, LUA_TNUMBER, out2);
        }
        lua_pop(lua, 1);
    }

    void *lua_get_userType_no_throw (  lua_State *lua,
                                const int rawi, 
                                const int indexTable,
                                const mbm::L_USER_TYPE expectedType)
    {
        mbm::L_USER_TYPE foundType = mbm::L_USER_TYPE_END;
        const int typeObj = lua_type(lua, indexTable);
        if (typeObj != LUA_TTABLE)
        {
            return nullptr;
        }
        lua_rawgeti(lua, indexTable, rawi);

        void * user_type = lua_check_MT_userData(lua,-1,&foundType);
        lua_pop(lua, 1);//remove userdata from stack
        if(user_type == nullptr)
        {
            return nullptr;
        }
        if(foundType != expectedType)
        {
            if(expectedType == mbm::L_USER_TYPE_RENDERIZABLE)
            {
                if(mbm::isRenderizableType(foundType))//cast from specific to base class renderizable is ok
                    return user_type;
                return nullptr;
            }
            else if(expectedType == mbm::L_USER_TYPE_VEC2 && foundType == mbm::L_USER_TYPE_VEC3)//cast from vec3 to vec2 is ok
            {
                return user_type;
            }
            else if((expectedType == mbm::L_USER_TYPE_VEC2 || expectedType == mbm::L_USER_TYPE_VEC3) && mbm::isRenderizableType(foundType))//get position from renderizable to vec3 or vec2 is ok
            {
                auto **ud = static_cast<mbm::RENDERIZABLE **>(user_type);
                auto *ptr = static_cast<mbm::RENDERIZABLE *>(*ud); //-V522
                static mbm::VEC3 * p;
                p = &(ptr->getPosition());
                return &p;
            }
            else 
            {
                return nullptr;
            }
        }
        return user_type;
    }

    RENDERIZABLE * getRenderizableFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<mbm::RENDERIZABLE **>(lua_check_userType(lua,rawi,indexTable,mbm::L_USER_TYPE_RENDERIZABLE));
        return *ud;        
    }

    RENDERIZABLE * getRenderizableNoThrowFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<mbm::RENDERIZABLE **>(lua_get_userType_no_throw(lua,rawi,indexTable,mbm::L_USER_TYPE_RENDERIZABLE));
        if(ud == nullptr)
            return nullptr;
        return *ud;        
    }

    void lua_create_metatable_identifier(lua_State *lua,const char* _metatable_plugin,const int value)
    {
        luaL_newmetatable(lua, _metatable_plugin);
        lua_pushinteger(lua,value);
        lua_rawseti(lua,-2,1);
    }

    ANIMATION_MANAGER *getAnimationManagerFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<RENDERIZABLE **>(lua_check_userType(lua,rawi,indexTable,L_USER_TYPE_RENDERIZABLE));
        RENDERIZABLE* renderizable = *ud;
        ANIMATION_MANAGER * animManager = renderizable->getAnimationManager();
        if (animManager == nullptr)
            lua_error_debug(lua, "type of class [%d][%s] not implemented for animation_manager!!!", static_cast<int>(renderizable->getTypeClass()),renderizable->getTypeClassName());
        return animManager;
    }

    ANIMATION_MANAGER *getSafeAnimationManagerFromRenderizable(lua_State *lua,RENDERIZABLE * renderizable)
    {
        ANIMATION_MANAGER * animManager = renderizable->getAnimationManager();
        if (animManager == nullptr)
            lua_error_debug(lua, "type of class [%d][%s] not implemented for animation_manager!!!", static_cast<int>(renderizable->getTypeClass()),renderizable->getTypeClassName());
        return animManager;
    }

    FX *getFxFromRawTable(lua_State *lua, const int rawi, const int indexTable)
    {
        auto **ud = static_cast<RENDERIZABLE **>(lua_check_userType(lua,rawi,indexTable,L_USER_TYPE_RENDERIZABLE));
        RENDERIZABLE* renderizable = *ud;
        FX * fx = renderizable->getFx();
        if (fx == nullptr)
            lua_error_debug(lua, "type of class [%d][%s] not implemented for FX!!!", static_cast<int>(renderizable->getTypeClass()),renderizable->getTypeClassName());
        return fx;
    }

    FX *getSafeFxFromRenderizable(lua_State *lua, RENDERIZABLE * renderizable)
    {
        FX * fx = renderizable->getFx();
        if (fx == nullptr)
            lua_error_debug(lua, "type of class [%d][%s] not implemented for FX!!!", static_cast<int>(renderizable->getTypeClass()),renderizable->getTypeClassName());
        return fx;
    }

    ANIMATION *getSafeAnimFromRenderizable(lua_State *lua, RENDERIZABLE * renderizable)
    {
        ANIMATION* anim = nullptr;
        ANIMATION_MANAGER * animManager = renderizable->getAnimationManager();
        if (animManager == nullptr)
        {
            lua_error_debug(lua, "type of class [%d][%s] not implemented for ANIMATION_MANAGER!!!", static_cast<int>(renderizable->getTypeClass()),renderizable->getTypeClassName());
        }
        else
        {
            anim = animManager->getAnimation();
            if (anim == nullptr)
                lua_error_debug(lua, "type of class [%d][%s] not implemented for ANIMATION_MANAGER!!!", static_cast<int>(renderizable->getTypeClass()),renderizable->getTypeClassName());
        }
        return anim;
    }

    void getArrayFromTablePixels(lua_State *lua, const int index, unsigned char *lsArrayOut, const unsigned int sizeBuffer)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        if(sizeBuffer == rawlen)
        {
            for (size_t i = 1; i <= sizeBuffer; ++i)
            {
                lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
                lsArrayOut[i-1]  = (unsigned char)lua_tointeger(lua,-1);
                lua_pop(lua,1);
            }
        }
        else
        {
            lua_error_debug(lua,"Error table has different size as expected:\nexpected[%d] table[%d]\n[%s:%d]\n ",sizeBuffer,rawlen,__FILE__,__LINE__);
        }
    }
    void getArrayXYZ_noZ_FromTable(lua_State *lua, const int index, std::vector<VEC3> & xyz_out)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        xyz_out.resize(rawlen/2);

        for (size_t i = 1, j =0; i <= rawlen; i+=2, ++j)
        {
            lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
            lua_rawgeti(lua,index, static_cast<lua_Integer>(i+1));
            xyz_out[j]   = VEC3(lua_tonumber(lua, -2),lua_tonumber(lua, -1),0.0f);
            lua_pop(lua, 2);
        }
    }

    void getArrayXYZ_FromTable(lua_State *lua, const int index, std::vector<VEC3> & xyz_out)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        xyz_out.resize(rawlen/3);

        for (size_t i = 1, j =0; i <= rawlen; i+=3, ++j)
        {
            lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
            lua_rawgeti(lua,index, static_cast<lua_Integer>(i+1));
            lua_rawgeti(lua,index, static_cast<lua_Integer>(i+2));
            xyz_out[j]   = VEC3(lua_tonumber(lua, -3),lua_tonumber(lua, -2),lua_tonumber(lua, -1));
            lua_pop(lua, 3);
        }
    }

    void getArrayFloatFromTable(lua_State *lua, const int index, float *lsArrayOut, const unsigned int sizeBuffer)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        if(sizeBuffer == rawlen)
        {
            for (size_t i = 1; i <= sizeBuffer; ++i)
            {
                lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
                lsArrayOut[i-1] = lua_tonumber(lua,-1);
                lua_pop(lua,1);
            }
        }
        else
        {
            lua_error_debug(lua,"Error table has different size as expected:\nexpected[%d] table[%d]\n[%s:%d]\n ",sizeBuffer,rawlen,__FILE__,__LINE__);
        }
    }

    void get2ArrayFromTableWithField(lua_State *lua, const int index, float *lsArrayOut, const unsigned int sizeArray,const char * field_a,const char * field_b)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        if(sizeArray == (rawlen * 2))
        {
            for (size_t i = 1,j=0; i <= rawlen; i++, j+=2)
            {
                lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
                lua_getfield(lua, -1, field_a);
                lua_getfield(lua, -2, field_b);
                lsArrayOut[j]   = lua_tonumber(lua, -2);
                lsArrayOut[j+1] = lua_tonumber(lua, -1);
                lua_pop(lua, 3);
            }
        }
        else
        {
            lua_error_debug(lua,"Error table has different size as expected:\nexpected[%d] table[%d]\n[%s:%d]\n ",sizeArray,rawlen,__FILE__,__LINE__);
        }
    }

    void get3ArrayFromTableWithField(lua_State *lua, const int index, float *lsArrayOut, const unsigned int sizeArray,const char * field_a,const char * field_b,const char * field_c)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        if(sizeArray == (rawlen * 3))
        {
            for (size_t i = 1,j=0; i <= rawlen; i++, j+=3)
            {
                lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
                lua_getfield(lua, -1, field_a);
                lua_getfield(lua, -2, field_b);
                lua_getfield(lua, -3, field_c);
                lsArrayOut[j]   = lua_tonumber(lua, -3);
                lsArrayOut[j+1] = lua_tonumber(lua, -2);
                lsArrayOut[j+2] = lua_tonumber(lua, -1);
                lua_pop(lua, 4);
            }
        }
        else
        {
            lua_error_debug(lua,"Error table has different size as expected:\nexpected[%d] table[%d]\n[%s:%d]\n ",sizeArray,rawlen,__FILE__,__LINE__);
        }
    }

    void getArrayUintFromTable(lua_State *lua, const int index, unsigned short int *lsArrayOut, const unsigned int sizeBuffer)
    {
        const size_t rawlen = lua_rawlen(lua,index);
        if(sizeBuffer == rawlen)
        {
            for (size_t i = 1; i <= sizeBuffer; ++i)
            {
                lua_rawgeti(lua,index, static_cast<lua_Integer>(i));
                lsArrayOut[i-1] = (unsigned short int)lua_tointeger(lua, -1);
                lua_pop(lua,1);
            }
        }
        else
        {
            lua_error_debug(lua,"Error table has different size as expected:\nexpected[%d] table[%d]\n[%s:%d]\n ",sizeBuffer,rawlen,__FILE__,__LINE__);
        }
    }

    static int getDynamicVariableFromPtr(lua_State *lua, DYNAMIC_VAR *dyVar, const char *what)
    {
        const char *      strinChar = nullptr;
        if (dyVar == nullptr)
        {
            lua_pushnil(lua);
        }
        else
        {
            switch (dyVar->type)
            {
                case DYNAMIC_BOOL:
                {
                    const bool value = dyVar->getBool();
                    lua_pushboolean(lua, value ? 1 : 0);
                }
                break;
                case DYNAMIC_CHAR:
                {
                    const char value = dyVar->getChar();
                    char       str[2];
                    str[0] = value;
                    str[1] = 0;
                    lua_pushstring(lua, str);
                }
                break;
                case DYNAMIC_INT:
                {
                    const int value = dyVar->getInt();
                    lua_pushinteger(lua, value);
                }
                break;
                case DYNAMIC_FLOAT:
                {
                    const float value = dyVar->getFloat();
                    lua_pushnumber(lua, value);
                }
                break;
                case DYNAMIC_CSTRING:
                {
                    strinChar = dyVar->getString();
                    lua_pushstring(lua, strinChar);
                }
                break;
                case DYNAMIC_SHORT:
                {
                    const short value = dyVar->getShort();
                    lua_pushinteger(lua,static_cast<lua_Integer>(value));
                }
                break;
                case DYNAMIC_VOID: { return lua_error_debug(lua, "variable [%s] type void!", what);}
                case DYNAMIC_TABLE:
                {
                    const int tref = dyVar->getInt();
                    lua_rawgeti(lua, LUA_REGISTRYINDEX, tref);
                }
                break;
                case DYNAMIC_FUNCTION:
                {
                    const int tref = dyVar->getInt();
                    lua_rawgeti(lua, LUA_REGISTRYINDEX, tref);
                }
                break;
                default: { return lua_error_debug(lua, "variable [%s] unknown!", what);}
            }
        }
        return 1;
    }

    int getDynamicVariable(lua_State *lua, std::map<std::string, DYNAMIC_VAR *> &lsDynamicVar, const char *what)
    {
        return getDynamicVariableFromPtr(lua, lsDynamicVar[what], what);
    }

    int getVariable(lua_State *lua, RENDERIZABLE *ptr, const char *what)
    {
        return getDynamicVariableFromPtr(lua, ptr->getDynamicVar(what), what);
    }

    void getFieldUnsignedFromTable(lua_State *lua, const int indexTable, const char *fieldName,uint32_t *ptrRet)
    {
        lua_getfield(lua, indexTable, fieldName);
        if (lua_type(lua, -1) == LUA_TNUMBER)
            *ptrRet = lua_tointeger(lua, -1);
        lua_pop(lua, 1);
    }

    

    void push_uint16_arrayFromTable(lua_State *lua, const uint16_t * lsArrayIn, const unsigned int sizeBuffer,const bool one_based)
    {
        lua_newtable(lua);
        if(one_based)
        {
            for(unsigned int i=0; i < sizeBuffer; ++i )
            {
                lua_pushinteger(lua,lsArrayIn[i] + 1);
                lua_rawseti(lua, -2, i+1);
            }
        }
        else
        {
            for(unsigned int i=0; i < sizeBuffer; ++i )
            {
                lua_pushinteger(lua,lsArrayIn[i]);
                lua_rawseti(lua, -2, i+1);
            }
        }
    }

    void push2VectorArrayToTableWithField(lua_State * lua, const std::vector<float> & vec, const char* field_a, const char* field_b)
    {
        lua_newtable(lua);
        const unsigned int s = static_cast<unsigned int>(vec.size());
        const float * pData  = vec.data();
        for(unsigned int i=0,j = 1; i < s; i += 2, ++j)
        {
            lua_newtable(lua);

            lua_pushnumber(lua, pData[i]);
            lua_setfield(lua, -2, field_a);

            lua_pushnumber(lua, pData[i+1]);
            lua_setfield(lua, -2, field_b);

            lua_rawseti(lua, -2, j);
        }
    }

    void push3VectorArrayToTableWithField(lua_State * lua, const std::vector<float> & vec, const char* field_a, const char* field_b, const char* field_c)
    {
        lua_newtable(lua);
        const unsigned int s = static_cast<unsigned int>(vec.size());
        const float * pData  = vec.data();
        for(unsigned int i=0,j = 1; i < s; i += 3, ++j)
        {
            lua_newtable(lua);

            lua_pushnumber(lua, pData[i]);
            lua_setfield(lua, -2, field_a);

            lua_pushnumber(lua, pData[i+1]);
            lua_setfield(lua, -2, field_b);

            lua_pushnumber(lua, pData[i+2]);
            lua_setfield(lua, -2, field_c);

            lua_rawseti(lua, -2, j);
        }
    }

    void unrefTableByIdTableRef(DYNAMIC_VAR *dyVar, lua_State *lua)
    {
        if (dyVar && (dyVar->type == DYNAMIC_TABLE || dyVar->type == DYNAMIC_FUNCTION))
        {
            const int tref = dyVar->getInt();
            if (tref != LUA_NOREF)
            {
                luaL_unref(lua, LUA_REGISTRYINDEX, tref);
                dyVar->setInt(LUA_NOREF);
            }
        }
    }

    void setDynamicVar(const char *nameVar, DYNAMIC_VAR *  nDvar,std::map<std::string, DYNAMIC_VAR *> &lsDynamicVar)
    {
        DYNAMIC_VAR *oldVar = lsDynamicVar[nameVar];
        if (oldVar)
            delete oldVar;
        oldVar                = nullptr;
        lsDynamicVar[nameVar] = nDvar;
    }

    int setDynamicVariable(lua_State *lua, std::map<std::string, DYNAMIC_VAR *> &lsDynamicVar, const char *what)
    {
        const int         top   = lua_gettop(lua);
        const int         type  = lua_type(lua, top);
        DYNAMIC_VAR *dyVar = lsDynamicVar[what];
        switch (type)
        {
            case LUA_TNIL:
            {
                unrefTableByIdTableRef(dyVar, lua);
                setDynamicVar(what, nullptr, lsDynamicVar);
            }
            break;
            case LUA_TNUMBER:
            {
                float var = lua_tonumber(lua, top);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_FLOAT)
                {
                    setDynamicVar(what, nullptr, lsDynamicVar);
                    dyVar              = new DYNAMIC_VAR(DYNAMIC_FLOAT, &var);
                    lsDynamicVar[what] = dyVar;
                }
                else
                {
                    switch(dyVar->type)
                    {
                        case DYNAMIC_FLOAT:
                        {
                            dyVar->setFloat(var);
                        }
                        break;
                        case DYNAMIC_INT:
                        {
                            dyVar->setInt(static_cast<int>(var));
                        }
                        break;
                        case DYNAMIC_SHORT:
                        {
                            dyVar->setShort(static_cast<short int>(var));
                        }
                        break;
                        default:{}
                    }
                }
            }
            break;
            case LUA_TBOOLEAN:
            {
                bool var = lua_toboolean(lua, top) ? true : false;
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_BOOL)
                {
                    setDynamicVar(what, nullptr, lsDynamicVar);
                    dyVar              = new DYNAMIC_VAR(DYNAMIC_BOOL, &var);
                    lsDynamicVar[what] = dyVar;
                }
                else if (dyVar->type == DYNAMIC_BOOL)
                {
                    dyVar->setBool(var);
                }
            }
            break;
            case LUA_TSTRING:
            {
                const char *var = lua_tostring(lua, top);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_CSTRING)
                {
                    setDynamicVar(what, nullptr, lsDynamicVar);
                    dyVar              = new DYNAMIC_VAR(DYNAMIC_CSTRING,var);
                    lsDynamicVar[what] = dyVar;
                }
                else if (dyVar->type == DYNAMIC_CSTRING)
                {
                    dyVar->setString(var);
                }
            }
            break;
            case LUA_TTABLE:
            {
                const int tref = luaL_ref(lua, LUA_REGISTRYINDEX);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_TABLE)
                {
                    setDynamicVar(what, nullptr, lsDynamicVar);
                    dyVar              = new DYNAMIC_VAR(DYNAMIC_TABLE,&tref);
                    lsDynamicVar[what] = dyVar;
                }
                else if (dyVar->type == DYNAMIC_TABLE)
                {
                    dyVar->setVoid(static_cast<const void*>(&tref));
                }
            }
            break;
            case LUA_TFUNCTION:
            {
                const int tref = luaL_ref(lua, LUA_REGISTRYINDEX);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_FUNCTION)
                {
                    setDynamicVar(what, nullptr, lsDynamicVar);
                    dyVar              = new DYNAMIC_VAR(DYNAMIC_FUNCTION,&tref);
                    lsDynamicVar[what] = dyVar;
                }
                else if (dyVar->type == DYNAMIC_FUNCTION)
                {
                    dyVar->setVoid(static_cast<const void*>(&tref));
                }
            }
            break;
            case LUA_TUSERDATA: { return lua_error_debug(lua, "variable [%s] userdata not allowed!", what);}
            case LUA_TTHREAD: { return lua_error_debug(lua, "variable [%s] thread not allowed!", what);}
            case LUA_TLIGHTUSERDATA: { return lua_error_debug(lua, "variable [%s] light userdata not allowed!", what);}
            default: { return lua_error_debug(lua, "variable [%s] unknown!", what);}
        }
        return 0;
    }

    static int setDynamicVariableOnRenderizable(lua_State *lua, RENDERIZABLE *ptr, const char *what)
    {
        const int         top   = lua_gettop(lua);
        const int         type  = lua_type(lua, top);
        DYNAMIC_VAR *dyVar = ptr->getDynamicVar(what);
        switch (type)
        {
            case LUA_TNIL:
            {
                unrefTableByIdTableRef(dyVar, lua);
                ptr->setDynamicVar(what, nullptr);
            }
            break;
            case LUA_TNUMBER:
            {
                float var = lua_tonumber(lua, top);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_FLOAT)
                {
                    ptr->setDynamicVar(what, new DYNAMIC_VAR(DYNAMIC_FLOAT, &var));
                }
                else
                {
                    switch(dyVar->type)
                    {
                        case DYNAMIC_FLOAT:
                        {
                            dyVar->setFloat(var);
                        }
                        break;
                        case DYNAMIC_INT:
                        {
                            dyVar->setInt(static_cast<int>(var));
                        }
                        break;
                        case DYNAMIC_SHORT:
                        {
                            dyVar->setShort(static_cast<short int>(var));
                        }
                        break;
                        default:{}
                    }
                }
            }
            break;
            case LUA_TBOOLEAN:
            {
                bool var = lua_toboolean(lua, top) ? true : false;
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_BOOL)
                {
                    ptr->setDynamicVar(what, new DYNAMIC_VAR(DYNAMIC_BOOL, &var));
                }
                else if (dyVar->type == DYNAMIC_BOOL)
                {
                    dyVar->setBool(var);
                }
            }
            break;
            case LUA_TSTRING:
            {
                const char *var = lua_tostring(lua, top);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_CSTRING)
                {
                    ptr->setDynamicVar(what, new DYNAMIC_VAR(DYNAMIC_CSTRING,var));
                }
                else if (dyVar->type == DYNAMIC_CSTRING)
                {
                    dyVar->setString(var);
                }
            }
            break;
            case LUA_TTABLE:
            {
                const int tref = luaL_ref(lua, LUA_REGISTRYINDEX);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_TABLE)
                {
                    ptr->setDynamicVar(what, new DYNAMIC_VAR(DYNAMIC_TABLE,&tref));
                }
                else if (dyVar->type == DYNAMIC_TABLE)
                {
                    dyVar->setVoid(static_cast<const void*>(&tref));
                }
            }
            break;
            case LUA_TFUNCTION:
            {
                const int tref = luaL_ref(lua, LUA_REGISTRYINDEX);
                unrefTableByIdTableRef(dyVar, lua);
                if (dyVar == nullptr || dyVar->type != DYNAMIC_FUNCTION)
                {
                    ptr->setDynamicVar(what, new DYNAMIC_VAR(DYNAMIC_FUNCTION,&tref));
                }
                else if (dyVar->type == DYNAMIC_FUNCTION)
                {
                    dyVar->setVoid(static_cast<const void*>(&tref));
                }
            }
            break;
            case LUA_TUSERDATA: { return lua_error_debug(lua, "variable [%s] userdata not allowed!", what);}
            case LUA_TTHREAD: { return lua_error_debug(lua, "variable [%s] thread not allowed!", what);}
            case LUA_TLIGHTUSERDATA: { return lua_error_debug(lua, "variable [%s] light userdata not allowed!", what);}
            default: { return lua_error_debug(lua, "variable [%s] unknown!", what);}
        }
        return 0;
    }

    int setVariable(lua_State *lua, RENDERIZABLE *ptr, const char *what)
    {
        return setDynamicVariableOnRenderizable(lua, ptr, what);
    }

    const char *getRandomNameTexture()
    {
        static char seqTextureName[255] = "";
        static int  n                   = 1;
        snprintf(seqTextureName, sizeof(seqTextureName), "__Texture_%d.png", n++);
        return seqTextureName;
    }

    int verifyDynamicCast(lua_State *lua, void *ptr, int line, const char *__file)
    {
        if (ptr == nullptr)
        {
            return lua_error_debug(lua, "error on casting [%s] [%d]", __file, line);
        }
        return 1;
    }

    int errorLuaPushFalse(lua_State *,const char* msg)
    {
        if(msg)
            INFO_LOG(msg);
        return 1;
    }

    static VEC2 getPositionFromTableLuaToLine(lua_State *lua,const int indexTable)
    {
        VEC2 pos;
        getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &pos.x);
        getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &pos.y);
        return pos;
    }

    static int setPhysicsFromRenderizable(lua_State *lua, PhysicsTableStaging *infoPhysics, const int indexTable, LINE_MESH *lineMesh)
    {
        if (lua_isuserdata(lua, indexTable) && indexTable > 2)
        {
            lua_settop(lua,indexTable-1);//remove userdata from stack
            const int rawi = 1;
            auto** pptr = static_cast<RENDERIZABLE**>(lua_check_userType(lua,rawi,indexTable-1,L_USER_TYPE_RENDERIZABLE));
            if (pptr)
            {
                auto* ptr = static_cast<RENDERIZABLE*>(*pptr);
                if (ptr == nullptr)
                {
                    return verifyDynamicCast(lua,ptr,__LINE__,__FILE__);
                }
                const PHYSICS_COLLIDERS *pInfoPhysics = ptr->getPhysicsColliders();
                if (!pInfoPhysics)
                {
                    return lua_error_debug(lua, "Unexpected object [%s] has no physics table",ptr->getTypeClassName());
                }
                if (!infoPhysics->copyFrom(*pInfoPhysics))
                    return lua_error_debug(lua, "Could not copy collider data");
                if (lineMesh)
                {
                    lineMesh->setPosition(ptr->getPosition());

                    for (uint32_t colliderIndex = 0; colliderIndex < pInfoPhysics->getTotal(); ++colliderIndex)
                    {
                        PHYSICS_COLLIDER_INFO info;
                        if (!pInfoPhysics->getInfo(colliderIndex, info) || info.type != PHYSICS_COLLIDER_CUBE) continue;
                        std::vector<VEC3> vertex(5);
                        vertex[0].x = -info.halfDimensions.x + info.center.x;
                        vertex[0].y = -info.halfDimensions.y + info.center.y;
                        vertex[1].x = -info.halfDimensions.x + info.center.x;
                        vertex[1].y =  info.halfDimensions.y + info.center.y;
                        vertex[2].x =  info.halfDimensions.x + info.center.x;
                        vertex[2].y =  info.halfDimensions.y + info.center.y;
                        vertex[3].x =  info.halfDimensions.x + info.center.x;
                        vertex[3].y = -info.halfDimensions.y + info.center.y;
                        vertex[4].x = -info.halfDimensions.x + info.center.x;
                        vertex[4].y = -info.halfDimensions.y + info.center.y;
                        lineMesh->add(std::move(vertex));
                    }

                    for (uint32_t colliderIndex = 0; colliderIndex < pInfoPhysics->getTotal(); ++colliderIndex)
                    {
                        PHYSICS_COLLIDER_INFO info;
                        if (!pInfoPhysics->getInfo(colliderIndex, info) || info.type != PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8) continue;
                        VEC3 points[8];
                        for (uint32_t point = 0; point < 8; ++point) pInfoPhysics->getPoint(colliderIndex, point, points[point]);
                        std::vector<VEC3> box(16);
                        box[0] = points[0]; box[1] = points[1]; box[2] = points[0]; box[3] = points[3];
                        box[4] = points[0]; box[5] = points[4]; box[6] = points[5]; box[7] = points[1];
                        box[8] = points[5]; box[9] = points[6]; box[10] = points[7]; box[11] = points[3];
                        box[12] = points[2]; box[13] = points[6]; box[14] = points[7]; box[15] = points[4];
                        lineMesh->add(std::move(box));
                    }

                    for (uint32_t colliderIndex = 0; colliderIndex < pInfoPhysics->getTotal(); ++colliderIndex)
                    {
                        PHYSICS_COLLIDER_INFO info;
                        if (!pInfoPhysics->getInfo(colliderIndex, info) || info.type != PHYSICS_COLLIDER_CONVEX_POLYHEDRON) continue;
                        std::vector<VEC3> outline;
                        outline.reserve(info.pointCount + 1);
                        for (uint32_t pointIndex = 0; pointIndex < info.pointCount; ++pointIndex)
                        {
                            VEC3 point;
                            if (!pInfoPhysics->getPoint(colliderIndex, pointIndex, point)) continue;
                            outline.push_back(point);
                        }
                        if (!outline.empty()) outline.push_back(outline.front());
                        lineMesh->add(std::move(outline));
                    }

                    for (uint32_t colliderIndex = 0; colliderIndex < pInfoPhysics->getTotal(); ++colliderIndex)
                    {
                        PHYSICS_COLLIDER_INFO info;
                        if (!pInfoPhysics->getInfo(colliderIndex, info) || info.type != PHYSICS_COLLIDER_SPHERE) continue;
                        std::vector<VEC3> circleLine(361);
                        for (unsigned int i = 0; i < 361; i++)
                        {
                            circleLine[i].x = (sinf(util::degreeToRadian(static_cast<float>(i))) * info.radius) + info.center.x;
                            circleLine[i].y = (cosf(util::degreeToRadian(static_cast<float>(i))) * info.radius) + info.center.y;
                        }
                        lineMesh->add(std::move(circleLine));
                    }

                    for (uint32_t colliderIndex = 0; colliderIndex < pInfoPhysics->getTotal(); ++colliderIndex)
                    {
                        PHYSICS_COLLIDER_INFO info;
                        if (!pInfoPhysics->getInfo(colliderIndex, info) || info.type != PHYSICS_COLLIDER_TRIANGLE) continue;
                        std::vector<VEC3> vertex(4);
                        for (uint32_t pointIndex = 0; pointIndex < 3; ++pointIndex)
                            pInfoPhysics->getPoint(colliderIndex, pointIndex, vertex[pointIndex]);
                        vertex[3] = vertex[0];
                        lineMesh->add(std::move(vertex));
                    }
                }
            }
        }
        return 0;
    }

    // Store the validated contour as triangles because Box2D consumes triangle fixtures.
    static int setConvexPolygonPhysics(lua_State* lua, const int table,
                                      PhysicsTableStaging *info, LINE_MESH *lineMesh)
    {
        std::array<VEC2, 64> points;
        lua_getfield(lua, table, "points");
        if (!lua_istable(lua, -1))
            return lua_error_debug(lua, "convexPolygon requires points={{x=...,y=...},...}");
        const size_t count = lua_rawlen(lua, -1);
        if (count < 3 || count > points.size())
            return lua_error_debug(lua, "convexPolygon requires 3 to 64 vertices");
        double extent = 0;
        for (size_t i = 0; i < count; ++i)
        {
            lua_rawgeti(lua, -1, static_cast<lua_Integer>(i + 1));
            if (!lua_istable(lua, -1))
                return lua_error_debug(lua, "convexPolygon vertex must contain numeric x and y");
            for (const char* axis : {"x", "y"})
            {
                lua_getfield(lua, -1, axis);
                const double value = lua_tonumber(lua, -1);
                if (lua_type(lua, -1) != LUA_TNUMBER || !std::isfinite(value) ||
                    std::abs(value) > (std::numeric_limits<float>::max)())
                    return lua_error_debug(lua, "convexPolygon coordinates must be finite numbers");
                if (*axis == 'x') points[i].x = static_cast<float>(value);
                else points[i].y = static_cast<float>(value);
                lua_pop(lua, 1);
            }
            lua_pop(lua, 1);
            extent = (std::max)(extent, std::abs(double(points[i].x) - points[0].x));
            extent = (std::max)(extent, std::abs(double(points[i].y) - points[0].y));
        }
        lua_pop(lua, 1);
        const double tolerance = extent * extent * 1e-7;
        int winding = 0;
        // Every other vertex must lie strictly on the same side of every edge.
        // This also rejects repeats, collinear edges and self-intersecting contours.
        for (size_t i = 0; i < count; ++i)
        {
            const auto& a = points[i];
            const auto& b = points[(i + 1) % count];
            for (size_t j = 0; j < count; ++j)
            {
                if (j == i || j == (i + 1) % count) continue;
                const double cross = (double(b.x) - a.x) * (double(points[j].y) - a.y) -
                                     (double(b.y) - a.y) * (double(points[j].x) - a.x);
                const int side = cross > tolerance ? 1 : (cross < -tolerance ? -1 : 0);
                if (!side || (winding && side != winding))
                    return lua_error_debug(lua, "convexPolygon requires a strictly convex ordered contour, without repeated or collinear vertices");
                winding = side;
            }
        }
        if (winding < 0) std::reverse(points.begin(), points.begin() + count);
        for (size_t i = 1; i + 1 < count; ++i)
        {
            auto* triangle = new TRIANGLE();
            triangle->point[0] = VEC3(points[0].x, points[0].y, 0.0f);
            triangle->point[1] = VEC3(points[i].x, points[i].y, 0.0f);
            triangle->point[2] = VEC3(points[i+1].x, points[i+1].y, 0.0f);
            info->lsTriangle.push_back(triangle);
        }
        if (lineMesh)
        {
            std::vector<VEC3> outline;
            for (size_t i = 0; i <= count; ++i)
                outline.emplace_back(points[i % count].x, points[i % count].y, 0.0f);
            lineMesh->add(std::move(outline));
        }
        return 0;
    }

    static int setPhysicsFromTablePureLua(lua_State *lua, PhysicsTableStaging *infoPhysics,
                                         const int indexTable, LINE_MESH *lineMesh, const bool singleObj)
    {
        std::string strType;
        const int indexSubTable     = lua_gettop(lua)+1;
        const int iindexNextSubTable= indexSubTable+1;
        if(lua_istable(lua,indexTable))
        {
            getFieldPrimaryFromTable(lua, indexTable, "type", LUA_TSTRING, &strType);
            if (strType.size() > 0)
            {
                const char* myType = strType.c_str();
                if (strcmp(myType, "convexPolygon") == 0)
                    return setConvexPolygonPhysics(lua, indexTable, infoPhysics, lineMesh);
                else if (strcmp(myType, "rectangle") == 0)//from Tile
                {
                    float width = 0;
                    float height = 0;
                    bool hasAngle = false;
                    lua_getfield(lua,indexTable,"width");
                    if(lua_isnumber(lua,indexSubTable))
                        width = lua_tonumber(lua,indexSubTable);
                    lua_pop(lua, 1);
                    lua_getfield(lua,indexTable,"height");
                    if(lua_isnumber(lua,indexSubTable))
                        height = lua_tonumber(lua,indexSubTable);
                    lua_pop(lua, 1);
                    lua_getfield(lua,indexTable,"radian");
                    if(lua_isnumber(lua,indexSubTable))
                        hasAngle = true;
                    lua_pop(lua, 1);
                    if ((width <= 0.0f && height <= 0.0f) || hasAngle)//rotated
                    {
                        lua_getfield(lua,indexTable,"points");
                        if (lua_istable(lua, indexSubTable))
                        {
                            VEC2 points[4];
                            const int len = lua_rawlen(lua,indexSubTable);
                            for (int j = 1; j <= len; ++j)
                            {
                                lua_rawgeti(lua,indexSubTable,j);
                                if (lua_istable(lua, iindexNextSubTable))
                                {
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[j-1].x);
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[j-1].y);
                                }
                                lua_pop(lua,1);
                            }
                            auto* triangleA = new TRIANGLE();
                            auto* triangleB = new TRIANGLE();
                            triangleA->point[0].x = points[0].x;
                            triangleA->point[0].y = points[0].y;
                            triangleA->point[1].x = points[1].x;
                            triangleA->point[1].y = points[1].y;
                            triangleA->point[2].x = points[2].x;
                            triangleA->point[2].y = points[2].y;

                            triangleB->point[0].x = points[2].x;
                            triangleB->point[0].y = points[2].y;
                            triangleB->point[1].x = points[3].x;
                            triangleB->point[1].y = points[3].y;
                            triangleB->point[2].x = points[0].x;
                            triangleB->point[2].y = points[0].y;

                            infoPhysics->lsTriangle.push_back(triangleA);
                            infoPhysics->lsTriangle.push_back(triangleB);

                            if (lineMesh)
                            {
                                std::vector<VEC3> vertex_1(4);
                                const VEC2 pos = getPositionFromTableLuaToLine(lua,indexTable);

                                auto moveIfNotSingle = [&pos](std::vector<VEC3> & wich_vertex,const bool IsingleObj) -> bool
                                {
                                    if (IsingleObj == false)
                                    {
                                        for (auto & i : wich_vertex)
                                        {
                                            i.x += pos.x;
                                            i.y += pos.y;
                                        }
                                    }
                                    return IsingleObj;
                                };
                                vertex_1[0].x = triangleA->point[0].x;
                                vertex_1[0].y = triangleA->point[0].y;
                                vertex_1[1].x = triangleA->point[1].x;
                                vertex_1[1].y = triangleA->point[1].y;
                                vertex_1[2].x = triangleA->point[2].x;
                                vertex_1[2].y = triangleA->point[2].y;
                                vertex_1[3].x = triangleA->point[0].x;
                                vertex_1[3].y = triangleA->point[0].y;

                                moveIfNotSingle(vertex_1,singleObj);

                                lineMesh->add(std::move(vertex_1));

                                std::vector<VEC3> vertex(4);
                                
                                vertex[0].x = triangleB->point[0].x;
                                vertex[0].y = triangleB->point[0].y;
                                vertex[1].x = triangleB->point[1].x;
                                vertex[1].y = triangleB->point[1].y;
                                vertex[2].x = triangleB->point[2].x;
                                vertex[2].y = triangleB->point[2].y;
                                vertex[3].x = triangleB->point[0].x;
                                vertex[3].y = triangleB->point[0].y;

                                if (moveIfNotSingle(vertex,singleObj) == true)
                                {
                                    VEC3 &position = lineMesh->getPosition();
                                    position.x = pos.x;
                                    position.y = pos.y;
                                }
                                
                                lineMesh->add(std::move(vertex));
                            }
                        }
                        lua_pop(lua,1);
                    }
                    else
                    {
                        auto  cube = new CUBE(width,height,0.0f);
                        infoPhysics->lsCube.push_back(cube);
                        const VEC2 _p(getPositionFromTableLuaToLine(lua,indexTable));
                        VEC3 pos(_p.x,_p.y,0);

                        lua_getfield(lua,indexTable,"center");
                        if(lua_istable(lua,indexSubTable))
                        {
                            getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &pos.x);
                            getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &pos.y);
                            getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &pos.z);
                        }
                        lua_pop(lua, 1);

                        cube->absCenter.x = pos.x;
                        cube->absCenter.y = pos.y;
                        
                        if(lineMesh)
                        {
                            std::vector<VEC3> vertex(5);
                            vertex[0].x = -cube->halfDim.x;
                            vertex[0].y = -cube->halfDim.y;
                            vertex[1].x = -cube->halfDim.x;
                            vertex[1].y =  cube->halfDim.y; //-V525
                            vertex[2].x =  cube->halfDim.x;
                            vertex[2].y =  cube->halfDim.y;
                            vertex[3].x =  cube->halfDim.x;
                            vertex[3].y = -cube->halfDim.y;
                            vertex[4].x = -cube->halfDim.x;
                            vertex[4].y = -cube->halfDim.y;
                            
                            if (singleObj)
                            {
                                VEC3 &position = lineMesh->getPosition();
                                position.x = pos.x;
                                position.y = pos.y;
                            }
                            else
                            {
                                vertex[0].x += pos.x;
                                vertex[0].y += pos.y;
                                vertex[1].x += pos.x;
                                vertex[1].y += pos.y;
                                vertex[2].x += pos.x;
                                vertex[2].y += pos.y;
                                vertex[3].x += pos.x;
                                vertex[3].y += pos.y;
                                vertex[4].x += pos.x;
                                vertex[4].y += pos.y; 
                            }
                            lineMesh->add(std::move(vertex));
                        }
                    }
                }
                else if(strcmp(myType,"cube") == 0 || strcmp(myType,"rect") == 0)
                {
                    auto  cube = new CUBE();
                    infoPhysics->lsCube.push_back(cube);
                    lua_getfield(lua,indexTable,"center");
                    if(lua_istable(lua,indexSubTable))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &cube->absCenter.x);
                        getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &cube->absCenter.y);
                        getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &cube->absCenter.z);
                        lua_pop(lua, 1);
                    }
                    else
                    {
                        lua_pop(lua, 1);
                        getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &cube->absCenter.x);
                        getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &cube->absCenter.y);
                        getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &cube->absCenter.z);
                    }

                    lua_getfield(lua,indexTable,"half");
                    if(lua_istable(lua,indexSubTable))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &cube->halfDim.x);
                        getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &cube->halfDim.y);
                        getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &cube->halfDim.z);
                        if(cube->halfDim.x <= 0.0f)
                            return errorLuaPushFalse(lua,"error: half.x must be > 0.0");
                        if(cube->halfDim.y <= 0.0f)
                            return errorLuaPushFalse(lua,"error: half.y must be > 0.0");
                        if(cube->halfDim.z <  0.0f)
                            return errorLuaPushFalse(lua,"error: half.z must be >= 0.0");
                        lua_pop(lua, 1);
                    }
                    else
                    {
                        lua_pop(lua, 1);
                        getFieldPrimaryFromTable(lua, indexTable, "width", LUA_TNUMBER, &cube->halfDim.x);
                        getFieldPrimaryFromTable(lua, indexTable, "height", LUA_TNUMBER, &cube->halfDim.y);
                        getFieldPrimaryFromTable(lua, indexTable, "depth", LUA_TNUMBER, &cube->halfDim.z);
                        cube->halfDim.x *= 0.5f;
                        cube->halfDim.y *= 0.5f;
                        cube->halfDim.z *= 0.5f;
                    }
                    
                    if(lineMesh)
                    {
                        std::vector<VEC3> vertex(5);
                        if (singleObj)
                        {
                            vertex[0].x = -cube->halfDim.x;
                            vertex[0].y = -cube->halfDim.y;
                            vertex[1].x = -cube->halfDim.x;
                            vertex[1].y =  cube->halfDim.y; //-V525
                            vertex[2].x =  cube->halfDim.x;
                            vertex[2].y =  cube->halfDim.y;
                            vertex[3].x =  cube->halfDim.x;
                            vertex[3].y = -cube->halfDim.y;
                            vertex[4].x = -cube->halfDim.x;
                            vertex[4].y = -cube->halfDim.y;
                            VEC3 &position = lineMesh->getPosition();
                            position.x = cube->absCenter.x;
                            position.y = cube->absCenter.y;
                        }
                        else
                        {
                            vertex[0].x = -cube->halfDim.x + cube->absCenter.x;
                            vertex[0].y = -cube->halfDim.y + cube->absCenter.y;
                            vertex[1].x = -cube->halfDim.x + cube->absCenter.x;
                            vertex[1].y =  cube->halfDim.y + cube->absCenter.y; //-V525
                            vertex[2].x =  cube->halfDim.x + cube->absCenter.x;
                            vertex[2].y =  cube->halfDim.y + cube->absCenter.y;
                            vertex[3].x =  cube->halfDim.x + cube->absCenter.x;
                            vertex[3].y = -cube->halfDim.y + cube->absCenter.y;
                            vertex[4].x = -cube->halfDim.x + cube->absCenter.x;
                            vertex[4].y = -cube->halfDim.y + cube->absCenter.y;
                        }
                        lineMesh->add(std::move(vertex));
                    }
                }
                else if(strcmp(myType,"triangle") == 0)
                {
                    auto  triangle = new TRIANGLE();
                    float z = 0;
                    infoPhysics->lsTriangle.push_back(triangle);
                    getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &triangle->position.x);
                    getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &triangle->position.y);

                    lua_getfield(lua,indexTable,"center");
                    if(lua_istable(lua,indexSubTable))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &triangle->position.x);
                        getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &triangle->position.y);
                        getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &z);
                    }
                    lua_pop(lua, 1);

                    for(int j=0; j< 3; ++j)
                    {
                        const char l = 'a' + static_cast<char>(j);
                        const char letter[2] = {l,0};
                        lua_getfield(lua,indexTable,letter);
                        if(lua_istable(lua,indexSubTable))
                        {
                            getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &triangle->point[j].x);
                            getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &triangle->point[j].y);
                            getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &triangle->point[j].z);
                        }
                        else
                        {
                            lua_pop(lua, 1);
                            int len = lua_rawlen(lua,indexSubTable);
                            if(len == 0)
                            {
                                lua_getfield(lua,indexTable,"points");
                                if (lua_istable(lua, indexSubTable))
                                    len = lua_rawlen(lua,indexSubTable);
                                else
                                    break;
                            }
                            if(len > 0)
                            {
                                int indexNoPoint = 0;
                                VEC3 points[3];
                                lua_rawgeti(lua,indexSubTable,1);
                                if (lua_istable(lua, iindexNextSubTable))
                                {
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[0].x);
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[0].y);
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "z", LUA_TNUMBER, &points[0].z);
                                }
                                lua_pop(lua,1);

                                if(len >= 2)
                                {
                                    lua_rawgeti(lua,indexSubTable,2);
                                    if (lua_istable(lua, iindexNextSubTable))
                                    {
                                        getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[1].x);
                                        getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[1].y);
                                        getFieldPrimaryFromTable(lua, iindexNextSubTable, "z", LUA_TNUMBER, &points[1].z);
                                    }
                                    lua_pop(lua,1);
                                }
                                else
                                {
                                    points[1].x = points[indexNoPoint].x;
                                    points[1].y = points[indexNoPoint].y;
                                    indexNoPoint = 1;
                                }

                                if(len >= 3)
                                {
                                    lua_rawgeti(lua,indexSubTable,3);
                                    if (lua_istable(lua, iindexNextSubTable))
                                    {
                                        getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[2].x);
                                        getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[2].y);
                                        getFieldPrimaryFromTable(lua, iindexNextSubTable, "z", LUA_TNUMBER, &points[2].z);
                                    }
                                    lua_pop(lua,1);
                                }
                                else
                                {
                                    points[2].x = points[indexNoPoint].x;
                                    points[2].y = points[indexNoPoint].y;
                                }
                                triangle->point[0].x = points[0].x;
                                triangle->point[0].y = points[0].y;
                                triangle->point[0].z += z;
                                triangle->point[1].x = points[1].x;
                                triangle->point[1].y = points[1].y;
                                triangle->point[1].z += z;
                                triangle->point[2].x = points[2].x;
                                triangle->point[2].y = points[2].y;
                                triangle->point[2].z += z;
                            }
                            break;
                        }
                        lua_pop(lua, 1);
                    }
                    if (lineMesh)
                    {
                        std::vector<VEC3> vertex(4);
                        vertex[0].x = triangle->point[0].x;
                        vertex[0].y = triangle->point[0].y;
                        vertex[0].z = triangle->point[0].z;

                        vertex[1].x = triangle->point[1].x;
                        vertex[1].y = triangle->point[1].y;
                        vertex[1].z = triangle->point[1].z;

                        vertex[2].x = triangle->point[2].x;
                        vertex[2].y = triangle->point[2].y;
                        vertex[2].z = triangle->point[2].z;
                        
                        vertex[3].x = triangle->point[0].x;
                        vertex[3].y = triangle->point[0].y;
                        vertex[3].z = triangle->point[0].z;
                        lineMesh->add(std::move(vertex));
                    }
                }
                else if (strcmp(myType, "circle") == 0 || strcmp(myType, "ellipse") == 0)//circle and ellipse from tile initially
                {
                    float width = 0;
                    float height = 0;
                    float ray = 0.0f;
                    lua_getfield(lua,indexTable,"width");
                    if(lua_isnumber(lua,indexSubTable))
                        width = lua_tonumber(lua,indexSubTable);
                    lua_pop(lua, 1);

                    lua_getfield(lua,indexTable,"height");
                    if(lua_isnumber(lua,indexSubTable))
                        height = lua_tonumber(lua,indexSubTable);
                    lua_pop(lua, 1);

                    lua_getfield(lua,indexTable,"ray");
                    if(lua_isnumber(lua,indexSubTable))
                        ray = lua_tonumber(lua,indexSubTable);
                    lua_pop(lua, 1);

                    auto  sphere = new SPHERE();
                    if(ray > 0.0f)
                        sphere->ray = ray;
                    else
                        sphere->ray = (width > height ? width : height) * 0.5f;
                    const VEC2 _p(getPositionFromTableLuaToLine(lua,indexTable));
                    VEC3 pos(_p.x,_p.y,0);
                    

                    lua_getfield(lua,indexTable,"center");
                    if(lua_istable(lua,indexSubTable))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &pos.x);
                        getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &pos.y);
                        getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &pos.z);
                    }
                    lua_pop(lua, 1);

                    sphere->absCenter[0] = pos.x;
                    sphere->absCenter[1] = pos.y;

                    
                    infoPhysics->lsSphere.push_back(sphere);
                    if (lineMesh)
                    {
                        VEC2 halfDim(ray > 0.0f ? ray * 2 : width,ray > 0.0f ? ray * 2: height);
                        halfDim.x *= 0.5f;
                        halfDim.y *= 0.5f;
                        std::vector<VEC3> circleLine(361);
                        if (singleObj)
                        {
                            for (unsigned int i = 0; i < 361; i++)
                            {
                                circleLine[i].x = sinf(util::degreeToRadian(static_cast<float>(i))) * halfDim.x ;
                                circleLine[i].y = cosf(util::degreeToRadian(static_cast<float>(i))) * halfDim.y ;
                            }
                            VEC3 &position = lineMesh->getPosition();
                            position.x = pos.x;
                            position.y = pos.y;
                        }
                        else
                        {
                            for (unsigned int i = 0; i < 361; i++)
                            {
                                circleLine[i].x = sinf(util::degreeToRadian(static_cast<float>(i))) * halfDim.x + pos.x;
                                circleLine[i].y = cosf(util::degreeToRadian(static_cast<float>(i))) * halfDim.y + pos.y;
                            }
                        }
                        
                        lineMesh->add(std::move(circleLine));
                    }
                }
                else if(strcmp(myType,"sphere") == 0)
                {
                    auto  sphere = new SPHERE();
                    infoPhysics->lsSphere.push_back(sphere);
                    lua_getfield(lua,indexTable,"center");
                    if(lua_istable(lua,indexSubTable))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &sphere->absCenter[0]);
                        getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &sphere->absCenter[1]);
                        getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &sphere->absCenter[2]);
                        lua_pop(lua, 1);
                    }
                    else
                    {
                        lua_pop(lua, 1);
                        getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &sphere->absCenter[0]);
                        getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &sphere->absCenter[1]);
                        getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &sphere->absCenter[2]);
                    }
                    
                    getFieldPrimaryFromTable(lua, indexTable, "ray", LUA_TNUMBER, &sphere->ray);
                    if(sphere->ray <= 0.0f)
                        return errorLuaPushFalse(lua,"error: ray must be > 0.0");
                    if (lineMesh)
                    {
                        std::vector<VEC3> circleLine(361);
                        if (singleObj)
                        {
                            for (unsigned int i = 0; i < 361; i++)
                            {
                                circleLine[i].x = sinf(util::degreeToRadian(static_cast<float>(i))) * sphere->ray ;
                                circleLine[i].y = cosf(util::degreeToRadian(static_cast<float>(i))) * sphere->ray ;
                            }
                            VEC3 &position = lineMesh->getPosition();
                            position.x = sphere->absCenter[0];
                            position.y = sphere->absCenter[1];
                            position.z = sphere->absCenter[2];
                        }
                        else
                        {
                            for (unsigned int i = 0; i < 361; i++)
                            {
                                circleLine[i].x = sinf(util::degreeToRadian(static_cast<float>(i))) * sphere->ray + sphere->absCenter[0];
                                circleLine[i].y = cosf(util::degreeToRadian(static_cast<float>(i))) * sphere->ray + sphere->absCenter[1];
                            }
                        }
                        lineMesh->add(std::move(circleLine));
                    }
                }
                else if(strcmp(myType,"polyline") == 0 || strcmp(myType,"polygon") == 0 || strcmp(myType,"triangleList") == 0)//from tile
                {
                    lua_getfield(lua,indexTable,"points");
                    if (lua_istable(lua, indexSubTable))
                    {
                        const int len = lua_rawlen(lua,indexSubTable);
                        for (int j = 1; j <= len; j+=3)
                        {
                            auto* triangle = new TRIANGLE();
                            int indexNoPoint = 0;
                            VEC2 points[3];
                            lua_rawgeti(lua,indexSubTable,j);
                            if (lua_istable(lua, iindexNextSubTable))
                            {
                                getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[0].x);
                                getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[0].y);
                            }
                            lua_pop(lua,1);

                            if((j+1) <= len)
                            {
                                lua_rawgeti(lua,indexSubTable,j+1);
                                if (lua_istable(lua, iindexNextSubTable))
                                {
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[1].x);
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[1].y);
                                }
                                lua_pop(lua,1);
                            }
                            else
                            {
                                points[1].x = points[indexNoPoint].x;
                                points[1].y = points[indexNoPoint].y;
                                indexNoPoint = 1;
                            }

                            if((j+2) <= len)
                            {
                                lua_rawgeti(lua,indexSubTable,j+2);
                                if (lua_istable(lua, iindexNextSubTable))
                                {
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "x", LUA_TNUMBER, &points[2].x);
                                    getFieldPrimaryFromTable(lua, iindexNextSubTable, "y", LUA_TNUMBER, &points[2].y);
                                }
                                lua_pop(lua,1);
                            }
                            else
                            {
                                points[2].x = points[indexNoPoint].x;
                                points[2].y = points[indexNoPoint].y;
                            }

                            triangle->point[0].x = points[0].x;
                            triangle->point[0].y = points[0].y;
                            triangle->point[1].x = points[1].x;
                            triangle->point[1].y = points[1].y;
                            triangle->point[2].x = points[2].x;
                            triangle->point[2].y = points[2].y;

                            infoPhysics->lsTriangle.push_back(triangle);

                            if (lineMesh)
                            {
                                std::vector<VEC3> vertex(4);
                                const VEC2 pos = getPositionFromTableLuaToLine(lua,indexTable);
                                if (singleObj)
                                {
                                    vertex[0].x = triangle->point[0].x;
                                    vertex[0].y = triangle->point[0].y;
                                    vertex[1].x = triangle->point[1].x;
                                    vertex[1].y = triangle->point[1].y;
                                    vertex[2].x = triangle->point[2].x;
                                    vertex[2].y = triangle->point[2].y;
                                    vertex[3].x = triangle->point[0].x;
                                    vertex[3].y = triangle->point[0].y;
                                    VEC3 &position = lineMesh->getPosition();
                                    position.x = pos.x;
                                    position.y = pos.y;
                                }
                                else
                                {
                                    vertex[0].x = triangle->point[0].x + pos.x;
                                    vertex[0].y = triangle->point[0].y + pos.y;
                                    vertex[1].x = triangle->point[1].x + pos.x;
                                    vertex[1].y = triangle->point[1].y + pos.y;
                                    vertex[2].x = triangle->point[2].x + pos.x;
                                    vertex[2].y = triangle->point[2].y + pos.y;
                                    vertex[3].x = triangle->point[0].x + pos.x;
                                    vertex[3].y = triangle->point[0].y + pos.y;
                                }
                                lineMesh->add(std::move(vertex));
                            }
                        }
                    }
                    lua_pop(lua,1);
                }
                else if (strcmp(myType, "convex_polyhedron") == 0)
                {
                    lua_getfield(lua, indexTable, "points");
                    if (!lua_istable(lua, indexSubTable))
                        return lua_error_debug(lua, "convex_polyhedron requires points={{x=...,y=...,z=...},...}");

                    const size_t count = lua_rawlen(lua, indexSubTable);
                    if (count < 4 || count > 4096)
                        return lua_error_debug(lua, "convex_polyhedron requires 4 to 4096 vertices");

                    float xPos = 0;
                    float yPos = 0;
                    float zPos = 0;
                    getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &xPos);
                    getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &yPos);
                    getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &zPos);
                    lua_getfield(lua, indexTable, "center");
                    if (lua_istable(lua, indexSubTable + 1))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable + 1, "x", LUA_TNUMBER, &xPos);
                        getFieldPrimaryFromTable(lua, indexSubTable + 1, "y", LUA_TNUMBER, &yPos);
                        getFieldPrimaryFromTable(lua, indexSubTable + 1, "z", LUA_TNUMBER, &zPos);
                    }
                    lua_pop(lua, 1);

                    auto polyhedron = new CONVEX_POLYHEDRON();
                    polyhedron->points.resize(count);
                    for (size_t j = 0; j < count; ++j)
                    {
                        lua_rawgeti(lua, indexSubTable, static_cast<lua_Integer>(j + 1));
                        if (!lua_istable(lua, indexSubTable + 1))
                        {
                            delete polyhedron;
                            lua_pop(lua, 2);
                            return lua_error_debug(lua, "convex_polyhedron point must be a table");
                        }
                        getFieldPrimaryFromTable(lua, indexSubTable + 1, "x", LUA_TNUMBER, &polyhedron->points[j].x);
                        getFieldPrimaryFromTable(lua, indexSubTable + 1, "y", LUA_TNUMBER, &polyhedron->points[j].y);
                        getFieldPrimaryFromTable(lua, indexSubTable + 1, "z", LUA_TNUMBER, &polyhedron->points[j].z);
                        polyhedron->points[j].x += xPos;
                        polyhedron->points[j].y += yPos;
                        polyhedron->points[j].z += zPos;
                        lua_pop(lua, 1);
                    }
                    lua_pop(lua, 1);
                    infoPhysics->lsConvexPolyhedron.push_back(polyhedron);

                    if (lineMesh)
                    {
                        std::vector<VEC3> outline;
                        outline.reserve(count + 1);
                        for (const auto &point : polyhedron->points)
                            outline.push_back(point);
                        outline.push_back(polyhedron->points.front());
                        lineMesh->add(std::move(outline));
                    }
                }
                else if(strcmp(myType,"convex_polyhedron_8") == 0 || strcmp(myType,"complex") == 0)
                {
                    auto  polyhedron = new CONVEX_POLYHEDRON_8();
                    infoPhysics->lsCubeComplex.push_back(polyhedron);
                    float xPos = 0;
                    float yPos = 0;
                    float zPos = 0;
                    getFieldPrimaryFromTable(lua, indexTable, "x", LUA_TNUMBER, &xPos);
                    getFieldPrimaryFromTable(lua, indexTable, "y", LUA_TNUMBER, &yPos);
                    getFieldPrimaryFromTable(lua, indexTable, "z", LUA_TNUMBER, &zPos);

                    lua_getfield(lua,indexTable,"center");
                    if(lua_istable(lua,indexSubTable))
                    {
                        getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &xPos);
                        getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &yPos);
                        getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &zPos);
                    }
                    lua_pop(lua, 1);

                    for(int j=0; j< 8; ++j)
                    {
                        const char l = 'a' + static_cast<char>(j);
                        const char letter[2] = {l, 0};
                        lua_getfield(lua,indexTable,letter);
                        if(lua_istable(lua,indexSubTable))
                        {
                            getFieldPrimaryFromTable(lua, indexSubTable, "x", LUA_TNUMBER, &polyhedron->p[j].x);
                            getFieldPrimaryFromTable(lua, indexSubTable, "y", LUA_TNUMBER, &polyhedron->p[j].y);
                            getFieldPrimaryFromTable(lua, indexSubTable, "z", LUA_TNUMBER, &polyhedron->p[j].z);
                            polyhedron->p[j].x += xPos;
                            polyhedron->p[j].y += yPos;
                            polyhedron->p[j].z += zPos;
                        }
                        lua_pop(lua, 1);
                    }
                    if (lineMesh)
                    {
                        std::vector<VEC3> box(16);
                        box[1 -1]  = polyhedron->a; // --a 1
                        box[2 -1]  = polyhedron->b; // --b 2
                        box[3 -1]  = polyhedron->a; // --c 3
                        box[4 -1]  = polyhedron->d; // --d 4
                        box[5 -1]  = polyhedron->a; // --a 1
                        box[6 -1]  = polyhedron->e; // --e 5
                        box[7 -1]  = polyhedron->f; // --f 6
                        box[8 -1]  = polyhedron->b; // --b 2
                        box[9 -1]  = polyhedron->f; // --f 6
                        box[10-1]  = polyhedron->g; // --g 7
                        box[11-1]  = polyhedron->h; // --h 8
                        box[12-1]  = polyhedron->d; // --d 4
                        box[13-1]  = polyhedron->c; // --c 3
                        box[14-1]  = polyhedron->g; // --g 7
                        box[15-1]  = polyhedron->h; // --h 8
                        box[16-1]  = polyhedron->e; // --e 5
                        lineMesh->add(std::move(box));
                    }
                }
                else
                {
                    //printStack(lua,__FILE__,__LINE__);
                    return lua_error_debug(lua, "%s\n%s",informationSetPhysics,myType);
                }
            }
            else
            {
                //printStack(lua,__FILE__,__LINE__);
                return lua_error_debug(lua,informationSetPhysics);
            }
        }
        else
        {
            return setPhysicsFromRenderizable(lua, infoPhysics, indexTable, lineMesh);
        }
        return 0;
    }

    int onSetPhysicsFromTableLuaToLineMesh(lua_State *lua, PHYSICS_COLLIDERS *physicsOut, LINE_MESH *lineMesh)
    {
        const int top        = lua_gettop(lua);
        const int type       = top > 1 ? lua_type(lua, 2) : LUA_TNIL;
        const int indexTable = top;
        if (type != LUA_TTABLE)
            return lua_error_debug(lua, informationSetPhysics);

        PhysicsTableStaging staged;
        const std::size_t lenTable = lua_rawlen(lua, 2);
        if (lenTable == 0)
        {
            lua_getfield(lua, indexTable, "type");
            const bool singleShape = lua_type(lua, -1) == LUA_TSTRING;
            lua_pop(lua, 1);
            if (singleShape)
            {
                const int result = setPhysicsFromTablePureLua(lua, &staged, indexTable, lineMesh, true);
                if (result != 0) return result;
            }
        }
        else
        {
            for (std::size_t i = 0; i < lenTable; ++i)
            {
                lua_rawgeti(lua, indexTable, static_cast<lua_Integer>(i + 1));
                const int result = setPhysicsFromTablePureLua(lua, &staged, top + 1, lineMesh, false);
                lua_pop(lua, 1);
                if (result != 0) return result;
            }
        }
        if (!staged.copyTo(*physicsOut))
            return lua_error_debug(lua, "invalid physics collider data");
        return 0;
    }

    int onSetPhysicsFromTableLua(lua_State *lua, const int indexTable, PHYSICS_COLLIDERS *physicsOut)
    {
        const int       type     = lua_type(lua, indexTable);
        const int       top      = lua_gettop(lua);
        if (type != LUA_TTABLE)
            return lua_error_debug(lua, informationSetPhysics);

        PhysicsTableStaging staged;
        const std::size_t lenTable = lua_rawlen(lua, indexTable);
        if (lenTable == 0)
        {
            lua_getfield(lua, indexTable, "type");
            const bool singleShape = lua_type(lua, -1) == LUA_TSTRING;
            lua_pop(lua, 1);
            if (singleShape)
            {
                const int result = setPhysicsFromTablePureLua(lua, &staged, indexTable, nullptr, true);
                if (result != 0) return result;
            }
        }
        else
        {
            for (std::size_t i = 0; i < lenTable; ++i)
            {
                lua_rawgeti(lua, indexTable, static_cast<lua_Integer>(i + 1));
                const int result = setPhysicsFromTablePureLua(lua, &staged, top + 1, nullptr, false);
                lua_pop(lua, 1);
                if (result != 0) return result;
            }
        }
        if (!staged.copyTo(*physicsOut))
            return lua_error_debug(lua, "invalid physics collider data");
        return 0;
    }

    // ---------------------------------------------------------------------------
    // Plugin infrastructure helpers
    // ---------------------------------------------------------------------------

    lua_State *getMainLuaState(lua_State *lua) noexcept
    {
        if (!lua)
            return nullptr;

        lua_rawgeti(lua, LUA_REGISTRYINDEX, LUA_RIDX_MAINTHREAD);
        lua_State *mainLua = lua_tothread(lua, -1);
        lua_pop(lua, 1);
        return mainLua ? mainLua : lua;
    }

    void plugin_stamp_userdata(lua_State *lua, int *plugin_id)
    {
        // Userdata must be at the top of the stack.
        luaL_getmetatable(lua, "_usertype_plugin");
        if (lua_type(lua, -1) == LUA_TTABLE)
        {
            lua_rawgeti(lua, -1, 1);
            *plugin_id = lua_tointeger(lua, -1);
            lua_pop(lua, 1); // pop integer; leave metatable, then setmetatable pops it
        }
        else
        {
            lua_pop(lua, 1);
            lua_create_metatable_identifier(lua, "_usertype_plugin", *plugin_id);
        }
        lua_setmetatable(lua, -2);
    }

    void plugin_doSubscribe(lua_State *lua, int index_plugin, const char *plugin_name)
    {
        bool         bRegistered                = false;
        unsigned int index_plugin_subscription  = 0xffffffff;

        lua_getglobal(lua, "mbm");
        if (lua_type(lua, -1) == LUA_TTABLE)
        {
            lua_getfield(lua, -1, "doSubscribe");
            if (lua_isfunction(lua, -1))
            {
                lua_pushvalue(lua, index_plugin);
                constexpr int nargs    = 1;
                constexpr int nresults = 1;
                if (lua_pcall(lua, nargs, nresults, 0) == LUA_OK)
                {
                    if (lua_type(lua, -1) == LUA_TNUMBER)
                    {
                        index_plugin_subscription = static_cast<unsigned int>(lua_tointeger(lua, -1));
                        if (index_plugin_subscription != 0xffffffff)
                            bRegistered = true;
                    }
                }
            }
        }

        if (bRegistered)
        {
            const int total_in_stack = lua_gettop(lua);
            if (total_in_stack > index_plugin)
                lua_pop(lua, total_in_stack - index_plugin);
        }
        else
        {
            lua_settop(lua, 0);
            luaL_error(lua,
                "%s plugin: could not subscribe to mbm.doSubscribe().\n"
                "Ensure the plugin is loaded from within a running mini-mbm scene.\n"
                "subscription index [%u]",
                plugin_name, index_plugin_subscription);
        }
    }

    void plugin_register_factory(lua_State *lua, const char *global_name, const char *metatable_name, const luaL_Reg *factory_methods)
    {
        luaL_newmetatable(lua, metatable_name);
        luaL_setfuncs(lua, factory_methods, 0);
        lua_setglobal(lua, global_name);
        lua_settop(lua, 0);
    }

    void *plugin_check_userdata(lua_State *lua, int rawi, int indexTable, int plugin_id, const char *type_name)
    {
        const int typeObj = lua_type(lua, indexTable);
        if (typeObj != LUA_TTABLE)
        {
            if (typeObj == LUA_TNONE)
                lua_error_debug(lua, "expected: [%s]. got [nil]", type_name);
            else
                lua_error_debug(lua, "expected: [%s]. got [%s]", type_name, lua_typename(lua, typeObj));
            return nullptr; // unreachable — lua_error_debug calls luaL_error
        }
        lua_rawgeti(lua, indexTable, rawi);
        void *p = lua_touserdata(lua, -1);
        if (p != nullptr)
        {
            if (lua_getmetatable(lua, -1))
            {
                lua_rawgeti(lua, -1, 1);
                const int id = lua_tointeger(lua, -1);
                lua_pop(lua, 3); // integer + metatable + userdata
                if (id == plugin_id)
                    return p;
            }
            else
            {
                lua_pop(lua, 1); // userdata
            }
        }
        else
        {
            lua_pop(lua, 1); // nil/userdata
        }
        lua_error_debug(lua, "expected: [%s]. userdata type mismatch (plugin_id %d != %d)", type_name, plugin_id, plugin_id);
        return nullptr; // unreachable
    }


}
