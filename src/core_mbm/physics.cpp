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

#include <physics.h>
#include <algorithm>
#include <cfloat>
#include <cmath>
#include <utility>
#include <vector>

namespace mbm
{
    namespace
    {
        constexpr uint32_t MAX_COLLIDER_POINTS = 4096u;

        bool isFinite(const VEC3 &value) noexcept
        {
            return std::isfinite(value.x) && std::isfinite(value.y) && std::isfinite(value.z);
        }

        bool isFinite(const VEC2 &value) noexcept
        {
            return std::isfinite(value.x) && std::isfinite(value.y);
        }
    }

    PHYSICS::PHYSICS(const int _idScene) noexcept :
        enablePhysics(true),
        userData(nullptr),
        userData3d(nullptr),
        idScene(_idScene)
    {
    }

    PHYSICS::~PHYSICS() noexcept = default;

    struct PHYSICS_COLLIDERS::Impl
    {
        struct Entry
        {
            PHYSICS_COLLIDER_INFO info;
            std::vector<VEC3> points;
        };

        std::vector<Entry> entries;
    };

    PHYSICS_COLLIDERS::PHYSICS_COLLIDERS() : impl(std::make_unique<Impl>())
    {
    }

    PHYSICS_COLLIDERS::PHYSICS_COLLIDERS(const PHYSICS_COLLIDERS &other) :
        impl(std::make_unique<Impl>(other.impl ? *other.impl : Impl{}))
    {
    }

    PHYSICS_COLLIDERS::PHYSICS_COLLIDERS(PHYSICS_COLLIDERS &&other) noexcept = default;

    PHYSICS_COLLIDERS &PHYSICS_COLLIDERS::operator=(const PHYSICS_COLLIDERS &other)
    {
        if (this == &other)
            return *this;
        if (!impl)
            impl = std::make_unique<Impl>();
        *impl = other.impl ? *other.impl : Impl{};
        return *this;
    }

    PHYSICS_COLLIDERS &PHYSICS_COLLIDERS::operator=(PHYSICS_COLLIDERS &&other) noexcept = default;

    PHYSICS_COLLIDERS::~PHYSICS_COLLIDERS() noexcept = default;

    uint32_t PHYSICS_COLLIDERS::getTotal() const noexcept
    {
        return impl ? static_cast<uint32_t>(impl->entries.size()) : 0u;
    }

    bool PHYSICS_COLLIDERS::getInfo(const uint32_t index, PHYSICS_COLLIDER_INFO &out) const noexcept
    {
        if (!impl || index >= impl->entries.size())
            return false;
        out = impl->entries[index].info;
        return true;
    }

    bool PHYSICS_COLLIDERS::getPoint(const uint32_t index, const uint32_t pointIndex, VEC3 &out) const noexcept
    {
        if (!impl || index >= impl->entries.size())
            return false;
        const auto &points = impl->entries[index].points;
        if (pointIndex >= points.size())
            return false;
        out = points[pointIndex];
        return true;
    }

    bool PHYSICS_COLLIDERS::addCube(const CUBE &cube)
    {
        if (!isFinite(cube.absCenter) || !isFinite(cube.halfDim))
            return false;
        if (!impl)
            impl = std::make_unique<Impl>();
        Impl::Entry entry;
        entry.info.type = PHYSICS_COLLIDER_CUBE;
        entry.info.center = cube.absCenter;
        entry.info.halfDimensions = cube.halfDim;
        impl->entries.push_back(std::move(entry));
        return true;
    }

    bool PHYSICS_COLLIDERS::addSphere(const SPHERE &sphere)
    {
        const VEC3 center(sphere.absCenter[0], sphere.absCenter[1], sphere.absCenter[2]);
        if (!isFinite(center) || !std::isfinite(sphere.ray))
            return false;
        if (!impl)
            impl = std::make_unique<Impl>();
        Impl::Entry entry;
        entry.info.type = PHYSICS_COLLIDER_SPHERE;
        entry.info.center = center;
        entry.info.radius = sphere.ray;
        impl->entries.push_back(std::move(entry));
        return true;
    }

