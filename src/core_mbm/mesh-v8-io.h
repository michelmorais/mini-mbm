#ifndef MESH_V8_IO_H
#define MESH_V8_IO_H

#include <header-mesh.h>
#include <shapes.h>
#include "mesh-io-primitives.h" // util::MEM_CURSOR_V11

// Read-only primitives for converting legacy section-20 payloads during MSH v11 loading.
// No v8 writer helpers remain; new saves use SECTION_PHYSICS_COLLIDERS instead.
namespace util
{
    bool readDetailMeshV8(util::MEM_CURSOR_V11 &fp, util::DETAIL_MESH &out);
    bool readVec2V8(util::MEM_CURSOR_V11 &fp, mbm::VEC2 &out);
    bool readVec3V8(util::MEM_CURSOR_V11 &fp, mbm::VEC3 &out);
    bool readVec3ArrayV8(util::MEM_CURSOR_V11 &fp, mbm::VEC3 *out, uint32_t count);
    bool readCubeV8(util::MEM_CURSOR_V11 &fp, mbm::CUBE &out);
    bool readSphereV8(util::MEM_CURSOR_V11 &fp, mbm::SPHERE &out);
    bool readCubeComplexV8(util::MEM_CURSOR_V11 &fp, mbm::CONVEX_POLYHEDRON_8 &out);
    bool readConvexPolyhedronV8(util::MEM_CURSOR_V11 &fp, mbm::CONVEX_POLYHEDRON &out);
    bool readTriangleV8(util::MEM_CURSOR_V11 &fp, mbm::TRIANGLE &out);
    bool readTriangleLegacyNoPosV8(util::MEM_CURSOR_V11 &fp, mbm::TRIANGLE &out);
}

#endif
