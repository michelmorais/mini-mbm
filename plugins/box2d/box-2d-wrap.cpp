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

#include "box-2d-wrap.h"
#include <core_mbm/scene.h>
#include <core_mbm/device.h>
#include <core_mbm/renderizable.h>
#include <core_mbm/mesh-manager.h>
#include <render/mesh.h>
#include <render/sprite.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES
#include <render/steered_particle.h>
#include <limits>
#endif

namespace mbm
{

    namespace
    {
        struct RIG_POINT
        {
            VEC3 position;
            MATRIX matrix{};
        };

        float rigQuaternionAngleZ(const float rotationX, const float rotationY,
                                  const float rotationZ, const float rotationW) noexcept
        {
            return std::atan2(2.0f * (rotationW * rotationZ + rotationX * rotationY),
                              1.0f - 2.0f * (rotationY * rotationY + rotationZ * rotationZ));
        }

        VEC3 rigMatrixPoint(const MATRIX &matrix, const VEC3 &point) noexcept
        {
            return VEC3(
                point.x * matrix.p[0] + point.y * matrix.p[4] + point.z * matrix.p[8] + matrix.p[12],
                point.x * matrix.p[1] + point.y * matrix.p[5] + point.z * matrix.p[9] + matrix.p[13],
                point.x * matrix.p[2] + point.y * matrix.p[6] + point.z * matrix.p[10] + matrix.p[14]);
        }

        VEC3 rigMatrixVector(const MATRIX &matrix, const VEC3 &value) noexcept
        {
            return VEC3(
                value.x * matrix.p[0] + value.y * matrix.p[4] + value.z * matrix.p[8],
                value.x * matrix.p[1] + value.y * matrix.p[5] + value.z * matrix.p[9],
                value.x * matrix.p[2] + value.y * matrix.p[6] + value.z * matrix.p[10]);
        }

        VEC3 rigNormalize(const VEC3 &value) noexcept
        {
            const float length = std::sqrt(value.x * value.x + value.y * value.y + value.z * value.z);
            if (length <= 0.000001f)
                return VEC3();
            const float inverseLength = 1.0f / length;
            return VEC3(value.x * inverseLength, value.y * inverseLength, value.z * inverseLength);
        }

        VEC3 rigColliderOffset(const VEC3 &start, const VEC3 &finish,
                               const VEC3 &offset) noexcept
        {
            // Match the skeletal editor's collider frame: local Y follows the
            // endpoint segment, local X is its transverse width, and local Z is depth.
            // Applying the offset through each target bone's matrix makes two-bone
            // colliders diverge when the bones have different orientations.
            VEC3 axis = rigNormalize(VEC3(finish.x - start.x, finish.y - start.y,
                                          finish.z - start.z));
            if (axis.x * axis.x + axis.y * axis.y + axis.z * axis.z <= 0.000001f)
                axis = VEC3(0.0f, 1.0f, 0.0f);

            float dot = axis.z;
            VEC3 forward = rigNormalize(VEC3(-axis.x * dot, -axis.y * dot,
                                             1.0f - axis.z * dot));
            if (forward.x * forward.x + forward.y * forward.y + forward.z * forward.z <= 0.000001f)
            {
                dot = axis.y;
                forward = rigNormalize(VEC3(-axis.x * dot, 1.0f - axis.y * dot,
                                            -axis.z * dot));
            }
            const VEC3 right = rigNormalize(VEC3(axis.y * forward.z - axis.z * forward.y,
                                                 axis.z * forward.x - axis.x * forward.z,
                                                 axis.x * forward.y - axis.y * forward.x));
            return VEC3(right.x * offset.x + axis.x * offset.y + forward.x * offset.z,
                        right.y * offset.x + axis.y * offset.y + forward.y * offset.z,
                        right.z * offset.x + axis.z * offset.y + forward.z * offset.z);
        }

        bool rigError(char *errorOut, const int errorOutLen, const char *message) noexcept
        {
            if (errorOut && errorOutLen > 0)
                std::snprintf(errorOut, static_cast<size_t>(errorOutLen), "%s", message);
            return false;
        }
    }

    struct RIG_PHYSICS_COLLIDER
    {
        util::PHYSICS_RIG_COLLIDER_V11 definition;
        SHAPE_INFO info;
        b2Body *body = nullptr;

        RIG_PHYSICS_COLLIDER(RENDERIZABLE *owner,
                             const util::PHYSICS_RIG_COLLIDER_V11 &source,
                             const b2BodyType bodyType, const uint64_t rigId) :
            definition(source), info(owner, bodyType)
        {
            info.rigId = rigId;
            info.rigColliderId = definition.id.c_str();
            info.rigSensor = definition.sensor;
        }
    };

    struct RIG_PHYSICS_INSTANCE
    {
        RENDERIZABLE *owner = nullptr;
        RIG_PHYSICS_OPTIONS options;
        uint64_t id = 0;
        std::vector<RIG_PHYSICS_COLLIDER *> colliders;
    };

    namespace
    {
        bool resolveRigTarget(RENDERIZABLE *owner, const util::PHYSICS_RIG_TARGET_V11 &target,
                              RIG_POINT &out) noexcept
        {
            if (!owner || target.id == 0)
                return false;
            MESH *mesh = dynamic_cast<MESH *>(owner);
            SPRITE *sprite = dynamic_cast<SPRITE *>(owner);
            if (target.kind == util::PHYSICS_RIG_TARGET_BONE)
            {
                if (!mesh)
                    return false;
                const uint32_t count = mesh->getSkeletalAnimationPoseBoneCount();
                for (uint32_t index = 0; index < count; ++index)
                {
                    uint64_t boneId = 0;
                    int32_t parentIndex = -1;
                    MATRIX matrix{};
                    if (mesh->getSkeletalAnimationPoseBone(index, &boneId, &parentIndex, &matrix) &&
                        boneId == target.id)
                    {
                        out.matrix = matrix;
                        out.position = rigMatrixPoint(matrix, VEC3(0.0f, 0.0f, 0.0f));
                        return true;
                    }
                }
                return false;
            }
            if (target.kind == util::PHYSICS_RIG_TARGET_PART)
            {
                const uint32_t count = mesh ? mesh->getTotalArticulatedParts() :
                    (sprite ? sprite->getTotalArticulatedParts() : 0);
                for (uint32_t index = 0; index < count; ++index)
                {
                    uint64_t partId = 0;
                    uint32_t frameIndex = 0;
                    uint32_t subsetIndex = 0;
                    const char *name = nullptr;
                    uint64_t parentPartId = 0;
                    const bool hasPartInfo = mesh ? mesh->getArticulatedPartInfo(
                        index, &partId, &frameIndex, &subsetIndex, &name, &parentPartId) :
                        sprite && sprite->getArticulatedPartInfo(
                            index, &partId, &frameIndex, &subsetIndex, &name, &parentPartId);
                    if (!hasPartInfo || partId != target.id)
                        continue;
                    float rotation[4] = {0.0f, 0.0f, 0.0f, 1.0f};
                    VEC3 pivot;
                    VEC3 animationPosition;
                    VEC3 angle;
                    VEC3 scale;
                    bool hasTransform = mesh ? mesh->getArticulatedPartTransformById(
                        target.id, false, &partId, &out.matrix, &animationPosition, &pivot, rotation,
                        &angle, &scale) : sprite && sprite->getArticulatedPartTransformById(
                            target.id, false, &partId, &out.matrix, &animationPosition, &pivot,
                            rotation, &angle, &scale);
                    if (!hasTransform && name && name[0] != '\0')
                    {
                        hasTransform = mesh ? mesh->getArticulatedPartTransform(
                            name, false, &partId, &out.matrix, &animationPosition, &pivot, rotation,
                            &angle, &scale) : sprite && sprite->getArticulatedPartTransform(
                                name, false, &partId, &out.matrix, &animationPosition, &pivot,
                                rotation, &angle, &scale);
                    }
                    if (!hasTransform)
                        return false;
                    // `animationPosition` is only the animated translation. The
                    // collider must follow the transformed authored pivot, which
                    // is the same anchor used by the articulated render path.
                    out.position = pivot;
                    return true;
                }
                return false;
            }
            if (target.kind == util::PHYSICS_RIG_TARGET_SOCKET)
            {
                if (!mesh)
                    return false;
                const uint32_t count = mesh->getSkeletalSocketCount();
                for (uint32_t index = 0; index < count; ++index)
                {
                    uint64_t socketId = 0;
                    uint64_t boneId = 0;
                    const char *name = nullptr;
                    const char *boneName = nullptr;
                    if (!mesh->getSkeletalSocketInfo(index, &socketId, &boneId, &name, &boneName) ||
                        socketId != target.id || !name)
                        continue;
                    float rotation[4] = {0.0f, 0.0f, 0.0f, 1.0f};
                    VEC3 angle;
                    VEC3 scale;
                    if (!mesh->getSkeletalSocketTransform(name, false, &socketId, &boneId,
                                                           &out.matrix, &out.position, rotation,
                                                           &angle, &scale))
                        return false;
                    return true;
                }
            }
            return false;
        }

        VEC3 transformRigPoint(const RIG_PHYSICS_INSTANCE &instance, const VEC3 &point) noexcept
        {
            const VEC3 &scale = instance.owner->getScale();
            VEC3 transformed(point.x * scale.x, point.y * scale.y, point.z * scale.z);
            const VEC3 &meshAngle = instance.owner->getAngle();
            const bool useFacingAngle = instance.options.hasFacingAngleY ||
                std::fabs(meshAngle.y) > 0.000001f;
            const float facingAngleY = instance.options.hasFacingAngleY
                ? instance.options.facingAngleY : meshAngle.y;
            if (useFacingAngle)
            {
                const float sine = std::sin(facingAngleY);
                const float cosine = std::cos(facingAngleY);
                transformed = VEC3(transformed.x * cosine + transformed.z * sine,
                                   transformed.y,
                                   -transformed.x * sine + transformed.z * cosine);
            }
            else if (instance.options.facing < 0)
            {
                transformed.x = -transformed.x;
            }
            // When the caller supplies the projected rotation explicitly, use it once. The
            // editor's facing Euler decomposition can contain a non-zero meshAngle.z even when
            // that component is only part of the equivalent Y/Z orientation. Falling back to
            // meshAngle.z preserves the ordinary mesh-transform path for callers that omit it.
            const float rotationZ = instance.options.hasRotationZ
                ? instance.options.rotationZ : (instance.options.hasFacingAngleY ? 0.0f : meshAngle.z);
            const float sine = std::sin(rotationZ);
            const float cosine = std::cos(rotationZ);
            const VEC3 position = instance.owner->getPosition();
            return VEC3(position.x + transformed.x * cosine - transformed.y * sine,
                        position.y + transformed.x * sine + transformed.y * cosine,
                        position.z + transformed.z);
        }

        b2BodyType rigBodyType(const util::PHYSICS_RIG_COLLIDER_V11 &definition) noexcept
        {
            return definition.bodyType == util::PHYSICS_RIG_BODY_DYNAMIC ||
                definition.authority == util::PHYSICS_RIG_AUTHORITY_SOLVER
                ? b2_dynamicBody : b2_kinematicBody;
        }

        float rigProjectedLength(const VEC3 &start, const VEC3 &finish) noexcept
        {
            const float dx = finish.x - start.x;
            const float dy = finish.y - start.y;
            return std::sqrt(dx * dx + dy * dy);
        }

        float rigLength3d(const VEC3 &start, const VEC3 &finish) noexcept
        {
            const float dx = finish.x - start.x;
            const float dy = finish.y - start.y;
            const float dz = finish.z - start.z;
            return std::sqrt(dx * dx + dy * dy + dz * dz);
        }