    bool PHYSICS_COLLIDERS::addConvexPolyhedron8(const CONVEX_POLYHEDRON_8 &polyhedron)
    {
        if (!impl)
            impl = std::make_unique<Impl>();
        Impl::Entry entry;
        entry.info.type = PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8;
        entry.info.pointCount = 8;
        entry.points.reserve(8);
        for (uint32_t index = 0; index < 8; ++index)
        {
            const VEC3 point(polyhedron.p[index].x, polyhedron.p[index].y, polyhedron.p[index].z);
            if (!isFinite(point))
                return false;
            entry.points.push_back(point);
        }
        impl->entries.push_back(std::move(entry));
        return true;
    }

    bool PHYSICS_COLLIDERS::addConvexPolyhedron(const VEC3 *points, const uint32_t pointCount)
    {
        if (points == nullptr || pointCount < 4 || pointCount > MAX_COLLIDER_POINTS)
            return false;
        if (!impl)
            impl = std::make_unique<Impl>();
        Impl::Entry entry;
        entry.info.type = PHYSICS_COLLIDER_CONVEX_POLYHEDRON;
        entry.info.pointCount = pointCount;
        entry.points.reserve(pointCount);
        for (uint32_t index = 0; index < pointCount; ++index)
        {
            if (!isFinite(points[index]))
                return false;
            entry.points.push_back(points[index]);
        }
        impl->entries.push_back(std::move(entry));
        return true;
    }

    bool PHYSICS_COLLIDERS::addTriangle(const TRIANGLE &triangle)
    {
        if (!isFinite(triangle.position))
            return false;
        if (!impl)
            impl = std::make_unique<Impl>();
        Impl::Entry entry;
        entry.info.type = PHYSICS_COLLIDER_TRIANGLE;
        entry.info.position = triangle.position;
        entry.info.pointCount = 3;
        entry.points.reserve(3);
        for (const VEC3 &point : triangle.point)
        {
            if (!isFinite(point))
                return false;
            entry.points.push_back(point);
        }
        impl->entries.push_back(std::move(entry));
        return true;
    }

    void PHYSICS_COLLIDERS::clear() noexcept
    {
        if (impl)
            impl->entries.clear();
    }

    bool PHYSICS_COLLIDERS::scale(const float factor)
    {
        if (!std::isfinite(factor))
            return false;
        PHYSICS_COLLIDERS candidate(*this);
        for (auto &entry : candidate.impl->entries)
        {
            auto &info = entry.info;
            info.center.x *= factor;
            info.center.y *= factor;
            info.center.z *= factor;
            info.halfDimensions.x *= factor;
            info.halfDimensions.y *= factor;
            info.halfDimensions.z *= factor;
            info.radius *= factor;
            info.position.x *= factor;
            info.position.y *= factor;
            for (VEC3 &point : entry.points)
            {
                point.x *= factor;
                point.y *= factor;
                point.z *= factor;
            }
            if (!isFinite(info.center) || !isFinite(info.halfDimensions) ||
                !std::isfinite(info.radius) || !isFinite(info.position))
                return false;
            for (const VEC3 &point : entry.points)
                if (!isFinite(point))
                    return false;
        }
        *this = std::move(candidate);
        return true;
    }

    bool PHYSICS_COLLIDERS::getBounds(float *width, float *height) const noexcept
    {
        if (!width || !height)
            return false;
        *width = 0.0f;
        *height = 0.0f;
        VEC2 minimum, maximum;
        if (!getBoundsMinMax(minimum, maximum))
            return false;
        *width = maximum.x - minimum.x;
        *height = maximum.y - minimum.y;
        return true;
    }

    bool PHYSICS_COLLIDERS::getBounds(float *width, float *height, float *depth) const noexcept
    {
        if (!width || !height || !depth)
            return false;
        *width = 0.0f;
        *height = 0.0f;
        *depth = 0.0f;
        VEC3 minimum, maximum;
        if (!getBoundsMinMax(minimum, maximum))
            return false;
        *width = maximum.x - minimum.x;
        *height = maximum.y - minimum.y;
        *depth = maximum.z - minimum.z;
        return true;
    }

