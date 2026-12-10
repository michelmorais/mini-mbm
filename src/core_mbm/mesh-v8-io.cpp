#include "mesh-v8-io.h"
#include "mesh-io-primitives.h"

using namespace util::le_io;

namespace util
{
    bool readDetailMeshV8(util::MEM_CURSOR_V11 &fp, util::DETAIL_MESH &out)
    {
        int32_t type = 0;
        int32_t totalBounding = 0;
        if (!readI32LE(fp, type) || !readI32LE(fp, totalBounding))
            return false;
        out.type = type;
        out.totalBounding = totalBounding;
        return true;
    }

    bool readVec2V8(util::MEM_CURSOR_V11 &fp, mbm::VEC2 &out)
    {
        return readF32LE(fp, out.x) && readF32LE(fp, out.y);
    }

    bool readVec3V8(util::MEM_CURSOR_V11 &fp, mbm::VEC3 &out)
    {
        return readF32LE(fp, out.x) && readF32LE(fp, out.y) && readF32LE(fp, out.z);
    }

    bool readVec3ArrayV8(util::MEM_CURSOR_V11 &fp, mbm::VEC3 *out, const uint32_t count)
    {
        for (uint32_t i = 0; i < count; ++i)
            if (!readVec3V8(fp, out[i]))
                return false;
        return true;
    }

    bool readCubeV8(util::MEM_CURSOR_V11 &fp, mbm::CUBE &out)
    {
        return readVec3V8(fp, out.halfDim) && readVec3V8(fp, out.absCenter);
    }

    bool readSphereV8(util::MEM_CURSOR_V11 &fp, mbm::SPHERE &out)
    {
        return readF32LE(fp, out.ray) &&
               readF32LE(fp, out.absCenter[0]) &&
               readF32LE(fp, out.absCenter[1]) &&
               readF32LE(fp, out.absCenter[2]);
    }

    bool readCubeComplexV8(util::MEM_CURSOR_V11 &fp, mbm::CONVEX_POLYHEDRON_8 &out)
    {
        for (int i = 0; i < 8; ++i)
            if (!readF32LE(fp, out.p[i].x) || !readF32LE(fp, out.p[i].y) || !readF32LE(fp, out.p[i].z))
                return false;
        return true;
    }

    bool readConvexPolyhedronV8(util::MEM_CURSOR_V11 &fp, mbm::CONVEX_POLYHEDRON &out)
    {
        uint32_t count = 0;
        if (!readU32LE(fp, count) || count < 4 || count > 4096)
            return false;
        out.points.clear();
        out.points.resize(count);
        for (auto &point : out.points)
            if (!readVec3V8(fp, point))
                return false;
        return true;
    }

    bool readTriangleV8(util::MEM_CURSOR_V11 &fp, mbm::TRIANGLE &out)
    {
        return readVec3ArrayV8(fp, out.point, 3) && readVec2V8(fp, out.position);
    }

    bool readTriangleLegacyNoPosV8(util::MEM_CURSOR_V11 &fp, mbm::TRIANGLE &out)
    {
        out.position.x = 0.0f;
        out.position.y = 0.0f;
        return readVec3ArrayV8(fp, out.point, 3);
    }
}