        bool resolveRigEndpoints(const RIG_PHYSICS_INSTANCE &instance,
                                 const util::PHYSICS_RIG_COLLIDER_V11 &definition,
                                 VEC3 &start, VEC3 &finish,
                                 VEC3 *unprojectedStart = nullptr,
                                 VEC3 *unprojectedFinish = nullptr,
                                 const util::PHYSICS_RIG_TARGET_V11 **failedTarget = nullptr) noexcept
        {
            RIG_POINT startTarget;
            if (!resolveRigTarget(instance.owner, definition.target, startTarget))
            {
                if (failedTarget) *failedTarget = &definition.target;
                return false;
            }
            VEC3 localStart = startTarget.position;
            VEC3 localFinish = localStart;
            if (definition.hasTargetEnd)
            {
                RIG_POINT endTarget;
                if (!resolveRigTarget(instance.owner, definition.targetEnd, endTarget))
                {
                    if (failedTarget) *failedTarget = &definition.targetEnd;
                    return false;
                }
                localFinish = endTarget.position;
            }
            else if (definition.target.hasTailOffset)
            {
                const VEC3 tailOffset = rigMatrixVector(startTarget.matrix,
                                                        definition.target.tailOffset);
                localFinish = VEC3(localStart.x + tailOffset.x,
                                   localStart.y + tailOffset.y,
                                   localStart.z + tailOffset.z);
            }
            else
            {
                float length = 0.0f;
                if (definition.shape == util::PHYSICS_RIG_SHAPE_CUBE)
                    length = definition.dimensions.y;
                else if (definition.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE)
                    length = definition.dimensions.y;
                else if (definition.shape == util::PHYSICS_RIG_SHAPE_CAPSULE ||
                         definition.shape == util::PHYSICS_RIG_SHAPE_CYLINDER)
                    length = definition.length;
                const VEC3 axisOffset = rigMatrixVector(startTarget.matrix,
                                                        VEC3(0.0f, length, 0.0f));
                localFinish = VEC3(localStart.x + axisOffset.x,
                                   localStart.y + axisOffset.y,
                                   localStart.z + axisOffset.z);
            }
            const VEC3 localOffset = rigColliderOffset(
                localStart, localFinish,
                VEC3(definition.offset.x, definition.offset.y, definition.offset.z));
            localStart = VEC3(localStart.x + localOffset.x, localStart.y + localOffset.y,
                              localStart.z + localOffset.z);
            localFinish = VEC3(localFinish.x + localOffset.x, localFinish.y + localOffset.y,
                               localFinish.z + localOffset.z);
            if (unprojectedStart)
                *unprojectedStart = localStart;
            if (unprojectedFinish)
                *unprojectedFinish = localFinish;
            start = transformRigPoint(instance, localStart);
            finish = transformRigPoint(instance, localFinish);
            return true;
        }

        float resolveRigAngle(const RIG_PHYSICS_INSTANCE &instance,
                              const util::PHYSICS_RIG_COLLIDER_V11 &definition,
                              const VEC3 &start, const VEC3 &finish,
                              const VEC3 *unprojectedStart = nullptr,
                              const VEC3 *unprojectedFinish = nullptr) noexcept
        {
            const float projectedLength = rigProjectedLength(start, finish);
            const bool useAuthoredAxisFallback = instance.options.hasFacingAngleY &&
                projectedLength <= 0.000001f && unprojectedStart && unprojectedFinish;
            const VEC3 &angleStart = useAuthoredAxisFallback ? *unprojectedStart : start;
            const VEC3 &angleFinish = useAuthoredAxisFallback ? *unprojectedFinish : finish;
            const float segmentLength = rigProjectedLength(angleStart, angleFinish);
            float angle = 0.0f;
            if (segmentLength > 0.000001f)
            {
                angle = std::atan2(angleFinish.y - angleStart.y,
                                   angleFinish.x - angleStart.x);
                if (definition.shape == util::PHYSICS_RIG_SHAPE_CUBE ||
                    definition.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE)
                    angle -= 1.5707963267948966f;
            }
            angle += rigQuaternionAngleZ(definition.rotationX, definition.rotationY,
                                         definition.rotationZ, definition.rotationW);
            if (useAuthoredAxisFallback)
                angle += instance.options.rotationZ;
            return angle;
        }
    }
    
    SHAPE_INFO::SHAPE_INFO(RENDERIZABLE* ptrMesh,const b2BodyType newType) noexcept:
        typePhysics(newType),
        ptr(ptrMesh)
    {
        this->body              =  nullptr;
    }

    SHAPE_INFO::~SHAPE_INFO()noexcept
    {
        this->body              =   nullptr;
    }
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES

    namespace
    {
        class FLUID_POLYGON_SHAPE final : public b2PolygonShape
        {
        public:
            bool TestPoint(const b2Transform &transform, const b2Vec2 &point) const override
            {
                const b2Vec2 local = b2MulT(transform.q, point - transform.p);
                for (int32 i = 0; i < m_count; ++i)
                {
                    const b2Vec2 offset = local - m_vertices[i];
                    // Float FMA can leave a positive residual on both sides of a
                    // shared triangulation edge (Apple Silicon). Double products
                    // preserve cancellation without expanding the filled contour.
                    const double dot = static_cast<double>(m_normals[i].x) * offset.x +
                                       static_cast<double>(m_normals[i].y) * offset.y;
                    if (dot > 0.0)
                        return false;
                }
                return true;
            }
        };
    }

    INFO_FLUID::INFO_FLUID(const bool is3d,const bool is2dScreen,const bool segmented,const float* _scale_physics_engine) noexcept
    {
        DEVICE * device = DEVICE::getInstance();
        this->particleSystem =  nullptr;
        this->steered_particle = new STEERED_PARTICLE(device->getScene(),is3d,is2dScreen,segmented,_scale_physics_engine);
    }

    INFO_FLUID::~INFO_FLUID()noexcept
    {
        if (releaseLua)
            releaseLua(this);
        this->particleSystem =   nullptr;
        STEERED_PARTICLE* p_steered_particle = static_cast<STEERED_PARTICLE*>(this->steered_particle);
        delete p_steered_particle;
    }
#endif

    INFO_JOINT::INFO_JOINT(SHAPE_INFO*  info_a,SHAPE_INFO*  info_b,b2Joint* _joint) noexcept
    {
        this->infoA =   info_a;
        this->infoB =   info_b;
        this->joint =   _joint;
    }
        
    INFO_JOINT::~INFO_JOINT()noexcept
    {
        if (releaseLua)
            releaseLua(this);
    }

    
    PHYSICS_BOX2D::PHYSICS_BOX2D(SCENE* scene) noexcept:
    PHYSICS(scene->getIdScene())
    {
        this->world         =   nullptr;
        this->stopSimulate  =   false;
        DEVICE* device = DEVICE::getInstance();
        device->addPhysics(this);
        this->velocityIterations = 8;
        this->positionIterations = 3;
        this->scale = 10.0f;
        this->scalePercentage = 1.0f / this->scale;
        this->multiplyStep = 1.0f;
        this->on_box2d_BeginContact = nullptr;
        this->on_box2d_EndContact   = nullptr;
        this->on_box2d_PreSolve     = nullptr;
        this->on_box2d_PostSolve    = nullptr;
        this->on_box2d_DestroyBodyFromList = nullptr;
    }
        
    PHYSICS_BOX2D::~PHYSICS_BOX2D()
    {
        if(this->world)
        {
            this->world->SetContactListener(nullptr);
            const std::vector<INFO_JOINT*>::size_type sj = this->lsJoint.size();
            for(std::vector<INFO_JOINT*>::size_type i=0; i < sj; ++i)
            {
                INFO_JOINT* infoJoint = this->lsJoint[i];
                if(infoJoint->joint)
                    this->world->DestroyJoint(infoJoint->joint);
                delete infoJoint;
            }
            this->lsJoint.clear();
            const std::vector<SHAPE_INFO*>::size_type ss = this->lsShape.size();
            for(std::vector<SHAPE_INFO*>::size_type i = 0; i < ss; ++i)
            {
                SHAPE_INFO* info = this->lsShape[i];
                if (on_box2d_DestroyBodyFromList)
                    on_box2d_DestroyBodyFromList(info->ptr);
                world->DestroyBody(info->body);
                delete info;
            }
            this->lsShape.clear();
            const std::vector<RIG_PHYSICS_INSTANCE*>::size_type sr = this->lsRigPhysics.size();
            for (std::vector<RIG_PHYSICS_INSTANCE*>::size_type i = 0; i < sr; ++i)
                this->destroyRigPhysics(this->lsRigPhysics[i]);
            this->lsRigPhysics.clear();
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES

            const std::vector<SHAPE_INFO*>::size_type sf = this->lsFluid.size();
            for(std::vector<SHAPE_INFO*>::size_type i = 0; i < sf; ++i)
            {
                INFO_FLUID* info = this->lsFluid[i];
                if(info->particleSystem)
                    world->DestroyParticleSystem(info->particleSystem);
                delete info;
            }
            this->lsFluid.clear();
#endif
            delete world;
        }
        this->on_box2d_BeginContact = nullptr;
        this->on_box2d_EndContact   = nullptr;
        this->on_box2d_PreSolve     = nullptr;
        this->on_box2d_PostSolve    = nullptr;
        this->on_box2d_DestroyBodyFromList = nullptr;
        world = nullptr;
        DEVICE* device = DEVICE::getInstance();
        device->removePhysics(this);
    }

    void PHYSICS_BOX2D::setScale(const float s)noexcept
    {
        if(s > 0.0f)
        {
            this->scale = s;
            this->scalePercentage = 1.0f / this->scale;
        }
    }
    float PHYSICS_BOX2D::getScale() const noexcept
    {
        return this->scale;
    }

    void PHYSICS_BOX2D::destroyRigPhysics(RIG_PHYSICS_INSTANCE *instance) noexcept
    {
        if (!instance)
            return;
        for (RIG_PHYSICS_COLLIDER *collider : instance->colliders)
        {
            if (collider->body && this->world)
                this->world->DestroyBody(collider->body);
            collider->body = nullptr;
            collider->info.body = nullptr;
            delete collider;
        }
        instance->colliders.clear();
        delete instance;
    }

    bool PHYSICS_BOX2D::detachRigPhysics(RENDERIZABLE *owner) noexcept
    {
        for (std::vector<RIG_PHYSICS_INSTANCE *>::size_type index = 0;
             index < this->lsRigPhysics.size(); ++index)
        {
            RIG_PHYSICS_INSTANCE *instance = this->lsRigPhysics[index];
            if (instance->owner == owner)
            {
                this->destroyRigPhysics(instance);
                this->lsRigPhysics.erase(this->lsRigPhysics.begin() + index);
                return true;
            }
        }
        return false;
    }