    bool PHYSICS_COLLIDERS::getBoundsMinMax(VEC2 &minimum, VEC2 &maximum) const noexcept
    {
        minimum = VEC2(FLT_MAX, FLT_MAX);
        maximum = VEC2(-FLT_MAX, -FLT_MAX);
        if (!impl)
            return false;
        bool found = false;
        for (const auto &entry : impl->entries)
        {
            const auto &info = entry.info;
            switch (info.type)
            {
                case PHYSICS_COLLIDER_CUBE:
                {
                    minimum.x = std::min(minimum.x, info.center.x - info.halfDimensions.x);
                    minimum.y = std::min(minimum.y, info.center.y - info.halfDimensions.y);
                    maximum.x = std::max(maximum.x, info.center.x + info.halfDimensions.x);
                    maximum.y = std::max(maximum.y, info.center.y + info.halfDimensions.y);
                    found = true;
                    break;
                }
                case PHYSICS_COLLIDER_SPHERE:
                {
                    minimum.x = std::min(minimum.x, info.center.x - info.radius);
                    minimum.y = std::min(minimum.y, info.center.y - info.radius);
                    maximum.x = std::max(maximum.x, info.center.x + info.radius);
                    maximum.y = std::max(maximum.y, info.center.y + info.radius);
                    found = true;
                    break;
                }
                case PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8:
                case PHYSICS_COLLIDER_CONVEX_POLYHEDRON:
                case PHYSICS_COLLIDER_TRIANGLE:
                {
                    for (const VEC3 &point : entry.points)
                    {
                        minimum.x = std::min(minimum.x, point.x);
                        minimum.y = std::min(minimum.y, point.y);
                        maximum.x = std::max(maximum.x, point.x);
                        maximum.y = std::max(maximum.y, point.y);
                        found = true;
                    }
                    break;
                }
            }
        }
        return found;
    }

    bool PHYSICS_COLLIDERS::getBoundsMinMax(VEC3 &minimum, VEC3 &maximum) const noexcept
    {
        minimum = VEC3(FLT_MAX, FLT_MAX, FLT_MAX);
        maximum = VEC3(-FLT_MAX, -FLT_MAX, -FLT_MAX);
        if (!impl)
            return false;
        bool found = false;
        for (const auto &entry : impl->entries)
        {
            const auto &info = entry.info;
            switch (info.type)
            {
                case PHYSICS_COLLIDER_CUBE:
                {
                    minimum.x = std::min(minimum.x, info.center.x - info.halfDimensions.x);
                    minimum.y = std::min(minimum.y, info.center.y - info.halfDimensions.y);
                    minimum.z = std::min(minimum.z, info.center.z - info.halfDimensions.z);
                    maximum.x = std::max(maximum.x, info.center.x + info.halfDimensions.x);
                    maximum.y = std::max(maximum.y, info.center.y + info.halfDimensions.y);
                    maximum.z = std::max(maximum.z, info.center.z + info.halfDimensions.z);
                    found = true;
                    break;
                }
                case PHYSICS_COLLIDER_SPHERE:
                {
                    minimum.x = std::min(minimum.x, info.center.x - info.radius);
                    minimum.y = std::min(minimum.y, info.center.y - info.radius);
                    minimum.z = std::min(minimum.z, info.center.z - info.radius);
                    maximum.x = std::max(maximum.x, info.center.x + info.radius);
                    maximum.y = std::max(maximum.y, info.center.y + info.radius);
                    maximum.z = std::max(maximum.z, info.center.z + info.radius);
                    found = true;
                    break;
                }
                case PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8:
                case PHYSICS_COLLIDER_CONVEX_POLYHEDRON:
                case PHYSICS_COLLIDER_TRIANGLE:
                {
                    for (const VEC3 &point : entry.points)
                    {
                        minimum.x = std::min(minimum.x, point.x);
                        minimum.y = std::min(minimum.y, point.y);
                        minimum.z = std::min(minimum.z, point.z);
                        maximum.x = std::max(maximum.x, point.x);
                        maximum.y = std::max(maximum.y, point.y);
                        maximum.z = std::max(maximum.z, point.z);
                        found = true;
                    }
                    break;
                }
            }
        }
        return found;
    }
}
