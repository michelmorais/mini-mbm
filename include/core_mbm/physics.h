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

#ifndef PHYSICS_CLASS_H
#define PHYSICS_CLASS_H

#include "core-exports.h"
#include "shapes.h"
#include <memory>

namespace mbm
{

    class RENDERIZABLE;
    struct INFO_BOUND_FONT;
    struct USER_DATA_PHYSICS_2D;
    struct USER_DATA_PHYSICS_3D;

    class PHYSICS
    {
        friend class CORE_MANAGER;
      public:
        bool  enablePhysics;
        USER_DATA_PHYSICS_2D * userData;
        USER_DATA_PHYSICS_3D * userData3d;
        API_IMPL PHYSICS(const int idScene)noexcept;
        API_IMPL virtual ~PHYSICS() noexcept;
        API_IMPL virtual void removeObject(RENDERIZABLE *ptr)               = 0;
        API_IMPL virtual void removeObjectByIdSceneScene(const int idScene) = 0;
      protected:
        virtual void update(const float fps,const float delta) = 0;
        int idScene;
    };

    enum PHYSICS_COLLIDER_SHAPE : uint8_t
    {
        PHYSICS_COLLIDER_CUBE = 1,
        PHYSICS_COLLIDER_SPHERE = 2,
        PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8 = 3,
        PHYSICS_COLLIDER_CONVEX_POLYHEDRON = 4,
        PHYSICS_COLLIDER_TRIANGLE = 5,
    };

    // Value returned by the collider set's indexed read API. Variable-length point data is read
    // separately, so engine-owned STL containers never cross the public API boundary.
    struct PHYSICS_COLLIDER_INFO
    {
        PHYSICS_COLLIDER_SHAPE type = PHYSICS_COLLIDER_CUBE;
        VEC3 center;
        VEC3 halfDimensions;
        VEC2 position;
        float radius = 0.0f;
        uint32_t pointCount = 0;
    };

    // Backend-neutral collider definitions. The PIMPL keeps storage private; callers can build a
    // set with validated shape operations and runtime consumers only need the const indexed API.
    class PHYSICS_COLLIDERS
    {
      public:
        API_IMPL PHYSICS_COLLIDERS();
        API_IMPL PHYSICS_COLLIDERS(const PHYSICS_COLLIDERS &other);
        API_IMPL PHYSICS_COLLIDERS(PHYSICS_COLLIDERS &&other) noexcept;
        API_IMPL PHYSICS_COLLIDERS &operator=(const PHYSICS_COLLIDERS &other);
        API_IMPL PHYSICS_COLLIDERS &operator=(PHYSICS_COLLIDERS &&other) noexcept;
        API_IMPL ~PHYSICS_COLLIDERS() noexcept;

        API_IMPL uint32_t getTotal() const noexcept;
        API_IMPL bool getInfo(uint32_t index, PHYSICS_COLLIDER_INFO &out) const noexcept;
        API_IMPL bool getPoint(uint32_t index, uint32_t pointIndex, VEC3 &out) const noexcept;
        API_IMPL bool addCube(const CUBE &cube);
        API_IMPL bool addSphere(const SPHERE &sphere);
        API_IMPL bool addConvexPolyhedron8(const CONVEX_POLYHEDRON_8 &polyhedron);
        API_IMPL bool addConvexPolyhedron(const VEC3 *points, uint32_t pointCount);
        API_IMPL bool addTriangle(const TRIANGLE &triangle);
        API_IMPL bool scale(float factor);
        API_IMPL void clear() noexcept;
        API_IMPL bool getBounds(float *width, float *height) const noexcept;
        API_IMPL bool getBounds(float *width, float *height, float *depth) const noexcept;
        API_IMPL bool getBoundsMinMax(VEC2 &minimum, VEC2 &maximum) const noexcept;
        API_IMPL bool getBoundsMinMax(VEC3 &minimum, VEC3 &maximum) const noexcept;

      private:
        struct Impl;
        std::unique_ptr<Impl> impl;
    };

}

#endif