    bool PHYSICS_BOX2D::setRigColliderTransform(RENDERIZABLE *owner, const char *colliderId,
                                                const float x, const float y, const float angle,
                                                char *errorOut, const int errorOutLen) noexcept
    {
        if (!this->world || !owner || !colliderId || !colliderId[0])
            return rigError(errorOut, errorOutLen, "invalid Box2D rig collider transform target");
        if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(angle))
            return rigError(errorOut, errorOutLen, "invalid Box2D rig collider transform");
        for (RIG_PHYSICS_INSTANCE *instance : this->lsRigPhysics)
        {
            if (instance->owner != owner)
                continue;
            for (RIG_PHYSICS_COLLIDER *collider : instance->colliders)
            {
                if (collider->definition.id != colliderId)
                    continue;
                if (collider->definition.authority != util::PHYSICS_RIG_AUTHORITY_EXTERNAL ||
                    collider->definition.bodyType != util::PHYSICS_RIG_BODY_KINEMATIC)
                    return rigError(errorOut, errorOutLen,
                                    "rig collider transform requires external kinematic authority");
                if (!collider->body)
                    return rigError(errorOut, errorOutLen, "rig collider has no Box2D body");
                collider->body->SetTransform(b2Vec2(x * this->scalePercentage,
                                                    y * this->scalePercentage), angle);
                collider->body->SetAwake(true);
                return true;
            }
            return rigError(errorOut, errorOutLen, "rig collider id not found");
        }
        return rigError(errorOut, errorOutLen, "mesh has no attached rig physics");
    }

    bool PHYSICS_BOX2D::setRigColliderLinearVelocity(RENDERIZABLE *owner, const char *colliderId,
                                                     const float velocityX, const float velocityY,
                                                     char *errorOut, const int errorOutLen) noexcept
    {
        if (!this->world || !owner || !colliderId || !colliderId[0])
            return rigError(errorOut, errorOutLen, "invalid Box2D rig collider velocity target");
        if (!std::isfinite(velocityX) || !std::isfinite(velocityY))
            return rigError(errorOut, errorOutLen, "invalid Box2D rig collider linear velocity");
        for (RIG_PHYSICS_INSTANCE *instance : this->lsRigPhysics)
        {
            if (instance->owner != owner)
                continue;
            for (RIG_PHYSICS_COLLIDER *collider : instance->colliders)
            {
                if (collider->definition.id != colliderId)
                    continue;
                if (collider->definition.authority != util::PHYSICS_RIG_AUTHORITY_EXTERNAL ||
                    collider->definition.bodyType != util::PHYSICS_RIG_BODY_KINEMATIC)
                    return rigError(errorOut, errorOutLen,
                                    "rig collider velocity requires external kinematic authority");
                if (!collider->body)
                    return rigError(errorOut, errorOutLen, "rig collider has no Box2D body");
                collider->body->SetLinearVelocity(b2Vec2(velocityX, velocityY));
                collider->body->SetAwake(true);
                return true;
            }
            return rigError(errorOut, errorOutLen, "rig collider id not found");
        }
        return rigError(errorOut, errorOutLen, "mesh has no attached rig physics");
    }

    bool PHYSICS_BOX2D::setRigColliderFilter(RENDERIZABLE *owner, const char *colliderId,
                                             const b2Filter &filter,
                                             char *errorOut, const int errorOutLen) noexcept
    {
        if (!this->world || !owner || !colliderId || !colliderId[0])
            return rigError(errorOut, errorOutLen, "invalid Box2D rig collider filter target");
        for (RIG_PHYSICS_INSTANCE *instance : this->lsRigPhysics)
        {
            if (instance->owner != owner)
                continue;
            for (RIG_PHYSICS_COLLIDER *collider : instance->colliders)
            {
                if (collider->definition.id != colliderId)
                    continue;
                if (!collider->body)
                    return rigError(errorOut, errorOutLen, "rig collider has no Box2D body");
                for (b2Fixture *fixture = collider->body->GetFixtureList(); fixture;
                     fixture = fixture->GetNext())
                    fixture->SetFilterData(filter);
                if (errorOut && errorOutLen > 0)
                    errorOut[0] = '\0';
                return true;
            }
            return rigError(errorOut, errorOutLen, "rig collider id not found");
        }
        return rigError(errorOut, errorOutLen, "mesh has no attached rig physics");
    }

    bool PHYSICS_BOX2D::getRigColliderDebugLines(
        RENDERIZABLE *owner, const char *colliderId,
        std::vector<std::vector<b2Vec2>> &lines) const
    {
        lines.clear();
        if (!this->world || !owner || !colliderId || !colliderId[0])
            return false;

        constexpr int circleSegments = 24;
        constexpr float pi = 3.14159265358979323846f;
        for (const RIG_PHYSICS_INSTANCE *instance : this->lsRigPhysics)
        {
            if (instance->owner != owner)
                continue;
            for (const RIG_PHYSICS_COLLIDER *collider : instance->colliders)
            {
                if (collider->definition.id != colliderId || !collider->body)
                    continue;
                for (const b2Fixture *fixture = collider->body->GetFixtureList(); fixture;
                     fixture = fixture->GetNext())
                {
                    const b2Shape *shape = fixture->GetShape();
                    if (!shape)
                        continue;
                    if (shape->GetType() == b2Shape::e_polygon)
                    {
                        const auto *polygon = static_cast<const b2PolygonShape *>(shape);
                        std::vector<b2Vec2> points;
                        points.reserve(static_cast<size_t>(polygon->m_count) + 1);
                        for (int32 pointIndex = 0; pointIndex < polygon->m_count; ++pointIndex)
                        {
                            b2Vec2 point = collider->body->GetWorldPoint(polygon->m_vertices[pointIndex]);
                            point *= this->scale;
                            points.push_back(point);
                        }
                        if (!points.empty())
                        {
                            points.push_back(points.front());
                            lines.push_back(std::move(points));
                        }
                    }
                    else if (shape->GetType() == b2Shape::e_circle)
                    {
                        const auto *circle = static_cast<const b2CircleShape *>(shape);
                        const b2Vec2 center = collider->body->GetWorldPoint(circle->m_p);
                        const float radius = circle->m_radius * this->scale;
                        if (radius <= 0.0f)
                            continue;
                        std::vector<b2Vec2> points;
                        points.reserve(circleSegments + 1);
                        for (int pointIndex = 0; pointIndex <= circleSegments; ++pointIndex)
                        {
                            const float angle = 2.0f * pi * static_cast<float>(pointIndex) /
                                static_cast<float>(circleSegments);
                            points.emplace_back((center.x + std::cos(angle) * circle->m_radius) * this->scale,
                                                (center.y + std::sin(angle) * circle->m_radius) * this->scale);
                        }
                        lines.push_back(std::move(points));
                    }
                    else if (shape->GetType() == b2Shape::e_edge)
                    {
                        const auto *edge = static_cast<const b2EdgeShape *>(shape);
                        b2Vec2 start = collider->body->GetWorldPoint(edge->m_vertex1);
                        b2Vec2 end = collider->body->GetWorldPoint(edge->m_vertex2);
                        start *= this->scale;
                        end *= this->scale;
                        lines.push_back({start, end});
                    }
                }
                return !lines.empty();
            }
            return false;
        }
        return false;
    }

    bool PHYSICS_BOX2D::attachRigPhysics(RENDERIZABLE *owner,
                                         const RIG_PHYSICS_OPTIONS &options,
                                         uint64_t *rigId, uint32_t *colliderCount,
                                         char *errorOut, const int errorOutLen)
    {
        if (!this->world || !owner || !owner->isLoaded())
            return rigError(errorOut, errorOutLen, "Box2D rig owner is not loaded");
        if (!std::isfinite(options.density) || options.density < 0.0f ||
            !std::isfinite(options.friction) || options.friction < 0.0f ||
            !std::isfinite(options.restitution) ||
            !std::isfinite(options.facingAngleY) || !std::isfinite(options.rotationZ))
            return rigError(errorOut, errorOutLen, "invalid Box2D rig options");
        const MESH_MBM *meshData = owner->getMesh();
        const util::PHYSICS_RIG_V11 *rig = options.rigOverride ? options.rigOverride :
            (meshData ? meshData->getPhysicsRig() : nullptr);
        if (!rig || (!dynamic_cast<MESH *>(owner) && !dynamic_cast<SPRITE *>(owner)))
            return rigError(errorOut, errorOutLen,
                            "rig owner must be a mesh or sprite with PHYSICS_RIG");
        if (!options.replaceExisting)
        {
            for (const RIG_PHYSICS_INSTANCE *instance : this->lsRigPhysics)
                if (instance->owner == owner)
                    return rigError(errorOut, errorOutLen, "mesh already has attached rig physics");
        }
        else
        {
            this->detachRigPhysics(owner);
        }

        auto *instance = new RIG_PHYSICS_INSTANCE();
        instance->owner = owner;
        instance->options = options;
        // The override is only needed while reading the definitions above. Do
        // not retain the caller-owned pointer in the long-lived instance.
        instance->options.rigOverride = nullptr;
        instance->id = this->nextRigPhysicsId++;
        uint32_t created = 0;
        for (const util::PHYSICS_RIG_COLLIDER_V11 &definition : rig->colliders)
        {
            if (!definition.enabled)
                continue;
            if (definition.shape == util::PHYSICS_RIG_SHAPE_CONVEX_POLYHEDRON)
            {
                this->destroyRigPhysics(instance);
                return rigError(errorOut, errorOutLen,
                                "native Box2D rig does not support convex PHYSICS_RIG colliders yet");
            }
            VEC3 start;
            VEC3 finish;
            VEC3 unprojectedStart;
            VEC3 unprojectedFinish;
            const util::PHYSICS_RIG_TARGET_V11 *failedTarget = nullptr;
            if (!resolveRigEndpoints(*instance, definition, start, finish,
                                     &unprojectedStart, &unprojectedFinish, &failedTarget))
            {
                this->destroyRigPhysics(instance);
                char message[256] = {};
                const auto *target = failedTarget ? failedTarget : &definition.target;
                std::snprintf(message, sizeof(message),
                              "could not resolve PHYSICS_RIG target for collider '%s' "
                              "(kind=%u id=%llu%s)", definition.id.c_str(),
                              static_cast<unsigned>(target->kind),
                              static_cast<unsigned long long>(target->id),
                              target == &definition.targetEnd ? "; targetEnd" : "");
                return rigError(errorOut, errorOutLen, message);
            }
            const b2BodyType bodyType = rigBodyType(definition);
            auto *collider = new RIG_PHYSICS_COLLIDER(owner, definition, bodyType, instance->id);
            const VEC3 &ownerScale = owner->getScale();
            const float scaleX = std::fabs(ownerScale.x);
            const float scaleY = std::fabs(ownerScale.y);
            const float radius = definition.radius * std::max(scaleX, scaleY) * this->scalePercentage;
            const float width = definition.dimensions.x * scaleX * this->scalePercentage;
            const float height = definition.dimensions.y * scaleY * this->scalePercentage;
            const float projectedAxisLength = rigProjectedLength(start, finish);
            const float localAxisLength = rigLength3d(unprojectedStart, unprojectedFinish);
            const float axisProjection = localAxisLength > 0.000001f
                ? projectedAxisLength / localAxisLength : 1.0f;
            float segmentLength = projectedAxisLength * this->scalePercentage;
            if (definition.shape == util::PHYSICS_RIG_SHAPE_CAPSULE ||
                definition.shape == util::PHYSICS_RIG_SHAPE_CYLINDER)
            {
                // Keep the authored collider length independent from the distance
                // between its target anchors, then project it onto the Box2D XY plane.
                segmentLength = definition.length * std::fabs(definition.scale.y) *
                    axisProjection * this->scalePercentage;
            }
            const VEC3 center((start.x + finish.x) * 0.5f,
                              (start.y + finish.y) * 0.5f,
                              (start.z + finish.z) * 0.5f);
            const float angle = resolveRigAngle(*instance, definition, start, finish,
                                                &unprojectedStart, &unprojectedFinish);
            b2BodyDef bodyDefinition;
            bodyDefinition.type = bodyType;
            bodyDefinition.position.Set(center.x * this->scalePercentage,
                                        center.y * this->scalePercentage);
            bodyDefinition.angle = angle;
            bodyDefinition.bullet = false;
            collider->body = this->world->CreateBody(&bodyDefinition);
            b2FixtureDef fixture;
            fixture.density = options.density;
            fixture.friction = options.friction;
            fixture.restitution = options.restitution;
            fixture.isSensor = definition.sensor;
            b2PolygonShape polygon;
            b2CircleShape circle;
            if (definition.shape == util::PHYSICS_RIG_SHAPE_SPHERE)
            {
                circle.m_radius = radius;
                fixture.shape = &circle;
                collider->body->CreateFixture(&fixture);
            }
            else if (definition.shape == util::PHYSICS_RIG_SHAPE_TRIANGLE)
            {
                float halfWidth = width * 0.5f;
                float halfHeight = height * 0.5f;
                if (halfWidth <= 0.0f || halfHeight <= 0.0f)
                {
                    this->world->DestroyBody(collider->body);
                    collider->body = nullptr;
                    delete collider;
                    this->destroyRigPhysics(instance);
                    return rigError(errorOut, errorOutLen, "invalid PHYSICS_RIG Box2D dimensions");
                }
                b2Vec2 vertices[3];
                if (definition.points.size() == 3)
                {
                    for (size_t point = 0; point < definition.points.size(); ++point)
                    {
                        vertices[point].Set(definition.points[point].x * scaleX *
                                this->scalePercentage,
                            definition.points[point].y * scaleY * this->scalePercentage);
                    }
                }
                else
                {
                    vertices[0].Set(-halfWidth, -halfHeight);
                    vertices[1].Set(halfWidth, -halfHeight);
                    vertices[2].Set(0.0f, halfHeight);
                }
                polygon.Set(vertices, 3);
                fixture.shape = &polygon;
                collider->body->CreateFixture(&fixture);
            }
            else if (definition.shape == util::PHYSICS_RIG_SHAPE_CAPSULE)
            {
                if (radius <= 0.0f)
                {
                    this->world->DestroyBody(collider->body);
                    collider->body = nullptr;
                    delete collider;
                    this->destroyRigPhysics(instance);
                    return rigError(errorOut, errorOutLen, "invalid PHYSICS_RIG Box2D dimensions");
                }
                if (segmentLength <= b2_linearSlop)
                {
                    // A capsule whose axis points through the projection plane becomes
                    // a circle in Box2D. Avoid creating a zero-width polygon for its body.
                    circle.m_radius = radius;
                    circle.m_p.Set(0.0f, 0.0f);
                    fixture.shape = &circle;
                    collider->body->CreateFixture(&fixture);
                }
                else
                {
                    const float halfSegment = segmentLength * 0.5f;
                    polygon.SetAsBox(halfSegment, radius);
                    fixture.shape = &polygon;
                    collider->body->CreateFixture(&fixture);

                    circle.m_radius = radius;
                    circle.m_p.Set(-halfSegment, 0.0f);
                    fixture.shape = &circle;
                    collider->body->CreateFixture(&fixture);
                    circle.m_p.Set(halfSegment, 0.0f);
                    collider->body->CreateFixture(&fixture);
                }
            }
            else
            {
                float halfWidth = width * 0.5f;
                float halfHeight = height * 0.5f;
                if (definition.shape == util::PHYSICS_RIG_SHAPE_CYLINDER)
                {
                    halfWidth = segmentLength * 0.5f;
                    halfHeight = radius;
                }
                if (halfWidth <= 0.0f || halfHeight <= 0.0f)
                {
                    this->world->DestroyBody(collider->body);
                    collider->body = nullptr;
                    delete collider;
                    this->destroyRigPhysics(instance);
                    return rigError(errorOut, errorOutLen, "invalid PHYSICS_RIG Box2D dimensions");
                }
                polygon.SetAsBox(halfWidth, halfHeight);
                fixture.shape = &polygon;
                collider->body->CreateFixture(&fixture);
            }
            collider->info.body = collider->body;
            collider->body->SetUserData(&collider->info);
            instance->colliders.push_back(collider);
            ++created;
        }
        if (created == 0)
        {
            this->destroyRigPhysics(instance);
            return rigError(errorOut, errorOutLen, "PHYSICS_RIG contains no enabled supported collider");
        }
        this->lsRigPhysics.push_back(instance);
        if (rigId) *rigId = instance->id;
        if (colliderCount) *colliderCount = created;
        if (errorOut && errorOutLen > 0) errorOut[0] = '\0';
        return true;
    }

    void PHYSICS_BOX2D::updateRigPhysics()
    {
        for (RIG_PHYSICS_INSTANCE *instance : this->lsRigPhysics)
        {
            for (RIG_PHYSICS_COLLIDER *collider : instance->colliders)
            {
                if (!collider->body || collider->definition.authority != util::PHYSICS_RIG_AUTHORITY_POSE)
                    continue;
                VEC3 start;
                VEC3 finish;
                VEC3 unprojectedStart;
                VEC3 unprojectedFinish;
                if (!resolveRigEndpoints(*instance, collider->definition, start, finish,
                                         &unprojectedStart, &unprojectedFinish))
                    continue;
                const VEC3 center((start.x + finish.x) * 0.5f,
                                  (start.y + finish.y) * 0.5f,
                                  (start.z + finish.z) * 0.5f);
                collider->body->SetTransform(
                    b2Vec2(center.x * this->scalePercentage, center.y * this->scalePercentage),
                    resolveRigAngle(*instance, collider->definition, start, finish,
                                    &unprojectedStart, &unprojectedFinish));
                collider->body->SetAwake(true);
            }
        }
    }
        
    bool PHYSICS_BOX2D::testPoint(SHAPE_INFO* info,const b2Vec2& point)
    {
        if(info && info->body)
        {
            b2Fixture* bFix = info->body->GetFixtureList();
            b2Vec2 point_scaled(point.x / this->scale, point.y / this->scale);
            while (bFix)
            {
                if (bFix->TestPoint(point_scaled))
                    return true;
                bFix = bFix->GetNext();
            }
        }
        return false;
    }
        
    bool PHYSICS_BOX2D::destroyBody(SHAPE_INFO* info)
    {
        const std::vector<SHAPE_INFO*>::size_type sr = this->ls2RemoveBody.size();
        for(std::vector<SHAPE_INFO*>::size_type i = 0; i < sr; ++i)
        {
            SHAPE_INFO* otherInfo = this->ls2RemoveBody[i];
            if (otherInfo == info)
            {
                return false;
            }
        }
        this->ls2RemoveBody.push_back(info);
        return true;
    }
        
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES
    bool PHYSICS_BOX2D::undoDestroyFluid(INFO_FLUID* info)
    {
        const std::vector<INFO_FLUID*>::size_type sr = this->ls2RemoveFluid.size();
        for(std::vector<INFO_FLUID*>::size_type i = 0; i < sr; ++i)
        {
            INFO_FLUID* otherInfo = this->ls2RemoveFluid[i];
            if (otherInfo == info)
            {
                info->pendingDestroy = false;
                this->ls2RemoveFluid.erase(this->ls2RemoveFluid.begin() + i);
                return true;
            }
        }
        return false;
    }

#endif
    bool PHYSICS_BOX2D::undoDestroyBody(SHAPE_INFO* info)
    {
        const std::vector<SHAPE_INFO*>::size_type sr = this->ls2RemoveBody.size();
        for(std::vector<SHAPE_INFO*>::size_type i = 0; i < sr; ++i)
        {
            SHAPE_INFO* otherInfo = this->ls2RemoveBody[i];
            if (otherInfo == info)
            {
                this->ls2RemoveBody.erase(this->ls2RemoveBody.begin() + i);
                return true;
            }
        }
        return false;
    }

    void PHYSICS_BOX2D::setActive(SHAPE_INFO* info,const bool enable)
    {
        if (enable)
            this->lsActiveCollisionBody.push_back(info);
        else
            this->lsDisableCollisionBody.push_back(info);
    }
    
    void PHYSICS_BOX2D::removeObject(RENDERIZABLE* ptr)
    {
        this->detachRigPhysics(ptr);
        for(std::vector<INFO_JOINT*>::size_type i = 0; i < this->lsJoint.size(); ++i)//must be size()
        {
            INFO_JOINT* infoJoint = this->lsJoint[i];
            if(infoJoint->infoA->ptr == ptr || infoJoint->infoB->ptr == ptr)
            {
                if(infoJoint->joint)
                    this->world->DestroyJoint(infoJoint->joint);
                delete infoJoint;
                this->lsJoint.erase(this->lsJoint.begin() + i);
                i--;
            }
        }
        for(std::vector<SHAPE_INFO*>::size_type i = 0; i < this->lsShape.size(); ++i)//must be size()
        {
            SHAPE_INFO* info = this->lsShape[i];
            if(ptr == info->ptr)
            {
                world->DestroyBody(info->body);
                this->lsShape.erase(this->lsShape.begin() + i);
                delete info;
                i--;
            }
        }
    }
    
    void PHYSICS_BOX2D::removeObjectByIdSceneScene(const int _idScene)
    {
        for (std::vector<RIG_PHYSICS_INSTANCE*>::size_type i = 0; i < this->lsRigPhysics.size();)
        {
            RIG_PHYSICS_INSTANCE *instance = this->lsRigPhysics[i];
            if (instance->owner && instance->owner->getIdScene() == _idScene)
            {
                this->destroyRigPhysics(instance);
                this->lsRigPhysics.erase(this->lsRigPhysics.begin() + i);
            }
            else
                ++i;
        }
        for(std::vector<INFO_JOINT*>::size_type i = 0; i < this->lsJoint.size(); ++i)//must be size()
        {
            INFO_JOINT* infoJoint = this->lsJoint[i];
            if(infoJoint->infoA->ptr->getIdScene() == _idScene)
            {
                if(infoJoint->joint)
                    this->world->DestroyJoint(infoJoint->joint);
                infoJoint->joint = nullptr;
                delete infoJoint;
                this->lsJoint.erase(this->lsJoint.begin() + i);
                i--;
            }
        }
        for(std::vector<SHAPE_INFO*>::size_type i = 0; i < this->lsShape.size(); ++i)//must be size()
        {
            SHAPE_INFO* info = this->lsShape[i];
            if(info->ptr->getIdScene() == _idScene)
            {
                if (this->on_box2d_DestroyBodyFromList)
                    this->on_box2d_DestroyBodyFromList(info->ptr);
                world->DestroyBody(info->body);
                this->lsShape.erase(this->lsShape.begin() + i);
                delete info;
                i--;
            }
        }
    }
    
    const b2Vec2 PHYSICS_BOX2D::getReactionForce(SHAPE_INFO* info,const float delta)
    {
        static b2Vec2 bRet(0,0);
        if(this->world && info)
        {
            const std::vector<INFO_JOINT*>::size_type sj = this->lsJoint.size();
            for(std::vector<INFO_JOINT*>::size_type i = 0; i < sj; ++i)
            {
                INFO_JOINT* infoJoint = this->lsJoint[i];
                if(infoJoint->infoA == info || infoJoint->infoB == info)
                {
                    return infoJoint->joint->GetReactionForce(delta);
                }
            }
        }
        return bRet;
    }
    
    void PHYSICS_BOX2D::queryAABB(const b2AABB &b2aabb,b2QueryCallback* pB2QueryCallback)
    {
        if(this->world)
        {
            this->world->QueryAABB(pB2QueryCallback,b2aabb);
        }
    }

    void PHYSICS_BOX2D::rayCast(const b2Vec2 &p1,const b2Vec2 &p2,b2RayCastCallback* pb2RayCastCallback)
    {
        if(this->world)
        {
            this->world->RayCast(pb2RayCastCallback,p1,p2);
        }
    }

    VEC2 PHYSICS_BOX2D::getGravity()
    {
        VEC2 result(0,0);
        if(world)
        {
            b2Vec2 gravity  =   world->GetGravity();
            result.x        =   gravity.x;
            result.y        =   gravity.y;
        }
        return result;
    }
    
    void PHYSICS_BOX2D::setGravity(const VEC2 * gravity)
    {
        if(world)
        {
            world->SetGravity(b2Vec2(gravity->x,gravity->y));
        }
    }
    
    void PHYSICS_BOX2D::init(const VEC2 * gravity)
    {
        if(!this->world)
        {
            b2Vec2 b2Gravity(gravity->x,gravity->y);
            this->world = new b2World(b2Gravity);
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES
            this->world->SetContactFilter(this);
            this->world->SetDestructionListener(this);
#endif
        }
    }
    
    unsigned int PHYSICS_BOX2D::createJoint(SHAPE_INFO* info1,SHAPE_INFO* info2,b2JointDef & pjd)
    {
        if(this->world && info1->body && info2->body)
        {
            pjd.bodyA = info1->body;
            pjd.bodyB = info2->body;
            b2Joint* m_joint = this->world->CreateJoint(&pjd);
            INFO_JOINT*  infoJoint = new INFO_JOINT(info1,info2,m_joint);
            m_joint->SetUserData(infoJoint);
            this->lsJoint.push_back(infoJoint);
            return this->lsJoint.size();
        }
        return 0xffffffff;
    }

    INFO_JOINT * PHYSICS_BOX2D::getInfoJoint(SHAPE_INFO* info,const unsigned int index)
    {
        if(this->world && info)
        {
            if(index < this->lsJoint.size())
                return this->lsJoint[index];
            const std::vector<INFO_JOINT*>::size_type sj = this->lsJoint.size();
            for(std::vector<INFO_JOINT*>::size_type i = 0; i < sj; ++i)
            {
                INFO_JOINT* infoJoint = this->lsJoint[i];
                if(infoJoint->infoA == info || infoJoint->infoB == info)
                {
                    return infoJoint;
                }
            }
        }
        return nullptr;
    }

    void PHYSICS_BOX2D::setAngularDamping(SHAPE_INFO* info,const float angularDamping)
    {
        if(this->world)
        {
            if(info)
            {
                if(info->body)
                    info->body->SetAngularDamping(angularDamping);
            }
            else
            {
                const std::vector<SHAPE_INFO*>::size_type ss = this->lsShape.size();
                for(std::vector<SHAPE_INFO*>::size_type i = 0; i < ss; ++i)
                {
                    info = this->lsShape[i];
                    if(info->body)
                        info->body->SetAngularDamping(angularDamping);
                }
            }
        }
    }
    
    void PHYSICS_BOX2D::setFilter(SHAPE_INFO* info,const b2Filter& filter)
    {
        if(this->world)
        {
            if(info)
            {
                if(info->body)
                {
                    b2Fixture* bFix =  info->body->GetFixtureList();
                    while(bFix)
                    {
                        bFix->SetFilterData(filter);
                        bFix = bFix->GetNext();
                    }
                }
            }
            else
            {
                const std::vector<SHAPE_INFO*>::size_type ss = this->lsShape.size();
                for(std::vector<SHAPE_INFO*>::size_type i = 0; i < ss; ++i)
                {
                    info = this->lsShape[i];
                    if(info->body)
                    {
                        b2Fixture* bFix =  info->body->GetFixtureList();
                        while(bFix)
                        {
                            bFix->SetFilterData(filter);
                            bFix = bFix->GetNext();
                        }
                    }
                }
            }
        }
    }
    
    void PHYSICS_BOX2D::setEnabled(SHAPE_INFO* info, const bool active)
    {
        if(this->world)
        {
            if (info && info->body)
            {
                const uint16 maskBits = active ? 0xFFFF : 0;
                b2Fixture* fixtureList = info->body->GetFixtureList();
                while (fixtureList)
                {
                    b2Filter oldFilter(fixtureList->GetFilterData());
                    oldFilter.maskBits = maskBits;
                    fixtureList->SetFilterData(oldFilter);
                    fixtureList = fixtureList->GetNext();
                }
            }
        }
    }
    
    void PHYSICS_BOX2D::setContactListener(b2ContactListener * ptrB2ContactListener)
    {
        if(this->world)
            this->world->SetContactListener(ptrB2ContactListener);
    }
    
    SHAPE_INFO * PHYSICS_BOX2D::addStaticBody(RENDERIZABLE* controller,
                                const float density ,
                                const float friction,
                                const float reduceX ,
                                const float reduceY ,
                                const bool  isSensor )
    {
        if(controller == nullptr || controller->isLoaded() == false)
            return nullptr;
        return this->completeStaticBody(controller,density,friction,reduceX,reduceY,isSensor);
    }
    
    SHAPE_INFO * PHYSICS_BOX2D::addDynamicBody( RENDERIZABLE* controller,
                                    const float density ,
                                    const float friction ,
                                    const float restitution,
                                    const float reduceX,
                                    const float reduceY,
                                    const bool  isSensor,
                                    const bool isBullet)
    {
        if(controller == nullptr || controller->isLoaded() == false)
            return nullptr;
        return this->completeDynamicBody(controller,density,friction,restitution,reduceX,reduceY,isSensor,false, isBullet);
    }
    
    SHAPE_INFO * PHYSICS_BOX2D::addKinematicBody(   RENDERIZABLE* controller,
                                    const float density ,
                                    const float friction ,
                                    const float restitution,
                                    const float reduceX,
                                    const float reduceY,
                                    const bool  isSensor)
    {
        if(controller == nullptr || controller->isLoaded() == false)
            return nullptr;
        return this->completeDynamicBody( controller, density, friction, restitution, reduceX, reduceY, isSensor, true,false);
    }

    void PHYSICS_BOX2D::setFixedRotation(SHAPE_INFO* info, bool value)
    {
        if(info && info->body)
        {
            info->body->SetFixedRotation(value);
        }
    }

    void PHYSICS_BOX2D::setSleepingAllowed(SHAPE_INFO* info, bool value)
    {
        if(info && info->body)
        {
            info->body->SetSleepingAllowed(value);
        }
    }
    void PHYSICS_BOX2D::applyForce(SHAPE_INFO* info,const float x,const float y,const float wx,const float wy)
    {
        if(info && info->body)
        {
            const b2Vec2 f = info->body->GetWorldVector(b2Vec2(x,y));
            const b2Vec2 p = info->body->GetWorldPoint(b2Vec2(wx,wy));
            info->body->ApplyForce(f,p,true);
        }
    }
    
    void PHYSICS_BOX2D::applyTorque(SHAPE_INFO* info,const float torque,bool awake)
    {
        if(info && info->body)
            info->body->ApplyTorque(torque, awake);
    }
    
    void PHYSICS_BOX2D::setLinearVelocity(SHAPE_INFO* info,const float x,const float y)
    {
        if(info && info->body)
        {
            const b2Vec2 v(x,y);
            info->body->SetLinearVelocity(v);
        }
    }
    
    void PHYSICS_BOX2D::applyLinearImpulse(SHAPE_INFO* info,const float x,const float y,const float wx,const float wy)
    {
        if(info && info->body)
        {
            const b2Vec2 i = info->body->GetWorldVector(b2Vec2(x,y));
            const b2Vec2 p = info->body->GetWorldPoint(b2Vec2(wx,wy));
            info->body->ApplyLinearImpulse(i,p,true);
        }
    }
    
    void PHYSICS_BOX2D::applyAngularImpulse(SHAPE_INFO* info,const float impulse)
    {
        if(info && info->body)
        {
            info->body->ApplyAngularImpulse(impulse,true);
        }
    }
    
    bool PHYSICS_BOX2D::isOnTheGround(SHAPE_INFO *info, const uint16 groundCategoryMask)
    {
        if (!world || !info || !info->body)
            return false;

        b2Body *body = info->body;
        if (body->GetType() != b2_dynamicBody)
            return false;

        b2Vec2 gravityDirection = world->GetGravity();
        if (gravityDirection.Normalize() == 0.0f)
            return false;

        constexpr float minimumGroundAlignment = 0.5f;
        const b2ContactEdge *contactEdge = body->GetContactList();
        while (contactEdge)
        {
            const b2Contact *contact = contactEdge->contact;
            if (!contact->IsTouching() || !contact->IsEnabled() ||
                contactEdge->other->GetType() != b2_staticBody)
            {
                contactEdge = contactEdge->next;
                continue;
            }

            const b2Fixture *fixtureA = contact->GetFixtureA();
            const b2Fixture *fixtureB = contact->GetFixtureB();
            if (fixtureA->IsSensor() || fixtureB->IsSensor())
            {
                contactEdge = contactEdge->next;
                continue;
            }

            const bool bodyIsFixtureA = fixtureA->GetBody() == body;
            const b2Fixture *groundFixture = bodyIsFixtureA ? fixtureB : fixtureA;
            if ((groundFixture->GetFilterData().categoryBits & groundCategoryMask) == 0)
            {
                contactEdge = contactEdge->next;
                continue;
            }

            const b2Manifold *manifold = contact->GetManifold();
            if (manifold->pointCount <= 0)
            {
                contactEdge = contactEdge->next;
                continue;
            }

            b2WorldManifold worldManifold;
            contact->GetWorldManifold(&worldManifold);

            // Box2D's world normal points from fixture A to fixture B. Make it
            // point from this dynamic body toward the contacted static body.
            b2Vec2 normalTowardStatic = worldManifold.normal;
            if (!bodyIsFixtureA)
                normalTowardStatic = -normalTowardStatic;

            if (b2Dot(normalTowardStatic, gravityDirection) >= minimumGroundAlignment)
                return true;

            contactEdge = contactEdge->next;
        }
        return false;
    }

    bool PHYSICS_BOX2D::isTouchingWall(SHAPE_INFO *info, const uint16 wallCategoryMask, b2Vec2 *wallNormal)
    {
        if (wallNormal)
            wallNormal->SetZero();
        if (!world || !info || !info->body)
            return false;

        b2Body *body = info->body;
        if (body->GetType() != b2_dynamicBody)
            return false;

        b2Vec2 gravityDirection = world->GetGravity();
        if (gravityDirection.Normalize() == 0.0f)
            return false;

        constexpr float maximumWallGravityAlignment = 0.5f;
        const b2ContactEdge *contactEdge = body->GetContactList();
        while (contactEdge)
        {
            const b2Contact *contact = contactEdge->contact;
            if (!contact->IsTouching() || !contact->IsEnabled() ||
                contactEdge->other->GetType() != b2_staticBody)
            {
                contactEdge = contactEdge->next;
                continue;
            }

            const b2Fixture *fixtureA = contact->GetFixtureA();
            const b2Fixture *fixtureB = contact->GetFixtureB();
            if (fixtureA->IsSensor() || fixtureB->IsSensor())
            {
                contactEdge = contactEdge->next;
                continue;
            }

            const bool bodyIsFixtureA = fixtureA->GetBody() == body;
            const b2Fixture *wallFixture = bodyIsFixtureA ? fixtureB : fixtureA;
            if ((wallFixture->GetFilterData().categoryBits & wallCategoryMask) == 0)
            {
                contactEdge = contactEdge->next;
                continue;
            }

            const b2Manifold *manifold = contact->GetManifold();
            if (manifold->pointCount <= 0)
            {
                contactEdge = contactEdge->next;
                continue;
            }

            b2WorldManifold worldManifold;
            contact->GetWorldManifold(&worldManifold);

            // Box2D's world normal points from fixture A to fixture B. Make it
            // point from this dynamic body toward the contacted static body.
            b2Vec2 normalTowardWall = worldManifold.normal;
            if (!bodyIsFixtureA)
                normalTowardWall = -normalTowardWall;

            const float gravityAlignment = std::fabs(b2Dot(normalTowardWall, gravityDirection));
            if (gravityAlignment <= maximumWallGravityAlignment)
            {
                if (wallNormal)
                    *wallNormal = normalTowardWall;
                return true;
            }

            contactEdge = contactEdge->next;
        }
        return false;
    }
    
    void PHYSICS_BOX2D::setFriction(SHAPE_INFO* info,const float friction,const bool update_contact_list)
    {
        if(info && info->body)
        {
            b2Fixture* fix =  info->body->GetFixtureList();
            while(fix)
            {
                fix->SetFriction(friction);
                fix = fix->GetNext();
            }
            if(update_contact_list)
            {
                const b2ContactEdge* c = info->body->GetContactList();
                while(c)
                {
                    c->contact->SetFriction(friction);
                    c = c->next;
                }
            }
        }
    }
    
    void PHYSICS_BOX2D::setDensity(SHAPE_INFO* info,const float density,const bool reset_mass)
    {
        if(info && info->body)
        {
            b2Fixture* fix =  info->body->GetFixtureList();
            while(fix)
            {
                fix->SetDensity(density);
                fix = fix->GetNext();
            }
            if(reset_mass)
                info->body->ResetMassData();
        }
    }
    
    void PHYSICS_BOX2D::setRestitution(SHAPE_INFO* info,const float restitution,const bool update_contact_list)
    {
        if(info && info->body)
        {
            b2Fixture* fix =  info->body->GetFixtureList();
            while(fix)
            {
                fix->SetRestitution(restitution);
                fix = fix->GetNext();
            }
            if(update_contact_list)
            {
                const b2ContactEdge* c = info->body->GetContactList();
                while(c)
                {
                    c->contact->SetRestitution(restitution);
                    c = c->next;
                }
            }
        }
    }
    
    void PHYSICS_BOX2D::setMass(SHAPE_INFO* info,const float newMass)
    {
        if(info && info->body)
        {
            b2MassData mass = info->body->GetMassData();
            mass.mass = newMass;
            info->body->SetMassData(&mass);
        }
    }
    
    void PHYSICS_BOX2D::interference(SHAPE_INFO* info)
    {
        if(world && info)
        {
            if(info->body)
            {
                const VEC3 &renderPosition = info->ptr->getPosition();
                const VEC3 &renderAngle    = info->ptr->getAngle();
                const b2Vec2 position(renderPosition.x * this->scalePercentage,renderPosition.y * this->scalePercentage);
                info->body->SetTransform(position,renderAngle.z);
                info->body->SetAwake(true);
            }
        }
    }
    
    void PHYSICS_BOX2D::interference(b2Body* body,const VEC2 * newPosition,const float newAngleDegree)
    {
        if(world)
        {
            const b2Vec2 position(newPosition->x * this->scalePercentage,newPosition->y * this->scalePercentage);
            body->SetTransform(position,newAngleDegree);
        }
    }
    
    void PHYSICS_BOX2D::interference(b2Body* body,const VEC3 * newPosition,const float newAngleDegree)
    {
        if(world)
        {
            const b2Vec2 position(newPosition->x * this->scalePercentage,newPosition->y * this->scalePercentage);
            body->SetTransform(position,newAngleDegree);
        }
    }

    bool PHYSICS_BOX2D::removeJoint(SHAPE_INFO* info)
    {
        const std::vector<SHAPE_INFO*>::size_type sj = this->ls2RemoveJoint.size();
        for(std::vector<SHAPE_INFO*>::size_type i = 0; i < sj; ++i)
        {
            const SHAPE_INFO* otherInfo = this->ls2RemoveJoint[i];
            if (otherInfo == info)
            {
                return false;
            }
        }
        this->ls2RemoveJoint.push_back(info);
        return true;
    }

#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES
    bool PHYSICS_BOX2D::destroyFluid(INFO_FLUID* info)
    {
        const std::vector<INFO_FLUID*>::size_type sj = this->ls2RemoveFluid.size();
        for(std::vector<INFO_FLUID*>::size_type i = 0; i < sj; ++i)
        {
            const INFO_FLUID* otherInfo = this->ls2RemoveFluid[i];
            if (otherInfo == info)
            {
                return false;
            }
        }
        if (!info || info->owner != this)
            return false;
        info->pendingDestroy = true;
        this->ls2RemoveFluid.push_back(info);
        return true;
    }

#endif
    void PHYSICS_BOX2D::update(const float fps,const float delta)
    {
        if(!this->world || this->stopSimulate)
            return;
        this->updateRigPhysics();
        const std::vector<SHAPE_INFO*>::size_type ss = this->lsShape.size();
        for(std::vector<SHAPE_INFO*>::size_type i = 0; i < ss; ++i)
        {
            SHAPE_INFO* info  = this->lsShape[i];
            if(info->typePhysics != b2_staticBody)
            {
                const b2Vec2 pos        =   info->body->GetPosition();
                VEC3 &renderPosition    =   info->ptr->getPosition();
                VEC3 &renderAngle       =   info->ptr->getAngle();
                renderPosition.x        =   pos.x * this->scale;
                renderPosition.y        =   pos.y * this->scale;
                renderAngle.z           =   info->body->GetAngle();
            }
        }
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES
        for (INFO_FLUID *info : this->lsFluid)
        {
            if (info->pendingDestroy)
                continue;
            const bool emitted = emitFluid(info, fps == 0.0f ? 0.0f : delta * this->multiplyStep);
            update_fluid(info);
            if (emitted || info->uvDirty)
            {
                update_uv_fluid(info);
                info->uvDirty = false;
            }
        }
#endif
        // Instruct the world to perform a single step of simulation.
        // It is generally best to keep the time step and iterations fixed.
        //const float delta = fps == 0.0f  ? 0.0f : 1.0f / fps;
        //world->Step(delta, this->velocityIterations, this->positionIterations);
        if(fps == 0.0f) //-V550
            world->Step(0.0f, this->velocityIterations, this->positionIterations);
        else
            world->Step(delta * this->multiplyStep, this->velocityIterations, this->positionIterations);


        while(this->ls2RemoveBody.size())
        {
            SHAPE_INFO* info = this->ls2RemoveBody[0];
            RENDERIZABLE* ptr = info->ptr;
            this->safeDestroyBody(info);
            if(this->on_box2d_DestroyBodyFromList)
                this->on_box2d_DestroyBodyFromList(ptr);
            this->ls2RemoveBody.erase(this->ls2RemoveBody.begin());
        }

#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES
        while(this->ls2RemoveFluid.size())
        {
            INFO_FLUID* info = this->ls2RemoveFluid[0];
            this->safeDestroyFluid(info);
            this->ls2RemoveFluid.erase(this->ls2RemoveFluid.begin());
        }

#endif
        while(this->ls2RemoveJoint.size())
        {
            SHAPE_INFO* info = this->ls2RemoveJoint[0];
            this->safeRemoveJoint(info);
            this->ls2RemoveJoint.erase(this->ls2RemoveJoint.begin());
        }

        while(this->lsActiveCollisionBody.size())
        {
            SHAPE_INFO* info = this->lsActiveCollisionBody[0];
            if (info && info->body)
                info->body->SetEnabled(true);
            this->lsActiveCollisionBody.erase(this->lsActiveCollisionBody.begin());
        }
        while (this->lsDisableCollisionBody.size())
        {
            SHAPE_INFO* info = this->lsDisableCollisionBody[0];
            if (info && info->body)
                info->body->SetEnabled(false);
            this->lsDisableCollisionBody.erase(this->lsDisableCollisionBody.begin());
        }
    }
    
    SHAPE_INFO * PHYSICS_BOX2D::completeStaticBody(RENDERIZABLE *controller,
                                    const float density,
                                    const float friction,
                                    const float reduceX,
                                    const float reduceY,
                                    const bool isSensor)
    {
        b2FixtureDef fixture;
        fixture.density = density;
        fixture.friction = friction;
        fixture.isSensor = isSensor;

        auto *info = new SHAPE_INFO(controller, b2_staticBody);
        const PHYSICS_COLLIDERS *colliders = controller->getPhysicsColliders();
        if (colliders == nullptr)
        {
            delete info;
            return nullptr;
        }
        const VEC3 &controllerScale = controller->getScale();
        auto createFixture = [&](b2Shape *shape)
        {
            fixture.shape = shape;
            if (info->body)
            {
                info->body->CreateFixture(&fixture);
                return;
            }
            b2BodyDef bodyDefinition;
            bodyDefinition.type = b2_staticBody;
            info->body = world->CreateBody(&bodyDefinition);
            info->body->CreateFixture(&fixture);
            interference(info);
        };

        for (uint32_t index = 0; index < colliders->getTotal(); ++index)
        {
            PHYSICS_COLLIDER_INFO collider;
            if (!colliders->getInfo(index, collider))
                continue;
            if (collider.type == PHYSICS_COLLIDER_CUBE)
            {
                b2PolygonShape shape;
                const b2Vec2 center(collider.center.x * this->scalePercentage,
                                    collider.center.y * this->scalePercentage);
                shape.SetAsBox(collider.halfDimensions.x * controllerScale.x * this->scalePercentage * reduceX,
                               collider.halfDimensions.y * controllerScale.y * this->scalePercentage * reduceY,
                               center, 0.0f);
                createFixture(&shape);
            }
            else if (collider.type == PHYSICS_COLLIDER_SPHERE)
            {
                b2CircleShape shape;
                shape.m_radius = collider.radius * controllerScale.x * this->scalePercentage * reduceX;
                shape.m_p.Set(collider.center.x * controllerScale.x * this->scalePercentage,
                              collider.center.y * controllerScale.y * this->scalePercentage);
                createFixture(&shape);
            }
            else if (collider.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8 ||
                     collider.type == PHYSICS_COLLIDER_TRIANGLE)
            {
                const uint32_t pointCount = collider.type == PHYSICS_COLLIDER_TRIANGLE ? 3u : 4u;
                b2Vec2 vertices[4];
                bool valid = true;
                for (uint32_t pointIndex = 0; pointIndex < pointCount; ++pointIndex)
                {
                    VEC3 point;
                    if (!colliders->getPoint(index, pointIndex, point))
                    {
                        valid = false;
                        break;
                    }
                    vertices[pointIndex].Set(point.x * this->scalePercentage * reduceX * controllerScale.x,
                                             point.y * this->scalePercentage * reduceY * controllerScale.y);
                }
                if (valid)
                {
                    b2PolygonShape shape;
                    shape.Set(vertices, static_cast<int32>(pointCount));
                    createFixture(&shape);
                }
            }
            else if (collider.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON && collider.pointCount >= 3)
            {
                // Box2D limits polygon vertices, so split larger convex contours into a triangle fan.
                VEC3 first;
                if (!colliders->getPoint(index, 0, first))
                    continue;
                for (uint32_t pointIndex = 1; pointIndex + 1 < collider.pointCount; ++pointIndex)
                {
                    VEC3 second, third;
                    if (!colliders->getPoint(index, pointIndex, second) ||
                        !colliders->getPoint(index, pointIndex + 1, third))
                        break;
                    b2Vec2 vertices[3] = {
                        b2Vec2(first.x * this->scalePercentage * reduceX * controllerScale.x,
                               first.y * this->scalePercentage * reduceY * controllerScale.y),
                        b2Vec2(second.x * this->scalePercentage * reduceX * controllerScale.x,
                               second.y * this->scalePercentage * reduceY * controllerScale.y),
                        b2Vec2(third.x * this->scalePercentage * reduceX * controllerScale.x,
                               third.y * this->scalePercentage * reduceY * controllerScale.y)};
                    b2PolygonShape shape;
                    shape.Set(vertices, 3);
                    createFixture(&shape);
                }
            }
        }
        if (info->body == nullptr)
        {
            delete info;
            return nullptr;
        }
        this->lsShape.push_back(info);
        info->body->SetUserData(info);
        return info;
    }

    SHAPE_INFO * PHYSICS_BOX2D::completeDynamicBody(RENDERIZABLE *controller,
                                    const float density,
                                    const float friction,
                                    const float restitution,
                                    const float reduceX,
                                    const float reduceY,
                                    const bool isSensor,
                                    const bool iskinematicBody,
                                    const bool isBullet)
    {
        b2FixtureDef fixture;
        fixture.density = density;
        fixture.friction = friction;
        fixture.restitution = restitution;
        fixture.isSensor = isSensor;
        const b2BodyType bodyType = iskinematicBody ? b2_kinematicBody : b2_dynamicBody;
        auto *info = new SHAPE_INFO(controller, bodyType);
        const PHYSICS_COLLIDERS *colliders = controller->getPhysicsColliders();
        if (colliders == nullptr)
        {
            delete info;
            return nullptr;
        }
        const VEC3 &controllerScale = controller->getScale();
        auto createFixture = [&](b2Shape *shape)
        {
            fixture.shape = shape;
            if (info->body)
            {
                info->body->CreateFixture(&fixture);
                return;
            }
            b2BodyDef bodyDefinition;
            bodyDefinition.bullet = isBullet;
            bodyDefinition.type = bodyType;
            const VEC3 &renderPosition = info->ptr->getPosition();
            bodyDefinition.position.Set(renderPosition.x * this->scalePercentage,
                                        renderPosition.y * this->scalePercentage);
            info->body = world->CreateBody(&bodyDefinition);
            info->body->CreateFixture(&fixture);
            interference(info);
        };

        for (uint32_t index = 0; index < colliders->getTotal(); ++index)
        {
            PHYSICS_COLLIDER_INFO collider;
            if (!colliders->getInfo(index, collider))
                continue;
            if (collider.type == PHYSICS_COLLIDER_CUBE)
            {
                b2PolygonShape shape;
                const b2Vec2 center(collider.center.x * controllerScale.x * this->scalePercentage,
                                    collider.center.y * controllerScale.y * this->scalePercentage);
                shape.SetAsBox(collider.halfDimensions.x * controllerScale.x * this->scalePercentage * reduceX,
                               collider.halfDimensions.y * controllerScale.y * this->scalePercentage * reduceY,
                               center, 0.0f);
                createFixture(&shape);
            }
            else if (collider.type == PHYSICS_COLLIDER_SPHERE)
            {
                b2CircleShape shape;
                shape.m_radius = collider.radius * controllerScale.x * this->scalePercentage * reduceX;
                shape.m_p.Set(collider.center.x * controllerScale.x * this->scalePercentage,
                              collider.center.y * controllerScale.y * this->scalePercentage);
                createFixture(&shape);
            }
            else if (collider.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8 ||
                     collider.type == PHYSICS_COLLIDER_TRIANGLE)
            {
                const uint32_t pointCount = collider.type == PHYSICS_COLLIDER_TRIANGLE ? 3u : 4u;
                b2Vec2 vertices[4];
                bool valid = true;
                for (uint32_t pointIndex = 0; pointIndex < pointCount; ++pointIndex)
                {
                    VEC3 point;
                    if (!colliders->getPoint(index, pointIndex, point))
                    {
                        valid = false;
                        break;
                    }
                    vertices[pointIndex].Set(point.x * this->scalePercentage * reduceX * controllerScale.x,
                                             point.y * this->scalePercentage * reduceY * controllerScale.y);
                }
                if (valid)
                {
                    b2PolygonShape shape;
                    shape.Set(vertices, static_cast<int32>(pointCount));
                    createFixture(&shape);
                }
            }
            else if (collider.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON && collider.pointCount >= 3)
            {
                VEC3 first;
                if (!colliders->getPoint(index, 0, first))
                    continue;
                for (uint32_t pointIndex = 1; pointIndex + 1 < collider.pointCount; ++pointIndex)
                {
                    VEC3 second, third;
                    if (!colliders->getPoint(index, pointIndex, second) ||
                        !colliders->getPoint(index, pointIndex + 1, third))
                        break;
                    b2Vec2 vertices[3] = {
                        b2Vec2(first.x * this->scalePercentage * reduceX * controllerScale.x,
                               first.y * this->scalePercentage * reduceY * controllerScale.y),
                        b2Vec2(second.x * this->scalePercentage * reduceX * controllerScale.x,
                               second.y * this->scalePercentage * reduceY * controllerScale.y),
                        b2Vec2(third.x * this->scalePercentage * reduceX * controllerScale.x,
                               third.y * this->scalePercentage * reduceY * controllerScale.y)};
                    b2PolygonShape shape;
                    shape.Set(vertices, 3);
                    createFixture(&shape);
                }
            }
        }
        if (info->body == nullptr)
        {
            delete info;
            return nullptr;
        }
        this->lsShape.push_back(info);
        info->body->SetUserData(info);
        return info;
    }
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES


    INFO_FLUID * PHYSICS_BOX2D::createRenderizableFluid(const PHYSICS_COLLIDERS* const physics,
                                        const VEC3 &position,
                                        const VEC3 &scale,
                                        const VEC2 &linearVelocity,
                                        const float angularVelocity,
                                        const float angle,
                                        const char* texture,
                                        const COLOR* color,
                                        const b2ParticleFlag flags,
                                        const b2ParticleGroupFlag groupFlags,
                                        const float lifetime,
                                        const float radius,
                                        const float damping,
                                        const float strength,
                                        const float stride,
                                        const bool is3d,
                                        const bool is2dScreen,
                                        const bool segmented,
                                        const float radiusScale,
                                        const uint16 fixtureMaskBits,
                                        const float riseTime)
    {
        if(physics == nullptr)
            return nullptr;
        auto  info = new INFO_FLUID(is3d,is2dScreen,segmented, &this->scale);
        info->owner = this;
        STEERED_PARTICLE* p_steered_particle = static_cast<STEERED_PARTICLE*>(info->steered_particle);
        if(p_steered_particle == nullptr || p_steered_particle->load(texture,color,physics) == false)
        {
            delete info;
            return nullptr;
        }
        if(position.z != 0.0)
            p_steered_particle->getPosition().z = position.z;
        auto infoPhysics = p_steered_particle->getPhysicsColliders();

        const b2ParticleSystemDef particleSystemDef;

        b2ParticleSystem* pParticleSystem = this->world->CreateParticleSystem(&particleSystemDef);
        info->particleSystem = pParticleSystem;

        pParticleSystem->SetRadius(radius);
        pParticleSystem->SetDamping(damping);
        p_steered_particle->setRadiusScale(radiusScale);

        info->riseTime = riseTime;
        info->fixtureMaskBits = fixtureMaskBits;
        // Group userdata keeps filtering O(1), including groups emitted by fluid:add().
        info->pd.userData = info;
        info->pd.flags = flags;
        if (fixtureMaskBits != 0xffff)
            info->pd.flags |= b2_fixtureContactFilterParticle;
        info->pd.groupFlags       = groupFlags;
        info->pd.lifetime         = lifetime;
        info->pd.strength         = strength;
        info->pd.stride           = stride;
        info->pd.linearVelocity.x = linearVelocity.x;
        info->pd.linearVelocity.y = linearVelocity.y;
        info->pd.angularVelocity  = angularVelocity;
        info->pd.angle            = angle;

        if(addParticleToFluid(info,infoPhysics, position, scale,this->scale, riseTime > 0) == 0)
        {
            this->world->DestroyParticleSystem(pParticleSystem);
            delete info;
            return nullptr;
        }
        update_fluid(info);
        update_uv_fluid(info);
        info->uvDirty = false;
        this->lsFluid.push_back(info);
        return info;
    }

    bool PHYSICS_BOX2D::ShouldCollide(b2Fixture* fixture,
                                                b2ParticleSystem* particleSystem,
                                                int32 particleIndex)
    {
        const b2ParticleGroup* group = particleSystem->GetGroupBuffer()[particleIndex];
        if (group == nullptr)
            return true;
        const auto* info = static_cast<const INFO_FLUID*>(group->GetUserData());
        return info == nullptr || info->fixtureMaskBits == 0xffff ||
               (fixture->GetFilterData().categoryBits & info->fixtureMaskBits) != 0;
    }

    int32 PHYSICS_BOX2D::addParticleToFluid(INFO_FLUID *info, const PHYSICS_COLLIDERS *colliders,
                                            const VEC3 &position, const VEC3 &scale,
                                            const float scaleEngine, const bool gradual)
    {
        info->uvDirty = true;
        int32 initialParticleCount = 0;
        if (info->pd.group != nullptr)
            initialParticleCount = info->pd.group->GetParticleCount();
        int32 scheduled = 0;
        auto createGroup = [&]()
        {
            if (!gradual)
            {
                info->pd.group = info->particleSystem->CreateParticleGroup(info->pd);
                return;
            }
            FLUID_EMISSION emission;
            emission.definition = info->pd;
            emission.definition.shape = nullptr;
            emission.definition.shapes = nullptr;
            emission.definition.shapeCount = 0;
            emission.definition.group = nullptr;
            const float stride = info->pd.stride > 0 ? info->pd.stride :
                b2_particleStride * (2.0f * info->particleSystem->GetRadius());
            b2Transform identity;
            identity.SetIdentity();
            b2AABB bounds;
            if (info->pd.shape)
                info->pd.shape->ComputeAABB(&bounds, identity, 0);
            else
            {
                info->pd.shapes[0]->ComputeAABB(&bounds, identity, 0);
                for (int32 i = 1; i < info->pd.shapeCount; ++i)
                {
                    b2AABB other;
                    info->pd.shapes[i]->ComputeAABB(&other, identity, 0);
                    bounds.Combine(other);
                }
            }
            for (float y = floorf(bounds.lowerBound.y / stride) * stride; y < bounds.upperBound.y; y += stride)
                for (float x = floorf(bounds.lowerBound.x / stride) * stride; x < bounds.upperBound.x; x += stride)
                {
                    const b2Vec2 point(x, y);
                    bool inside = info->pd.shape && info->pd.shape->TestPoint(identity, point);
                    for (int32 i = 0; !inside && i < info->pd.shapeCount; ++i)
                        inside = info->pd.shapes[i]->TestPoint(identity, point);
                    if (inside)
                        emission.positions.push_back(point);
                }
            scheduled += static_cast<int32>(emission.positions.size());
            if (!emission.positions.empty())
                info->pendingEmission.push_back(std::move(emission));
        };

        const float scalePercentage = scaleEngine != 0 ? 1.0f / scaleEngine : 1.0f;
        std::vector<FLUID_POLYGON_SHAPE> triangles;
        for (uint32_t index = 0; index < colliders->getTotal(); ++index)
        {
            PHYSICS_COLLIDER_INFO collider;
            if (!colliders->getInfo(index, collider))
                continue;
            if (collider.type == PHYSICS_COLLIDER_CUBE)
            {
                b2PolygonShape shape;
                const b2Vec2 center(collider.center.x * scale.x * scalePercentage,
                                    collider.center.y * scale.y * scalePercentage);
                shape.SetAsBox(collider.halfDimensions.x * scale.x * scalePercentage,
                               collider.halfDimensions.y * scale.y * scalePercentage, center, 0.0f);
                info->pd.shape = &shape;
                info->pd.position.Set(center.x + position.x * scalePercentage,
                                      center.y + position.y * scalePercentage);
                createGroup();
            }
            else if (collider.type == PHYSICS_COLLIDER_SPHERE)
            {
                b2CircleShape shape;
                const b2Vec2 center(collider.center.x * scale.x * scalePercentage,
                                    collider.center.y * scale.y * scalePercentage);
                shape.m_radius = collider.radius * scale.x * scalePercentage;
                shape.m_p = center;
                info->pd.shape = &shape;
                info->pd.position.Set(center.x + position.x * scalePercentage,
                                      center.y + position.y * scalePercentage);
                createGroup();
            }
            else if (collider.type == PHYSICS_COLLIDER_TRIANGLE)
            {
                b2Vec2 vertices[3];
                bool valid = true;
                for (uint32_t j = 0; j < 3; ++j)
                {
                    VEC3 point;
                    if (!colliders->getPoint(index, j, point))
                    {
                        valid = false;
                        break;
                    }
                    vertices[j].Set(point.x * scalePercentage * scale.x,
                                    point.y * scalePercentage * scale.y);
                }
                if (valid)
                    triangles.emplace_back(), triangles.back().Set(vertices, 3);
            }
            else if (collider.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON_8)
            {
                b2Vec2 vertices[4];
                bool valid = true;
                for (uint32_t j = 0; j < 4; ++j)
                {
                    VEC3 point;
                    if (!colliders->getPoint(index, j, point))
                    {
                        valid = false;
                        break;
                    }
                    vertices[j].Set(point.x * scalePercentage * scale.x,
                                    point.y * scalePercentage * scale.y);
                }
                if (valid)
                {
                    b2PolygonShape shape;
                    shape.Set(vertices, 4);
                    info->pd.shape = &shape;
                    info->pd.position.Set(position.x * scalePercentage, position.y * scalePercentage);
                    createGroup();
                }
            }
            else if (collider.type == PHYSICS_COLLIDER_CONVEX_POLYHEDRON && collider.pointCount >= 3)
            {
                VEC3 first;
                if (!colliders->getPoint(index, 0, first))
                    continue;
                for (uint32_t j = 1; j + 1 < collider.pointCount; ++j)
                {
                    VEC3 second, third;
                    if (!colliders->getPoint(index, j, second) || !colliders->getPoint(index, j + 1, third))
                        break;
                    b2Vec2 vertices[3] = {
                        b2Vec2(first.x * scalePercentage * scale.x, first.y * scalePercentage * scale.y),
                        b2Vec2(second.x * scalePercentage * scale.x, second.y * scalePercentage * scale.y),
                        b2Vec2(third.x * scalePercentage * scale.x, third.y * scalePercentage * scale.y)};
                    triangles.emplace_back();
                    triangles.back().Set(vertices, 3);
                }
            }
        }

        // Fill a triangulated collider union once, avoiding duplicate particles on internal edges.
        if (!triangles.empty())
        {
            std::vector<const b2Shape *> shapes(triangles.size());
            for (size_t i = 0; i < triangles.size(); ++i)
                shapes[i] = &triangles[i];
            info->pd.shape = nullptr;
            info->pd.shapes = shapes.data();
            info->pd.shapeCount = static_cast<int32>(shapes.size());
            info->pd.position.Set(position.x * scalePercentage, position.y * scalePercentage);
            createGroup();
            info->pd.shapes = nullptr;
            info->pd.shapeCount = 0;
        }

        info->pd.shape = nullptr;
        if (gradual)
            return scheduled;
        if (info->pd.group != nullptr)
            return info->pd.group->GetParticleCount() - initialParticleCount;
        return 0;
    }

    void PHYSICS_BOX2D::SayGoodbye(b2ParticleGroup* group)
    {
        auto* info = static_cast<INFO_FLUID*>(group->GetUserData());
        if (info && info->pd.group == group)
            info->pd.group = nullptr;
    }

    bool PHYSICS_BOX2D::emitFluid(INFO_FLUID* info, const float delta)
    {
        if (info->pendingEmission.empty() || delta <= 0 || info->particleSystem->GetPaused())
            return false;
        info->emissionElapsed += delta;
        const double fraction = std::min(1.0, info->emissionElapsed / info->riseTime);
        bool changed = false;
        for (auto& emission : info->pendingEmission)
        {
            const size_t target = fraction >= 1 ? emission.positions.size() :
                static_cast<size_t>(emission.positions.size() * fraction);
            if (target <= emission.emitted)
                continue;
            auto definition = emission.definition;
            definition.group = info->pd.group;
            definition.particleCount = static_cast<int32>(target - emission.emitted);
            definition.positionData = emission.positions.data() + emission.emitted;
            info->pd.group = info->particleSystem->CreateParticleGroup(definition);
            emission.emitted = target;
            changed = true;
        }
        if (fraction >= 1)
            std::vector<FLUID_EMISSION>().swap(info->pendingEmission);
        return changed;
    }

    void PHYSICS_BOX2D::update_uv_fluid(INFO_FLUID* info)
    {
        STEERED_PARTICLE* p_steered_particle = static_cast<STEERED_PARTICLE*>(info->steered_particle);
        if(p_steered_particle->getSegmented())
        {
            float width         = 0;
            float height        = 0;
            uint32_t width_tex  = 0;
            uint32_t height_tex = 0;
            p_steered_particle->getAABB(&width,&height);
            p_steered_particle->getSizeTexture(width_tex,height_tex);
            if(width > 0 && height > 0 && width_tex > 0 && height_tex > 0)
            {
                const uint32_t iTotalGroup = p_steered_particle->getTotalGroup();
                float min_x = std::numeric_limits<float>::max();
                float min_y = std::numeric_limits<float>::max();
                float max_x = std::numeric_limits<float>::lowest();
                float max_y = std::numeric_limits<float>::lowest();

                const b2ParticleGroup* group = info->particleSystem->GetParticleGroupList();
                const b2Vec2* positionBuffer = info->particleSystem->GetPositionBuffer();
                while (group)
                {
                    const int32 particleCount     = group->GetParticleCount();
                    const int32 groupStart        = group->GetBufferIndex();

                    for (int32 j = 0; j < particleCount; j++)
                    {
                        const uint32_t iPos = groupStart + j;
                        min_x = positionBuffer[iPos].x < min_x ? positionBuffer[iPos].x : min_x;
                        min_y = positionBuffer[iPos].y < min_y ? positionBuffer[iPos].y : min_y;
                        max_x = positionBuffer[iPos].x > max_x ? positionBuffer[iPos].x : max_x;
                        max_y = positionBuffer[iPos].y > max_y ? positionBuffer[iPos].y : max_y;
                    }
                    group = group->GetNext();
                }
                const float dx       = (max_x - min_x);
                const float dy       = (max_y - min_y);

                group = info->particleSystem->GetParticleGroupList();
                for(uint32_t i=0; i < iTotalGroup && group; ++i, group = group->GetNext())
                {
                    mbm::FLUID_GROUP * fluidGroup = p_steered_particle->getParticleGroup(i);
                    const float up       = fluidGroup->aSizeParticle / width_tex  * 0.5f;
                    const float vp       = fluidGroup->aSizeParticle / height_tex * 0.5f;
                    const VEC2 halParticleSizeInUv(up, vp);
                    const float dist_x   = dx + halParticleSizeInUv.x * 2.0f;
                    const float dist_y   = dy + halParticleSizeInUv.y * 2.0f;
                    const float factor_x = dx / (dx + (fluidGroup->aSizeParticle / this->scale) * 0.5f);
                    const float factor_y = dy / (dy + (fluidGroup->aSizeParticle / this->scale) * 0.5f);

                    for (uint32_t iPos = 0; iPos < fluidGroup->totalParticleToRender; ++iPos)
                    {
                        const float x = (positionBuffer[group->GetBufferIndex() + iPos].x - min_x) * factor_x;
                        const float y = (positionBuffer[group->GetBufferIndex() + iPos].y - min_y) * factor_y;
                        const float u = (x / dist_x) ;
                        const float v = 1.0f - (y / dist_y) ;
                        const VEC2 pos(u + up * 0.5f,v - vp * 0.5f);
                        mbm::VEC2* uv = &fluidGroup->uv[iPos * 4];
                        fluidGroup->setUv(uv,pos,halParticleSizeInUv);
                    }
                }
            }
        }
    }

    void PHYSICS_BOX2D::update_fluid(INFO_FLUID* info)
    {
        STEERED_PARTICLE* p_steered_particle = static_cast<STEERED_PARTICLE*>(info->steered_particle);
        const uint32_t groupCount            = info->particleSystem->GetParticleGroupCount();
        const b2ParticleGroup* group         = info->particleSystem->GetParticleGroupList();
        while(group)
        {
            while(groupCount != p_steered_particle->getTotalGroup())
            {
                if(groupCount < p_steered_particle->getTotalGroup())
                    p_steered_particle->removeGroup(0);
                else
                {
                    uint32_t index_this_group = p_steered_particle->addGroup(nullptr);
                    mbm::FLUID_GROUP * fluidGroup = p_steered_particle->getParticleGroup(index_this_group-1);
                    fluidGroup->aSizeParticle = info->particleSystem->GetRadius() * this->scale * 2;

                }
            }
            group = group->GetNext();
        }
        group = info->particleSystem->GetParticleGroupList();
        if(group)
        {
            const b2Vec2* positionBuffer = info->particleSystem->GetPositionBuffer();
            uint32_t index_group         = 0;
            while (group)
            {
                mbm::FLUID_GROUP * fluidGroup = p_steered_particle->getParticleGroup(index_group);
                const int32 particleCount     = group->GetParticleCount();
                const int32 groupStart        = group->GetBufferIndex();
                //const int32 groupEnd          = groupStart + particleCount;

                fluidGroup->resizeParticleData(particleCount);
                for (int32 j = 0; j < particleCount; j++)
                {
                    auto iPos = groupStart + j;
                    fluidGroup->particle_positions[j].x = positionBuffer[iPos].x * this->scale;
                    fluidGroup->particle_positions[j].y = positionBuffer[iPos].y * this->scale;
                }
                index_group++;
                group = group->GetNext();
            }
        }
        else
        {
            const uint32_t iTotal = p_steered_particle->getTotalGroup();
            for(uint32_t i=0; i < iTotal; ++i)
            {
                mbm::FLUID_GROUP * fluidGroup = p_steered_particle->getParticleGroup(i);
                fluidGroup->resizeParticleData(0);
            }
        }
    }
#endif
    
    //CallBack - b2ContactListener
    void PHYSICS_BOX2D::BeginContact(b2Contact* contact)
    {
        if(this->on_box2d_BeginContact)
        {
            auto* info1 = static_cast<SHAPE_INFO*>(contact->GetFixtureA()->GetBody()->GetUserData());
            auto* info2 = static_cast<SHAPE_INFO*>(contact->GetFixtureB()->GetBody()->GetUserData());
            this->on_box2d_BeginContact(this,info1,info2);
        }
    }
    
    void PHYSICS_BOX2D::EndContact(b2Contact* contact)
    {
        if(this->on_box2d_EndContact)
        {
            auto* info1 = static_cast<SHAPE_INFO*>(contact->GetFixtureA()->GetBody()->GetUserData());
            auto* info2 = static_cast<SHAPE_INFO*>(contact->GetFixtureB()->GetBody()->GetUserData());
            this->on_box2d_EndContact(this,info1,info2);
        }
    }
    
    void PHYSICS_BOX2D::PreSolve(b2Contact* contact,const b2Manifold* oldManifold)
    {
        if(this->on_box2d_PreSolve)
        {
            auto* info1 = static_cast<SHAPE_INFO*>(contact->GetFixtureA()->GetBody()->GetUserData());
            auto* info2 = static_cast<SHAPE_INFO*>(contact->GetFixtureB()->GetBody()->GetUserData());
            this->on_box2d_PreSolve(this,info1,info2,oldManifold);
            
        }
    }
    
    void PHYSICS_BOX2D::PostSolve(b2Contact* contact, const b2ContactImpulse* impulse)
    {
        if(this->on_box2d_PostSolve)
        {
            auto* info1 = static_cast<SHAPE_INFO*>(contact->GetFixtureA()->GetBody()->GetUserData());
            auto* info2 = static_cast<SHAPE_INFO*>(contact->GetFixtureB()->GetBody()->GetUserData());
            this->on_box2d_PostSolve(this,info1,info2,impulse);
        }
    }

    void PHYSICS_BOX2D::safeDestroyBody(SHAPE_INFO* infoBox2d)
    {
        if(infoBox2d && infoBox2d->body)
        {
            // infoBox2d is deleted with its lsShape entry. Preserve the identity
            // used by the remaining iterations without reading freed storage.
            RENDERIZABLE *const renderizable = infoBox2d->ptr;
            for(std::vector<INFO_JOINT*>::size_type i = 0; i < this->lsJoint.size(); ++i)//must be size()
            {
                INFO_JOINT* infoJoint = this->lsJoint[i];
                if(infoJoint->infoA->ptr == infoBox2d->ptr || infoJoint->infoB->ptr == infoBox2d->ptr)
                {
                    if(infoJoint->joint)
                        this->world->DestroyJoint(infoJoint->joint);
                    infoJoint->joint = nullptr;
                    delete infoJoint;
                    this->lsJoint.erase(this->lsJoint.begin() + i);
                    --i;
                }
            }
            for(std::vector<SHAPE_INFO*>::size_type i = 0; i < this->lsShape.size(); ++i)//must be size()
            {
                SHAPE_INFO* infoShape = this->lsShape[i];
                if(renderizable == infoShape->ptr)
                {
                    world->DestroyBody(infoShape->body);
                    infoShape->body = nullptr;
                    this->lsShape.erase(this->lsShape.begin() + i);
                    delete infoShape;
                    --i;
                }
            }
            infoBox2d= nullptr;
        }
    }

    void PHYSICS_BOX2D::safeRemoveJoint(SHAPE_INFO* infoBox2d)
    {
        if(infoBox2d && infoBox2d->body)
        {
            for(std::vector<INFO_JOINT*>::size_type i = 0; i < this->lsJoint.size(); ++i)//must be size()
            {
                INFO_JOINT* infoJoint = this->lsJoint[i];
                if(infoJoint->infoA->ptr == infoBox2d->ptr || infoJoint->infoB->ptr == infoBox2d->ptr)
                {
                    if(infoJoint->joint)
                        this->world->DestroyJoint(infoJoint->joint);
                    infoJoint->joint = nullptr;
                    delete infoJoint;
                    this->lsJoint.erase(this->lsJoint.begin() + i);
                    --i;
                }
            }
        }
    }
#if defined(MBM_BOX2D_PARTICLES) && MBM_BOX2D_PARTICLES

    void PHYSICS_BOX2D::safeDestroyFluid(INFO_FLUID* pInfoFluid)
    {
        if(pInfoFluid)
        {
            for(std::vector<INFO_FLUID*>::size_type i = 0; i < this->lsFluid.size(); ++i)//must be size()
            {
                INFO_FLUID* infoFluid = this->lsFluid[i];
                if(infoFluid == pInfoFluid)
                {
                    if(infoFluid->particleSystem)
                        this->world->DestroyParticleSystem(infoFluid->particleSystem);
                    infoFluid->particleSystem = nullptr;
                    delete infoFluid;
                    this->lsFluid.erase(this->lsFluid.begin() + i);
                    break;
                }
            }
        }
    }
#endif
};
